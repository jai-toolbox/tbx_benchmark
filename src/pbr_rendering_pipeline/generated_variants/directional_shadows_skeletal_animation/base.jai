#load "../../base.jai";

PBR_DIRECTIONAL_SHADOW_SKINNED_MAX_BONES :: 100;
PBR_DIRECTIONAL_SHADOW_SKINNED_BONES_PER_VERTEX :: 4;

PBR_Directional_Shadow_Skinned_Shadow_Context :: struct {
    world_to_light_clip: Matrix4 = Matrix4_Identity;
    shadow_bias: float32 = 0.0015;
    shadow_strength: float32 = 0.75;
    shadows_enabled: bool = true;
    contact_shadow_enabled: bool = false;
    contact_shadow_center: Vector3;
    contact_shadow_radius: float32 = 1.5;
    contact_shadow_opacity: float32 = 0.45;
}

PBR_Directional_Shadow_Skinned_Vertex :: struct {
    using #as base : PBR_Vertex;
    light_clip_position: Vector4;
    bone_transform_indices: [PBR_DIRECTIONAL_SHADOW_SKINNED_BONES_PER_VERTEX] u32;
    bone_weights: [PBR_DIRECTIONAL_SHADOW_SKINNED_BONES_PER_VERTEX] float32;
}

PBR_Directional_Shadow_Skinned_Render_Context :: struct {
    using #as base : PBR_Render_Context;
    directional_shadow: PBR_Directional_Shadow_Skinned_Shadow_Context;
    bone_animation_transforms: [PBR_DIRECTIONAL_SHADOW_SKINNED_MAX_BONES] Matrix4;
}

PBR_Directional_Shadow_Skinned_Rendering_Pipeline :: GPU_Style_Rendering_Pipeline(
    PBR_Directional_Shadow_Skinned_Render_Context,
    PBR_Directional_Shadow_Skinned_Vertex,
    PBR_Directional_Shadow_Skinned_Vertex,
    Vector4
);

pbr_directional_shadow_skinned_vertex_shader :: (
    ctx: *PBR_Directional_Shadow_Skinned_Render_Context,
    input: PBR_Directional_Shadow_Skinned_Vertex
) -> PBR_Directional_Shadow_Skinned_Vertex {
    output := input;

    skin_transform := pbr_compute_shadow_skinned_transform(ctx, input.bone_transform_indices, input.bone_weights);
    output.position = pbr_transform_point(skin_transform, input.position);
    output.normal = normalize_hot(pbr_transform_direction(skin_transform, input.normal));
    output.tangent = normalize_hot(pbr_transform_direction(skin_transform, input.tangent));

    base_output := pbr_vertex_shader(ctx, output);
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

pbr_directional_shadow_skinned_fragment_shader :: (
    ctx: *PBR_Directional_Shadow_Skinned_Render_Context,
    input: PBR_Directional_Shadow_Skinned_Vertex
) -> Vector4 {
    base_color := pbr_fragment_shader(ctx, input);
    shadow := pbr_directional_shadow_skinned_visibility(ctx, input.light_clip_position);
    contact_shadow := pbr_contact_shadow_visibility(ctx, input.position);
    shadow = min(shadow, contact_shadow);
    if shadow >= 0.999 return base_color;

    factor := 1.0 - ctx.directional_shadow.shadow_strength * (1.0 - shadow);
    return .{base_color.x * factor, base_color.y * factor, base_color.z * factor, base_color.w};
}

pbr_compute_shadow_skinned_transform :: (
    ctx: *PBR_Directional_Shadow_Skinned_Render_Context,
    bone_indices: [PBR_DIRECTIONAL_SHADOW_SKINNED_BONES_PER_VERTEX] u32,
    bone_weights: [PBR_DIRECTIONAL_SHADOW_SKINNED_BONES_PER_VERTEX] float32
) -> Matrix4 {
    result: Matrix4;
    total_weight: float32 = 0.0;

    for i: 0..PBR_DIRECTIONAL_SHADOW_SKINNED_BONES_PER_VERTEX - 1 {
        index := bone_indices[i];
        weight := bone_weights[i];
        if index >= PBR_DIRECTIONAL_SHADOW_SKINNED_MAX_BONES continue;
        if weight <= 0.0 continue;
        result += ctx.bone_animation_transforms[index] * weight;
        total_weight += weight;
    }

    if total_weight == 0.0 return Matrix4_Identity;
    return result;
}

pbr_directional_shadow_skinned_visibility :: (
    ctx: *PBR_Directional_Shadow_Skinned_Render_Context,
    light_clip_position: Vector4
) -> float32 {
    if !ctx.directional_shadow.shadows_enabled return 1.0;

    // This is the software source hook. The GPU lowering maps this to the directional shadow-map sampler.
    _ = light_clip_position;
    return 1.0;
}

pbr_contact_shadow_visibility :: (
    ctx: *PBR_Directional_Shadow_Skinned_Render_Context,
    position: Vector3
) -> float32 {
    if !ctx.directional_shadow.contact_shadow_enabled return 1.0;

    center := ctx.directional_shadow.contact_shadow_center;
    ground_band := abs(position.y - center.y);
    if ground_band > 0.09 return 1.0;

    dx := position.x - center.x;
    dz := position.z - center.z;
    radius := max(ctx.directional_shadow.contact_shadow_radius, 0.001);
    d2 := (dx * dx + dz * dz) / (radius * radius);
    if d2 >= 1.0 return 1.0;

    fade := 1.0 - d2;
    return 1.0 - ctx.directional_shadow.contact_shadow_opacity * fade * fade;
}
