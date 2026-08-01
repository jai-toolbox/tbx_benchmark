#import "Basic";
#import "Math";

#import "tbx/math";
#import "tbx/model_loading";
#import "tbx/software_rasterizer";

TEXTURED_OBJECT_MAX_TEXTURES :: 8;
TEXTURED_OBJECT_MAX_MATRICES :: 16;

Textured_Object_Vertex :: struct {
    position: Vector3;
    normal: Vector3;
    uv: Vector2;
    texture_index: s32;
    matrix_index: s32;
    inverse_w: float32;
}

Textured_Object_Model :: struct {
    indices: [..] u32;
    positions: [..] Vector3;
    normals: [..] Vector3;
    uvs: [..] Vector2;
}

Textured_Object :: struct {
    model: *Textured_Object_Model;
    texture_index: s32;
    matrix_index: s32;
}

Textured_Object_Render_Context :: struct {
    textures: [TEXTURED_OBJECT_MAX_TEXTURES] *Texture;
    local_to_world_matrices: [TEXTURED_OBJECT_MAX_MATRICES] Matrix4;
}

Textured_Object_Rendering_Pipeline :: GPU_Style_Rendering_Pipeline(Textured_Object_Render_Context, Textured_Object_Vertex, Textured_Object_Vertex, Vector4);

deinit :: (model: *Textured_Object_Model) {
    array_free(model.indices);
    array_free(model.positions);
    array_free(model.normals);
    array_free(model.uvs);
}

textured_object_vertex_shader :: (ctx: *Textured_Object_Render_Context, input: Textured_Object_Vertex) -> Textured_Object_Vertex {
    output := input;
    m := ctx.local_to_world_matrices[input.matrix_index];
    world_position := textured_object_transform_point(m, input.position);
    world_normal := normalize_hot(textured_object_transform_direction(m, input.normal));

    output.position = world_position;
    output.normal = world_normal;
    output.inverse_w = 1.0 / max(-world_position.z, 0.001);
    return output;
}

textured_object_fragment_shader :: (ctx: *Textured_Object_Render_Context, input: Textured_Object_Vertex) -> Vector4 {
    texture := ctx.textures[input.texture_index];
    base_color := sample_texture_nearest(texture, input.uv);

    n := normalize_hot(input.normal);
    l := normalize_hot(Vector3.{0.45, 0.70, -0.55});
    diffuse := max(cast(float32)0.0, dot_vec3_fast(n, l));
    intensity := min(max(0.22 + diffuse * 0.78, 0.0), 1.0);

    color := color_unpack_to_normalized_rgba(base_color);
    return .{color.x * intensity, color.y * intensity, color.z * intensity, color.w};
}

make_textured_object_vertex :: (object: Textured_Object, model: *Textured_Object_Model, vertex_index: u32) -> Textured_Object_Vertex {
    return .{
        position = model.positions[vertex_index],
        normal = model.normals[vertex_index],
        uv = model.uvs[vertex_index],
        texture_index = object.texture_index,
        matrix_index = object.matrix_index,
        inverse_w = 1.0,
    };
}

create_textured_object_model_from_obj :: (obj: *Obj_Data) -> Textured_Object_Model {
    model: Textured_Object_Model;
    if obj.all_positions.count == 0 return model;

    min_p := obj.all_positions[0];
    max_p := obj.all_positions[0];
    for p: obj.all_positions {
        min_p.x = min(min_p.x, p.x);
        min_p.y = min(min_p.y, p.y);
        min_p.z = min(min_p.z, p.z);
        max_p.x = max(max_p.x, p.x);
        max_p.y = max(max_p.y, p.y);
        max_p.z = max(max_p.z, p.z);
    }

    center := (min_p + max_p) * 0.5;
    size := max_p - min_p;
    largest_extent := max(size.x, max(size.y, size.z));
    normalize_scale: float32 = 1.0;
    if largest_extent > 0.0 normalize_scale = 2.0 / largest_extent;

    for *object: obj.all_objects {
        for *face: object.faces {
            if face.face_vertices.count < 3 continue;

            fv0 := face.face_vertices[0];
            for i: 2..face.face_vertices.count - 1 {
                fv1 := face.face_vertices[i - 1];
                fv2 := face.face_vertices[i];
                textured_object_add_obj_triangle(*model, obj, fv0, fv1, fv2, center, normalize_scale);
            }
        }
    }

    return model;
}

