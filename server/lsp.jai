Request :: struct {
    id: Raw_JSON_Value;
    has_id: bool;
    method: string;
    body: string;
}

request_client_refresh :: () {
    if context.server.client_semantic_tokens_refresh {
        lsp_send_request("workspace/semanticTokens/refresh");
    }
}

handle_ignore :: (request: *Request) {
    if request.has_id {
        lsp_respond_null(request.id);
    }
}

request_params :: (request: *Request, $T: Type) -> T, ok: bool {
    ok, message := json_parse(request.body, LSP_Params_Message(T),, temp);
    if !ok {
        log_error("Invalid params for %", request.method);
    }

    return message.params, ok;
}

lsp_send :: (message: $T) {
    _, body := json_write(message,, temp);
    rpc_write(body);
}

lsp_respond :: (id: Raw_JSON_Value, result: $T) {
    response: LSP_Response(T);
    response.id = id;
    response.result = result;
    lsp_send(response);
}

lsp_respond_null :: (id: Raw_JSON_Value) {
    lsp_respond(id, cast(*void) null);
}

lsp_respond_error :: (id: Raw_JSON_Value, code: LSP_Error_Codes, message: string) {
    response: LSP_Error_Response;
    response.id = id;
    response.error = {cast(s32) code, message};
    lsp_send(response);
}

lsp_notify :: (method: string, params: $T) {
    notification: LSP_Notification(T);
    notification.method = method;
    notification.params = params;
    lsp_send(notification);
}

lsp_send_request :: (method: string, params: $T) {
    request: LSP_Server_Request(T);
    request.id = next_request_id();
    request.method = method;
    request.params = params;
    lsp_send(request);
}

lsp_send_request :: (method: string) {
    request: LSP_Server_Request_Without_Params;
    request.id = next_request_id();
    request.method = method;
    lsp_send(request);
}

next_request_id :: () -> string {
    context.server.next_server_request_id += 1;
    return tprint("jails_%", context.server.next_server_request_id - 1);
}

Progress_State :: struct {
    lock: Mutex;
    supported: bool;
    counter: int;
    waiting_for: string;
    acknowledged: bool;
}

progress_state: Progress_State;

init_progress :: () {
    init(*progress_state.lock);
}

handle_client_response :: (id: Raw_JSON_Value) {
    ok, key := json_parse(id.json, string,, temp);
    if !ok || !begins_with(key, "jails_progress_") {
        return;
    }

    lock(*progress_state.lock);

    if key == progress_state.waiting_for {
        progress_state.acknowledged = true;
    }

    unlock(*progress_state.lock);
}

create_progress :: () -> string {
    lock(*progress_state.lock);
    if !progress_state.supported {
        unlock(*progress_state.lock);
        return "";
    }

    progress_state.counter += 1;
    token := sprint("jails_progress_%", progress_state.counter);
    progress_state.waiting_for = token;
    progress_state.acknowledged = false;
    unlock(*progress_state.lock);

    request: LSP_Server_Request(LSP_Work_Done_Progress_Create_Params);
    request.id = token;
    request.method = "window/workDoneProgress/create";
    request.params.token = token;
    lsp_send(request);

    acknowledged := false;

    for 1..50 {
        lock(*progress_state.lock);
        acknowledged = progress_state.acknowledged;
        unlock(*progress_state.lock);

        if acknowledged {
            break;
        }

        sleep_milliseconds(10);
    }

    lock(*progress_state.lock);
    progress_state.waiting_for = "";
    unlock(*progress_state.lock);

    if acknowledged {
        return token;
    }

    free(token);
    return "";
}

send_progress :: (token: string, kind: string, title: string, message: string) {
    if token.count == 0 {
        return;
    }

    params: LSP_Progress_Params;
    params.token = token;
    params.value.kind = kind;
    params.value.title = title;
    params.value.message = message;
    lsp_notify("$/progress", params);
}

Log_State :: struct {
    lock: Mutex;
    file: File;
    file_open: bool;
    verbose: bool;
    stdio_ready: bool;
}

log_state: Log_State;

init_logging :: (log_file_path: string, verbose: bool) {
    init(*log_state.lock);
    log_state.verbose = verbose;

    if log_file_path.count > 0 {
        handle, ok := file_open(log_file_path, for_writing=true, keep_existing_content=false);
        if ok {
            log_state.file = handle;
            log_state.file_open = true;
        }
    }
}

