test_hover :: () {
    expect_hover("hover procedure signature", at(MAIN, "make_world();"), "make_world :: () -> *World");
    expect_hover("hover overload doc", at(MAIN, "add(1, 2)"), "Adds two numbers");
    expect_hover("hover field through using/#as", at(MAIN, "player.h|ealth"), "health: int");
    expect_hover("hover inferred variable type", at(MAIN, "world := make_world"), "*World");
    expect_hover("hover constant doc", at(MAIN, "MAX_ENTITIES ::"), "Maximum number");
    expect_hover("hover field via #as using base", at(MAIN, "entity.|name"), "name: string");
    expect_hover("hover enum member value", at(MAIN, "Color.|YELLOW"), "YELLOW :: 11");
    expect_hover("hover poly return type", at(MAIN, "value, found :="), "value: int");
    expect_hover("hover directive", at(MAIN, "#|import \"Basic\""), "Imports a module");
    expect_hover("hover directive on #", at(MAIN, "#import \"Basic\""), "Imports a module");
    expect_hover("hover string count", at(MAIN, "text.|count"), "count: s64");
    expect_hover("hover type from module", at(MAIN, "square := make_square"), "Square");
    expect_hover("hover Math.length return", at(MAIN, "length := Math.length"), "length: float");
    expect_hover("hover number literal", at(MAIN, "MAX_ENTITIES :: |128"), "0x80", "0b10000000");
    expect_hover("hover import shows module doc", at(MAIN, "#import \"S|hapes\""), "tiny local module");

    // One letter names: cursor is usually right after them (f(a)), or mouse is on the right half.
    expect_hover("hover right after a one-letter name", at(MAIN, "return a| + b"), "a: int");
    expect_hover("hover right after a one-letter name at the end", at(MAIN, "return a + b|"), "b: int");

    // Builtin types show by name, not as s64 : Type : s64.
    expect_hover("hover parameter without the procedure comment", at(MAIN, "add :: (|a: int"), "(parameter) a: int", "!Adds two numbers");
    expect_hover("hover builtin type alias", at(MAIN, "add :: (a: |int"), "```jai\nint :: s64\n```");
    expect_hover("hover builtin type shows just its name", at(MAIN, "-> V, b|ool"), "```jai\nbool\n```");
    expect_hover("hover user struct type", at(MAIN, "-> *|World"), "World :: struct {");
    expect_hover("hover struct body continues the signature", at(MAIN, "World :: struct"), "World :: struct {\n", "!```\n```");
    text := hover_text(at(MAIN, "Color :: enum"));
    check("hover enum body continues the signature", contains(text, "Color :: enum {\n") || contains(text, "Color :: enum u"), text);

    // Directives after the header, the body of #modify is left out.
    expect_hover("hover shows #foreign of a procedure", at(ADVANCED, "c_strlen ::"), "```jai\nc_strlen :: (text: *u8) -> u64 #foreign system_c \"strlen\"\n```");
    expect_hover("hover shows #deprecated with its note", at(ADVANCED, "old_panel ::"), "old_panel :: () #deprecated \"Use draw_panel.\"\n```");
    expect_hover("hover shows #modify without its body", at(ADVANCED, "only_ints ::"), "only_ints :: (value: $T) -> T #modify {...} #no_aoc\n```");
    expect_hover("hover marks macros", at(FOR_EXPANSION, "backwards ::"), "```jai\n(macro) backwards :: (pair: *Pair, body: Code, flags: For_Flags) #expand\n```");

    // Long signatures have one parameter per line.
    expect_hover("hover wraps long signatures", at(ADVANCED, "draw_panel ::"), "```jai\ndraw_panel :: (\n    x: float,\n    y: float,\n    width: float,\n    height: float,\n    border := 1.0,\n    rounded := false,\n    title := \"\"\n) #no_context\n```");
    expect_hover("hover keeps short signatures on one line", at(ADVANCED, "push_four ::"), "```jai\npush_four :: (a := 0, b := 0, c := 0, d := 0)\n```");
    expect_hover("hover of a field typed by a #type procedure shows its name", at(ADVANCED, "draw: Hover_Draw_Procedure"), "draw: Hover_Draw_Procedure\n");
    expect_hover("hover of a variable of a #type procedure shows its name", at(ADVANCED, "callback :="), "callback: Hover_Draw_Procedure\n");
    expect_hover("hover of a field typed by a procedure type", at(ADVANCED, "inline_draw:"), "inline_draw: (scale: float) -> int");
    expect_hover("hover of a variable of a procedure type", at(ADVANCED, "scaled :="), "scaled: (scale: float) -> int");

    resolved := resolved_completion_item(IN_MAIN, "make_wor", "make_world");
    check("completion resolve adds detail", contains(json_string(json_get(resolved, "detail")), "make_world :: () -> *World"), resolved);
    resolved = resolved_completion_item(IN_MAIN, "MAX_EN", "MAX_ENTITIES");
    check("completion resolve adds documentation", contains(json_string(json_get(resolved, "documentation", "value")), "Maximum number"), resolved);
}

