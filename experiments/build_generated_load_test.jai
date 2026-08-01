OUTPUT_EXECUTABLE_NAME :: "compile_time_generated_load_test";

#run {
    set_build_options_dc(.{do_output = false});

    generated_path := tprint("%/generated_compile_time_load_test.jai", #filepath);
    generated_source := #string END
generated_compile_time_value :: 4242;

generated_compile_time_message :: () -> string {
    return "generated file was loaded";
}
END;

    ok := write_entire_file(generated_path, generated_source);
    if !ok {
        print("failed to write generated file: %\n", generated_path);
        exit(1);
    }

    build_output_directory := "../bin";
    make_directory_if_it_does_not_exist(build_output_directory, recursive = true);

    w := compiler_create_workspace("generated load target");
    options := get_build_options(w);
    copy_commonly_propagated_fields(get_build_options(), *options);
    options.output_executable_name = OUTPUT_EXECUTABLE_NAME;
    options.output_path = tprint("%/", build_output_directory);
    set_build_options(options, w);

    compiler_begin_intercept(w);
    add_build_file(tprint("%/generated_load_app.jai", #filepath), w);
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
#import "String";
