#include "pixel_conversion.h"
#include <array>
#include <algorithm>
#include <functional>
#include <iostream>
#include <limits>
#include <stdexcept>
#include <vector>

namespace {
int checks = 0;
void Require(bool value, const char *message)
{
    ++checks;
    if (!value) throw std::runtime_error(message);
}
std::vector<uint8_t> Color(int width, int height, std::array<uint8_t, 4> color)
{
    std::vector<uint8_t> result(static_cast<size_t>(width) * height * 4);
    for (size_t i = 0; i < result.size(); i += 4) std::copy(color.begin(), color.end(), result.begin() + i);
    return result;
}
void Reject(std::function<void()> operation)
{
    bool rejected = false;
    try { operation(); } catch (const std::invalid_argument &) { rejected = true; }
    Require(rejected, "Invalid conversion parameters were accepted");
}
}

int main()
{
    try {
        const std::array<uint8_t, 4> colors[] = {{255,0,0,255}, {0,255,0,255}, {0,0,255,255},
            {255,255,255,255}, {0,0,0,255}};
        const std::array<uint8_t, 3> expected[] = {{82,90,240}, {144,54,34}, {41,240,110}, {235,128,128}, {16,128,128}};
        splitlens::Nv12Planes tight {0, 4, 16, 4};
        for (size_t color = 0; color < 5; ++color) {
            auto input = Color(4, 4, colors[color]);
            std::vector<uint8_t> output(24, 0);
            splitlens::RgbaToNv12(input.data(), input.size(), 4, 4, false, output.data(), output.size(), tight);
            for (size_t i = 0; i < 16; ++i) Require(output[i] == expected[color][0], "Incorrect BT.601 limited luma");
            for (size_t i = 16; i < 24; i += 2) {
                Require(output[i] == expected[color][1], "Incorrect U chroma or NV21 order");
                Require(output[i+1] == expected[color][2], "Incorrect V chroma or NV21 order");
            }
        }
        auto input = Color(4, 4, colors[0]);
        auto bottom = Color(4, 2, colors[2]);
        std::copy(bottom.begin(), bottom.end(), input.begin() + 32);
        std::vector<uint8_t> output(128, 0xcd);
        splitlens::Nv12Planes padded {8, 8, 64, 12};
        splitlens::RgbaToNv12(input.data(), input.size(), 4, 4, true, output.data(), output.size(), padded);
        Require(output[8] == 41 && output[8+3*8] == 82, "OpenGL bottom-up input was not flipped");
        Require(output[64] == 240 && output[65] == 110 && output[76] == 90 && output[77] == 240,
            "NV12 chroma rows do not match the flipped image");
        for (size_t i = 0; i < output.size(); ++i) {
            bool yPixel = i >= 8 && i < 8+4*8 && (i-8)%8 < 4;
            bool uvPixel = i >= 64 && i < 64+2*12 && (i-64)%12 < 4;
            if (!yPixel && !uvPixel) Require(output[i] == 0xcd, "Converter overwrote plane padding");
        }
        std::vector<uint8_t> mosaic;
        for (size_t color : {size_t(0), size_t(1), size_t(2), size_t(3)}) {
            mosaic.insert(mosaic.end(), colors[color].begin(), colors[color].end());
        }
        std::vector<uint8_t> mixed(6, 0);
        splitlens::RgbaToNv12(mosaic.data(), mosaic.size(), 2, 2, false, mixed.data(), mixed.size(), {0,2,4,2});
        Require(mixed[4] == 128 && mixed[5] == 128, "Chroma must average the complete 2x2 pixel block");
        Reject([&]() { splitlens::RgbaToNv12(nullptr,64,4,4,false,output.data(),128,padded); });
        Reject([&]() { splitlens::RgbaToNv12(input.data(),63,4,4,false,output.data(),128,padded); });
        Reject([&]() { splitlens::RgbaToNv12(input.data(),64,3,4,false,output.data(),128,padded); });
        Reject([&]() { splitlens::RgbaToNv12(input.data(),64,4,3,false,output.data(),128,padded); });
        Reject([&]() { splitlens::RgbaToNv12(input.data(),64,0,4,false,output.data(),128,padded); });
        Reject([&]() { splitlens::RgbaToNv12(input.data(),64,4,4,false,output.data(),77,padded); });
        Reject([&]() { splitlens::RgbaToNv12(input.data(),64,4,4,false,output.data(),128,{0,3,64,8}); });
        Reject([&]() { splitlens::RgbaToNv12(input.data(),64,4,4,false,output.data(),128,{0,4,10,4}); });
        Reject([&]() { splitlens::RgbaToNv12(input.data(),64,4,4,false,output.data(),128,
            {std::numeric_limits<size_t>::max()-1,4,64,8}); });
        Reject([&]() { splitlens::RgbaToNv12(input.data(),64,4,4,false,output.data(),128,
            {0,std::numeric_limits<size_t>::max(),64,8}); });
        std::cout << "{\"passed\":" << checks << ",\"failed\":0,\"scope\":\"cpu-nv12-conversion\"}" << std::endl;
        return 0;
    } catch (const std::exception &error) {
        std::cerr << "FAIL after " << checks << " checks: " << error.what() << std::endl;
        return 1;
    }
}