test_definition :: () {
    expect_definition("definition across #load", at(MAIN, "spawn_entity(world"), at(ENTITIES, "spawn_entity ::"));
    expect_definition_in("definition into local module", at(MAIN, "make_square(4)"), "Shapes/module.jai");
    expect_definition("definition of member", at(MAIN, "player.h|ealth"), at(ENTITIES, "health: int"));
    expect_definition("definition of #as using member", at(MAIN, "entity.|name"), at(ENTITIES, "name: string"));
    expect_definition("definition of inferred enum member", at(MAIN, ".|GREEN;"), at(MAIN, "GREEN;"));
    expect_definition("definition of case enum member", at(MAIN, "case .|RED"), at(MAIN, "RED;"));
    expect_definition_in("definition into Basic module", at(MAIN, "print(\"% %\\n\", index"), "/modules/Basic/");
    expect_definition("definition overload float", at(MAIN, "add(1.5, 2.5)"), at(MAIN, "add :: (a: float"));
    expect_definition("definition overload int", at(MAIN, "add(1, 2)"), at(MAIN, "add :: (a: int"));
    expect_definition("definition nested member", at(MAIN, "entity.position.|x"), at(ENTITIES, "x, y, z: float"));
    expect_definition_in("definition of #load path", at(MAIN, "#load \"e|ntities.jai\""), "entities.jai");
    check("definition of it", definition_target(at(MAIN, "total += |it;")).found);
    expect_definition_in("definition in named import", at(MAIN, "Math.|Vector3"), "/modules/Math/");
    expect_definition_in("definition context member", at(MAIN, "context.|allocator"), "Runtime_Support");
    check("definition nested enum in struct", definition_target(at(ENTITIES, "entity.kind = .|PLAYER")).found);
}

