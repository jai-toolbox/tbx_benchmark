OUTPUT_EXECUTABLE_NAME := "tbx_benchmark_gpu";
SHADER_PROGRAM_DIRECTORY :: "data/shaders/programs";
BUILD_ROOT :: #filepath;

Shader_Program_Build_Generation_Data :: struct {
    loads_builder: *String_Builder;
}

shader_program_build_path_to_renderer_file_stem :: (path: string) -> string {
    start := 0;
    for i: 0..path.count-1 {
        if path[i] == #char "/" || path[i] == #char "\\" {
            start = i + 1;
        }
    }

    filename := slice(path, start, path.count - start);
    if ends_with(filename, ".program") {
        return slice(filename, 0, filename.count - ".program".count);
    }

    return filename;
}

shader_program_build_visitor :: (info: *File_Visit_Info, data: *Shader_Program_Build_Generation_Data) {
    if !ends_with(info.full_name, ".program") return;

    renderer_stem := shader_program_build_path_to_renderer_file_stem(info.full_name);
    print_to_builder(data.loads_builder, "#load \"renderers/%_renderer.jai\";\n", renderer_stem);
}

write_shader_renderer_loads_for_build :: () {
    loads_builder: String_Builder;
    init_string_builder(*loads_builder);
    append(*loads_builder, "// auto-generated from data/shaders/programs/*.program\n");
    append(*loads_builder, "// do not edit manually.\n\n");

    data := Shader_Program_Build_Generation_Data.{*loads_builder};
    visit_files(SHADER_PROGRAM_DIRECTORY, recursive = false, *data, shader_program_build_visitor, visit_directories = false);

    loads_path := tprint("%/src/tbx/opengl/generated_shader_renderer_loads.jai", BUILD_ROOT);
    write_success := write_entire_file(loads_path, builder_to_string(*loads_builder));
    if !write_success {
        log_error("Failed to write generated shader renderer loads: %", loads_path);
        exit(1);
    }
}

run_generator_workspace :: (build_file: string, output_name: string, cpu_target: $CPU_TARGET_TYPE, os_target: $OS_TARGET_TYPE) {
    w := compiler_create_workspace(output_name);
    options := get_build_options(w);
    copy_commonly_propagated_fields(get_build_options(), *options);
    options.cpu_target = cpu_target;
    options.os_target  = os_target;
    options.output_executable_name = output_name;
    options.output_path = ".build/";

    import_path: [..] string;
    array_add(*import_path, ..options.import_path);
    array_add(*import_path, "src/");
    options.import_path = import_path;

    set_build_options(options, w);

    compiler_begin_intercept(w);
    add_build_file(build_file, w);
    while true {
        message := compiler_wait_for_message();
        if message.kind == {
            case .ERROR;
                exit(1);

            case .COMPLETE;
                break;
        }
    }
    compiler_end_intercept(w);

    generator_path := tprint(".build/%.exe", output_name);
    #if OS != .WINDOWS generator_path = tprint(".build/%", output_name);

    generation_result := run_command(generator_path);
    if generation_result.exit_code != 0 {
        log_error("% failed with exit code %.", output_name, generation_result.exit_code);
        exit(1);
    }
}

#run {
    set_build_options_dc(.{do_output = false});

    args := get_build_options().compile_time_command_line;

    target_x64 := array_find(args, "-x64");
    target_arm := array_find(args, "-arm64");

    cpu_target := CPU;
    os_target  := OS;
    if target_x64 cpu_target = .X64;
    if target_arm cpu_target = .ARM64;

    log("Compiling GPU shader test for % %", os_target, cpu_target);

    build_output_directory := "bin";
    make_directory_if_it_does_not_exist(build_output_directory, recursive = true);
    make_directory_if_it_does_not_exist(".build", recursive = true);

    run_generator_workspace("tools/generate_gpu_style_shaders.jai", "generate_gpu_style_shaders", cpu_target, os_target);
    run_generator_workspace("tools/generate_shader_renderers.jai", "generate_shader_renderers", cpu_target, os_target);
    write_shader_renderer_loads_for_build();

    w := compiler_create_workspace("GPU target workspace");
    options := get_build_options(w);
    copy_commonly_propagated_fields(get_build_options(), *options);
    options.cpu_target = cpu_target;
    options.os_target  = os_target;
    options.output_executable_name = OUTPUT_EXECUTABLE_NAME;
    options.output_path = tprint("%/", build_output_directory);

    if target_arm {
        options.backend = .LLVM;
        options.llvm_options.target_system_features = "+lse";
    }

    import_path: [..] string;
    array_add(*import_path, ..options.import_path);
    array_add(*import_path, "src/");
    options.import_path = import_path;

    set_build_options(options, w);

    compiler_begin_intercept(w);
    add_build_file("src/main_gpu.jai", w);
    while true {
        message := compiler_wait_for_message();
        if message.kind == {
            case .ERROR;
                exit(1);

            case .COMPLETE;
                break;
        }
    }
    compiler_end_intercept(w);
}

#import "Basic";
#import "Compiler";
#import "File";
#import "File_Utilities";
#import "Process";
#import "String";
