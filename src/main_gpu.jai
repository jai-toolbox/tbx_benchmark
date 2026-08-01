#import "Basic";
#import "GL";
#import "Hash_Table";
#import "Math";
#import "Windows";
Input :: #import "Input";
Simp :: #import "Simp";
Window_Creation :: #import "Window_Creation";

#import "tbx/assets";
#import "tbx/camera";
#import "tbx/geometry";
#import "tbx/math";
#import "tbx/model_loading";
#import "tbx/opengl";
#import "tbx/software_rasterizer";
#import "tbx/texture_packing";
#import "tbx/time";
#import "tbx/turns";
#import "tbx/ui";
#import "tbx/engine";

#import,file "tbx/opengl/first_fit_virtual_allocator.jai";

user32 :: #system_library "user32";
SetCursorPos :: (x: s32, y: s32) -> s32 #foreign user32;

GPU_Testbed_Renderer_Mode :: enum {
    Vertex_Color;
    Blinn_Phong;
    PBR;
}

GPU_Testbed_Geometry :: struct {
    indices: [..] u32;
    positions: [..] Vector3;
    colors: [..] Vector3;
    normals: [..] Vector3;
    tangents: [..] Vector3;
    uvs: [..] Vector2;
    material_indices: [..] s32;
    base_color_factors: [..] Vector4;
    material_parameters: [..] Vector4;
}

GPU_Testbed_Options :: struct {
    renderer: GPU_Testbed_Renderer_Mode = .Vertex_Color;
    renderer_explicit: bool;
    gltf_path: string;
}

GPU_Camera_Controller :: struct {
    using #as camera: Camera;

    base_speed: float32 = 2.8;
    fast_multiplier: float32 = 4.0;
    mouse_initialized: bool = false;
}

deinit :: (geometry: *GPU_Testbed_Geometry) {
    array_free(geometry.indices);
    array_free(geometry.positions);
    array_free(geometry.colors);
    array_free(geometry.normals);
    array_free(geometry.tangents);
    array_free(geometry.uvs);
    array_free(geometry.material_indices);
    array_free(geometry.base_color_factors);
    array_free(geometry.material_parameters);
}

print_gpu_usage :: () {
    print("Usage: tbx_benchmark_gpu.exe [vertex_color | blinn_phong | pbr] [--gltf path/to/model.gltf]\n");
    print("       tbx_benchmark_gpu.exe --renderer <vertex_color | blinn_phong | pbr> [--gltf path/to/model.gltf]\n");
}

parse_gpu_options :: () -> GPU_Testbed_Options {
    args := get_command_line_arguments();
    defer array_reset(*args);

    options: GPU_Testbed_Options;
    selected := "vertex_color";
    for i: 1..args.count - 1 {
        arg := args[i];
        if arg == "--help" || arg == "-h" {
            print_gpu_usage();
            exit(0);
        }

        if arg == "--renderer" && i + 1 < args.count {
            selected = args[i + 1];
            options.renderer_explicit = true;
            continue;
        }

        if arg == "--gltf" && i + 1 < args.count {
            options.gltf_path = args[i + 1];
            continue;
        }

        if arg == "vertex_color" || arg == "blinn_phong" || arg == "pbr" {
            selected = arg;
            options.renderer_explicit = true;
        }
    }

    if selected == "vertex_color" options.renderer = .Vertex_Color;
    else if selected == "blinn_phong" options.renderer = .Blinn_Phong;
    else if selected == "pbr" options.renderer = .PBR;
    else {
        print("Unknown GPU renderer '%'.\n", selected);
        print_gpu_usage();
        exit(1);
    }

    return options;
}

gpu_renderer_name :: (mode: GPU_Testbed_Renderer_Mode) -> string {
    if mode == .Vertex_Color return "vertex_color";
    if mode == .Blinn_Phong  return "blinn_phong";
    if mode == .PBR          return "pbr";
    return "unknown";
}

add_gpu_testbed_triangle :: (
    geometry: *GPU_Testbed_Geometry,
    p0: Vector3,
    p1: Vector3,
    p2: Vector3,
    color: Vector3,
    material_index: s32 = 0
) {
    normal := normalized_cross(p2 - p0, p1 - p0);
    tangent := unit_vector(p1 - p0);
    base_index := cast(u32) geometry.positions.count;

    array_add(*geometry.indices, base_index + 0);
    array_add(*geometry.indices, base_index + 1);
    array_add(*geometry.indices, base_index + 2);

    array_add(*geometry.positions, p0);
    array_add(*geometry.positions, p1);
    array_add(*geometry.positions, p2);

    array_add(*geometry.colors, color);
    array_add(*geometry.colors, color);
    array_add(*geometry.colors, color);

    array_add(*geometry.normals, normal);
    array_add(*geometry.normals, normal);
    array_add(*geometry.normals, normal);

    array_add(*geometry.tangents, tangent);
    array_add(*geometry.tangents, tangent);
    array_add(*geometry.tangents, tangent);

    array_add(*geometry.uvs, .{0, 0});
    array_add(*geometry.uvs, .{1, 0});
    array_add(*geometry.uvs, .{1, 1});

    array_add(*geometry.material_indices, material_index);
    array_add(*geometry.material_indices, material_index);
    array_add(*geometry.material_indices, material_index);

    base_color_factor := Vector4.{color.x, color.y, color.z, 1.0};
    material_parameters := Vector4.{0.0, 0.55, 0.0, 0.0};
    array_add(*geometry.base_color_factors, base_color_factor);
    array_add(*geometry.base_color_factors, base_color_factor);
    array_add(*geometry.base_color_factors, base_color_factor);
    array_add(*geometry.material_parameters, material_parameters);
    array_add(*geometry.material_parameters, material_parameters);
    array_add(*geometry.material_parameters, material_parameters);
}