test_completion :: () {
    expect_completion("members of pointer to struct", IN_MAIN, "world.", "entities", "gravity", "background");
    expect_completion("members through #as using", IN_MAIN, "player.", "name", "health", "id");
    expect_completion("dynamic array members", IN_MAIN, "world.entities.", "count", "allocated", "data");
    expect_completion("subscript element members", IN_MAIN, "world.entities[0].", "position", "name");
    expect_completion("enum members", IN_MAIN, "Color.", "RED", "GREEN", "BLUE", "YELLOW");
    expect_completion("inferred enum after assignment", IN_MAIN, "c = .", "RED", "YELLOW");
    expect_completion("inferred enum in argument", IN_MAIN, "describe(.", "RED", "GREEN");
    expect_completion("named import members", IN_MAIN, "Math.", "Vector3", "length");
    expect_completion("Math.Vector3 members", IN_MAIN, "v.", "x", "y", "z");
    expect_completion("general locals", IN_MAIN, "wor", "world");
    expect_completion("general globals from #load", IN_MAIN, "spaw", "spawn_entity");
    expect_completion("general from Basic", IN_MAIN, "array_ad", "array_add");
    expect_completion("general from local module", IN_MAIN, "make_sq", "make_square");
    expect_completion("module-scoped not exported", IN_MAIN, "internal_hel", "!internal_helper");
    expect_completion("file-scoped not visible", IN_MAIN, "file_private", "!file_private_helper");
    expect_completion("directives", IN_MAIN, "#", "import", "run");
    expect_completion("import module names", {MAIN, "#import \"Basic\""}, "#import \"Str", "String");
    expect_completion("load file names", {MAIN, "#import \"Basic\""}, "#load \"ent", "entities.jai");
    expect_completion("context members", IN_MAIN, "context.", "allocator", "logger");
    expect_completion("string members", IN_MAIN, "text.", "count", "data");
    expect_completion("struct literal fields", IN_MAIN, "w := World.{gra", "gravity");
    item := completion_item(IN_MAIN, "w := World.{gra", "gravity");
    check("struct literal field is inserted with the assignment", inserted_text(item) == "gravity = $0", item);

    expect_completion("named argument", IN_MAIN, "spawn_entity(world, na", "name = ");
    item = completion_item(IN_MAIN, "spawn_entity(world, na", "name = ");
    check("named argument is inserted with the assignment", inserted_text(item) == "name = $0", item);

    expect_completion("poly struct member array", IN_MAIN, "world.lookup.keys.", "count");
    expect_completion("it in for loop", IN_MAIN, "for world.entities { it.", "position");
    expect_completion("it in for loop without braces", IN_MAIN, "for world.entities x := it.", "position");
    expect_completion("named value in for loop without braces", IN_MAIN, "for entity: world.entities x := entity.", "position");
    expect_completion("it in for loop without braces, body on next line", IN_MAIN, "for world.entities\n    x := it.|;", "position");
    expect_completion("it in for loop without braces, before semicolon", IN_MAIN, "for world.entities x := it.|;", "position");
    expect_completion("iterator of a for loop without braces doesn't see it", IN_MAIN, "for world.entities.| x := 1;", "count", "!position");

    expect_no_completion("no completion in comment", IN_MAIN, "// world.");
    expect_completion("nested enum in struct", IN_MAIN, "Entity.Kind.", "PLAYER");
    labels := completion_labels(IN_MAIN, "player.*.");
    check("members after .* dereference", has(labels, "health"), labels);
    check("no dereference of a value", !has(labels, "*"), labels);
    item = completion_item(IN_MAIN, "world.", "*");
    check("dereference of pointer", inserted_text(item) == "*" && label_detail(item) == ": World", item);

    expect_completion("dereference of address", IN_MAIN, "(*total).", "*");
    expect_completion("no dereference of string", IN_MAIN, "text.", "!*");
    expect_completion("dereference filtered out by typed name", IN_MAIN, "world.gr", "!*");
    labels = ranked_labels(IN_MAIN, "copy: World = world.");
    check("dereference first when pointee is expected", labels.count > 0 && labels[0] == "*", labels);
    labels = ranked_labels(IN_MAIN, "world.");
    check("dereference after members", labels.count > 1 && index_of(labels, "*") > index_of(labels, "gravity") && index_of(labels, "*") > index_of(labels, "names"), labels);

    range_columns :: (range: *yyjson_val) -> int {
        if !range {
            return -1;
        }

        return json_int(json_get(range, "end", "character")) - json_int(json_get(range, "start", "character"));
    }

    items := method_items(IN_MAIN, "world.entities.");
    names := labels_of(items);
    check("method style completion", has_all(names, "array_add", "array_free"), names);

    // Only the typed word is replaced, "world.entities." is deleted by an additional edit.
    array_add_item := item_labeled(items, "array_add");
    replaced := json_get(array_add_item, "textEdit", "range");
    removed := json_array(json_get(array_add_item, "additionalTextEdits"));
    check("method style rewrite", begins_with(inserted_text(array_add_item), "array_add(*world.entities"), array_add_item);
    check("method style replaces only the typed word", range_columns(replaced) == 0 && json_string(json_get(array_add_item, "filterText")) == "", array_add_item);
    check("method style deletes the value before the dot", removed.count == 1 && range_columns(json_get(removed[0], "range")) == "world.entities.".count, array_add_item);

    names = labels_of(method_items(IN_MAIN, "square."));
    check("method style for module procedures", has(names, "square_area"), names);
}

