#import "Basic";
#import "Math";

#import "tbx/math";
#import "tbx/software_rasterizer";

My_Shader_Vertex :: struct {
    position: Vector3;
    color: Vector3;
    normal: Vector3;
}

My_Shader_Fragment :: struct {
    position: Vector4;
    color: Vector3;
    normal: Vector3;
    world_position: Vector3;
}

MY_SHADER_MAX_DIRECTIONAL_LIGHTS :: 4;
MY_SHADER_MAX_POINT_LIGHTS       :: 8;
MY_SHADER_MAX_SPOT_LIGHTS        :: 8;

My_Shader_Directional_Light :: struct {
    direction: Vector3;
    color: Vector3 = .{1, 1, 1};
    intensity: float32 = 1.0;
    enabled: bool = true;
}

My_Shader_Point_Light :: struct {
    position: Vector3;
    color: Vector3 = .{1, 1, 1};
    intensity: float32 = 1.0;
    range: float32 = 4.0;
    enabled: bool = true;
}

My_Shader_Spot_Light :: struct {
    position: Vector3;
    direction: Vector3;
    color: Vector3 = .{1, 1, 1};
    intensity: float32 = 1.0;
    range: float32 = 5.0;
    inner_cos: float32 = 0.92;
    outer_cos: float32 = 0.78;
    enabled: bool = true;
}

My_Shader_Render_Context :: struct {
    local_to_world: Matrix4 = Matrix4_Identity;
    world_to_camera: Matrix4 = Matrix4_Identity;
    camera_to_clip: Matrix4 = Matrix4_Identity;
    light_direction: Vector3 = .{0.35, 0.55, 0.75};
    camera_position: Vector3 = .{0, 0, 0};
    ambient: float32 = 0.18;
    specular_strength: float32 = 0.35;
    directional_light_count: s32;
    directional_lights: [MY_SHADER_MAX_DIRECTIONAL_LIGHTS] My_Shader_Directional_Light;
    point_light_count: s32;
    point_lights: [MY_SHADER_MAX_POINT_LIGHTS] My_Shader_Point_Light;
    spot_light_count: s32;
    spot_lights: [MY_SHADER_MAX_SPOT_LIGHTS] My_Shader_Spot_Light;
}

My_Shader_Rendering_Pipeline :: GPU_Style_Rendering_Pipeline(
    My_Shader_Render_Context,
    My_Shader_Vertex,
    My_Shader_Fragment,
    Vector4
);

my_shader_vertex_shader :: (
    ctx: *My_Shader_Render_Context,
    input: My_Shader_Vertex
) -> My_Shader_Fragment {
    world_position := ctx.local_to_world * Vector4.{input.position.x, input.position.y, input.position.z, 1.0};
    clip_position := ctx.camera_to_clip * ctx.world_to_camera * world_position;
    n := ctx.local_to_world * Vector4.{input.normal.x, input.normal.y, input.normal.z, 0.0};

    output: My_Shader_Fragment;
    output.position = clip_position;
    output.color = input.color;
    output.normal = normalize_hot(Vector3.{n.x, n.y, n.z});
    output.world_position = .{world_position.x, world_position.y, world_position.z};
    return output;
}

my_shader_fragment_shader :: (
    ctx: *My_Shader_Render_Context,
    input: My_Shader_Fragment
) -> Vector4 {
    n := normalize_hot(input.normal);
    v := normalize_hot(ctx.camera_position - input.world_position);

    color := input.color * ctx.ambient;
    color += my_shader_compute_lighting(ctx, input.color, input.world_position, n, v, -1, 1.0);
    color = my_shader_clamp_color(color);

    return .{color.x, color.y, color.z, 1.0};
}

my_shader_clamp01 :: inline (v: float32) -> float32 {
    return min(max(v, 0.0), 1.0);
}

my_shader_clamp_color :: inline (v: Vector3) -> Vector3 {
    return .{my_shader_clamp01(v.x), my_shader_clamp01(v.y), my_shader_clamp01(v.z)};
}

my_shader_colored_light :: inline (color: Vector3, light_color: Vector3, scale: float32) -> Vector3 {
    return .{
        color.x * light_color.x * scale,
        color.y * light_color.y * scale,
        color.z * light_color.z * scale
    };
}

my_shader_blinn_phong :: (
    ctx: *My_Shader_Render_Context,
    albedo: Vector3,
    n: Vector3,
    v: Vector3,
    l: Vector3,
    light_color: Vector3,
    light_intensity: float32,
    visibility: float32 = 1.0
) -> Vector3 {
    diffuse := max(cast(float32)0.0, dot_vec3_fast(n, l));
    specular := cast(float32)0.0;
    if ctx.specular_strength > 0.0 {
        h := normalize_hot(l + v);
        specular = pow(max(cast(float32)0.0, dot_vec3_fast(n, h)), 32.0) * ctx.specular_strength;
    }
    return my_shader_colored_light(albedo, light_color, (diffuse + specular) * light_intensity * visibility);
}

my_shader_point_attenuation :: inline (distance: float32, range: float32) -> float32 {
    if range <= 0.0 return 1.0;
    t := my_shader_clamp01(1.0 - distance / range);
    return t * t;
}

my_shader_compute_lighting :: (
    ctx: *My_Shader_Render_Context,
    albedo: Vector3,
    world_position: Vector3,
    n: Vector3,
    v: Vector3,
    shadowed_directional_index: s32 = -1,
    shadow_visibility: float32 = 1.0
) -> Vector3 {
    result: Vector3;

    directional_count := min(ctx.directional_light_count, MY_SHADER_MAX_DIRECTIONAL_LIGHTS);
    if directional_count > 0 {
        for i: 0..directional_count - 1 {
            light := ctx.directional_lights[i];
            if !light.enabled continue;

            l := light.direction;
            visibility := ifx i == shadowed_directional_index then shadow_visibility else 1.0;
            result += my_shader_blinn_phong(ctx, albedo, n, v, l, light.color, light.intensity, visibility);
        }
    }

    point_count := min(ctx.point_light_count, MY_SHADER_MAX_POINT_LIGHTS);
    if point_count > 0 {
        for i: 0..point_count - 1 {
            light := ctx.point_lights[i];
            if !light.enabled continue;

            to_light := light.position - world_position;
            distance := sqrt(dot_vec3_fast(to_light, to_light));
            l := normalize_hot(to_light);
            attenuation := my_shader_point_attenuation(distance, light.range);
            result += my_shader_blinn_phong(ctx, albedo, n, v, l, light.color, light.intensity * attenuation);
        }
    }

    spot_count := min(ctx.spot_light_count, MY_SHADER_MAX_SPOT_LIGHTS);
    if spot_count > 0 {
        for i: 0..spot_count - 1 {
            light := ctx.spot_lights[i];
            if !light.enabled continue;

            to_light := light.position - world_position;
            distance := sqrt(dot_vec3_fast(to_light, to_light));
            l := normalize_hot(to_light);
            spot_cos := dot_vec3_fast(light.direction, l * -1.0);
            spot_fade := my_shader_clamp01((spot_cos - light.outer_cos) / max(light.inner_cos - light.outer_cos, 0.0001));
            attenuation := my_shader_point_attenuation(distance, light.range) * spot_fade;
            result += my_shader_blinn_phong(ctx, albedo, n, v, l, light.color, light.intensity * attenuation);
        }
    }

    if directional_count == 0 && point_count == 0 && spot_count == 0 {
        l := normalize_hot(ctx.light_direction);
        result += my_shader_blinn_phong(ctx, albedo, n, v, l, .{1, 1, 1}, 1.0);
    }

    return result;
}
