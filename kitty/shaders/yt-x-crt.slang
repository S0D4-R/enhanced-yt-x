#language slang 2026
// CRT for yt-x: curvature, scanlines, colour fringing and vignette.
// Based on kitty's crt.slang (https://www.shadertoy.com/view/WsVSzV, CC BY NC SA 3.0).
// Needs background_opacity 1.
import kitty_custom_shader_types;

static const float WARP = 0.12f;     // screen curvature
static const float SCAN = 0.35f;     // scanline darkness (0..1)
static const float PERIOD = 3.0f;    // pixels per scanline
static const float FRINGE = 0.0012f; // red/blue separation at the edges
static const float VIGNETTE = 0.35f; // corner darkening

float2
warp(float2 uv) {
    float2 dc = abs(0.5f - uv);
    dc *= dc;
    uv.x = (uv.x - 0.5f) * (1.0f + dc.y * 0.3f * WARP) + 0.5f;
    uv.y = (uv.y - 0.5f) * (1.0f + dc.x * 0.4f * WARP) + 0.5f;
    return uv;
}

// Make clicks land on the text that is shown under the pointer
public float2
pointer_map(float2 pos, KittyCustomShaderData d) {
    return warp(pos);
}

public float4
fragment_main(float4 color, KittyTextures t, KittyCustomShaderData d) {
    float2 uv = warp(t.pos);
    float2 c = t.pos - 0.5f;
    float2 off = c * dot(c, c) * 4.0f * FRINGE;
    float3 col = float3(
        t.backbuffer.Sample(uv + off).r,
        t.backbuffer.Sample(uv).g,
        t.backbuffer.Sample(uv - off).b);

    float y = t.pos.y * float(d.viewport_size_pixels.y) * t.viewport.w;
    col *= 1.0f - SCAN * (0.5f + 0.5f * sin(y * 6.2831853f / PERIOD));
    col *= 1.0f - VIGNETTE * dot(c, c) * 2.0f;
    return float4(col, 1);
}
