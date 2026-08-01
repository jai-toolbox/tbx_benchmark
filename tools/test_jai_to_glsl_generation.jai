#import "Basic";
#import "File";
#import "String";
#import "tbx/parser";
#import "tbx/software_rasterizer";

Jai_To_GLSL_Test_Case :: struct {
    name: string;
    function_name: string;
    source: string;
    expected_glsl: string;
}

emit_single_function_for_test :: (source: string, function_name: string) -> string, bool {
    semantic := analyze_source(source);
    if !semantic.success {
        return tprint("// semantic failure: %\n", semantic.error.message), false;
    }

    fn := find_function(semantic.program, function_name);
    if fn == null {
        return tprint("// missing function: %\n", function_name), false;
    }

    emitter: GPU_Style_GLSL_Emitter;
    emitter.program = *semantic.program;
    emitter.stage = .FRAGMENT;

    builder: String_Builder;
    init_string_builder(*builder);
    emit_glsl_function(*builder, *emitter, fn, function_name);
    return builder_to_string(*builder), true;
}

write_test_output :: (output_directory: string, test_name: string, glsl: string) -> bool {
    make_directory_if_it_does_not_exist(output_directory, recursive = true);
    path := tprint("%/%.glsl", output_directory, test_name);
    return write_entire_file(path, glsl);
}

run_case :: (test_case: Jai_To_GLSL_Test_Case, output_directory: string) -> bool {
    glsl, ok := emit_single_function_for_test(test_case.source, test_case.function_name);
    write_ok := write_test_output(output_directory, test_case.name, glsl);
    if !write_ok {
        print("[FAIL] %: could not write GLSL snapshot\n", test_case.name);
        return false;
    }

    if !ok {
        print("[FAIL] %: conversion failed\n%\n", test_case.name, glsl);
        return false;
    }

    if glsl != test_case.expected_glsl {
        print("[FAIL] %: GLSL differed from expected\n", test_case.name);
        print("Expected:\n%\n", test_case.expected_glsl);
        print("Actual:\n%\n", glsl);
        return false;
    }

    print("[PASS] % -> %/%.glsl\n", test_case.name, output_directory, test_case.name);
    return true;
}

run_pbr_resource_lowering_case :: () -> bool {
    source := #string END
GPU_STYLE_PBR_MAX_TEXTURES :: 32;
GPU_STYLE_PBR_MAX_MATERIALS :: 64;
GPU_STYLE_PBR_MAX_MATRICES :: 1024;

GPU_Style_PBR_Material :: struct {
    base_color_texture_index: s32;
}

GPU_Style_PBR_Render_Context :: struct {
    textures: [GPU_STYLE_PBR_MAX_TEXTURES] *Texture;
    materials: [GPU_STYLE_PBR_MAX_MATERIALS] GPU_Style_PBR_Material;
    local_to_world_matrices: [GPU_STYLE_PBR_MAX_MATRICES] Matrix4;
}
END;

    semantic := analyze_source(source);
    if !semantic.success {
        print("[FAIL] pbr_resource_lowering: semantic failure: %\n", semantic.error.message);
        return false;
    }

    context_struct := find_struct(semantic.program, "GPU_Style_PBR_Render_Context");
    if context_struct == null {
        print("[FAIL] pbr_resource_lowering: missing context struct\n");
        return false;
    }

    resource_model := analyze_gpu_style_glsl_resource_model(context_struct);
    if !gpu_style_resource_model_is_pbr(resource_model) {
        print("[FAIL] pbr_resource_lowering: expected PBR resource model\n");
        return false;
    }

    packed_lowering := choose_gpu_style_glsl_lowering("not_named_pbr", resource_model);
    if packed_lowering != .GPU_STYLE_PBR_PACKED_RESOURCES {
        print("[FAIL] pbr_resource_lowering: expected GPU_STYLE_PBR_PACKED_RESOURCES, got %\n", packed_lowering);
        return false;
    }

    direct_lowering := choose_gpu_style_glsl_lowering("gpu_style_pbr", resource_model);
    if direct_lowering != .GPU_STYLE_PBR_PACKED_RESOURCES {
        print("[FAIL] pbr_resource_lowering: expected GPU_STYLE_PBR_PACKED_RESOURCES, got %\n", direct_lowering);
        return false;
    }

    print("[PASS] pbr_resource_lowering\n");
    return true;
}

