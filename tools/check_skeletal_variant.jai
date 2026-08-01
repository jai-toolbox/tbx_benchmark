#import "Basic";
#import "Math";

#import "tbx/geometry";
#import "tbx/math";
#import "tbx/software_rasterizer";

Indexed_Triangle_Positions_Colors_Normals :: struct {
    indices : [..] u32;
    positions : [..] Vector3;
    rgb_colors : [..] Vector3;
    normals : [..] Vector3;
}

#load "../src/lit_color_rendering_pipeline/generated_variants/skeletal_animation.jai";

main :: () {
    vertex: Skeletal_Lit_Color_Vertex;
    vertex.position = .{1, 2, 3};
    vertex.normal = .{0, 1, 0};
    vertex.color = .{1, 0, 0};
    vertex.bone_weights[0] = 1.0;

    ctx: Skeletal_Lit_Color_Render_Context;
    ctx.light_direction = .{-0.45, 0.70, -0.55};
    ctx.ambient = 0.18;
    ctx.bone_animation_transforms[0] = Matrix4_Identity;

    result := skeletal_lit_color_vertex_shader(*ctx, vertex);
    _ = skeletal_lit_color_fragment_shader(*ctx, result);
}
