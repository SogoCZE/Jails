Client :: struct {
    process: Process;
    running: bool;
    exit_code: s64;

    workspace: string;
    next_id := 1;

    input: [..]u8;
    output: [..]u8;
    flushing: bool;
    stderr_lines: [..]string;
    stderr_partial: String_Builder;

    responses: Table(s64, Message);
    notifications: [..]Message;
    unmatched_errors: int;

    init_result: *yyjson_val;
}

Message :: struct {
    body: string;
    document: JSON_Document;
    json: *yyjson_val;
}

DEFAULT_TIMEOUT_MS :: 5_000;

DEFAULT_CAPABILITIES :: #string JSON
{
    "general": {"positionEncodings": ["utf-16"]},
    "textDocument": {
        "completion": {"completionItem": {"snippetSupport": true, "labelDetailsSupport": true}},
        "hover": {"contentFormat": ["markdown", "plaintext"]},
        "documentSymbol": {"hierarchicalDocumentSymbolSupport": true},
        "publishDiagnostics": {"relatedInformation": true}
    },
    "workspace": {"didChangeWatchedFiles": {"dynamicRegistration": true}},
    "window": {"workDoneProgress": true}
}
JSON

start_client :: (workspace: string, init_options := "{}", extra_args: []string = [], process_id := 0) -> *Client {
    client := New(Client);
    client.workspace = copy_string(get_absolute_path(workspace));

    args: [..]string;
    array_add(*args, server_path(), "-test_commands");

    for extra_args {
        array_add(*args, it);
    }

    if !create_process(*client.process, ..args, capture_and_return_output=true) {
        log_error("Could not start the server: %", server_path());
        return null;
    }

    client.running = true;

    process_id_json := ifx process_id then tprint("%", process_id) else "null";

    params := tprint(#string JSON
{"processId": %4, "rootUri": %1, "capabilities": %2, "initializationOptions": %3, "clientInfo": {"name": "jails-tests"}}
JSON, json_quote(path_to_uri(client.workspace)), DEFAULT_CAPABILITIES, init_options, process_id_json);

    result, error := request(client, "initialize", params, timeout_ms=20_000);
    if error {
        log_error("initialize failed: %", error);
        stop_client(client);
        return null;
    }

    client.init_result = result;
    notify(client, "initialized", "{}");
    return client;
}

stop_client :: (client: *Client) {
    if client.running {
        _, error := request(client, "shutdown", "null", timeout_ms=3_000);
        if !error {
            notify(client, "exit", "null");
        }

        exited := wait_for_exit(client, 3_000);
        if !exited {
            kill_process(*client.process);
            wait_for_exit(client, 1_000);
        }
    }

    deinit(*client.process);
}

wait_for_exit :: (client: *Client, timeout_ms: int) -> bool {
    if !client.running {
        return true;
    }

    ok, result := get_process_result(*client.process, timeout_ms);
    if !ok || result.type == .EXITED || result.type == .SIGNALED {
        client.running = false;
        client.exit_code = result.exit_code;
        return true;
    }

    return false;
}

is_alive :: (client: *Client) -> bool {
    if !client.running {
        return false;
    }

    return !wait_for_exit(client, 0);
}

request :: (client: *Client, method: string, params: string, timeout_ms := DEFAULT_TIMEOUT_MS) -> *yyjson_val, error: string {
    id := send_request(client, method, params);
    result, error := wait_response(client, id, method, timeout_ms);
    return result, error;
}

send_request :: (client: *Client, method: string, params: string) -> id: int {
    id := client.next_id;
    client.next_id += 1;

    send(client, tprint("{\"jsonrpc\":\"2.0\",\"id\":%,\"method\":%,\"params\":%}", id, json_quote(method), params));
    return id;
}

wait_response :: (client: *Client, id: int, method := "request", timeout_ms := DEFAULT_TIMEOUT_MS) -> *yyjson_val, error: string {
    errors_before := client.unmatched_errors;
    deadline := seconds_since_init() + timeout_ms / 1000.0;

    while true {
        if client.unmatched_errors != errors_before {
            return null, tprint("% was rejected as invalid JSON", method);
        }

        found, message := table_find(*client.responses, id);
        if found {
            table_remove(*client.responses, id);

            error := json_get(message.json, "error");
            if !json_is_null(error) {
                return null, tprint("% failed: %", method, json_text(error));
            }

            return json_get(message.json, "result"), "";
        }

        remaining := deadline - seconds_since_init();
        if remaining <= 0 {
            return null, tprint("% timed out", method);
        }

        if !pump(client, min(cast(int) (remaining * 1000), 200)) {
            return null, tprint("server died (exit %) during %:\n%", client.exit_code, method, last_stderr_lines(client, 50));
        }
    }

    return null, "";
}

