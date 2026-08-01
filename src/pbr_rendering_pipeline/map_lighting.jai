#load "base.jai";

PBR_MAP_MAX_POINT_LIGHTS :: 16;
PBR_MAP_MAX_SPOT_LIGHTS  :: 16;

PBR_Map_Point_Light :: struct {
    position: Vector3;
    color: Vector3 = .{1, 1, 1};
    range: float32;
    enabled: bool = true;
}

PBR_Map_Spot_Light :: struct {
    position: Vector3;
    direction: Vector3;
    color: Vector3 = .{1, 1, 1};
    inner_cos: float32 = 0.92;
    outer_cos: float32 = 0.72;
    range: float32;
    enabled: bool = true;
}

PBR_Map_Directional_Light :: struct {
    direction: Vector3 = .{-0.4, -1.0, -0.35};
    color: Vector3 = .{1.0, 0.96, 0.88};
    intensity: float32 = 2.0;
    enabled: bool = true;
}

PBR_Map_Render_Context :: struct {
    using #as base: PBR_Render_Context;

    ambient_strength: float32 = 0.03;
    point_light_count: s32;
    point_lights: [PBR_MAP_MAX_POINT_LIGHTS] PBR_Map_Point_Light;
    spot_light_count: s32;
    spot_lights: [PBR_MAP_MAX_SPOT_LIGHTS] PBR_Map_Spot_Light;
    directional_light: PBR_Map_Directional_Light;

    debug_disable_textures: bool;
    debug_disable_normal_map: bool;
    debug_disable_specular: bool;
    debug_disable_directional_light: bool;
    debug_disable_point_lights: bool;
    debug_disable_spot_lights: bool;
}

PBR_Map_Rendering_Pipeline :: GPU_Style_Rendering_Pipeline(
    PBR_Map_Render_Context,
    PBR_Vertex,
    PBR_Vertex,
    Vector4
);

pbr_map_vertex_shader :: (
    ctx: *PBR_Map_Render_Context,
    input: PBR_Vertex
) -> PBR_Vertex {
    return pbr_vertex_shader(ctx, input);
}

