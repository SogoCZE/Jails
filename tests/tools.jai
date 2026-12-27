// Fuzz

// Random edits like typing and requests on random positions. At the end server text must match ours.
run_fuzz :: (workspace: string, file: string, iterations: int, seed: u64) -> success: bool {
    SNIPPETS :: string.[
        ".", "(", ")", "{", "}", "[", "]", ",", ";", ":", "::", ":=", "=", "\"", "#", "@", "*", ".*", "..",
        "xx ", "cast(", "if ", "for ", "while ", "case ", "#if ", "#import \"", "#load \"", "struct {", "enum {",
        "foo", "it.", "context.", "$T", "->", "`", "/*", "*/", "//", "\n", "\t", "  ", "é", "日本", "🙂", "0x", "1.5",
    ];

    METHODS :: string.[
        "textDocument/hover", "textDocument/definition", "textDocument/completion", "textDocument/signatureHelp",
        "textDocument/documentHighlight", "textDocument/typeDefinition", "textDocument/references",
        "textDocument/prepareRename", "textDocument/implementation",
    ];

    DOCUMENT_METHODS :: string.[
        "textDocument/documentSymbol", "textDocument/semanticTokens/full", "textDocument/foldingRange",
        "textDocument/documentLink",
    ];

    random_seed(seed);

    path := copy_string(get_absolute_path(file)); // Must survive reset_temporary_storage()
    text, ok := read_entire_file(path);
    if !ok {
        print("Can't read %\n", path);
        return false;
    }

    client := start_client(workspace);
    if !client {
        return false;
    }

    open_document(client, path, text);
    uri := copy_string(path_to_uri(path));

    lines: [..]string;

    for split(replace(text, "\r\n", "\n"), "\n") {
        array_add(*lines, it);
    }

    random_position :: (lines: []string) -> line: int, character: int {
        line := random_index(lines.count);
        return line, random_index(utf16_length(lines[line]) + 1);
    }

    request_at :: (client: *Client, uri: string, method: string, line: int, character: int) -> alive: bool {
        extra := ifx method == "textDocument/references" then ",\"context\":{\"includeDeclaration\":true}" else "";
        params := tprint("{\"textDocument\":{\"uri\":%},\"position\":{\"line\":%,\"character\":%}%}", json_quote(uri), line, character, extra);
        _, error := request(client, method, params, timeout_ms=10_000);
        return !contains(error, "died");
    }

    send_edit :: (client: *Client, uri: string, version: int, start_line: int, start_character: int, end_line: int, end_character: int, new_text: string) {
        params := tprint("{\"textDocument\":{\"uri\":%,\"version\":%},\"contentChanges\":[{\"range\":%,\"text\":%}]}", json_quote(uri), version, range_json(start_line, start_character, end_line, end_character), json_quote(new_text));
        notify(client, "textDocument/didChange", params);
    }

    start_time := seconds_since_init();
    version := 1;
    errors := 0;

    for iteration: 0..iterations-1 {
        action := random_get_zero_to_one();

        if action < 0.45 {
            line, character := random_position(lines);
            snippet := SNIPPETS[random_index(SNIPPETS.count)];

            version += 1;
            send_edit(client, uri, version, line, character, line, character, snippet);
            apply_edit(*lines, line, character, line, character, snippet);

            snippet_lines := split(snippet, "\n",, temp);
            last_part := snippet_lines[snippet_lines.count - 1];
            new_line := line + snippet_lines.count - 1;
            new_character := ifx snippet_lines.count == 1 then character + utf16_length(last_part) else utf16_length(last_part);

            if !request_at(client, uri, METHODS[random_index(METHODS.count)], new_line, new_character) {
                break;
            }
        } else if action < 0.65 {
            line, character := random_position(lines);
            END_LINE_OFFSETS :: int.[0, 0, 0, 1, 2];
            end_line := min(lines.count - 1, line + END_LINE_OFFSETS[random_index(END_LINE_OFFSETS.count)]);
            end_character: int;

            if end_line != line {
                end_character = random_index(utf16_length(lines[end_line]) + 1);
            } else {
                end_character = min(utf16_length(lines[line]), character + random_index(11));
            }

            version += 1;
            send_edit(client, uri, version, line, character, end_line, end_character, "");
            apply_edit(*lines, line, character, end_line, end_character, "");
        } else if action < 0.9 {
            line, character := random_position(lines);
            if !request_at(client, uri, METHODS[random_index(METHODS.count)], line, character) {
                break;
            }
        } else {
            method := DOCUMENT_METHODS[random_index(DOCUMENT_METHODS.count)];
            result := request(client, method, document_params(path), timeout_ms=10_000);

            if method == "textDocument/documentSymbol" {
                invalid := first_invalid_symbol(json_array(result));
                if invalid {
                    errors += 1;
                    print("INVALID SYMBOL at iteration %: %\n", iteration, json_text(invalid));
                }
            }
        }

        if !is_alive(client) {
            break;
        }

        clear_notifications(client);
        reset_temporary_storage();
    }

    if is_alive(client) {
        server_text := json_string(request(client, "workspace/executeCommand", tprint("{\"command\":\"jails.documentText\",\"arguments\":[%]}", json_quote(uri))));
        ours := join(..lines, "\n");
        if server_text != ours {
            errors += 1;
            print("TEXT MISMATCH\n");
            print_first_difference(ours, server_text);
        } else {
            print("text in sync\n");
        }
    } else {
        errors += 1;
        print("ERROR: server died\n%", last_stderr_lines(client, 40));
    }

    alive := is_alive(client);
    print("iterations=% seed=% alive=% time=%s\n", iterations, seed, alive, formatFloat(seconds_since_init() - start_time, trailing_width=1, zero_removal=.NO));
    stop_client(client);

    return errors == 0;
}

