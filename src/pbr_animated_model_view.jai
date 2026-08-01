#import "Basic";
#import "Math";
#import "stb_image";

#import "tbx/animation";
#import "tbx/model_loading";
#import "tbx/software_rasterizer";

Animated_PBR_Primitive_View :: struct {
    bind_positions: [..] Vector3;
    bind_normals: [..] Vector3;
    bind_tangents: [..] Vector3;
    uvs: [..] Vector2;
    joint_indices: [..] [4] u32;
    joint_weights: [..] [4] float32;
    indices: [..] u32;
    material_index: int;
}

Animated_PBR_Model_View :: struct {
    primitives: [..] Animated_PBR_Primitive_View;
    materials: [..] Pbr_Surface;
    textures: [..] Texture;
    skeleton: Skeleton;
    clips: [..] Animation_Clip;
    clip_names: [..] string;
    bone_transforms: [..] Matrix4;
    min_p: Vector3;
    max_p: Vector3;
    has_bounds: bool;
}

deinit :: (model: *Animated_PBR_Model_View) {
    for * primitive: model.primitives {
        array_free(primitive.bind_positions);
        array_free(primitive.bind_normals);
        array_free(primitive.bind_tangents);
        array_free(primitive.uvs);
        array_free(primitive.joint_indices);
        array_free(primitive.joint_weights);
        array_free(primitive.indices);
    }
    array_free(model.primitives);

    for * texture: model.textures array_free(texture.pixels);
    array_free(model.textures);
    array_free(model.materials);

    for * clip: model.clips {
        if clip.name.count > 0 free(clip.name);
        for * channel: clip.channels {
            array_free(channel.position_keyframes);
            array_free(channel.rotation_keyframes);
            array_free(channel.scale_keyframes);
        }
        array_free(clip.channels);
        array_free(clip.armature_position_keyframes);
        array_free(clip.armature_rotation_keyframes);
        array_free(clip.armature_scale_keyframes);
    }
    array_free(model.clips);
    array_free(model.clip_names);

    for * bone: model.skeleton.bones {
        if bone.name.count > 0 free(bone.name);
    }
    array_free(model.skeleton.bones);
    array_free(model.bone_transforms);
    model.has_bounds = false;
}

load_pbr_view_texture :: (path: string) -> Texture, bool {
    w, h, channels: s32;
    pixels := stbi_load(temp_c_string(path), *w, *h, *channels, 4);
    if pixels == null return .{}, false;
    defer stbi_image_free(pixels);

    result: Texture;
    result.width = w;
    result.height = h;
    count := w * h;
    array_resize(*result.pixels, count);

    src := cast(*u8)pixels;
    for i: 0..count - 1 {
        pixel_offset := i * 4;
        r := (src + pixel_offset + 0).*;
        g := (src + pixel_offset + 1).*;
        b := (src + pixel_offset + 2).*;
        a := (src + pixel_offset + 3).*;
        result.pixels[i] = color_pack(b, g, r, a);
    }

    return result, true;
}

animated_pbr_texture_ptr_or_null :: (model: *Animated_PBR_Model_View, texture_index: int) -> *Texture {
    if texture_index < 0 || texture_index >= model.textures.count return null;
    if model.textures[texture_index].pixels.count == 0 return null;
    return *model.textures[texture_index];
}

