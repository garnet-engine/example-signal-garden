// The pulse ring: a banded, fading wash of the tint, premultiplied for
// blending. The bands run across the ring mesh's own x axis.
import garnet.mesh3d;

struct PulseParameters {
    // How much of the pulse is left: 1 when it starts, 0 when it ends.
    [Range(0, 1)] [Label("Remaining")] float remaining;
};

[[vk::binding(9, 0)]] ConstantBuffer<PulseParameters> parameters;

[shader("fragment")]
float4 pulseFragment(Varyings input) : SV_Target {
    float remaining = clamp(parameters.remaining, 0.0, 1.0);
    float band = 0.55 + 0.45 * sin(19.0 * input.objectPosition.x + 0.9);
    float opacity = remaining * (0.42 + 0.55 * band);
    return float4(draw.tint.rgb * opacity, opacity);
}
