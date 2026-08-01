BUILD_ROOT :: #filepath;

run_test_workspace :: (build_file: string, output_name: string, cpu_target: $CPU_TARGET_TYPE, os_target: $OS_TARGET_TYPE) {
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

    test_path := tprint(".build/%.exe", output_name);
    #if OS != .WINDOWS test_path = tprint(".build/%", output_name);

    result := run_command(test_path);
    if result.exit_code != 0 {
        log_error("% failed with exit code %.", output_name, result.exit_code);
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

    make_directory_if_it_does_not_exist(".build", recursive = true);
    run_test_workspace("tools/test_jai_to_glsl_generation.jai", "test_jai_to_glsl_generation", cpu_target, os_target);
}

#import "Basic";
#import "Compiler";
#import "File";
#import "File_Utilities";
#import "Process";
#import "String";
