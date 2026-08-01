#import "Basic";
#import "tbx/texture_packing";

main :: () {
    texture_paths: [..] string;
    array_add(*texture_paths, "data/models/spot/spot_texture.png");
    array_add(*texture_paths, "data/models/gun/Gun.png");
    pack_texture_paths(1024, true, texture_paths);
}
