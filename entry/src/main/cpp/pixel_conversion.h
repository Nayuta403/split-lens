#ifndef SPLIT_LENS_PIXEL_CONVERSION_H
#define SPLIT_LENS_PIXEL_CONVERSION_H
#include <cstddef>
#include <cstdint>

namespace splitlens {
struct Nv12Planes {
    size_t yOffset = 0;
    size_t yStride = 0;
    size_t uvOffset = 0;
    size_t uvStride = 0;
};
void ValidateNv12Planes(size_t outputBytes, int width, int height, const Nv12Planes &planes);

// RGBA8888 -> BT.601 limited-range NV12 (Y plus interleaved U,V).
// The destination layout must come from real plane metadata, never inferred alignment.
// Throws on invalid dimensions, strides, overlapping planes or out-of-bounds input/output.
void RgbaToNv12(const uint8_t *rgba, size_t rgbaBytes, int width, int height, bool bottomUp,
    uint8_t *output, size_t outputBytes, const Nv12Planes &planes);
}
#endif
