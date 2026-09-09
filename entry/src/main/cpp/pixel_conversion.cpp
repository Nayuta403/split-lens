#include "pixel_conversion.h"
#include <algorithm>
#include <limits>
#include <stdexcept>

namespace splitlens {
namespace {
void Require(bool value, const char *message)
{
    if (!value) throw std::invalid_argument(message);
}

size_t EndOfPlane(size_t offset, size_t stride, size_t rows, size_t columns)
{
    Require(rows > 0 && columns > 0 && stride >= columns, "Invalid NV12 plane stride");
    Require(offset <= std::numeric_limits<size_t>::max() - columns, "NV12 plane offset overflow");
    Require(rows - 1 <= (std::numeric_limits<size_t>::max() - offset - columns) / stride,
        "NV12 plane size overflow");
    return offset + (rows - 1) * stride + columns;
}

uint8_t Clamp(int value)
{
    return static_cast<uint8_t>(std::clamp(value, 0, 255));
}
}

void ValidateNv12Planes(size_t outputBytes, int width, int height, const Nv12Planes &planes)
{
    Require(width > 0 && height > 0 && width <= 4096 && height <= 4096 && width % 2 == 0 && height % 2 == 0,
        "NV12 requires even dimensions, at most 4096 pixels per axis");
    size_t yEnd = EndOfPlane(planes.yOffset, planes.yStride, height, width);
    size_t uvEnd = EndOfPlane(planes.uvOffset, planes.uvStride, height / 2, width);
    Require(yEnd <= outputBytes && uvEnd <= outputBytes, "NV12 plane exceeds the mapped buffer size");
    Require(yEnd <= planes.uvOffset || uvEnd <= planes.yOffset, "NV12 image planes overlap");
}

void RgbaToNv12(const uint8_t *rgba, size_t rgbaBytes, int width, int height, bool bottomUp,
    uint8_t *output, size_t outputBytes, const Nv12Planes &planes)
{
    Require(rgba && output, "Pixel conversion buffers cannot be null");
    ValidateNv12Planes(outputBytes, width, height, planes);
    size_t rowBytes = static_cast<size_t>(width) * 4;
    Require(rgbaBytes >= rowBytes * height, "RGBA source buffer is too small");
    auto rowAt = [&](int y) { return rgba + static_cast<size_t>(bottomUp ? height - 1 - y : y) * rowBytes; };
    for (int y = 0; y < height; ++y) {
        const uint8_t *source = rowAt(y);
        uint8_t *destination = output + planes.yOffset + static_cast<size_t>(y) * planes.yStride;
        for (int x = 0; x < width; ++x, source += 4) {
            destination[x] = Clamp(((66 * source[0] + 129 * source[1] + 25 * source[2] + 128) >> 8) + 16);
        }
    }
    for (int y = 0; y < height; y += 2) {
        const uint8_t *top = rowAt(y);
        const uint8_t *bottom = rowAt(y + 1);
        uint8_t *destination = output + planes.uvOffset + static_cast<size_t>(y / 2) * planes.uvStride;
        for (int x = 0; x < width; x += 2, top += 8, bottom += 8) {
            int red = (top[0] + top[4] + bottom[0] + bottom[4] + 2) / 4;
            int green = (top[1] + top[5] + bottom[1] + bottom[5] + 2) / 4;
            int blue = (top[2] + top[6] + bottom[2] + bottom[6] + 2) / 4;
            // Adding the chroma offset before division avoids implementation-defined negative shifts.
            destination[x] = Clamp((-38 * red - 74 * green + 112 * blue + 32896) >> 8);
            destination[x + 1] = Clamp((112 * red - 94 * green - 18 * blue + 32896) >> 8);
        }
    }
}
} // namespace splitlens
