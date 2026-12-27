// Pointer to a struct or union passed to a parameter of that type dereferences automatically, one level.

Thing :: struct { a: int; }
Named :: struct { name: string; }
Person :: struct { name: string; age: int; }
Box :: struct (T: Type) { value: T; }
Pair :: struct (A: Type, B: Type) { a: A; b: B; }
Shape :: union { radius: float; side: float; }

by_value :: (thing: Thing) -> int { return thing.a; }
by_pointer :: (thing: *Thing) -> int { return thing.a; }
with_more :: (thing: Thing, factor: int) -> int { return thing.a * factor; }
restricted :: (thing: $T/Thing) -> T { return thing; }
greet :: (named: $T/interface Named) -> T { return named; }
Listed :: Type.[Thing, Person];
listed :: (value: $T/Listed) -> T { return value; }
listed_pointer :: (value: $T/.[*Thing]) -> T { return value; } // Doesn't take a `*Thing`.
Both :: Type.[*Thing, Thing];
listed_both :: (value: $T/Both) -> T { return value; }
unbox :: (box: Box($T)) -> T { return box.value; }
first_of :: (pair: Pair) -> pair.A { return pair.a; }
area :: (shape: Shape) -> float { return shape.radius; }
anything :: (value: $T) -> T { return value; }

over :: (thing: Thing) -> string { return "value"; }
over :: (thing: *Thing) -> string { return "pointer"; }
reversed :: (thing: *Thing) -> string { return "pointer"; }
reversed :: (thing: Thing) -> string { return "value"; }

// Only structs and unions dereference.
count_of :: (n: int) -> int { return n; }
text_of :: (s: string) -> string { return s; }
items_of :: (items: [..]int) -> int { return items.count; }
as_int :: (value: $T/.[int, s32]) -> T { return value; }

// Member access, using and for go through one pointer too.
Kind :: enum { FIRST; SECOND; }
Bag :: struct { things: [4] Thing; }
Holder :: struct { using held: *Thing; }

for_expansion :: (bag: *Bag, body: Code, flags: For_Flags) #expand {
    for `it, `it_index: bag.things {
        #insert body;
    }
}

each_number :: (numbers: *[..]int, body: Code, flags: For_Flags) #expand {
    for `it, `it_index: numbers.* {
        #insert body;
    }
}

main :: () {
    thing: Thing;
    thing_ptr := *thing;
    thing_ptr_ptr := *thing_ptr;
    person: Person;
    person_ptr := *person;
    box: Box(int);
    box_ptr := *box;
    pair: Pair(int, float);
    pair_ptr := *pair;
    shape: Shape;
    shape_ptr := *shape;
    number := 3;
    number_ptr := *number;
    text := "text";
    text_ptr := *text;
    items: [..]int;
    items_ptr := *items;
    items_ptr_ptr := *items_ptr;
    builder: String_Builder;
    bag: Bag;
    bag_ptr := *bag;
    bag_ptr_ptr := *bag_ptr;
    holder: Holder;
    kind := Kind.FIRST;
    kind_ptr := *kind;

    by_value_result := by_value(thing_ptr);
    restricted_result := restricted(thing_ptr);
    greeted := greet(person_ptr);
    unboxed := unbox(box_ptr);
    first := first_of(pair_ptr);
    listed_result := listed(thing_ptr);
    listed_both_result := listed_both(thing_ptr);
    anything_result := anything(thing_ptr);
    print("% % % % % % % % % %\n", by_value_result, restricted_result.a, greeted.age, unboxed, first, listed_result.a, listed_both_result.a, anything_result.a, over(thing_ptr), area(shape_ptr));
}

#import "Basic";
