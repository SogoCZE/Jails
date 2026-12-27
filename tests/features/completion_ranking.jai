test_expected_type_completion :: () {
    open_document(server, EXPECTED_TYPES);

    SPOT := Spot.{EXPECTED_TYPES, "return done;"};

    labels := ranked_labels(SPOT, "done = ");
    check("bool assignment: bool values first", ranked_before(labels, "done", "total") && ranked_before(labels, "done", "title"), labels);
    check("bool assignment: procedures returning bool next", ranked_before(labels, "expected_is_ready", "expected_count") && ranked_before(labels, "done", "expected_is_ready"), labels);
    check("bool assignment: true and false after the locals", ranked_before(labels, "done", "false") && ranked_before(labels, "true", "expected_is_ready") && ranked_before(labels, "false", "total"), labels);
    check("bool assignment: nothing is filtered out", has_all(labels, "total", "title", "expected_count"), labels);
    check("bool assignment: types last", ranked_before(labels, "total", "Expected_Box"), labels);

    labels = ranked_labels(SPOT, "total = ");
    check("int assignment", ranked_before(labels, "total", "done") && ranked_before(labels, "expected_count", "expected_is_ready"), labels);

    labels = ranked_labels(SPOT, "ratio: float = ");

    // An int variable doesn't convert to float (only an int literal does).
    check("float declaration: float result first", ranked_before(labels, "expected_ratio", "total") && ranked_before(labels, "expected_ratio", "title"), labels);
    check("the declared variable is not offered for its own value", !has(labels, "ratio"), labels);

    labels = ranked_labels(SPOT, "if ");
    check("if condition wants bool", ranked_before(labels, "done", "total") && ranked_before(labels, "expected_is_ready", "expected_name"), labels);

    labels = ranked_labels(SPOT, "ok := total > 0 && ");
    check("&& operand wants bool", ranked_before(labels, "done", "title"), labels);

    labels = ranked_labels(SPOT, "done = expected_");
    check("typed prefix keeps the ranking", labels.count > 2 && has(string.["expected_has_prefix", "expected_is_ready"], labels[0]) && has(string.["expected_has_prefix", "expected_is_ready"], labels[1]), labels);

    labels = ranked_labels(SPOT, "expected_takes(");
    check("argument type", ranked_before(labels, "done", "total"), labels);
    labels = ranked_labels(SPOT, "expected_takes(true, ");
    check("enum argument: .MEMBER items", ranked_before(labels, ".FAST", "total") && ranked_before(labels, "mode", "total") && has(labels, ".SLOW"), labels);

    labels = ranked_labels(SPOT, "expected_paint(color=");
    check("named argument typed by its default value", labels.count > 1 && has(string.["EXPECTED_BLUE", "EXPECTED_RED"], labels[0]) && has(string.["EXPECTED_BLUE", "EXPECTED_RED"], labels[1]) && ranked_before(labels, "EXPECTED_RED", "EXPECTED_LIMIT"), labels);
    labels = ranked_labels(SPOT, "expected_paint(color=EXPECTED_");
    check("named argument typed by its default value, with a prefix", labels.count > 1 && ranked_before(labels, "EXPECTED_RED", "EXPECTED_LIMIT"), labels);
    labels = ranked_labels(SPOT, "expected_paint(");
    check("positional argument typed by its default value", ranked_before(labels, "EXPECTED_RED", "total"), labels);
    labels = ranked_labels(SPOT, "expected_paint(width=");
    check("named float argument typed by its default value", ranked_before(labels, "expected_ratio", "title") && ranked_before(labels, "total", "EXPECTED_RED"), labels);

    labels = ranked_labels(SPOT, "mode = ");
    check("enum assignment", labels.count > 0 && (labels[0] == ".FAST" || labels[0] == "mode"), labels);

    labels = ranked_labels(SPOT, "done = box.");
    check("members ranked by the expected type", labels.count > 0 && labels[0] == "opened" && has_all(labels, "label", "size"), labels);

    labels = ranked_labels(SPOT, "if box.label.");
    check("members before method style procedures", ranked_before(labels, "count", "expected_has_prefix") && ranked_before(labels, "data", "expected_has_prefix"), labels);
    check("method style procedures ranked among themselves", ranked_before(labels, "expected_has_prefix", "expected_length_of"), labels);
    labels = ranked_labels(SPOT, "total = box.label.");
    check("members ranked among themselves", ranked_before(labels, "count", "data") && ranked_before(labels, "data", "expected_length_of"), labels);
    labels = ranked_labels(SPOT, "box.label.");
    check("members first without an expected type", ranked_before(labels, "count", "expected_has_prefix"), labels);
    labels = ranked_labels(SPOT, "if box.label.e");
    check("typed prefix filters method style procedures by name", has(labels, "expected_has_prefix") && !has(labels, "count"), labels);

    labels = ranked_labels(SPOT, "mode = F");
    check("enum .MEMBER matches without the dot", has(labels, ".FAST") && !has(labels, ".SLOW"), labels);

    labels = ranked_labels(SPOT, "b := Expected_Box.{opened = ");
    check("struct literal field value", ranked_before(labels, "done", "total"), labels);

    item := completion_item(SPOT, "b := Expected_Box.{", "size");
    check("struct literal field inserts the assignment", inserted_text(item) == "size = $0", item);
    item = completion_item(SPOT, "expected_paint(", "width = ");
    check("named argument inserts the assignment", inserted_text(item) == "width = $0", item);

    change_settings("{\"auto_insert_assignment\": false}");
    item = completion_item(SPOT, "b := Expected_Box.{", "size");
    check("struct literal field without the assignment when disabled", inserted_text(item) == "size", item);
    item = completion_item(SPOT, "expected_paint(", "width");
    check("named argument without the assignment when disabled", inserted_text(item) == "width", item);
    change_settings("{\"auto_insert_assignment\": true}");

    labels = ranked_labels(SPOT, "x := ");
    check("no expected type: unchanged order", ranked_before(labels, "box", "expected_count"), labels);
}

