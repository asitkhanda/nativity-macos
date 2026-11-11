#include <metal_stdlib>
#include <SwiftUI/SwiftUI_Metal.h>
using namespace metal;

// Makes a flat shape look lifted off the screen, like a piece of glass resting just above it.
//
// The shape is whatever the layer already holds (the state outline and its fill). The layer's own opacity is treated as the
// height of the piece: a few samples around each pixel give a gentle slope at the edges, which is lit from a light that moves
// with `tilt` (the phone's tilt, -1 to 1 on each axis). That gives a bright rim on the side facing the light and a darker rim
// opposite it, plus a soft sheen that slides across as the phone turns. (Its shadow is drawn in SwiftUI.)

static float alphaAt(SwiftUI::Layer layer, float2 p) {
    return layer.sample(p).a;
}

[[ stitchable ]] half4 liftedShape(float2 pos, SwiftUI::Layer layer, float2 size, float2 tilt, float lift) {
    half4 c = layer.sample(pos);

    // The slope: how quickly the opacity changes over a few points, which is steep only at the edges.
    const float e = 2.5;
    float gx = alphaAt(layer, pos + float2(e, 0)) - alphaAt(layer, pos - float2(e, 0));
    float gy = alphaAt(layer, pos + float2(0, e)) - alphaAt(layer, pos - float2(0, e));
    float3 n = normalize(float3(-gx * 2.2, -gy * 2.2, 1.0));

    // The light moves opposite to the tilt, as a real light would seem to when the phone turns.
    float3 L = normalize(float3(-0.35 - tilt.x * 0.9, -0.55 - tilt.y * 0.9, 0.75));
    float diffuse = clamp(dot(n, L), 0.0, 1.0);
    float3 V = float3(0.0, 0.0, 1.0);
    float3 H = normalize(L + V);
    float spec = pow(clamp(dot(n, H), 0.0, 1.0), 28.0);

    // A broad sheen that slides across the face as the phone tilts.
    float2 uv = pos / max(size, float2(1.0));
    float band = dot(uv - 0.5, normalize(float2(1.0, 0.7))) + tilt.x * 0.5 + tilt.y * 0.3;
    float sheen = smoothstep(0.16, 0.0, abs(band)) * 0.22;

    float edge = clamp(length(float2(gx, gy)) * 2.0, 0.0, 1.0);
    float a = float(c.a);
    float3 rgb = a > 0.001 ? float3(c.rgb) / a : float3(0.0);   // back to straight colour to light it
    // The face keeps its colour; the rim gets light and shade, and the sheen only brightens what is already there.
    rgb += float3(1.0) * (spec * 0.9 * edge + sheen * a);
    rgb *= mix(0.78, 1.12, diffuse * edge + (1.0 - edge) * 0.5);
    rgb = clamp(rgb, 0.0, 1.0);
    half4 lit = half4(half3(rgb), half(a));
    lit.rgb *= lit.a;                           // the layer is premultiplied

    // The shape over its shadow.
    return lit;
}
