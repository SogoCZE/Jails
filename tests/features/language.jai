test_advanced :: () {
    open_document(server, ADVANCED);

    expect_hover("for over Table: it is value", at(ADVANCED, "it.|label"), "label: string");
    expect_hover("for over Table: it_index is key", at(ADVANCED, "it_index, it.label"), "it_index: string");
    expect_hover("for over Table: #if flags & .POINTER picks the value branch", at(ADVANCED, "by_value := it"), "by_value: Thing");
    expect_hover("for * over Table: pointer branch", at(ADVANCED, "by_pointer := it"), "by_pointer: *Thing");
    expect_hover("table_find second return", at(ADVANCED, "ok, |found :="), "found: Thing");

    // table.Key_Type and table.Value_Type of the passed table
    expect_hover("hover table_add shows types of the table", at(ADVANCED, "tab|le_add(*table, \"a\""), "```jai\ntable_add :: (table: *Table(string, Thing), key: string, value: Thing) -> *Thing\n```");
    expect_hover("hover table_find shows types of the table", at(ADVANCED, "ok, found := tab|le_find"), "table_find :: (\n    table: *Table(string, Thing),\n    key: string\n) -> (success: bool, Thing)");
    expect_hover("$T bound from a parameter of a procedure argument", at(ADVANCED, "job_args, job_result"), "job_args: Job_Args");
    expect_hover("$R bound from the return type of a procedure argument", at(ADVANCED, "job_result :="), "job_result: float");
    expect_hover("hover of a call shows types bound from a procedure argument", at(ADVANCED, "ru|n_job(1"), "args: *Job_Args", "args: Job_Args", "-> Job_Args, float");
    label := signature_label_at(at(ADVANCED, "run_job(1, job_args_procedure, |"));
    check("signature help shows types bound from a procedure argument", contains(label, "args: Job_Args"), label);
    label = signature_label_at(at(ADVANCED, "table_add(*table, |\"a\""));
    check("signature help of table_add", label == "table_add :: (table: *Table(string, Thing), key: string, value: Thing) -> *Thing", label);

    resolved, item := resolved_completion_item({ADVANCED, "ptr.value += 1;"}, "table.table_ad", "table_add");
    check("method style completion shows types of the table", label_detail(item) == " (table: *Table(string, Thing), key: string, value: Thing) -> *Thing", item);

    // Zed shows the resolved detail in the list, it must not fall back to Key_Type.
    check("resolved method style completion shows types of the table", json_string(json_get(resolved, "detail")) == "table_add :: (table: *Table(string, Thing), key: string, value: Thing) -> *Thing", resolved);

    {
        labels := ranked_labels({ADVANCED, "ptr.value += 1;"}, "key_text := \"x\"; table_add(*table, ");
        first_value := "";

        for labels {
            if !ends_with(it, "=") {
                first_value = it;
                break;
            }
        }

        check("completion of table key prefers its type", first_value == "key_text", labels);
    }

    // Any poly struct, not only Table. Value parameters show their value.
    expect_hover("hover poly struct parameter of any struct", at(ADVANCED, "pushed := |ring_push"), "```jai\nring_push :: (ring: *Ring(Gender, 4), item: Gender) -> *Gender\n```");
    expect_hover("hover poly struct restriction", at(ADVANCED, "ring_tail := |ring_last"), "```jai\nring_last :: (ring: *Ring(Gender, 4)) -> Gender\n```");
    expect_hover("hover value parameter bound by a pattern", at(ADVANCED, "ring_items := |ring_slots"), "```jai\nring_slots :: (ring: *Ring(Gender, 4)) -> [4] Gender\n```");
    expect_hover("hover array of poly structs keeps the parameter type", at(ADVANCED, "ring_count := |ring_total"), "```jai\nring_total :: (rings: [] Ring(Gender, 4)) -> int\n```");
    expect_hover("hover $N: int parameter", at(ADVANCED, "made := |ring_make"), "```jai\nring_make :: ($N: int) -> [16] int\n```");
    expect_hover("hover poly struct from a named import", at(ADVANCED, "box_item := |box_get"), "```jai\nbox_get :: (box: *Box(Thing)) -> Thing\n```");
    expect_hover("return type of poly struct from a named import", at(ADVANCED, "box_item :="), "box_item: Thing");
    expect_hover("hover poly struct with value parameter", at(ADVANCED, "ring: Ring(Gender, 4)"), "ring: Ring(Gender, 4)");
    expect_hover("hover poly struct with constant parameter", at(ADVANCED, "big_ring:"), "big_ring: Ring(Thing, RING_SIZE)");
    expect_hover("fixed array dimension from a pattern", at(ADVANCED, "ring_items :="), "ring_items: [4] Gender");
    expect_hover("fixed array dimension from $N: int", at(ADVANCED, "made :="), "made: [16] int");
    expect_hover("field with dimension of the instance", at(ADVANCED, "first_slot := ring.|items"), "(field) items: [4] Gender");
    label = signature_label_at(at(ADVANCED, "ring_push(*ring, |.MALE)"));
    check("signature help of poly struct parameter", label == "ring_push :: (ring: *Ring(Gender, 4), item: Gender) -> *Gender", label);
    item = completion_item({ADVANCED, "first_slot := ring.items"}, "box.box_g", "box_get");
    check("method style completion of poly struct from a named import", label_detail(item) == " (box: *Box(Thing)) -> Thing", item);

    // Struct parameters are members of the struct and of its instances.
    expect_completion("struct parameters are members of an instance", {ADVANCED, "first_slot := ring.items"}, "ring_table.", "Key_Type", "Value_Type", "LOAD_FACTOR_PERCENT", "REFILL_REMOVED", "given_hash_function", "count");
    expect_completion("struct parameters are members of the type", {ADVANCED, "first_slot := ring.items"}, "Table.", "Key_Type", "LOAD_FACTOR_PERCENT", "Entry", "!count");
    items := completion_items({ADVANCED, "first_slot := ring.items"}, "ring.");
    elem_detail := label_detail(item_labeled(items, "Elem"));
    n_detail := label_detail(item_labeled(items, "N"));
    check("completion of struct parameters shows the instance values", elem_detail == " = Gender" && n_detail == " :: 4", tprint("Elem'%' N'%'", elem_detail, n_detail));

    expect_hover("hover value struct parameter of an instance", at(ADVANCED, "ring_capacity := ring.|N"), "```jai\n(parameter) N : int : 4\n```");
    expect_hover("type of value struct parameter", at(ADVANCED, "ring_capacity :="), "ring_capacity: int");
    expect_hover("hover type struct parameter of an instance", at(ADVANCED, "table_key: ring_table.K|ey_Type"), "```jai\nKey_Type = string\n```");
    expect_hover("struct parameter as a type", at(ADVANCED, "table_key:"), "table_key: string");
    expect_hover("hover struct parameter with default value", at(ADVANCED, "table_load := ring_table.L|OAD_FACTOR_PERCENT"), "(parameter) LOAD_FACTOR_PERCENT : u32 : 70");
    expect_hover("type of struct parameter with default value", at(ADVANCED, "table_load :="), "table_load: u32");
    expect_hover("type of struct parameter of the type", at(ADVANCED, "generic_load :="), "generic_load: u32");
    expect_definition_in("definition of struct parameter of an instance", at(ADVANCED, "table_load := ring_table.L|OAD_FACTOR_PERCENT"), "Hash_Table.jai", "LOAD_FACTOR_PERCENT: u32 = 70");

    expect_hover("table_find_pointer", at(ADVANCED, "ptr := table_find_pointer"), "ptr: *Thing");
    expect_definition("using parameter member", at(ADVANCED, "value += delta"), at(ADVANCED, "value: int"));
    expect_hover("pop returns element", at(ADVANCED, "last := pop"), "last: Thing");
    expect_hover("New returns pointer", at(ADVANCED, "p := New(Thing)"), "p: *Thing");
    expect_hover("NewArray returns view", at(ADVANCED, "arr := NewArray"), "arr: [] Thing");
    expect_definition("subscript member", at(ADVANCED, "arr[0].|value"), at(ADVANCED, "value: int"));
    expect_definition("ifx comparison enum", at(ADVANCED, ".|CIRCLE then \"circle\""), at(ADVANCED, "CIRCLE;"));
    expect_definition("local procedure", at(ADVANCED, "y := |helper(3)"), at(ADVANCED, "helper :: "));
    expect_definition("local struct member", at(ADVANCED, "s.|a = y"), at(ADVANCED, "Local_Struct :: struct"));
    expect_hover("operator overload result", at(ADVANCED, "c := a + b"), "c: Vector2");
    expect_definition("member of operator result", at(ADVANCED, "return c.|x"), at(ADVANCED, "x, y: float"));

    result := request(server, "textDocument/documentSymbol", document_params(ADVANCED));
    names := labels_of(json_array(result), "name");
    check("operator symbol", has(names, "operator +"), names);
    check("#if branches in symbols", count_of(names, "platform_name") == 2, names);

    expect_definition_in("definition of #import path", at(MAIN, "#import \"S|hapes\""), "Shapes/module.jai");
    expect_hover("overload by arity (array_add returns *T)", at(ADVANCED, "slot := array_add"), "slot: *Thing");

    result = position_request("textDocument/rename", at(ADVANCED, "value: int"), "\"newName\":\"amount\"");
    edited_lines: [..]int;
    edited_lines.allocator = temp;

    for json_array(json_get(result, "changes", path_to_uri(ADVANCED))) {
        array_add_if_unique(*edited_lines, json_int(json_get(it, "range", "start", "line")));
    }

    expected_lines := int.[
        line_of(ADVANCED, "value: int"), line_of(ADVANCED, "value += delta"), line_of(ADVANCED, ".{value = 1}"),
        line_of(ADVANCED, "ptr.value += 1"), line_of(ADVANCED, "p.value = 3"), line_of(ADVANCED, "x => x.value"),
    ];
    all_edited := true;

    for expected_lines {
        if !array_find(edited_lines, it) {
            all_edited = false;
        }
    }

    check("rename field through using/literals/lambda", all_edited, tprint("% vs %", edited_lines, expected_lines));

    expect_definition("nested for: inner it resolves through outer it.cells", at(ADVANCED, "total += it.|value"), at(ADVANCED, "value: int"));
    expect_hover("nested for: iterator it is the outer loop value", at(ADVANCED, "for |it.cells"), "it: Row");
    first_text := hover_text(at(ADVANCED, "numbers := int"));
    second_text := hover_text(at(ADVANCED, "numbers := int"));
    check("array literal type stable across requests", contains(first_text, "[3] int") && first_text == second_text, tprint("% / %", first_text, second_text));
    expect_definition("quick lambda argument type", at(ADVANCED, "x => x.|value"), at(ADVANCED, "value: int"));
    expect_definition("definition of #foreign library", at(ADVANCED, "#foreign s|ystem_c"), at(ADVANCED, "system_c :: #system_library"));
    references := references_at(at(ADVANCED, "system_c :: #system_library"));
    check("references of a foreign library", references.count == 2, references);
    expect_definition("enum member inferred from cast", at(ADVANCED, "cast(Tint) .|WARM"), at(ADVANCED, "WARM;"));
    expect_definition("enum member of overloaded procedure argument", at(ADVANCED, "apply(.|COLD, 2)"), at(ADVANCED, "COLD;"));

    // $T bound by the call shows the real type.
    expect_hover("hover call of polymorphic procedure", at(ADVANCED, "picked := pi|ck_gender"), "```jai\npick_gender :: (first: Gender, second: Gender) -> *Gender\n```");

    // first= without a value must not take the next statement as its value.
    UNBOUND :: "pick_gender :: (first: $T, second: T) -> *T";
    BOUND :: "pick_gender :: (first: Gender, second: Gender) -> *Gender";
    picked := Spot.{ADVANCED, "picked := pick_gender"};

    label = first_label(signature_help(picked, "empty := pick_gender(first=|);"));
    check("signature help of empty named argument", label == UNBOUND, label);
    text := hover_text(picked, "empty := pick_gen|der(first=);");
    check("hover call with empty named argument", contains(text, UNBOUND), text);
    text = hover_text(picked, "empty := pick_gender(fi|rst=);");
    check("hover empty named argument", !contains(text, "Gender"), text);

    ranked := 0;

    for completion_items(picked, "empty := pick_gender(first=|);") {
        if begins_with(json_string(json_get(it, "sortText")), "00") {
            ranked += 1;
        }
    }

    check("completion of empty named argument has no expected type", ranked == 0, tprint("%", ranked));

    label = first_label(signature_help(picked, "empty := pick_gender(first="));
    check("signature help of unfinished named argument", label == UNBOUND, label);
    text = hover_text(picked, "empty := pick_g|ender(first=");
    check("hover call with unfinished named argument", contains(text, UNBOUND), text);
    text = hover_text(picked, "empty := pick_gender(fi|rst=");
    check("hover unfinished named argument", !contains(text, "Gender"), text);

    expect_hover("hover named argument of polymorphic call", at(ADVANCED, "se|cond=.MALE"), "```jai\n(parameter) second: Gender\n```");
    expect_hover("hover named argument with $T of polymorphic call", at(ADVANCED, "fi|rst=gender"), "```jai\n(parameter) first: Gender\n```");
    text = hover_text(at(ADVANCED, "f|irst: $T, second: T"));
    check("hover parameter in declaration stays polymorphic", contains(text, "(parameter) first: $T") || contains(text, "(parameter) first: T"), text);
    expect_hover("hover polymorphic procedure declaration", at(ADVANCED, "pick_gender :: ("), "pick_gender :: (first: $T, second: T) -> *T");
    expect_hover("hover call with polymorphic struct", at(ADVANCED, "ta|ble_get(*lookup"), "table_get :: (table: *Table_Like(string, int), key: string) -> int, bool");
    expect_hover("hover call with type parameter", at(ADVANCED, "p := N|ew(Thing)"), "New :: ($T: Type, $initialize := true) -> *Thing");
    label = signature_label_at(at(ADVANCED, "second=|.MALE"));
    check("signature help of polymorphic call", label == BOUND, label);
    label = signature_label_at(at(ADVANCED, "table_get(*lookup, |\"key\")"));
    check("signature help with polymorphic struct", label == "table_get :: (table: *Table_Like(string, int), key: string) -> int, bool", label);
    label = first_label(signature_help(picked, "pick_gender("));
    check("signature help of unfinished call ignores the code below", label == UNBOUND, label);
    label = first_label(signature_help(picked, "pick_gender(gender, "));
    check("signature help of unfinished call binds written arguments", label == BOUND, label);

    labels := ranked_labels({ADVANCED, "apply(.CIRCLE)"}, "apply(.|);");
    check("unary dot completion offers all overloads", ranked_before(labels, "CIRCLE", "COLD"), labels);
    labels = ranked_labels({ADVANCED, "apply(.CIRCLE)"}, "apply(.|, 2);");
    check("unary dot completion prefers overload by arity", ranked_before(labels, "COLD", "CIRCLE"), labels);

    expect_hover("#add_context member hover", at(ADVANCED, "row := context.c|urrent_row"), "(context field) current_row: *Row");
    text = hover_text(at(ADVANCED, "row := co|ntext.current_row"));
    check("context hover shows the members", contains(text, "context: #Context;") && contains(text, "#Context :: struct {") && contains(text, "allocator: Allocator;") && contains(text, "print_style: Print_Style;"), text);
    check("context hover shows where #add_context is", contains(text, "current_row: *Row; // #add_context in src/advanced.jai:"), text);
    expect_definition("member of #add_context member", at(ADVANCED, "context.current_row.|cells"), at(ADVANCED, "cells: [..] Thing"));
    labels = completion_labels({ADVANCED, "return context.current_row"}, "context.");
    check("context completion includes #add_context", has_all(labels, "current_row", "allocator"), labels);
    check("context completion skips #add_context of other programs", !has(labels, "other_program_value"), labels);
    expect_hover("context hover skips #add_context of other programs", at(ADVANCED, "row := co|ntext.current_row"), "!other_program_value");
    expect_completion("context of other program has its own #add_context", {OTHER_PROGRAM, "value := context."}, "context.", "other_program_value", "allocator", "!current_row");
    expect_definition("definition of #add_context member of other program", at(OTHER_PROGRAM, "context.|other_program_value"), at(OTHER_PROGRAM, "#add_context other_program_value"));
    expect_completion("pointer completion without *void procedures", {ADVANCED, "return context.current_row"}, "row.", "cells", "!free", "!NSAddressOfSymbol");
}

