// Struct literals without the dot and designators with member paths and subscripts.

Literal_Item :: struct {
    title: string;
    amount: int;
}

Literal_Point :: struct {
    px, py: int;
}

Literal_Person :: struct {
    nickname: string;
    items: [4] Literal_Item;
    inventory: [..] Literal_Item;
    location: Literal_Point;
}

ORIGIN_PERSON : Literal_Person : {nickname="Origin"};
TYPED_PERSON :: Literal_Person.{nickname="Typed", location=.{px=1, py=2}};
DOTTED_PERSON : Literal_Person : .{nickname="Dotted"};
PERSON_COUNT :: 4;
PERSON_SLOTS :: PERSON_COUNT * 2;
PERSON_TITLE :: "Někdo";
PERSON_SCALE :: 1.5;
PERSON_LIMIT :: #run person_limit();
global_person: Literal_Person = .{nickname="Global"};
declared_person: Literal_Person;

greet_person :: (person: Literal_Person) {}

person_limit :: () -> int {
    return PERSON_COUNT * 8;
}

make_person :: (index: int) -> Literal_Person {
    alex: Literal_Person = {nickname="Alex", location={px=1, py=2}};
    with_items: Literal_Person = {items[0].title="Test item", location.px = 3};
    typed := Literal_Person.{items[1].amount = 2};
    indexed: Literal_Person = {items[index].amount = 4};
    alex = {nickname="Changed"};
    greet_person({nickname="Guest"});
    local_limit := PERSON_COUNT;
    choice := ifx index then Literal_Person.{nickname="A"} else {nickname="B"};
    return {nickname="Returned"};
}

// Array literals without the dot...
Literal_Shelf :: struct {
    shelf_points: [] Literal_Point;
}

place_points :: (points: [] Literal_Point) {}

make_shelf :: () -> [] Literal_Point {
    numbers: [] int = [1, 2];
    single: [] int = [PERSON_COUNT];
    items: [] Literal_Item = [{title="First"}, .{amount=3}];
    shelf: Literal_Shelf = {shelf_points=[{px=5}]};
    grid: [] [] Literal_Point = [[{py=7}], []];
    place_points([{px=8}, {py=9}]);
    fixed: [2] Literal_Point = [{px=10}, {px=11}];
    return [{py=12}];
}
