#import "Basic";
#import "Math";
#import "Windows";
#import "stb_image";

#import "tbx/assets";
#import "tbx/camera";
#import "tbx/engine";
#import "tbx/geometry";
#import "tbx/lighting";
#import "tbx/math";
#import "tbx/model_loading";
#import "tbx/software_rasterizer";
#import "tbx/turns";

user32 :: #system_library "user32";
SetCursorPos :: (x: s32, y: s32) -> s32 #foreign user32;

Triangles_Color_Normal :: struct {
    indices: [..] u32;
    positions: [..] Vector3;
    rgb_colors: [..] Vector3;
    normals: [..] Vector3;
}

Options :: struct {
    renderer: Renderer_Mode = .Blinn_Phong;
    gltf_path: string;
}

Camera_Controller :: struct {
    using #as camera: Camera;

    base_speed: float32 = 2.8;
    fast_multiplier: float32 = 4.0;
    mouse_initialized: bool = false;
}

deinit :: (mesh: *Triangles_Color_Normal) {
    array_free(mesh.indices);
    array_free(mesh.positions);
    array_free(mesh.rgb_colors);
    array_free(mesh.normals);
}

print_usage :: () {
    print("Usage: tbx_benchmark.exe [blinn_phong | pbr] [--gltf path/to/model.gltf]\n");
    print("       tbx_benchmark.exe --renderer <blinn_phong | pbr> [--gltf path/to/model.gltf]\n");
}

parse_options :: () -> Options {
    args := get_command_line_arguments();
    defer array_reset(*args);

    options: Options;
    selected := "blinn_phong";
    for i: 1..args.count - 1 {
        arg := args[i];
        if arg == "--help" || arg == "-h" {
            print_usage();
            exit(0);
        }

        if arg == "--renderer" && i + 1 < args.count {
            selected = args[i + 1];
            continue;
        }

        if arg == "--gltf" && i + 1 < args.count {
            options.gltf_path = args[i + 1];
            continue;
        }

        if arg == "blinn_phong" || arg == "pbr" {
            selected = arg;
        }
    }

    if selected == "blinn_phong" options.renderer = .Blinn_Phong;
    else if selected == "pbr" options.renderer = .PBR;
    else {
        print("Unknown renderer '%'.\n", selected);
        print_usage();
        exit(1);
    }

    return options;
}

renderer_name :: (renderer: Renderer_Mode) -> string {
    if renderer == .Blinn_Phong  return "blinn_phong";
    if renderer == .PBR          return "pbr";
    return "unknown";
}

add_triangle :: (mesh: *Triangles_Color_Normal, p0: Vector3, p1: Vector3, p2: Vector3, color: Vector3) {
    normal := normalized_cross(p2 - p0, p1 - p0);
    base_index := cast(u32)mesh.positions.count;

    array_add(*mesh.indices, base_index + 0);
    array_add(*mesh.indices, base_index + 1);
    array_add(*mesh.indices, base_index + 2);

    array_add(*mesh.positions, p0);
    array_add(*mesh.positions, p1);
    array_add(*mesh.positions, p2);

    array_add(*mesh.rgb_colors, color);
    array_add(*mesh.rgb_colors, color);
    array_add(*mesh.rgb_colors, color);

    array_add(*mesh.normals, normal);
    array_add(*mesh.normals, normal);
    array_add(*mesh.normals, normal);
}

create_box_triangles_color_normal :: (size_x: float32, size_y: float32, size_z: float32, color: Vector3) -> Triangles_Color_Normal {
    mesh: Triangles_Color_Normal;
    box := create_box(.{0, 0, 0}, size_x, size_y, size_z);
    defer deinit(*box);

    for triangle_index: 0..box.indices.count / 3 - 1 {
        i0 := box.indices[triangle_index * 3 + 0];
        i1 := box.indices[triangle_index * 3 + 1];
        i2 := box.indices[triangle_index * 3 + 2];
        add_triangle(*mesh, box.positions[i0], box.positions[i1], box.positions[i2], color);
    }

    return mesh;
}

