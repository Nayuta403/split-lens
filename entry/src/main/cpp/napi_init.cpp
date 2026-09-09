#include "compositor.h"
#include "tests/gpu_test_runner.h"
#include <napi/native_api.h>
#include <cmath>
#include <cstring>
#include <memory>
#include <stdexcept>
#include <utility>

namespace splitlens {
namespace {
enum class ReturnType { NOTHING, SURFACES, FRAME, PAIR, STATUS };

void NapiCheck(napi_status status, const char *message)
{
    if (status != napi_ok) throw std::runtime_error(message);
}

struct Arguments {
    napi_env env;
    std::array<napi_value, 10> values {};
    size_t count = 10;

    Arguments(napi_env environment, napi_callback_info info, size_t minimum) : env(environment)
    {
        NapiCheck(napi_get_cb_info(env, info, &count, values.data(), nullptr, nullptr), "Cannot read native arguments");
        if (count < minimum) throw std::invalid_argument("Missing required native compositor arguments");
    }

    double Number(size_t index) const
    {
        double number = 0;
        NapiCheck(napi_get_value_double(env, values[index], &number), "Expected a numeric compositor argument");
        if (!std::isfinite(number)) throw std::invalid_argument("Compositor arguments must be finite");
        return number;
    }

    int Integer(size_t index, int low, int high) const
    {
        double value = Number(index);
        if (value != std::floor(value) || value < low || value > high) {
            throw std::invalid_argument("Compositor integer argument is outside the accepted range");
        }
        return static_cast<int>(value);
    }

    bool Boolean(size_t index) const
    {
        bool value = false;
        NapiCheck(napi_get_value_bool(env, values[index], &value), "Expected a boolean compositor argument");
        return value;
    }