// Struct literals without the dot, designator paths
test_literals :: () {
    open_document(server, LITERALS);

    NICKNAME := at(LITERALS, "nickname: string");
    TITLE := at(LITERALS, "title: string");
    AMOUNT := at(LITERALS, "amount: int");
    PX := at(LITERALS, "px, py: int");
    ITEMS := at(LITERALS, "items: [4]");
    LOCATION := at(LITERALS, "location: Literal_Point");

    expect_definition("dotless literal field", at(LITERALS, "nickname=\"Alex\""), NICKNAME);
    expect_definition("nested dotless literal field", at(LITERALS, "px=1"), PX);
    expect_definition("dotless literal assigned", at(LITERALS, "nickname=\"Changed\""), NICKNAME);
    expect_definition("dotless literal argument", at(LITERALS, "nickname=\"Guest\""), NICKNAME);
    expect_definition("dotless literal in ifx", at(LITERALS, "nickname=\"B\""), NICKNAME);
    expect_definition("dotless literal returned", at(LITERALS, "nickname=\"Returned\""), NICKNAME);
    expect_definition("dotless literal constant", at(LITERALS, "nickname=\"Origin\""), NICKNAME);

    expect_definition("designator subscript base", at(LITERALS, "items[0].title"), ITEMS);
    expect_definition("designator member after subscript", at(LITERALS, "items[0].|title"), TITLE);
    expect_definition("designator member path base", at(LITERALS, "location.px = 3"), LOCATION);
    expect_definition("designator member path", at(LITERALS, "location.|px = 3"), PX);
    expect_definition("designator in typed literal", at(LITERALS, "items[1].|amount"), AMOUNT);
    expect_definition("designator subscript is a local", at(LITERALS, "items[|index]"), at(LITERALS, "make_person :: (index"));

    expect_hover("hover designator member", at(LITERALS, "items[0].|title"), "title: string");
    expect_hover("hover designator base", at(LITERALS, "items[0].title"), "items: [4] Literal_Item");

    expect_hover("hover constant with typed literal as written", at(LITERALS, "TYPED_PERSON ::"), "```jai\nTYPED_PERSON :: Literal_Person.{nickname=\"Typed\", location=.{px=1, py=2}}\n```");
    expect_hover("hover constant with explicit type as written", at(LITERALS, "DOTTED_PERSON :"), "```jai\nDOTTED_PERSON : Literal_Person : .{nickname=\"Dotted\"}\n```");
    expect_hover("hover number constant shows its type", at(LITERALS, "PERSON_COUNT ::"), "```jai\nPERSON_COUNT : s64 : 4\n```");
    expect_hover("hover computed constant shows its type", at(LITERALS, "PERSON_SLOTS ::"), "```jai\nPERSON_SLOTS : s64 : PERSON_COUNT * 2\n```");
    expect_hover("hover string constant shows its type", at(LITERALS, "PERSON_TITLE ::"), "```jai\nPERSON_TITLE : string : \"Někdo\"\n```");
    expect_hover("hover float constant shows its type", at(LITERALS, "PERSON_SCALE ::"), "```jai\nPERSON_SCALE : float32 : 1.5\n```");
    expect_hover("hover #run constant keeps the directive", at(LITERALS, "PERSON_LIMIT ::"), ": #run person_limit()\n```");
    expect_hover("hover constant usage shows its type", at(LITERALS, "local_limit := |PERSON_COUNT"), "```jai\nPERSON_COUNT : s64 : 4\n```");
    expect_hover("hover variable from constant", at(LITERALS, "local_limit :="), "```jai\nlocal_limit: s64\n```");
    expect_hover("hover variable with explicit type and value as written", at(LITERALS, "global_person:"), "```jai\nglobal_person: Literal_Person = .{nickname=\"Global\"}\n```");
    expect_hover("hover variable with type only", at(LITERALS, "declared_person:"), "```jai\ndeclared_person: Literal_Person\n```");

    references := references_at(at(LITERALS, "title: string"));
    check("references include designators and array literal items", references.count == 3, references);

    edits, _, renamed := rename_edits(at(LITERALS, "amount: int"), "quantity");
    check("rename updates designators and array literal items", edits == 4, renamed);

    SPOT := Spot.{LITERALS, "return {nickname="};
    expect_completion("completion in dotless literal", SPOT, "p: Literal_Person = {nick", "nickname");
    expect_completion("completion after designator subscript", SPOT, "p: Literal_Person = {items[0].", "title", "amount");
    expect_completion("completion after designator member", SPOT, "p: Literal_Person = {location.", "px", "py");
    expect_completion("completion in nested dotless literal", SPOT, "p: Literal_Person = {location={p", "px", "py");
    expect_completion("completion after designator in typed literal", SPOT, "p := Literal_Person.{nickname=\"x\", items[2].", "title", "amount");
    expect_completion("completion of positional value in dotless literal", SPOT, "p: Literal_Person = {alex.", "nickname", "!px");
    expect_completion("completion in dotless argument designator", SPOT, "greet_person({location={p", "px", "py");

    tokens := semantic_tokens(LITERALS);
    designator_line := line_of(LITERALS, "items[0].title");
    check("semantic tokens of designators", find_token(tokens, "items", designator_line).type == "property" && find_token(tokens, "title", designator_line).type == "property");

    POINT_FIELDS :: "Literal_Point.{px: int, py: int}";
    result := signature_help(SPOT, "p := Literal_Point.{1, ");
    check("signature help of struct literal", first_label(result) == POINT_FIELDS && active_parameter(result) == 1, result);
    result = signature_help(SPOT, "p: Literal_Point = {py = ");
    check("signature help of dotless struct literal with field name", first_label(result) == POINT_FIELDS && active_parameter(result) == 1, result);
    result = signature_help(SPOT, "greet_person(.{nickname = \"x\", ");
    check("signature help of inferred struct literal argument", begins_with(first_label(result), "Literal_Person.{\n    nickname: string,\n    items: ") && active_parameter(result) == 1, result);
    result = signature_help(SPOT, "p := Literal_Person.{nickname = \"x\", location.px = ");
    check("signature help of struct literal designator", active_parameter(result) == 3, result);
    result = signature_help(SPOT, "p := Literal_Point.{px = person_limit(");
    check("signature help of call in struct literal", first_label(result) == "person_limit :: () -> int", result);
    result = signature_help(SPOT, "if index { ");
    check("no signature help in a block", signature_count(result) == 0, result);

    // Strings and array views take struct literals of their builtin fields, other arrays don't.
    result = signature_help(SPOT, "text: string = .{");
    check("signature help of string struct literal", first_label(result) == "string.{count: s64, data: *u8}" && active_parameter(result) == 0, result);
    result = signature_help(SPOT, "text: string = {count = 1, ");
    check("signature help of dotless string struct literal", first_label(result) == "string.{count: s64, data: *u8}" && active_parameter(result) == 1, result);
    result = signature_help(SPOT, "view: [] Literal_Point = .{0, ");
    check("signature help of array view struct literal", first_label(result) == "[] Literal_Point.{count: s64, data: *Literal_Point}" && active_parameter(result) == 1, result);
    result = signature_help(SPOT, "dynamic: [..] int = .{");
    check("no struct literal signature help of a resizable array", signature_count(result) == 0, result);
    labels := completion_labels(SPOT, "text: string = .{");
    check("completion of string struct literal fields", index_of(labels, "count") == 0 && index_of(labels, "data") == 1, labels);
    detail := label_detail(completion_item(SPOT, "view: [] Literal_Point = .{", "data"));
    check("completion of array view struct literal shows the element type", detail == ": *Literal_Point", detail);

    result = signature_help(IN_MAIN, "probe: Table_Like(string, int) = .{");
    check("struct literal signature help shows types of the instance", first_label(result) == "Table_Like(string, int).{keys: [..] string, values: [..] int, count: int}", result);
}

// Array literals without the dot: [1, 2], [x], [], but [N] T is a type.
test_array_literals :: () {
    open_document(server, LITERALS);

    TITLE := at(LITERALS, "title: string");
    AMOUNT := at(LITERALS, "amount: int");
    PX := at(LITERALS, "px, py: int");
    PY := at(LITERALS, "px, |py: int");

    expect_definition("dotless array literal item field", at(LITERALS, "title=\"First\""), TITLE);
    expect_definition("dotted struct literal in dotless array literal", at(LITERALS, "amount=3"), AMOUNT);
    expect_definition("dotless array literal in struct literal", at(LITERALS, "px=5"), PX);
    expect_definition("nested dotless array literal", at(LITERALS, "py=7"), PY);
    expect_definition("dotless array literal argument", at(LITERALS, "px=8"), PX);
    expect_definition("second item of dotless array literal argument", at(LITERALS, "py=9"), PY);
    expect_definition("dotless literal of fixed array", at(LITERALS, "px=11"), PX);
    expect_definition("dotless array literal returned", at(LITERALS, "py=12"), PY);
    expect_definition("single item of dotless array literal", at(LITERALS, "[|PERSON_COUNT]"), at(LITERALS, "PERSON_COUNT ::"));

    expect_hover("hover variable with dotless array literal", at(LITERALS, "numbers:"), "```jai\nnumbers: [] int = [1, 2]\n```");
    expect_hover("hover of item field in dotless array literal", at(LITERALS, "title=\"First\""), "title: string");

    SPOT := Spot.{LITERALS, "return [{py=12}];"};
    expect_completion("completion in dotless array literal item", SPOT, "points: [] Literal_Point = [{p", "px", "py");
    expect_completion("completion in second dotless array literal item", SPOT, "points: [] Literal_Point = [{px=1}, {p", "px", "py");
    expect_completion("completion in dotless array literal argument", SPOT, "place_points([{p", "px", "py");
    expect_completion("completion in dotless array literal of struct field", SPOT, "shelf: Literal_Shelf = {shelf_points=[{p", "px", "py");
    expect_completion("completion in struct literal of dotted array literal", SPOT, "points: [] Literal_Point = .[{p", "px", "py");

    result := signature_help(SPOT, "points: [] Literal_Point = [{px=1, ");
    check("signature help in dotless array literal item", first_label(result) == "Literal_Point.{px: int, py: int}" && active_parameter(result) == 1, result);
    result = signature_help(SPOT, "values: [] int = [1, ");
    check("no signature help in dotless array literal", signature_count(result) == 0, result);
}

test_poly_struct_arguments :: () {
    open_document(server, POLY_STRUCTS);

    ALIVE := at(POLY_STRUCTS, "alive: bool");

    expect_definition("definition of named struct argument", at(POLY_STRUCTS, "width=4"), at(POLY_STRUCTS, "struct (|width: int"));
    expect_definition("definition of second named struct argument", at(POLY_STRUCTS, "Cell=Poly_Cell);"), at(POLY_STRUCTS, "struct (width: int, |Cell: Type"));
    expect_definition("definition of named struct argument out of order", at(POLY_STRUCTS, "width=2"), at(POLY_STRUCTS, "struct (width"));

    expect_hover("hover named struct argument", at(POLY_STRUCTS, "width=4"), "width: int");

    expect_definition("members of instance with named arguments", at(POLY_STRUCTS, "named.cells[0].|alive"), ALIVE);
    expect_definition("members of instance with mixed arguments", at(POLY_STRUCTS, "mixed.cells[1].|alive"), ALIVE);
    expect_definition("members of instance with swapped named arguments", at(POLY_STRUCTS, "swapped.cells[1].|alive"), ALIVE);

    references := references_at(at(POLY_STRUCTS, "width: int"));
    check("references of struct parameter include named arguments", references.count == 4, references);

    SPOT := Spot.{POLY_STRUCTS, "named.cells[0].alive"};
    expect_completion("completion of struct named arguments", SPOT, "grid: Poly_Grid(", "width = ", "Cell = ");
    expect_completion("completion of second struct named argument", SPOT, "grid: Poly_Grid(width=3, C", "Cell = ");

    result := signature_help(SPOT, "grid: Poly_Grid(width=3, ");
    label := first_label(result);
    check("signature help of polymorphic struct", contains(label, "width: int") && contains(label, "Cell: Type"), result);
    check("signature help active struct parameter", json_int(json_get(result, "activeParameter")) == 1 || active_parameter(result) == 1, result);

    tokens := semantic_tokens(POLY_STRUCTS);
    named_line := line_of(POLY_STRUCTS, "width=4");
    check("semantic tokens of struct named arguments", find_token(tokens, "width", named_line).type == "parameter" && find_token(tokens, "Cell", named_line).type == "typeParameter");

    expect_definition("inferred enum in named struct argument", at(POLY_STRUCTS, "size=.|LARGE"), at(POLY_STRUCTS, "LARGE;"));
    expect_definition("inferred enum in positional struct argument", at(POLY_STRUCTS, "Poly_Sized(.|SMALL"), at(POLY_STRUCTS, "SMALL;"));
    expect_completion("completion of enum in named struct argument", {POLY_STRUCTS, "positional: Poly_Sized"}, "sized: Poly_Sized(size=.", "SMALL", "LARGE");

    edits, _, renamed := rename_edits(at(POLY_STRUCTS, "width: int"), "columns");
    check("rename struct parameter updates named arguments", edits == 4, renamed);

    expect_hover("hover named struct type argument", at(POLY_STRUCTS, "Cell=Poly_Cell);"), "Cell: Type", "!$");
}

test_builtin_types :: () {
    open_document(server, EXPECTED_TYPES);

    expect_hover("hover string shows the members", at(EXPECTED_TYPES, "label: |string"), "string :: struct", "count: s64", "data: *u8", "!__String");
    expect_definition_in("definition of string goes to __String", at(EXPECTED_TYPES, "label: |string"), "builtin.jai", "__String :: struct");

    target := location_target(json_items(position_request("textDocument/typeDefinition", at(EXPECTED_TYPES, "title := "))));
    check("type definition of a string variable goes to __String", contains(target_line_text(target), "__String :: struct"), target);

    expect_hover("hover Any shows the members", at(EXPECTED_TYPES, "value: |Any"), "Any :: struct", "value_pointer");
    expect_definition_in("definition of Any goes to __Any", at(EXPECTED_TYPES, "value: |Any"), "", "__Any :: struct");
    expect_definition_in("definition of other builtin types is unchanged", at(EXPECTED_TYPES, "size: |int"), "", "int :: s64");
}

