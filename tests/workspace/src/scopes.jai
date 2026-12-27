#import "Basic";
#import "Scoped";

Vec :: struct {
    x, y: int;
}

// A macro reads the variables of its caller through a scope.
read_caller :: (caller := #scope_caller) #expand {
    total := caller.health + caller.position.x;
    caller.health = total;
}

Alpha :: (c1 := #scope_caller) #expand {
    value := 19;
    Beta(c1);
}

Beta :: (c1: Scope, c2 := #scope_caller) #expand {
    first := c1.value;
    second := c2.value;
}

caller_scope_test :: () {
    health := 10;
    position := Vec.{1, 2};
    read_caller();

    value := "text";
    Alpha();
}

// The code sees what the macro binds into the scope it's inserted into.
Iterate :: (count: int, body: Code) #expand {
    iterator :: #scope_make(#scope_parent(body));
    user :: #scope_make(iterator);

    for index: 0..count-1 {
        square := index * 0.5;
        secret := "hidden";

        #scope_bind(iterator)(index, square);
        #insert,scope(user) body;
    }
}

Forward :: (body: Code) #expand {
    Iterate(1, body);
}

Unhygienic :: (body: Code) #expand {
    inside := 41;
    #insert,scope() body;
}

Plain :: (body: Code) #expand {
    unseen := 41;
    #insert body;
}

code_test :: () {
    name := "Humperdinck";

    Iterate(8, #code {
        shown := square;
        print("% % %\n", index, shown, name);
    });

    stored :: #code print("%\n", index + 1);
    Iterate(2, stored);

    Forward(#code print("%\n", square * 2));

    outside := 1;
    Unhygienic(#code print("%\n", inside));
    Plain(#code print("%\n", outside));
}

Ring :: struct (T: Type) {
    items: [4] T;
    count: int;
}

for_expansion :: (ring: *Ring($T), body: Code, flags: For_Flags, iterators: Scope, body_scope: Scope) #expand {
    for slot, slot_index: ring.items {
        if slot_index >= ring.count  break;

        #if flags & .POINTER {
            it := *ring.items[slot_index];
        } else {
            it := slot;
        }

        it_index := slot_index;
        lap := slot_index / 2;
        unbound := 1;

        #scope_bind(iterators)(it, it_index, lap);
        #insert,scope(body_scope) body;
    }
}

ring_test :: () {
    ring: Ring(Vec);

    for ring {
        print("% % %\n", it.x, it_index, lap);
    }

    for * point, order: ring {
        point.y = order + lap;
    }
}

// The scope of defer, push_context and return.
Deferred :: (message: string, caller := #scope_caller) #expand {
    defer,scope(caller) print("%\n", message);
}

Pushed :: (new_context: #Context, caller := #scope_caller) #expand {
    push_context,defer_pop(caller) new_context;
}

Guard :: (ok: bool) #expand {
    if !ok  return,invoker false, .{x = 3, y = 4};
}

guarded :: (ok: bool) -> bool, Vec {
    Deferred("done");
    Pushed(context);
    Guard(ok);
    return true, .{1, 2};
}

add_numbers :: (first: int, second: float) -> sum: string {
    return "";
}

directives_test :: () {
    local := 3;

    current :: #scope_current;
    seen := current.local;

    where :: #scope_ident(local);
    again := where.seen;

    arguments :: #scope_arguments(add_numbers);
    argument: type_of(arguments.first);

    returns :: #scope_returns(add_numbers);
    returned: type_of(returns.sum);

    made :: #scope_make(current);
    bound := 5.5;
    #scope_bind(made)(bound);
    through := made.bound;
    above := made.local;

    {
        local := "inner";
        outer :: #scope_parent();
        from_outer := outer.local;
    }
}

// Declarations of a block of code are declared in the scope the block is inserted into.
Declare :: (caller := #scope_caller) #expand {
    #insert,scope(caller) #code {
        declared := before + 1;
    };
}

Declare_Given :: (body: Code, caller := #scope_caller) #expand {
    #insert,scope(caller) body;
}

Share :: (prepare: Code, run: Code) #expand {
    shared :: #scope_make(#scope_parent(prepare));
    #insert,scope(shared) prepare;
    #insert,scope(shared) run;
    prepared_copy := shared.prepared;
}

declarations_test :: () {
    before := 1;
    Declare();
    after := declared;

    Declare_Given(#code { given := "text"; });
    taken := given;

    Share(#code { prepared := 2.5; }, #code { ran := prepared; });
}

module_test :: () {
    counter := 0;
    bump(2);

    each_twice(#code {
        counter += pass;
    });
}

main :: () {
    caller_scope_test();
    code_test();
    ring_test();
    guarded(true);
    directives_test();
    declarations_test();
    module_test();
}