apply_edit :: (lines: *[..]string, start_line: int, start_character: int, end_line: int, end_character: int, new_text: string) {
    start_text := lines.*[start_line];
    end_text := lines.*[end_line];
    before := slice(start_text, 0, utf16_to_byte_index(start_text, start_character));
    end_index := utf16_to_byte_index(end_text, end_character);
    after := slice(end_text, end_index, end_text.count - end_index);

    replacement := split(join(before, new_text, after), "\n");

    result: [..]string;

    for i: 0..start_line-1 {
        array_add(*result, lines.*[i]);
    }

    for replacement {
        array_add(*result, it);
    }

    for i: end_line+1..lines.count-1 {
        array_add(*result, lines.*[i]);
    }

    array_free(lines.*);
    lines.* = result;
}

print_first_difference :: (expected: string, actual: string) {
    expected_lines := split(expected, "\n",, temp);
    actual_lines := split(actual, "\n",, temp);

    for i: 0..max(expected_lines.count, actual_lines.count)-1 {
        left := ifx i < expected_lines.count then expected_lines[i] else "<missing>";
        right := ifx i < actual_lines.count then actual_lines[i] else "<missing>";
        if left == right {
            continue;
        }

        print("line %:\n- %\n+ %\n", i + 1, left, right);
        return;
    }
}

/* Stress */