test_restrictions :: () {
    open_document(server, RESTRICTIONS);

    expect_definition("member of $T/Type restriction", at(RESTRICTIONS, "return v.|x"), at(RESTRICTIONS, "Vector2 :: struct"));
    expect_definition("member of $T/interface restriction", at(RESTRICTIONS, "thing.|name"), at(RESTRICTIONS, "Named :: struct"));

    expect_completion("completion of $T/interface members", {RESTRICTIONS, "return thing;"}, "thing.", "name");
    expect_completion("method style with $T/Type restriction", {RESTRICTIONS, "scale(*v, 2);"}, "v.", "length", "scale");
    expect_completion("context doesn't offer procedures restricted to other types", {RESTRICTIONS, "scale(*v, 2);"}, "context.", "allocator", "!length", "!scale");
    expect_completion("struct doesn't offer procedures restricted to other types", {RESTRICTIONS, "scale(*v, 2);"}, "p.", "name", "!length", "!scale");
    expect_completion("context doesn't offer procedures restricted to type lists or interfaces", {RESTRICTIONS, "scale(*v, 2);"}, "context.", "!twice", "!show_text", "!tag");
    expect_completion("method style with a constant type list", {RESTRICTIONS, "scale(*v, 2);"}, "f.", "twice", "!show_text");
    expect_completion("method style with a type list", {RESTRICTIONS, "scale(*v, 2);"}, "s.", "show_text", "!twice");
    expect_completion("interface with only a constant", {RESTRICTIONS, "scale(*v, 2);"}, "box.", "tag");
    expect_completion("interface constant is required", {RESTRICTIONS, "scale(*v, 2);"}, "p.", "!tag");

    expect_hover("hover parameter shows the interface restriction", at(RESTRICTIONS, "greet :: (|thing"), "(parameter) thing: $T/interface Named");
    expect_hover("hover parameter shows the restriction", at(RESTRICTIONS, "length :: (|v"), "(parameter) v: $T/Vector2");
    expect_hover("hover type parameter shows the restriction", at(RESTRICTIONS, "-> |T {"), "$T/interface Named");
    expect_hover("call of $T/interface procedure returns the argument type", at(RESTRICTIONS, "greeted := greet"), "greeted: Person");

    expect_definition("overload with $T/Type restriction", at(RESTRICTIONS, "k1 := |kind"), at(RESTRICTIONS, "kind :: (x: $T/Vector2)"));
    expect_definition("overload with $T/interface restriction", at(RESTRICTIONS, "k2 := |kind"), at(RESTRICTIONS, "kind :: (x: $T/interface Named)"));
    expect_definition("interface with a different member type doesn't match", at(RESTRICTIONS, "k3 := |kind"), at(RESTRICTIONS, "kind :: (x: $T) ->"));
}

// `for` over a type with for_expansion: `it` is declared by a loop in the macro.
test_for_expansion :: () {
    open_document(server, FOR_EXPANSION);

    NAME := at(FOR_EXPANSION, "name: string");
    AGE := at(FOR_EXPANSION, "age: int");

    expect_hover("for over Bucket_Array: named value", at(FOR_EXPANSION, "item.name"), "item: Person");
    expect_hover("for * over Bucket_Array: named value is a pointer", at(FOR_EXPANSION, "item.name", 1), "item: *Person");
    expect_hover("for over Bucket_Array: it", at(FOR_EXPANSION, "it.age"), "it: Person");
    text := hover_text(at(FOR_EXPANSION, "it_index, item.name"));
    check("for over Bucket_Array: it_index", contains(text, "it_index: int") || contains(text, "it_index: s64"), text);

    expect_definition("definition of a member of the value", at(FOR_EXPANSION, "item.|name"), NAME);
    expect_definition("definition of a member of the pointer value", at(FOR_EXPANSION, "item.|name", 1), NAME);
    expect_definition("definition of a member of it", at(FOR_EXPANSION, "it.|age"), AGE);

    expect_completion("completion of it members", {FOR_EXPANSION, "log(\"Person %# is"}, "it.", "name", "age");

    // `for` keyword goes to the macro that expands the loop.
    expect_definition_in("definition of for over Bucket_Array", at(FOR_EXPANSION, "for item: items"), "Bucket_Array.jai", "for_expansion ::");
    expect_definition_in("definition of for * over Bucket_Array", at(FOR_EXPANSION, "for *item: items"), "Bucket_Array.jai", "for_expansion ::");
    expect_definition("definition of for with for_expansion in the program", at(FOR_EXPANSION, "for pair {"), at(FOR_EXPANSION, "for_expansion :: (pair: *Pair"));
    expect_definition("definition of for with a named expansion", at(FOR_EXPANSION, "for :backwards pair"), at(FOR_EXPANSION, "backwards :: (pair: *Pair"));
    expect_no_definition("definition of for over an array has no target", at(FOR_EXPANSION, "for numbers {"));

    expect_hover("hover of for names its for_expansion", at(FOR_EXPANSION, "for item: items"), "Loops over arrays", "Expanded by `for_expansion` for `Bucket_Array(Person, 20)`", "for_expansion :: (\n    array: *Bucket_Array(Person, 20),", ") #expand", "module `Bucket_Array`");
    expect_hover("hover of for shows the doc of its for_expansion", at(FOR_EXPANSION, "for pair {"), "Visits the first and then the second value.", "for_expansion.jai:");
    expect_hover("hover of for with a named expansion", at(FOR_EXPANSION, "for :backwards pair"), "Expanded by `backwards` for `Pair`", "backwards :: (pair: *Pair");
    expect_hover("hover of for over an array has only the keyword", at(FOR_EXPANSION, "for numbers {"), "Loops over arrays", "!Expanded by");

    // Bucket_Array has only operator *[], reading items[0] goes through it.
    expect_hover("subscript through operator *[] has the element type", at(FOR_EXPANSION, "first := items[0]"), "first: Person");
    expect_definition_in("definition of subscript goes to operator *[]", at(FOR_EXPANSION, "first := items|[0]"), "Bucket_Array.jai", "operator *[]");
    expect_hover("hover of subscript says it calls operator *[]", at(FOR_EXPANSION, "first := items|[0]"), "`[]` calls `operator *[]`", "-> *Person");
}

test_operators :: () {
    open_document(server, OPERATORS);

    expect_definition("definition of + goes to operator +", at(OPERATORS, "p |+ q"), at(OPERATORS, "|operator + :: (x: Complex_Number"));
    expect_definition("definition of #symmetric operator with swapped operands", at(OPERATORS, "2.0 |* p"), at(OPERATORS, "|operator * :: (x: Complex_Number"));
    expect_definition("definition of += without operator += goes to operator +", at(OPERATORS, "p |+= q"), at(OPERATORS, "|operator + :: (x: Complex_Number"));
    expect_definition("definition of != without operator != goes to operator ==", at(OPERATORS, "p |!= q"), at(OPERATORS, "|operator == ::"));
    expect_definition("definition of unary minus", at(OPERATORS, "-p;"), at(OPERATORS, "|operator - :: (x: Complex_Number)"));
    expect_definition("definition of subscript goes to operator []", at(OPERATORS, "grid|[0]"), at(OPERATORS, "|operator [] ::"));
    expect_definition("definition of the closing bracket of subscript", at(OPERATORS, "grid[0|]"), at(OPERATORS, "|operator [] ::"));
    expect_definition("definition of subscript assignment goes to operator []=", at(OPERATORS, "grid|[1] = 5"), at(OPERATORS, "|operator []= ::"));
    expect_definition("definition of operator declared in the procedure", at(OPERATORS, "Meters.{1} |+ Meters"), at(OPERATORS, "    |operator + :: (a: Meters"));

    expect_no_definition("definition of + on numbers has no target", at(OPERATORS, "1 |+ 2"));
    expect_definition_in("definition of operator from the Math module", at(OPERATORS, "v |* 2.0"), "/modules/Math/", "operator * :: (a: Vector3, k: float)");
    expect_definition_in("definition of operator picks the overload by both operands", at(OPERATORS, "m |* Vector4"), "/modules/Math/", "operator * :: (m: Matrix4, v: Vector4)");

    expect_hover("hover of + shows the overload", at(OPERATORS, "p |+ q"), "operator + :: (x: Complex_Number, y: Complex_Number) -> Complex_Number", "called for `Complex_Number + Complex_Number`", "Adds two complex numbers.", "operators.jai:9");
    expect_hover("hover of #symmetric operator", at(OPERATORS, "2.0 |* p"), "operator * :: (x: Complex_Number, k: float)", "operands swapped");
    expect_hover("hover of += says it calls operator +", at(OPERATORS, "p |+= q"), "`+=` calls `operator +`");
    expect_hover("hover of subscript assignment", at(OPERATORS, "grid|[1] = 5"), "operator []= :: (grid: *Grid, index: int, value: int)", "`Grid[s64] = s64`");
    text := hover_text(at(OPERATORS, "1 |+ 2"));
    check("hover of + on numbers is empty", text.count == 0, text);

    // Result type of an overloaded operator is the return type of the overload.
    expect_hover("type of number * struct", at(OPERATORS, "scaled :="), "scaled: Complex_Number");
    expect_hover("type of Matrix4 * Vector4", at(OPERATORS, "transformed :="), "transformed: Vector4");
    expect_hover("type of struct + struct", at(OPERATORS, "sum :="), "sum: Complex_Number");

    expect_definition_in("definition of operator through an alias of a named import", at(OPERATORS, "point |+ point"), "Local_Only/module.jai", "operator + :: (a: Local_Point");
    expect_hover("hover of operator through an alias of a named import", at(OPERATORS, "point |+ point"), "operator + :: (a: Local_Point, b: Local_Point) -> Local_Point");
    expect_hover("type of operator through an alias of a named import", at(OPERATORS, "aliased_sum :="), "aliased_sum: Local_Point");
    expect_definition_in("definition of the aliased operator goes to the module", at(OPERATORS, "Local.operator|+"), "Local_Only/module.jai", "operator + :: (a: Local_Point");

    expect_hover("type of a called operator", at(OPERATORS, "called_sum :="), "called_sum: Complex_Number");
    expect_hover("type of a called operator with other operands", at(OPERATORS, "called_scaled :="), "called_scaled: Complex_Number");
    expect_hover("type of a called operator of a named import", at(OPERATORS, "module_sum :="), "module_sum: Local_Point");
    expect_hover("hover of a called operator shows the overload", at(OPERATORS, "|operator+(p, p)"), "operator + :: (x: Complex_Number, y: Complex_Number) -> Complex_Number", "called for `Complex_Number + Complex_Number`");
    expect_definition("definition of a called operator", at(OPERATORS, "operator|*(p, 2.0)"), at(OPERATORS, "|operator * :: (x: Complex_Number"));
    expect_definition_in("definition of a called operator of a named import", at(OPERATORS, "Local.operator|+(spot"), "Local_Only/module.jai", "operator + :: (a: Local_Point");
    expect_definition("argument of a called operator takes the type of its parameter", at(OPERATORS, "operator+(p, .{|a = 3"), at(OPERATORS, "|a, b: float"));
    expect_hover("operator as a value is a procedure", at(OPERATORS, "add_points :="), "add_points: (a: Local_Point, b: Local_Point) -> Local_Point");
    expect_hover("call through a variable with an operator", at(OPERATORS, "added :="), "added: Local_Point");
    expect_definition_in("definition of an operator used as a value", at(OPERATORS, "add_points := Local.operator|+"), "Local_Only/module.jai", "operator + :: (a: Local_Point");

    expect_hover("hover of an operator used as a value", at(OPERATORS, "add_points := Local.|operator+"), "operator + :: (a: Local_Point, b: Local_Point) -> Local_Point", "module.jai");
    expect_hover("hover of the aliased operator", at(OPERATORS, "operator + :: Local.|operator+"), "operator + :: (a: Local_Point, b: Local_Point) -> Local_Point", "!overload");

    IN_OPERATOR_CALLS := Spot.{OPERATORS, "add_points := Local.operator+"};
    text = hover_text(IN_OPERATOR_CALLS, "many := |operator-;");
    check("hover of an operator with overloads shows their count", contains(text, "operator - ::") && contains(text, "overload"), text);

    help := signature_help(IN_OPERATOR_CALLS, "operator+(p, ");
    label := json_string(json_get(active_signature(help), "label"));
    check("signature help of a called operator", label == "operator + :: (x: Complex_Number, y: Complex_Number) -> Complex_Number" && active_parameter_text(help) == "y: Complex_Number", help);

    help = signature_help(IN_OPERATOR_CALLS, "Local.operator+(");
    check("signature help of a called operator of a named import", signature_count(help) == 1 && first_label(help) == "operator + :: (a: Local_Point, b: Local_Point) -> Local_Point", help);

    help = signature_help(IN_OPERATOR_CALLS, "operator[](Grid.{}, ");
    label = json_string(json_get(active_signature(help), "label"));
    check("signature help of a called operator with a longer name", label == "operator [] :: (grid: Grid, index: int) -> int" && active_parameter_text(help) == "index: int", help);

    expect_completion("named argument of a called operator", IN_OPERATOR_CALLS, "operator[](Grid.{}, ind", "index = ");
    expect_completion("members of the result of a called operator", IN_OPERATOR_CALLS, "operator+(p, p).", "a", "b");
    expect_completion("members of the result of a called operator of a named import", IN_OPERATOR_CALLS, "Local.operator+(spot, spot).", "x");

    edit := begin_edit({OPERATORS, "Complex_Number :: struct"}, "Named_Basic :: #import \"Basic\";\noperator - :: Named_Basic.operator-;");
    result := request(server, "textDocument/documentSymbol", document_params(OPERATORS));
    end_edit(edit);

    symbols := json_array(result);
    check("alias of an operator from a named import is one symbol", count_of(labels_of(symbols, "name"), "operator -") == 2, result);
    invalid := first_invalid_symbol(symbols);
    check("selection of every symbol is inside its range", invalid == null, invalid);
}

