Screen_Vertex :: struct {
    x: float32;
    y: float32;
    z: float32;
}

Lit_Color_Vertex :: struct {
    position: Vector3;
    normal: Vector3;
    color: Vector3;
}

Lit_Color_Render_Context :: struct {
    angle: float32;
    camera_position: Vector3 = .{0, 0, 0};
    light_direction: Vector3 = .{-0.45, 0.70, -0.55};
    ambient: float32 = 0.18;
}

Lit_Color_Rendering_Pipeline :: GPU_Style_Rendering_Pipeline(Lit_Color_Render_Context, Lit_Color_Vertex, Lit_Color_Vertex, Vector4);

make_lit_color_vertex :: (mesh: $Mesh/interface Indexed_Triangle_Positions_Colors_Normals, vertex_index: u32) -> Lit_Color_Vertex {
    return .{
        position = mesh.positions[vertex_index],
        normal   = mesh.normals[vertex_index],
        color    = mesh.rgb_colors[vertex_index],
    };
}

lit_color_vertex_shader :: (ctx: *Lit_Color_Render_Context, input: Lit_Color_Vertex) -> Lit_Color_Vertex {
    output := input;
    output.position = rotate_lit_color_position(input.position, ctx.angle);
    output.position.z += 4.0;
    output.normal = normalize_hot(rotate_lit_color_position(input.normal, ctx.angle));
    return output;
}

lit_color_fragment_shader :: (ctx: *Lit_Color_Render_Context, input: Lit_Color_Vertex) -> Vector4 {
    n := normalize_hot(input.normal);
    l := normalize_hot(ctx.light_direction);
    diffuse := max(cast(float32)0.0, dot_vec3_fast(n, l));
    intensity := min(max(ctx.ambient + diffuse * (1.0 - ctx.ambient), 0.0), 1.0);
    color := input.color * intensity;
    return .{color.x, color.y, color.z, 1.0};
}

rotate_lit_color_position :: (p: Vector3, angle: float32) -> Vector3 {
    cy := cos(angle);
    sy := sin(angle);
    cx := cos(angle * 0.63);
    sx := sin(angle * 0.63);

    xz := Vector3.{
        p.x * cy + p.z * sy,
        p.y,
       -p.x * sy + p.z * cy,
    };

    return .{
        xz.x,
        xz.y * cx - xz.z * sx,
        xz.y * sx + xz.z * cx,
    };
}

lit_color_project_to_screen :: (p: Vector3, width: s32, height: s32) -> Screen_Vertex {
    focal := cast(float32)height * 0.82;
    inv_z := 1.0 / max(p.z, 0.001);
    return .{
        x = cast(float32)width  * 0.5 + p.x * focal * inv_z,
        y = cast(float32)height * 0.5 - p.y * focal * inv_z,
        z = min(max((p.z - 0.1) / 100.0, 0.0), 1.0),
    };
}