run_stress :: (workspace: string, files: []string, samples: int, log_file: string) -> success: bool {
    Timing_Sample :: struct {
        milliseconds: float64;
        key: string;
        label: string;
    }

    Stress :: struct {
        client: *Client;
        timings: Table(string, [..]float64);
        slow: [..]Timing_Sample;
    }

    timed :: (stress: *Stress, method: string, params: string, label := "", key := "") -> *yyjson_val {
        start := seconds_since_init();
        result, error := request(stress.client, method, params, timeout_ms=10_000);
        elapsed := (seconds_since_init() - start) * 1000;

        timing_key := ifx key then key else method;
        values := find_or_add(*stress.timings, timing_key);
        array_add(values, elapsed);

        if elapsed > 300 {
            array_add(*stress.slow, {elapsed, timing_key, copy_string(label)});
        }

        return result;
    }

    random_seed(1);

    server_args: [..]string;

    if log_file {
        write_entire_file(log_file, ""); // get_absolute_path() works only with existing files.
        array_add(*server_args, "-verbose", "-log_file", get_absolute_path(log_file));
    }

    stress: Stress;
    stress.client = start_client(workspace, extra_args=server_args);
    if !stress.client {
        return false;
    }

    print("initialized\n");

    for file: files {
        path := copy_string(get_absolute_path(file));
        text, ok := read_entire_file(path);
        if !ok {
            print("Can't read %\n", path);
            continue;
        }

        open_document(stress.client, path, text);
        document := document_params(path);
        lines := split(text, "\n");
        name := copy_string(path_filename(path));

        timed(*stress, "textDocument/documentSymbol", document, path);
        timed(*stress, "textDocument/semanticTokens/full", document, path);
        timed(*stress, "textDocument/foldingRange", document, path);
        timed(*stress, "textDocument/documentLink", document, path);

        positions := identifier_positions(lines);
        shuffle(positions);

        for position: array_view(positions, 0, min(samples, positions.count)) {
            params := position_params(path, position.line, position.character);
            label := tprint("%:%:%", name, position.line + 1, position.character);
            timed(*stress, "textDocument/hover", params, label);
            timed(*stress, "textDocument/definition", params, label);
            timed(*stress, "textDocument/signatureHelp", params, label);
            timed(*stress, "textDocument/completion", params, label);
            timed(*stress, "textDocument/documentHighlight", params, label);
            reset_temporary_storage();
        }

        for position: array_view(positions, 0, min(max(3, samples / 10), positions.count)) {
            params := position_params(path, position.line, position.character, "\"context\":{\"includeDeclaration\":true}");
            timed(*stress, "textDocument/references", params, tprint("%:%:%", name, position.line + 1, position.character));
        }

        for position: array_view(positions, 0, min(samples / 3, positions.count)) {
            line := lines[position.line];
            end := position.identifier_end;

            edited_line := join(slice(line, 0, end), ".", slice(line, end, line.count - end),, temp);

            builder: String_Builder;
            builder.allocator = temp;

            for lines {
                append(*builder, ifx it_index == position.line then edited_line else it);

                if it_index < lines.count - 1 {
                    append(*builder, "\n");
                }
            }

            change_document(stress.client, path, builder_to_string(*builder,, temp), 1000 + position.line);

            timed(*stress, "textDocument/semanticTokens/full", document, path, key="semanticTokens(after change)");
            timed(*stress, "textDocument/completion", position_params(path, position.line, end + 1), tprint("%:%", name, position.line + 1), key="completion(dot)");

            if it_index < 5 {
                change_document(stress.client, path, text, 2000 + position.line);
                reference := positions[it_index];
                params := position_params(path, reference.line, reference.character, "\"context\":{\"includeDeclaration\":true}");
                timed(*stress, "textDocument/references", params, tprint("%:%:%", name, reference.line + 1, reference.character), key="references(after change)");
            }
            clear_notifications(stress.client);
            reset_temporary_storage();
        }

        change_document(stress.client, path, text, 5000);
        print("done %\n", path);
    }

    alive := is_alive(stress.client);
    print("server alive: %\n", alive);

    if !alive {
        print("%", last_stderr_lines(stress.client, 60));
    }

    stop_client(stress.client);

    print("\n");
    keys: [..]string;

    for stress.timings {
        array_add(*keys, it_index);
    }

    quick_sort(keys, (a: string, b: string) -> s64 { return compare(a, b); });

    for key: keys {
        values := table_find_pointer(*stress.timings, key);
        quick_sort(values.*, (a: float64, b: float64) -> s64 { return ifx a < b then -1 else ifx a > b then 1 else 0; });

        sum: float64;

        for values.* {
            sum += it;
        }

        p95 := values.*[max(0, cast(int) (values.count * 0.95) - 1)];

        print("% n=% avg=%ms p95=%ms max=%ms\n",
            pad_right(key, 40),
            formatInt(values.count, minimum_digits=4, padding=#char " "),
            format_milliseconds(sum / values.count), format_milliseconds(p95), format_milliseconds(values.*[values.count - 1]));
    }

    if stress.slow.count > 0 {
        quick_sort(stress.slow, (a: Timing_Sample, b: Timing_Sample) -> s64 { return ifx a.milliseconds > b.milliseconds then -1 else ifx a.milliseconds < b.milliseconds then 1 else 0; });
        print("\nslowest:\n");

        for array_view(stress.slow, 0, min(15, stress.slow.count)) {
            print("  %ms % %\n", format_milliseconds(it.milliseconds), it.key, it.label);
        }
    }

    return alive;
}

format_milliseconds :: (value: float64) -> string {
    return tprint("%", formatFloat(value, width=7, trailing_width=1, zero_removal=.NO));
}

Identifier_Position :: struct {
    line: int;
    character: int;       // One past the first character (inside the identifier).
    identifier_end: int;
}

identifier_positions :: (lines: []string) -> [..]Identifier_Position {
    positions: [..]Identifier_Position;

    for line, line_index: lines {
        i := 0;

        while i < line.count {
            if !is_identifier_start(line[i]) {
                i += 1;
                continue;
            }

            start := i;

            while i < line.count && is_identifier_char(line[i]) {
                i += 1;
            }

            array_add(*positions, {line_index, start + 1, i});
        }
    }

    return positions;
}

shuffle :: (values: []$T) {
    for < i: 1..values.count-1 {
        j := random_index(i + 1);
        values[i], values[j] = values[j], values[i];
    }
}

// Coverage

// Go to definition on every identifier token, reports the ones that don't resolve.
is_modifier :: (code: string, start: int, keywords: []string) -> bool {
    if start < 2 || code[start - 1] != #char "," {
        return false;
    }

    end := start - 1;
    begin := end;

    while begin > 0 && is_identifier_char(code[begin - 1]) {
        begin -= 1;
    }

    if begin == end {
        return false;
    }

    is_directive := begin > 0 && code[begin - 1] == #char "#";
    return is_directive || array_find(keywords, slice(code, begin, end - begin));
}