test_signature_help :: () {
    result := signature_help(IN_MAIN, "spawn_entity(world, ");
    check("signature label", contains(first_label(result), "spawn_entity :: (world: *World, name: string, position: Vec3) -> *Entity"), result);
    check("active parameter", active_parameter(result) == 1, result);
    result = signature_help(IN_MAIN, "spawn_entity(world, \"na");
    check("signature help inside a string argument", contains(first_label(result), "spawn_entity ::") && active_parameter(result) == 1, result);
    result = signature_help(IN_MAIN, "spawn_entity(world, \"a, (b\\\"");
    check("signature help ignores commas, parens and escapes in strings", active_parameter(result) == 1, result);
    result = signature_help(IN_MAIN, "add(1.5, ");
    check("overloads listed", signature_count(result) == 2, result);
    result = signature_help(IN_MAIN, "Math.length(");
    check("signature of module member", contains(first_label(result), "length"), result);
    result = signature_help(IN_MAIN, "spawn_entity(world, position = ");
    check("named arg active parameter", active_parameter(result) == 2, result);

    // Unnamed argument after "name = x" goes to the parameter after name.
    result = signature_help(IN_MAIN, "push_four(c = 1, ");
    check("argument after a named one continues after it", active_parameter(result) == 3, result);
    result = signature_help(IN_MAIN, "push_four(b = 1, 2, ");
    check("arguments after a named one keep counting from it", active_parameter(result) == 3, result);
    result = signature_help(IN_MAIN, "push_four(1, d = 1, a = 2, ");
    check("argument after named ones continues after the last one", active_parameter(result) == 1, result);

    expect_hover("argument after a named one binds the parameter after it", at(ADVANCED, "after_named_value :="), "after_named_value: string");

    // Labels look like hover: long ones have a parameter per line, directives at the end.
    result = signature_help(IN_MAIN, "draw_panel(1, 2, 3, 4, rounded = ");
    check("signature help wraps long signatures like hover", first_label(result) == "draw_panel :: (\n    x: float,\n    y: float,\n    width: float,\n    height: float,\n    border := 1.0,\n    rounded := false,\n    title := \"\"\n) #no_context", result);
    check("signature help highlights a parameter of a wrapped signature", active_parameter_text(result) == "rounded := false", result);
    result = signature_help(IN_MAIN, "push_four(1, ");
    check("signature help keeps short signatures on one line", first_label(result) == "push_four :: (a := 0, b := 0, c := 0, d := 0)" && active_parameter_text(result) == "b := 0", result);

    // Cursor on the name of a named argument highlights that parameter.
    result = signature_help(IN_MAIN, "push_four(1, |c = 5);");
    check("cursor on a named argument highlights it", active_parameter(result) == 2, result);
    result = signature_help(IN_MAIN, "push_four(1, |d = 5, 2);");
    check("cursor right before a named argument highlights it", active_parameter(result) == 3, result);
    result = signature_help(IN_MAIN, "push_four(1, unk|nown = 5);");
    check("unknown named argument is highlighted by its position", active_parameter(result) == 1, result);

    // Parameters come from the file of the procedure, not of the alias.
    result = signature_help(IN_MAIN, "path_exists_alias(\"a\", ");
    check("signature help of a procedure alias from another file", first_label(result) == "path_exists_alias :: (entity_path: string, follow_links := true) -> bool" && active_parameter_text(result) == "follow_links := true", result);

    // Written arguments resolve to array_add :: (array: *[..] $T) -> *T, but it has no parameter at the cursor.
    result = signature_help({ADVANCED, "slot := array_add"}, "array_add(things, |);");
    parameter := active_parameter_text(result);
    check("empty argument after a comma skips overloads without it", begins_with(parameter, "item") || begins_with(parameter, "to_append"), result);
}

