// Scope is not a reserved name: a declaration of the program hides the builtin type.
#import "Basic";

Scope :: struct {
    depth: int;
}

own_scope_test :: () {
    own_scope: Scope;
    own_depth := own_scope.depth;
    print("%\n", own_depth);
}
