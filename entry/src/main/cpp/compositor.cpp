#include "compositor.h"
#include "shaders.h"
#include <EGL/eglext.h>
#include <GLES2/gl2ext.h>
#include <hilog/log.h>
#include <native_buffer/buffer_common.h>
#include <algorithm>
#include <chrono>
#include <cmath>
#include <cstring>
#include <stdexcept>
#include <utility>

namespace splitlens {
namespace {
constexpr int64_t MAX_FRAME_AGE_NS = 2'000'000'000;
constexpr int64_t MAX_FRAME_SKEW_NS = 500'000'000;

void Check(bool okay, const std::string &message)
{
    if (!okay) throw std::runtime_error(message);
}

void CheckSize(int width, int height)
{
    Check(width >= 1 && height >= 1 && width <= 4096 && height <= 4096 &&
        static_cast<int64_t>(width) * height <= 16'777'216, "Invalid image dimensions (maximum 4096 x 4096)");
}

void CheckGl(const char *operation)
{
    GLenum error = glGetError();
    Check(error == GL_NO_ERROR, std::string(operation) + ": OpenGL error " + std::to_string(error));
}

GLuint Compile(GLenum type, const char *source)
{
    GLuint shader = glCreateShader(type);
    Check(shader != 0, "OpenGL shader allocation failed");
    glShaderSource(shader, 1, &source, nullptr);
    glCompileShader(shader);
    GLint okay = 0;
    glGetShaderiv(shader, GL_COMPILE_STATUS, &okay);
    if (!okay) {
        char message[2048] {};
        glGetShaderInfoLog(shader, sizeof(message), nullptr, message);
        glDeleteShader(shader);
        throw std::runtime_error(std::string("Compositor shader compilation failed: ") + message);
    }
    return shader;
}

void ConfigureTexture(GLenum target, GLuint texture)
{
    glBindTexture(target, texture);
    glTexParameteri(target, GL_TEXTURE_MIN_FILTER, GL_LINEAR);
    glTexParameteri(target, GL_TEXTURE_MAG_FILTER, GL_LINEAR);
    glTexParameteri(target, GL_TEXTURE_WRAP_S, GL_CLAMP_TO_EDGE);
    glTexParameteri(target, GL_TEXTURE_WRAP_T, GL_CLAMP_TO_EDGE);
}
} // namespace

Compositor &Compositor::Instance()
{
    static Compositor compositor;
    return compositor;
}

Compositor::Compositor()
{
    for (auto &source : sources_) source.owner = this;
    worker_ = std::thread(&Compositor::Run, this);
}

Compositor::~Compositor()
{
    // Release all EGL/native objects on their owner thread before joining it.
    Submit([](Compositor &engine) { return engine.Release(); }).wait();
    {
        std::lock_guard<std::mutex> guard(mutex_);
        stopping_ = true;
    }
    condition_.notify_one();
    if (worker_.joinable()) worker_.join();
}

std::future<Result> Compositor::Submit(std::function<Result(Compositor &)> operation)
{
    auto task = std::make_shared<std::packaged_task<Result()>>([this, operation = std::move(operation)]() {
        try {
            return operation(*this);
        } catch (const std::exception &error) {
            RememberError(error.what());
            throw;
        }
    });
    auto future = task->get_future();
    {
        std::lock_guard<std::mutex> guard(mutex_);
        jobs_.emplace_back([task]() { (*task)(); });
    }
    condition_.notify_one();
    return future;
}

void Compositor::OnFrame(void *context)
{
    auto *source = static_cast<Source *>(context);
    if (!source || !source->accepting.load(std::memory_order_acquire)) return;
    // NativeImage forbids calling its APIs in this callback. Only wake the EGL thread.
    {
        std::lock_guard<std::mutex> guard(source->owner->mutex_);
        source->pending.store(true, std::memory_order_release);
    }
    source->owner->condition_.notify_one();
}

int64_t Compositor::NowNs()
{
    return std::chrono::duration_cast<std::chrono::nanoseconds>(
        std::chrono::steady_clock::now().time_since_epoch()).count();
}

void Compositor::Run()
{
    for (;;) {
        std::function<void()> job;
        {
            std::unique_lock<std::mutex> lock(mutex_);
            condition_.wait(lock, [this]() {
                return stopping_ || !jobs_.empty() || sources_[0].pending.load() || sources_[1].pending.load();
            });
            if (stopping_) return;
            if (!jobs_.empty()) {
                job = std::move(jobs_.front());
                jobs_.pop_front();
            }
        }
        if (job) job();
        if (!initialized_) continue;
        try {
            bool newFrame = UpdateSources();
            if (newFrame || dirty_) Render(newFrame);
        } catch (const std::exception &error) {
            dirty_ = false;
            RememberError(error.what());
        }
    }
}

void Compositor::RememberError(const std::string &message)
{
    error_ = message;
    OH_LOG_Print(LOG_APP, LOG_ERROR, 0xD004201, "SplitLensGL", "%{public}s", message.c_str());
}

void Compositor::EnsureInitialized() const
{
    Check(initialized_, "Compositor is not initialized");
}

void Compositor::MakeCurrent(EGLSurface surface)
{
    Check(eglMakeCurrent(display_, surface, surface, context_) == EGL_TRUE,
        "Could not make compositor EGL context current: " + std::to_string(eglGetError()));
}

GLuint Compositor::CreateProgram()
{
    GLuint vertex = Compile(GL_VERTEX_SHADER, VERTEX_SHADER);
    GLuint fragment = 0;
    try { fragment = Compile(GL_FRAGMENT_SHADER, FRAGMENT_SHADER); }
    catch (...) { glDeleteShader(vertex); throw; }
    GLuint program = glCreateProgram();
    glAttachShader(program, vertex);
    glAttachShader(program, fragment);
    glBindAttribLocation(program, 0, "aPosition");
    glLinkProgram(program);
    glDeleteShader(vertex);
    glDeleteShader(fragment);
    GLint okay = 0;
    glGetProgramiv(program, GL_LINK_STATUS, &okay);
    if (!okay) {
        char message[2048] {};
        glGetProgramInfoLog(program, sizeof(message), nullptr, message);
        glDeleteProgram(program);
        throw std::runtime_error(std::string("Compositor program linking failed: ") + message);
    }
    return program;
}

void Compositor::CreateTarget(Target &target, const std::string &surfaceId, int width, int height, bool recording)
{
    CheckSize(width, height);
    size_t consumed = 0;
    uint64_t id = std::stoull(surfaceId, &consumed);
    Check(consumed == surfaceId.size() && id != 0, "Invalid output surface ID");
    Check(OH_NativeWindow_CreateNativeWindowFromSurfaceId(id, &target.window) == 0 && target.window,
        "The output surface is unavailable");
    try {
        Check(OH_NativeWindow_NativeWindowHandleOpt(target.window, SET_BUFFER_GEOMETRY, width, height) == 0,
            "Could not configure output surface dimensions");
        // EGL produces raw RGBA. The AVRecorder input must be SURFACE_YUV (raw input), never ES.
        // Hardware acceptance of RGBA is verified with an encoded-and-decoded device test.
        Check(OH_NativeWindow_NativeWindowHandleOpt(target.window, SET_FORMAT,
            static_cast<int32_t>(NATIVEBUFFER_PIXEL_FMT_RGBA_8888)) == 0, "Output surface does not accept RGBA");
        // Bound time spent in eglSwapBuffers if the recorder/window stops consuming buffers.
        OH_NativeWindow_NativeWindowHandleOpt(target.window, SET_TIMEOUT, recording ? 250 : 100);
        target.surface = eglCreateWindowSurface(display_, config_, reinterpret_cast<EGLNativeWindowType>(target.window), nullptr);
        Check(target.surface != EGL_NO_SURFACE,
            "EGL cannot render into this output surface: " + std::to_string(eglGetError()));
        target.width = width;
        target.height = height;
    } catch (...) {
        DestroyTarget(target);
        throw;
    }
}

void Compositor::DestroyTarget(Target &target)
{
    if (target.surface != EGL_NO_SURFACE && display_ != EGL_NO_DISPLAY) eglDestroySurface(display_, target.surface);
    if (target.window) OH_NativeWindow_DestroyNativeWindow(target.window);
    target = Target {};
}

Result Compositor::Initialize(const std::string &surfaceId, int width, int height)
{
    CheckSize(width, height);
    Check(!initialized_, "Compositor is already initialized; release it before reconnecting surfaces");
    error_.clear();
    try {
        display_ = eglGetDisplay(EGL_DEFAULT_DISPLAY);
        Check(display_ != EGL_NO_DISPLAY && eglInitialize(display_, nullptr, nullptr), "EGL is unavailable on this device");
        const EGLint configAttributes[] = {
            EGL_RENDERABLE_TYPE, EGL_OPENGL_ES2_BIT,
            EGL_SURFACE_TYPE, EGL_WINDOW_BIT | EGL_PBUFFER_BIT,
            EGL_RED_SIZE, 8, EGL_GREEN_SIZE, 8, EGL_BLUE_SIZE, 8, EGL_ALPHA_SIZE, 8, EGL_NONE
        };
        EGLint count = 0;
        Check(eglChooseConfig(display_, configAttributes, &config_, 1, &count) && count > 0,
            "No compatible EGL RGBA configuration");
        const EGLint contextAttributes[] = {EGL_CONTEXT_CLIENT_VERSION, 2, EGL_NONE};
        context_ = eglCreateContext(display_, config_, EGL_NO_CONTEXT, contextAttributes);
        Check(context_ != EGL_NO_CONTEXT, "Could not create compositor EGL context");
        const EGLint pbufferAttributes[] = {EGL_WIDTH, 1, EGL_HEIGHT, 1, EGL_NONE};
        offscreen_ = eglCreatePbufferSurface(display_, config_, pbufferAttributes);
        Check(offscreen_ != EGL_NO_SURFACE, "Could not create compositor offscreen surface");
        MakeCurrent(offscreen_);
        const auto *extensions = reinterpret_cast<const char *>(glGetString(GL_EXTENSIONS));
        Check(extensions && std::strstr(extensions, "GL_OES_EGL_image_external"),
            "This GPU cannot sample camera surface textures");
        program_ = CreateProgram();
        const GLfloat vertices[] = {-1, -1, 1, -1, -1, 1, 1, 1};
        glGenBuffers(1, &vertexBuffer_);
        glBindBuffer(GL_ARRAY_BUFFER, vertexBuffer_);
        glBufferData(GL_ARRAY_BUFFER, sizeof(vertices), vertices, GL_STATIC_DRAW);
        for (auto &source : sources_) {
            source.matrix.fill(0);
            source.matrix[0] = source.matrix[5] = source.matrix[10] = source.matrix[15] = 1;
            glGenTextures(1, &source.externalTexture);
            ConfigureTexture(GL_TEXTURE_EXTERNAL_OES, source.externalTexture);
            glGenTextures(1, &source.testTexture);
            ConfigureTexture(GL_TEXTURE_2D, source.testTexture);
            const uint8_t empty[] = {0, 0, 0, 255};
            glTexImage2D(GL_TEXTURE_2D, 0, GL_RGBA, 1, 1, 0, GL_RGBA, GL_UNSIGNED_BYTE, empty);
            source.image = OH_NativeImage_Create(source.externalTexture, GL_TEXTURE_EXTERNAL_OES);
            Check(source.image != nullptr, "Native camera image surfaces are unavailable");
            // API 17 (also the app's installation minimum): consume the newest buffer when callbacks coalesce.
            Check(OH_NativeImage_SetDropBufferMode(source.image, true) == 0,
                "Camera surface cannot use low-latency frame consumption");
            Check(OH_ConsumerSurface_SetDefaultSize(source.image, source.width, source.height) == 0,
                "Could not set camera surface dimensions");
            source.accepting.store(true, std::memory_order_release);
            OH_OnFrameAvailableListener listener {&source, OnFrame};
            Check(OH_NativeImage_SetOnFrameAvailableListener(source.image, listener) == 0,
                "Could not register camera frame listener");
        }
        if (!surfaceId.empty()) CreateTarget(preview_, surfaceId, width, height, false);
        width_ = width;
        height_ = height;
        initialized_ = true;
        dirty_ = true;
        recordedFrames_ = 0;
        lastRecordTimestamp_ = 0;
        Result result;
        uint64_t frontId = 0;
        uint64_t backId = 0;
        Check(OH_NativeImage_GetSurfaceId(sources_[0].image, &frontId) == 0 && frontId != 0 &&
            OH_NativeImage_GetSurfaceId(sources_[1].image, &backId) == 0 && backId != 0,
            "Could not resolve camera input surface IDs");
        result.frontSurfaceId = std::to_string(frontId);
        result.backSurfaceId = std::to_string(backId);
        CheckGl("initialize");
        return result;
    } catch (...) {
        Release();
        throw;
    }
}

Result Compositor::Resize(int width, int height)
{
    EnsureInitialized();
    CheckSize(width, height);
    Check(recording_.surface == EGL_NO_SURFACE, "Cannot change output size while recording");
    if (preview_.window) {
        Check(OH_NativeWindow_NativeWindowHandleOpt(preview_.window, SET_BUFFER_GEOMETRY, width, height) == 0,
            "Could not resize preview surface");
        preview_.width = width;
        preview_.height = height;
    }
    width_ = width;
    height_ = height;
    dirty_ = true;
    return {};
}

Result Compositor::SetLayout(Layout layout)
{
    Check(layout.mode >= 0 && layout.mode <= 5, "Unknown layout mode");
    layout.ratio = std::clamp(layout.ratio, 0.2f, 0.8f);
    layout.pipX = std::clamp(layout.pipX, 0.0f, 1.0f);
    layout.pipY = std::clamp(layout.pipY, 0.0f, 1.0f);
    layout.pipSize = std::clamp(layout.pipSize, 0.15f, 0.75f);
    layout.border = std::clamp(layout.border, 0.0f, 64.0f);
    layout_ = layout;
    dirty_ = true;
    return {};
}

Result Compositor::SetSourceTransform(int front, int back)
{
    Check((front == 0 || front == 90 || front == 180 || front == 270) &&
        (back == 0 || back == 90 || back == 180 || back == 270), "Rotation must be 0, 90, 180 or 270 degrees");
    sources_[0].rotation = front;
    sources_[1].rotation = back;
    dirty_ = true;
    return {};
}

Result Compositor::SetInputSize(int frontWidth, int frontHeight, int backWidth, int backHeight)
{
    CheckSize(frontWidth, frontHeight);
    CheckSize(backWidth, backHeight);
    const int widths[] = {frontWidth, backWidth};
    const int heights[] = {frontHeight, backHeight};
    for (size_t i = 0; i < sources_.size(); ++i) {
        sources_[i].width = widths[i];
        sources_[i].height = heights[i];
        if (sources_[i].image) {
            Check(OH_ConsumerSurface_SetDefaultSize(sources_[i].image, widths[i], heights[i]) == 0,
                "Could not set camera input profile dimensions");
        }
    }
    dirty_ = true;
    return {};
}

Result Compositor::SetRecordingSurface(const std::string &surfaceId, int width, int height)
{
    EnsureInitialized();
    Check(recording_.surface == EGL_NO_SURFACE, "A recording surface is already attached");
    Check(width == width_ && height == height_, "Recording size must match the composition canvas");
    Check(Fresh(sources_[0]) && Fresh(sources_[1]), "Both cameras must provide live frames before recording");
    Check((!sources_[0].testFrame && !sources_[1].testFrame) || preview_.surface == EGL_NO_SURFACE,
        "Test frames cannot be recorded in a production preview session");
    CreateTarget(recording_, surfaceId, width, height, true);
    recordedFrames_ = 0;
    lastRecordTimestamp_ = 0;
    recordedSourceFrames_ = {sources_[0].frames, sources_[1].frames};
    error_.clear();
    // First encoded frame is the next real camera update, after AVRecorder.start().
    return {};
}

Result Compositor::ClearRecordingSurface()
{
    if (context_ != EGL_NO_CONTEXT && offscreen_ != EGL_NO_SURFACE) MakeCurrent(offscreen_);
    DestroyTarget(recording_);
    return {};
}

bool Compositor::UpdateSources()
{
    bool updated = false;
    MakeCurrent(offscreen_);
    for (auto &source : sources_) {
        if (!source.pending.exchange(false, std::memory_order_acq_rel) || !source.image) continue;
        int32_t result = OH_NativeImage_UpdateSurfaceImage(source.image);
        if (result != 0) {
            RememberError("Camera texture update failed: " + std::to_string(result));
            continue;
        }
        Check(OH_NativeImage_GetTransformMatrixV2(source.image, source.matrix.data()) == 0,
            "Camera buffer transform is unavailable");
        source.timestamp = OH_NativeImage_GetTimestamp(source.image);
        source.arrival = NowNs();
        source.hasFrame = true;
        source.testFrame = false;
        ++source.frames;
        updated = true;
    }
    return updated;
}

bool Compositor::Fresh(const Source &source) const
{
    return source.hasFrame && source.arrival > 0 && NowNs() - source.arrival <= MAX_FRAME_AGE_NS;
}

void Compositor::Draw(int width, int height, int source)
{
    glViewport(0, 0, width, height);
    glDisable(GL_BLEND);
    glDisable(GL_DEPTH_TEST);
    glDisable(GL_SCISSOR_TEST);
    glUseProgram(program_);
    glBindBuffer(GL_ARRAY_BUFFER, vertexBuffer_);
    glEnableVertexAttribArray(0);
    glVertexAttribPointer(0, 2, GL_FLOAT, GL_FALSE, 0, nullptr);
    auto integer = [this](const char *name, GLint value) { glUniform1i(glGetUniformLocation(program_, name), value); };
    auto scalar = [this](const char *name, float value) { glUniform1f(glGetUniformLocation(program_, name), value); };
    auto pair = [this](const char *name, float x, float y) { glUniform2f(glGetUniformLocation(program_, name), x, y); };
    const char *samplers[] = {"uFront", "uBack"};
    const char *testSamplers[] = {"uFrontTest", "uBackTest"};
    const char *matrices[] = {"uFrontMatrix", "uBackMatrix"};
    const char *sizes[] = {"uFrontSize", "uBackSize"};
    const char *rotations[] = {"uFrontRotation", "uBackRotation"};
    const char *hasFrames[] = {"uFrontHasFrame", "uBackHasFrame"};
    const char *isTests[] = {"uFrontIsTest", "uBackIsTest"};
    for (size_t i = 0; i < sources_.size(); ++i) {
        glActiveTexture(GL_TEXTURE0 + i);
        glBindTexture(GL_TEXTURE_EXTERNAL_OES, sources_[i].externalTexture);
        integer(samplers[i], i);
        glActiveTexture(GL_TEXTURE2 + i);
        glBindTexture(GL_TEXTURE_2D, sources_[i].testTexture);
        integer(testSamplers[i], i + 2);
        glUniformMatrix4fv(glGetUniformLocation(program_, matrices[i]), 1, GL_FALSE, sources_[i].matrix.data());
        pair(sizes[i], sources_[i].width, sources_[i].height);
        integer(rotations[i], sources_[i].rotation);
        integer(hasFrames[i], sources_[i].hasFrame);
        integer(isTests[i], sources_[i].testFrame);
    }
    pair("uOutputSize", width, height);
    integer("uMirrorFront", layout_.mirrorFront);
    integer("uMode", layout_.mode);
    integer("uSource", source);
    scalar("uRatio", layout_.ratio);
    integer("uSwapped", layout_.swapped);
    pair("uPipPosition", layout_.pipX, layout_.pipY);
    scalar("uPipSize", layout_.pipSize);
    scalar("uBorder", layout_.border);
    uint32_t color = layout_.borderColor;
    glUniform4f(glGetUniformLocation(program_, "uBorderColor"),
        ((color >> 16) & 255) / 255.0f, ((color >> 8) & 255) / 255.0f, (color & 255) / 255.0f,
        ((color >> 24) & 255) / 255.0f);
    glDrawArrays(GL_TRIANGLE_STRIP, 0, 4);
    CheckGl("draw");
}

void Compositor::Render(bool newFrame)
{
    dirty_ = false;
    glBindFramebuffer(GL_FRAMEBUFFER, 0);
    if (preview_.surface != EGL_NO_SURFACE) {
        MakeCurrent(preview_.surface);
        Draw(preview_.width, preview_.height, 0);
        Check(eglSwapBuffers(display_, preview_.surface),
            "Preview surface stopped accepting frames: " + std::to_string(eglGetError()));
    }
    if (newFrame && recording_.surface != EGL_NO_SURFACE &&
        sources_[0].frames > recordedSourceFrames_[0] && sources_[1].frames > recordedSourceFrames_[1]) {
        if (!Fresh(sources_[0]) || !Fresh(sources_[1]) ||
            std::abs(sources_[0].arrival - sources_[1].arrival) > MAX_FRAME_SKEW_NS) {
            RememberError("A camera stopped delivering synchronized frames; recording output paused");
        } else {
            // Both targets use the same sources and layout in this serial worker turn.
            int64_t timestamp = std::max(sources_[0].timestamp, sources_[1].timestamp);
            if (timestamp <= 0) timestamp = NowNs();
            if (timestamp > lastRecordTimestamp_) {
                MakeCurrent(recording_.surface);
                Draw(recording_.width, recording_.height, 0);
                Check(OH_NativeWindow_NativeWindowHandleOpt(recording_.window, SET_UI_TIMESTAMP,
                    static_cast<uint64_t>(timestamp)) == 0, "Cannot assign a recording frame timestamp");
                Check(eglSwapBuffers(display_, recording_.surface),
                    "Recorder stopped accepting composed frames: " + std::to_string(eglGetError()));
                lastRecordTimestamp_ = timestamp;
                recordedSourceFrames_ = {sources_[0].frames, sources_[1].frames};
                ++recordedFrames_;
            }
        }
    }
    MakeCurrent(offscreen_);
}

Result Compositor::Snapshot(int source)
{
    EnsureInitialized();
    Check(source >= 0 && source <= 2, "Snapshot source must be 0, 1 or 2");
    UpdateSources();
    return CaptureCurrent(source);
}

Result Compositor::SnapshotPair()
{
    EnsureInitialized();
    UpdateSources();
    Check(Fresh(sources_[0]) && Fresh(sources_[1]), "Both cameras must provide recent frames before a photo can be taken");
    Check(std::abs(sources_[0].arrival - sources_[1].arrival) <= MAX_FRAME_SKEW_NS,
        "The camera frames are too far apart to save as a pair");
    // No NativeImage updates occur between these readbacks: both sample the same captured pair.
    Result result = CaptureCurrent(1);
    result.second = std::make_shared<Result>(CaptureCurrent(2));
    return result;
}

Result Compositor::CaptureCurrent(int source)
{
    if (source == 0) {
        Check(Fresh(sources_[0]) && Fresh(sources_[1]), "Both cameras must provide recent frames before a photo can be taken");
        Check(std::abs(sources_[0].arrival - sources_[1].arrival) <= MAX_FRAME_SKEW_NS,
            "The camera frames are too far apart to combine");
    } else {
        Check(Fresh(sources_[source - 1]), "The requested camera has no recent frame");
    }
    Result result;
    result.width = width_;
    result.height = height_;
    if (source != 0) {
        auto &input = sources_[source - 1];
        bool transpose = input.rotation == 90 || input.rotation == 270;
        result.width = transpose ? input.height : input.width;
        result.height = transpose ? input.width : input.height;
    }
    MakeCurrent(offscreen_);
    GLuint texture = 0;
    GLuint framebuffer = 0;
    glGenTextures(1, &texture);
    ConfigureTexture(GL_TEXTURE_2D, texture);
    glTexImage2D(GL_TEXTURE_2D, 0, GL_RGBA, result.width, result.height, 0, GL_RGBA, GL_UNSIGNED_BYTE, nullptr);
    glGenFramebuffers(1, &framebuffer);
    glBindFramebuffer(GL_FRAMEBUFFER, framebuffer);
    glFramebufferTexture2D(GL_FRAMEBUFFER, GL_COLOR_ATTACHMENT0, GL_TEXTURE_2D, texture, 0);
    try {
        Check(glCheckFramebufferStatus(GL_FRAMEBUFFER) == GL_FRAMEBUFFER_COMPLETE,
            "GPU cannot allocate this photo size");
        Draw(result.width, result.height, source);
        result.pixels.resize(static_cast<size_t>(result.width) * result.height * 4);
        glPixelStorei(GL_PACK_ALIGNMENT, 1);
        glReadPixels(0, 0, result.width, result.height, GL_RGBA, GL_UNSIGNED_BYTE, result.pixels.data());
        CheckGl("snapshot readback");
        // OpenGL readback is bottom-up; ImageKit receives top-left tightly packed RGBA.
        size_t rowSize = static_cast<size_t>(result.width) * 4;
        for (int y = 0; y < result.height / 2; ++y) {
            auto top = result.pixels.begin() + y * rowSize;
            auto bottom = result.pixels.begin() + (result.height - 1 - y) * rowSize;
            std::swap_ranges(top, top + rowSize, bottom);
        }
    } catch (...) {
        glBindFramebuffer(GL_FRAMEBUFFER, 0);
        glDeleteFramebuffers(1, &framebuffer);
        glDeleteTextures(1, &texture);
        throw;
    }
    glBindFramebuffer(GL_FRAMEBUFFER, 0);
    glDeleteFramebuffers(1, &framebuffer);
    glDeleteTextures(1, &texture);
    return result;
}

Result Compositor::Status() const
{
    Result result;
    result.initialized = initialized_;
    result.frontFrames = sources_[0].frames;
    result.backFrames = sources_[1].frames;
    result.recordedFrames = recordedFrames_;
    result.frontAgeMs = sources_[0].arrival > 0 ? (NowNs() - sources_[0].arrival) / 1'000'000.0 : -1;
    result.backAgeMs = sources_[1].arrival > 0 ? (NowNs() - sources_[1].arrival) / 1'000'000.0 : -1;
    result.testFrames = sources_[0].testFrame || sources_[1].testFrame;
    result.error = error_;
    return result;
}

Result Compositor::InjectTestFrame(int source, std::vector<uint8_t> pixels, int width, int height)
{
    EnsureInitialized();
    Check(source == 1 || source == 2, "Test input source must be 1 or 2");
    CheckSize(width, height);
    Check(pixels.size() == static_cast<size_t>(width) * height * 4, "Test buffer size does not match RGBA dimensions");
    Check(preview_.surface == EGL_NO_SURFACE, "Frame injection is restricted to offscreen test sessions");
    MakeCurrent(offscreen_);
    auto &input = sources_[source - 1];
    ConfigureTexture(GL_TEXTURE_2D, input.testTexture);
    glPixelStorei(GL_UNPACK_ALIGNMENT, 1);
    glTexImage2D(GL_TEXTURE_2D, 0, GL_RGBA, width, height, 0, GL_RGBA, GL_UNSIGNED_BYTE, pixels.data());
    CheckGl("test frame upload");
    input.width = width;
    input.height = height;
    input.hasFrame = true;
    input.testFrame = true;
    input.arrival = input.timestamp = NowNs();
    ++input.frames;
    dirty_ = true;
    // Test recording can be exercised without sending synthetic frames to CameraKit.
    Render(true);
    return {};
}

Result Compositor::Release()
{
    for (auto &source : sources_) {
        source.accepting.store(false, std::memory_order_release);
        if (source.image) OH_NativeImage_UnsetOnFrameAvailableListener(source.image);
    }
    bool current = context_ != EGL_NO_CONTEXT && offscreen_ != EGL_NO_SURFACE &&
        eglMakeCurrent(display_, offscreen_, offscreen_, context_) == EGL_TRUE;
    DestroyTarget(recording_);
    DestroyTarget(preview_);
    for (auto &source : sources_) {
        if (source.image) OH_NativeImage_Destroy(&source.image);
        if (current && source.externalTexture) glDeleteTextures(1, &source.externalTexture);
        if (current && source.testTexture) glDeleteTextures(1, &source.testTexture);
        source.externalTexture = source.testTexture = 0;
        source.pending.store(false);
        source.hasFrame = source.testFrame = false;
        source.frames = 0;
        source.arrival = source.timestamp = 0;
    }
    if (current && program_) glDeleteProgram(program_);
    if (current && vertexBuffer_) glDeleteBuffers(1, &vertexBuffer_);
    program_ = vertexBuffer_ = 0;
    if (display_ != EGL_NO_DISPLAY) {
        eglMakeCurrent(display_, EGL_NO_SURFACE, EGL_NO_SURFACE, EGL_NO_CONTEXT);
        if (offscreen_ != EGL_NO_SURFACE) eglDestroySurface(display_, offscreen_);
        if (context_ != EGL_NO_CONTEXT) eglDestroyContext(display_, context_);
        eglTerminate(display_);
    }
    display_ = EGL_NO_DISPLAY;
    context_ = EGL_NO_CONTEXT;
    offscreen_ = EGL_NO_SURFACE;
    config_ = nullptr;
    initialized_ = dirty_ = false;
    width_ = height_ = 0;
    return {};
}
} // namespace splitlens