lsp_logger :: (message: string, data: *void, info: Log_Info) {
    text := message;
    if text.count > 0 && text[text.count-1] == #char "\n" {
        text.count -= 1;
    }

    type := 3;
    if info.common_flags & .ERROR {
        type = 1;
    } else if info.common_flags & .WARNING {
        type = 2;
    } else if info.common_flags & .VERBOSE_ONLY {
        type = 4;
    }

    if type == 4 && !log_state.verbose {
        return;
    }

    lock(*log_state.lock);
    defer unlock(*log_state.lock);

    if log_state.file_open {
        file_write(*log_state.file, text);
        file_write(*log_state.file, "\n");
        file_flush(log_state.file);
    }

    if !log_state.stdio_ready {
        return;
    }

    lsp_notify("window/logMessage", LSP_Log_Message_Params.{cast(LSP_Message_Type) type, text});
}

show_message :: (type: LSP_Message_Type, format: string, args: ..Any) {
    lsp_notify("window/showMessage", LSP_Log_Message_Params.{type, tprint(format, ..args)});
}

Position :: struct {
    line: int;
    character: int;
}

Range :: struct {
    start: Position;
    end: Position;
}

operator < :: (left: Position, right: Position) -> bool {
    if left.line != right.line {
        return left.line < right.line;
    }

    return left.character < right.character;
}

operator <= :: (left: Position, right: Position) -> bool {
    if left.line != right.line {
        return left.line < right.line;
    }

    return left.character <= right.character;
}

operator == :: (left: Position, right: Position) -> bool {
    return left.line == right.line && left.character == right.character;
}

range_contains :: (range: Range, position: Position) -> bool {
    return range.start <= position && position <= range.end;
}

range_contains_range :: (outer: Range, inner: Range) -> bool {
    return outer.start <= inner.start && inner.end <= outer.end;
}

to_lsp_position :: (file: *Source_File, position: Position) -> LSP_Position {
    return {position.line, byte_column_to_client(file, position.line, position.character)};
}

to_lsp_range :: (file: *Source_File, range: Range) -> LSP_Range {
    return {to_lsp_position(file, range.start), to_lsp_position(file, range.end)};
}

File_Edit :: struct {
    file: *Source_File;
    range: Range;
    text: string;
}

workspace_edit_of :: (edits: []File_Edit) -> LSP_Workspace_Edit {
    result: LSP_Workspace_Edit;
    result.changes.allocator = temp;

    for edits {
        file_edits, added := find_or_add(*result.changes, path_to_uri(it.file.path));
        if added {
            file_edits.allocator = temp;
        }

        array_add(file_edits, {to_lsp_range(it.file, it.range), it.text});
    }

    return result;
}

to_lsp_location :: (file: *Source_File, range: Range) -> LSP_Location {
    return {path_to_uri(file.path), to_lsp_range(file, range)};
}

read_position :: (file: *Source_File, lsp_position: LSP_Position) -> Position {
    position: Position;
    position.line = lsp_position.line;
    character := lsp_position.character;

    if file {
        count := line_count(file);
        if position.line < 0 {
            position.line = 0;
            character = 0;
        }

        if position.line >= count {
            position.line = max(0, count - 1);
            character = 1_000_000_000;
        }

        if character < 0 {
            character = 0;
        }
    }

    position.character = client_column_to_byte(file, position.line, character);
    if file {
        position.character = min(position.character, line_text(file, position.line).count);
    }

    return position;
}

read_range :: (file: *Source_File, range: LSP_Range) -> Range {
    return {read_position(file, range.start), read_position(file, range.end)};
}

