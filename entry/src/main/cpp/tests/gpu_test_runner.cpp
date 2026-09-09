// Runs on a HarmonyOS device/emulator. Synthetic inputs validate graphics only, never camera support.
#include "compositor.h"
#include "gpu_test_runner.h"
#include <array>
#include <chrono>
#include <cmath>
#include <functional>
#include <iostream>
#include <mutex>
#include <sstream>
#include <stdexcept>
#include <thread>

using splitlens::Compositor;
using splitlens::Layout;
using splitlens::Result;

namespace {
using Color = std::array<uint8_t, 4>;
constexpr Color RED {255, 0, 0, 255};
constexpr Color GREEN {0, 255, 0, 255};
constexpr Color BLUE {0, 0, 255, 255};
constexpr Color YELLOW {255, 255, 0, 255};
constexpr Color WHITE {255, 255, 255, 255};
int passed = 0;
int failed = 0;
std::mutex runnerMutex;
std::ostringstream cases;

std::string Escape(const std::string &text)
{
    std::string escaped;
    for (char character : text) {
        if (character == '"' || character == '\\') escaped += '\\';
        if (character == '\n') escaped += "\\n";
        else if (character == '\r') escaped += "\\r";
        else if (static_cast<unsigned char>(character) < 32) escaped += ' ';
        else escaped += character;
    }
    return escaped;
}

std::string Report()
{
    return "{\"passed\":" + std::to_string(passed) + ",\"failed\":" + std::to_string(failed) +
        ",\"scope\":\"synthetic-offscreen-gpu-only\",\"cases\":[" + cases.str() + "]}";
}

Result Run(std::function<Result(Compositor &)> operation)
{
    return Compositor::Instance().Submit(std::move(operation)).get();
}

void Require(bool condition, const std::string &message)
{
    if (!condition) throw std::runtime_error(message);
}

std::vector<uint8_t> Solid(int width, int height, Color color)
{
    std::vector<uint8_t> pixels(static_cast<size_t>(width) * height * 4);
    for (size_t i = 0; i < pixels.size(); i += 4) std::copy(color.begin(), color.end(), pixels.begin() + i);
    return pixels;
}

void Inject(int source, int width, int height, Color color)
{
    Run([=](Compositor &engine) { return engine.InjectTestFrame(source, Solid(width, height, color), width, height); });
}

void ColorAt(const Result &frame, int x, int y, Color expected)
{
    size_t index = (static_cast<size_t>(y) * frame.width + x) * 4;
    Require(index + 3 < frame.pixels.size(), "Pixel outside snapshot dimensions");
    for (size_t channel = 0; channel < 4; ++channel) {
        if (std::abs(static_cast<int>(frame.pixels[index + channel]) - expected[channel]) > 2) {
            throw std::runtime_error("Pixel " + std::to_string(x) + "," + std::to_string(y) + " channel " +
                std::to_string(channel) + " expected " + std::to_string(expected[channel]) + " got " +
                std::to_string(frame.pixels[index + channel]));
        }
    }
}

void Case(const char *name, std::function<void()> test)
{
    if (passed + failed > 0) cases << ',';
    cases << "{\"name\":\"" << Escape(name) << "\",";
    try {
        test();
        ++passed;
        cases << "\"passed\":true}";
    } catch (const std::exception &error) {
        ++failed;
        cases << "\"passed\":false,\"error\":\"" << Escape(error.what()) << "\"}";
    }
}

void Set(Layout layout)
{
    Run([layout](Compositor &engine) { return engine.SetLayout(layout); });
}

Result Snap(int source = 0)
{
    return Run([source](Compositor &engine) { return engine.Snapshot(source); });
}
} // namespace