test_language_rules :: () {
    open_document(server, SYNTAX);

    expect_hover("uppercase float exponent", at(SYNTAX, "SYNTAX_SMALL ::"), "SYNTAX_SMALL : float32 : 7.5E-1");
    expect_hover("float literal with many digits is float64", at(SYNTAX, "SYNTAX_PRECISE ::"), "SYNTAX_PRECISE : float64");
    expect_hover("short float literal is float32", at(SYNTAX, "SYNTAX_SHORT ::"), "SYNTAX_SHORT : float32");
    expect_hover("0h with 8 digits is a float32", at(SYNTAX, "0|h3f800000"), "```jai\n1\n```");
    expect_hover("small float literal isn't shown as 0", at(SYNTAX, "1|.5E-11"), "```jai\n1.5e-11\n```");
    expect_hover("uppercase hex prefix", at(SYNTAX, "0|XFF"), "255 (decimal)");

    // Both would end up inside a procedure (not visible from syntax_before) when the parse goes wrong.
    expect_definition("ifx without else doesn't eat the semicolon of return", at(SYNTAX, "syntax_after_ifx()"), at(SYNTAX, "syntax_after_ifx :: "));
    expect_definition("here string ends at the terminator line only", at(SYNTAX, "SYNTAX_AFTER_TEXT;"), at(SYNTAX, "SYNTAX_AFTER_TEXT ::"));

    expect_definition("anonymous union in a procedure declares locals", at(SYNTAX, "as_bits >> 52"), at(SYNTAX, "as_bits: u64;"));
    expect_hover("member of anonymous union in a procedure is a local", at(SYNTAX, "as_float = x"), "as_float: float64", "!(field)");

    expect_hover("& binds tighter than ==", at(SYNTAX, "masked :="), "masked: bool");
    expect_hover("prefix cast binds tighter than ==", at(SYNTAX, "narrowed :="), "narrowed: bool");
    expect_hover("subscript of a member then +", at(SYNTAX, "summed :="), "summed: int");
    expect_hover("unary minus of a member then +", at(SYNTAX, "negated :="), "negated: int");
    expect_hover("minus after .* is an operator", at(SYNTAX, "dereferenced :="), "dereferenced: bool");
    expect_definition("operand after member subscript", at(SYNTAX, "values[index] + |index"), at(SYNTAX, "syntax_precedence ::"));

    expect_hover("literal takes the type of the other operand", at(SYNTAX, "small_plus_one :="), "small_plus_one: u8");
    expect_hover("untyped constant takes the type of the other operand", at(SYNTAX, "constant_first :="), "constant_first: s32");
    expect_hover("bigger of two typed numbers", at(SYNTAX, "mixed_sizes :="), "mixed_sizes: s64");
    expect_hover("float literal with float64", at(SYNTAX, "float_literal_scaled :="), "float_literal_scaled: float64");
    expect_hover("float literal with an integer is a float", at(SYNTAX, "float_literal_int :="), "float_literal_int: float32");
    expect_hover("shift has the type of the left side", at(SYNTAX, "shifted_literal :="), "shifted_literal: s64");
    expect_hover("range value has the type of the right end", at(SYNTAX, "range_value :="), "range_value: s32");
    expect_hover("untyped right end of a range is s64", at(SYNTAX, "untyped_end :="), "untyped_end: s64");

    expect_definition_in("using #import of an imported module is passed on", at(SYNTAX, "make_square(2)"), "Shapes/module.jai");
    expect_no_definition("plain #import of an imported module isn't passed on", at(SYNTAX, "Bit_Array;"));
    expect_definition_in("#import under #scope_file is visible in the whole program", at(SYNTAX, "intro_sort(values"), "IntroSort.jai");

    expect_no_definition("range has no it_index", at(SYNTAX, "it_index; }"));
    expect_no_definition("named return value isn't in the body", at(SYNTAX, "result; // Named"));
    expect_definition("named return value in return name = value", at(SYNTAX, "result = 0;"), at(SYNTAX, "syntax_scopes ::"));
    expect_hover("ifx takes the typed branch", at(SYNTAX, "picked :="), "picked: int");
    expect_hover("difference of pointers is s64", at(SYNTAX, "distance :="), "distance: s64");

    // Overloads picked by the cost of the conversions.
    expect_definition("literal picks its own type over a smaller one", at(SYNTAX, "ov_size(1)"), at(SYNTAX, "ov_size :: (x: s64)"));
    expect_definition("typed value doesn't narrow", at(SYNTAX, "ov_size(small)"), at(SYNTAX, "ov_size :: (x: s64)"));
    expect_definition("float literal picks float32", at(SYNTAX, "ov_float(1.5)"), at(SYNTAX, "ov_float :: (x: float32)"));
    expect_definition("8 digit float literal picks float64", at(SYNTAX, "ov_float(1.2345678)"), at(SYNTAX, "ov_float :: (x: float64)"));
    expect_definition("integer variable doesn't convert to float", at(SYNTAX, "ov_number(small)"), at(SYNTAX, "ov_number :: (x: int)"));
    expect_definition("implicit cast is cheaper than polymorphism", at(SYNTAX, "ov_poly(small)"), at(SYNTAX, "ov_poly :: (x: int)"));
    expect_definition("string goes to Any", at(SYNTAX, "ov_any(\"text\")"), at(SYNTAX, "ov_any :: (x: Any)"));
    expect_definition("fixed array goes to a view, not to [..]", at(SYNTAX, "ov_array(fixed)"), at(SYNTAX, "ov_array :: (x: [] int)"));
    expect_definition("no varargs is cheaper than an empty pack", at(SYNTAX, "ov_varargs(1)"), at(SYNTAX, "ov_varargs :: (x: int) {}"));
    expect_definition(".MEMBER picks the enum that has it", at(SYNTAX, "ov_enum(.BIG)"), at(SYNTAX, "ov_enum :: (s: Ov_Size)"));
    expect_definition("local procedure for its arguments", at(SYNTAX, "print(5)"), at(SYNTAX, "print :: (x: int)"));
    expect_hover("distinct type picks its overload", at(SYNTAX, "from_b_id :="), "from_b_id: Ov_Size");
    expect_hover("distinct field picks its overload", at(SYNTAX, "from_field :="), "from_field: Ov_Size");
    expect_hover("distinct s32 picks its overload", at(SYNTAX, "from_c_id :="), "from_c_id: bool");
    expect_hover("base type doesn't go to a distinct type", at(SYNTAX, "from_s32 :="), "from_s32: int");
    expect_hover("variable of a distinct type shows its name", at(SYNTAX, "b_id: Ov_B_Id"), "b_id: Ov_B_Id");
    expect_definition_in("local procedure doesn't hide the outer overloads", at(SYNTAX, "print(\"outer"), "Print.jai");

    label := json_string(json_get(active_signature(signature_help({SYNTAX, "ov_partial(\"a\", 1);"}, "ov_partial(\"a\", ")), "label"));
    check("signature help doesn't count arguments not written yet", contains(label, "s: string"), label);

    expect_hover("call of a subscript", at(SYNTAX, "called :="), "called: int");
    expect_hover("defaulted pointer parameter doesn't lose the overload", at(SYNTAX, "looked_up :="), "looked_up: *s32");
    expect_hover("array literal of a polymorphic struct", at(SYNTAX, "pairs :="), "pairs: [1] Syntax_Pair(");
    expect_hover("call of a parenthesized call", at(SYNTAX, "chained :="), "chained: int");
    expect_definition("quick lambda without arguments", at(SYNTAX, "five;"), at(SYNTAX, "five := syntax_apply"));
}

// A pointer to a struct or union passed to a parameter of that type dereferences automatically, one level.
test_auto_dereference :: () {
    open_document(server, AUTO_DEREFERENCE);

    Method :: struct {
        label: string;
        text: string;
        detail: string;
    }

    methods :: (typed: string) -> [..]Method {
        result: [..]Method;
        result.allocator = temp;

        for method_items({AUTO_DEREFERENCE, "print(\"% % %"}, typed) {
            array_add(*result, {json_string(json_get(it, "label")), json_string(json_get(it, "textEdit", "newText")), label_detail(it)});
        }

        return result;
    }

    find :: (methods: []Method, label: string) -> Method {
        for methods {
            if it.label == label {
                return it;
            }
        }

        return {};
    }

    labels :: (methods: []Method) -> [..]string {
        result: [..]string;
        result.allocator = temp;

        for methods {
            array_add(*result, it.label);
        }

        return result;
    }

    // Pointer before the dot is passed as it is.
    items := methods("thing_ptr.");
    names := labels(items);
    check("pointer: struct parameter", find(items, "by_value").text == "by_value(thing_ptr)", find(items, "by_value").text);
    check("pointer: pointer parameter", find(items, "by_pointer").text == "by_pointer(thing_ptr)", find(items, "by_pointer").text);
    check("pointer: more arguments", find(items, "with_more").text == "with_more(thing_ptr, $0)", find(items, "with_more").text);
    check("pointer: $T/Thing binds the struct", find(items, "restricted").text == "restricted(thing_ptr)" && ends_with(find(items, "restricted").detail, "-> Thing"), find(items, "restricted").detail);
    check("pointer: type list binds the struct", ends_with(find(items, "listed").detail, "-> Thing") && ends_with(find(items, "listed_both").detail, "-> Thing"), names);
    check("pointer: type list of pointers doesn't take it", !has(names, "listed_pointer"), names);
    check("pointer: free $T stays out", !has(names, "anything"), names);
    check("pointer: overload taking the pointer wins", contains(find(items, "over").detail, "*Thing") && contains(find(items, "reversed").detail, "*Thing"), tprint("% | %", find(items, "over").detail, find(items, "reversed").detail));

    rewrites_pointer := true;
    for items {
        if contains(it.text, "*thing_ptr") || contains(it.text, ".*") {
            rewrites_pointer = false;
        }
    }

    check("pointer: never takes the address or dereferences explicitly", rewrites_pointer, names);

    // Value before the dot, its address is taken for pointer parameters.
    items = methods("thing.");
    names = labels(items);
    check("value: struct parameter", find(items, "by_value").text == "by_value(thing)", find(items, "by_value").text);
    check("value: pointer parameter takes the address", find(items, "by_pointer").text == "by_pointer(*thing)", find(items, "by_pointer").text);
    check("value: overload taking the value wins", find(items, "over").text == "over(thing)" && find(items, "reversed").text == "reversed(thing)" && !contains(find(items, "over").detail, "*Thing") && !contains(find(items, "reversed").detail, "*Thing"), tprint("% | %", find(items, "over").detail, find(items, "reversed").detail));
    check("value: type list of pointers doesn't take it", !has(names, "listed_pointer"), names);

    items = methods("builder.");
    check("value: String_Builder takes the address", find(items, "print_to_builder").text == "print_to_builder(*builder, $0)" && find(items, "append").text == "append(*builder, $0)", tprint("% | %", find(items, "print_to_builder").text, find(items, "append").text));

    items = methods("person_ptr.");
    names = labels(items);
    check("pointer: interface binds the struct", find(items, "greet").text == "greet(person_ptr)" && ends_with(find(items, "greet").detail, "-> Person"), find(items, "greet").detail);
    check("pointer: other struct's procedures stay out", has(names, "listed") && !has(names, "restricted") && !has(names, "by_value"), names);

    items = methods("box_ptr.");
    check("pointer: polymorphic struct", find(items, "unbox").text == "unbox(box_ptr)" && ends_with(find(items, "unbox").detail, "-> int"), find(items, "unbox").detail);

    items = methods("pair_ptr.");
    check("pointer: polymorphic struct without arguments", find(items, "first_of").text == "first_of(pair_ptr)", find(items, "first_of").text);

    items = methods("shape_ptr.");
    check("pointer: union", find(items, "area").text == "area(shape_ptr)", find(items, "area").text);

    // Only one level, only structs and unions
    names = labels(methods("thing_ptr_ptr."));
    check("pointer to pointer doesn't dereference", !has(names, "by_value") && !has(names, "by_pointer") && !has(names, "restricted") && !has(names, "over"), names);
    names = labels(methods("number_ptr."));
    check("pointer to number doesn't dereference", !has(names, "count_of") && !has(names, "as_int"), names);
    names = labels(methods("text_ptr."));
    check("pointer to string doesn't dereference", !has(names, "text_of"), names);
    names = labels(methods("items_ptr."));
    check("pointer to array doesn't dereference", !has(names, "items_of"), names);

    // Calls with the pointer bind the struct like the compiler.
    expect_hover("call: struct parameter", at(AUTO_DEREFERENCE, "by_value_result :="), "by_value_result: int");
    expect_hover("call: $T/Thing", at(AUTO_DEREFERENCE, "restricted_result :="), "restricted_result: Thing");
    expect_hover("call: interface", at(AUTO_DEREFERENCE, "greeted :="), "greeted: Person");
    expect_hover("call: polymorphic struct", at(AUTO_DEREFERENCE, "unboxed :="), "unboxed: int");
    expect_hover("call: polymorphic struct without arguments", at(AUTO_DEREFERENCE, "first :="), "first: int");
    expect_hover("call: type list", at(AUTO_DEREFERENCE, "listed_result :="), "listed_result: Thing");
    expect_hover("call: type list with the pointer", at(AUTO_DEREFERENCE, "listed_both_result :="), "listed_both_result: Thing");
    expect_hover("call: free $T keeps the pointer", at(AUTO_DEREFERENCE, "anything_result :="), "anything_result: *Thing");

    expect_definition("call: overload taking the pointer wins", at(AUTO_DEREFERENCE, "over(thing_ptr)"), at(AUTO_DEREFERENCE, "over :: (thing: *Thing)"));
}

test_pointer_levels :: () {
    open_document(server, AUTO_DEREFERENCE);

    SPOT := Spot.{AUTO_DEREFERENCE, "print(\"% % %"};

    expect_completion("pointer has the members", SPOT, "thing_ptr.", "a", "*");
    expect_completion("pointer to pointer has only the dereference", SPOT, "thing_ptr_ptr.", "!a", "*");
    expect_completion("dereferenced pointer to pointer has the members", SPOT, "thing_ptr_ptr.*.", "a", "*");
    expect_completion("pointer to array has the members", SPOT, "items_ptr.", "count", "data", "*");
    expect_completion("pointer to pointer to array doesn't", SPOT, "items_ptr_ptr.", "!count", "!data", "*");
    expect_completion("pointer to string has the members", SPOT, "text_ptr.", "count", "data");
    expect_completion("pointer to pointer to string doesn't", SPOT, "text_ptr_ptr := *text_ptr; text_ptr_ptr.", "!count", "!data", "*");

    text := hover_text(SPOT, "value := thing_ptr.|a;");
    check("member through a pointer", contains(text, "a: int"), text);
    text = hover_text(SPOT, "value := thing_ptr_ptr.|a;");
    check("no member through a pointer to pointer", !contains(text, "a: int"), text);
    text = hover_text(SPOT, "|value := thing_ptr_ptr.*.a;");
    check("member after the dereference", contains(text, "value: int"), text);

    text = hover_text(SPOT, "{ using thing_ptr; value := |a; }");
    check("using of a pointer", contains(text, "a: int"), text);
    text = hover_text(SPOT, "{ using thing_ptr_ptr; value := |a; }");
    check("no using of a pointer to pointer", !contains(text, "a: int"), text);
    expect_completion("struct using a pointer", SPOT, "holder.", "a", "held");
    expect_completion("struct using a pointer to pointer", SPOT, "Far :: struct { using far: **Thing; } far_holder: Far; far_holder.", "!a", "far");

    text = hover_text(SPOT, "for bag { value := |it; }");
    check("for over a struct", contains(text, "it: Thing"), text);
    text = hover_text(SPOT, "for bag_ptr { value := |it; }");
    check("for over a pointer to a struct", contains(text, "it: Thing"), text);
    text = hover_text(SPOT, "for bag_ptr_ptr { value := |it; }");
    check("no for over a pointer to pointer", !contains(text, "Thing"), text);
    text = hover_text(SPOT, "for items { value := |it; }");
    check("for over an array", contains(text, "it: int"), text);
    text = hover_text(SPOT, "for items_ptr { value := |it; }");
    check("no for over a pointer to an array", !contains(text, "int"), text);
    text = hover_text(SPOT, "for text_ptr { value := |it; }");
    check("no for over a pointer to a string", !contains(text, "u8"), text);
    text = hover_text(SPOT, "for :each_number items { value := |it; }");
    check("named expansion over an array", contains(text, "it: int"), text);
    text = hover_text(SPOT, "for :each_number items_ptr { value := |it; }");
    check("named expansion over a pointer to an array", contains(text, "it: int"), text);
    text = hover_text(SPOT, "for :each_number items_ptr_ptr { value := |it; }");
    check("no named expansion over a pointer to pointer", !contains(text, "int"), text);

    labels := ranked_labels(SPOT, "for value: ");
    check("iterables first, pointers to arrays aren't", ranked_before(labels, "items", "items_ptr") && ranked_before(labels, "bag_ptr", "items_ptr") && ranked_before(labels, "bag_ptr", "bag_ptr_ptr"), labels);

    text = hover_text(SPOT, "|pointed := items_ptr[0];");
    check("subscript of a pointer to an array", contains(text, "pointed: [..] int"), text);
    text = hover_text(SPOT, "|pointed := number_ptr[0];");
    check("subscript of a pointer", contains(text, "pointed: s64"), text);
    text = hover_text(SPOT, "|pointed := thing_ptr_ptr[0];");
    check("subscript of a pointer to pointer", contains(text, "pointed: *Thing"), text);

    expect_completion("enum members after the dot", SPOT, "same := kind == .", "FIRST", "SECOND");
    expect_completion("no enum members for a pointer to enum", SPOT, "same := kind_ptr == .", "!FIRST", "!SECOND");
    expect_completion("fields of a struct literal", SPOT, "other: Thing = .{", "a");
    expect_completion("no fields for a pointer to struct", SPOT, "other: *Thing = .{", "!a");
}

