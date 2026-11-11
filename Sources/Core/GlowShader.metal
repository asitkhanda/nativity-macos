#include <metal_stdlib>
#include <SwiftUI/SwiftUI_Metal.h>
using namespace metal;

// The voice glow's soft light, drawn in one pass on the GPU.
//
// The strip is described as if it lay along the bottom edge: `size` is its length L and depth D, y runs 0 at the top to D at the
// screen edge. Everything the voice changes (how high each ray reaches, how big each pool of colour is) is worked out on the
// CPU and handed in as small arrays, so this only paints. The output is premultiplied, so the page shows through wherever
// the glow is thin.

static float4 layerOver(float4 dst, float3 rgb, float a) {
    a = clamp(a, 0.0, 1.0);
    return float4(dst.rgb * (1.0 - a) + rgb * a, dst.a * (1.0 - a) + a);
}

static float4 addLight(float4 dst, float3 rgb, float a) {
    a = clamp(a, 0.0, 1.0);
    return float4(dst.rgb + rgb * a, min(1.0, dst.a + a));
}

// Cheap per-pixel noise, in place of a tiled grain image.
static float hash21(float2 p) {
    p = fract(p * float2(123.34, 456.21));
    p += dot(p, p + 45.32);
    return fract(p.x * p.y);
}

// The base's fade from nothing at the top to full at the screen edge, eased so there is no line.
static float baseFade(float t) {
    const float xs[6] = {0.0, 0.45, 0.62, 0.78, 0.91, 1.0};
    const float ys[6] = {0.0, 0.0, 0.07, 0.26, 0.58, 1.0};
    t = clamp(t, 0.0, 1.0);
    for (int i = 1; i < 6; i++) {
        if (t <= xs[i]) {
            float k = (t - xs[i - 1]) / (xs[i] - xs[i - 1]);
            k = k * k * (3.0 - 2.0 * k);
            return mix(ys[i - 1], ys[i], k);
        }
    }
    return 1.0;
}

[[ stitchable ]] half4 glowStrip(
    float2 pos,
    float2 size,            // L, D
    float dark,             // 1 in dark mode: light adds up, 0 in light mode: tints laid over the page
    float3 baseCol,         // 0...1
    float baseEdge,         // the base's strength at the screen edge
    device const float *pools, int poolCount,   // 8 floats each: x, y, rx, ry, r, g, b, strength
    device const float *rays, int rayCount,     // 10 floats each: x, height, width, r, g, b, tipR, tipG, tipB, alpha
    float4 core,            // cx, cy, rx, ry
    float4 hot,             // r, g, b, alpha at the middle
    float4 glow,            // r, g, b, alpha at 40%
    float grain
) {
    float D = size.y;
    float4 c = float4(0.0);

    // The base.
    c = layerOver(c, baseCol, baseEdge * baseFade(pos.y / D));

    // The wash: huge pools of colour, soft all the way out.
    int np = poolCount / 8;
    for (int i = 0; i < np; i++) {
        device const float *p = pools + i * 8;
        float2 d = float2((pos.x - p[0]) / p[2], (pos.y - p[1]) / p[3]);
        float f = 1.0 - smoothstep(0.0, 1.0, length(d));
        f = f * f * (3.0 - 2.0 * f);
        c = layerOver(c, float3(p[4], p[5], p[6]), p[7] * f);
    }

    // The rays: soft vertical streaks, each as tall as its moment of the voice.
    int nr = rayCount / 10;
    for (int i = 0; i < nr; i++) {
        device const float *r = rays + i * 10;
        // Taller than the ray itself, so the top fades out over a long, soft slope instead of ending in an edge.
        float reach = r[1] * 1.35 + 40.0;
        float u = (pos.y - (D - r[1] * 1.35)) / reach;
        if (u <= 0.0 || u >= 1.0) continue;
        float dx = (pos.x - r[0]) / (r[2] * 0.85);
        float across = exp(-dx * dx * 1.2);
        float a = r[9];
        float rise = smoothstep(0.0, 0.5, u);
        float along = rise * mix(1.0, 0.7, smoothstep(0.5, 1.0, u)) * (1.0 - smoothstep(0.85, 1.0, u));
        float3 col = mix(float3(r[6], r[7], r[8]), float3(r[3], r[4], r[5]), smoothstep(0.0, 0.6, u));
        c = layerOver(c, col, a * along * across);
    }

    // The core: a bright light low in the middle, behind the mic.
    float2 cd = float2((pos.x - core.x) / core.z, (pos.y - core.y) / core.w);
    float cl = length(cd);
    if (cl < 1.0) {
        float a = cl < 0.4 ? mix(hot.a, glow.a, cl / 0.4) : mix(glow.a, 0.0, (cl - 0.4) / 0.6);
        float3 col = cl < 0.4 ? mix(hot.rgb, glow.rgb, cl / 0.4) : glow.rgb;
        c = dark > 0.5 ? addLight(c, col, a) : layerOver(c, col, a);
    }

    // Everything fades out before the top of the strip, so a loud voice that lifts the rays and pools to the very top never ends
    // in a hard edge where the strip stops.
    float top = smoothstep(0.0, D * 0.34, pos.y);
    c *= top;

    // A faint grain, only where there is colour, so the smooth gradients never show steps.
    float n = hash21(pos) - 0.5;
    c.rgb = clamp(c.rgb + n * grain * c.a, 0.0, c.a);

    return half4(c);
}

