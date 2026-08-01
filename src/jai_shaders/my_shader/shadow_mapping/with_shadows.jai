My_Shader_Software_Shadow_Map :: struct {
    width: s32;
    height: s32;
    depth: [] u32;
    bias: float32 = 0.003;
    strength: float32 = 0.55;
    enabled: bool = true;
}

My_Shader_Shadowed_Vertex :: struct {
    position: Vector4;
    color: Vector3;
    normal: Vector3;
    world_position: Vector3;
    light_clip_position: Vector4;
}

My_Shader_Shadowed_Render_Context :: struct {
    using #as base: My_Shader_Render_Context;
    world_to_light_clip: Matrix4 = Matrix4_Identity;
    shadow_map: My_Shader_Software_Shadow_Map;
}

My_Shader_Shadowed_Rendering_Pipeline :: GPU_Style_Rendering_Pipeline(
    My_Shader_Shadowed_Render_Context,
    My_Shader_Vertex,
    My_Shader_Shadowed_Vertex,
    Vector4
);

my_shader_shadowed_vertex_shader :: (
    ctx: *My_Shader_Shadowed_Render_Context,
    input: My_Shader_Vertex
) -> My_Shader_Shadowed_Vertex {
    output: My_Shader_Shadowed_Vertex;
    output.color = input.color;
    output.normal = input.normal;

    world_position := ctx.local_to_world * Vector4.{input.position.x, input.position.y, input.position.z, 1.0};
    clip_position := ctx.camera_to_clip * ctx.world_to_camera * world_position;
    n := ctx.local_to_world * Vector4.{input.normal.x, input.normal.y, input.normal.z, 0.0};

    output.position = clip_position;
    output.normal = normalize_hot(Vector3.{n.x, n.y, n.z});
    output.world_position = .{world_position.x, world_position.y, world_position.z};
    output.light_clip_position = ctx.world_to_light_clip * world_position;
    return output;
}

my_shader_shadowed_fragment_shader :: (
    ctx: *My_Shader_Shadowed_Render_Context,
    input: My_Shader_Shadowed_Vertex
) -> Vector4 {
    n := normalize_hot(input.normal);
    v := normalize_hot(ctx.camera_position - input.world_position);

    shadow_light_direction := ctx.light_direction;
    if ctx.directional_light_count > 0 shadow_light_direction = ctx.directional_lights[0].direction;

    shadow := cast(float32)1.0;
    if ctx.directional_light_count > 0 {
        l := shadow_light_direction;
        shadow = my_shader_directional_shadow_visibility(ctx, input.light_clip_position, n, l);
    }
    color := input.color * ctx.ambient;
    color += my_shader_compute_lighting(ctx, input.color, input.world_position, n, v, 0, shadow);
    color = my_shader_clamp_color(color);

    return .{color.x, color.y, color.z, 1.0};
}

my_shader_directional_shadow_visibility :: (
    ctx: *My_Shader_Shadowed_Render_Context,
    light_clip_position: Vector4,
    normal: Vector3,
    light_direction: Vector3
) -> float32 {
    shadow_map := ctx.shadow_map;
    if !shadow_map.enabled return 1.0;
    if shadow_map.depth.count == 0 return 1.0;
    if shadow_map.width <= 0 || shadow_map.height <= 0 return 1.0;

    proj_x := light_clip_position.x / light_clip_position.w;
    proj_y := light_clip_position.y / light_clip_position.w;
    proj_z := light_clip_position.z / light_clip_position.w;

    if proj_x < -1.0 || proj_x > 1.0 return 1.0;
    if proj_y < -1.0 || proj_y > 1.0 return 1.0;
    if proj_z < -1.0 || proj_z > 1.0 return 1.0;

    u := (proj_x * 0.5 + 0.5) * cast(float32)(shadow_map.width - 1);
    v := (1.0 - (proj_y * 0.5 + 0.5)) * cast(float32)(shadow_map.height - 1);
    x := min(max(fast_floor_s32(u), 0), shadow_map.width - 1);
    y := min(max(fast_floor_s32(v), 0), shadow_map.height - 1);
    idx := y * shadow_map.width + x;
    if idx < 0 || idx >= shadow_map.depth.count return 1.0;

    closest_depth := cast(float32)shadow_map.depth[idx] / DEPTH_SCALE;
    current_depth := proj_z * 0.5 + 0.5;
    slope_bias := max(shadow_map.bias, shadow_map.bias * (1.0 - dot_vec3_fast(normal, light_direction)) * 2.0);
    if current_depth - slope_bias <= closest_depth return 1.0;

    return 1.0 - shadow_map.strength;
}
