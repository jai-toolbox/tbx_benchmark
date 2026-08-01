#load "../../base.jai";

PBR_Directional_Shadow_Context :: struct {
    world_to_light_clip: Matrix4 = Matrix4_Identity;
    shadow_bias: float32 = 0.0015;
    shadow_strength: float32 = 0.75;
    shadows_enabled: bool = true;
}

PBR_Directional_Shadow_Vertex :: struct {
    using #as base : PBR_Vertex;
    light_clip_position: Vector4;
}

PBR_Directional_Shadow_Render_Context :: struct {
    using #as base : PBR_Render_Context;
    directional_shadow: PBR_Directional_Shadow_Context;
}

PBR_Directional_Shadow_Rendering_Pipeline :: GPU_Style_Rendering_Pipeline(PBR_Directional_Shadow_Render_Context, PBR_Directional_Shadow_Vertex, PBR_Directional_Shadow_Vertex, Vector4);

pbr_directional_shadow_vertex_shader :: (
    ctx: *PBR_Directional_Shadow_Render_Context,
    input: PBR_Directional_Shadow_Vertex
) -> PBR_Directional_Shadow_Vertex {
    output := input;
    base_output := pbr_vertex_shader(ctx, input);
    output.position = base_output.position;
    output.normal = base_output.normal;
    output.tangent = base_output.tangent;
    output.uv = base_output.uv;
    output.material_index = base_output.material_index;
    output.local_to_world_index = base_output.local_to_world_index;
    output.inverse_w = base_output.inverse_w;
    output.light_clip_position = ctx.directional_shadow.world_to_light_clip * Vector4.{output.position.x, output.position.y, output.position.z, 1.0};
    return output;
}

pbr_directional_shadow_fragment_shader :: (
    ctx: *PBR_Directional_Shadow_Render_Context,
    input: PBR_Directional_Shadow_Vertex
) -> Vector4 {
    base_color := pbr_fragment_shader(ctx, input);
    shadow := pbr_directional_shadow_visibility(ctx, input.light_clip_position);
    if shadow >= 0.999 return base_color;

    factor := 1.0 - ctx.directional_shadow.shadow_strength * (1.0 - shadow);
    return .{base_color.x * factor, base_color.y * factor, base_color.z * factor, base_color.w};
}

pbr_directional_shadow_visibility :: (ctx: *PBR_Directional_Shadow_Render_Context, light_clip_position: Vector4) -> float32 {
    if !ctx.directional_shadow.shadows_enabled return 1.0;

    // This is the software source hook. The GPU lowering maps this to the directional shadow-map sampler.
    _ = light_clip_position;
    return 1.0;
}
