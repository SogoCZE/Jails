// Sizes, alignments and offsets shown in hover.

#import "Basic";
#import "Hash_Table";

Layout_Padded :: struct {
    first: u8;
    second: s64;
    third: u8;
}

Layout_Aligned :: struct {
    small: u8;
    wide: u8 #align 16;
    last: u8;
}

Layout_Packed :: struct {
    offset: u32;
    index: u32;
    kind: u16;
} #no_padding

Layout_Mixed :: struct {
    text: string;
    view: [] u8;
    list: [..] u8;
    fixed: [3] u16;
    pointer: *Layout_Mixed;
    callback: (x: int) -> int;
    anything: Any;
    kind: Type;
    inferred := 5;
    ratio := 1.5;
    flag := true;
    a, b: s16;
}

Layout_Kind :: enum u8 {
    SCALAR :: 0;
    VECTOR :: 1;
    TEXT   :: 2;
}

Layout_Big_Enum :: enum {
    FIRST :: 5;
    SECOND;
    THIRD :: SECOND * 2;
    FOURTH;
}

Layout_Bits :: enum_flags u16 {
    READ;
    WRITE;
    EXECUTE;
}

Layout_Union :: union {
    bytes: [9] u8;
    number: s64;
}

Layout_Value :: union kind: Layout_Kind {
    scalar: float64;
    vector: [3] u8;
    text: string;
}

Layout_Fruit :: union fruit: Layout_Kind {
    .SCALAR ,, weight: s64;
    .VECTOR ,, ripe: bool;
    .TEXT   ,, name: string;
}

Layout_Nested :: struct {
    head: u8;

    union {
        whole: s32;
        parts: [5] u8;
    }

    struct {
        inner_wide: s64;
        inner_small: u8;
    }

    tail: u8;
}

Layout_Overlaid :: struct {
    x, y, z: float;
    #overlay (y) yz: [2] float;
    visible: bool;
}

LAYOUT_COUNT :: 4;
LAYOUT_BYTES :: LAYOUT_COUNT * 2 + size_of(Layout_Padded);
LAYOUT_SHIFTED :: 1 << 12;
LAYOUT_WITH_NAMES :: true;

Layout_Counted :: struct {
    items: [LAYOUT_COUNT * 2 + 1] u16;
    padded: [size_of(Layout_Padded)] u8;
    kinds: [Layout_Big_Enum.SECOND] u8;

    #if LAYOUT_WITH_NAMES {
        name: string;
    } else {
        id: u8;
    }

    #if OS == .WINDOWS {
        on_windows: *void;
    } else {
        elsewhere: *void;
    }

    done: bool;
}

LAYOUT_TARGET :: OS;

Layout_Targeted :: struct {
    #if LAYOUT_TARGET == .WINDOWS {
        windows_handle: s64;
    } else {
        other_handle: s64;
    }

    id: s32;
}

Layout_Combined :: struct {
    #if LAYOUT_WITH_NAMES && LAYOUT_COUNT > 2 {
        label: string;
    }

    #if !LAYOUT_WITH_NAMES || LAYOUT_COUNT > 8 {
        second_label: string;
    }

    tag: u8;
}

Layout_Ring :: struct (T: Type, N: int, Extra := 2) {
    data: [N] T;
    extra: [Extra] u8;
    head: u8;
}

Layout_Handle :: #type,distinct u32;
Layout_Alias :: Layout_Ring(u16, 3);

Layout_Holder :: struct {
    ring: Layout_Ring(s64, LAYOUT_COUNT, Extra=1);
    handle: Layout_Handle;
    literal := int.[1, 2, 3];
}

// Table has an #if on a parameter of its module, which no #import here sets.
Layout_With_Table :: struct {
    table: Table(string, int);
    after: u8;
}

// What we can't be sure about has no size.

Layout_Generated :: struct {
    before: s64;
    #insert "generated: s64;";
    after: u8;
}

Layout_By_Parameter :: struct (ENABLED: bool) {
    always: s32;

    #if ENABLED {
        sometimes: s64;
    }
}

Layout_Run_Count :: struct {
    ok: u8;
    counted: [#run layout_count()] u8;
}

layout_count :: () -> int {
    return 3;
}

// A name declared under an #if we can decide means the declaration of the taken branch.
#if LAYOUT_WITH_NAMES {
    Layout_Chosen :: struct { value: s64; }
} else {
    Layout_Chosen :: struct { value: u8; }
}

Layout_Uses_Chosen :: struct {
    chosen: Layout_Chosen;
}

// Under one we can't decide it can be either of them.
#if #run layout_count() == 3 {
    Layout_Either :: struct { value: s64; }
} else {
    Layout_Either :: struct { value: u8; }
}

Layout_Uses_Either :: struct {
    either: Layout_Either;
}

layout_small :: (value: u8) {}
layout_small :: (value: u16) {}

layout_use :: () {
    ring: Layout_Ring(u16, 3);
    ring.data[0] = 1;
    ring.head = 2;

    value: Layout_Value;
    value.kind = .TEXT;
    value.text = "tagged";

    layout_small(LAYOUT_COUNT);
    layout_small(LAYOUT_SHIFTED);

    bytes := size_of(Layout_Padded);
    array_bytes := size_of([4] Layout_Padded);
    unknown_bytes := size_of(Layout_Generated);
    print("% % % %\n", bytes, array_bytes, unknown_bytes, ring.head);
}
