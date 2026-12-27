#import "Basic";
#import "Shapes";
Math :: #import "Math";

#load "entities.jai";
#load "advanced.jai";

// Maximum number of entities in the world.
MAX_ENTITIES :: 128;

Color :: enum u8 {
    RED;
    GREEN;
    BLUE :: 10;
    YELLOW;
}

Flags :: enum_flags {
    VISIBLE;
    SOLID;
    ANIMATED;
}

World :: struct {
    entities: [..] *Entity;
    names: [] string;
    grid: [16] int;
    lookup: Table_Like(string, int);
    background := Color.BLUE;
    gravity: Math.Vector3;
} @world_note

Table_Like :: struct (Key: Type, Value: Type) {
    keys: [..] Key;
    values: [..] Value;
    count: int;
}

table_get :: (table: *Table_Like($K, $V), key: K) -> V, bool {
    for table.keys {
        if it == key return table.values[it_index], true;
    }
    dummy: V;
    return dummy, false;
}

// Adds two numbers.
add :: (a: int, b: int) -> int {
    return a + b;
}

add :: (a: float, b: float) -> float {
    return a + b;
}

make_world :: () -> *World {
    world := New(World);
    world.background = .GREEN;
    return world;
}

describe :: (color: Color) -> string {
    if color == {
        case .RED; return "red";
        case .GREEN; return "green";
        case; return "other";
    }
}

main :: () {
    world := make_world();
    player := spawn_entity(world, "player", .{1, 2, 3});
    player.health -= 10;

    total := add(1, 2);
    ratio := add(1.5, 2.5);

    for entity, index: world.entities {
        print("% %\n", index, entity.name);
        entity.position.x += 1;
    }

    for world.grid {
        total += it;
    }

    for i: 0..10 {
        total += i;
    }

    value, found := table_get(*world.lookup, "hello");

    v := Math.Vector3.{1, 2, 3};
    length := Math.length(v);

    square := make_square(4);
    area := square_area(square);

    c := Color.YELLOW;
    name := describe(c);
    flags := Flags.VISIBLE | .SOLID;

    text := "hello";
    count := text.count;

    context.allocator = temp;

    print("% % % % % % % %\n", total, ratio, value, found, length, area, name, count);
}
