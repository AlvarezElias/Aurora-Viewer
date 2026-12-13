// Diagnostic GPU kernels for the GFX-004 synthetic panel, never the viewer.
#include <metal_stdlib>
using namespace metal;

inline float sample_panel(float4 g, float3 n, float2 q) {
    float2 d = g.xy + g.zw * q;
    float r = 1.0f + dot(d,d);
    return max(0.0f, dot(n, float3(d,1))) * (4.0f / M_PI_F) * g.z * g.w / (r*r);
}

// The weights are contiguous CPU-trained [24,8], [24], [16,24], [16],
// [1,16], [1] tensors. No vendor model or dynamic shader generation.
inline float residual(constant float* w, float4 g, float3 n, float value) {
    float4 h[6];
    for (int j=0; j<6; ++j) {
        float4 t;
        for (int k=0; k<4; ++k) {
            int row = 4*j + k;
            constant float* p = w + 8*row;
            t[k] = dot(g, float4(p[0], p[1], p[2], p[3]))
                 + dot(float4(n,value), float4(p[4], p[5], p[6], p[7])) + w[192+row];
        }
        h[j] = t / (1.0f + exp(-t));
    }
    float result = w[632];
    for (int row=0; row<16; ++row) {
        float t = w[600+row];
        for (int j=0; j<6; ++j) {
            constant float* p = w + 216 + 24*row + 4*j;
            t += dot(h[j], float4(p[0], p[1], p[2], p[3]));
        }
        result += w[616+row] * t / (1.0f + exp(-t));
    }
    return tanh(result);
}

kernel void panel_light(device half* result, device const half4* geom,
                        device const packed_half3* normals, constant float* weights,
                        constant int& width, constant int& mode,
                        uint i [[thread_position_in_grid]]) {
    uint j = (i / width * 2 * width + i % width)*2;
    float4 g = float4(geom[j]);
    float3 n = float3(half3(normals[j]));
    float c;
    if (mode == 4) {
        constexpr float q = 0.77459666924f;
        c = 0;
        for (int x=-1; x<=1; ++x)
            for (int y=-1; y<=1; ++y)
                c += sample_panel(g,n,float2(x*q,y*q)) *
                    ((x ? 5 : 8)*(y ? 5 : 8)/324.0f);
    } else if (mode & 1) {
        constexpr float q = 0.57735026919f;
        c = .25f * (sample_panel(g,n,float2(-q,-q)) + sample_panel(g,n,float2(-q,q))
                  + sample_panel(g,n,float2(q,-q)) + sample_panel(g,n,float2(q,q)));
    } else {
        c = saturate(sample_panel(g,n,float2(0)));
    }
    if (mode == 2 || mode == 3) {
        float area = saturate(g.z*g.w / (1.0f + dot(g.xy,g.xy)));
        float scale = mode == 3 ? .125f*area*area : .5f;
        c = saturate(saturate(c) + scale * residual(weights, g, n, saturate(c)));
    }
    result[i] = half(c);
}

kernel void apply_light(device packed_half3* rgb, device const half* light,
                        device const packed_half3* hdr, device const packed_half3* albedo,
                        device const half* eligible, device const half* panel,
                        constant int& width, constant int& height,
                        uint i [[thread_position_in_grid]]) {
    // Align with bilinear align_corners=false. Clamp at the image border.
    int x = i % width, y = i / width;
    int w = width/2, h = height/2;
    int x0 = max(0,(x-1)/2), x1 = min(w-1,(x+1)/2);
    int y0 = max(0,(y-1)/2)*w, y1 = min(h-1,(y+1)/2)*w;
    float ax = x%2 ? .25f : .75f, ay = y%2 ? .25f : .75f;
    float f = mix(mix(float(light[y0+x0]),float(light[y0+x1]),ax),
                  mix(float(light[y1+x0]),float(light[y1+x1]),ax),ay);
    half3 added = half3(albedo[i]) * half(f) * half3(panel[0],panel[1],panel[2]);
    rgb[i] = packed_half3(half3(hdr[i]) + added * eligible[i]);
}