// using,only(...) and using,except(...) of imports (also re-exported ones) and of struct members.
test_using_filters :: () {
    open_document(server, USING_FILTERS);

    SPOT := Spot.{USING_FILTERS, "x = 1;"};

    expect_found :: (spot: Spot, name: string, path_end: string) {
        target := definition_target(spot, name);
        check(tprint("using brings in %", name), target.found && ends_with(target.path, path_end), target);
    }

    expect_hidden :: (spot: Spot, name: string) {
        target := definition_target(spot, name);
        check(tprint("using doesn't bring in %", name), !target.found, target);
    }

    expect_found(SPOT, "make_square", "Shapes/module.jai");
    expect_hidden(SPOT, "square_area");
    expect_found(SPOT, "sqrt", "Math/module.jai");
    expect_hidden(SPOT, "sin");
    expect_found(SPOT, "y", "using_filters.jai");
    expect_hidden(SPOT, "z");

    expect_completion("completion hasn't the excepted name of a re-export", SPOT, "squ", "!square_area", "Square");
    expect_completion("completion has only the listed name", SPOT, "si", "!sin");
}

// Procedures of a module and of the module it re-exports with `using` are overloads, the module's own don't hide them.
test_reexported_overloads :: () {
    open_document(server, REEXPORTED_OVERLOADS);

    expect_hover("call picks the re-exported overload", at(REEXPORTED_OVERLOADS, "reexported_square :="), "reexported_square: Square");
    expect_hover("member of the module picks the re-exported overload", at(REEXPORTED_OVERLOADS, "member_square :="), "member_square: Square");
    expect_hover("call picks the module's own overload", at(REEXPORTED_OVERLOADS, "own_squares :="), "own_squares: [] float32");

    expect_definition_in("definition of the re-exported overload", at(REEXPORTED_OVERLOADS, "make_square(2.0)"), "Shapes/module.jai");

    SPOT := Spot.{REEXPORTED_OVERLOADS, "side := 2.0;"};

    description :: (item: *yyjson_val) -> string {
        return json_string(json_get(item, "labelDetails", "description"));
    }

    documentation :: (resolved: *yyjson_val) -> string {
        return json_string(json_get(resolved, "documentation", "value"));
    }

    resolved, item := resolved_completion_item(SPOT, "make_sq", "make_square");
    check("completion shows the count of other overloads", description(item) == "+1 overload, Wrapped", item);
    check("resolved completion shows the count of other overloads", begins_with(documentation(resolved), "*+1 overload*"), resolved);

    resolved, item = resolved_completion_item(SPOT, "square_a", "square_area");
    check("completion of a procedure without overloads has no count", description(item) == "Shapes" && !contains(documentation(resolved), "overload"), resolved);

    // No overload takes no arguments, the call goes to all of them.
    edit := begin_edit(SPOT, "make|_square();");
    locations := json_items(position_request("textDocument/definition", edit));
    end_edit(edit);

    check("definition of a call no overload fits goes to all of them", locations.count == 2, tprint("% locations", locations.count));
}

// #import in a procedure body: the module is loaded and its names are visible only in that block.
test_local_imports :: () {
    open_document(server, LOCAL_IMPORTS);

    expect_hover("call of a locally imported procedure", at(LOCAL_IMPORTS, "point :="), "point: Local_Point");
    expect_hover("operator of a locally imported module", at(LOCAL_IMPORTS, "sum :="), "sum: Local_Point");
    expect_definition_in("definition in a local import", at(LOCAL_IMPORTS, "local_point(1)"), "Local_Only/module.jai");

    IN_IMPORTING := Spot.{LOCAL_IMPORTS, "point.x = 2;"};
    IN_OTHER := Spot.{LOCAL_IMPORTS, "point := 1;"};

    target := definition_target(IN_IMPORTING, "sqrt");
    check("local using import brings in the listed name", target.found && ends_with(target.path, "Math/module.jai"), target);
    target = definition_target(IN_IMPORTING, "sin");
    check("local using import doesn't bring in other names", !target.found, target);
    target = definition_target(IN_OTHER, "local_point");
    check("local import isn't visible in other procedures", !target.found, target);

    expect_completion("completion has names of a local import", IN_IMPORTING, "local_p", "local_point");
    expect_completion("completion hasn't names of a local import in other procedures", IN_OTHER, "local_p", "!local_point");
}

// First-class scopes: #scope_* directives, #scope_bind, #insert,scope() and what they make visible.
test_scopes :: () {
    open_document(server, SCOPES);

    // caller.name is looked up at the call of the macro.
    expect_hover("scope parameter", at(SCOPES, "total := |caller.health"), "(parameter) caller: Scope");
    expect_hover("name in the scope of the caller", at(SCOPES, "total := caller.|health"), "health: s64");
    expect_definition("definition through the scope of the caller", at(SCOPES, "total := caller.|health"), at(SCOPES, "health := 10"));
    expect_hover("member of a variable of the caller", at(SCOPES, "caller.position.|x"), "x: int");
    expect_hover("type of a value read through a scope", at(SCOPES, "|total := caller.health"), "total: s64");
    expect_completion("completion of the scope of the caller", {SCOPES, "caller.health = total"}, "caller.", "health", "position", "!total", "!value");

    references := references_at(at(SCOPES, "health := 10"));
    check("references through a scope", references.count == 3, references);

    // A scope passed on by another macro, and the scope of the nearest caller.
    expect_hover("scope passed on to another macro", at(SCOPES, "first := c1.|value"), "value: string");
    expect_definition("definition through a passed scope", at(SCOPES, "first := c1.|value"), at(SCOPES, "value := \"text\""));
    expect_hover("scope of the nearest caller", at(SCOPES, "second := c2.|value"), "value: s64");
    expect_hover("explicit scope parameter", at(SCOPES, "first := |c1.value"), "(parameter) c1: Scope");

    // Code sees the names bound into the scope it's inserted into.
    expect_hover("name bound into the scope of the code", at(SCOPES, "shown := |square"), "square: float");
    expect_definition("definition of a bound name", at(SCOPES, "shown := |square"), at(SCOPES, "square := index"));
    expect_hover("bound loop variable", at(SCOPES, "\\n\", |index, shown"), "index: ");
    expect_definition("definition of a bound loop variable", at(SCOPES, "\\n\", |index, shown"), at(SCOPES, "for index: 0..count-1"));
    expect_hover("code keeps the names around it", at(SCOPES, "index, shown, |name"), "name: string");
    expect_completion("completion in code offers the bound names", {SCOPES, "shown := square"}, "x := ", "index", "square", "name", "!secret", "!iterator");
    expect_hover("code in a constant passed by its name", at(SCOPES, "stored :: #code print(\"%\\n\", |index"), "index: ");
    expect_hover("code passed on to another macro", at(SCOPES, "Forward(#code print(\"%\\n\", |square"), "square: float");

    references = references_at(at(SCOPES, "square := index"));
    check("references of a bound name include the code", references.count == 4, references);

    // #insert,scope() puts the code into the macro, a plain #insert leaves it where it is.
    expect_definition("code inserted into the scope of the macro", at(SCOPES, "Unhygienic(#code print(\"%\\n\", |inside"), at(SCOPES, "inside := 41"));
    expect_definition("plain insert keeps the scope of the code", at(SCOPES, "Plain(#code print(\"%\\n\", |outside"), at(SCOPES, "outside := 1"));

    {
        edit := begin_edit({SCOPES, "outside := 1;"}, "Unhygienic(#code print(\"%\\n\", name));");
        defer end_edit(edit);

        hidden := edit.cursor;
        hidden.character -= 5;
        check("code inserted into the macro doesn't see its own surroundings", !definition_target(hidden).found, definition_target(hidden));
    }

    {
        edit := begin_edit({SCOPES, "outside := 1;"}, "Plain(#code print(\"%\\n\", unseen));");
        defer end_edit(edit);

        hidden := edit.cursor;
        hidden.character -= 5;
        check("plain insert doesn't show the variables of the macro", !definition_target(hidden).found, definition_target(hidden));
    }

    // for_expansion binds `it`, it_index and more names into the scope of the iterators.
    expect_hover("it of a for_expansion with #scope_bind", at(SCOPES, "|it.x, it_index, lap"), "it: Vec");
    expect_hover("it_index of a for_expansion with #scope_bind", at(SCOPES, "it.x, |it_index, lap"), "it_index: ");
    expect_hover("for * takes the pointer branch", at(SCOPES, "|point.y = order"), "point: *Vec");
    expect_hover("renamed index", at(SCOPES, "point.y = |order"), "order: ");
    expect_hover("more names bound by the for_expansion", at(SCOPES, "it.x, it_index, |lap"), "lap: ");
    expect_definition("definition of a name bound by the for_expansion", at(SCOPES, "point.y = order + |lap"), at(SCOPES, "lap := slot_index"));
    expect_completion("completion in the loop offers the bound names", {SCOPES, "point.y = order"}, "x := ", "lap", "point", "order", "!unbound", "!slot");

    {
        edit := begin_edit({SCOPES, "point.y = order"}, "x := unbound;");
        defer end_edit(edit);

        hidden := edit.cursor;
        hidden.character -= 3;
        check("loop body doesn't see what the for_expansion didn't bind", !definition_target(hidden).found, definition_target(hidden));
    }

    // defer,scope(s), push_context,defer_pop(s) and return,invoker
    expect_hover("scope of a defer", at(SCOPES, "defer,scope(|caller)"), "(parameter) caller: Scope");
    expect_hover("deferred statement stays in the macro", at(SCOPES, "print(\"%\\n\", |message)"), "message: string");
    expect_hover("scope of push_context,defer_pop", at(SCOPES, "defer_pop(|caller)"), "(parameter) caller: Scope");
    expect_definition("return,invoker has the return types of the invoker", at(SCOPES, "return,invoker false, .{|x = 3"), at(SCOPES, "x, y: int;"));

    // The directives
    expect_hover("#scope_current", at(SCOPES, "|current :: #scope_current"), "current : Scope : #scope_current");
    expect_hover("name through #scope_current", at(SCOPES, "|seen := current.local"), "seen: s64");
    expect_definition("definition through #scope_current", at(SCOPES, "seen := current.|local"), at(SCOPES, "local := 3"));
    expect_hover("name through #scope_ident", at(SCOPES, "|again := where.seen"), "again: s64");
    expect_definition("definition through #scope_arguments", at(SCOPES, "type_of(arguments.|first)"), at(SCOPES, "first: int, second"));
    expect_definition("definition through #scope_returns", at(SCOPES, "type_of(returns.|sum)"), at(SCOPES, "sum: string"));
    expect_hover("name bound into a made scope", at(SCOPES, "|through := made.bound"), "through: float");
    expect_hover("parent of a made scope", at(SCOPES, "|above := made.local"), "above: s64");
    expect_hover("#scope_parent() is the scope above", at(SCOPES, "|from_outer := outer.local"), "from_outer: s64");
    expect_completion("completion of a made scope", {SCOPES, "above := made.local"}, "made.", "bound", "local");
    expect_hover("hover of a made scope shows what it holds", at(SCOPES, "|made :: #scope_make(current)"), "made : Scope : #scope_make(current)", "Holds `bound`.");
    expect_hover("hover of a made scope filled by the callers", at(SCOPES, "prepared_copy := |shared.prepared"), "Holds `prepared`, `ran`.");
    expect_hover("hover of for names what the for_expansion binds", at(SCOPES, "for * point, order: ring"), "Expanded by `for_expansion` for `Ring(Vec)`", "The body also sees `lap`.");
    expect_completion("completion in #scope_bind offers the variables", {SCOPES, "through := made.bound"}, "#scope_bind(made)(", "bound", "local");
    expect_completion("completion of a scope argument", {SCOPES, "through := made.bound"}, "other :: #scope_make(", "current", "made");
    expect_completion("completion of the scope of a defer", {SCOPES, "defer,scope(caller) print"}, "defer,scope(", "caller", "message");
    expect_completion("completion of scope directives", {SCOPES, "through := made.bound"}, "other :: #scope_", "scope_current", "scope_make", "scope_parent", "scope_bind", "scope_caller");
    expect_hover("hover of a scope directive", at(SCOPES, "current :: #scope_|current"), "#scope_current", "scope");
    expect_hover("hover of #scope_bind", at(SCOPES, "#scope_|bind(made)"), "#scope_bind");

    // Declarations of an inserted block are declared in the scope it's inserted into.
    expect_hover("declaration inserted into the scope of the caller", at(SCOPES, "|after := declared"), "after: s64");
    expect_definition("definition of a declaration inserted by a macro", at(SCOPES, "after := |declared"), at(SCOPES, "declared := before"));
    expect_definition("code of a macro inserted at the caller sees the caller", at(SCOPES, "declared := |before"), at(SCOPES, "before := 1"));
    expect_hover("declaration of the given code is declared at the caller", at(SCOPES, "|taken := given"), "taken: string");
    expect_hover("code sees what was inserted into its scope before it", at(SCOPES, "|ran := prepared"), "ran: float");
    expect_definition("definition in code inserted into the same scope", at(SCOPES, "ran := |prepared"), at(SCOPES, "prepared := 2.5"));
    expect_hover("made scope holds the declarations inserted into it", at(SCOPES, "|prepared_copy := shared.prepared"), "prepared_copy: float");

    {
        edit := begin_edit({SCOPES, "Declare();"}, "early := declared;");
        defer end_edit(edit);

        hidden := edit.cursor;
        hidden.character -= 3;
        check("declaration of a macro isn't visible before its call", !definition_target(hidden).found, definition_target(hidden));
    }

    // A macro of a module reads the caller in another file.
    open_document(server, SCOPED_MODULE);
    expect_definition("scope of a caller in another file", at(SCOPED_MODULE, "caller.|counter"), at(SCOPES, "counter := 0"));
    expect_hover("name bound by a macro of a module", at(SCOPES, "counter += |pass"), "pass: ");

    references = references_at(at(SCOPES, "counter := 0"));
    in_module := false;

    for references {
        if it.path == SCOPED_MODULE {
            in_module = true;
        }
    }

    check("references of a local include macros that read it through a scope", references.count == 3 && in_module, references);

    tokens := semantic_tokens(SCOPES);
    scope_type := find_token(tokens, "Scope", line_of(SCOPES, "Beta :: (c1: Scope"));
    check("semantic token of Scope", scope_type.type == "type" && has(scope_type.modifiers, "defaultLibrary"), scope_type.type);

    // Scope is not a reserved name, a declaration of the program hides it.
    open_document(server, OWN_SCOPE);
    expect_hover("declared Scope hides the builtin one", at(OWN_SCOPE, "|own_depth := own_scope.depth"), "own_depth: int");
    expect_definition("definition of a declared Scope", at(OWN_SCOPE, "own_scope: |Scope"), at(OWN_SCOPE, "Scope :: struct"));

    tokens = semantic_tokens(OWN_SCOPE);
    check("semantic token of a declared Scope", find_token(tokens, "Scope", line_of(OWN_SCOPE, "own_scope: Scope")).type == "struct", find_token(tokens, "Scope", line_of(OWN_SCOPE, "own_scope: Scope")).type);
}