pbr_map_fragment_shader :: (
    ctx: *PBR_Map_Render_Context,
    input: PBR_Vertex
) -> Vector4 {
    material := ctx.materials[input.material_index];
    base_color := Vector3.{material.base_color_factor.x, material.base_color_factor.y, material.base_color_factor.z};
    if !ctx.debug_disable_textures {
        base_texture := pbr_texture_or_null(ctx, material.base_color_texture_index);
        tex_base := texture_sample_rgb01(base_texture, input.uv, .{1, 1, 1});
        base_color = mul_vec3(base_color, tex_base);
    }

    metallic := material.metallic_factor;
    roughness := material.roughness_factor;
    if !ctx.debug_disable_textures {
        mr_texture := pbr_texture_or_null(ctx, material.metallic_roughness_texture_index);
        if mr_texture != null && mr_texture.pixels.count > 0 {
            mr := sample_texture_nearest_flipped(mr_texture, input.uv, false);
            roughness *= cast(float32)((mr >> 8) & 0xff) / 255.0;
            metallic *= cast(float32)(mr & 0xff) / 255.0;
        }
    }
    metallic = clamp01(metallic);
    roughness = min(max(roughness, 0.04), 1.0);

    N := normalize_hot(input.normal);
    if !ctx.debug_disable_textures && !ctx.debug_disable_normal_map {
        normal_texture := pbr_texture_or_null(ctx, material.normal_texture_index);
        surface: Pbr_Surface;
        surface.normal_texture = normal_texture;
        N = pbr_normal_from_map(*surface, input.uv, input.normal, input.tangent);
    }
    V := normalize_hot(ctx.camera_position - input.position);

    F0 := Vector3.{
        0.04 + (base_color.x - 0.04) * metallic,
        0.04 + (base_color.y - 0.04) * metallic,
        0.04 + (base_color.z - 0.04) * metallic,
    };

    color := base_color * ctx.ambient_strength;

    if ctx.directional_light.enabled && !ctx.debug_disable_directional_light {
        L := normalize_hot(-ctx.directional_light.direction);
        radiance := ctx.directional_light.color * ctx.directional_light.intensity;
        color += pbr_map_light_contribution(N, V, L, radiance, base_color, metallic, roughness, F0, !ctx.debug_disable_specular);
    }

    point_count := ifx ctx.debug_disable_point_lights then 0 else min(ctx.point_light_count, PBR_MAP_MAX_POINT_LIGHTS);
    for i: 0..point_count - 1 {
        light := ctx.point_lights[i];
        if !light.enabled continue;

        L_unorm := light.position - input.position;
        distance := sqrt(max(dot_vec3_fast(L_unorm, L_unorm), cast(float32)0.0001));
        L := L_unorm / distance;
        range_fade := pbr_map_range_fade(distance, light.range);
        attenuation := 1.0 / max(distance * distance, cast(float32)0.01);
        radiance := light.color * attenuation * range_fade;
        color += pbr_map_light_contribution(N, V, L, radiance, base_color, metallic, roughness, F0, !ctx.debug_disable_specular);
    }

    spot_count := ifx ctx.debug_disable_spot_lights then 0 else min(ctx.spot_light_count, PBR_MAP_MAX_SPOT_LIGHTS);
    for i: 0..spot_count - 1 {
        light := ctx.spot_lights[i];
        if !light.enabled continue;

        L_unorm := light.position - input.position;
        distance := sqrt(max(dot_vec3_fast(L_unorm, L_unorm), cast(float32)0.0001));
        L := L_unorm / distance;
        spot_cos := dot_vec3_fast(normalize_hot(light.direction), -L);
        spot_fade := clamp01((spot_cos - light.outer_cos) / max(light.inner_cos - light.outer_cos, cast(float32)0.0001));
        range_fade := pbr_map_range_fade(distance, light.range);
        attenuation := 1.0 / max(distance * distance, cast(float32)0.01);
        radiance := light.color * attenuation * spot_fade * range_fade;
        color += pbr_map_light_contribution(N, V, L, radiance, base_color, metallic, roughness, F0, !ctx.debug_disable_specular);
    }

    color = .{color.x / (color.x + 1.0), color.y / (color.y + 1.0), color.z / (color.z + 1.0)};
    color = .{pow(max(color.x, 0.0), 1.0 / 2.2), pow(max(color.y, 0.0), 1.0 / 2.2), pow(max(color.z, 0.0), 1.0 / 2.2)};
    color = .{clamp01(color.x), clamp01(color.y), clamp01(color.z)};
    return .{color.x, color.y, color.z, material.base_color_factor.w};
}

pbr_map_range_fade :: inline (distance: float32, range: float32) -> float32 {
    if range <= 0.0 return 1.0;
    t := clamp01(1.0 - pow(distance / range, 4.0));
    return t;
}

pbr_map_light_contribution :: (
    N: Vector3,
    V: Vector3,
    L: Vector3,
    radiance: Vector3,
    base_color: Vector3,
    metallic: float32,
    roughness: float32,
    F0: Vector3,
    specular_enabled: bool = true
) -> Vector3 {
    pi :: cast(float32)3.14159265359;

    H := normalize_hot(V + L);
    NdotL := max(cast(float32)0.0, dot_vec3_fast(N, L));
    NdotV := max(cast(float32)0.0, dot_vec3_fast(N, V));
    if NdotL <= 0.0 || NdotV <= 0.0 return .{};

    F: Vector3;
    specular: Vector3;
    if specular_enabled {
        D := pbr_distribution_ggx(N, H, roughness);
        G := pbr_geometry_smith(N, V, L, roughness);
        F = pbr_fresnel_schlick(max(dot_vec3_fast(H, V), 0.0), F0);

        denominator := 4.0 * NdotV * NdotL + 0.0001;
        specular = scale_vec3(F, D * G / denominator);
    }

    kD := scale_vec3(Vector3.{1.0 - F.x, 1.0 - F.y, 1.0 - F.z}, 1.0 - metallic);
    diffuse := scale_vec3(mul_vec3(kD, base_color), 1.0 / pi);

    return scale_vec3(mul_vec3(diffuse + specular, radiance), NdotL);
}