load_animated_pbr_model_view_from_gltf :: (path: string, preferred_clip_name: string = "") -> Animated_PBR_Model_View, bool {
    gltf := load_gltf(path);
    defer deinit(*gltf);

    result: Animated_PBR_Model_View;
    if gltf.all_meshes.count == 0 || gltf.all_skins.count == 0 || gltf.all_animations.count == 0 return result, false;

    skin_index := 0;
    result.skeleton = build_skeleton_from_gltf(*gltf, skin_index);
    array_resize(*result.bone_transforms, result.skeleton.bones.count);
    for i: 0..result.bone_transforms.count - 1 result.bone_transforms[i] = Matrix4_Identity;

    array_reserve(*result.clips, gltf.all_animations.count);
    array_reserve(*result.clip_names, gltf.all_animations.count);
    for animation_index: 0..gltf.all_animations.count - 1 {
        clip := build_animation_clip_from_gltf(*gltf, animation_index, skin_index);
        array_add(*result.clip_names, clip.name);
        array_add(*result.clips, clip);
    }

    array_resize(*result.textures, gltf.all_textures.count);
    for texture_index: 0..gltf.all_textures.count - 1 {
        texture_path := resolve_gltf_image_path(*gltf, texture_index);
        if texture_path.count == 0 continue;
        result.textures[texture_index], _ = load_pbr_view_texture(texture_path);
    }

    material_count := max(gltf.all_materials.count, 1);
    array_resize(*result.materials, material_count);
    for material_index: 0..material_count - 1 {
        surface := *result.materials[material_index];
        surface.* = .{};
        if material_index >= gltf.all_materials.count continue;

        mat := *gltf.all_materials[material_index];
        pbr := mat.pbr_metallic_roughness;
        surface.base_color_factor = pbr.base_color_factor;
        surface.metallic_factor = pbr.metallic_factor;
        surface.roughness_factor = pbr.roughness_factor;
        surface.base_color_texture = animated_pbr_texture_ptr_or_null(*result, pbr.base_color_texture.texture_index);
        surface.metallic_roughness_texture = animated_pbr_texture_ptr_or_null(*result, pbr.metallic_roughness_texture.texture_index);
        surface.normal_texture = animated_pbr_texture_ptr_or_null(*result, mat.normal_texture.texture_index);
        surface.double_sided = mat.double_sided;
    }

    for node_i: 0..gltf.all_nodes.count - 1 {
        node := *gltf.all_nodes[node_i];
        if node.mesh_index < 0 || node.mesh_index >= gltf.all_meshes.count continue;
        if node.skin_index != skin_index continue;

        mesh := *gltf.all_meshes[node.mesh_index];
        for * prim: mesh.primitives {
            if prim.mode != .TRIANGLES continue;
            if prim.position_accessor < 0 continue;
            if prim.joints_accessors.count == 0 || prim.weights_accessors.count == 0 continue;

            positions := read_accessor_as_vector3_array(*gltf, prim.position_accessor);
            normals := read_accessor_as_vector3_array(*gltf, prim.normal_accessor);
            tangents := read_accessor_as_vector4_array(*gltf, prim.tangent_accessor);
            uv_channel := 0;
            mat := get_gltf_material(*gltf, prim.material_index);
            if mat != null uv_channel = mat.pbr_metallic_roughness.base_color_texture.texcoord;
            uvs := read_primitive_texcoords(*gltf, prim, uv_channel);
            indices := read_accessor_as_index_array(*gltf, prim.indices_accessor);
            joints := read_accessor_as_u32x4_array(*gltf, prim.joints_accessors[0]);
            weights := read_accessor_as_f32x4_array(*gltf, prim.weights_accessors[0]);
            defer array_free(positions);
            defer array_free(normals);
            defer array_free(tangents);
            defer array_free(uvs);
            defer array_free(indices);
            defer array_free(joints);
            defer array_free(weights);

            primitive: Animated_PBR_Primitive_View;
            primitive.material_index = prim.material_index;
            if primitive.material_index < 0 || primitive.material_index >= result.materials.count primitive.material_index = 0;

            array_reserve(*primitive.bind_positions, positions.count);
            array_reserve(*primitive.bind_normals, positions.count);
            array_reserve(*primitive.bind_tangents, positions.count);
            array_reserve(*primitive.uvs, positions.count);
            array_reserve(*primitive.joint_indices, positions.count);
            array_reserve(*primitive.joint_weights, positions.count);

            for p, vertex_index: positions {
                array_add(*primitive.bind_positions, p);
                animated_pbr_update_bounds(*result, p);

                n := Vector3.{0, 1, 0};
                if vertex_index < normals.count n = normalize_hot(normals[vertex_index]);
                array_add(*primitive.bind_normals, n);

                tangent := Vector3.{1, 0, 0};
                if vertex_index < tangents.count {
                    t := tangents[vertex_index];
                    tangent = normalize_hot(.{t.x, t.y, t.z});
                }
                array_add(*primitive.bind_tangents, tangent);

                uv := Vector2.{0, 0};
                if vertex_index < uvs.count uv = uvs[vertex_index];
                array_add(*primitive.uvs, uv);

                ji: [4] u32 = .[0, 0, 0, 0];
                if vertex_index < joints.count ji = joints[vertex_index];
                array_add(*primitive.joint_indices, ji);

                jw: [4] float32 = .[1.0, 0.0, 0.0, 0.0];
                if vertex_index < weights.count jw = weights[vertex_index];
                array_add(*primitive.joint_weights, jw);
            }

            if indices.count > 0 {
                array_reserve(*primitive.indices, indices.count);
                for indices array_add(*primitive.indices, it);
            } else {
                array_reserve(*primitive.indices, primitive.bind_positions.count);
                for vertex_index: 0..primitive.bind_positions.count - 1 array_add(*primitive.indices, cast(u32)vertex_index);
            }

            array_add(*result.primitives, primitive);
        }
    }

    _ = preferred_clip_name;
    return result, result.primitives.count > 0 && result.clips.count > 0 && result.skeleton.bones.count > 0;
}

