// Syntax, types, visibility and overloads by the rules of Jai, see test_language_rules.
#import "Basic";
#import "Visibility";
#load "syntax_loaded.jai";

Syntax_Item :: struct {
    name: string;
    flags: u32;
    values: [4] int;
}

SYNTAX_SMALL :: 7.5E-1;
SYNTAX_TINY :: 1.5E-11;
SYNTAX_PRECISE :: 3.14159265358979;
SYNTAX_SHORT :: 1.5;
SYNTAX_BITS :: 0h3f800000;
SYNTAX_MASK :: 0XFF;

syntax_before :: () -> int {
    return syntax_after_ifx() + SYNTAX_AFTER_TEXT;
}

// Text with an unclosed brace, BACKEND and END_X don't end the string.
SYNTAX_TEXT :: #string END
BACKEND_CODE :: () { x := END_X;
    END

SYNTAX_AFTER_TEXT :: 2;

syntax_ifx_return :: (flag: bool) -> int {
    if flag {
        return ifx flag then 1;
    }

    return 0;
}

syntax_after_ifx :: () -> int {
    return syntax_ifx_return(true);
}

syntax_union_locals :: (x: float64) -> u64 {
    union {
        as_float: float64;
        as_bits: u64;
    }

    as_float = x;
    return as_bits >> 52;
}

syntax_precedence :: (item: *Syntax_Item, index: int, mask: u32) {
    masked := item.flags & mask == 0;
    narrowed := cast(u8) index == 5;
    summed := item.values[index] + index;
    negated := -item.values[index] + 1;
    first := *item.values[0];
    dereferenced := first.* -1 == 0;
    print("% % % % %\n", masked, narrowed, summed, negated, dereferenced);
}

// Result types of operators: untyped constants take the type of the other side.
SYNTAX_COUNT :: 5;

syntax_number_types :: (small: u8, medium: s32, big: s64, precise: float64) {
    small_plus_one := small + 1;
    constant_first := SYNTAX_COUNT + medium;
    mixed_sizes := medium + big;
    float_literal_scaled := 0.5 * precise;
    float_literal_int := 2.0 * medium;
    shifted_literal := 1 << small;
    for 0..medium { range_value := it; }
    for small..10 { untyped_end := it; }
}

syntax_imports :: (values: [] int) {
    square := make_square(2);               // Shapes, passed on by `using #import` in Visibility.
    bits: Bit_Array;                        // Bit_Array isn't passed on by a plain #import.
    intro_sort(values, (a: int, b: int) -> int { return a - b; }); // IntroSort, #scope_file in syntax_loaded.jai.
}

syntax_scopes :: (count: int) -> (result: int) {
    for outer: 0..count {
        for 0..1 { inner_index := it_index; } // A range has no it_index.
    }

    picked := ifx count > 0 then 1 else count;
    first: *int;
    last: *int;
    distance := last - first;
    if count < 0  return result = 0; // A named return value in `return name = value`.
    return result; // Named return values aren't in the body.
}

// Overloads picked by the cost of the conversions.
Ov_Color :: enum { RED; GREEN; }
Ov_Size :: enum { SMALL; BIG; }

ov_size :: (x: u8) {}
ov_size :: (x: s64) {}
ov_float :: (x: float32) {}
ov_float :: (x: float64) {}
ov_number :: (x: int) {}
ov_number :: (x: float) {}
ov_poly :: (x: $T) {}
ov_poly :: (x: int) {}
ov_any :: (x: Any) {}
ov_any :: (x: int) {}
ov_array :: (x: [] int) {}
ov_array :: (x: [..] int) {}
ov_varargs :: (x: int, rest: .. int) {}
ov_varargs :: (x: int) {}
ov_enum :: (c: Ov_Color) {}
ov_enum :: (s: Ov_Size) {}
ov_partial :: (n: int) {}
ov_partial :: (s: string, n: int) {}
Ov_A_Id :: #type,distinct u64;
Ov_B_Id :: #type,distinct u64;
Ov_C_Id :: #type,distinct s32;
Ov_Ids :: struct { b: Ov_B_Id; }
ov_id :: (id: Ov_A_Id) -> Ov_Color { return .RED; }
ov_id :: (id: Ov_B_Id) -> Ov_Size { return .BIG; }
ov_id :: (id: s32) -> int { return 0; }
ov_id :: (id: Ov_C_Id) -> bool { return false; }
ov_base :: (id: Ov_C_Id) -> bool { return false; }
ov_base :: (id: s32) -> int { return 0; }

syntax_overloads :: () {
    small: s32 = 1;
    dynamic: [..] int;
    fixed: [3] int;
    ov_size(1);
    ov_size(small);
    ov_float(1.5);
    ov_float(1.2345678);
    ov_number(small);
    ov_poly(small);
    ov_any("text");
    ov_array(fixed);
    ov_varargs(1);
    ov_enum(.BIG);

    print :: (x: int) {}
    print(5);
    print("outer %\n", 1);
    ov_partial("a", 1);

    b_id: Ov_B_Id;
    ids: Ov_Ids;
    c_id: Ov_C_Id;
    from_b_id := ov_id(b_id);
    from_field := ov_id(ids.b);
    from_c_id := ov_id(c_id);
    from_s32 := ov_base(small);
}

// Postfix operators after any expression.
Syntax_Pair :: struct(T: Type) { a, b: T; }
Syntax_Handler :: #type (x: int) -> int;
syntax_double :: (x: int) -> int { return x * 2; }
syntax_handler :: () -> Syntax_Handler { return syntax_double; }
syntax_apply :: (f: () -> int) -> int { return f(); }

syntax_postfix :: () {
    handlers: [2] Syntax_Handler;
    handlers[0] = syntax_double;
    called := handlers[0](1);
    pairs := Syntax_Pair(int).[.{1, 2}];
    chained := (syntax_handler())(2);
    five := syntax_apply(() => 5);
    after_lambda := five;
}

// Overload with a defaulted pointer parameter after one that doesn't fit.
ov_lookup :: (h: bool) -> *[..] s32 { return null; }
ov_lookup :: (h: s32, p: *void = null) -> *s32 { return null; }
ov_check :: (h: s32) { looked_up := ov_lookup(h); }
