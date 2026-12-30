Local_Point :: struct {
    x: int;
}

local_point :: (x: int) -> Local_Point {
    return .{x = x};
}

operator + :: (a: Local_Point, b: Local_Point) -> Local_Point {
    return .{x = a.x + b.x};
}