    std::string String(size_t index) const
    {
        size_t length = 0;
        NapiCheck(napi_get_value_string_utf8(env, values[index], nullptr, 0, &length), "Expected a surface ID string");
        if (length > 32) throw std::invalid_argument("Surface ID is too long");
        std::string text(length + 1, '\0');
        NapiCheck(napi_get_value_string_utf8(env, values[index], text.data(), text.size(), &length), "Cannot read surface ID");
        text.resize(length);
        for (char character : text) {
            if (character < '0' || character > '9') throw std::invalid_argument("Surface ID must contain decimal digits");
        }
        return text;
    }
};

napi_value Undefined(napi_env env)
{
    napi_value result = nullptr;
    napi_get_undefined(env, &result);
    return result;
}

napi_value String(napi_env env, const std::string &text)
{
    napi_value result = nullptr;
    NapiCheck(napi_create_string_utf8(env, text.c_str(), text.size(), &result), "Cannot create string result");
    return result;
}

void Property(napi_env env, napi_value object, const char *name, napi_value value)
{
    NapiCheck(napi_set_named_property(env, object, name, value), "Cannot create native result property");
}

void NumberProperty(napi_env env, napi_value object, const char *name, double value)
{
    napi_value number = nullptr;
    NapiCheck(napi_create_double(env, value, &number), "Cannot create numeric native result");
    Property(env, object, name, number);
}

void BooleanProperty(napi_env env, napi_value object, const char *name, bool value)
{
    napi_value boolean = nullptr;
    NapiCheck(napi_get_boolean(env, value, &boolean), "Cannot create boolean native result");
    Property(env, object, name, boolean);
}

napi_value FrameObject(napi_env env, const Result &result)
{
    napi_value object = nullptr;
    napi_value buffer = nullptr;
    void *destination = nullptr;
    NapiCheck(napi_create_object(env, &object), "Cannot create photo result");
    NapiCheck(napi_create_arraybuffer(env, result.pixels.size(), &destination, &buffer), "Cannot allocate photo buffer");
    if (!result.pixels.empty()) std::memcpy(destination, result.pixels.data(), result.pixels.size());
    Property(env, object, "data", buffer);
    NumberProperty(env, object, "width", result.width);
    NumberProperty(env, object, "height", result.height);
    return object;
}

napi_value Convert(napi_env env, const Result &result, ReturnType type)
{
    if (type == ReturnType::NOTHING) return Undefined(env);
    if (type == ReturnType::FRAME) return FrameObject(env, result);
    napi_value object = nullptr;
    NapiCheck(napi_create_object(env, &object), "Cannot allocate native result");
    if (type == ReturnType::SURFACES) {
        Property(env, object, "frontSurfaceId", String(env, result.frontSurfaceId));
        Property(env, object, "backSurfaceId", String(env, result.backSurfaceId));
    } else if (type == ReturnType::PAIR) {
        if (!result.second) throw std::runtime_error("Photo pair is incomplete");
        Property(env, object, "front", FrameObject(env, result));
        Property(env, object, "back", FrameObject(env, *result.second));
    } else {
        BooleanProperty(env, object, "initialized", result.initialized);
        NumberProperty(env, object, "frontFrames", result.frontFrames);
        NumberProperty(env, object, "backFrames", result.backFrames);
        NumberProperty(env, object, "recordedFrames", result.recordedFrames);
        NumberProperty(env, object, "frontAgeMs", result.frontAgeMs);
        NumberProperty(env, object, "backAgeMs", result.backAgeMs);
        BooleanProperty(env, object, "testFrames", result.testFrames);
        Property(env, object, "error", String(env, result.error));
    }
    return object;
}

struct AsyncOperation {
    napi_async_work work = nullptr;
    napi_deferred deferred = nullptr;
    std::future<Result> future;
    Result result;
    ReturnType type = ReturnType::NOTHING;
    std::string error;
    bool gpuTests = false;
    std::string testReport;
};

void Execute(napi_env, void *data)
{
    auto *operation = static_cast<AsyncOperation *>(data);
    try {
        if (operation->gpuTests) operation->testReport = splitlens::RunGpuTests();
        else operation->result = operation->future.get();
    }
    catch (const std::exception &error) { operation->error = error.what(); }
    catch (...) { operation->error = "Unknown compositor worker failure"; }
}

void Complete(napi_env env, napi_status status, void *data)
{
    std::unique_ptr<AsyncOperation> operation(static_cast<AsyncOperation *>(data));
    if (status != napi_ok && operation->error.empty()) operation->error = "Native compositor operation was cancelled";
    if (operation->error.empty()) {
        try {
            napi_value result = operation->gpuTests ? String(env, operation->testReport) :
                Convert(env, operation->result, operation->type);
            napi_resolve_deferred(env, operation->deferred, result);
        } catch (const std::exception &error) {
            operation->error = error.what();
        }
    }
    if (!operation->error.empty()) {
        napi_value message = nullptr;
        napi_value error = nullptr;
        napi_create_string_utf8(env, operation->error.c_str(), operation->error.size(), &message);
        napi_create_error(env, nullptr, message, &error);
        napi_reject_deferred(env, operation->deferred, error);
    }
    napi_delete_async_work(env, operation->work);
}

napi_value Queue(napi_env env, std::function<Result(Compositor &)> task, ReturnType type)
{
    auto operation = std::make_unique<AsyncOperation>();
    napi_value promise = nullptr;
    operation->type = type;
    NapiCheck(napi_create_promise(env, &operation->deferred, &promise), "Cannot create compositor promise");
    napi_value name = String(env, "SplitLensCompositor");
    NapiCheck(napi_create_async_work(env, nullptr, name, Execute, Complete, operation.get(), &operation->work),
        "Cannot create compositor asynchronous work");
    // Submit before libuv executes the wait: JS invocation order is preserved on the EGL worker.
    operation->future = Compositor::Instance().Submit(std::move(task));
    napi_status status = napi_queue_async_work(env, operation->work);
    if (status != napi_ok) {
        napi_delete_async_work(env, operation->work);
        throw std::runtime_error("Cannot queue compositor completion");
    }
    operation.release();
    return promise;
}

template<typename Function>
napi_value Guard(napi_env env, Function function)
{
    try { return function(); }
    catch (const std::exception &error) { napi_throw_error(env, nullptr, error.what()); }
    catch (...) { napi_throw_error(env, nullptr, "Unknown compositor argument error"); }
    return nullptr;
}

napi_value Initialize(napi_env env, napi_callback_info info)
{
    return Guard(env, [&]() {
        Arguments args(env, info, 3);
        std::string surface = args.String(0);
        int width = args.Integer(1, 1, 4096);
        int height = args.Integer(2, 1, 4096);
        return Queue(env, [surface, width, height](Compositor &engine) {
            return engine.Initialize(surface, width, height);
        }, ReturnType::SURFACES);
    });
}

napi_value Resize(napi_env env, napi_callback_info info)
{
    return Guard(env, [&]() {
        Arguments args(env, info, 2);
        int width = args.Integer(0, 1, 4096);
        int height = args.Integer(1, 1, 4096);
        return Queue(env, [width, height](Compositor &engine) { return engine.Resize(width, height); }, ReturnType::NOTHING);
    });
}

napi_value SetLayout(napi_env env, napi_callback_info info)
{
    return Guard(env, [&]() {
        Arguments args(env, info, 9);
        Layout layout;
        layout.mode = args.Integer(0, 0, 5);
        layout.ratio = args.Number(1);
        layout.swapped = args.Boolean(2);
        layout.pipX = args.Number(3);
        layout.pipY = args.Number(4);
        layout.pipSize = args.Number(5);
        layout.border = args.Number(6);
        double color = args.Number(7);
        if (color < -2147483648.0 || color > 4294967295.0) throw std::invalid_argument("Border color is outside ARGB range");
        NapiCheck(napi_get_value_uint32(env, args.values[7], &layout.borderColor), "Invalid border color");
        layout.mirrorFront = args.Boolean(8);
        Compositor::Instance().Submit([layout](Compositor &engine) { return engine.SetLayout(layout); });
        return Undefined(env);
    });
}

napi_value SetSourceTransform(napi_env env, napi_callback_info info)
{
    return Guard(env, [&]() {
        Arguments args(env, info, 2);
        int front = args.Integer(0, 0, 270);
        int back = args.Integer(1, 0, 270);
        if (front % 90 != 0 || back % 90 != 0) throw std::invalid_argument("Camera rotation must be a multiple of 90 degrees");
        Compositor::Instance().Submit([front, back](Compositor &engine) { return engine.SetSourceTransform(front, back); });
        return Undefined(env);
    });
}

napi_value SetInputSize(napi_env env, napi_callback_info info)
{
    return Guard(env, [&]() {
        Arguments args(env, info, 4);
        int fw = args.Integer(0, 1, 4096);
        int fh = args.Integer(1, 1, 4096);
        int bw = args.Integer(2, 1, 4096);
        int bh = args.Integer(3, 1, 4096);
        Compositor::Instance().Submit([fw, fh, bw, bh](Compositor &engine) { return engine.SetInputSize(fw, fh, bw, bh); });
        return Undefined(env);
    });
}

napi_value SetRecordingSurface(napi_env env, napi_callback_info info)
{
    return Guard(env, [&]() {
        Arguments args(env, info, 3);
        std::string surface = args.String(0);
        int width = args.Integer(1, 1, 4096);
        int height = args.Integer(2, 1, 4096);
        return Queue(env, [surface, width, height](Compositor &engine) {
            return engine.SetRecordingSurface(surface, width, height);
        }, ReturnType::NOTHING);
    });
}

napi_value ClearRecordingSurface(napi_env env, napi_callback_info)
{
    return Guard(env, [&]() {
        return Queue(env, [](Compositor &engine) { return engine.ClearRecordingSurface(); }, ReturnType::NOTHING);
    });
}

napi_value Snapshot(napi_env env, napi_callback_info info)
{
    return Guard(env, [&]() {
        Arguments args(env, info, 1);
        int source = args.Integer(0, 0, 2);
        return Queue(env, [source](Compositor &engine) { return engine.Snapshot(source); }, ReturnType::FRAME);
    });
}

napi_value SnapshotPair(napi_env env, napi_callback_info)
{
    return Guard(env, [&]() {
        return Queue(env, [](Compositor &engine) { return engine.SnapshotPair(); }, ReturnType::PAIR);
    });
}

napi_value GetStatus(napi_env env, napi_callback_info)
{
    return Guard(env, [&]() {
        return Queue(env, [](Compositor &engine) { return engine.Status(); }, ReturnType::STATUS);
    });
}

napi_value Release(napi_env env, napi_callback_info)
{
    return Guard(env, [&]() {
        return Queue(env, [](Compositor &engine) { return engine.Release(); }, ReturnType::NOTHING);
    });
}

napi_value InjectTestFrame(napi_env env, napi_callback_info info)
{
    return Guard(env, [&]() {
        Arguments args(env, info, 4);
        int source = args.Integer(0, 1, 2);
        int width = args.Integer(2, 1, 4096);
        int height = args.Integer(3, 1, 4096);
        void *data = nullptr;
        size_t size = 0;
        NapiCheck(napi_get_arraybuffer_info(env, args.values[1], &data, &size), "Test frame must be an ArrayBuffer");
        if (size != static_cast<size_t>(width) * height * 4) throw std::invalid_argument("Test RGBA buffer size does not match dimensions");
        auto *bytes = static_cast<uint8_t *>(data);
        std::vector<uint8_t> pixels(bytes, bytes + size);
        return Queue(env, [source, width, height, pixels = std::move(pixels)](Compositor &engine) mutable {
            return engine.InjectTestFrame(source, std::move(pixels), width, height);
        }, ReturnType::NOTHING);
    });
}
// This runner waits for compositor jobs, so it must execute on libuv rather than the EGL worker.
napi_value RunGpuTests(napi_env env, napi_callback_info)
{
    return Guard(env, [&]() -> napi_value {
#ifdef NDEBUG
        throw std::runtime_error("GPU diagnostics are only available in a debug build");
#else
        auto operation = std::make_unique<AsyncOperation>();
        operation->gpuTests = true;
        napi_value promise = nullptr;
        NapiCheck(napi_create_promise(env, &operation->deferred, &promise), "Cannot create GPU test promise");
        napi_value name = String(env, "SplitLensGpuTests");
        NapiCheck(napi_create_async_work(env, nullptr, name, Execute, Complete, operation.get(), &operation->work),
            "Cannot create GPU test worker");
        napi_status status = napi_queue_async_work(env, operation->work);
        if (status != napi_ok) {
            napi_delete_async_work(env, operation->work);
            throw std::runtime_error("Cannot queue GPU diagnostics");
        }
        operation.release();
        return promise;
#endif
    });
}
} // namespace

EXTERN_C_START
static napi_value Init(napi_env env, napi_value exports)
{
    const napi_property_descriptor properties[] = {
        {"initialize", nullptr, Initialize, nullptr, nullptr, nullptr, napi_default, nullptr},
        {"resize", nullptr, Resize, nullptr, nullptr, nullptr, napi_default, nullptr},
        {"setLayout", nullptr, SetLayout, nullptr, nullptr, nullptr, napi_default, nullptr},
        {"setSourceTransform", nullptr, SetSourceTransform, nullptr, nullptr, nullptr, napi_default, nullptr},
        {"setInputSize", nullptr, SetInputSize, nullptr, nullptr, nullptr, napi_default, nullptr},
        {"setRecordingSurface", nullptr, SetRecordingSurface, nullptr, nullptr, nullptr, napi_default, nullptr},
        {"clearRecordingSurface", nullptr, ClearRecordingSurface, nullptr, nullptr, nullptr, napi_default, nullptr},
        {"snapshot", nullptr, Snapshot, nullptr, nullptr, nullptr, napi_default, nullptr},
        {"snapshotPair", nullptr, SnapshotPair, nullptr, nullptr, nullptr, napi_default, nullptr},
        {"getStatus", nullptr, GetStatus, nullptr, nullptr, nullptr, napi_default, nullptr},
        {"release", nullptr, Release, nullptr, nullptr, nullptr, napi_default, nullptr},
        {"injectTestFrame", nullptr, InjectTestFrame, nullptr, nullptr, nullptr, napi_default, nullptr},
        {"runGpuTests", nullptr, RunGpuTests, nullptr, nullptr, nullptr, napi_default, nullptr}
    };
    napi_define_properties(env, exports, sizeof(properties) / sizeof(properties[0]), properties);
    return exports;
}
EXTERN_C_END

static napi_module module = {1, 0, nullptr, Init, "splitlens", nullptr, {0}};

extern "C" __attribute__((constructor)) void RegisterSplitLensModule()
{
    napi_module_register(&module);
}
} // namespace splitlens