textured_object_add_obj_triangle :: (
    model: *Textured_Object_Model,
    obj: *Obj_Data,
    fv0: Obj_Face_Vertex,
    fv1: Obj_Face_Vertex,
    fv2: Obj_Face_Vertex,
    center: Vector3,
    normalize_scale: float32
) {
    if !textured_object_face_vertex_valid(obj, fv0) return;
    if !textured_object_face_vertex_valid(obj, fv1) return;
    if !textured_object_face_vertex_valid(obj, fv2) return;

    p0 := (obj.all_positions[fv0.position_index] - center) * normalize_scale;
    p1 := (obj.all_positions[fv1.position_index] - center) * normalize_scale;
    p2 := (obj.all_positions[fv2.position_index] - center) * normalize_scale;
    uv0 := obj.all_texture_coordinates[fv0.texture_coordinate_index];
    uv1 := obj.all_texture_coordinates[fv1.texture_coordinate_index];
    uv2 := obj.all_texture_coordinates[fv2.texture_coordinate_index];

    face_normal := normalize_hot(cross_vec3_fast(p1 - p0, p2 - p0));

    base := cast(u32)model.positions.count;
    array_add(*model.indices, base + 0);
    array_add(*model.indices, base + 1);
    array_add(*model.indices, base + 2);

    array_add(*model.positions, p0);
    array_add(*model.positions, p1);
    array_add(*model.positions, p2);

    array_add(*model.normals, face_normal);
    array_add(*model.normals, face_normal);
    array_add(*model.normals, face_normal);

    array_add(*model.uvs, uv0);
    array_add(*model.uvs, uv1);
    array_add(*model.uvs, uv2);
}

textured_object_face_vertex_valid :: (obj: *Obj_Data, fv: Obj_Face_Vertex) -> bool {
    if fv.position_index < 0 return false;
    if fv.texture_coordinate_index < 0 return false;
    if fv.position_index >= obj.all_positions.count return false;
    if fv.texture_coordinate_index >= obj.all_texture_coordinates.count return false;
    return true;
}

render_textured_object :: (
    pipeline: *$Pipeline,
    ctx: *Textured_Object_Render_Context,
    object: Textured_Object,
    pixels: [] u32,
    depth: [] u32,
    width: s32,
    height: s32
) {
    model := object.model;
    if model == null return;

    for triangle_index: 0..model.indices.count / 3 - 1 {
        i0 := model.indices[triangle_index * 3 + 0];
        i1 := model.indices[triangle_index * 3 + 1];
        i2 := model.indices[triangle_index * 3 + 2];

        v0 := pipeline.vertex_shader(ctx, make_textured_object_vertex(object, model, i0));
        v1 := pipeline.vertex_shader(ctx, make_textured_object_vertex(object, model, i1));
        v2 := pipeline.vertex_shader(ctx, make_textured_object_vertex(object, model, i2));

        near_clip :: cast(float32)0.1;
        if v0.position.z >= -near_clip || v1.position.z >= -near_clip || v2.position.z >= -near_clip continue;

        p0 := textured_object_project_to_screen(v0.position, width, height);
        p1 := textured_object_project_to_screen(v1.position, width, height);
        p2 := textured_object_project_to_screen(v2.position, width, height);

        draw_textured_object_triangle(pipeline, ctx, pixels, depth, width, height, p0, p1, p2, v0, v1, v2);
    }
}

