#include <metal_stdlib>
using namespace metal;
#include <SceneKit/scn_metal>

struct QuadIn { float4 position [[attribute(SCNVertexSemanticPosition)]]; };
struct QuadOut { float4 position [[position]]; float2 uv; };

vertex QuadOut grade_vertex(QuadIn in [[stage_in]]) {
    QuadOut out;
    out.position = in.position;
    out.uv = float2((in.position.x + 1.0) * 0.5, 1.0 - (in.position.y + 1.0) * 0.5);
    return out;
}

// ACES-style filmic curve (Narkowicz fit), blended so it sits gently on SceneKit's HDR output.
static float3 grade(float3 c, float3 tint) {
    float3 a = c * 0.8;
    float3 film = saturate((a * (2.51 * a + 0.03)) / (a * (2.43 * a + 0.59) + 0.14));
    return saturate(mix(c, film, 0.6) * tint);
}

static float3 sampleScene(texture2d<float> t, float2 uv) {
    constexpr sampler s(filter::linear, address::clamp_to_edge);
    float vignette = 1.0 - 0.25 * smoothstep(0.35, 0.8, distance(uv, float2(0.5)));
    return t.sample(s, uv).rgb * vignette;
}

fragment float4 grade_outdoor(QuadOut in [[stage_in]], texture2d<float> colorSampler [[texture(0)]]) {
    return float4(grade(sampleScene(colorSampler, in.uv), float3(1.06, 1.00, 0.91)), 1.0);
}

fragment float4 grade_garage(QuadOut in [[stage_in]], texture2d<float> colorSampler [[texture(0)]]) {
    return float4(grade(sampleScene(colorSampler, in.uv), float3(0.96, 1.00, 1.05)), 1.0);
}
