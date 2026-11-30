fragment float4 mesh3d_fragment(Mesh3DVertex input [[stage_in]],
                                constant float4 &params [[buffer(4)]]) {
    float remaining = clamp(params.x, 0.0, 1.0);
    float band = 0.55 + 0.45 * sin(19.0 * input.object_position.x + 0.9);
    float opacity = remaining * (0.42 + 0.55 * band);
    return float4(input.color * opacity, opacity);
}