draw_textured_object_triangle :: (
    pipeline: *$Pipeline,
    ctx: *Textured_Object_Render_Context,
    pixels: [] u32,
    depth: [] u32,
    width: s32,
    height: s32,
    p0: Vector3,
    p1: Vector3,
    p2: Vector3,
    v0: Textured_Object_Vertex,
    v1: Textured_Object_Vertex,
    v2: Textured_Object_Vertex
) {
    area := (p1.x - p0.x) * (p2.y - p0.y) - (p1.y - p0.y) * (p2.x - p0.x);
    if abs(area) < 0.00001 return;

    min_x := max(fast_floor_s32(min(p0.x, min(p1.x, p2.x))), 0);
    max_x := min(fast_ceil_s32 (max(p0.x, max(p1.x, p2.x))), width - 1);
    min_y := max(fast_floor_s32(min(p0.y, min(p1.y, p2.y))), 0);
    max_y := min(fast_ceil_s32 (max(p0.y, max(p1.y, p2.y))), height - 1);
    if min_x > max_x || min_y > max_y return;

    inv_area := -1.0 / area;
    for y: min_y..max_y {
        py := cast(float32)y + 0.5;
        row := y * width;

        for x: min_x..max_x {
            px := cast(float32)x + 0.5;
            w0 := textured_object_edge(p1.x, p1.y, p2.x, p2.y, px, py);
            w1 := textured_object_edge(p2.x, p2.y, p0.x, p0.y, px, py);
            w2 := textured_object_edge(p0.x, p0.y, p1.x, p1.y, px, py);
            same_sign := (w0 >= 0 && w1 >= 0 && w2 >= 0) || (w0 <= 0 && w1 <= 0 && w2 <= 0);
            if !same_sign continue;

            b0 := w0 * inv_area;
            b1 := w1 * inv_area;
            b2 := w2 * inv_area;
            zf := p0.z * b0 + p1.z * b1 + p2.z * b2;
            z := cast(u32)(zf * DEPTH_SCALE);
            idx := row + x;
            if z >= depth[idx] continue;

            inv_w := v0.inverse_w * b0 + v1.inverse_w * b1 + v2.inverse_w * b2;
            uow := v0.uv.x * v0.inverse_w * b0 + v1.uv.x * v1.inverse_w * b1 + v2.uv.x * v2.inverse_w * b2;
            vow := v0.uv.y * v0.inverse_w * b0 + v1.uv.y * v1.inverse_w * b1 + v2.uv.y * v2.inverse_w * b2;

            fragment := v0;
            fragment.position = v0.position * b0 + v1.position * b1 + v2.position * b2;
            fragment.normal = v0.normal * b0 + v1.normal * b1 + v2.normal * b2;
            fragment.uv = .{uow / inv_w, vow / inv_w};
            fragment.inverse_w = inv_w;

            depth[idx] = z;
            pixels[idx] = framebuffer_pack_from_normalized_rgba(pipeline.fragment_shader(ctx, fragment));
        }
    }
}

textured_object_project_to_screen :: (p: Vector3, width: s32, height: s32) -> Vector3 {
    fov_y := cast(float32)60.0 * PI / 180.0;
    focal := cast(float32)height * 0.5 / tan(fov_y * 0.5);
    inv_z := 1.0 / -p.z;
    return .{
        x = cast(float32)width  * 0.5 + p.x * focal * inv_z,
        y = cast(float32)height * 0.5 - p.y * focal * inv_z,
        z = min(max((-p.z - 0.1) / 100.0, 0.0), 1.0),
    };
}

textured_object_edge :: inline (ax: float32, ay: float32, bx: float32, by: float32, px: float32, py: float32) -> float32 {
    return (px - ax) * (by - ay) - (py - ay) * (bx - ax);
}

make_textured_object_matrix :: (translation: Vector3, yaw: float32, scale: float32) -> Matrix4 {
    cy := cos(yaw);
    sy := sin(yaw);

    m := Matrix4_Identity;
    m._11 = cy * scale;
    m._13 = sy * scale;
    m._22 = scale;
    m._31 = -sy * scale;
    m._33 = cy * scale;
    m._14 = translation.x;
    m._24 = translation.y;
    m._34 = translation.z;
    return m;
}

textured_object_transform_point :: (m: Matrix4, p: Vector3) -> Vector3 {
    v := m * Vector4.{p.x, p.y, p.z, 1.0};
    return .{v.x, v.y, v.z};
}

textured_object_transform_direction :: (m: Matrix4, p: Vector3) -> Vector3 {
    v := m * Vector4.{p.x, p.y, p.z, 0.0};
    return .{v.x, v.y, v.z};
}
