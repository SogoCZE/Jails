Vec3 :: struct {
    x, y, z: float;
}

Base :: struct {
    id: u64;
    name: string;
}

// A thing that lives in the world.
Entity :: struct {
    #as using base: Base;
    position: Vec3;
    health: int = 100;
    kind: Kind;

    Kind :: enum {
        PLAYER;
        MONSTER;
    }
}

next_id: u64 = 1;

spawn_entity :: (world: *World, name: string, position: Vec3) -> *Entity {
    entity := New(Entity);
    entity.id = next_id;
    next_id += 1;
    entity.name = name;
    entity.position = position;
    entity.kind = .PLAYER;
    array_add(*world.entities, entity);
    return entity;
}

// Declared here, aliased from advanced.jai.
entity_path_exists :: (entity_path: string, follow_links := true) -> bool { return false; }

#scope_file

file_private_helper :: () -> int {
    return 42;
}