make_translation_matrix :: (translation: Vector3) -> Matrix4 {
    m := Matrix4_Identity;
    m._14 = translation.x;
    m._24 = translation.y;
    m._34 = translation.z;
    return m;
}

make_axis_rotation_matrix :: (axis: Vector3, angle: float32) -> Matrix4 {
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

make_default_view_matrix :: () -> Matrix4 {
    camera_position := Vector3.{0, 0.15, 0};
    return make_translation_matrix(-camera_position);
}

key_down :: (vk: s32) -> bool {
    return (GetAsyncKeyState(vk) & cast(s16)0x8000) != 0;
}

update_mouse_look :: (camera: *Camera_Controller, swp: *Software_Windowed_Program) {
    if swp.window == null return;

    rect: RECT;
    GetClientRect(swp.window, *rect);
    center_client := POINT.{(rect.right - rect.left) / 2, (rect.bottom - rect.top) / 2};
    center_screen := center_client;
    ClientToScreen(swp.window, *center_screen);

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

update_camera :: (camera: *Camera_Controller, swp: *Software_Windowed_Program, dt: float32) {
    update_mouse_look(camera, swp);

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

make_look_at_view_matrix :: (eye: Vector3, target: Vector3) -> Matrix4 {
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

make_projection_matrix_for_target :: (width: s32, height: s32) -> Matrix4 {
    aspect := cast(float32)width / cast(float32)height;
    return make_projection_matrix(cast(float32)1.0471976, aspect, 0.1, 100.0);
}

asset_camera :: (model: *Base_Scene) -> Matrix4, Vector3 {
    if !model.has_bounds return make_default_view_matrix(), .{0, 0.15, 0};

    center := (model.min_p + model.max_p) * 0.5;
    extent := model.max_p - model.min_p;
    radius := max(max(extent.x, extent.y), extent.z) * 0.5;
    distance := max(radius * 2.6, cast(float32)2.5);
    eye := center + Vector3.{0, radius * 0.35 + 0.4, distance};
    return make_look_at_view_matrix(eye, center), eye;
}

make_initial_camera :: (model: *Base_Scene = null) -> Camera_Controller {
    camera: Camera_Controller;
    camera.position = .{0, 0.15, 0};
    camera.fov = ONE_SIXTH_TURN;
    if model == null || !model.has_bounds return camera;

    center := (model.min_p + model.max_p) * 0.5;
    extent := model.max_p - model.min_p;
    radius := max(max(extent.x, extent.y), extent.z) * 0.5;
    distance := max(radius * 2.6, cast(float32)2.5);
    camera.position = center + Vector3.{0, radius * 0.35 + 0.4, distance};
    camera.base_speed = max(radius * 0.65, cast(float32)2.8);

    camera.yaw = 0.0;
    camera.pitch = -0.18 / (cast(float32)2.0 * cast(float32)3.14159265359);
    return camera;
}

apply_camera :: (pipeline: *GPU_Style_Blinn_Phong_Rendering_Pipeline, camera: Camera_Controller) {
    pipeline.render_context.world_to_camera = get_world_to_camera_matrix(*camera.camera);
    pipeline.render_context.camera_position = camera.position;
}

apply_camera :: (pipeline: *GPU_Style_PBR_Rendering_Pipeline, camera: Camera_Controller) {
    pipeline.render_context.world_to_camera = get_world_to_camera_matrix(*camera.camera);
    pipeline.render_context.camera_position = camera.position;
}

setup_blinn_phong_pipeline :: (pipeline: *GPU_Style_Blinn_Phong_Rendering_Pipeline, swp: *Software_Windowed_Program) {
    pipeline.vertex_shader = gpu_style_blinn_phong_vertex_shader;
    pipeline.fragment_shader = gpu_style_blinn_phong_fragment_shader;
    pipeline.render_context.world_to_camera = make_default_view_matrix();
    pipeline.render_context.camera_to_clip = make_projection_matrix_for_target(swp.framebuffer.width, swp.framebuffer.height);
    pipeline.render_context.camera_position = .{0, 0.15, 0};
    pipeline.render_context.ambient = 0.10;
    pipeline.render_context.specular_strength = 0.24;
    pipeline.render_context.materials[0] = .{
        specular_factor = .{0.5, 0.5, 0.5},
        glossiness_factor = 0.5,
        specular_glossiness_texture_index = -1,
        normal_texture_index = -1,
        normal_texture_scale = 1.0,
    };
    pipeline.render_context.directional_light_count = 1;
    pipeline.render_context.directional_lights[0] = .{
        direction = normalize_hot(Vector3.{0.35, 0.7, 0.55}),
        color = .{0.85, 0.92, 1.0},
        intensity = 0.85,
        enabled = true,
    };
    pipeline.render_context.point_light_count = 1;
    pipeline.render_context.point_lights[0] = .{
        position = .{-0.85, 0.35, -2.35},
        color = .{1.0, 0.32, 0.10},
        intensity = 1.4,
        range = 2.5,
        enabled = true,
    };
    pipeline.render_context.spot_light_count = 1;
    pipeline.render_context.spot_lights[0] = .{
        position = .{0.95, 0.8, -2.0},
        direction = normalize_hot(Vector3.{-0.35, -0.75, -0.45}),
        color = .{0.25, 0.55, 1.0},
        intensity = 1.1,
        range = 3.0,
        inner_cos = 0.92,
        outer_cos = 0.72,
        enabled = true,
    };
}

setup_blinn_phong_pipeline :: (pipeline: *GPU_Style_Blinn_Phong_Rendering_Pipeline, swp: *Software_Windowed_Program, model: *Blinn_Phong_Scene) {
    setup_blinn_phong_pipeline(pipeline, swp);
    view, eye := asset_camera(*model.base);
    pipeline.render_context.world_to_camera = view;
    pipeline.render_context.camera_position = eye;
    for i: 0..model.local_to_world_matrices.count - 1 {
        if i >= GPU_STYLE_BLINN_PHONG_MAX_MATRICES break;
        pipeline.render_context.local_to_world_matrices[i] = model.local_to_world_matrices[i];
    }

    for i: 0..model.textures.count - 1 {
        if i >= GPU_STYLE_BLINN_PHONG_MAX_TEXTURES break;
        pipeline.render_context.textures[i] = *model.textures[i];
    }

    for i: 0..model.materials.count - 1 {
        if i >= GPU_STYLE_BLINN_PHONG_MAX_MATERIALS break;
        pipeline.render_context.materials[i] = model.materials[i];
    }

    directional_count := min(model.directional_lights.count, GPU_STYLE_BLINN_PHONG_MAX_DIRECTIONAL_LIGHTS);
    pipeline.render_context.directional_light_count = cast(s32)directional_count;
    for i: 0..directional_count - 1 {
        pipeline.render_context.directional_lights[i] = .{
            direction = normalize_hot(-model.directional_lights[i].direction),
            color = model.directional_lights[i].color,
            intensity = model.directional_lights[i].intensity,
            enabled = model.directional_lights[i].enabled,
        };
    }

    point_count := min(model.point_lights.count, GPU_STYLE_BLINN_PHONG_MAX_POINT_LIGHTS);
    pipeline.render_context.point_light_count = cast(s32)point_count;
    for i: 0..point_count - 1 {
        pipeline.render_context.point_lights[i] = .{
            position = model.point_lights[i].position,
            color = model.point_lights[i].color,
            intensity = model.point_lights[i].intensity,
            range = model.point_lights[i].range,
            enabled = model.point_lights[i].enabled,
        };
    }

    spot_count := min(model.spot_lights.count, GPU_STYLE_BLINN_PHONG_MAX_SPOT_LIGHTS);
    pipeline.render_context.spot_light_count = cast(s32)spot_count;
    for i: 0..spot_count - 1 {
        pipeline.render_context.spot_lights[i] = .{
            position = model.spot_lights[i].position,
            direction = model.spot_lights[i].direction,
            color = model.spot_lights[i].color,
            intensity = model.spot_lights[i].intensity,
            range = model.spot_lights[i].range,
            inner_cos = model.spot_lights[i].inner_cos,
            outer_cos = model.spot_lights[i].outer_cos,
            enabled = model.spot_lights[i].enabled,
        };
    }
}

setup_pbr_pipeline :: (pipeline: *GPU_Style_PBR_Rendering_Pipeline, swp: *Software_Windowed_Program) {
    pipeline.vertex_shader = gpu_style_pbr_vertex_shader;
    pipeline.fragment_shader = gpu_style_pbr_fragment_shader;
    pipeline.render_context.world_to_camera = make_default_view_matrix();
    pipeline.render_context.camera_to_clip = make_projection_matrix_for_target(swp.framebuffer.width, swp.framebuffer.height);
    pipeline.render_context.camera_position = .{0, 0.15, 0};
    pipeline.render_context.ambient_strength = 0.035;
    pipeline.render_context.materials[0] = .{
        base_color_factor = .{0.40, 0.70, 1.0, 1.0},
        metallic_factor = 0.0,
        roughness_factor = 0.42,
        base_color_texture_index = -1,
        metallic_roughness_texture_index = -1,
        normal_texture_index = -1,
        double_sided = false,
    };
    pipeline.render_context.directional_light_count = 1;
    pipeline.render_context.directional_lights[0] = .{
        direction = normalize_hot(Vector3.{-0.35, -0.8, -0.45}),
        color = .{0.95, 0.98, 1.0},
        intensity = 2.0,
        enabled = true,
    };
    pipeline.render_context.point_light_count = 1;
    pipeline.render_context.point_lights[0] = .{
        position = .{-0.85, 0.35, -2.35},
        color = .{1.0, 0.32, 0.10},
        intensity = 3.2,
        range = 2.6,
        enabled = true,
    };
    pipeline.render_context.spot_light_count = 1;
    pipeline.render_context.spot_lights[0] = .{
        position = .{0.95, 0.8, -2.0},
        direction = normalize_hot(Vector3.{-0.35, -0.75, -0.45}),
        color = .{0.25, 0.55, 1.0},
        intensity = 2.6,
        range = 3.0,
        inner_cos = 0.92,
        outer_cos = 0.72,
        enabled = true,
    };
}

setup_pbr_pipeline :: (pipeline: *GPU_Style_PBR_Rendering_Pipeline, swp: *Software_Windowed_Program, model: *PBR_Scene) {
    setup_pbr_pipeline(pipeline, swp);
    view, eye := asset_camera(*model.base);
    pipeline.render_context.world_to_camera = view;
    pipeline.render_context.camera_position = eye;

    for i: 0..model.textures.count - 1 {
        if i >= GPU_STYLE_PBR_MAX_TEXTURES break;
        pipeline.render_context.textures[i] = *model.textures[i];
    }

    for i: 0..model.materials.count - 1 {
        if i >= GPU_STYLE_PBR_MAX_MATERIALS break;
        pipeline.render_context.materials[i] = model.materials[i];
    }

    for i: 0..model.local_to_world_matrices.count - 1 {
        if i >= GPU_STYLE_PBR_MAX_MATRICES break;
        pipeline.render_context.local_to_world_matrices[i] = model.local_to_world_matrices[i];
    }

    directional_count := min(model.directional_lights.count, GPU_STYLE_PBR_MAX_DIRECTIONAL_LIGHTS);
    pipeline.render_context.directional_light_count = cast(s32)directional_count;
    for i: 0..directional_count - 1 pipeline.render_context.directional_lights[i] = model.directional_lights[i];

    point_count := min(model.point_lights.count, GPU_STYLE_PBR_MAX_POINT_LIGHTS);
    pipeline.render_context.point_light_count = cast(s32)point_count;
    for i: 0..point_count - 1 pipeline.render_context.point_lights[i] = model.point_lights[i];

    spot_count := min(model.spot_lights.count, GPU_STYLE_PBR_MAX_SPOT_LIGHTS);
    pipeline.render_context.spot_light_count = cast(s32)spot_count;
    for i: 0..spot_count - 1 pipeline.render_context.spot_lights[i] = model.spot_lights[i];
}

draw_pipeline_triangle :: (
    pipeline: *GPU_Style_Rendering_Pipeline($Context, $Vertex_Input, $Vertex_Output, Vector4),
    target: *$Target/interface Software_Render_Target,
    v0: Vertex_Output,
    v1: Vertex_Output,
    v2: Vertex_Output
) {
    if gpu_style_triangle_is_trivially_clipped(v0.position, v1.position, v2.position) return;

    p0 := gpu_style_clip_position_to_screen(v0.position, target.width, target.height);
    p1 := gpu_style_clip_position_to_screen(v1.position, target.width, target.height);
    p2 := gpu_style_clip_position_to_screen(v2.position, target.width, target.height);
    draw_gpu_style_triangle(pipeline, target, p0, p1, p2, v0, v1, v2);
}

render_gltf_blinn_phong :: (
    pipeline: *GPU_Style_Blinn_Phong_Rendering_Pipeline,
    target: *$Target/interface Software_Render_Target,
    model: *Blinn_Phong_Scene
) {
    for * primitive: model.primitives {
        for triangle_index: 0..primitive.indices.count / 3 - 1 {
            i0 := primitive.indices[triangle_index * 3 + 0];
            i1 := primitive.indices[triangle_index * 3 + 1];
            i2 := primitive.indices[triangle_index * 3 + 2];

            input0 := GPU_Style_Blinn_Phong_Vertex.{primitive.positions[i0], primitive.normals[i0], primitive.tangents[i0], primitive.uvs[i0], primitive.material_index, primitive.local_to_world_index};
            input1 := GPU_Style_Blinn_Phong_Vertex.{primitive.positions[i1], primitive.normals[i1], primitive.tangents[i1], primitive.uvs[i1], primitive.material_index, primitive.local_to_world_index};
            input2 := GPU_Style_Blinn_Phong_Vertex.{primitive.positions[i2], primitive.normals[i2], primitive.tangents[i2], primitive.uvs[i2], primitive.material_index, primitive.local_to_world_index};
            v0 := pipeline.vertex_shader(*pipeline.render_context, input0);
            v1 := pipeline.vertex_shader(*pipeline.render_context, input1);
            v2 := pipeline.vertex_shader(*pipeline.render_context, input2);
            draw_pipeline_triangle(pipeline, target, v0, v1, v2);
        }
    }
}

render_gltf_pbr :: (
    pipeline: *GPU_Style_PBR_Rendering_Pipeline,
    target: *$Target/interface Software_Render_Target,
    model: *PBR_Scene
) {
    for * primitive: model.primitives {
        for triangle_index: 0..primitive.indices.count / 3 - 1 {
            i0 := primitive.indices[triangle_index * 3 + 0];
            i1 := primitive.indices[triangle_index * 3 + 1];
            i2 := primitive.indices[triangle_index * 3 + 2];

            input0 := GPU_Style_PBR_Vertex.{primitive.positions[i0], primitive.normals[i0], primitive.tangents[i0], primitive.uvs[i0], primitive.material_index, primitive.local_to_world_index};
            input1 := GPU_Style_PBR_Vertex.{primitive.positions[i1], primitive.normals[i1], primitive.tangents[i1], primitive.uvs[i1], primitive.material_index, primitive.local_to_world_index};
            input2 := GPU_Style_PBR_Vertex.{primitive.positions[i2], primitive.normals[i2], primitive.tangents[i2], primitive.uvs[i2], primitive.material_index, primitive.local_to_world_index};
            v0 := pipeline.vertex_shader(*pipeline.render_context, input0);
            v1 := pipeline.vertex_shader(*pipeline.render_context, input1);
            v2 := pipeline.vertex_shader(*pipeline.render_context, input2);
            draw_pipeline_triangle(pipeline, target, v0, v1, v2);
        }
    }
}

render_blinn_phong_scene :: (
    pipeline: *GPU_Style_Blinn_Phong_Rendering_Pipeline,
    target: *$Target/interface Software_Render_Target,
    cube_mesh: Triangles_Color_Normal,
    floor_mesh: Triangles_Color_Normal,
    cube_world: Matrix4,
    floor_world: Matrix4
) {
    pipeline.render_context.local_to_world_matrices[0] = cube_world;
    render(pipeline, target, cube_mesh);
    pipeline.render_context.local_to_world_matrices[0] = floor_world;
    render(pipeline, target, floor_mesh);
}

render_pbr_scene :: (
    pipeline: *GPU_Style_PBR_Rendering_Pipeline,
    target: *$Target/interface Software_Render_Target,
    cube_mesh: Triangles_Color_Normal,
    floor_mesh: Triangles_Color_Normal,
    cube_world: Matrix4,
    floor_world: Matrix4
) {
    pipeline.render_context.materials[0].base_color_factor = .{0.40, 0.70, 1.0, 1.0};
    pipeline.render_context.local_to_world_matrices[0] = cube_world;
    render(pipeline, target, cube_mesh);

    pipeline.render_context.materials[0].base_color_factor = .{0.45, 0.42, 0.36, 1.0};
    pipeline.render_context.local_to_world_matrices[0] = floor_world;
    render(pipeline, target, floor_mesh);
}

main :: () {
    #if OS != .WINDOWS {
        print("Software_Windowed_Program currently uses Win32/GDI.\n");
        return;
    }

    init_from_loose_files("data");
    defer deinit_assets();

    options := parse_options();
    renderer := options.renderer;

    blinn_phong_scene: Blinn_Phong_Scene;
    pbr_scene: PBR_Scene;
    gltf_loaded := false;
    if options.gltf_path.count > 0 {
        normalized_path := copy_temporary_string(options.gltf_path);
        normalize_slashes(normalized_path);
        gltf := load_gltf(normalized_path);
        defer deinit(*gltf);

        renderer = choose_renderer_for_gltf(*gltf);
        if renderer == .Blinn_Phong {
            blinn_phong_scene, gltf_loaded = load_blinn_phong_scene_from_gltf(*gltf);
            if gltf_loaded {
                print("Loaded glTF '%' as blinn_phong: primitives=% materials=% textures=% directional_lights=% point_lights=% spot_lights=%\n",
                    options.gltf_path,
                    blinn_phong_scene.primitives.count,
                    blinn_phong_scene.materials.count,
                    blinn_phong_scene.textures.count,
                    blinn_phong_scene.directional_lights.count,
                    blinn_phong_scene.point_lights.count,
                    blinn_phong_scene.spot_lights.count);
            }
        } else if renderer == .PBR {
            pbr_scene, gltf_loaded = load_pbr_scene_from_gltf(*gltf);
            if gltf_loaded {
                print("Loaded glTF '%' as pbr: primitives=% materials=% textures=% directional_lights=% point_lights=% spot_lights=%\n",
                    options.gltf_path,
                    pbr_scene.primitives.count,
                    pbr_scene.materials.count,
                    pbr_scene.textures.count,
                    pbr_scene.directional_lights.count,
                    pbr_scene.point_lights.count,
                    pbr_scene.spot_lights.count);
            }
        }

        if !gltf_loaded {
            print("Failed to load glTF model: %\n", options.gltf_path);
            return;
        }
    }
    defer if gltf_loaded {
        if renderer == .Blinn_Phong then deinit(*blinn_phong_scene);
        else if renderer == .PBR then deinit(*pbr_scene);
    }

    swp: Software_Windowed_Program;
    swp.framebuffer_width  = ifx gltf_loaded then cast(s32)640 else cast(s32)320;
    swp.framebuffer_height = ifx gltf_loaded then cast(s32)360 else cast(s32)180;
    swp.window_width       = 1280;
    swp.window_height      = 720;
    swp.class_name         = "tbx_gpu_style_shader_viewer";
    swp.window_name        = ifx gltf_loaded
        then tprint("GPU Style Shader Viewer - % - glTF", renderer_name(renderer))
        else tprint("GPU Style Shader Viewer - %", renderer_name(renderer));

    if !init(*swp) {
        print("Software window creation failed.\n");
        return;
    }
    defer deinit(*swp);
    ShowCursor(0);
    defer ShowCursor(1);
    set_max_fps(*swp, 60);

    camera := make_initial_camera();
    if gltf_loaded {
        if renderer == .Blinn_Phong camera = make_initial_camera(*blinn_phong_scene.base);
        else if renderer == .PBR camera = make_initial_camera(*pbr_scene.base);
    }

    cube_mesh := create_box_triangles_color_normal(0.8, 0.8, 0.8, .{0.40, 0.70, 1.0});
    defer deinit(*cube_mesh);
    floor_mesh := create_box_triangles_color_normal(2.4, 0.14, 2.4, .{0.45, 0.42, 0.36});
    defer deinit(*floor_mesh);

    blinn_phong_pipeline: GPU_Style_Blinn_Phong_Rendering_Pipeline;
    pbr_pipeline: GPU_Style_PBR_Rendering_Pipeline;

    if renderer == .Blinn_Phong {
        if gltf_loaded then setup_blinn_phong_pipeline(*blinn_phong_pipeline, *swp, *blinn_phong_scene);
        else setup_blinn_phong_pipeline(*blinn_phong_pipeline, *swp);
    }
    if renderer == .PBR {
        if gltf_loaded then setup_pbr_pipeline(*pbr_pipeline, *swp, *pbr_scene);
        else setup_pbr_pipeline(*pbr_pipeline, *swp);
    }

    while swp.running && !swp.end_program {
        mark_frame_start(*swp);

        poll_events(*swp);
        if key_pressed_once(*swp, VK_ESCAPE) swp.running = false;
        update_camera(*camera, *swp, cast(float32)swp.delta_time);

        t := cast(float32)swp.current_time_sec;
        cube_world := make_translation_matrix(.{0, 0.25, -3.0}) * make_axis_rotation_matrix(.{0.35, 0.75, 1.0}, t);
        floor_world := make_translation_matrix(.{0, -0.65, -3.0});

        clear_pixels(*swp.framebuffer, 0xff202020);
        clear_depth_buffer(*swp.framebuffer);

        if gltf_loaded {
            if renderer == .Blinn_Phong {
                apply_camera(*blinn_phong_pipeline, camera);
                render_gltf_blinn_phong(*blinn_phong_pipeline, *swp.framebuffer, *blinn_phong_scene);
            } else if renderer == .PBR {
                apply_camera(*pbr_pipeline, camera);
                render_gltf_pbr(*pbr_pipeline, *swp.framebuffer, *pbr_scene);
            }
        } else if renderer == .Blinn_Phong {
            apply_camera(*blinn_phong_pipeline, camera);
            render_blinn_phong_scene(*blinn_phong_pipeline, *swp.framebuffer, cube_mesh, floor_mesh, cube_world, floor_world);
        } else if renderer == .PBR {
            apply_camera(*pbr_pipeline, camera);
            render_pbr_scene(*pbr_pipeline, *swp.framebuffer, cube_mesh, floor_mesh, cube_world, floor_world);
        }

        blit_to_window(*swp);
        sleep_to_maintain_max_fps(*swp);
        mark_frame_end(*swp);
    }
}