// The mic's liquid body at rest, painted on the GPU in one pass: a body that is lighter at the top, with a handful of soft pools
// of the theme's colours drifting over it. This is what the Canvas version drew with one gradient fill plus five radial fills
// per frame.
//
//   center, halfSize, radius: the glass's rounded rectangle (it turns from a circle into the wave pill, so these animate).
//   body: four stops of the body gradient, evenly given as r, g, b at 0, 0.36, 0.72 and 1 down the circle's height.
//   blobs: x, y, radius, r, g, b for each pool; its alpha falls linearly from full at its middle to nothing at its edge.
//   opacity: how much of the liquid shows (it fades as the colour pours out into the strip).
// The output is premultiplied.
[[ stitchable ]] half4 micOrb(float2 pos, float2 center, float2 halfSize, float radius, float opacity, float unused,
                              device const float *body, int bodyCount,
                              device const float *blobs, int blobCount) {
    // The rounded rectangle's signed distance, for a clean anti-aliased edge.
    float2 q = abs(pos - center) - halfSize + radius;
    float d = length(max(q, 0.0)) + min(max(q.x, q.y), 0.0) - radius;
    float inside = 1.0 - smoothstep(-0.6, 0.6, d);
    if (inside <= 0.001) return half4(0.0h);

    // The body is a circle of 92 points, so only that much of the glass has it.
    float2 rel = pos - center;
    float circle = 1.0 - smoothstep(45.4, 46.6, length(rel));
    float t = clamp((rel.y + 46.0) / 92.0, 0.0, 1.0);
    float3 c0 = float3(body[0], body[1], body[2]);
    float3 c1 = float3(body[3], body[4], body[5]);
    float3 c2 = float3(body[6], body[7], body[8]);
    float3 c3 = float3(body[9], body[10], body[11]);
    float3 col = t < 0.36 ? mix(c0, c1, t / 0.36) : (t < 0.72 ? mix(c1, c2, (t - 0.36) / 0.36) : mix(c2, c3, (t - 0.72) / 0.28));
    float4 acc = float4(col * circle, circle);

    for (int i = 0; i < blobCount / 6; i++) {
        float2 p = float2(blobs[i * 6 + 0], blobs[i * 6 + 1]);
        float r = blobs[i * 6 + 2];
        float3 bc = float3(blobs[i * 6 + 3], blobs[i * 6 + 4], blobs[i * 6 + 5]);
        float a = clamp(1.0 - length(pos - p) / max(r, 1.0), 0.0, 1.0);
        // Source-over, premultiplied.
        acc = float4(bc * a, a) + acc * (1.0 - a);
    }
    acc *= inside * opacity;
    return half4(half4(acc));
}