notify :: (client: *Client, method: string, params: string) {
    send(client, tprint("{\"jsonrpc\":\"2.0\",\"method\":%,\"params\":%}", json_quote(method), params));
}

Diagnostics_Filter :: struct {
    uri_suffix: string;
    source: string;
    require_empty: bool;
}

wait_diagnostics :: (client: *Client, filter: Diagnostics_Filter, timeout_ms := DEFAULT_TIMEOUT_MS) -> params: *yyjson_val, found: bool {
    accepts :: (params: *yyjson_val, filter: Diagnostics_Filter) -> bool {
        if filter.uri_suffix && !ends_with(json_string(json_get(params, "uri")), filter.uri_suffix) {
            return false;
        }

        diagnostics := json_array(json_get(params, "diagnostics"));
        if filter.require_empty && diagnostics.count > 0 {
            return false;
        }

        if filter.source {
            for diagnostics {
                if json_string(json_get(it, "source")) == filter.source {
                    return true;
                }
            }

            return false;
        }

        return true;
    }

    deadline := seconds_since_init() + timeout_ms / 1000.0;

    while true {
        for client.notifications {
            if json_string(json_get(it.json, "method")) != "textDocument/publishDiagnostics" {
                continue;
            }

            params := json_get(it.json, "params");
            if !accepts(params, filter) {
                continue;
            }

            array_ordered_remove_by_index(*client.notifications, it_index);
            return params, true;
        }

        remaining := deadline - seconds_since_init();
        if remaining <= 0 {
            return null, false;
        }

        if !pump(client, min(cast(int) (remaining * 1000), 200)) {
            return null, false;
        }
    }

    return null, false;
}

clear_notifications :: (client: *Client) {
    for client.notifications {
        free(it.body);
        json_free(it.document);
    }

    array_reset_keeping_memory(*client.notifications);
}

notifications_of :: (client: *Client, method: string) -> [..]*yyjson_val {
    result: [..]*yyjson_val;
    result.allocator = temp;

    for client.notifications {
        if json_string(json_get(it.json, "method")) == method {
            array_add(*result, json_get(it.json, "params"));
        }
    }

    return result;
}

log_messages :: (client: *Client) -> [..]string {
    result: [..]string;
    result.allocator = temp;

    for notifications_of(client, "window/logMessage") {
        array_add(*result, json_string(json_get(it, "message")));
    }

    return result;
}

wait_until :: (client: *Client, condition: Code, timeout_ms: int) -> bool #expand {
    deadline := seconds_since_init() + timeout_ms / 1000.0;
    done := false;

    while !done {
        done = #insert condition;
        if !done && (seconds_since_init() > deadline || !pump(client, 100)) {
            break;
        }
    }

    return done;
}

open_document :: (client: *Client, path: string, text: string) {
    notify(client, "textDocument/didOpen", tprint("{\"textDocument\":{\"uri\":%,\"languageId\":\"jai\",\"version\":1,\"text\":%}}", json_quote(path_to_uri(path)), json_quote(text)));
}

open_document :: (client: *Client, path: string) {
    text, ok := read_entire_file(path);
    assert(ok, "Can't read %", path);
    open_document(client, path, text);
}

change_document :: (client: *Client, path: string, text: string, version: int) {
    notify(client, "textDocument/didChange", tprint("{\"textDocument\":{\"uri\":%,\"version\":%},\"contentChanges\":[{\"text\":%}]}", json_quote(path_to_uri(path)), version, json_quote(text)));
}

document_params :: (path: string) -> string {
    return tprint("{\"textDocument\":{\"uri\":%}}", json_quote(path_to_uri(path)));
}

position_params :: (path: string, line: int, character: int, extra := "") -> string {
    params := tprint("{\"textDocument\":{\"uri\":%},\"position\":{\"line\":%,\"character\":%}", json_quote(path_to_uri(path)), line, character);
    if extra {
        return tprint("%,%}", params, extra);
    }

    return tprint("%}", params);
}

range_json :: (start_line: int, start_character: int, end_line: int, end_character: int) -> string {
    return tprint("{\"start\":{\"line\":%,\"character\":%},\"end\":{\"line\":%,\"character\":%}}", start_line, start_character, end_line, end_character);
}

position_request :: (client: *Client, method: string, path: string, line: int, character: int, extra := "") -> *yyjson_val, error: string {
    result, error := request(client, method, position_params(path, line, character, extra));
    return result, error;
}

server_path :: () -> string {
    #if OS == .WINDOWS {
        return tprint("%/bin/jails.exe", repository_root());
    } else {
        return tprint("%/bin/jails", repository_root());
    }
}