test_references :: () {
    in_main :: (references: []Target, line := -1) -> bool {
        for references {
            if it.path == MAIN && (line < 0 || it.line == line) {
                return true;
            }
        }

        return false;
    }

    references := references_at(at(MAIN, "make_world :: "));
    check("references of procedure", references.count == 2, references);
    references = references_at(at(ENTITIES, "spawn_entity ::"));
    check("references across files", references.count == 2 && in_main(references), references);
    references = references_at(at(ENTITIES, "health: int"));
    check("references of field", references.count >= 2, references);
    references = references_at(at(MAIN, "GREEN;"));
    check("references of enum member incl. inferred", references.count >= 3, references);
    references = references_at(at(MAIN, "total := add"));
    check("references of local", references.count >= 4, references);

    {
        // The parameter is local to its procedure, but a call in other file names it.
        edit := begin_edit({MAIN, "player := spawn_entity"}, "enemy := spawn_entity(world, \"enemy\", position = .{4, 5, 6});");
        defer end_edit(edit);

        parameter := at(ENTITIES, "name: string, |position: Vec3");

        references = references_at(parameter);
        check("references of parameter include named arguments in other files", references.count == 3 && in_main(references, edit.line), references);

        edits, files, renamed := rename_edits(parameter, "place");
        check("rename of parameter renames named arguments, not same-named fields", files == 2 && edits == 3, renamed);
    }

    WRITE :: 3;

    result := position_request("textDocument/documentHighlight", at(MAIN, "world := make_world"));
    has_write := false;

    for json_array(result) {
        if json_int(json_get(it, "kind")) == WRITE {
            has_write = true;
        }
    }

    check("document highlight", json_array(result).count >= 4 && has_write, result);

    base := at(ENTITIES, "Base :: struct");
    result = position_request("textDocument/prepareRename", base);
    check("prepare rename", json_string(json_get(result, "placeholder")) == "Base", result);

    edits, _, renamed := rename_edits(base, "Entity_Base");
    check("rename edits", edits >= 2, renamed);

    _, error := position_request("textDocument/prepareRename", at(MAIN, "print(\"% %\\n\", index"));
    check("rename of stdlib symbol rejected", error.count > 0);

    _, error = position_request("textDocument/prepareRename", at(MAIN, "total += |it"));
    check("rename of implicit it rejected", error.count > 0);
}

test_symbols :: () {
    result := request(server, "textDocument/documentSymbol", document_params(MAIN));
    names := labels_of(json_array(result), "name");
    check("document symbols top level", has_all(names, "World", "main", "Color", "add"), names);

    world := item_labeled(json_array(result), "World", "name");
    children := labels_of(json_array(json_get(world, "children")), "name");
    check("document symbol children", children.count >= 3 && children[0] == "entities" && children[1] == "names" && children[2] == "grid", world);

    color := item_labeled(json_array(result), "Color", "name");
    members := json_array(json_get(color, "children"));
    ENUM_MEMBER :: 22;
    check("enum member symbols", members.count == 4 && json_int(json_get(members[0], "kind")) == ENUM_MEMBER, color);

    // Alias inside the unfinished body of the procedure it names.
    edit := begin_edit(IN_MAIN, "unclosed_alias :: () {\nUnclosed_Alias :: unclosed_alias;");
    result = request(server, "textDocument/documentSymbol", document_params(MAIN));
    end_edit(edit);
    check("document symbols of an alias inside the procedure it names", contains(json_text(result), "\"Unclosed_Alias\""), result);

    result = request(server, "workspace/symbol", "{\"query\":\"spawn\"}");
    check("workspace symbol", has(labels_of(json_array(result), "name"), "spawn_entity"), result);
    result = request(server, "workspace/symbol", "{\"query\":\"sqar\"}");
    names = labels_of(json_array(result), "name");
    check("workspace symbol fuzzy", has(names, "make_square") || has(names, "Square"), result);

    workspace_symbols :: (query: string) -> *yyjson_val {
        return request(server, "workspace/symbol", tprint("{\"query\":%}", json_quote(query)));
    }

    symbol_names :: (query: string) -> [..]string {
        return labels_of(json_array(workspace_symbols(query)), "name");
    }

    names = symbol_names("World.grav");
    check("workspace symbol of a member has the struct in front", names.count == 1 && names[0] == "World.gravity", names);

    names = symbol_names("gravity");
    check("workspace symbol of a member without the struct in the query", has(names, "World.gravity"), names);

    result = workspace_symbols("Color.BLUE");
    members = json_array(result);
    check("workspace symbol of an enum member", members.count == 1 && json_string(json_get(members[0], "name")) == "Color.BLUE" && json_int(json_get(members[0], "kind")) == ENUM_MEMBER, result);

    names = symbol_names("world");
    check("workspace symbols are ordered by the match", names.count > 2 && names[0] == "World" && index_of(names, "World.gravity") < index_of(names, "make_world"), names);

    names = symbol_names("");
    check("workspace symbols without a query have no members", has(names, "World") && !has(names, "World.gravity"), names);

    result = workspace_symbols("array_add");
    array_add_symbol := item_labeled(json_array(result), "array_add", "name");
    check("workspace symbols with modules", json_string(json_get(array_add_symbol, "containerName")) == "Basic", result);
    names = symbol_names("basic.array_add");
    check("workspace symbols of a module", names.count > 0 && names[0] == "Basic.array_add", names);

    names = symbol_names("Basic.");
    check("workspace symbols of a module have no members", has(names, "Basic.String_Builder") && !has(names, "Basic.String_Builder.flags"), names);

    names = symbol_names("World.grav");
    check("workspace symbols with modules keep the workspace", has(names, "World.gravity"), names);

    change_settings("{\"workspace_symbol_scope\": \"workspace\"}");
    names = symbol_names("array_add");
    check("workspace symbols without modules", !has(names, "array_add"), names);

    change_settings("{\"jails\": {\"workspaceSymbolScope\": \"all\"}}");
    names = symbol_names("array_add");
    check("workspace symbols back with modules", has(names, "array_add"), names);
}