run_coverage :: (workspace: string, files: []string, show: int) -> success: bool {
    KEYWORDS :: string.[
        "if", "ifx", "then", "else", "case", "for", "while", "break", "continue", "remove", "return", "defer", "using",
        "struct", "union", "enum", "enum_flags", "cast", "xx", "inline", "no_inline", "push_context", "operator", "true",
        "false", "null", "interface",
    ];

    client := start_client(workspace);
    if !client {
        return false;
    }

    total := 0;
    resolved := 0;
    unresolved: Table(string, int);
    examples: Table(string, string);

    for file: files {
        path := copy_string(get_absolute_path(file));
        text, ok := read_entire_file(path);
        if !ok {
            print("Can't read %\n", path);
            continue;
        }

        open_document(client, path, text);
        lines := split(text, "\n");
        block_comment_depth := 0;

        for line, line_index: lines {
            code := strip_strings_and_line_comment(line);

            if contains(code, "/*") || block_comment_depth {
                block_comment_depth += count_occurrences(code, "/*") - count_occurrences(code, "*/");
                continue;
            }

            i := 0;

            while i < code.count {
                char := code[i];
                if !is_identifier_start(char) || (i > 0 && (is_identifier_char(code[i - 1]) || code[i - 1] == #char "#" || code[i - 1] == #char "@")) {
                    i += 1;
                    continue;
                }

                start := i;

                while i < code.count && is_identifier_char(code[i]) {
                    i += 1;
                }

                name := slice(code, start, i - start);

                if array_find(KEYWORDS, name) || is_modifier(code, start, KEYWORDS) {
                    continue;
                }

                total += 1;
                result := request(client, "textDocument/definition", position_params(path, line_index, start));
                if json_items(result).count > 0 {
                    resolved += 1;
                } else {
                    count := find_or_add(*unresolved, copy_string(name));
                    count.* += 1;

                    if !table_contains(*examples, name) {
                        table_add(*examples, copy_string(name), sprint("%:%: %", path_filename(path), line_index + 1, trim(line)));
                    }
                }
            }

            clear_notifications(client);
            reset_temporary_storage();
        }
    }

    stop_client(client);

    print("resolved %/% = %\%\n", resolved, total, formatFloat(100.0 * resolved / max(1, total), trailing_width=1, zero_removal=.NO));

    Unresolved_Name :: struct {
        name: string;
        count: int;
    }

    names: [..]Unresolved_Name;

    for unresolved {
        array_add(*names, {it_index, it});
    }

    quick_sort(names, (a: Unresolved_Name, b: Unresolved_Name) -> s64 { return b.count - a.count; });

    for array_view(names, 0, min(show, names.count)) {
        _, example := table_find(*examples, it.name);
        print("  % % %\n", formatInt(it.count, minimum_digits=4, padding=#char " "), pad_right(it.name, 30), example);
    }

    return true;
}

// Sizes and offsets shown in hover against the ones of the compiler, for every struct of a program.
run_layout :: (workspace: string, root: string, show: int, import_dir: string) -> success: bool {
    Counts :: struct {
        checked: int;
        known: int;
        wrong: int;
    }

    report :: (counts: Counts, name: string) {
        percent := formatFloat(100.0 * counts.known / max(1, counts.checked), trailing_width=1, zero_removal=.NO);
        print("% % checked, % known = %\%, % wrong\n", pad_right(name, 10), counts.checked, counts.known, percent, counts.wrong);
    }

    number_after :: (text: string, prefix: string) -> value: int, found: bool {
        index := find_index_from_left(text, prefix);
        if index < 0 {
            return 0, false;
        }

        value, ok := string_to_int(slice(text, index + prefix.count, text.count - index - prefix.count));
        return value, ok;
    }

    command: [..]string;
    array_add(*command, "jai", tprint("%/tests/layout_dump.jai", repository_root()), "-quiet");

    if import_dir {
        array_add(*command, "-import_dir", get_absolute_path(import_dir));
    }

    array_add(*command, "-", get_absolute_path(root));

    result, output, errors := run_command(..command, capture_and_return_output=true);
    if result.exit_code != 0 {
        print("The compiler failed on %:\n%\n%\n", root, output, errors);
        return false;
    }

    client := start_client(workspace);
    if !client {
        return false;
    }

    structs: Counts;
    polymorphs: Counts;
    members: Counts;
    unknown: [..]string;
    opened: Table(string, bool);

    path: string;
    struct_name: string;

    for line: split(output, "\n") {
        parts := split(line, "\t");
        is_struct := parts.count == 7 && parts[0] == "S";
        is_member := parts.count == 6 && parts[0] == "M";
        if !is_struct && !is_member {
            continue;
        }

        if is_struct {
            path = parts[1];
            struct_name = parts[6];

            if !table_contains(*opened, path) {
                table_add(*opened, path, true);
                open_document(client, path);
            }
        }

        position := ifx is_struct then array_view(parts, 2) else array_view(parts, 1);
        line_number := string_to_int(position[0]);
        if line_number == 0 {
            continue;
        }

        hover := request(client, "textDocument/hover", position_params(path, line_number - 1, string_to_int(position[1]) - 1));
        text := json_string(json_get(hover, "contents", "value"));
        where := tprint("%:% %", path, line_number, struct_name);

        if is_struct {
            counts := ifx parts[5] == "1" then *polymorphs else *structs;
            counts.checked += 1;

            size, found := number_after(text, "**Size:** ");
            if !found {
                if counts == *structs {
                    array_add(*unknown, copy_string(where));
                }

                continue;
            }

            counts.known += 1;

            if size != string_to_int(parts[4]) {
                counts.wrong += 1;
                print("WRONG %: size %, the compiler says %\n", where, size, parts[4]);
            }
        } else {
            members.checked += 1;

            offset, found := number_after(text, "**Offset:** ");
            size := number_after(text, "**Size:** ");
            if !found {
                continue;
            }

            members.known += 1;

            if offset != string_to_int(parts[3]) || size != string_to_int(parts[4]) {
                members.wrong += 1;
                print("WRONG %.%: offset % size %, the compiler says % and %\n", where, parts[5], offset, size, parts[3], parts[4]);
            }
        }

        clear_notifications(client);
    }

    stop_client(client);

    report(structs, "structs");
    report(polymorphs, "polymorphs");
    report(members, "members");

    for array_view(unknown, 0, min(show, unknown.count)) {
        print("  unknown %\n", it);
    }

    return structs.wrong + polymorphs.wrong + members.wrong == 0;
}

// Strings become spaces so columns stay the same.
strip_strings_and_line_comment :: (line: string) -> string {
    code := copy_string(line,, temp);

    i := 0;

    while i < code.count {
        if code[i] == #char "\"" {
            end := i + 1;

            while end < code.count && code[end] != #char "\"" {
                if code[end] == #char "\\" {
                    end += 1;
                }

                end += 1;
            }

            if end < code.count {
                for j: i..end {
                    code[j] = #char " ";
                }

                i = end + 1;
                continue;
            }
        }

        i += 1;
    }

    comment := find_index_from_left(code, "//");
    if comment >= 0 {
        code.count = comment;
    }

    return code;
}