create_gpu_testbed_box :: (size_x: float32, size_y: float32, size_z: float32, color: Vector3) -> GPU_Testbed_Geometry {
    geometry: GPU_Testbed_Geometry;
    box := create_box(.{0, 0, 0}, size_x, size_y, size_z);
    defer deinit(*box);

    for triangle_index: 0..box.indices.count / 3 - 1 {
        i0 := box.indices[triangle_index * 3 + 0];
        i1 := box.indices[triangle_index * 3 + 1];
        i2 := box.indices[triangle_index * 3 + 2];
        add_gpu_testbed_triangle(*geometry, box.positions[i0], box.positions[i1], box.positions[i2], color);
    }

    return geometry;
}

make_gpu_translation_matrix :: (translation: Vector3) -> Matrix4 {
    m := Matrix4_Identity;
    m._14 = translation.x;
    m._24 = translation.y;
    m._34 = translation.z;
    return m;
}

make_gpu_axis_rotation_matrix :: (axis: Vector3, angle: float32) -> Matrix4 {
    a := unit_vector(axis);
    c := cos(angle);
    s := sin(angle);
    one_minus_c := 1.0 - c;

    m := Matrix4_Identity;
    m._11 = c + a.x * a.x * one_minus_c;
    m._12 = a.x * a.y * one_minus_c - a.z * s;
    m._13 = a.x * a.z * one_minus_c + a.y * s;

    m._21 = a.y * a.x * one_minus_c + a.z * s;
    m._22 = c + a.y * a.y * one_minus_c;
    m._23 = a.y * a.z * one_minus_c - a.x * s;

    m._31 = a.z * a.x * one_minus_c - a.y * s;
    m._32 = a.z * a.y * one_minus_c + a.x * s;
    m._33 = c + a.z * a.z * one_minus_c;
    return m;
}

make_gpu_view_matrix :: () -> Matrix4 {
    return make_gpu_translation_matrix(.{0, 0, -3.0});
}

make_gpu_projection_matrix :: () -> Matrix4 {
    aspect := 1280.0 / 720.0;
    return make_projection_matrix(cast(float32) 1.0471976, aspect, 0.1, 100.0);
}

make_gpu_projection_matrix :: (camera: *GPU_Camera_Controller) -> Matrix4 {
    return get_projection_matrix(*camera.camera, 1280, 720);
}

key_down :: (vk: s32) -> bool {
    return (GetAsyncKeyState(vk) & cast(s16)0x8000) != 0;
}

update_gpu_mouse_look :: (camera: *GPU_Camera_Controller, window: Window_Creation.Window_Type) {
    if window == null return;

    rect: RECT;
    GetClientRect(window, *rect);
    center_client := POINT.{(rect.right - rect.left) / 2, (rect.bottom - rect.top) / 2};
    center_screen := center_client;
    ClientToScreen(window, *center_screen);

    cursor: POINT;
    GetCursorPos(*cursor);

    if camera.mouse_initialized {
        dx := cursor.x - center_screen.x;
        dy := cursor.y - center_screen.y;
        update_angles_with_deltas(*camera.camera, dx, dy, 1.0);
    } else {
        camera.mouse_initialized = true;
    }

    SetCursorPos(center_screen.x, center_screen.y);
}