test_type_position_completion :: () {
    open_document(server, EXPECTED_TYPES);

    SPOT := Spot.{EXPECTED_TYPES, "return done;"};

    labels := completion_labels(SPOT, "health: ");
    check("declaration type: types and aliases", has_all(labels, "Expected_Box", "Expected_Mode", "Expected_Id", "Expected_Callback", "int", "string", "Type"), labels);
    check("declaration type: no procedures, variables or constants", !has(labels, "expected_count") && !has(labels, "total") && !has(labels, "box") && !has(labels, "EXPECTED_LIMIT") && !has(labels, "EXPECTED_RED"), labels);
    check("declaration type: only type keywords", has(labels, "struct") && !has(labels, "if") && !has(labels, "return"), labels);
    check("declaration type: procedures returning a Type", has(labels, "type_of") && !has(labels, "size_of"), labels);

    expect_completion("typed prefix in a type position", SPOT, "health: Expected_", "Expected_Box", "Expected_Id", "!expected_count", "!EXPECTED_LIMIT");

    expect_completion("array of pointers", SPOT, "items: [..] *", "Expected_Box", "!total");

    expect_completion("return type", SPOT, "f :: (a: int) -> ", "Expected_Box", "!expected_count");

    expect_completion("cast type", SPOT, "n := cast(", "Expected_Id", "!total");

    expect_completion("for loop wants a value", SPOT, "for it: ", "total", "box");
    expect_completion("type_of wants a value", SPOT, "t := type_of(", "total");
    expect_completion("value position keeps everything", SPOT, "health := ", "total", "expected_count", "Expected_Box");

    expect_completion("named import is offered for qualified types", IN_MAIN, "v3: ", "Math", "!world");
    expect_completion("module members in a type position", IN_MAIN, "v3: Math.", "Vector3", "!length");
    expect_completion("module members in a value position", IN_MAIN, "v3 := Math.", "Vector3", "length");
}

