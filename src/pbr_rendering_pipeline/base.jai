#import "Basic";
#import "Math";

#import "tbx/math";
#import "tbx/software_rasterizer";

PBR_RENDERING_PIPELINE_MAX_TEXTURES  :: 32;
PBR_RENDERING_PIPELINE_MAX_MATERIALS :: 64;
PBR_RENDERING_PIPELINE_MAX_MATRICES  :: 1024;

PBR_Material :: struct {
    base_color_factor: Vector4 = .{1, 1, 1, 1};
    metallic_factor: float32 = 1.0;
    roughness_factor: float32 = 1.0;
    base_color_texture_index: s32 = -1;
    metallic_roughness_texture_index: s32 = -1;
    normal_texture_index: s32 = -1;
    double_sided: bool;
}

PBR_Vertex :: struct {
    position: Vector3;
    normal: Vector3;
    tangent: Vector3;
    uv: Vector2;
    material_index: s32;
    local_to_world_index: s32;
    inverse_w: float32;
}

PBR_Render_Context :: struct {
    textures: [PBR_RENDERING_PIPELINE_MAX_TEXTURES] *Texture;
    materials: [PBR_RENDERING_PIPELINE_MAX_MATERIALS] PBR_Material;
    local_to_world_matrices: [PBR_RENDERING_PIPELINE_MAX_MATRICES] Matrix4;

    camera_position: Vector3 = .{0, 0, 0};
    light_position: Vector3 = .{0, 2, -3};
    light_color: Vector3 = .{1, 0.92, 0.78};
    light_intensity: float32 = 7.0;
}

PBR_Rendering_Pipeline :: GPU_Style_Rendering_Pipeline(PBR_Render_Context, PBR_Vertex, PBR_Vertex, Vector4);

pbr_vertex_shader :: (ctx: *PBR_Render_Context, input: PBR_Vertex) -> PBR_Vertex {
    output := input;

    local_to_world := ctx.local_to_world_matrices[input.local_to_world_index];
    output.position = pbr_transform_point(local_to_world, input.position);
    output.normal = normalize_hot(pbr_transform_direction(local_to_world, input.normal));
    output.tangent = normalize_hot(pbr_transform_direction(local_to_world, input.tangent));
    output.inverse_w = 1.0 / max(-output.position.z, 0.001);

    return output;
}

pbr_fragment_shader :: (ctx: *PBR_Render_Context, input: PBR_Vertex) -> Vector4 {
    material := ctx.materials[input.material_index];
    surface := pbr_surface_from_material(ctx, material);
    return color_unpack_to_normalized_rgba(pbr_shade(*surface, input.uv, input.normal, input.tangent, input.position));
}

pbr_surface_from_material :: (ctx: *PBR_Render_Context, material: PBR_Material) -> Pbr_Surface {
    surface: Pbr_Surface;
    surface.base_color_factor = material.base_color_factor;
    surface.metallic_factor = material.metallic_factor;
    surface.roughness_factor = material.roughness_factor;
    surface.base_color_texture = pbr_texture_or_null(ctx, material.base_color_texture_index);
    surface.metallic_roughness_texture = pbr_texture_or_null(ctx, material.metallic_roughness_texture_index);
    surface.normal_texture = pbr_texture_or_null(ctx, material.normal_texture_index);
    surface.double_sided = material.double_sided;
    surface.light_position = ctx.light_position;
    surface.light_color = ctx.light_color;
    surface.light_intensity = ctx.light_intensity;
    surface.camera_position = ctx.camera_position;
    return surface;
}

pbr_texture_or_null :: (ctx: *PBR_Render_Context, index: s32) -> *Texture {
    if index < 0 return null;
    if index >= PBR_RENDERING_PIPELINE_MAX_TEXTURES return null;
    return ctx.textures[index];
}

pbr_project_to_screen :: (p: Vector3, width: s32, height: s32) -> Vector3 {
    fov_y := cast(float32)60.0 * PI / 180.0;
    focal := cast(float32)height * 0.5 / tan(fov_y * 0.5);
    inv_z := 1.0 / -p.z;
    return .{
        x = cast(float32)width  * 0.5 + p.x * focal * inv_z,
        y = cast(float32)height * 0.5 - p.y * focal * inv_z,
        z = min(max((-p.z - 0.1) / 100.0, 0.0), 1.0),
    };
}

pbr_transform_point :: (m: Matrix4, p: Vector3) -> Vector3 {
    v := m * Vector4.{p.x, p.y, p.z, 1.0};
    return .{v.x, v.y, v.z};
}

pbr_transform_direction :: (m: Matrix4, p: Vector3) -> Vector3 {
    v := m * Vector4.{p.x, p.y, p.z, 0.0};
    return .{v.x, v.y, v.z};
}
