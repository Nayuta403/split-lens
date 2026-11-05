#ifndef SPLIT_LENS_COMPOSITOR_H
#define SPLIT_LENS_COMPOSITOR_H

#include <EGL/egl.h>
#include <GLES3/gl3.h>
#include <native_image/native_image.h>
#include <native_window/external_window.h>
#include <array>
#include <atomic>
#include <condition_variable>
#include <cstdint>
#include <deque>
#include <functional>
#include <future>
#include <mutex>
#include <string>
#include <thread>
#include <vector>

namespace splitlens {

struct Layout {
    int mode = 0;
    float ratio = 0.5f;
    bool swapped = false;
    float pipX = 0.62f;
    float pipY = 0.06f;
    float pipSize = 0.32f;
    float border = 2.0f;
    uint32_t borderColor = 0xffffffff;
    bool mirrorFront = true;
};

struct Result {
    std::string frontSurfaceId;
    std::string backSurfaceId;
    std::vector<uint8_t> pixels;
    int width = 0;
    int height = 0;
    bool initialized = false;
    uint64_t frontFrames = 0;
    uint64_t backFrames = 0;
    uint64_t recordedFrames = 0;
    double frontAgeMs = -1;
    double backAgeMs = -1;
    bool testFrames = false;
    std::string error;
    std::shared_ptr<Result> second;
};

class Compositor {
public:
    static Compositor &Instance();
    // Queue insertion occurs on the JS thread, not in napi_async_work: calls retain their order.
    std::future<Result> Submit(std::function<Result(Compositor &)> operation);
    Result Initialize(const std::string &surfaceId, int width, int height);
    Result Resize(int width, int height);
    Result SetLayout(Layout layout);
    Result SetSourceTransform(int front, int back);
    Result SetInputSize(int frontWidth, int frontHeight, int backWidth, int backHeight);
    Result SetRecordingSurface(const std::string &surfaceId, int width, int height);
    Result ClearRecordingSurface();
    Result Snapshot(int source);
    Result SnapshotPair();
    Result Status() const;
    Result InjectTestFrame(int source, std::vector<uint8_t> pixels, int width, int height);
    Result BeginOffscreenTests();
    Result TestNv12Output();
    Result TestPreviewOutput(int width, int height);
    Result InjectSurfaceTestFrame(int source, const std::vector<uint8_t> &pixels, int width, int height);
    Result Release();

private:
    struct Source {
        Compositor *owner = nullptr;
        OH_NativeImage *image = nullptr;
        GLuint externalTexture = 0;
        GLuint testTexture = 0;
        std::atomic<bool> pending {false};
        std::atomic<bool> accepting {false};
        bool hasFrame = false;
        bool testFrame = false;
        int width = 1280;
        int height = 720;
        int rotation = 0;
        uint64_t frames = 0;
        int64_t timestamp = 0;
        int64_t arrival = 0;
        std::array<float, 16> matrix {};
    };

    struct Target {
        OHNativeWindow *window = nullptr;
        EGLSurface surface = EGL_NO_SURFACE;
        int width = 0;
        int height = 0;
        uint64_t usage = 0;
    };

    Compositor();
    ~Compositor();
    Compositor(const Compositor &) = delete;
    Compositor &operator=(const Compositor &) = delete;
    static void OnFrame(void *context);
    static int64_t NowNs();
    static GLuint CreateProgram();
    void Run();
    void EnsureInitialized() const;
    void MakeCurrent(EGLSurface surface);
    void CreateTarget(Target &target, const std::string &surfaceId, int width, int height, bool recording);
    void DestroyTarget(Target &target);
    bool UpdateSources();
    void Draw(int width, int height, int source, bool preview = false);
    void DrawPreview();
    void Render(bool newFrame);
    void RecordNv12(int64_t timestamp);
    bool Fresh(const Source &source) const;
    Result CaptureCurrent(int source);
    void RememberError(const std::string &message);

    std::mutex mutex_;
    std::condition_variable condition_;
    std::deque<std::function<void()>> jobs_;
    bool stopping_ = false;
    std::thread worker_;
    std::array<Source, 2> sources_;
    EGLDisplay display_ = EGL_NO_DISPLAY;
    EGLConfig config_ = nullptr;
    EGLContext context_ = EGL_NO_CONTEXT;
    EGLSurface offscreen_ = EGL_NO_SURFACE;
    Target preview_;
    Target recording_;
    GLuint program_ = 0;
    GLuint vertexBuffer_ = 0;
    GLuint recordingTexture_ = 0;
    GLuint recordingFramebuffer_ = 0;
    std::vector<uint8_t> recordingReadback_;
    bool initialized_ = false;
    bool dirty_ = false;
    int width_ = 0;
    int height_ = 0;
    Layout layout_;
    uint64_t recordedFrames_ = 0;
    int64_t lastRecordTimestamp_ = 0;
    std::array<uint64_t, 2> recordedSourceFrames_ {};
    std::string error_;
};
} // namespace splitlens
#endif
