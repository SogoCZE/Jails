// Polymorphic structs instantiated with named arguments.

Poly_Cell :: struct {
    alive: bool;
}

Poly_Grid :: struct (width: int, Cell: Type) {
    cells: [width] Cell;
}

use_grids :: () {
    named: Poly_Grid(width=4, Cell=Poly_Cell);
    mixed: Poly_Grid(8, Cell=Poly_Cell);
    swapped := Poly_Grid(Cell=Poly_Cell, width=2).{};
    named.cells[0].alive = true;
    mixed.cells[1].alive = false;
    swapped.cells[1].alive = true;
}

Poly_Size :: enum {
    SMALL;
    LARGE;
}

Poly_Sized :: struct (size: Poly_Size) {
    value: int;
}

use_sized :: () {
    named: Poly_Sized(size=.LARGE);
    positional: Poly_Sized(.SMALL);
}