test_semantic_tokens :: () {
    legend_list :: (key: string) -> string {
        names: [..]string;
        names.allocator = temp;

        for json_array(json_get(server.init_result, "capabilities", "semanticTokensProvider", "legend", key)) {
            array_add(*names, json_string(it));
        }

        return join(..names, ",",, temp);
    }

    types := legend_list("tokenTypes");
    modifiers := legend_list("tokenModifiers");
    check("semantic legend types", types == "namespace,type,struct,enum,typeParameter,parameter,variable,property,enumMember,function,macro,keyword,decorator", types);
    check("semantic legend modifiers", modifiers == "declaration,readonly,static,deprecated,defaultLibrary,modification", modifiers);

    tokens := semantic_tokens(MAIN);

    type_of_token :: (tokens: []Semantic_Token, text: string, line_needle := "") -> string {
        line := ifx line_needle then line_of(MAIN, line_needle) else -1;
        return find_token(tokens, text, line).type;
    }

    check("semantic struct", type_of_token(tokens, "World", "World :: struct") == "struct", type_of_token(tokens, "World"));
    check("semantic enum member", type_of_token(tokens, "GREEN", "world.background = .GREEN") == "enumMember", type_of_token(tokens, "GREEN"));
    check("semantic function", type_of_token(tokens, "make_world", "world := make_world") == "function");
    check("semantic parameter", type_of_token(tokens, "a", "return a + b") == "parameter");
    check("semantic property", type_of_token(tokens, "health") == "property");
    check("semantic namespace", type_of_token(tokens, "Math", "v := Math") == "namespace");
    check("semantic type builtin", type_of_token(tokens, "int", "add :: (a: int") == "type");
    check("semantic note includes @", type_of_token(tokens, "@world_note") == "decorator", type_of_token(tokens, "world_note"));
    check("semantic declaration modifier", has(find_token(tokens, "MAX_ENTITIES").modifiers, "declaration"));
    check("semantic default library", has(find_token(tokens, "print").modifiers, "defaultLibrary"), find_token(tokens, "print").modifiers);

    result := request(server, "textDocument/semanticTokens/range", tprint("{\"textDocument\":{\"uri\":%},\"range\":%}", json_quote(path_to_uri(MAIN)), range_json(0, 0, 10, 0)));
    data_count := json_array(json_get(result, "data")).count;
    check("semantic range", data_count > 0 && data_count < 5 * tokens.count, tprint("%", data_count));
}

test_misc :: () {
    result := request(server, "textDocument/foldingRange", document_params(MAIN));
    has_struct := false;
    has_imports := false;

    for json_array(result) {
        if json_int(json_get(it, "startLine")) == line_of(MAIN, "World :: struct") {
            has_struct = true;
        }

        if json_string(json_get(it, "kind")) == "imports" {
            has_imports = true;
        }
    }

    check("folding struct", has_struct, result);
    check("folding imports", has_imports, result);

    position := at(MAIN, "player.he|alth -= 10");
    result = request(server, "textDocument/selectionRange", tprint("{\"textDocument\":{\"uri\":%},\"positions\":[{\"line\":%,\"character\":%}]}", json_quote(path_to_uri(MAIN)), position.line, position.character));
    depth := 0;
    node := ifx json_array(result).count then json_array(result)[0] else null;

    while json_is_object(node) {
        depth += 1;
        node = json_get(node, "parent");
    }

    check("selection range chain", depth >= 3, result);

    result = request(server, "textDocument/documentLink", document_params(MAIN));
    links_entities := false;
    links_basic := false;

    for json_array(result) {
        target := json_string(json_get(it, "target"));
        if ends_with(target, "entities.jai") {
            links_entities = true;
        }

        if contains(target, "Basic/module.jai") {
            links_basic = true;
        }
    }

    check("document links", links_entities && links_basic, result);

    target := location_target(json_items(position_request("textDocument/typeDefinition", at(MAIN, "world := make_world"))));
    check("type definition", target.found && target.line == line_of(MAIN, "World :: struct"), target);
}

