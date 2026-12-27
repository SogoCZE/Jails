start_server :: (workspace: string, init_options := "{}", extra_args: []string = [], process_id := 0) -> bool {
    stop_own_server();

    client := start_client(workspace, init_options, extra_args, process_id);
    if !client {
        check(tprint("server starts in %", workspace), false);
        return false;
    }

    server = client;
    return true;
}

stop_own_server :: () {
    if server != shared_server {
        stop_client(server);
        server = shared_server;
    }
}

temporary_workspace :: (name: string) -> string {
    workspace := tprint("%/tests/.tmp/%", repository_root(), name);
    delete_directory(workspace);
    make_directory_if_it_does_not_exist(workspace, recursive=true);
    return workspace;
}

write_file :: (workspace: string, name: string, text: string) -> path: string {
    path := tprint("%/%", workspace, name);
    make_directory_if_it_does_not_exist(trim_right(path_strip_filename(path), "/"), recursive=true);
    write_entire_file(path, text);
    return path;
}

save_document :: (path: string, text: string) {
    write_entire_file(path, text);

    document_version += 1;
    change_document(server, path, text, document_version);
    notify(server, "textDocument/didSave", document_params(path));
}

execute_command :: (command: string, arguments := "") -> *yyjson_val {
    result := request(server, "workspace/executeCommand", tprint("{\"command\":%,\"arguments\":[%]}", json_quote(command), arguments));
    return result;
}

Position :: struct {
    path: string;
    line: int;
    character: int;
    has_cursor: bool;
}

at :: (path: string, needle: string, occurrence := 0) -> Position {
    text, cursor := split_cursor(needle);
    line, character := find_position(path, text, occurrence);
    return {path, line, character + max(cursor, 0), cursor >= 0};
}

split_cursor :: (marked: string) -> text: string, cursor: int {
    cursor := find_index_from_left(marked, #char "|");
    if cursor < 0 {
        return marked, -1;
    }

    return join(slice(marked, 0, cursor), slice(marked, cursor + 1, marked.count - cursor - 1),, temp), cursor;
}

position_request :: (method: string, position: Position, extra := "") -> *yyjson_val, error: string {
    result, error := position_request(server, method, position.path, position.line, position.character, extra);
    return result, error;
}

Spot :: struct {
    path: string;
    anchor: string;
}

Edit :: struct {
    #as using cursor: Position;
    original: string;
}

begin_edit :: (spot: Spot, typed: string) -> Edit {
    edit: Edit;
    edit.path = spot.path;
    edit.original = file_text(spot.path);

    text, cursor := split_cursor(typed);
    if cursor < 0 {
        cursor = text.count;
    }

    lines := split(edit.original, "\n",, temp);
    index := -1;

    for lines {
        if contains(it, spot.anchor) {
            index = it_index;
            break;
        }
    }

    assert(index >= 0, "'%' not found in %", spot.anchor, spot.path);

    anchor_line := lines[index];
    indent := slice(anchor_line, 0, anchor_line.count - trim_left(anchor_line).count);

    builder: String_Builder;
    builder.allocator = temp;

    for lines {
        if it_index == index {
            print_to_builder(*builder, "%1%2\n", indent, text);
        }

        append(*builder, it);

        if it_index < lines.count - 1 {
            append(*builder, "\n");
        }
    }

    document_version += 1;
    change_document(server, edit.path, builder_to_string(*builder,, temp), document_version);

    edit.line = index;
    edit.character = indent.count;

    for 0..cursor-1 {
        if text[it] == #char "\n" {
            edit.line += 1;
            edit.character = 0;
        } else {
            edit.character += 1;
        }
    }

    return edit;
}

end_edit :: (edit: Edit) {
    document_version += 1;
    change_document(server, edit.path, edit.original, document_version);
}

hover_text :: (position: Position) -> string {
    result := position_request("textDocument/hover", position);
    return json_string(json_get(result, "contents", "value"));
}

hover_text :: (spot: Spot, typed: string) -> string {
    edit := begin_edit(spot, typed);
    defer end_edit(edit);

    return hover_text(edit);
}

expect_hover :: (name: string, position: Position, wanted: ..string) {
    text := hover_text(position);
    ok := true;

    for wanted {
        missing := begins_with(it, "!");
        part := ifx missing then slice(it, 1, it.count - 1) else it;

        if contains(text, part) == missing {
            ok = false;
        }
    }

    check(name, ok, text);
}

Target :: struct {
    found: bool;
    path: string;
    line: int;
    character: int;
}

definition_target :: (position: Position) -> Target {
    result := position_request("textDocument/definition", position);
    return location_target(json_items(result));
}

definition_target :: (spot: Spot, name: string) -> Target {
    edit := begin_edit(spot, tprint("%;", name));
    defer end_edit(edit);

    on_last_letter := edit.cursor;
    on_last_letter.character -= 2;
    return definition_target(on_last_letter);
}