has_uri_scheme :: (text: string) -> bool {
    colon := find_index_from_left(text, #char ":");
    if colon <= 1 {
        return false;
    }

    for i: 0..colon-1 {
        char := text[i];
        if !((char >= #char "a" && char <= #char "z") || (char >= #char "A" && char <= #char "Z") || char == #char "+" || char == #char "-" || char == #char ".") {
            return false;
        }
    }

    return true;
}

uri_to_path :: (uri: string) -> string {
    path := uri;
    if begins_with(path, "file://") {
        path = slice(path, 7, path.count - 7);
    } else if has_uri_scheme(path) {
        return copy_string(path,, temp);
    }

    decoded := percent_decode(path);

    #if OS == .WINDOWS {
        if decoded.count >= 3 && decoded[0] == #char "/" && decoded[2] == #char ":" {
            // file:///c:/foo -> /c:/foo -> c:/foo
            decoded = slice(decoded, 1, decoded.count - 1);
        } else if begins_with(uri, "file://") && decoded.count > 0 && decoded[0] != #char "/" {
            // file://server/share -> //server/share
            decoded = tprint("//%", decoded);
        }
    }

    return normalize_path(decoded);
}

path_to_uri :: (input_path: string) -> string {
    if has_uri_scheme(input_path) {
        return input_path;
    }

    path := trim(input_path);

    #if OS != .WINDOWS {
        if path.count > 0 && path[0] != #char "/" {
            path = tprint("/%", path);
        }
    }

    #if OS == .WINDOWS {
        prefix := ifx begins_with(path, "//") then "file:" else "file:///";
    } else {
        prefix := "file://";
    }

    HEX :: "0123456789ABCDEF";
    result := talloc_string(prefix.count + path.count * 3);
    memcpy(result.data, prefix.data, prefix.count);
    count := prefix.count;

    for i: 0..path.count-1 {
        char := path[i];
        is_safe := (char >= #char "a" && char <= #char "z") || (char >= #char "A" && char <= #char "Z") || (char >= #char "0" && char <= #char "9")
            || char == #char "/" || char == #char "-" || char == #char "_" || char == #char "." || char == #char "~";
        #if OS != .WINDOWS {
            if char == #char ":" {
                is_safe = true;
            }
        }

        if is_safe {
            result[count] = char;
            count += 1;
        } else {
            result[count] = #char "%";
            result[count + 1] = HEX[char >> 4];
            result[count + 2] = HEX[char & 0xF];
            count += 3;
        }
    }

    result.count = count;
    return result;
}

percent_decode :: (text: string) -> string {
    if !contains(text, #char "%") {
        return copy_string(text,, temp);
    }

    builder: String_Builder;
    builder.allocator = temp;

    i := 0;

    while i < text.count {
        char := text[i];
        if char == #char "%" && i + 2 < text.count {
            high := hex_digit_value(text[i+1]);
            low := hex_digit_value(text[i+2]);
            if high >= 0 && low >= 0 {
                append(*builder, cast(u8) (high * 16 + low));
                i += 3;
                continue;
            }
        }

        append(*builder, char);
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

// Result is in temp
normalize_path :: (path: string) -> string {
    if path.count == 0 {
        return "";
    }

    normalized := copy_string(path,, temp);
    path_overwrite_separators(normalized, #char "/");

    #if OS == .WINDOWS {
        if normalized.count >= 2 && normalized[1] == #char ":" && normalized[0] >= #char "A" && normalized[0] <= #char "Z" {
            normalized[0] = normalized[0] - #char "A" + #char "a";
        }
    }

    absolute := normalized.count > 0 && normalized[0] == #char "/";
    parts := split(normalized, "/",, temp);
    resolved: [..]string;
    resolved.allocator = temp;

    for part: parts {
        if part.count == 0 || part == "." {
            continue;
        }

        if part == ".." {
            if resolved.count > 0 && resolved[resolved.count-1] != ".." {
                resolved.count -= 1;
            } else if !absolute {
                array_add(*resolved, part);
            }

            continue;
        }

        array_add(*resolved, part);
    }

    joined := join(..resolved, separator="/",, temp);

    #if OS == .WINDOWS {
        if begins_with(normalized, "//") {
            return tprint("//%", joined);
        }
    }

    if absolute {
        return tprint("/%", joined);
    }

    return joined;
}

path_directory :: (path: string) -> string {
    index := find_index_from_right(path, #char "/");
    if index < 0 {
        return "";
    }

    if index == 0 {
        return "/";
    }

    return slice(path, 0, index);
}

path_join_normalized :: (base: string, relative: string) -> string {
    if relative.count > 0 && (relative[0] == #char "/" || (relative.count > 1 && relative[1] == #char ":")) {
        return normalize_path(relative);
    }

    return normalize_path(tprint("%/%", base, relative));
}
