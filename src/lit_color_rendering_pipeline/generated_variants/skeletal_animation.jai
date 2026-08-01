#load "../base.jai";

SKELETAL_ANIMATION_MAX_BONES :: 100;
SKELETAL_ANIMATION_BONES_PER_VERTEX :: 4;

Skeletal_Lit_Color_Vertex :: struct {
    using #as base : Lit_Color_Vertex;

    bone_transform_indices: [SKELETAL_ANIMATION_BONES_PER_VERTEX] u32;
    bone_weights: [SKELETAL_ANIMATION_BONES_PER_VERTEX] float32;
}

Skeletal_Lit_Color_Render_Context :: struct {
    using #as base : Lit_Color_Render_Context;

    bone_animation_transforms: [SKELETAL_ANIMATION_MAX_BONES] Matrix4;
}

Skeletal_Lit_Color_Rendering_Pipeline :: GPU_Style_Rendering_Pipeline(Skeletal_Lit_Color_Render_Context, Skeletal_Lit_Color_Vertex, Lit_Color_Vertex, Vector4);

skeletal_lit_color_vertex_shader :: (ctx: *Skeletal_Lit_Color_Render_Context, input: Skeletal_Lit_Color_Vertex) -> Lit_Color_Vertex {
    base_input := input.base;

    animation_transform := skeletal_animation_compute_transform(ctx.bone_animation_transforms, input.bone_transform_indices, input.bone_weights);
    base_input.position = skeletal_animation_transform_point(animation_transform, base_input.position);
    base_input.normal = normalize_hot(skeletal_animation_transform_direction(animation_transform, base_input.normal));

    return lit_color_vertex_shader(ctx, base_input);
}

skeletal_lit_color_fragment_shader :: (ctx: *Skeletal_Lit_Color_Render_Context, input: Lit_Color_Vertex) -> Vector4 {
    return lit_color_fragment_shader(ctx, input);
}

skeletal_animation_compute_transform :: (
    bone_animation_transforms: [SKELETAL_ANIMATION_MAX_BONES] Matrix4,
    bone_transform_indices: [SKELETAL_ANIMATION_BONES_PER_VERTEX] u32,
    bone_weights: [SKELETAL_ANIMATION_BONES_PER_VERTEX] float32
) -> Matrix4 {
    animation_transform: Matrix4;
    total_weight: float32 = 0.0;

    for i: 0..SKELETAL_ANIMATION_BONES_PER_VERTEX - 1 {
        bone_index := bone_transform_indices[i];
        weight := bone_weights[i];
        if bone_index < SKELETAL_ANIMATION_MAX_BONES && weight > 0.0 {
            animation_transform += bone_animation_transforms[bone_index] * weight;
            total_weight += weight;
        }
    }

    if total_weight == 0.0 return Matrix4_Identity;
    return animation_transform;
}

skeletal_animation_transform_point :: (m: Matrix4, p: Vector3) -> Vector3 {
    result := m * Vector4.{p.x, p.y, p.z, 1.0};
    return .{result.x, result.y, result.z};
}

skeletal_animation_transform_direction :: (m: Matrix4, p: Vector3) -> Vector3 {
    result := m * Vector4.{p.x, p.y, p.z, 0.0};
    return .{result.x, result.y, result.z};
}