location_target :: (locations: []*yyjson_val) -> Target {
    if locations.count == 0 {
        return {};
    }

    location := locations[0];
    start := json_get(location, "range", "start");
    return {true, uri_to_path(json_string(json_get(location, "uri"))), json_int(json_get(start, "line")), json_int(json_get(start, "character"))};
}

target_text :: (target: Target) -> string {
    if !target.found {
        return "None";
    }

    return tprint("(%, %, %)", target.path, target.line, target.character);
}

target_line_text :: (target: Target) -> string {
    if !target.found {
        return "";
    }

    text, ok := read_entire_file(target.path,, temp);
    if !ok {
        return "";
    }

    lines := split(text, "\n",, temp);
    if target.line >= lines.count {
        return "";
    }

    return lines[target.line];
}

expect_definition :: (name: string, position: Position, declaration: Position) {
    target := definition_target(position);
    same_place := target.found && target.path == declaration.path && target.line == declaration.line;

    if declaration.has_cursor && target.character != declaration.character {
        same_place = false;
    }

    check(name, same_place, target);
}

expect_definition_in :: (name: string, position: Position, path_part: string, line_part := "") {
    target := definition_target(position);
    in_file := !path_part || contains(target.path, path_part);
    on_line := !line_part || contains(target_line_text(target), line_part);
    check(name, target.found && in_file && on_line, target);
}

expect_no_definition :: (name: string, position: Position) {
    target := definition_target(position);
    check(name, !target.found, target);
}

references_at :: (position: Position) -> [..]Target {
    result := position_request("textDocument/references", position, "\"context\":{\"includeDeclaration\":true}");

    targets: [..]Target;
    targets.allocator = temp;

    for json_array(result) {
        array_add(*targets, location_target([it]));
    }

    return targets;
}

change_settings :: (settings: string) {
    notify(server, "workspace/didChangeConfiguration", tprint("{\"settings\": %}", settings));
}

rename_edits :: (position: Position, new_name: string) -> edits: int, files: int, result: *yyjson_val {
    result := position_request("textDocument/rename", position, tprint("\"newName\":%", json_quote(new_name)));
    edits := 0;
    files := 0;

    for json_values(json_get(result, "changes")) {
        files += 1;
        edits += json_array(it).count;
    }

    return edits, files, result;
}

completion_items_at :: (position: Position) -> []*yyjson_val {
    result := position_request("textDocument/completion", position);
    return json_items(result);
}

completion_items :: (spot: Spot, typed: string) -> []*yyjson_val {
    edit := begin_edit(spot, typed);
    defer end_edit(edit);

    return completion_items_at(edit);
}

completion_labels :: (spot: Spot, typed: string) -> [..]string {
    return labels_of(completion_items(spot, typed));
}

completion_item :: (spot: Spot, typed: string, label: string) -> *yyjson_val {
    return item_labeled(completion_items(spot, typed), label);
}

item_labeled :: (items: []*yyjson_val, label: string, key := "label") -> *yyjson_val {
    for items {
        if json_string(json_get(it, key)) == label {
            return it;
        }
    }

    return null;
}

resolved_completion_item :: (spot: Spot, typed: string, label: string) -> resolved: *yyjson_val, item: *yyjson_val {
    edit := begin_edit(spot, typed);
    defer end_edit(edit);

    item := item_labeled(completion_items_at(edit), label);
    if !item {
        return null, null;
    }

    resolved := request(server, "completionItem/resolve", json_text(item));
    return resolved, item;
}

inserted_text :: (item: *yyjson_val) -> string {
    return json_string(json_get(item, "textEdit", "newText"), json_string(json_get(item, "insertText")));
}

label_detail :: (item: *yyjson_val) -> string {
    return json_string(json_get(item, "labelDetails", "detail"));
}

method_items :: (spot: Spot, typed: string) -> [..]*yyjson_val {
    METHOD_KIND :: 2;

    items: [..]*yyjson_val;
    items.allocator = temp;

    for completion_items(spot, typed) {
        if json_int(json_get(it, "kind")) == METHOD_KIND {
            array_add(*items, it);
        }
    }

    return items;
}

ranked_labels :: (spot: Spot, typed: string) -> [..]string {
    Ranked :: struct {
        sort_text: string;
        label: string;
    }

    items: [..]Ranked;
    items.allocator = temp;

    for completion_items(spot, typed) {
        label := json_string(json_get(it, "label"));
        array_add(*items, {json_string(json_get(it, "sortText"), label), label});
    }

    quick_sort(items, (a: Ranked, b: Ranked) -> s64 {
        result := compare(a.sort_text, b.sort_text);
        if result != 0 {
            return result;
        }

        return compare(a.label, b.label);
    });

    labels: [..]string;
    labels.allocator = temp;

    for items {
        array_add(*labels, it.label);
    }

    return labels;
}

ranked_before :: (labels: []string, first: string, second: string) -> bool {
    first_index := index_of(labels, first);
    second_index := index_of(labels, second);
    return first_index >= 0 && second_index >= 0 && first_index < second_index;
}

