// Polymorphic restrictions: `$T/Type` and `$T/interface Type`.

Vector2 :: struct { x: float; y: float; }
Named :: struct { name: string; }
Person :: struct { name: string; age: int; }
Numbered :: struct { name: int; }

length :: (v: $T/Vector2) -> float {
    return v.x;
}

scale :: (v: *$T/Vector2, factor: float) {
    v.x *= factor;
}

greet :: (thing: $T/interface Named) -> T {
    print("%", thing.name);
    return thing;
}

Scalar :: Type.[float32, float64];
twice :: (x: $T/Scalar) -> T { return x * 2; }
show_text :: (text: $T/.[string, Code]) {}

Tagged :: struct { IS_TAGGED :: true; }
Box :: struct { IS_TAGGED :: true; value: int; }
tag :: (t: *$T/interface Tagged) {}

kind :: (x: $T) -> string { return "other"; }
kind :: (x: $T/Vector2) -> string { return "vector"; }
kind :: (x: $T/interface Named) -> string { return "named"; }

main :: () {
    v: Vector2;
    p: Person;
    n: Numbered;
    f: float32;
    s := "text";
    box: Box;
    greeted := greet(p);
    k1 := kind(v);
    k2 := kind(p);
    k3 := kind(n);
    print("% % % % %", greeted.age, k1, k2, k3, length(v));
    scale(*v, 2);
}

#import "Basic";
