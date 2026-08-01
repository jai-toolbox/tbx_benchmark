#load "../../base.jai";

PBR_SKINNED_MAX_BONES :: 100;
PBR_SKINNED_BONES_PER_VERTEX :: 4;

PBR_Skinned_Vertex :: struct {
    using #as base : PBR_Vertex;
    bone_transform_indices: [PBR_SKINNED_BONES_PER_VERTEX] u32;
    bone_weights: [PBR_SKINNED_BONES_PER_VERTEX] float32;
}

PBR_Skinned_Render_Context :: struct {
    using #as base : PBR_Render_Context;
    bone_animation_transforms: [PBR_SKINNED_MAX_BONES] Matrix4;
}

PBR_Skinned_Rendering_Pipeline :: GPU_Style_Rendering_Pipeline(PBR_Skinned_Render_Context, PBR_Skinned_Vertex, PBR_Skinned_Vertex, Vector4);

pbr_skinned_vertex_shader :: (ctx: *PBR_Skinned_Render_Context, input: PBR_Skinned_Vertex) -> PBR_Skinned_Vertex {
    output := input;

    skin_transform := pbr_compute_skin_transform(ctx, input.bone_transform_indices, input.bone_weights);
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
    return output;
}

pbr_skinned_fragment_shader :: (ctx: *PBR_Skinned_Render_Context, input: PBR_Skinned_Vertex) -> Vector4 {
    return pbr_fragment_shader(ctx, input);
}

pbr_compute_skin_transform :: (
    ctx: *PBR_Skinned_Render_Context,
    bone_indices: [PBR_SKINNED_BONES_PER_VERTEX] u32,
    bone_weights: [PBR_SKINNED_BONES_PER_VERTEX] float32
) -> Matrix4 {
    result: Matrix4;

    for i: 0..PBR_SKINNED_BONES_PER_VERTEX - 1 {
        index := bone_indices[i];
        if index >= PBR_SKINNED_MAX_BONES continue;
        result += ctx.bone_animation_transforms[index] * bone_weights[i];
    }

    return result;
}