first_item :: (method: string, position: Position) -> *yyjson_val {
    result := position_request(method, position);
    if json_array(result).count == 0 {
        return null;
    }

    return json_array(result)[0];
}

// Call and type hierarchy, features we don't support.
test_actions :: () {
    capabilities := json_get(server.init_result, "capabilities");
    check("no formatting support", !json_get(capabilities, "documentFormattingProvider") && !json_get(capabilities, "documentRangeFormattingProvider"), capabilities);
    check("no code actions and code lens", !json_get(capabilities, "codeActionProvider") && !json_get(capabilities, "codeLensProvider"), capabilities);
    check("no inlay hints", !json_get(capabilities, "inlayHintProvider"), capabilities);

    item := first_item("textDocument/prepareCallHierarchy", at(MAIN, "make_world :: "));
    check("prepare call hierarchy", json_string(json_get(item, "name")) == "make_world", item);

    if json_is_object(item) {
        incoming := request(server, "callHierarchy/incomingCalls", tprint("{\"item\":%}", json_text(item)));
        first_caller := ifx json_array(incoming).count then json_string(json_get(json_array(incoming)[0], "from", "name")) else "";
        check("incoming calls", first_caller == "main", incoming);
    }

    item = first_item("textDocument/prepareCallHierarchy", at(MAIN, "main :: "));
    if json_is_object(item) {
        outgoing := request(server, "callHierarchy/outgoingCalls", tprint("{\"item\":%}", json_text(item)));
        names: [..]string;
        names.allocator = temp;

        for json_array(outgoing) {
            array_add(*names, json_string(json_get(it, "to", "name")));
        }

        check("outgoing calls", has_all(names, "make_world", "spawn_entity", "print"), names);
    } else {
        check("outgoing calls", false, "no item");
    }

    item = first_item("textDocument/prepareTypeHierarchy", at(ENTITIES, "Entity :: struct"));
    check("prepare type hierarchy", json_string(json_get(item, "name")) == "Entity", item);

    if json_is_object(item) {
        supertypes := request(server, "typeHierarchy/supertypes", tprint("{\"item\":%}", json_text(item)));
        first_name := ifx json_array(supertypes).count then json_string(json_get(json_array(supertypes)[0], "name")) else "";
        check("supertypes", first_name == "Base", supertypes);
    }

    item = first_item("textDocument/prepareTypeHierarchy", at(ENTITIES, "Base :: struct"));
    if json_is_object(item) {
        subtypes := request(server, "typeHierarchy/subtypes", tprint("{\"item\":%}", json_text(item)));
        first_name := ifx json_array(subtypes).count then json_string(json_get(json_array(subtypes)[0], "name")) else "";
        check("subtypes", first_name == "Entity", subtypes);
    }
}

test_diagnostics :: () {
    // Only compiler reports errors. While typing we publish nothing for broken code, unused or undeclared names.
    broken := tprint("%/src/broken.jai", WORKSPACE);
    open_document(server, broken, "foo :: () {\n    unused_value := 5;\n    x := 1 + missing_thing;\n    y := struct\n}\n");
    params, found := wait_diagnostics(server, {uri_suffix="broken.jai"}, 1_500);
    check("no diagnostics of our own", !found || json_array(json_get(params, "diagnostics")).count == 0, params);

    new_path := tprint("%/src/game/entities.jai", WORKSPACE);
    result := request(server, "workspace/willRenameFiles", tprint("{\"files\":[{\"oldUri\":%,\"newUri\":%}]}", json_quote(path_to_uri(ENTITIES)), json_quote(path_to_uri(new_path))));
    updates_load := false;

    for json_array(json_get(result, "changes", path_to_uri(MAIN))) {
        if json_string(json_get(it, "newText")) == "game/entities.jai" {
            updates_load = true;
        }
    }

    check("will rename updates #load", updates_load, result);
}
