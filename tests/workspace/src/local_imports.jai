// `#import` in a procedure body brings the module in only for that block.
local_imports_main :: () {
    #import "Local_Only";
    using,only(sqrt) math :: #import "Math";

    point := local_point(1);
    sum := point + point;
    root := sqrt(2.0);

    point.x = 2;
}

local_imports_outside :: () {
    point := 1;
}

main :: () {}