main :: () {
    output_directory :: "data/shaders/generated/jai_to_glsl_tests";
    failures := 0;

    if !run_case(.{
        name = "identity_float",
        function_name = "identity_float",
        source = #string END
identity_float :: (x: float32) -> float32 {
    return x;
}
END,
        expected_glsl = #string END
float identity_float(float x) {
    return x;
}
END
    }, output_directory) failures += 1;

    if !run_case(.{
        name = "typed_local_math",
        function_name = "typed_local_math",
        source = #string END
typed_local_math :: (x: float32) -> float32 {
    doubled: float32 = x * 2.0;
    return doubled + 1.0;
}
END,
        expected_glsl = #string END
float typed_local_math(float x) {
    float doubled = (x * 2.0);
    return (doubled + 1.0);
}
END
    }, output_directory) failures += 1;

    if !run_case(.{
        name = "vector_struct_literal",
        function_name = "vector_struct_literal",
        source = #string END
vector_struct_literal :: (color: Vector3) -> Vector4 {
    return .{color.x, color.y, color.z, 1.0};
}
END,
        expected_glsl = #string END
vec4 vector_struct_literal(vec3 color) {
    return vec4(color.x, color.y, color.z, 1.0);
}
END
    }, output_directory) failures += 1;

    if !run_case(.{
        name = "mapped_builtin_call",
        function_name = "mapped_builtin_call",
        source = #string END
mapped_builtin_call :: (n: Vector3, l: Vector3) -> float32 {
    return max(dot_vec3_fast(n, l), 0.0);
}
END,
        expected_glsl = #string END
float mapped_builtin_call(vec3 n, vec3 l) {
    return max(dot(n, l), 0.0);
}
END
    }, output_directory) failures += 1;

    if !run_case(.{
        name = "if_early_return",
        function_name = "if_early_return",
        source = #string END
if_early_return :: (x: float32, y: float32) -> Vector3 {
    if x <= 0.0 || y <= 0.0 return .{};
    return .{x, y, 1.0};
}
END,
        expected_glsl = #string END
vec3 if_early_return(float x, float y) {
    if (((x <= 0.0) || (y <= 0.0))) {
        return vec3(0.0);
    }
    return vec3(x, y, 1.0);
}
END
    }, output_directory) failures += 1;

    if !run_case(.{
        name = "pbr_light_contribution_shape",
        function_name = "pbr_light_contribution_shape",
        source = #string END
pbr_light_contribution_shape :: (
    n: Vector3,
    v: Vector3,
    l: Vector3,
    radiance: Vector3,
    base_color: Vector3,
    metallic: float32,
    roughness: float32,
    f0: Vector3
) -> Vector3 {
    pi :: cast(float32)3.14159265359;

    h := normalize_hot(v + l);
    ndotl := max(cast(float32)0.0, dot_vec3_fast(n, l));
    ndotv := max(cast(float32)0.0, dot_vec3_fast(n, v));
    if ndotl <= 0.0 || ndotv <= 0.0 return .{};

    d := pbr_distribution_ggx(n, h, roughness);
    g := pbr_geometry_smith(n, v, l, roughness);
    f := pbr_fresnel_schlick(max(dot_vec3_fast(h, v), 0.0), f0);

    denominator := 4.0 * ndotv * ndotl + 0.0001;
    specular := scale_vec3(f, d * g / denominator);
    kd := scale_vec3(Vector3.{1.0 - f.x, 1.0 - f.y, 1.0 - f.z}, 1.0 - metallic);
    diffuse := scale_vec3(mul_vec3(kd, base_color), 1.0 / pi);

    return scale_vec3(mul_vec3(diffuse + specular, radiance), ndotl);
}
END,
        expected_glsl = #string END
vec3 pbr_light_contribution_shape(vec3 n, vec3 v, vec3 l, vec3 radiance, vec3 base_color, float metallic, float roughness, vec3 f0) {
    const float pi = float(3.14159265359);
    vec3 h = normalize((v + l));
    float ndotl = max(float(0.0), dot(n, l));
    float ndotv = max(float(0.0), dot(n, v));
    if (((ndotl <= 0.0) || (ndotv <= 0.0))) {
        return vec3(0.0);
    }
    float d = pbr_distribution_ggx(n, h, roughness);
    float g = pbr_geometry_smith(n, v, l, roughness);
    vec3 f = pbr_fresnel_schlick(max(dot(h, v), 0.0), f0);
    float denominator = (((4.0 * ndotv) * ndotl) + 0.0001);
    vec3 specular = (f * ((d * g) / denominator));
    vec3 kd = (vec3((1.0 - f.x), (1.0 - f.y), (1.0 - f.z)) * (1.0 - metallic));
    vec3 diffuse = ((kd * base_color) * (1.0 / pi));
    return (((diffuse + specular) * radiance) * ndotl);
}
END
    }, output_directory) failures += 1;

    if !run_pbr_resource_lowering_case() failures += 1;

    if failures > 0 {
        print("\n% Jai -> GLSL generation test(s) failed.\n", failures);
        exit(1);
    }

    print("\nAll Jai -> GLSL generation tests passed.\n");
}
