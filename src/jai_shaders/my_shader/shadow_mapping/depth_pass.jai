My_Shader_Shadow_Depth_Context :: struct {
    local_to_world: Matrix4 = Matrix4_Identity;
    world_to_light_clip: Matrix4 = Matrix4_Identity;
}

My_Shader_Shadow_Depth_Vertex :: struct {
    position: Vector4;
}

My_Shader_Shadow_Depth_Rendering_Pipeline :: GPU_Style_Rendering_Pipeline(
    My_Shader_Shadow_Depth_Context,
    My_Shader_Vertex,
    My_Shader_Shadow_Depth_Vertex,
    Vector4
);

my_shader_shadow_depth_vertex_shader :: (
    ctx: *My_Shader_Shadow_Depth_Context,
    input: My_Shader_Vertex
) -> My_Shader_Shadow_Depth_Vertex {
    world_position := ctx.local_to_world * Vector4.{input.position.x, input.position.y, input.position.z, 1.0};
    light_clip_position := ctx.world_to_light_clip * world_position;

    output: My_Shader_Shadow_Depth_Vertex;
    output.position = light_clip_position;
    return output;
}

my_shader_shadow_depth_fragment_shader :: (
    ctx: *My_Shader_Shadow_Depth_Context,
    input: My_Shader_Shadow_Depth_Vertex
) -> Vector4 {
    _ = ctx;
    _ = input;
    return .{0, 0, 0, 1};
}