repository_root :: () -> string {
    executable_directory := trim_right(path_strip_filename(get_path_of_running_executable()), "/\\");
    return normalize_test_path(trim_right(path_strip_filename(executable_directory), "/\\"));
}

normalize_test_path :: (path: string) -> string {
    normalized := copy_string(path,, temp);

    for i: 0..normalized.count-1 {
        if normalized[i] == #char "\\" {
            normalized[i] = #char "/";
        }
    }

    if has_drive_letter(normalized) && normalized[0] >= #char "A" && normalized[0] <= #char "Z" {
        normalized[0] = normalized[0] - #char "A" + #char "a";
    }

    return normalized;
}

has_drive_letter :: (path: string) -> bool {
    return path.count >= 2 && path[1] == #char ":";
}

path_to_uri :: (path: string) -> string {
    normalized := normalize_test_path(path);

    if has_drive_letter(normalized) {
        return tprint("file:///%1%2%3", slice(normalized, 0, 1), "%3A", slice(normalized, 2, normalized.count - 2));
    }

    return tprint("file://%", normalized);
}

uri_to_path :: (uri: string) -> string {
    path := uri;
    if begins_with(path, "file://") {
        advance(*path, "file://".count);
    }

    path = percent_decode(path);

    if path.count >= 3 && path[0] == #char "/" && path[2] == #char ":" {
        advance(*path);
    }

    return normalize_test_path(path);
}

percent_decode :: (text: string) -> string {
    builder: String_Builder;
    builder.allocator = temp;

    i := 0;

    while i < text.count {
        if text[i] == #char "%" && i + 2 < text.count {
            high := hex_digit_value(text[i+1]);
            low := hex_digit_value(text[i+2]);
            if high >= 0 && low >= 0 {
                append(*builder, cast(u8) (high * 16 + low));
                i += 3;
                continue;
            }
        }

        append(*builder, text[i]);
        i += 1;
    }

    return builder_to_string(*builder,, temp);
}

hex_digit_value :: (char: u8) -> int {
    if char >= #char "0" && char <= #char "9" {
        return char - #char "0";
    }

    if char >= #char "a" && char <= #char "f" {
        return char - #char "a" + 10;
    }

    if char >= #char "A" && char <= #char "F" {
        return char - #char "A" + 10;
    }

    return -1;
}

json_has :: (value: *yyjson_val, key: string) -> bool {
    return json_get(value, key) != null;
}

json_array :: (value: *yyjson_val) -> []*yyjson_val {
    return json_array_items(value,, temp);
}

json_values :: (value: *yyjson_val) -> []*yyjson_val {
    return json_object_values(value,, temp);
}

json_items :: (value: *yyjson_val) -> []*yyjson_val {
    if json_is_array(value) {
        return json_array(value);
    }

    return json_array(json_get(value, "items"));
}

json_text :: (value: *yyjson_val) -> string {
    return json_value_text(value,, temp);
}

json_position_before :: (left: *yyjson_val, right: *yyjson_val) -> bool {
    left_line := json_int(json_get(left, "line"));
    right_line := json_int(json_get(right, "line"));
    if left_line != right_line {
        return left_line < right_line;
    }

    return json_int(json_get(left, "character")) < json_int(json_get(right, "character"));
}

first_invalid_symbol :: (symbols: []*yyjson_val) -> *yyjson_val {
    for symbols {
        range := json_get(it, "range");
        selection := json_get(it, "selectionRange");

        starts_before := json_position_before(json_get(selection, "start"), json_get(range, "start"));
        ends_after := json_position_before(json_get(range, "end"), json_get(selection, "end"));
        reversed := json_position_before(json_get(selection, "end"), json_get(selection, "start"));
        if starts_before || ends_after || reversed {
            return it;
        }

        invalid := first_invalid_symbol(json_array(json_get(it, "children")));
        if invalid {
            return invalid;
        }
    }

    return null;
}

json_quote :: (text: string) -> string {
    _, json_str := json_write(text,, temp);
    return json_str;
}

send :: (client: *Client, body: string) {
    if !client.running {
        return;
    }

    header := tprint("Content-Length: %\r\n\r\n", body.count);
    array_add(*client.output, ..cast([]u8) header);
    array_add(*client.output, ..cast([]u8) body);

    if client.flushing {
        return;
    }

    client.flushing = true;
    defer client.flushing = false;

    while client.output.count > 0 {
        ok, written := write_to_process(*client.process, client.output);
        if !ok || written <= 0 {
            if !is_alive(client) {
                array_reset_keeping_memory(*client.output);
                return;
            }

            pump(client, 1);
            continue;
        }

        remaining := client.output.count - written;
        if remaining > 0 {
            memcpy(client.output.data, client.output.data + written, remaining);
        }

        client.output.count = remaining;
    }
}

