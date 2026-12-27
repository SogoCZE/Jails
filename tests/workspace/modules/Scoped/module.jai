// Macros that work with the scope of their caller, used by the language server tests.

// Adds to the counter of the caller.
bump :: (amount: int, caller := #scope_caller) #expand {
    caller.counter += amount;
}

// Runs the code twice, it sees the number of the pass.
each_twice :: (body: Code) #expand {
    passes :: #scope_make(#scope_parent(body));

    for pass: 0..1 {
        #scope_bind(passes)(pass);
        #insert,scope(passes) body;
    }
}

Scoped_State :: struct {
    count: int;
}

scoped_state: Scoped_State;

Check_State :: () -> Scope #expand {
    scope :: #scope_make(null);

    state := *scoped_state;
    #scope_bind(scope)(state);

    return,macro_constant scope;
}