test_using_scopes :: () {
    open_document(server, SCOPE_USING);

    expect_hover("name of a used scope", at(SCOPE_USING, "|first := bound"), "first: s64");
    expect_definition("definition of a name of a used scope", at(SCOPE_USING, "first := |bound"), at(SCOPE_USING, "bound := 7"));
    expect_completion("completion after using a scope", {SCOPE_USING, "first := bound"}, "x := ", "bound", "start", "!unbound", "!scope");
    expect_hover("hover of a used macro names what it brings", at(SCOPE_USING, "using |Bind();", 1), "Bind :: () -> Scope #expand", "Brings `bound` into the scope.");

    {
        edit := begin_edit({SCOPE_USING, "start := 0;"}, "early := bound;");
        defer end_edit(edit);

        hidden := edit.cursor;
        hidden.character -= 3;
        check("names of a scope aren't visible before its using", !definition_target(hidden).found, definition_target(hidden));
    }

    {
        edit := begin_edit({SCOPE_USING, "first := bound;"}, "other := unbound;");
        defer end_edit(edit);

        hidden := edit.cursor;
        hidden.character -= 3;
        check("using a scope brings only the bound names", !definition_target(hidden).found, definition_target(hidden));
    }

    expect_hover("using inside the returned scope is passed on", at(SCOPE_USING, "|second := bound"), "second: s64");
    expect_hover("local of a returned #scope_current", at(SCOPE_USING, "|third := extra"), "third: string");
    expect_hover("local declared after #scope_current", at(SCOPE_USING, "|fourth := late"), "fourth: float");
    expect_completion("completion of a returned #scope_current", {SCOPE_USING, "fourth := late"}, "x := ", "bound", "extra", "late", "!skipped", "!unbound");
    expect_hover("scope returned by another macro", at(SCOPE_USING, "|forwarded := bound"), "forwarded: s64");

    expect_hover("bound name of a polymorphic macro", at(SCOPE_USING, "length := |held.count"), "held: string");
    expect_hover("member of a bound name of a polymorphic macro", at(SCOPE_USING, "|length := held.count"), "length: s64");
    expect_hover("local of a polymorphic macro", at(SCOPE_USING, "|copied := kept"), "copied: float");

    expect_hover("name through a constant scope", at(SCOPE_USING, "|through := stored.bound"), "through: s64");
    expect_hover("using of a constant scope", at(SCOPE_USING, "|again := bound"), "again: s64");
    expect_hover("hover of a returned scope shows what it holds", at(SCOPE_USING, "|stored :: Bind()"), "stored : Scope : Bind()", "Holds `bound`.");
    expect_completion("completion of a returned scope", {SCOPE_USING, "through := stored.bound"}, "stored.", "bound", "!unbound");

    expect_hover("using,only of a scope", at(SCOPE_USING, "|filtered := extra"), "filtered: string");
    expect_completion("completion after using,only of a scope", {SCOPE_USING, "filtered := extra"}, "x := ", "extra", "!late", "!bound");

    expect_hover("dereference looks into the parents of a scope", at(SCOPE_USING, "|deep := made.outer"), "deep: s64");
    expect_hover("using takes the names of the scope itself", at(SCOPE_USING, "|nearest := inner"), "nearest: s64");
    expect_completion("using doesn't take the parents of a scope", {SCOPE_USING, "nearest := inner"}, "x := ", "inner", "deep", "!outer");

    expect_hover("type returned as a constant", at(SCOPE_USING, "shape.|label"), "label: string");
    expect_hover("value returned as a constant", at(SCOPE_USING, "|five :: Five()"), "five : s64 : Five()");

    expect_definition("using of the scope of the caller", at(SCOPE_USING, "seen := |near"), at(SCOPE_USING, "near := 2"));
    expect_definition("using on a scope parameter", at(SCOPE_USING, "taken := |near"), at(SCOPE_USING, "near := 2"));
    expect_completion("using of the caller takes only its block", {SCOPE_USING, "seen := near"}, "x := ", "near", "!far");

    open_document(server, SCOPED_MODULE);
    expect_hover("name bound by a macro of a module into a used scope", at(SCOPE_USING, "|state.count += 1"), "state: *Scoped_State");
    expect_definition("member of a name of a used scope", at(SCOPE_USING, "state.|count += 1"), at(SCOPED_MODULE, "count: int"));

    references := references_at(at(SCOPED_MODULE, "state := *scoped_state"));
    in_caller := false;

    for references {
        if it.path == SCOPE_USING {
            in_caller = true;
        }
    }

    check("references of a bound name include the files that use the scope", in_caller, references);

    references = references_at(at(SCOPE_USING, "bound := 7"));
    check("references of a name of a used scope", references.count == 7, references);

    references = references_at(at(SCOPE_USING, "extra := \"text\""));
    check("references of a local of a returned scope", references.count == 4, references);
}

test_layout :: () {
    open_document(server, LAYOUT);

    expect_hover("size of a struct is rounded to its alignment", at(LAYOUT, "Layout_Padded :: struct"), "**Size:** 24 bytes  \n**Alignment:** 8 bytes");
    expect_hover("offset of a field", at(LAYOUT, "second: s64"), "**Offset:** 8 bytes  \n**Size:** 8 bytes  \n**Alignment:** 8 bytes", "!Padding");
    expect_hover("padding after a field", at(LAYOUT, "first: u8"), "**Offset:** 0 bytes  \n**Size:** 1 byte  \n**Alignment:** 1 byte  \n**Padding after:** 7 bytes");
    expect_hover("padding at the end of a struct", at(LAYOUT, "third: u8"), "**Offset:** 16 bytes  \n**Size:** 1 byte  \n**Alignment:** 1 byte  \n**Padding after:** 7 bytes");
    expect_hover("#align moves the field", at(LAYOUT, "wide: u8 #align"), "**Offset:** 16 bytes  \n**Size:** 1 byte  \n**Alignment:** 16 bytes");
    expect_hover("#align aligns the struct", at(LAYOUT, "Layout_Aligned :: struct"), "**Size:** 32 bytes  \n**Alignment:** 16 bytes");

    expect_hover("#no_padding struct isn't rounded to its alignment", at(LAYOUT, "Layout_Packed :: struct"), "**Size:** 10 bytes  \n**Alignment:** 4 bytes");
    expect_hover("last member of a #no_padding struct", at(LAYOUT, "kind: u16;"), "**Offset:** 8 bytes  \n**Size:** 2 bytes  \n**Alignment:** 2 bytes", "!Padding");

    expect_hover("size of a struct of every kind of member", at(LAYOUT, "Layout_Mixed :: struct"), "**Size:** 144 bytes  \n**Alignment:** 8 bytes");
    expect_hover("size of a resizable array", at(LAYOUT, "list: [..] u8"), "**Offset:** 32 bytes  \n**Size:** 40 bytes  \n**Alignment:** 8 bytes");
    expect_hover("size of a fixed array", at(LAYOUT, "fixed: [3] u16"), "**Offset:** 72 bytes  \n**Size:** 6 bytes  \n**Alignment:** 2 bytes  \n**Padding after:** 2 bytes");
    expect_hover("size of a procedure member", at(LAYOUT, "callback: (x: int)"), "**Offset:** 88 bytes  \n**Size:** 8 bytes  \n**Alignment:** 8 bytes");
    expect_hover("size of an inferred float member", at(LAYOUT, "ratio := 1.5"), "**Offset:** 128 bytes  \n**Size:** 4 bytes  \n**Alignment:** 4 bytes");
    expect_hover("offset of a compound member", at(LAYOUT, "a, |b: s16"), "**Offset:** 136 bytes  \n**Size:** 2 bytes  \n**Alignment:** 2 bytes");
    expect_hover("size of a builtin type", at(LAYOUT, "text: |string;"), "**Size:** 16 bytes  \n**Alignment:** 8 bytes");

    expect_hover("size of an enum is the size of its type", at(LAYOUT, "Layout_Kind :: enum u8"), "**Size:** 1 byte  \n**Alignment:** 1 byte");
    expect_hover("enum without a type is 8 bytes", at(LAYOUT, "Layout_Big_Enum :: enum"), "**Size:** 8 bytes  \n**Alignment:** 8 bytes");
    expect_hover("size of enum_flags", at(LAYOUT, "Layout_Bits :: enum_flags"), "**Size:** 2 bytes  \n**Alignment:** 2 bytes");
    expect_hover("value of an enum member computed from another", at(LAYOUT, "THIRD :: SECOND"), "**Value:** 12 (0xc)");
    expect_hover("implicit value after a computed one", at(LAYOUT, "FOURTH;"), "FOURTH :: 13");
    expect_hover("implicit value of a flag", at(LAYOUT, "EXECUTE;"), "EXECUTE :: 0x4");

    expect_hover("size of a union", at(LAYOUT, "Layout_Union :: union"), "**Size:** 16 bytes  \n**Alignment:** 8 bytes");
    expect_hover("members of a union are at the start", at(LAYOUT, "number: s64"), "**Offset:** 0 bytes  \n**Size:** 8 bytes  \n**Alignment:** 8 bytes", "!Padding");

    expect_hover("tagged union shows its tag", at(LAYOUT, "Layout_Value :: union"), "Layout_Value :: union kind: Layout_Kind {", "**Size:** 24 bytes  \n**Alignment:** 8 bytes");
    expect_hover("tag of a tagged union is its first member", at(LAYOUT, "union |kind: Layout_Kind"), "(field) kind: Layout_Kind", "**Offset:** 0 bytes  \n**Size:** 1 byte  \n**Alignment:** 1 byte");
    expect_hover("member of a tagged union is packed after the tag", at(LAYOUT, "vector: [3] u8"), "**Offset:** 1 byte  \n**Size:** 3 bytes  \n**Alignment:** 1 byte");
    expect_hover("aligned member of a tagged union", at(LAYOUT, "scalar: float64"), "**Offset:** 8 bytes  \n**Size:** 8 bytes  \n**Alignment:** 8 bytes");
    expect_hover("member bound to a tag value", at(LAYOUT, ",, |ripe: bool"), "(field) ripe: bool", "**Offset:** 1 byte  \n**Size:** 1 byte  \n**Alignment:** 1 byte");
    expect_hover("aligned member bound to a tag value", at(LAYOUT, ",, |name: string"), "**Offset:** 8 bytes  \n**Size:** 16 bytes  \n**Alignment:** 8 bytes");
    expect_hover("size of a tagged union with bindings", at(LAYOUT, "Layout_Fruit :: union"), "union fruit: Layout_Kind", "**Size:** 24 bytes  \n**Alignment:** 8 bytes");
    expect_definition("tag is a member of the union", at(LAYOUT, "value.|kind = .TEXT"), at(LAYOUT, "union |kind: Layout_Kind"));
    expect_hover("tag through a value", at(LAYOUT, "value.|kind = .TEXT"), "(field) kind: Layout_Kind", "**Offset:** 0 bytes");
    expect_completion("tag is completed as a member", {LAYOUT, "value.kind = .TEXT;"}, "value.", "kind", "scalar", "text");

    expect_hover("member of an anonymous union is in the struct around", at(LAYOUT, "whole: s32"), "**Offset:** 4 bytes  \n**Size:** 4 bytes  \n**Alignment:** 4 bytes");
    expect_hover("member of an anonymous struct is in the struct around", at(LAYOUT, "inner_small: u8"), "**Offset:** 24 bytes  \n**Size:** 1 byte  \n**Alignment:** 1 byte  \n**Padding after:** 7 bytes");
    expect_hover("member after anonymous ones", at(LAYOUT, "tail: u8"), "**Offset:** 32 bytes  \n**Size:** 1 byte");
    expect_hover("size of a struct with anonymous members", at(LAYOUT, "Layout_Nested :: struct"), "**Size:** 40 bytes  \n**Alignment:** 8 bytes");

    expect_hover("#overlay member lies over its target", at(LAYOUT, "(y) |yz: [2] float"), "(field) yz: [2] float", "**Offset:** 4 bytes  \n**Size:** 8 bytes  \n**Alignment:** 4 bytes  \n**Overlay:** takes no space of its own");
    expect_hover("#overlay member takes no space", at(LAYOUT, "Layout_Overlaid :: struct"), "**Size:** 16 bytes  \n**Alignment:** 4 bytes");
    expect_hover("member after an #overlay", at(LAYOUT, "visible: bool"), "**Offset:** 12 bytes  \n**Size:** 1 byte  \n**Alignment:** 1 byte  \n**Padding after:** 3 bytes");

    expect_hover("value of a computed constant", at(LAYOUT, "LAYOUT_BYTES ::"), "**Value:** 32 (0x20)");
    expect_hover("value of a shifted constant", at(LAYOUT, "LAYOUT_SHIFTED ::"), "**Value:** 4096 (0x1000)");
    expect_hover("a literal doesn't repeat its value", at(LAYOUT, "LAYOUT_COUNT :: 4"), "!**Value:**");

    expect_hover("array counts are computed", at(LAYOUT, "Layout_Counted :: struct"), "**Size:** 80 bytes  \n**Alignment:** 8 bytes");
    expect_hover("count from size_of", at(LAYOUT, "padded: [size_of"), "**Offset:** 18 bytes  \n**Size:** 24 bytes  \n**Alignment:** 1 byte");
    expect_hover("count from an enum member", at(LAYOUT, "kinds: [Layout_Big_Enum"), "**Offset:** 42 bytes  \n**Size:** 6 bytes  \n**Alignment:** 1 byte");
    expect_hover("member of the taken #if branch", at(LAYOUT, "        |name: string;"), "**Offset:** 48 bytes  \n**Size:** 16 bytes  \n**Alignment:** 8 bytes");
    expect_hover("member of the other #if branch has no offset", at(LAYOUT, "id: u8;"), "!**Offset:**");
    #if OS == .WINDOWS {
        expect_hover("member under this OS", at(LAYOUT, "on_windows: *void;"), "**Offset:** 64 bytes  \n**Size:** 8 bytes  \n**Alignment:** 8 bytes");
        expect_hover("member under another OS has no offset", at(LAYOUT, "elsewhere: *void;"), "!**Offset:**");
    } else {
        expect_hover("member under this OS", at(LAYOUT, "elsewhere: *void;"), "**Offset:** 64 bytes  \n**Size:** 8 bytes  \n**Alignment:** 8 bytes");
        expect_hover("member under another OS has no offset", at(LAYOUT, "on_windows: *void;"), "!**Offset:**");
    }

    expect_hover("member after #if", at(LAYOUT, "done: bool"), "**Offset:** 72 bytes  \n**Size:** 1 byte");
    expect_hover("#if on a constant that names OS", at(LAYOUT, "Layout_Targeted :: struct"), "**Size:** 16 bytes  \n**Alignment:** 8 bytes");
    expect_hover("#if with && and || on constants", at(LAYOUT, "Layout_Combined :: struct"), "**Size:** 24 bytes  \n**Alignment:** 8 bytes");
    expect_hover("member after && and ||", at(LAYOUT, "tag: u8;"), "**Offset:** 16 bytes  \n**Size:** 1 byte");
    expect_hover("member under a false || has no offset", at(LAYOUT, "second_label: string;"), "!**Offset:**");

    expect_hover("polymorphic struct has no size", at(LAYOUT, "Layout_Ring :: struct"), "!**Size:**");
    expect_hover("member of a polymorphic struct has no offset", at(LAYOUT, "head: u8;", 1), "(field) head: u8", "!**Offset:**");
    expect_hover("instance of a polymorphic struct has a size", at(LAYOUT, "ring: |Layout_Ring(u16, 3);"), "**Size:** 10 bytes  \n**Alignment:** 2 bytes");
    expect_hover("alias of an instance has its size", at(LAYOUT, "Layout_Alias ::"), "**Size:** 10 bytes  \n**Alignment:** 2 bytes");
    expect_hover("member through an instance", at(LAYOUT, "ring.|data[0]"), "(field) data: [3] u16", "**Offset:** 0 bytes  \n**Size:** 6 bytes  \n**Alignment:** 2 bytes");
    expect_hover("member after a default parameter", at(LAYOUT, "ring.|head = 2"), "**Offset:** 8 bytes  \n**Size:** 1 byte  \n**Alignment:** 1 byte  \n**Padding after:** 1 byte");
    expect_hover("member that is an instance", at(LAYOUT, "ring: Layout_Ring(s64"), "**Offset:** 0 bytes  \n**Size:** 40 bytes  \n**Alignment:** 8 bytes");
    expect_hover("member of a distinct type", at(LAYOUT, "handle: Layout_Handle"), "**Offset:** 40 bytes  \n**Size:** 4 bytes  \n**Alignment:** 4 bytes  \n**Padding after:** 4 bytes");
    expect_hover("member inferred from an array literal", at(LAYOUT, "literal := int"), "**Offset:** 48 bytes  \n**Size:** 24 bytes  \n**Alignment:** 8 bytes");
    expect_hover("size of a distinct type", at(LAYOUT, "Layout_Handle ::"), "**Size:** 4 bytes  \n**Alignment:** 4 bytes");

    expect_hover("#if on a module parameter nobody sets", at(LAYOUT, "Layout_With_Table :: struct"), "**Size:** 64 bytes  \n**Alignment:** 8 bytes");
    expect_hover("member after a Table", at(LAYOUT, "after: u8;"), "**Offset:** 56 bytes  \n**Size:** 1 byte  \n**Alignment:** 1 byte  \n**Padding after:** 7 bytes");

    expect_hover("struct with #insert has no size", at(LAYOUT, "Layout_Generated :: struct"), "!**Size:**");
    expect_hover("member before #insert has an offset", at(LAYOUT, "before: s64"), "**Offset:** 0 bytes  \n**Size:** 8 bytes  \n**Alignment:** 8 bytes");
    expect_hover("member after #insert has no offset", at(LAYOUT, "after: u8", 1), "(field) after: u8", "!**Offset:**");
    expect_hover("struct with #if on its parameter has no size", at(LAYOUT, "Layout_By_Parameter :: struct"), "!**Size:**");
    expect_hover("struct with a #run count has no size", at(LAYOUT, "Layout_Run_Count :: struct"), "!**Size:**");
    expect_hover("member before a #run count has an offset", at(LAYOUT, "ok: u8"), "**Offset:** 0 bytes  \n**Size:** 1 byte");

    expect_hover("type from the taken #if branch", at(LAYOUT, "Layout_Uses_Chosen :: struct"), "**Size:** 8 bytes  \n**Alignment:** 8 bytes");
    expect_hover("type from an #if we can't decide has no size", at(LAYOUT, "Layout_Uses_Either :: struct"), "!**Size:**");
    expect_hover("member of a type we can't decide has no offset", at(LAYOUT, "either: Layout_Either"), "!**Offset:**");

    expect_hover("size_of shows its result", at(LAYOUT, "bytes := |size_of(Layout_Padded)"), "**Value:** 24 bytes");
    expect_hover("size_of an array type", at(LAYOUT, "array_bytes := |size_of"), "**Value:** 96 bytes");
    expect_hover("size_of what we don't know shows nothing", at(LAYOUT, "unknown_bytes := |size_of"), "size_of :: (T: Type)", "!**Value:**");
    expect_hover("a variable has no size", at(LAYOUT, "value: Layout_Value;"), "value: Layout_Value", "!**Size:**");

    expect_definition("a constant goes to the overload it fits", at(LAYOUT, "layout_small(LAYOUT_COUNT)"), at(LAYOUT, "layout_small :: (value: u8)"));
    expect_definition("a constant too big for u8 goes to the next overload", at(LAYOUT, "layout_small(LAYOUT_SHIFTED)"), at(LAYOUT, "layout_small :: (value: u16)"));

    change_settings("{\"hover_layout\": false}");
    expect_hover("layout can be turned off", at(LAYOUT, "Layout_Padded :: struct"), "Layout_Padded :: struct", "!**Size:**");
    change_settings("{\"hoverLayout\": true}");
    expect_hover("layout can be turned on again", at(LAYOUT, "Layout_Padded :: struct"), "**Size:** 24 bytes  \n**Alignment:** 8 bytes");
}

