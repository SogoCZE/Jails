// `using,only` and `using,except` limit the names a `using` brings in.
#import "Basic";
#import "Filtered";
using,only(sqrt) math :: #import "Math";

Vector :: struct {
    x: float;
    y: float;
    z: float;
}

using_filters_main :: () {
    square := make_square(2);   // Shapes through `using,except(square_area)` in Filtered.
    root := sqrt(2.0);

    vector: Vector;
    using,except(z) vector;
    x = 1;
}

main :: () {}
