#import "Basic";
#import "File";
#import "File_Utilities";

#run {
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
}

#load "generated_compile_time_load_test.jai";

main :: () {
    print("%: %\n", generated_compile_time_message(), generated_compile_time_value);
}