/* Code that refers to itself */

// Neither the layout of a type that contains itself nor a macro that expands itself may take forever.
test_recursive_code :: () {
    workspace := temporary_workspace("recursive_code");
    path := write_file(workspace, "main.jai", #string JAI
Tree :: union (T: Type) {
    left: Tree(T);
    right: Tree(T);
}

repeat :: (count: int, body: Code) #expand {
    if count > 0 {
        repeat(count - 1, body);
        repeat(count - 2, body);
        repeat(count - 3, body);
        #insert body;
    }
}

leave :: (count: int) #expand {
    leave(count - 1);
    leave(count - 2);
    leave(count - 3);
    leave(count - 4);
    `return result = 1;
}

Bag :: struct {
    things: [4] int;
}

for_expansion :: (bag: *Bag, body: Code, flags: For_Flags) #expand {
    for `it, `it_index: bag {
        #insert body;
    }
}

declare :: (count: int, caller := #scope_caller) #expand {
    #insert,scope(caller) #code {
        declared := 1;
        declare(count - 1);
    }
}

main :: () {
    tree: Tree(int);
    outer := 1;

    repeat(3, #code {
        inner := outer;
    });

    bag: Bag;
    for bag {
        thing := it;
    }

    declare(1);
}
JAI);

    if !start_server(workspace, WITHOUT_COMPILER) {
        return;
    }

    open_document(server, path);

    expect_hover("union that contains itself", at(path, "|tree: Tree(int)"), "tree: Tree(int)", "!size");
    expect_hover("code passed to a recursive macro", at(path, "inner := |outer"), "outer: s64");
    hover_text(at(path, "`return |result"));
    check("return from a macro that only calls itself", is_alive(server) && hover_text(at(path, "|main ::")).count > 0);

    hover_text(at(path, "for `|it"));
    completion_items_at(at(path, "it_index: bag|"));
    check("for_expansion that iterates its own type", is_alive(server) && hover_text(at(path, "|main ::")).count > 0);

    labels := labels_of(completion_items_at(at(path, "|declare(count - 1)")));
    check("macro that inserts its own call into the caller", has(labels, "declared"), labels);
}

/* Overloads and inferred types */

test_inferred_types :: () {
    workspace := temporary_workspace("inferred_types");
    path := write_file(workspace, "main.jai", #string JAI
Level :: enum { QUIET; LOUD; }
#add_context my_level: Level;

Base :: struct { id: int; }
Derived :: struct { using #as base: Base; }
Switched :: struct {
    #if true {
        #as base: Base;
    }
}

take_base :: (number: *string) -> string { return ""; }
take_base :: (base: *Base) -> u8 { return 1; }

Holder :: struct (T: Type) { value: T; }
of_holder :: (holder: Holder(int)) -> u8 { return 1; }
of_holder :: (holder: Holder(string)) -> string { return ""; }

of_array :: (values: *[3] int) -> u8 { return 1; }
of_array :: (values: *[4] int) -> string { return ""; }

Callback :: #type (number: int) -> int;
Other_Callback :: #type Callback;
with_callback :: (number: int, text: string) -> string { return ""; }
with_callback :: (number: int, callback: Callback) -> u8 { return 1; }
with_any_callback :: (number: int, text: string) -> string { return ""; }
with_any_callback :: (number: int, callback: $F) -> u8 { return 1; }

Pair :: struct (A: Type, B: Type) { a: A; b: B; }
of_pair :: (pair: Pair(int, $B)) -> u8 { return 1; }
of_pair :: (pair: Pair(string, $B)) -> B { b: B; return b; }

count_of :: (values: [$N] $T) -> [N] T { result: [N] T; return result; }

Worker :: struct (T: Type) { run: (item: T) -> T; }

show_level :: () {}

main :: () {
    derived: Derived;
    from_using_as := take_base(*derived);
    switched: Switched;
    from_if_as := take_base(*switched);

    texts: Holder(string);
    from_holder := of_holder(texts);

    four: [4] int;
    from_array := of_array(*four);
    counted := count_of(four);

    double :: (x: int) -> int { return x * 2; }
    from_lambda := with_callback(1, x => x + 1);
    from_procedure := with_any_callback(1, double);

    pair: Pair(string, float);
    from_pair := of_pair(pair);

    small: u8 = 3;
    one, two := 1, 2;
    sum := one + small;
    letter := #char "a";

    worker: Worker(string);
    ran := worker.run("x");

    first_callback: Callback;
    second_callback: Other_Callback;
    show_level(,, my_level = .LOUD);
}
JAI);

    if !start_server(workspace, WITHOUT_COMPILER) {
        return;
    }

    open_document(server, path);

    expect_hover("overload through using #as", at(path, "|from_using_as"), "from_using_as: u8");
    expect_hover("overload through #as inside #if", at(path, "|from_if_as"), "from_if_as: u8");
    expect_hover("overload by struct argument", at(path, "|from_holder"), "from_holder: string");
    expect_hover("overload by array count", at(path, "|from_array"), "from_array: string");
    expect_hover("overload that takes a lambda", at(path, "|from_lambda"), "from_lambda: u8");
    expect_hover("overload that takes any procedure", at(path, "|from_procedure"), "from_procedure: u8");
    expect_hover("overload by a part of struct arguments", at(path, "|from_pair"), "from_pair: float");
    expect_hover("array count from an argument", at(path, "|counted"), "counted: [4] int");
    expect_hover("variable without a type is not a literal", at(path, "|sum :="), "sum: s64");
    expect_hover("#char", at(path, "|letter"), "letter: s64");
    expect_hover("procedure in a polymorphic struct", at(path, "|ran :="), "ran: string");
    expect_definition("value of a context change", at(path, "my_level = .|LOUD"), at(path, "QUIET; |LOUD"));

    hover_text(at(path, "|second_callback"));
    expect_hover("#type of #type doesn't rename the first one", at(path, "|first_callback"), "first_callback: Callback");
}

test_procedure_signatures :: () {
    workspace := temporary_workspace("procedure_signatures");
    path := write_file(workspace, "main.jai", #string JAI
nothing :: () {}
empty :: () -> void {}
number :: () -> int { return 1; }
nested :: () -> (() -> void) { return empty; }

exact :: (p: () -> void) -> string { return ""; }
exact :: (p: ()) -> u8 { return 1; }

pointer :: (p: *() -> void) -> string { return ""; }
pointer :: (p: *()) -> u8 { return 1; }

generic :: (p: () -> $R) -> string { return ""; }
generic :: (p: $T) -> u8 { return 1; }

deep :: (p: () -> (())) -> u8 { return 1; }
deep :: (p: () -> (() -> void)) -> string { return ""; }

overloaded :: (value: int) -> int { return 1; }
overloaded :: (value: string) -> string { return ""; }
takes_overloaded :: (value: int, p: (string) -> string) -> string { return ""; }
takes_overloaded :: (value: string, p: (string) -> string) -> u8 { return 1; }

result_of :: (p: () -> $R) -> R { result: R; return result; }
twice :: (value: $T) -> T { return value; }
takes_int :: (p: (int) -> string) -> string { return ""; }
takes_int :: (p: (int) -> int) -> u8 { return 1; }

of_string :: (value: string) -> int { return 1; }
by_type :: (p: (int) -> int) -> u8 { return 1; }
by_type :: (p: (string) -> int) -> string { return ""; }

with_default :: (a: int, b := 1) {}
commented :: (a: int, // first
    /* second */ b: int) {}
by_count :: (p: (int)) -> u8 { return 1; }
by_count :: (p: (int, int)) -> string { return ""; }

many :: (values: ..int) {}
by_varargs :: (p: (string)) -> u8 { return 1; }
by_varargs :: (p: ([] int)) -> string { return ""; }

used :: (using vector: Vector) {}
by_using :: (p: (int)) -> u8 { return 1; }
by_using :: (p: (Vector)) -> string { return ""; }

pair :: (a: int, b: bool) -> int { return 1; }
second_of :: (p: (int, k: $K) -> int) -> K { k: K; return k; }
element_of :: (p: (values: [] $T)) -> T { value: T; return value; }

First :: #type () -> (First, First);
Second :: #type () -> (Second, Second);
recursive :: (p: First) -> u8 { return 1; }

Vector :: struct { x: int; }
operator + :: (a: Vector, b: Vector) {}

main :: () {
    from_nothing := exact(nothing);
    from_empty := exact(empty);
    from_literal := exact(() {});
    from_void_literal := exact(() -> void {});

    plain: ();
    with_void: () -> void;
    from_plain_pointer := pointer(*plain);
    from_void_pointer := pointer(*with_void);

    from_generic := generic(nothing);
    from_generic_literal := generic(() {});
    from_nested := deep(nested);
    from_overloaded := takes_overloaded("", overloaded);
    from_result := result_of(number);

    from_string := by_type(of_string);
    from_string_literal := by_type((value: string) -> int { return 1; });
    from_default := by_count(with_default);
    from_commented := by_count(commented);
    from_varargs := by_varargs(many);
    from_using := by_using(used);
    from_second := second_of(pair);
    from_element := element_of(many);

    second: Second;
    from_recursive := recursive(second);

    a, b: Vector;
    summed := a + b;
    called := nothing();
    one, too_many := number();
}
JAI);

    if !start_server(workspace, WITHOUT_COMPILER) {
        return;
    }

    open_document(server, path);

    expect_hover("procedure that returns nothing", at(path, "|from_nothing"), "from_nothing: u8");
    expect_hover("procedure that returns void", at(path, "|from_empty"), "from_empty: string");
    expect_hover("literal that returns nothing", at(path, "|from_literal"), "from_literal: u8");
    expect_hover("literal that returns void", at(path, "|from_void_literal"), "from_void_literal: string");
    expect_hover("pointer to a procedure that returns nothing", at(path, "|from_plain_pointer"), "from_plain_pointer: u8");
    expect_hover("pointer to a procedure that returns void", at(path, "|from_void_pointer"), "from_void_pointer: string");
    expect_hover("-> $R needs a return value", at(path, "|from_generic :="), "from_generic: u8");
    expect_hover("-> $R needs a return value of a literal", at(path, "|from_generic_literal"), "from_generic_literal: u8");
    expect_hover("procedure that returns a procedure", at(path, "|from_nested"), "from_nested: string");
    expect_hover("overloaded procedure as an argument", at(path, "|from_overloaded"), "from_overloaded: u8");
    expect_definition("overloaded procedure doesn't reject the overload", at(path, "|takes_overloaded(\"\""), at(path, "|takes_overloaded :: (value: string"));
    expect_hover("-> $R is bound from the argument", at(path, "|from_result"), "from_result: int");
    expect_hover("procedure by the type of its parameter", at(path, "|from_string :="), "from_string: string");
    expect_hover("literal by the type of its parameter", at(path, "|from_string_literal"), "from_string_literal: string");
    expect_hover("parameter with a default counts", at(path, "|from_default"), "from_default: string");
    expect_hover("comments between parameters don't count", at(path, "|from_commented"), "from_commented: string");
    expect_hover("varargs parameter is a view", at(path, "|from_varargs"), "from_varargs: string");
    expect_hover("using parameter", at(path, "|from_using"), "from_using: string");
    expect_hover("$K after a parameter without a name", at(path, "|from_second"), "from_second: bool");
    expect_hover("[] $T is bound from varargs", at(path, "|from_element"), "from_element: int");
    expect_hover("procedure types that return themselves", at(path, "|from_recursive"), "from_recursive: u8");
    expect_hover("operator that returns nothing", at(path, "|summed"), "summed: void");
    expect_hover("call that returns nothing", at(path, "|called"), "called: void");
    expect_hover("more names than return values", at(path, "|too_many"), "too_many", "!void");
}