count_occurrences :: (text: string, part: string) -> int {
    count := 0;
    remaining := text;

    while true {
        index := find_index_from_left(remaining, part);
        if index < 0 {
            return count;
        }

        count += 1;
        advance(*remaining, index + part.count);
    }

    return 0;
}

/* Text helpers */

pad_right :: (text: string, width: int) -> string {
    if text.count >= width {
        return text;
    }

    padded := talloc_string(width);
    memcpy(padded.data, text.data, text.count);

    for text.count..width-1 {
        padded[it] = #char " ";
    }

    return padded;
}

is_identifier_start :: (char: u8) -> bool {
    return (char >= #char "a" && char <= #char "z") || (char >= #char "A" && char <= #char "Z") || char == #char "_";
}

is_identifier_char :: (char: u8) -> bool {
    return is_identifier_start(char) || (char >= #char "0" && char <= #char "9");
}

random_index :: (count: int) -> int {
    if count <= 0 {
        return 0;
    }

    return cast(int) (random_get() % cast(u64) count);
}

utf16_length :: (text: string) -> int {
    length := 0;
    i := 0;

    while i < text.count {
        sequence := utf8_sequence_bytes(text[i]);
        length += ifx sequence == 4 then 2 else 1;
        i += sequence;
    }

    return length;
}

// Clamped to the end of the text
utf16_to_byte_index :: (text: string, column: int) -> int {
    units := 0;
    i := 0;

    while i < text.count {
        if units >= column {
            return i;
        }

        sequence := utf8_sequence_bytes(text[i]);
        units += ifx sequence == 4 then 2 else 1;
        i += sequence;
    }

    return text.count;
}

utf8_sequence_bytes :: (first_byte: u8) -> int {
    if first_byte < 0x80 {
        return 1;
    }

    if first_byte >= 0xF0 {
        return 4;
    }

    if first_byte >= 0xE0 {
        return 3;
    }

    if first_byte >= 0xC0 {
        return 2;
    }

    return 1;
}

#import "Random";