update_gpu_camera :: (camera: *GPU_Camera_Controller, window: Window_Creation.Window_Type, dt: float32) {
    update_gpu_mouse_look(camera, window);

    forward := get_forward(*camera.camera);
    right := get_right(*camera.camera);

    move: Vector3;
    if key_down(cast(s32)#char "W") move += forward;
    if key_down(cast(s32)#char "S") move -= forward;
    if key_down(cast(s32)#char "D") move += right;
    if key_down(cast(s32)#char "A") move -= right;
    if key_down(VK_SPACE) move.y += 1.0;
    if key_down(VK_SHIFT) move.y -= 1.0;

    speed := camera.base_speed;
    if key_down(VK_TAB) speed *= camera.fast_multiplier;

    if dot_vec3_fast(move, move) > 0.0 {
        camera.position += normalize_hot(move) * speed * dt;
    }
}

make_gpu_look_at_view_matrix :: (eye: Vector3, target: Vector3) -> Matrix4 {
    forward := normalize_hot(target - eye);
    up_reference := Vector3.{0, 1, 0};
    if abs(dot_vec3_fast(forward, up_reference)) > 0.95 up_reference = .{0, 0, 1};
    right := normalize_hot(cross_vec3_fast(forward, up_reference));
    up := cross_vec3_fast(right, forward);
    backward := -forward;

    m := Matrix4_Identity;
    m._11 = right.x;
    m._12 = right.y;
    m._13 = right.z;
    m._14 = -dot_vec3_fast(right, eye);

    m._21 = up.x;
    m._22 = up.y;
    m._23 = up.z;
    m._24 = -dot_vec3_fast(up, eye);

    m._31 = backward.x;
    m._32 = backward.y;
    m._33 = backward.z;
    m._34 = -dot_vec3_fast(backward, eye);
    return m;
}

gpu_asset_camera :: (scene: *Base_Scene) -> Matrix4, Vector3 {
    if scene == null || !scene.has_bounds return make_gpu_view_matrix(), .{0, 0, 0};

    center := (scene.min_p + scene.max_p) * 0.5;
    extent := scene.max_p - scene.min_p;
    radius := max(max(extent.x, extent.y), extent.z) * 0.5;
    distance := max(radius * 2.6, cast(float32)2.5);
    eye := center + Vector3.{0, radius * 0.35 + 0.4, distance};
    return make_gpu_look_at_view_matrix(eye, center), eye;
}

make_gpu_initial_camera :: (scene: *Base_Scene = null) -> GPU_Camera_Controller {
    camera: GPU_Camera_Controller;
    camera.position = .{0, 0.15, 3.0};
    camera.fov = ONE_SIXTH_TURN;
    if scene == null || !scene.has_bounds return camera;

    center := (scene.min_p + scene.max_p) * 0.5;
    extent := scene.max_p - scene.min_p;
    radius := max(max(extent.x, extent.y), extent.z) * 0.5;
    distance := max(radius * 2.6, cast(float32)2.5);
    camera.position = center + Vector3.{0, radius * 0.35 + 0.4, distance};
    camera.base_speed = max(radius * 0.65, cast(float32)2.8);
    camera.yaw = 0.0;
    camera.pitch = -0.18 / (cast(float32)2.0 * cast(float32)3.14159265359);
    return camera;
}

set_common_uniforms :: (renderer: *Gpu_Style_Vertex_Color_Renderer, world_to_camera: Matrix4, camera_to_clip: Matrix4) {
    glUseProgram(renderer.shader_program_gl_handle);
    set_world_to_camera_uniform(renderer, world_to_camera);
    set_camera_to_clip_uniform(renderer, camera_to_clip);
    glUseProgram(0);
}

set_common_uniforms :: (renderer: *Gpu_Style_Blinn_Phong_Renderer, world_to_camera: Matrix4, camera_to_clip: Matrix4, camera_position: Vector3) {
    glUseProgram(renderer.shader_program_gl_handle);
    set_world_to_camera_uniform(renderer, world_to_camera);
    set_camera_to_clip_uniform(renderer, camera_to_clip);
    set_camera_position_uniform(renderer, camera_position);
    set_ambient_uniform(renderer, 0.16);
    set_specular_strength_uniform(renderer, 0.25);
    set_fallback_light_direction_uniform(renderer, normalize(Vector3.{0.35, 0.80, 0.45}));
    set_directional_light_count_uniform(renderer, 1);
    set_directional_light_0_direction_uniform(renderer, normalize(Vector3.{0.35, 0.80, 0.45}));
    set_directional_light_0_color_uniform(renderer, .{1.0, 0.96, 0.88});
    set_directional_light_0_intensity_uniform(renderer, 0.85);
    set_point_light_count_uniform(renderer, 1);
    set_point_light_0_position_uniform(renderer, .{-0.9, 0.65, -1.2});
    set_point_light_0_color_uniform(renderer, .{0.25, 0.50, 1.0});
    set_point_light_0_intensity_uniform(renderer, 0.7);
    set_point_light_0_range_uniform(renderer, 3.0);
    set_spot_light_count_uniform(renderer, 1);
    set_spot_light_0_position_uniform(renderer, .{1.0, 1.2, -1.0});
    set_spot_light_0_direction_uniform(renderer, normalize(Vector3.{-0.45, -0.65, -0.35}));
    set_spot_light_0_color_uniform(renderer, .{1.0, 0.42, 0.18});
    set_spot_light_0_intensity_uniform(renderer, 0.55);
    set_spot_light_0_range_uniform(renderer, 3.2);
    set_spot_light_0_inner_cos_uniform(renderer, 0.92);
    set_spot_light_0_outer_cos_uniform(renderer, 0.72);
    glUseProgram(0);
}

set_common_uniforms :: (renderer: *Gpu_Style_Pbr_Renderer, world_to_camera: Matrix4, camera_to_clip: Matrix4, camera_position: Vector3) {
    glUseProgram(renderer.shader_program_gl_handle);
    set_world_to_camera_uniform(renderer, world_to_camera);
    set_camera_to_clip_uniform(renderer, camera_to_clip);
    set_camera_position_uniform(renderer, camera_position);
    set_ambient_strength_uniform(renderer, 0.16);
    glUseProgram(0);
}

set_scene_light_uniforms :: (renderer: *Gpu_Style_Blinn_Phong_Renderer, scene: *Blinn_Phong_Scene) {
    glUseProgram(renderer.shader_program_gl_handle);

    directional_count := min(scene.directional_lights.count, 1);
    set_directional_light_count_uniform(renderer, xx directional_count);
    if directional_count > 0 {
        light := scene.directional_lights[0];
        set_directional_light_0_direction_uniform(renderer, normalize_hot(light.direction));
        set_directional_light_0_color_uniform(renderer, light.color);
        set_directional_light_0_intensity_uniform(renderer, light.intensity);
    }

    point_count := min(scene.point_lights.count, 1);
    set_point_light_count_uniform(renderer, xx point_count);
    if point_count > 0 {
        light := scene.point_lights[0];
        set_point_light_0_position_uniform(renderer, light.position);
        set_point_light_0_color_uniform(renderer, light.color);
        set_point_light_0_intensity_uniform(renderer, light.intensity);
        set_point_light_0_range_uniform(renderer, light.range);
    }

    spot_count := min(scene.spot_lights.count, 1);
    set_spot_light_count_uniform(renderer, xx spot_count);
    if spot_count > 0 {
        light := scene.spot_lights[0];
        set_spot_light_0_position_uniform(renderer, light.position);
        set_spot_light_0_direction_uniform(renderer, normalize_hot(light.direction));
        set_spot_light_0_color_uniform(renderer, light.color);
        set_spot_light_0_intensity_uniform(renderer, light.intensity);
        set_spot_light_0_range_uniform(renderer, light.range);
        set_spot_light_0_inner_cos_uniform(renderer, light.inner_cos);
        set_spot_light_0_outer_cos_uniform(renderer, light.outer_cos);
    }

    glUseProgram(0);
}

set_scene_light_uniforms :: (renderer: *Gpu_Style_Pbr_Renderer, scene: *PBR_Scene) {
    glUseProgram(renderer.shader_program_gl_handle);

    directional_count := min(scene.directional_lights.count, 1);
    set_directional_light_count_uniform(renderer, xx directional_count);
    if directional_count > 0 {
        light := scene.directional_lights[0];
        set_directional_light_0_direction_uniform(renderer, normalize_hot(light.direction));
        set_directional_light_0_color_uniform(renderer, light.color);
        set_directional_light_0_intensity_uniform(renderer, light.intensity);
    }

    glUseProgram(0);
}

run_vertex_color_testbed :: (geometry: GPU_Testbed_Geometry, lp: *Looping_Program, window: Window_Creation.Window_Type, camera: *GPU_Camera_Controller) {
    renderer: Gpu_Style_Vertex_Color_Renderer;
    init(*renderer);
    defer deinit(*renderer);

    renderable: Gpu_Style_Vertex_Color_Renderable;
    assign_geometry_copy(*renderable, geometry);
    if !buffer_object(*renderer, *renderable) {
        print("Failed to buffer generated vertex color renderable.\n");
        deinit(*renderable);
        return;
    }
    defer deinit(*renderable, *renderer);

    while !lp.end_program {
        render_gpu_frame_start(lp);
        update_gpu_camera(camera, window, xx lp.delta_time);
        t := cast(float32) lp.current_time_sec;

        glClearColor(22.0 / 255.0, 16.0 / 255.0, 14.0 / 255.0, 1.0);
        glClear(GL_COLOR_BUFFER_BIT | GL_DEPTH_BUFFER_BIT);

        set_common_uniforms(*renderer, get_world_to_camera_matrix(*camera.camera), make_gpu_projection_matrix(camera));
        set_local_to_world_matrix(*renderer, renderable, make_gpu_axis_rotation_matrix(.{0.35, 0.75, 1.0}, t));
        queue_render(*renderer, renderable);
        render(*renderer);

        render_gpu_frame_end(lp, window);
    }
}

make_vertex_color_renderable_from_primitive :: (primitive: *Triangles_Vertex_Color) -> Gpu_Style_Vertex_Color_Renderable {
    renderable: Gpu_Style_Vertex_Color_Renderable;
    array_copy(*renderable.indices, primitive.indices);
    array_copy(*renderable.positions, primitive.positions);
    array_copy(*renderable.colors, primitive.rgb_colors);
    return renderable;
}

run_vertex_color_gltf :: (scene: *Vertex_Color_Scene, lp: *Looping_Program, window: Window_Creation.Window_Type, camera: *GPU_Camera_Controller) {
    renderer: Gpu_Style_Vertex_Color_Renderer;
    init(*renderer);
    defer deinit(*renderer);

    renderables: [..] Gpu_Style_Vertex_Color_Renderable;
    for * primitive: scene.primitives {
        renderable := make_vertex_color_renderable_from_primitive(primitive);
        if !buffer_object(*renderer, *renderable) {
            print("Failed to buffer generated vertex-color glTF primitive.\n");
            deinit(*renderable);
            continue;
        }

        if primitive.local_to_world_index >= 0 && primitive.local_to_world_index < scene.local_to_world_matrices.count {
            set_local_to_world_matrix(*renderer, renderable, scene.local_to_world_matrices[primitive.local_to_world_index]);
        }
        array_add(*renderables, renderable);
    }
    defer {
        for * renderable: renderables deinit(renderable, *renderer);
        array_free(renderables);
    }

    while !lp.end_program {
        render_gpu_frame_start(lp);
        update_gpu_camera(camera, window, xx lp.delta_time);

        glClearColor(22.0 / 255.0, 16.0 / 255.0, 14.0 / 255.0, 1.0);
        glClear(GL_COLOR_BUFFER_BIT | GL_DEPTH_BUFFER_BIT);

        set_common_uniforms(*renderer, get_world_to_camera_matrix(*camera.camera), make_gpu_projection_matrix(camera));
        for renderable: renderables queue_render(*renderer, renderable);
        render(*renderer);

        render_gpu_frame_end(lp, window);
    }
}

run_blinn_phong_testbed :: (geometry: GPU_Testbed_Geometry, lp: *Looping_Program, window: Window_Creation.Window_Type, camera: *GPU_Camera_Controller) {
    renderer: Gpu_Style_Blinn_Phong_Renderer;
    init(*renderer);
    defer deinit(*renderer);

    renderable: Gpu_Style_Blinn_Phong_Renderable;
    assign_geometry_copy(*renderable, geometry);
    if !buffer_object(*renderer, *renderable) {
        print("Failed to buffer generated Blinn-Phong renderable.\n");
        deinit(*renderable);
        return;
    }
    defer deinit(*renderable, *renderer);

    while !lp.end_program {
        render_gpu_frame_start(lp);
        update_gpu_camera(camera, window, xx lp.delta_time);
        t := cast(float32) lp.current_time_sec;

        glClearColor(22.0 / 255.0, 16.0 / 255.0, 14.0 / 255.0, 1.0);
        glClear(GL_COLOR_BUFFER_BIT | GL_DEPTH_BUFFER_BIT);

        set_common_uniforms(*renderer, get_world_to_camera_matrix(*camera.camera), make_gpu_projection_matrix(camera), camera.position);
        set_local_to_world_matrix(*renderer, renderable, make_gpu_axis_rotation_matrix(.{0.35, 0.75, 1.0}, t));
        queue_render(*renderer, renderable);
        render(*renderer);

        render_gpu_frame_end(lp, window);
    }
}

run_pbr_testbed :: (geometry: GPU_Testbed_Geometry, lp: *Looping_Program, window: Window_Creation.Window_Type, camera: *GPU_Camera_Controller) {
    renderer: Gpu_Style_Pbr_Renderer;
    init(*renderer);
    defer deinit(*renderer);

    renderable: Gpu_Style_Pbr_Renderable;
    array_copy(*renderable.indices, geometry.indices);
    array_copy(*renderable.positions, geometry.positions);
    array_copy(*renderable.normals, geometry.normals);
    array_copy(*renderable.tangents, geometry.tangents);
    array_copy(*renderable.uvs, geometry.uvs);
    array_resize(*renderable.material_indices, geometry.material_indices.count);
    for material_index, i: geometry.material_indices renderable.material_indices[i] = cast(u32)max(material_index, 0);

    if !buffer_object(*renderer, *renderable) {
        print("Failed to buffer generated PBR renderable.\n");
        deinit(*renderable);
        return;
    }
    defer deinit(*renderable, *renderer);

    while !lp.end_program {
        render_gpu_frame_start(lp);
        update_gpu_camera(camera, window, xx lp.delta_time);
        t := cast(float32) lp.current_time_sec;

        glClearColor(22.0 / 255.0, 16.0 / 255.0, 14.0 / 255.0, 1.0);
        glClear(GL_COLOR_BUFFER_BIT | GL_DEPTH_BUFFER_BIT);

        set_common_uniforms(*renderer, get_world_to_camera_matrix(*camera.camera), make_gpu_projection_matrix(camera), camera.position);
        set_local_to_world_matrix(*renderer, renderable, make_gpu_axis_rotation_matrix(.{0.35, 0.75, 1.0}, t));
        queue_render(*renderer, renderable);
        render(*renderer);

        render_gpu_frame_end(lp, window);
    }
}

make_blinn_phong_renderable_from_primitive :: (primitive: *Triangles_Blinn_Phong) -> Gpu_Style_Blinn_Phong_Renderable {
    renderable: Gpu_Style_Blinn_Phong_Renderable;
    array_copy(*renderable.indices, primitive.indices);
    array_copy(*renderable.positions, primitive.positions);
    array_copy(*renderable.normals, primitive.normals);
    array_copy(*renderable.tangents, primitive.tangents);
    array_copy(*renderable.uvs, primitive.uvs);
    array_resize(*renderable.material_indices, primitive.positions.count);
    for * material_index: renderable.material_indices material_index.* = primitive.material_index;
    return renderable;
}

pbr_material_for_primitive :: (scene: *PBR_Scene, material_index: s32) -> GPU_Style_PBR_Material {
    if material_index >= 0 && material_index < scene.materials.count return scene.materials[material_index];
    return gpu_style_pbr_material_from_gltf(null);
}

GPU_PBR_MATERIAL_TABLE_SLOTS  :: 4;
GPU_PBR_MATERIAL_TABLE_TEXELS :: GPU_STYLE_PBR_MAX_MATERIALS * GPU_PBR_MATERIAL_TABLE_SLOTS;

GPU_BLINN_PHONG_MATERIAL_TABLE_SLOTS  :: 5;
GPU_BLINN_PHONG_MATERIAL_TABLE_TEXELS :: GPU_STYLE_BLINN_PHONG_MAX_MATERIALS * GPU_BLINN_PHONG_MATERIAL_TABLE_SLOTS;

GPU_Blinn_Phong_Packed_Resources :: struct {
    using #as packed_texture_base: Packed_Texture_Rendering_Base;
    blinn_phong_material_table_gl_id: GLuint;
}

GPU_PBR_Packed_Resources :: struct {
    using #as packed_texture_base: Packed_Texture_Rendering_Base;
    pbr_material_table_gl_id: GLuint;
}

packed_lookup_for_texture_index :: (
    scene: *Base_Scene,
    lookup_table: *Table(string, Packed_Texture_Lookup),
    texture_index: s32
) -> texture_layer: s32, bounding_box_index: s32 {
    if texture_index < 0 || texture_index >= scene.texture_paths.count return -1, -1;
    texture_path := scene.texture_paths[texture_index];
    if texture_path.count == 0 return -1, -1;

    lookup, found := find_packed_texture(lookup_table, texture_path);
    if !found {
        log("Could not find packed material texture '%'; using shader fallback", texture_path);
        return -1, -1;
    }

    return lookup.container_index, lookup.metadata_index;
}

upload_blinn_phong_material_table :: (resources: *GPU_Blinn_Phong_Packed_Resources, scene: *Blinn_Phong_Scene) {
    lookup_table := build_packed_texture_lookup_table(*resources.metadata);

    material_texels: [GPU_BLINN_PHONG_MATERIAL_TABLE_TEXELS] Vector4;
    material_count := min(scene.materials.count, GPU_STYLE_BLINN_PHONG_MAX_MATERIALS);

    for material_index: 0..material_count - 1 {
        material := scene.materials[material_index];
        diffuse_layer, diffuse_bbox := packed_lookup_for_texture_index(*scene.base, *lookup_table, material.diffuse_texture_index);
        normal_layer, normal_bbox := packed_lookup_for_texture_index(*scene.base, *lookup_table, material.normal_texture_index);
        sg_layer, sg_bbox := packed_lookup_for_texture_index(*scene.base, *lookup_table, material.specular_glossiness_texture_index);

        texel_index := material_index * GPU_BLINN_PHONG_MATERIAL_TABLE_SLOTS;
        material_texels[texel_index + 0] = .{cast(float32)diffuse_layer, cast(float32)diffuse_bbox, 0, 0};
        material_texels[texel_index + 1] = material.diffuse_factor;
        material_texels[texel_index + 2] = .{cast(float32)normal_layer, cast(float32)normal_bbox, material.normal_texture_scale, 0};
        material_texels[texel_index + 3] = .{
            cast(float32)sg_layer,
            cast(float32)sg_bbox,
            clamp01(material.glossiness_factor),
            0
        };
        material_texels[texel_index + 4] = .{material.specular_factor.x, material.specular_factor.y, material.specular_factor.z, 1};
    }

    glActiveTexture(GL_TEXTURE2);
    glGenTextures(1, *resources.blinn_phong_material_table_gl_id);
    glBindTexture(GL_TEXTURE_1D, resources.blinn_phong_material_table_gl_id);
    glTexImage1D(GL_TEXTURE_1D, 0, GL_RGBA32F, GPU_BLINN_PHONG_MATERIAL_TABLE_TEXELS, 0, GL_RGBA, GL_FLOAT, material_texels.data);
    glTexParameteri(GL_TEXTURE_1D, GL_TEXTURE_MIN_FILTER, GL_NEAREST);
    glTexParameteri(GL_TEXTURE_1D, GL_TEXTURE_MAG_FILTER, GL_NEAREST);
    glTexParameteri(GL_TEXTURE_1D, GL_TEXTURE_WRAP_S, GL_CLAMP_TO_EDGE);
    glActiveTexture(GL_TEXTURE0);
}

upload_pbr_material_table :: (resources: *GPU_PBR_Packed_Resources, scene: *PBR_Scene) {
    lookup_table := build_packed_texture_lookup_table(*resources.metadata);

    material_texels: [GPU_PBR_MATERIAL_TABLE_TEXELS] Vector4;
    material_count := min(scene.materials.count, GPU_STYLE_PBR_MAX_MATERIALS);

    for material_index: 0..material_count - 1 {
        material := scene.materials[material_index];
        base_layer, base_bbox := packed_lookup_for_texture_index(*scene.base, *lookup_table, material.base_color_texture_index);
        normal_layer, normal_bbox := packed_lookup_for_texture_index(*scene.base, *lookup_table, material.normal_texture_index);
        mr_layer, mr_bbox := packed_lookup_for_texture_index(*scene.base, *lookup_table, material.metallic_roughness_texture_index);

        texel_index := material_index * GPU_PBR_MATERIAL_TABLE_SLOTS;
        material_texels[texel_index + 0] = .{cast(float32)base_layer, cast(float32)base_bbox, 0, 0};
        material_texels[texel_index + 1] = material.base_color_factor;
        material_texels[texel_index + 2] = .{cast(float32)normal_layer, cast(float32)normal_bbox, 0, 0};
        material_texels[texel_index + 3] = .{
            cast(float32)mr_layer,
            cast(float32)mr_bbox,
            clamp01(material.metallic_factor),
            min(max(material.roughness_factor, 0.04), 1.0)
        };
    }

    glActiveTexture(GL_TEXTURE2);
    glGenTextures(1, *resources.pbr_material_table_gl_id);
    glBindTexture(GL_TEXTURE_1D, resources.pbr_material_table_gl_id);
    glTexImage1D(GL_TEXTURE_1D, 0, GL_RGBA32F, GPU_PBR_MATERIAL_TABLE_TEXELS, 0, GL_RGBA, GL_FLOAT, material_texels.data);
    glTexParameteri(GL_TEXTURE_1D, GL_TEXTURE_MIN_FILTER, GL_NEAREST);
    glTexParameteri(GL_TEXTURE_1D, GL_TEXTURE_MAG_FILTER, GL_NEAREST);
    glTexParameteri(GL_TEXTURE_1D, GL_TEXTURE_WRAP_S, GL_CLAMP_TO_EDGE);
    glActiveTexture(GL_TEXTURE0);
}

init :: (resources: *GPU_Blinn_Phong_Packed_Resources, scene: *Blinn_Phong_Scene) {
    texture_paths: [..] string;
    defer array_free(texture_paths);
    for path: scene.texture_paths {
        if path.count > 0 array_add(*texture_paths, path);
    }

    if texture_paths.count > 0 {
        pack_texture_paths(4096, true, texture_paths);
    }

    init(*resources.packed_texture_base);
    upload_blinn_phong_material_table(resources, scene);
}

init :: (resources: *GPU_PBR_Packed_Resources, scene: *PBR_Scene) {
    texture_paths: [..] string;
    defer array_free(texture_paths);
    for path: scene.texture_paths {
        if path.count > 0 array_add(*texture_paths, path);
    }

    if texture_paths.count > 0 {
        pack_texture_paths(4096, true, texture_paths);
    }

    init(*resources.packed_texture_base);
    upload_pbr_material_table(resources, scene);
}

deinit :: (resources: *GPU_Blinn_Phong_Packed_Resources) {
    if resources.blinn_phong_material_table_gl_id != 0 glDeleteTextures(1, *resources.blinn_phong_material_table_gl_id);
    if resources.packed_texture_array_gl_id != 0 glDeleteTextures(1, *resources.packed_texture_array_gl_id);
    if resources.packed_texture_bounding_boxes_gl_id != 0 glDeleteTextures(1, *resources.packed_texture_bounding_boxes_gl_id);
    resources.* = .{};
}

deinit :: (resources: *GPU_PBR_Packed_Resources) {
    if resources.pbr_material_table_gl_id != 0 glDeleteTextures(1, *resources.pbr_material_table_gl_id);
    if resources.packed_texture_array_gl_id != 0 glDeleteTextures(1, *resources.packed_texture_array_gl_id);
    if resources.packed_texture_bounding_boxes_gl_id != 0 glDeleteTextures(1, *resources.packed_texture_bounding_boxes_gl_id);
    resources.* = .{};
}

bind_blinn_phong_packed_resources :: (renderer: *Gpu_Style_Blinn_Phong_Renderer, resources: *GPU_Blinn_Phong_Packed_Resources) {
    glUseProgram(renderer.shader_program_gl_handle);
    set_packed_textures_uniform(renderer, 0);
    set_packed_texture_bounding_boxes_uniform(renderer, 1);
    set_blinn_phong_material_table_uniform(renderer, 2);
    glUseProgram(0);

    bind_packed_textures(resources.packed_texture_base);

    glActiveTexture(GL_TEXTURE2);
    glBindTexture(GL_TEXTURE_1D, resources.blinn_phong_material_table_gl_id);
    glActiveTexture(GL_TEXTURE0);
}

bind_pbr_packed_resources :: (renderer: *Gpu_Style_Pbr_Renderer, resources: *GPU_PBR_Packed_Resources) {
    glUseProgram(renderer.shader_program_gl_handle);
    set_packed_textures_uniform(renderer, 0);
    set_packed_texture_bounding_boxes_uniform(renderer, 1);
    set_pbr_material_table_uniform(renderer, 2);
    glUseProgram(0);

    bind_packed_textures(resources.packed_texture_base);

    glActiveTexture(GL_TEXTURE2);
    glBindTexture(GL_TEXTURE_1D, resources.pbr_material_table_gl_id);
    glActiveTexture(GL_TEXTURE0);
}

make_pbr_renderable_from_primitive :: (scene: *PBR_Scene, primitive: *Triangles_PBR) -> Gpu_Style_Pbr_Renderable {
    renderable: Gpu_Style_Pbr_Renderable;
    array_copy(*renderable.indices, primitive.indices);
    array_copy(*renderable.positions, primitive.positions);
    array_copy(*renderable.normals, primitive.normals);
    array_copy(*renderable.tangents, primitive.tangents);
    array_copy(*renderable.uvs, primitive.uvs);

    material_index := primitive.material_index;
    if material_index < 0 || material_index >= scene.materials.count material_index = 0;
    array_resize(*renderable.material_indices, primitive.positions.count);
    for vertex_index: 0..primitive.positions.count - 1 renderable.material_indices[vertex_index] = cast(u32)material_index;

    return renderable;
}

run_blinn_phong_gltf :: (scene: *Blinn_Phong_Scene, lp: *Looping_Program, window: Window_Creation.Window_Type, camera: *GPU_Camera_Controller) {
    renderer: Gpu_Style_Blinn_Phong_Renderer;
    init(*renderer);
    defer deinit(*renderer);

    packed_resources: GPU_Blinn_Phong_Packed_Resources;
    init(*packed_resources, scene);
    defer deinit(*packed_resources);

    renderables: [..] Gpu_Style_Blinn_Phong_Renderable;
    for * primitive: scene.primitives {
        renderable := make_blinn_phong_renderable_from_primitive(primitive);
        if !buffer_object(*renderer, *renderable) {
            print("Failed to buffer generated Blinn-Phong glTF primitive.\n");
            deinit(*renderable);
            continue;
        }

        if primitive.local_to_world_index >= 0 && primitive.local_to_world_index < scene.local_to_world_matrices.count {
            set_local_to_world_matrix(*renderer, renderable, scene.local_to_world_matrices[primitive.local_to_world_index]);
        }
        array_add(*renderables, renderable);
    }
    defer {
        for * renderable: renderables deinit(renderable, *renderer);
        array_free(renderables);
    }

    while !lp.end_program {
        render_gpu_frame_start(lp);
        update_gpu_camera(camera, window, xx lp.delta_time);

        glClearColor(22.0 / 255.0, 16.0 / 255.0, 14.0 / 255.0, 1.0);
        glClear(GL_COLOR_BUFFER_BIT | GL_DEPTH_BUFFER_BIT);

        set_common_uniforms(*renderer, get_world_to_camera_matrix(*camera.camera), make_gpu_projection_matrix(camera), camera.position);
        set_scene_light_uniforms(*renderer, scene);
        bind_blinn_phong_packed_resources(*renderer, *packed_resources);
        for renderable: renderables queue_render(*renderer, renderable);
        render(*renderer);

        render_gpu_frame_end(lp, window);
    }
}

run_pbr_gltf :: (scene: *PBR_Scene, lp: *Looping_Program, window: Window_Creation.Window_Type, camera: *GPU_Camera_Controller) {
    renderer: Gpu_Style_Pbr_Renderer;
    init(*renderer);
    defer deinit(*renderer);

    packed_resources: GPU_PBR_Packed_Resources;
    init(*packed_resources, scene);
    defer deinit(*packed_resources);

    renderables: [..] Gpu_Style_Pbr_Renderable;
    for * primitive: scene.primitives {
        renderable := make_pbr_renderable_from_primitive(scene, primitive);
        if !buffer_object(*renderer, *renderable) {
            print("Failed to buffer generated PBR glTF primitive.\n");
            deinit(*renderable);
            continue;
        }

        if primitive.local_to_world_index >= 0 && primitive.local_to_world_index < scene.local_to_world_matrices.count {
            set_local_to_world_matrix(*renderer, renderable, scene.local_to_world_matrices[primitive.local_to_world_index]);
        }

        array_add(*renderables, renderable);
    }
    defer {
        for * renderable: renderables deinit(renderable, *renderer);
        array_free(renderables);
    }

    while !lp.end_program {
        render_gpu_frame_start(lp);
        update_gpu_camera(camera, window, xx lp.delta_time);

        glClearColor(22.0 / 255.0, 16.0 / 255.0, 14.0 / 255.0, 1.0);
        glClear(GL_COLOR_BUFFER_BIT | GL_DEPTH_BUFFER_BIT);

        set_common_uniforms(*renderer, get_world_to_camera_matrix(*camera.camera), make_gpu_projection_matrix(camera), camera.position);
        set_scene_light_uniforms(*renderer, scene);
        bind_pbr_packed_resources(*renderer, *packed_resources);
        for renderable: renderables queue_render(*renderer, renderable);
        render(*renderer);

        render_gpu_frame_end(lp, window);
    }
}

render_gpu_frame_start :: (lp: *Looping_Program) {
    mark_frame_start(lp);
    Input.update_window_events();

    for Input.events_this_frame {
        if it.type == .QUIT lp.end_program = true;
        if it.type == .KEYBOARD && it.key_pressed && it.key_code == .ESCAPE lp.end_program = true;
    }

    glViewport(0, 0, 1280, 720);
}

render_gpu_frame_end :: (lp: *Looping_Program, window: Window_Creation.Window_Type) {
    Simp.swap_buffers(window, false);
    sleep_to_maintain_max_fps(lp);
    mark_frame_end(lp);
}

debug_file_browser_up_simulation :: () {
    print("=== file browser up simulation ===\n");

    state: UI_File_Select_State;
    ui_file_select_set_directory(*state, "data/models");
    defer ui_file_select_destroy(*state);

    for step: 0..10 {
        ui_file_select_refresh(*state);
        print("step %: current='%' error=% entries=%\n", step, state.current_directory, state.had_error, state.entries.count);
        if state.had_error {
            print("  error_message='%'\n", state.error_message);
        }

        visible_count := min(state.entries.count, 6);
        for i: 0..visible_count - 1 {
            entry := state.entries[i];
            kind := ifx entry.is_directory then "dir " else "file";
            print("  % %: name='%' full='%' directory=%\n", kind, i, entry.name, entry.full_path, entry.is_directory);
        }

        parent := ui_file_select_parent_directory(state.current_directory);
        print("  up -> '%'\n", parent);
        ui_file_select_set_directory(*state, parent);
    }

    print("=== end file browser up simulation ===\n");
}

should_exit_after_file_browser_debug :: () -> bool {
    args := get_command_line_arguments();
    defer array_reset(*args);

    for args {
        if it == "--debug-file-browser-up" return true;
    }

    return false;
}

main :: () {
    debug_file_browser_up_simulation();
    if should_exit_after_file_browser_debug() return;

    wp3 := New(Windowed_Program_3D);
    wp3.window_name = "tbx_benchmark_gpu";
    wp3.movement_mode = .GOD;

    init(wp3);

    while !wp3.end_program {
        mark_frame_start(wp3);

        per_frame_update(wp3);
        render_scene(wp3);

        sleep_to_maintain_max_fps(wp3);
        mark_frame_end(wp3);
    }

    deinit(wp3);
    free(wp3);
}
