#ifndef SPLIT_LENS_SHADERS_H
#define SPLIT_LENS_SHADERS_H

namespace splitlens {
constexpr const char *VERTEX_SHADER = R"GLSL(
attribute vec2 aPosition;
varying vec2 vPosition;
void main() {
    gl_Position = vec4(aPosition, 0.0, 1.0);
    vPosition = vec2((aPosition.x + 1.0) * 0.5, (1.0 - aPosition.y) * 0.5);
}
)GLSL";

constexpr const char *FRAGMENT_SHADER = R"GLSL(
#extension GL_OES_EGL_image_external : require
precision highp float;
varying vec2 vPosition;
uniform samplerExternalOES uFront;
uniform samplerExternalOES uBack;
uniform sampler2D uFrontTest;
uniform sampler2D uBackTest;
uniform mat4 uFrontMatrix;
uniform mat4 uBackMatrix;
uniform vec2 uFrontSize;
uniform vec2 uBackSize;
uniform vec2 uOutputSize;
uniform int uFrontRotation;
uniform int uBackRotation;
uniform bool uFrontHasFrame;
uniform bool uBackHasFrame;
uniform bool uFrontIsTest;
uniform bool uBackIsTest;
uniform bool uMirrorFront;
uniform int uMode;
uniform int uSource;
uniform float uRatio;
uniform bool uSwapped;
uniform vec2 uPipPosition;
uniform float uPipSize;
uniform float uBorder;
uniform vec4 uBorderColor;

// Fit by centered crop, then undo display rotation. Positions here have top-left origin.
vec2 sourceUv(vec2 position, vec2 regionPixels, vec2 sourceSize, int rotation, bool mirror) {
    vec2 size = sourceSize;
    if (rotation == 90 || rotation == 270) size = size.yx;
    float sourceAspect = size.x / size.y;
    float regionAspect = regionPixels.x / regionPixels.y;
    if (sourceAspect > regionAspect) position.x = (position.x - 0.5) * regionAspect / sourceAspect + 0.5;
    else position.y = (position.y - 0.5) * sourceAspect / regionAspect + 0.5;
    if (mirror) position.x = 1.0 - position.x;
    if (rotation == 90) return vec2(position.y, 1.0 - position.x);
    if (rotation == 180) return 1.0 - position;
    if (rotation == 270) return vec2(1.0 - position.y, position.x);
    return position;
}

vec4 sampleSource(bool front, vec2 position, vec2 regionPixels) {
    if (front) {
        if (!uFrontHasFrame) return vec4(0.0, 0.0, 0.0, 1.0);
        vec2 uv = sourceUv(position, regionPixels, uFrontSize, uFrontRotation, uMirrorFront);
        if (uFrontIsTest) return texture2D(uFrontTest, uv);
        vec4 transformed = uFrontMatrix * vec4(uv.x, 1.0 - uv.y, 0.0, 1.0);
        return texture2D(uFront, transformed.xy);
    }
    if (!uBackHasFrame) return vec4(0.0, 0.0, 0.0, 1.0);
    vec2 uv = sourceUv(position, regionPixels, uBackSize, uBackRotation, false);
    if (uBackIsTest) return texture2D(uBackTest, uv);
    vec4 transformed = uBackMatrix * vec4(uv.x, 1.0 - uv.y, 0.0, 1.0);
    return texture2D(uBack, transformed.xy);
}

void main() {
    vec2 p = vPosition;
    if (uSource != 0) {
        gl_FragColor = sampleSource(uSource == 1, p, uOutputSize);
        return;
    }
    bool first = true;
    vec2 local = p;
    vec2 region = uOutputSize;
    float borderDistance = 1.0e9;
    if (uMode == 0) {
        first = p.y < uRatio;
        float part = first ? uRatio : 1.0 - uRatio;
        local.y = first ? p.y / part : (p.y - uRatio) / part;
        region.y *= part;
        borderDistance = abs(p.y - uRatio) * uOutputSize.y;
    } else if (uMode == 1) {
        first = p.x < uRatio;
        float part = first ? uRatio : 1.0 - uRatio;
        local.x = first ? p.x / part : (p.x - uRatio) / part;
        region.x *= part;
        borderDistance = abs(p.x - uRatio) * uOutputSize.x;
    } else if (uMode == 2 || uMode == 3) {
        float pixelWidth = min(uPipSize * uOutputSize.x, uOutputSize.y * (uMode == 2 ? 0.75 : 1.0));
        vec2 pipPixels = vec2(pixelWidth, pixelWidth * (uMode == 2 ? 4.0 / 3.0 : 1.0));
        vec2 normalizedSize = pipPixels / uOutputSize;
        vec2 start = clamp(uPipPosition, vec2(0.0), vec2(1.0) - normalizedSize);
        vec2 relative = (p - start) * uOutputSize;
        if (uMode == 3) {
            float d = length(relative - pipPixels * 0.5) - pixelWidth * 0.5;
            first = d <= 0.0;
            borderDistance = abs(d);
        } else {
            vec2 q = abs(relative - pipPixels * 0.5) - pipPixels * 0.5;
            float d = length(max(q, vec2(0.0))) + min(max(q.x, q.y), 0.0);
            first = d <= 0.0;
            borderDistance = abs(d);
        }
        if (first) {
            local = relative / pipPixels;
            region = pipPixels;
        }
    } else {
        float d = uMode == 4 ? p.y - p.x + 1.0 - 2.0 * uRatio : p.y + p.x - 2.0 * uRatio;
        first = d < 0.0;
        borderDistance = abs(d) / length(vec2(1.0 / uOutputSize.x, 1.0 / uOutputSize.y));
    }
    bool front = (uMode == 2 || uMode == 3) ? first : !first;
    vec4 color = sampleSource(front != uSwapped, local, region);
    if (uBorder > 0.0 && borderDistance <= uBorder * 0.5) {
        color = vec4(mix(color.rgb, uBorderColor.rgb, uBorderColor.a), 1.0);
    }
    gl_FragColor = vec4(color.rgb, 1.0);
}
)GLSL";
} // namespace splitlens
#endif