test_loop_iterator_completion :: () {
    open_document(server, EXPECTED_TYPES);

    SPOT := Spot.{EXPECTED_TYPES, "return done;"};

    labels := ranked_labels(SPOT, "for it: ");
    check("string is iterable", ranked_before(labels, "title", "total") && ranked_before(labels, "title", "done") && ranked_before(labels, "title", "box"), labels);
    check("procedures returning an iterable next", ranked_before(labels, "expected_name", "expected_count") && ranked_before(labels, "title", "expected_name"), labels);
    check("nothing is filtered out", has_all(labels, "total", "box", "expected_count"), labels);
    labels = ranked_labels(SPOT, "for ");
    check("loop without a name", ranked_before(labels, "title", "done") && ranked_before(labels, "title", "box"), labels);
    labels = ranked_labels(SPOT, "for < it, index: ");
    check("backwards loop with an index", ranked_before(labels, "title", "done"), labels);
    labels = ranked_labels(SPOT, "for it: box.");
    check("iterable members first", ranked_before(labels, "tags", "opened") && ranked_before(labels, "label", "opened"), labels);
    labels = ranked_labels(SPOT, "x := ");
    check("value position keeps the order", ranked_before(labels, "done", "title"), labels);

    labels = ranked_labels(SPOT, "for 0..");
    check("range end: numbers first", ranked_before(labels, "total", "done") && ranked_before(labels, "total", "box") && ranked_before(labels, "expected_count", "expected_is_ready"), labels);
    labels = ranked_labels(SPOT, "for 1 .. ");
    check("range end with spaces", ranked_before(labels, "total", "done"), labels);
    labels = ranked_labels(SPOT, "for 0..ex");
    check("range end with a prefix", ranked_before(labels, "expected_count", "expected_is_ready"), labels);
    labels = ranked_labels(SPOT, "for 0..box.");
    check("range end: number members first", labels.count > 0 && labels[0] == "size", labels);
    labels = ranked_labels(SPOT, "for 0..total-1 { x := box.");
    check("range doesn't reach into the body", labels.count > 0 && labels[0] != "size", labels);
    expect_no_completion("no completion in [..", SPOT, "list: [..");

    open_document(server, FOR_EXPANSION);
    labels = ranked_labels({FOR_EXPANSION, "for numbers {"}, "count := 3; for x: ");
    check("struct with for_expansion and dynamic array first", ranked_before(labels, "pair", "count") && ranked_before(labels, "numbers", "count"), labels);
}