pump :: (client: *Client, timeout_ms: int) -> bool {
    output_buffer: [65536]u8;
    error_buffer: [16384]u8;

    ok, output_bytes, error_bytes := read_from_process(*client.process, output_buffer, error_buffer, timeout_ms);

    if output_bytes > 0 {
        old_count := client.input.count;
        array_resize(*client.input, old_count + output_bytes, initialize=false);
        memcpy(client.input.data + old_count, output_buffer.data, output_bytes);
        dispatch_messages(client);
    }

    if error_bytes > 0 {
        collect_stderr(client, to_string(error_buffer.data, error_bytes));
    }

    if !ok || (client.process.output.eof && output_bytes == 0) {
        wait_for_exit(client, 1000);
        return false;
    }

    return true;
}

dispatch_messages :: (client: *Client) {
    while true {
        text := to_string(client.input.data, client.input.count);

        header_end := find_index_from_left(text, "\r\n\r\n");
        if header_end < 0 {
            return;
        }

        content_length := -1;

        for line: split(slice(text, 0, header_end), "\r\n",, temp) {
            colon := find_index_from_left(line, #char ":");
            if colon < 0 {
                continue;
            }

            if to_lower_copy(trim(slice(line, 0, colon)),, temp) == "content-length" {
                content_length = string_to_int(trim(slice(line, colon + 1, line.count - colon - 1)));
            }
        }

        body_start := header_end + 4;
        if content_length < 0 || text.count < body_start + content_length {
            return;
        }

        body := copy_string(slice(text, body_start, content_length));

        consumed := body_start + content_length;
        remaining := client.input.count - consumed;
        if remaining > 0 {
            memcpy(client.input.data, client.input.data + consumed, remaining);
        }

        client.input.count = remaining;

        handle_message(client, body);
    }
}

handle_message :: (client: *Client, body: string) {
    message: Message;
    message.body = body;

    ok: bool;
    ok, message.document = json_parse_document(body);
    message.json = message.document.root;
    if !ok {
        log_error("Invalid JSON from the server: %", body);
        free(body);
        return;
    }

    has_method := json_has(message.json, "method");
    has_id := json_has(message.json, "id");

    if has_method && has_id {
        send(client, tprint("{\"jsonrpc\":\"2.0\",\"id\":%,\"result\":null}", json_text(json_get(message.json, "id"))));
    }

    if has_id && !has_method {
        id := json_get(message.json, "id");
        if json_is_null(id) {
            log_error("Error response without id: %", body);
            client.unmatched_errors += 1;
            return;
        }

        table_set(*client.responses, json_int(id), message);
    } else {
        array_add(*client.notifications, message);
    }
}

collect_stderr :: (client: *Client, text: string) {
    MAX_LINES :: 200;

    remaining := text;

    while remaining.count > 0 {
        newline := find_index_from_left(remaining, #char "\n");
        if newline < 0 {
            append(*client.stderr_partial, remaining);
            return;
        }

        append(*client.stderr_partial, slice(remaining, 0, newline));
        array_add(*client.stderr_lines, builder_to_string(*client.stderr_partial));

        if client.stderr_lines.count > MAX_LINES {
            free(client.stderr_lines[0]);
            array_ordered_remove_by_index(*client.stderr_lines, 0);
        }

        advance(*remaining, newline + 1);
    }
}

last_stderr_lines :: (client: *Client, count: int) -> string {
    builder: String_Builder;
    builder.allocator = temp;

    start := max(0, client.stderr_lines.count - count);

    for i: start..client.stderr_lines.count-1 {
        append(*builder, client.stderr_lines[i]);
        append(*builder, "\n");
    }

    return builder_to_string(*builder,, temp);
}

find_position :: (path: string, needle: string, occurrence := 0) -> line: int, character: int {
    text := file_text(path);
    count := 0;

    for line, line_index: split(text, "\n",, temp) {
        start := 0;

        while true {
            index := find_index_from_left(slice(line, start, line.count - start), needle);
            if index < 0 {
                break;
            }

            index += start;

            if count == occurrence {
                return line_index, index;
            }

            count += 1;
            start = index + 1;
        }
    }

    assert(false, "'%' not found in %", needle, path);
    return -1, -1;
}

line_of :: (path: string, needle: string, occurrence := 0) -> int {
    line := find_position(path, needle, occurrence);
    return line;
}

file_text :: (path: string) -> string {
    text, ok := read_entire_file(path,, temp);
    assert(ok, "Can't read %", path);
    return text;
}

#import "Basic";
#import "String";
#import "File";
#import "File_Utilities";
#import "Hash_Table";
#import "Process";
#import "System";
#import "yyjson";