animated_pbr_update_bounds :: (model: *Animated_PBR_Model_View, p: Vector3) {
    if !model.has_bounds {
        model.min_p = p;
        model.max_p = p;
        model.has_bounds = true;
        return;
    }

    model.min_p.x = min(model.min_p.x, p.x);
    model.min_p.y = min(model.min_p.y, p.y);
    model.min_p.z = min(model.min_p.z, p.z);
    model.max_p.x = max(model.max_p.x, p.x);
    model.max_p.y = max(model.max_p.y, p.y);
    model.max_p.z = max(model.max_p.z, p.z);
}

animated_pbr_find_animation_clip_index_by_name :: (model: *Animated_PBR_Model_View, name: string) -> s32 {
    for i: 0..model.clips.count - 1 {
        if model.clips[i].name == name return cast(s32)i;
    }
    return -1;
}

animated_pbr_compute_animation :: (model: *Animated_PBR_Model_View, clip_index: s32, time_seconds: float32) {
    if clip_index < 0 || clip_index >= cast(s32)model.clips.count return;

    compute_bone_animation_transforms(
        *model.skeleton,
        *model.clips[clip_index],
        time_seconds,
        model.bone_transforms,
        .SOURCE,
        true
    );
}

animated_pbr_blended_skin_matrix :: inline (
    model: *Animated_PBR_Model_View,
    primitive: *Animated_PBR_Primitive_View,
    vertex_index: u32
) -> Matrix4 {
    if vertex_index >= primitive.joint_indices.count || vertex_index >= primitive.joint_weights.count return Matrix4_Identity;

    joints := primitive.joint_indices[vertex_index];
    weights := primitive.joint_weights[vertex_index];
    total_weight := weights[0] + weights[1] + weights[2] + weights[3];
    if total_weight == 0.0 return Matrix4_Identity;

    result: Matrix4;
    for row: 0..3 {
        for col: 0..3 result.coef[row][col] = 0.0;
    }

    for influence: 0..3 {
        weight := weights[influence];
        if weight == 0.0 continue;
        joint := joints[influence];
        if joint >= model.bone_transforms.count continue;
        bone := model.bone_transforms[joint];
        for row: 0..3 {
            for col: 0..3 result.coef[row][col] += bone.coef[row][col] * weight;
        }
    }

    return result;
}