expect_completion :: (name: string, spot: Spot, typed: string, wanted: ..string) {
    labels := completion_labels(spot, typed);
    ok := true;

    for wanted {
        missing := begins_with(it, "!");
        label := ifx missing then slice(it, 1, it.count - 1) else it;

        if has(labels, label) == missing {
            ok = false;
        }
    }

    check(name, ok, labels);
}

expect_no_completion :: (name: string, spot: Spot, typed: string) {
    labels := completion_labels(spot, typed);
    check(name, labels.count == 0, labels);
}

labels_of :: (items: []*yyjson_val, key := "label") -> [..]string {
    labels: [..]string;
    labels.allocator = temp;

    for items {
        array_add(*labels, json_string(json_get(it, key)));
    }

    return labels;
}

has :: (values: []string, value: string) -> bool {
    return index_of(values, value) >= 0;
}

has_all :: (values: []string, wanted: ..string) -> bool {
    for wanted {
        if !has(values, it) {
            return false;
        }
    }

    return true;
}

index_of :: (values: []string, value: string) -> int {
    for values {
        if it == value {
            return it_index;
        }
    }

    return -1;
}

count_of :: (values: []string, value: string) -> int {
    count := 0;

    for values {
        if it == value {
            count += 1;
        }
    }

    return count;
}

list_text :: (values: []string, limit := 50) -> string {
    shown := values;
    if shown.count > limit {
        shown.count = limit;
    }

    return tprint("[%]", join(..shown, ", ",, temp));
}

signature_help_at :: (position: Position) -> *yyjson_val {
    result := position_request("textDocument/signatureHelp", position);
    return result;
}

signature_help :: (spot: Spot, typed: string) -> *yyjson_val {
    edit := begin_edit(spot, typed);
    defer end_edit(edit);

    return signature_help_at(edit);
}

signature_label_at :: (position: Position) -> string {
    return first_label(signature_help_at(position));
}

signature_count :: (result: *yyjson_val) -> int {
    return json_array(json_get(result, "signatures")).count;
}

first_label :: (result: *yyjson_val) -> string {
    signatures := json_array(json_get(result, "signatures"));
    if signatures.count == 0 {
        return "";
    }

    return json_string(json_get(signatures[0], "label"));
}

// Null without an active signature
active_signature :: (result: *yyjson_val) -> *yyjson_val {
    signatures := json_array(json_get(result, "signatures"));
    active := json_int(json_get(result, "activeSignature"));
    if active < 0 || active >= signatures.count {
        return null;
    }

    return signatures[active];
}

active_parameter :: (result: *yyjson_val) -> int {
    return json_int(json_get(active_signature(result), "activeParameter"), -1);
}

active_parameter_text :: (result: *yyjson_val) -> string {
    signature := active_signature(result);
    parameters := json_array(json_get(signature, "parameters"));
    index := active_parameter(result);
    if index < 0 || index >= parameters.count {
        return "";
    }

    offsets := json_array(json_get(parameters[index], "label"));
    start, end := json_int(offsets[0]), json_int(offsets[1]);
    return slice(json_string(json_get(signature, "label")), start, end - start);
}

Semantic_Token :: struct {
    text: string;
    type: string;
    modifiers: [..]string;
    line: int;
}

semantic_tokens :: (path: string) -> [..]Semantic_Token {
    result := request(server, "textDocument/semanticTokens/full", document_params(path));
    data := json_array(json_get(result, "data"));

    legend := json_get(server.init_result, "capabilities", "semanticTokensProvider", "legend");
    token_types := json_array(json_get(legend, "tokenTypes"));
    token_modifiers := json_array(json_get(legend, "tokenModifiers"));
    lines := split(file_text(path), "\n",, temp);

    tokens: [..]Semantic_Token;
    tokens.allocator = temp;

    line := 0;
    column := 0;

    for i: 0..data.count / 5 - 1 {
        delta_line := json_int(data[i * 5]);
        delta_column := json_int(data[i * 5 + 1]);
        length := json_int(data[i * 5 + 2]);
        type_index := json_int(data[i * 5 + 3]);
        modifier_bits := json_int(data[i * 5 + 4]);

        line += delta_line;
        column = ifx delta_line == 0 then column + delta_column else delta_column;

        token: Semantic_Token;
        token.modifiers.allocator = temp;
        token.line = line;
        token.type = json_string(token_types[type_index]);
        if line < lines.count && column + length <= lines[line].count {
            token.text = slice(lines[line], column, length);
        }

        for bit: 0..token_modifiers.count-1 {
            if modifier_bits & (1 << bit) {
                array_add(*token.modifiers, json_string(token_modifiers[bit]));
            }
        }

        array_add(*tokens, token);
    }

    return tokens;
}

find_token :: (tokens: []Semantic_Token, text: string, line := -1) -> Semantic_Token {
    for tokens {
        if it.text == text && (line < 0 || it.line == line) {
            return it;
        }
    }

    return {};
}

#import "Sort";
