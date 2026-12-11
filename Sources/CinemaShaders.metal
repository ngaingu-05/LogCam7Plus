#include <metal_stdlib>
using namespace metal;

// Kodak Cineon code values expressed as 10-bit normalized values.
// mode 0: standard Cineon, black 95, white 685.
// mode 1: 8-bit sensor optimized, black 95, white 950.
float3 linearToCineon(float3 linearRGB, int mode) {
    const float refBlack = 95.0;
    const float refWhite = 685.0;
    const float gamma = 0.6;
    const float densityStep = 0.002;
    const float slope = densityStep / gamma;
    const float blackOffset = pow(10.0, (refBlack - refWhite) * slope);
    const float whiteGain = mode == 1 ? 7.6442 : 1.0;
    float3 scaled = max(linearRGB, 0.0) * (whiteGain - blackOffset) + blackOffset;
    float3 cineonCV = refWhite + log10(max(scaled, 1e-6)) / slope;
    return clamp(cineonCV / 1023.0, 0.0, 1.0);
}

float3 cineonToRec709Preview(float3 cineonRGB, int mode) {
    const float refWhite = 685.0;
    const float slope = 0.002 / 0.6;
    const float blackOffset = pow(10.0, (95.0 - refWhite) * slope);
    const float whiteGain = mode == 1 ? 7.6442 : 1.0;
    float3 cineonCV = cineonRGB * 1023.0;
    float3 scaled = pow(10.0, (cineonCV - refWhite) * slope);
    float3 linearRGB = clamp((scaled - blackOffset) / (whiteGain - blackOffset), 0.0, 1.0);
    return pow(linearRGB, float3(1.0 / 2.2));
}

kernel void applyLogLuma(texture2d<float, access::read_write> luma [[texture(0)]],
                         constant int &mode [[buffer(0)]],
                         constant uint &bypass [[buffer(1)]],
                         uint2 position [[thread_position_in_grid]]) {
    if (position.x >= luma.get_width() || position.y >= luma.get_height()) return;
    float value = luma.read(position).r;
    if (bypass == 0) {
        float linear = pow(max(value, 0.0), 2.2);
        value = linearToCineon(float3(linear), mode).r;
    }
    luma.write(float4(clamp(value, 0.0, 1.0), 0.0, 0.0, 1.0), position);
}