test_lambdas :: () {
    open_document(server, EXPECTED_TYPES);

    SPOT := Spot.{EXPECTED_TYPES, "return done;"};
    VISITOR :: "Expected_Visitor :: (name: string, age: s64) -> int";
    FULL :: "(name: string, age: s64) -> int {}";
    QUICK :: "(name, age) =>";
    NO_FULL :: "!(name: string, age: s64) -> int {}";
    NO_QUICK :: "!(name, age) =>";

    result := signature_help(SPOT, "expected_visit((|) {});");
    check("signature help in lambda parameters", first_label(result) == VISITOR && active_parameter(result) == 0, result);
    result = signature_help(SPOT, "expected_visit((name: string, ");
    check("signature help of second lambda parameter", first_label(result) == VISITOR && active_parameter_text(result) == "age: s64", result);
    result = signature_help(SPOT, "expected_each(.[], (");
    check("signature help of lambda for unnamed procedure type", first_label(result) == "(Expected_Id, string) -> bool", result);
    result = signature_help(SPOT, "visitor: Expected_Visitor = (");
    check("signature help of lambda in declaration", first_label(result) == VISITOR, result);
    result = signature_help(SPOT, "hooks: Expected_Hooks = .{visitor = (");
    check("signature help of lambda in struct literal", first_label(result) == VISITOR, result);
    result = signature_help(SPOT, "expected_visit(");
    check("signature help of call before lambda", first_label(result) == "expected_visit :: (visitor: Expected_Visitor)", result);
    result = signature_help(SPOT, "total = (");
    check("no signature help in parenthesized expression", signature_count(result) == 0, result);

    labels := ranked_labels(SPOT, "expected_visit(");
    check("lambdas go first where procedure is expected", labels.count > 2 && labels[0] == FULL && labels[1] == QUICK, labels);

    item := completion_item(SPOT, "expected_visit(", FULL);
    check("lambda completion inserts header and body", inserted_text(item) == "(name: string, age: s64) -> int {\n\t$0\n}", item);
    item = completion_item(SPOT, "expected_visit(", QUICK);
    check("quick lambda completion inserts names", inserted_text(item) == "(name, age) => $0", item);

    item = completion_item(SPOT, "expected_each(.[], ", "(argument_1: Expected_Id, argument_2: string) -> bool {}");
    check("lambda completion names unnamed parameters", inserted_text(item) == "(${1:argument_1}: Expected_Id, ${2:argument_2}: string) -> bool {\n\t$0\n}", item);

    expect_completion("lambda completion in declaration", SPOT, "visitor: Expected_Visitor = ", FULL, QUICK);
    expect_completion("lambda completion in struct literal", SPOT, "hooks: Expected_Hooks = .{visitor = ", FULL, QUICK);
    expect_completion("no lambda completion for other types", SPOT, "total = ", NO_FULL);
    expect_completion("no lambda completion after typed word", SPOT, "expected_visit(na", NO_FULL);

    // In empty parens the lambda replaces them
    edit := begin_edit(SPOT, "expected_visit((|));");
    item = item_labeled(completion_items_at(edit), FULL);
    range := json_get(item, "textEdit", "range");
    width := json_int(json_get(range, "end", "character")) - json_int(json_get(range, "start", "character"));
    check("lambda completion replaces empty parens", width == 2 && json_int(json_get(range, "start", "character")) == edit.character - 1, item);
    end_edit(edit);

    expect_completion("lambda completion before written body", SPOT, "expected_visit((|) {});", "(name: string, age: s64) -> int", NO_FULL, NO_QUICK);
    expect_completion("lambda completion before written return type", SPOT, "expected_visit((|) -> int {});", "(name: string, age: s64)", NO_FULL);
    expect_completion("lambda completion before written quick body", SPOT, "expected_visit((|) => 1);", "(name, age)", NO_FULL);
    expect_completion("no lambda completion in parenthesized expression", SPOT, "total = (|);", NO_FULL);
}

// Completion and signature help read the tokens around the cursor: comments and strings don't count.
test_token_context :: () {
    result := signature_help(IN_MAIN, "spawn_entity(world, /* a, (b */ ");
    check("signature help ignores brackets and commas in comments", contains(first_label(result), "spawn_entity ::") && active_parameter(result) == 1, result);
    result = signature_help(IN_MAIN, "spawn_entity(world, /* \" */ \"n\", ");
    check("signature help ignores a quote in a comment", contains(first_label(result), "spawn_entity ::") && active_parameter(result) == 2, result);

    expect_completion("no named arguments in the middle of an argument", IN_MAIN, "push_four(1 + ", "!a = ", "!b = ");
    expect_no_completion("no completion after a float literal", IN_MAIN, "describe(1.");

    // The cursor splits a token: world.|.gravity, spawn_entity(world,|, temp).
    expect_completion("member completion when the cursor splits `..`", IN_MAIN, "world.|.gravity;", "entities", "gravity");
    result = signature_help(IN_MAIN, "spawn_entity(world,|, temp);");
    check("signature help when the cursor splits `,,`", active_parameter(result) == 1, result);
    result = signature_help(IN_MAIN, "spawn_entity(world,, ");
    check("no signature help in context arguments", signature_count(result) == 0, result);

    open_document(server, EXPECTED_TYPES);
    SPOT := Spot.{EXPECTED_TYPES, "return done;"};

    expect_completion("cast with modifiers is a type position", SPOT, "n := cast,no_check(", "Expected_Box", "!total");
    expect_completion("no field names in the middle of a struct literal item", SPOT, "b := Expected_Box.{size = 1, 2 + ", "!opened", "!tags");
}