// Every constant uses the previous one twice, without a cache it never ends.
test_constant_chain :: () {
    workspace := temporary_workspace("constant_chain");

    builder: String_Builder;
    append(*builder, "Chain :: struct (T: Type) {\n    LINK_0 :: size_of(T);\n");
    for 1..40 {
        print_to_builder(*builder, "    LINK_% :: LINK_% + LINK_%;\n", it, it - 1, it - 1);
    }
    append(*builder, "    values: [LINK_40] T;\n}\n\nmain :: () {\n    chain: Chain(int);\n    last := chain.LINK_40;\n}\n");

    path := write_file(workspace, "main.jai", builder_to_string(*builder,, temp));

    if !start_server(workspace, WITHOUT_COMPILER) {
        return;
    }

    open_document(server, path);

    hover_text(at(path, "|chain: Chain"));
    hover_text(at(path, "|last :="));
    check("long chain of constants", is_alive(server) && hover_text(at(path, "|main ::")).count > 0);
}

test_enum_chain :: () {
    workspace := temporary_workspace("enum_chain");

    builder: String_Builder;
    append(*builder, "Chain :: enum {\n    LINK_0 :: 1;\n");
    for 1..100 {
        print_to_builder(*builder, "    LINK_% :: LINK_% + LINK_% - LINK_% + 1;\n", it, it - 1, it - 1, it - 1);
    }
    append(*builder, "    AFTER_CHAIN;\n}\n\n");

    append(*builder, #string JAI
Forward :: enum {
    EARLY :: LATE * 2;
    MIDDLE;
    COPY :: MIDDLE + 1;
    LATE :: 10;
}

Cycle :: enum {
    LEFT  :: RIGHT + RIGHT;
    RIGHT :: LEFT + LEFT;
    AFTER_CYCLE;
    KNOWN :: 7;
    AFTER_KNOWN;
}

Flags :: enum_flags {
    ONE;
    TWO;
    BOTH :: ONE | TWO;
    AFTER_BOTH;
    EIGHT :: 8;
    SIXTEEN;
}

main :: () {}
JAI);

    path := write_file(workspace, "main.jai", builder_to_string(*builder,, temp));

    if !start_server(workspace, WITHOUT_COMPILER) {
        return;
    }

    open_document(server, path);

    expect_hover("long chain of enum members", at(path, "LINK_100 ::"), "**Value:** 101 (0x65)");
    expect_hover("implicit value after a long chain", at(path, "AFTER_CHAIN;"), "AFTER_CHAIN :: 102");
    expect_hover("value from a later member", at(path, "EARLY ::"), "**Value:** 20 (0x14)");
    expect_hover("implicit value after a member that needs a later one", at(path, "MIDDLE;"), "MIDDLE :: 21");
    expect_hover("value from an implicit member", at(path, "COPY ::"), "**Value:** 22 (0x16)");
    expect_hover("members in a cycle have no value", at(path, "LEFT  ::"), "LEFT", "!**Value:**");
    expect_hover("implicit value after a cycle isn't known", at(path, "AFTER_CYCLE;"), "AFTER_CYCLE", "!AFTER_CYCLE ::");
    expect_hover("implicit value after a known one", at(path, "AFTER_KNOWN;"), "AFTER_KNOWN :: 8");
    expect_hover("flags combined", at(path, "BOTH ::"), "BOTH :: ONE | TWO", "**Value:** 3");
    expect_hover("flag after a combined one isn't known", at(path, "AFTER_BOTH;"), "AFTER_BOTH", "!AFTER_BOTH ::");
    expect_hover("flag after a single one", at(path, "SIXTEEN;"), "SIXTEEN :: 0x10");
}

// A name declared in more branches of an #if means the one in the compiled branch.
test_compiled_branches :: () {
    workspace := temporary_workspace("compiled_branches");

    module := write_file(workspace, "modules/Pick/module.jai", #string JAI
#module_parameters (api := Api.SECOND, target: int = xx OS, Handle: Type = void) {
    Api :: enum { FIRST; SECOND; }
}

TARGET : type_of(OS) : xx target;

#if api == .FIRST {
    By_Api :: struct { small: u8; }
} else {
    By_Api :: struct { large: s64; }
}

#if api == {
    case .FIRST;  By_Case :: struct { small: u8; }
    case .SECOND; By_Case :: struct { large: s64; }
    case;         By_Case :: struct { middle: u16; }
}

#if Handle == int {
    By_Type :: struct { small: u8; }
} else #if Handle == void {
    By_Type :: struct { large: s64; }
}

Callback :: #type (value: int);
Other_Callback :: #type (value: string);

#if Callback == Other_Callback {
    By_Procedure :: struct { small: u8; }
} else {
    By_Procedure :: struct { large: s64; }
}

By_Parameter :: struct (T: Type) {
    #if T == int {
        value: s64;
    }

    after: u8;
}

#if TARGET == .PS5 {
    #load "console.jai";
} else {
    #load "desktop.jai";
}
JAI);
    write_file(workspace, "modules/Pick/console.jai", "By_Target :: struct { small: u8; }\n");
    desktop := write_file(workspace, "modules/Pick/desktop.jai", "By_Target :: struct { large: s64; }\n");

    path := write_file(workspace, "main.jai", #string JAI
Pick :: #import "Pick";

Shadowed :: struct { large: s64; }

decide :: () -> bool { return false; }

main :: () {
    by_api: Pick.By_Api;
    by_target: Pick.By_Target;
    by_target.large = 1;
    by_case: Pick.By_Case;
    by_type: Pick.By_Type;
    by_procedure: Pick.By_Procedure;
    by_parameter: Pick.By_Parameter(int);

    #if #run decide() {
        Shadowed :: struct { small: u8; }
    }

    Holder :: struct { shadowed: Shadowed; }
}
JAI);

    if !start_server(workspace, WITHOUT_COMPILER) {
        return;
    }

    open_document(server, path);
    open_document(server, module);

    expect_hover("type of a module parameter from the block of #module_parameters", at(module, "Api.|SECOND"), "Api.SECOND :: 1");
    expect_hover("type chosen by an enum parameter of a module", at(path, "Pick.|By_Api"), "large: s64", "**Size:** 8 bytes");
    expect_hover("type chosen by a case", at(path, "Pick.|By_Case"), "large: s64", "**Size:** 8 bytes");
    expect_hover("type chosen by a type parameter of a module", at(path, "Pick.|By_Type"), "large: s64", "**Size:** 8 bytes");
    expect_hover("types of procedures aren't compared", at(path, "Pick.|By_Procedure"), "!**Size:**");
    expect_hover("type parameter of a struct isn't decided", at(module, "after: u8;"), "(field) after: u8", "!**Offset:**");
    expect_hover("instance with an #if on its type parameter has no size", at(path, "Pick.|By_Parameter"), "!**Size:**");
    expect_hover("type chosen by a cast OS", at(path, "Pick.|By_Target"), "large: s64", "**Size:** 8 bytes");
    expect_definition("definition is in the loaded file", at(path, "Pick.|By_Target"), at(desktop, "By_Target ::"));
    expect_hover("member of the compiled declaration", at(path, "by_target.|large"), "(field) large: s64");
    expect_hover("name under an #if we can't decide hides the outer one", at(path, "shadowed: |Shadowed"), "!**Size:**");
}

// The type of the literal needs the overload and the overload needs the literal.
test_literal_in_overload :: () {
    workspace := temporary_workspace("literal_in_overload");
    path := write_file(workspace, "main.jai", #string JAI
Form :: struct { typed: bool; body: bool; }

append :: (list: *[..] $T, item: T) {}
append :: (list: *[..] $T, items: ..T) {}

main :: () {
    forms: [..] Form;
    append(*forms, {typed=true});
    append(*forms, {typed=true}, {body=true});
}
JAI);

    if !start_server(workspace, WITHOUT_COMPILER) {
        return;
    }

    open_document(server, path);
    request(server, "textDocument/semanticTokens/full", document_params(path));

    expect_hover("field of a literal in an overloaded call", at(path, "{|typed=true});"), "(field) typed: bool");
    expect_hover("field of a literal in varargs of an overloaded call", at(path, "{|body=true}"), "(field) body: bool");
}

/* Parser */

test_parser :: () {
    workspace := temporary_workspace("parser");
    path := write_file(workspace, "main.jai", #string JAI
Pair :: struct { x: int; y: string; }

Holder :: struct {
    callback: #type (name: string, count: int) -> bool;
}

third :: (a: int, b: string, c: float) -> float { return c; }
number :: (value: int) -> int { return value; }

pick :: (a: int) -> u8 { return 1; }
pick :: (a: int, b: string) -> string { return b; }

main :: () {
    one, literal := 1, Pair.{2, "text"};
    two, array := 1, int.[1, 2, 3];
    three, called := 1, third(1, "text", 2.0);
    four, nested := 1, third(number(1), "text", int.[1, 2][0]);
    five, compared := 1, 2 == 3;

    inlined := pick(inline number(1), "text");
    is_zero := 5 - #char "0" == 0;
    after_all := "text";
}

unfinished :: () {
    six, open := 1, number(2;
    after_open := "text";
}
JAI);

    if !start_server(workspace, WITHOUT_COMPILER) {
        return;
    }

    open_document(server, path);

    expect_hover("parameters of a field with #type", at(path, "|callback"), "(name: string, count: int) -> bool");
    expect_hover("struct literal after a comma", at(path, "|literal"), "literal: Pair");
    expect_hover("array literal after a comma", at(path, "|array"), "array: [3] int");
    expect_hover("call after a comma", at(path, "|called"), "called: float");
    expect_hover("nested brackets after a comma", at(path, "|nested"), "nested: float");
    expect_hover("comparison after a comma", at(path, "|compared"), "compared: bool");
    expect_hover("argument after an inline call", at(path, "|inlined"), "inlined: string");
    expect_hover("operators after #char", at(path, "|is_zero"), "is_zero: bool");
    expect_hover("code after the lists", at(path, "|after_all"), "after_all: string");
    expect_hover("code after an open bracket", at(path, "|after_open"), "after_open: string");
}

test_deep_nesting :: () {
    workspace := temporary_workspace("deep_nesting");

    repeated :: (builder: *String_Builder, text: string, count: int) {
        for 1..count {
            append(builder, text);
        }
    }

    builder: String_Builder;
    append(*builder, "long_chain :: (value: int) {\n    if value == 0 {}\n");
    for 1..500 {
        print_to_builder(*builder, "    else if value == % {}\n", it);
    }

    append(*builder, "    after_chain := 1;\n}\n\ndeep :: (value: int) {\n    result := ");
    repeated(*builder, "(", 3000);
    append(*builder, "1");
    repeated(*builder, ")", 3000);
    append(*builder, ";\n    member := value");
    repeated(*builder, ".a", 3000);
    append(*builder, ";\n    element := value");
    repeated(*builder, "[0]", 3000);
    append(*builder, ";\n}\n");

    path := write_file(workspace, "main.jai", builder_to_string(*builder,, temp));

    if !start_server(workspace, WITHOUT_COMPILER) {
        return;
    }

    open_document(server, path);

    expect_hover("code after a long else if chain", at(path, "|after_chain"), "after_chain: s64");
    check("too deep nesting doesn't crash the server", is_alive(server) && hover_text(at(path, "|deep ::")).count > 0);
}

/* Rename */

// `wanted` are the lines of the files that the rename changes, as they are after it.
expect_rename :: (name: string, files: []string, position: Position, new_name: string, wanted: ..string) {
    _, _, result := rename_edits(position, new_name);

    lines: [..]string;
    lines.allocator = temp;

    for path: files {
        for json_array(json_get(result, "changes", path_to_uri(path))) {
            line := json_int(json_get(it, "range", "start", "line"));
            start := json_int(json_get(it, "range", "start", "character"));
            end := json_int(json_get(it, "range", "end", "character"));

            text := split(file_text(path), "\n",, temp)[line];
            array_add(*lines, trim(join(slice(text, 0, start), json_string(json_get(it, "newText")), slice(text, end, text.count - end),, temp)));
        }
    }

    check(name, lines.count == wanted.count && has_all(lines, ..wanted), lines);
}

test_rename :: () {
    workspace := temporary_workspace("rename");

    main := write_file(workspace, "main.jai", #string JAI
#load "other.jai";

CAP :: 7;

#if DEBUG {
    LIMIT :: 1;
} else {
    LIMIT :: 2;
}

Kind :: enum { ALPHA; BETA; }

Value :: union kind: Kind {
    .ALPHA ,, number: int;
    .BETA  ,, text: string;
}

Base :: struct {
    x: int;
    hidden: int;
}

Derived :: struct {
    using,except(hidden) base: Base;
}

my\   _count := 1;

main :: () {
    while running := next() {
        if CAP > LIMIT  break running;
    }

    my_count += Kind.BETA;
}

next :: () -> bool { return false; }
JAI);

    other := write_file(workspace, "other.jai", "other_cap :: () -> int {\n    return CAP;\n}\n\n#scope_file\nCAP :: 5;\n");

    if !start_server(workspace, WITHOUT_COMPILER) {
        return;
    }

    open_document(server, main);
    open_document(server, other);
    files := string.[main, other];

    expect_rename("#scope_file declaration hides the one of the module", files, at(main, "CAP :: 7"), "SIZE", "SIZE :: 7;", "if SIZE > LIMIT  break running;");
    expect_rename("name of the file", files, at(other, "CAP :: 5"), "SIZE", "SIZE :: 5;", "return SIZE;");
    expect_rename("both branches of #if", files, at(main, "LIMIT :: 1"), "MAXIMUM", "MAXIMUM :: 1;", "MAXIMUM :: 2;", "if CAP > MAXIMUM  break running;");
    expect_rename("tag of a union member", files, at(main, "ALPHA;"), "FIRST", "Kind :: enum { FIRST; BETA; }", ".FIRST ,, number: int;");
    expect_rename("name in using,except", files, at(main, "hidden: int"), "secret", "secret: int;", "using,except(secret) base: Base;");
    expect_rename("named while loop", files, at(main, "running := next()"), "going", "while going := next() {", "if CAP > LIMIT  break going;");
    expect_rename("name with a `\\` in it", files, at(main, "my_|count +="), "total", "total := 1;", "total += Kind.BETA;");

    INVALID_NAMES :: string.["žluť", "auto_cast", "two words", "1st", "", "a\\b", "`a", "struct"];

    for INVALID_NAMES {
        _, error := position_request("textDocument/rename", at(main, "CAP :: 7"), tprint("\"newName\":%", json_quote(it)));
        check(tprint("rename to `%` is rejected", it), error.count > 0);
    }

    _, error := position_request("textDocument/rename", at(main, "main :: ()"), "\"newName\":\"start\"");
    check("rename of main is rejected", error.count > 0);
}
