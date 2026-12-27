// Imports of a module: only a `using` import under #scope_export is passed on to the importers, a plain one isn't.
#import "Bit_Array";
using #import "Shapes";

visibility_bits :: () -> Bit_Array {
    bits: Bit_Array;
    return bits;
}
