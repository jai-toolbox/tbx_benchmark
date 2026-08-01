#import "Basic";
#import "Math";

#import "tbx/math";
#import "tbx/software_rasterizer";

#load "../src/pbr_rendering_pipeline/generated_variants/directional_shadows_skeletal_animation/base.jai";

main :: () {
    material: PBR_Material;
    material.base_color_factor = .{0.9, 0.55, 0.25, 1.0};
    material.metallic_factor = 0.1;
    material.roughness_factor = 0.65;

    vertex: PBR_Directional_Shadow_Skinned_Vertex;
    vertex.position = .{0, 0, -4};
    vertex.normal = .{0, 1, 0};
    vertex.tangent = .{1, 0, 0};
    vertex.uv = .{0.5, 0.5};
    vertex.material_index = 0;
    vertex.local_to_world_index = 0;
    vertex.bone_transform_indices[0] = 0;
    vertex.bone_weights[0] = 1.0;

    ctx: PBR_Directional_Shadow_Skinned_Render_Context;
    ctx.materials[0] = material;
    ctx.local_to_world_matrices[0] = Matrix4_Identity;
    ctx.bone_animation_transforms[0] = Matrix4_Identity;
    ctx.camera_position = .{0, 0, 0};
    ctx.light_position = .{1, 3, -3};

    result := pbr_directional_shadow_skinned_vertex_shader(*ctx, vertex);
    _ = pbr_directional_shadow_skinned_fragment_shader(*ctx, result);
}