std::string splitlens::RunGpuTests()
{
    std::unique_lock<std::mutex> lock(runnerMutex, std::try_to_lock);
    if (!lock.owns_lock()) throw std::runtime_error("GPU self-tests are already running");
    passed = failed = 0;
    cases.str("");
    cases.clear();
    try {
        auto surfaces = Run([](Compositor &engine) { return engine.BeginOffscreenTests(); });
        Require(!surfaces.frontSurfaceId.empty() && !surfaces.backSurfaceId.empty(), "Missing NativeImage surface IDs");
        Require(surfaces.frontSurfaceId != surfaces.backSurfaceId, "Input surface IDs must be distinct");
    } catch (const std::exception &error) {
        failed = 1;
        cases << "{\"name\":\"initialization\",\"passed\":false,\"error\":\"" << Escape(error.what()) << "\"}";
        return Report();
    }

    Case("missing camera frames are rejected", []() {
        bool rejected = false;
        try { Snap(); } catch (const std::exception &) { rejected = true; }
        Require(rejected, "A photo without camera/test frames must not succeed");
    });

    Inject(1, 64, 64, RED);
    Inject(2, 64, 64, BLUE);
    Layout layout;
    layout.border = 0;
    layout.mirrorFront = false;

    Case("top-bottom composition", [&]() {
        layout.mode = 0;
        Set(layout);
        auto frame = Snap();
        Require(frame.width == 64 && frame.height == 64, "Wrong composition dimensions");
        ColorAt(frame, 32, 12, BLUE);
        ColorAt(frame, 32, 52, RED);
    });
    Case("left-right composition", [&]() {
        layout.mode = 1;
        Set(layout);
        auto frame = Snap();
        ColorAt(frame, 12, 32, BLUE);
        ColorAt(frame, 52, 32, RED);
    });
    Case("rectangular picture in picture", [&]() {
        layout.mode = 2;
        layout.pipX = 0.5f;
        layout.pipY = 0.1f;
        layout.pipSize = 0.3f;
        Set(layout);
        auto frame = Snap();
        ColorAt(frame, 40, 20, RED);
        ColorAt(frame, 10, 10, BLUE);
        ColorAt(frame, 33, 8, RED);
    });
    Case("circular picture in picture and corner clipping", [&]() {
        layout.mode = 3;
        Set(layout);
        auto frame = Snap();
        ColorAt(frame, 41, 16, RED);
        ColorAt(frame, 33, 7, BLUE);
        ColorAt(frame, 10, 10, BLUE);
    });
    Case("descending diagonal", [&]() {
        layout.mode = 4;
        Set(layout);
        auto frame = Snap();
        ColorAt(frame, 48, 16, BLUE);
        ColorAt(frame, 16, 48, RED);
    });
    Case("ascending diagonal", [&]() {
        layout.mode = 5;
        Set(layout);
        auto frame = Snap();
        ColorAt(frame, 12, 12, BLUE);
        ColorAt(frame, 52, 52, RED);
    });
    Case("swap both camera roles", [&]() {
        layout.mode = 0;
        layout.swapped = true;
        Set(layout);
        auto frame = Snap();
        ColorAt(frame, 32, 12, RED);
        ColorAt(frame, 32, 52, BLUE);
        layout.swapped = false;
    });
    Case("divider movement clamps to twenty percent", [&]() {
        layout.ratio = 0.01f;
        Set(layout);
        auto frame = Snap();
        ColorAt(frame, 32, 5, BLUE);
        ColorAt(frame, 32, 18, RED);
        layout.ratio = 0.5f;
    });
    Case("divider color is baked into snapshot", [&]() {
        layout.border = 4;
        layout.borderColor = 0xffffffff;
        Set(layout);
        auto frame = Snap();
        ColorAt(frame, 32, 31, WHITE);
        ColorAt(frame, 32, 25, BLUE);
        layout.border = 0;
    });
    Case("resize without replacing input surfaces", [&]() {
        Run([](Compositor &engine) { return engine.Resize(96, 64); });
        Set(layout);
        auto frame = Snap();
        Require(frame.width == 96 && frame.height == 64, "Resize was not applied");
        ColorAt(frame, 48, 12, BLUE);
        ColorAt(frame, 48, 52, RED);
        Run([](Compositor &engine) { return engine.Resize(64, 64); });
    });
    Case("test status cannot be mistaken for camera validation", []() {
        auto status = Run([](Compositor &engine) { return engine.Status(); });
        Require(status.initialized && status.frontFrames == 1 && status.backFrames == 1 && status.testFrames,
            "Synthetic frame provenance was lost");
        Require(status.recordedFrames == 0, "No recorder has been attached");
    });

    Case("NV12 native buffer map, flush and consumer readback", [&]() {
        Inject(1, 64, 64, RED);
        Inject(2, 64, 64, BLUE);
        layout.mode = 1;
        layout.border = 0;
        layout.swapped = false;
        layout.ratio = 0.5f;
        Set(layout);
        auto frame = Run([](Compositor &engine) { return engine.TestNv12Output(); });
        Require(frame.width == 64 && frame.height == 64 && frame.pixels.size() == 64 * 64 * 3 / 2,
            "NV12 consumer output dimensions are wrong");
        Require(frame.pixels[32 * 64 + 10] == 41 && frame.pixels[32 * 64 + 50] == 82,
            "NV12 luma does not match the GPU composition");
        size_t chromaRow = 64 * 64 + 16 * 64;
        Require(frame.pixels[chromaRow + 10] == 240 && frame.pixels[chromaRow + 11] == 110 &&
            frame.pixels[chromaRow + 50] == 90 && frame.pixels[chromaRow + 51] == 240,
            "NV12 chroma order/color does not match the GPU composition");
    });

    Case("source readback preserves top-left orientation", [&]() {
        std::vector<uint8_t> pixels;
        const Color colors[] = {RED, RED, GREEN, GREEN, BLUE, BLUE, YELLOW, YELLOW};
        for (auto color : colors) pixels.insert(pixels.end(), color.begin(), color.end());
        Run([pixels](Compositor &engine) { return engine.InjectTestFrame(1, pixels, 4, 2); });
        layout.mirrorFront = false;
        Set(layout);
        auto frame = Snap(1);
        Require(frame.width == 4 && frame.height == 2, "Unrotated source dimensions changed");
        ColorAt(frame, 0, 0, RED);
        ColorAt(frame, 3, 0, GREEN);
        ColorAt(frame, 0, 1, BLUE);
        ColorAt(frame, 3, 1, YELLOW);
    });
    Case("front camera mirror", [&]() {
        layout.mirrorFront = true;
        Set(layout);
        auto frame = Snap(1);
        ColorAt(frame, 0, 0, GREEN);
        ColorAt(frame, 3, 0, RED);
        layout.mirrorFront = false;
        Set(layout);
    });
    Case("clockwise source rotation and dimensions", []() {
        Run([](Compositor &engine) { return engine.SetSourceTransform(90, 0); });
        auto frame = Snap(1);
        Require(frame.width == 2 && frame.height == 4, "90-degree source dimensions must transpose");
        ColorAt(frame, 0, 0, BLUE);
        ColorAt(frame, 1, 0, RED);
        ColorAt(frame, 0, 3, YELLOW);
        ColorAt(frame, 1, 3, GREEN);
    });
    Case("atomic source pair", []() {
        auto frame = Run([](Compositor &engine) { return engine.SnapshotPair(); });
        Require(frame.width == 2 && frame.height == 4 && frame.second &&
            frame.second->width == 64 && frame.second->height == 64, "Pair source dimensions are incorrect");
        ColorAt(frame, 0, 0, BLUE);
        ColorAt(*frame.second, 32, 32, BLUE);
    });
    Case("stale camera frames are rejected", []() {
        std::this_thread::sleep_for(std::chrono::milliseconds(2100));
        bool rejected = false;
        try { Snap(); } catch (const std::exception &) { rejected = true; }
        Require(rejected, "A stale pair must not be saved as a new photo");
    });
    Case("release and reinitialize", []() {
        Run([](Compositor &engine) { return engine.Release(); });
        auto status = Run([](Compositor &engine) { return engine.Status(); });
        Require(!status.initialized && status.frontFrames == 0 && status.backFrames == 0, "Release retained camera frames");
        auto result = Run([](Compositor &engine) { return engine.Initialize("", 32, 32); });
        Require(!result.frontSurfaceId.empty(), "Reinitialization did not recreate camera surfaces");
        Run([](Compositor &engine) { return engine.Release(); });
    });

    return Report();
}
