#import "Basic";

#load "generated_compile_time_load_test.jai";

main :: () {
    print("%: %\n", generated_compile_time_message(), generated_compile_time_value);
}
