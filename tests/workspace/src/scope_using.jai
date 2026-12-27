#import "Basic";
#import "Scoped";

Bind :: () -> Scope #expand {
    bound := 7;
    unbound := 1;

    scope :: #scope_make(null);
    #scope_bind(scope)(bound);

    return,macro_constant scope;
}

Whole :: (skipped: int) -> Scope #expand {
    using Bind();
    extra := "text";
    current :: #scope_current;
    late := 2.5;

    return,macro_constant current;
}

Passed_On :: () -> Scope #expand {
    return,macro_constant Bind();
}

Hold :: (given: $T) -> Scope #expand {
    held := given;

    scope :: #scope_make(null);
    #scope_bind(scope)(held);

    return,macro_constant scope;
}

Hold_All :: (given: $T) -> Scope #expand {
    kept := given;
    return,macro_constant #scope_current;
}

Chained :: () -> Scope #expand {
    outer := 5;
    made :: #scope_make(#scope_current);

    inner := 6;
    #scope_bind(made)(inner);

    return,macro_constant made;
}

Shape :: () -> Type #expand {
    return,macro_constant struct { width: int; label: string; };
}

Five :: () -> int #expand {
    return,macro_constant 5;
}

Uses_Caller :: (caller := #scope_caller) #expand {
    using caller;
    seen := near;
}

Uses_Parameter :: (using caller := #scope_caller) #expand {
    taken := near;
}

bound_test :: () {
    start := 0;
    using Bind();
    first := bound;
}

whole_test :: () {
    using Whole(1);
    second := bound;
    third := extra;
    fourth := late;
}

passed_on_test :: () {
    using Passed_On();
    forwarded := bound;
}

hold_test :: () {
    {
        using Hold("text");
        length := held.count;
    }

    {
        using Hold_All(2.5);
        copied := kept;
    }
}

constant_test :: () {
    stored :: Bind();
    through := stored.bound;

    {
        using stored;
        again := bound;
    }
}

filter_test :: () {
    using,only(extra) Whole(1);
    filtered := extra;
}

chained_test :: () {
    made :: Chained();
    deep := made.outer;

    using made;
    nearest := inner;
}

type_test :: () {
    Made_Shape :: Shape();
    shape: Made_Shape;
    shape.label = "name";

    five :: Five();
    numbers: [five] int;
    print("% %\n", shape, numbers.count);
}

caller_test :: () {
    far := 1;

    {
        near := 2;
        Uses_Caller();
        Uses_Parameter();
    }
}

module_test :: () {
    using Check_State();
    state.count += 1;
}

main :: () {
    bound_test();
    whole_test();
    passed_on_test();
    hold_test();
    constant_test();
    filter_test();
    chained_test();
    type_test();
    caller_test();
    module_test();
}
