// A tiny local module used by the language server tests.

Square :: struct {
    side: float;
}

make_square :: (side: float) -> Square {
    return .{side = side};
}

square_area :: (square: Square) -> float {
    return square.side * square.side;
}

#scope_module

internal_helper :: () {}

#scope_export

Box :: struct (Item: Type) {
    item: Item;
}
