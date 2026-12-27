#import "Hash_Table";

Thing :: struct {
    value: int;
    label: string;
}

use_table :: () {
    table: Table(string, Thing);
    table_add(*table, "a", .{value = 1});
    for table {
        print("% %\n", it_index, it.label);
    }
    for * table {
        by_pointer := it;
    }
    for table {
        by_value := it;
    }
    ok, found := table_find(*table, "a");
    ptr := table_find_pointer(*table, "a");
    ptr.value += 1;
    print("% %\n", ok, found.value);
}

move :: (using thing: *Thing, delta: int) {
    value += delta;
}

make_things :: () -> [..] Thing {
    things: [..] Thing;
    array_add(*things, .{value = 2});
    last := pop(*things);
    last.label = "x";
    p := New(Thing);
    p.value = 3;
    arr := NewArray(10, Thing);
    arr[0].value = 1;
    return things;
}

Shape_Kind :: enum {
    CIRCLE;
    SQUARE;
}

shape_name :: (kind: Shape_Kind) -> string {
    return ifx kind == .CIRCLE then "circle" else "square";
}

local_procs :: () {
    helper :: (x: int) -> int { return x * 2; }
    y := helper(3);
    Local_Struct :: struct { a: int; }
    s: Local_Struct;
    s.a = y;
}

Vector2 :: struct {
    x, y: float;
}

operator + :: (a: Vector2, b: Vector2) -> Vector2 {
    return .{a.x + b.x, a.y + b.y};
}

sum_vectors :: () -> float {
    a := Vector2.{1, 2};
    b := Vector2.{3, 4};
    c := a + b;
    return c.x;
}

#if OS == .WINDOWS {
    platform_name :: () -> string { return "windows"; }
} else {
    platform_name :: () -> string { return "other"; }
}

#import "Sort";

sort_things :: (things: [] Thing) {
    quick_sort(things, x => x.value);
}

grow_things :: (things: *[..] Thing) {
    slot := array_add(things);
    slot.value = 5;
}

Row :: struct {
    cells: [..] Thing;
}

nested_loops :: (rows: [] Row) -> int {
    total := 0;
    for rows {
        for it.cells {
            total += it.value;
        }
    }
    n := 1;
    {
        m := n + 1;
        total += m;
    }
    numbers := int.[1, 2, 3];
    return total + numbers.count;
}

#add_context current_row: *Row;

context_rows :: () -> int {
    row := context.current_row;
    return context.current_row.cells.count + row.cells.count;
}

Tint :: enum {
    WARM;
    COLD;
}

apply :: (kind: Shape_Kind) {}
apply :: (tint: Tint, strength: int) {}

inferred_enums :: () {
    apply(.CIRCLE);
    apply(.COLD, 2);
    tint := cast(Tint) .WARM;
}

system_c :: #system_library "libc";
c_strlen :: (text: *u8) -> u64 #foreign system_c "strlen";

draw_panel :: (x: float, y: float, width: float, height: float, border := 1.0, rounded := false, title := "") #no_context {}
old_panel :: () #deprecated "Use draw_panel." {}
only_ints :: (value: $T) -> T #modify { return T == int; } #no_aoc { return value; }
push_four :: (a := 0, b := 0, c := 0, d := 0) {}
path_exists_alias :: entity_path_exists;

Gender :: enum {
    MALE;
    FEMALE;
    OTHER;
}

pick_gender :: (first: $T, second: T) -> *T {
    return *first;
}

poly_calls :: () {
    gender: Gender;
    picked := pick_gender(second=.MALE, first=gender);
    lookup: Table_Like(string, int);
    value, found := table_get(*lookup, "key");
}

// `$T` and `$R` bound from the types of a procedure argument.
Job_Args :: struct { size: int; }
job_args_procedure :: (globals: *int, args: *Job_Args, flags: u8) -> float #c_call { return 0; }
run_job :: (globals: int, procedure: (globals: *int, args: *$T, flags: u8) -> $R #c_call, args: T) -> T, R { return args, 0; }

poly_procedure_arguments :: () {
    job_args, job_result := run_job(1, job_args_procedure, .{});
}

Ring :: struct (Elem: Type, N: int) {
    items: [N] Elem;
}

RING_SIZE :: 8;

ring_push :: (ring: *Ring, item: ring.Elem) -> *ring.Elem { return null; }
ring_last :: (ring: *$R/Ring) -> R.Elem { return ring.items[0]; }
ring_slots :: (ring: *Ring($E, $N)) -> [N] E { return ring.items; }
ring_total :: (rings: [] Ring) -> int { return rings.count; }
ring_make :: ($N: int) -> [N] int { result: [N] int; return result; }

Shapes_Named :: #import "Shapes";
box_get :: (box: *Shapes_Named.Box) -> box.Item { return box.item; }

poly_rings :: () {
    ring: Ring(Gender, 4);
    big_ring: Ring(Thing, RING_SIZE);
    pushed := ring_push(*ring, .MALE);
    ring_tail := ring_last(*ring);
    ring_items := ring_slots(*ring);
    ring_array: [2] Ring(Gender, 4);
    ring_count := ring_total(ring_array);
    made := ring_make(16);
    box: Shapes_Named.Box(Thing);
    box_item := box_get(*box);
    ring_capacity := ring.N;
    ring_table: Table(string, Thing);
    table_load := ring_table.LOAD_FACTOR_PERCENT;
    generic_load := Table.LOAD_FACTOR_PERCENT;
    table_key: ring_table.Key_Type;
    first_slot := ring.items;
}

after_named :: (a := 0, b := 0, c: $T) -> T { return c; }

named_then_positional :: () {
    after_named_value := after_named(b = 1, "text");
}

// Procedure types of fields: through `#type` and written directly.
Hover_Draw_Procedure :: #type (canvas: *Hover_Canvas, user_data: *void) -> bool;
Hover_Canvas :: struct { width: int; }
Hover_Draw_Data :: struct {
    draw: Hover_Draw_Procedure;
    inline_draw: (scale: float) -> int;
}

hover_draw :: (data: *Hover_Draw_Data) {
    callback := data.draw;
    scaled := data.inline_draw;
}
