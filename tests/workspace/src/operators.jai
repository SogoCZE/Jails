#import "Basic";
#import "Math";

Complex_Number :: struct {
    a, b: float;
}

// Adds two complex numbers.
operator + :: (x: Complex_Number, y: Complex_Number) -> Complex_Number {
    return .{x.a + y.a, x.b + y.b};
}

operator * :: (x: Complex_Number, k: float) -> Complex_Number #symmetric {
    return .{x.a * k, x.b * k};
}

operator == :: (x: Complex_Number, y: Complex_Number) -> bool {
    return x.a == y.a && x.b == y.b;
}

operator - :: (x: Complex_Number) -> Complex_Number {
    return .{-x.a, -x.b};
}

Grid :: struct {
    cells: [16] int;
}

operator [] :: (grid: Grid, index: int) -> int {
    return grid.cells[index];
}

operator []= :: (grid: *Grid, index: int, value: int) {
    grid.cells[index] = value;
}

operators_test :: () {
    p := Complex_Number.{1, 2};
    q := Complex_Number.{3, 4};

    sum := p + q;
    scaled := 2.0 * p;
    p += q;
    different := p != q;
    negated := -p;

    grid: Grid;
    first := grid[0];
    grid[1] = 5;

    count := 1 + 2;

    v := Vector3.{1, 2, 3};
    doubled := v * 2.0;
    m: Matrix4;
    transformed := m * Vector4.{1, 2, 3, 4};

    print("% % % % % % % %\n", sum, scaled, different, negated, first, count, doubled, transformed);
}

local_operator_test :: () {
    Meters :: struct {
        value: float;
    }

    operator + :: (a: Meters, b: Meters) -> Meters {
        return .{a.value + b.value};
    }

    total := Meters.{1} + Meters.{2};
    print("%\n", total);
}

aliased_operator_test :: () {
    Local :: #import "Local_Only";
    operator + :: Local.operator+;

    point := Local.local_point(1);
    aliased_sum := point + point;
    print("%\n", aliased_sum);
}

operator_call_test :: () {
    Local :: #import "Local_Only";

    p := Complex_Number.{1, 2};
    called_sum := operator+(p, p);
    called_scaled := operator*(p, 2.0);
    inferred_sum := operator+(p, .{a = 3, b = 4});

    spot := Local.local_point(1);
    module_sum := Local.operator+(spot, spot);

    add_points := Local.operator+;
    added := add_points(spot, spot);

    print("% % % % %\n", called_sum, called_scaled, inferred_sum, module_sum, added);
}
