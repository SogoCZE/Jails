// Procedures of an imported module and of the module it re-exports are overloads of each other.
using wrapped :: #import "Wrapped";

reexported_overloads_main :: () {
    reexported_square := make_square(2.0);
    member_square := wrapped.make_square(2.0);

    side := 2.0;
    own_squares := make_square(*side, 1);
}

main :: () {}
