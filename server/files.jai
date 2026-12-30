Visibility :: enum u8 {
    EXPORT; // Visible to importers of the module (and whole module)
    MODULE; // Visible in whole module but not exported
    FILE;
}

Top_Decl :: struct {
    decl: *Declaration;
    visibility: Visibility;
    active := true; // False when inside #if branch that we evaluated to false @Clenup
}

// Operator overload at top level isn't a declaration, so it has its own list
Top_Operator :: struct {
    overload: *Operator_Overload;
    visibility: Visibility;
    active := true;
}

Import_Info :: struct {
    node: *Directive_Import;
    decl: *Declaration; // Named import: Math :: #import "Math";
    visibility: Visibility;
    is_using: bool; // using Math :: #import "Math";
    using_node: *Using;
    path: string;
    path_generation: int; // Of the workspace when the path was found, see import_paths_changed()
    path_program: *Module;
    module: *Module;
    active: bool;
    scope: *Node; // Block of a local import (in a procedure), null at top level.
}

Load_Info :: struct {
    node: *Directive_Load;
    path: string;
    active: bool;
}

Using_Info :: struct {
    node: *Using;
    visibility: Visibility;
}

Scope_Decls :: struct {
    decls: [..]*Declaration;
    usings: [..]*Node; // Using / Directive_As nodes that bring names into this scope.
    imports: [..]*Import_Info; // Local plain #import, named and "using" ones are in decls and usings.
}

Synthetic_Kind :: enum u8 {
    NONE;
    ENUM_MEMBER;
    LOOP_VALUE;
    LOOP_INDEX;
    TYPE_PARAMETER;
    COMPOUND_ITEM;
    LAMBDA_ARGUMENT;
    BUILTIN_MEMBER;
}

Synthetic_Info :: struct {
    kind: Synthetic_Kind;
    owner: *Node; // For / Procedure / Compound_Declaration / Enum...
    index: int;
    source: *Node; // Original node (identifier) the declaration was made from
    implicit: bool; // it/it_index without a name in the source (then source is the iterator)
}

Parse_Data :: struct {
    tokens: []Token;
    comments: []Comment_Token;
    top_nodes: [..]*Node;
    all_nodes: [..]*Node;
    identifiers: [..]*Identifier;
    declarations: [..]*Declaration;

    scopes: Table(*Node, *Scope_Decls);
    synthetic: Table(*Declaration, Synthetic_Info);
    ident_decl: Table(*Identifier, *Declaration);
    compound_cache: Table(*Compound_Declaration, []*Declaration);

    name_hashes: []u32;
    name_hashes_ready: bool;

    top_decls: [..]Top_Decl;
    top_operators: [..]Top_Operator;
    imports: [..]Import_Info;
    loads: [..]Load_Info;
    usings: [..]Using_Info;
    add_contexts: [..]Top_Decl;
    scope_directives: [..]*Directive_Set_Scope;

    runs_code: bool; // Has a #run (used for detecting metaprograms... Kinda naive but for now its good enough)
    builds_programs: bool;
    has_main: bool;
}

Source_File :: struct {
    path: string;
    text: string;
    is_open: bool;
    in_workspace: bool;
    is_builtin: bool;

    line_starts: [..]int;

    pool: Pool;
    parsed: bool;

    using parsed_data: Parse_Data;

    module: *Module;
    in_more_modules: bool;
    graph_generation: int;
}

get_file :: (path: string) -> *Source_File {
    ok, file := table_find(*context.server.files_by_path, path);
    if ok {
        return file;
    }

    return null;
}

// Nodes keep the path string we gave to the lexer so we find the file by its pointer.
file_of_node :: (node: *Node) -> *Source_File {
    if !node {
        return null;
    }

    data := node.location.file.data;
    if !data {
        return null;
    }

    ok, file := table_find(*context.server.files_by_path_data, data);
    if ok {
        return file;
    }

    return get_file(node.location.file);
}

// Nodes of a parsed file (not temp snippet nodes) can be cached by address.
is_cacheable_node :: (node: *Node) -> bool {
    return table_contains(*context.server.files_by_path_data, node.location.file.data);
}

get_or_create_file :: (path: string) -> *Source_File {
    file := get_file(path);
    if file {
        return file;
    }

    file = New(Source_File);
    file.path = copy_string(path);
    set_allocators(*file.pool, context.default_allocator);
    rebuild_line_starts(file); // Position conversions need at least one line, even before text is loaded.
    table_add(*context.server.files_by_path, file.path, file);
    table_add(*context.server.files_by_path_data, file.path.data, file);
    array_add(*context.server.all_files, file);
    file.in_workspace = is_in_project(file.path);

    return file;
}

ensure_file_loaded :: (file: *Source_File) -> bool {
    if file.parsed {
        return true;
    }

    if file.is_open || file.text.count > 0 {
        parse_source_file(file);
        return true;
    }

    return reload_from_disk(file);
}

reload_from_disk :: (file: *Source_File, only_if_changed := false) -> bool {
    content, ok := read_entire_file(file.path, log_errors=false);
    if !ok {
        return false;
    }

    normalize_newlines(*content);

    if only_if_changed && content == file.text {
        free(content);
        return false;
    }

    set_file_text(file, content);
    parse_source_file(file);
    return true;
}

write_file_if_changed :: (path: string, text: string) -> bool {
    existing, ok := read_entire_file(path, log_errors=false,, temp);
    if ok && existing == text {
        return true;
    }

    if !make_directory_if_it_does_not_exist(path_directory(path), recursive=true) {
        return false;
    }

    return write_entire_file(path, text);
}

// True when the analysis changed
forget_file_on_disk :: (path: string) -> bool {
    file := get_file(path);
    changed := file && !file.is_open;

    if changed {
        reset_file_analysis(file);
        set_file_text(file, "");
        file.parsed = true;
    }

    clear_all_diagnostics(path);
    return changed;
}

// The path can be a directory too
forget_path_on_disk :: (path: string) {
    changed := forget_file_on_disk(path);

    for context.server.all_files {
        if is_inside_directory(it.path, path) {
            changed |= forget_file_on_disk(it.path);
        }
    }

    if changed {
        import_paths_changed();
    }
}

track_file :: (path: string) -> *Source_File {
    file := get_or_create_file(path);

    if is_in_project(path) {
        file.in_workspace = true;
        add_path_if_unique(*context.server.workspace_files, file.path);
    }

    return file;
}

load_file :: (path: string) -> *Source_File {
    existing := get_file(path);
    if existing && existing.parsed {
        return existing;
    }

    if !existing && !file_exists(path) {
        return null;
    }

    file := get_or_create_file(path);
    if !ensure_file_loaded(file) {
        return null;
    }

    return file;
}

// Takes ownership of the text
set_file_text :: (file: *Source_File, text: string) {
    replace_file_text(file, text);
    rebuild_line_starts(file);
}

// Line starts are up to the caller.
replace_file_text :: (file: *Source_File, text: string) {
    old_text := file.text;
    file.text = text;

    if old_text.data && old_text.data != text.data {
        free(old_text);
    }
}

normalize_newlines :: (text: *string) {
    // CRLF and lone \r to LF in place (clients count "\r\n" as one line break)
    buffer := text.*;
    count := 0;

    for i: 0..buffer.count-1 {
        char := buffer[i];
        if char == #char "\r" {
            if i + 1 < buffer.count && buffer[i+1] == #char "\n" {
                continue;
            }

            char = #char "\n";
        }

        buffer[count] = char;
        count += 1;
    }

    text.count = count;
}

is_in_project :: (path: string) -> bool {
    return is_inside_directory(path, context.server.project_root) && !is_excluded(path);
}

is_inside_directory :: (path: string, directory: string) -> bool {
    return directory.count > 0 && path.count > directory.count && begins_with(path, directory) && path[directory.count] == #char "/";
}

// Path of a file inside the directory, from that directory.
path_in_directory :: (path: string, directory: string) -> string {
    return slice(path, directory.count + 1, path.count - directory.count - 1);
}

rebuild_line_starts :: (file: *Source_File) {
    compute_line_starts(file.text, *file.line_starts);
}

compute_line_starts :: (text: string, out: *[..]int) {
    array_reset_keeping_memory(out);
    array_add(out, 0);

    for i: 0..text.count-1 {
        if text[i] == #char "\n" {
            array_add(out, i + 1);
        }
    }
}

line_in_text :: (text: string, line_starts: []int, line: int) -> string {
    if line < 0 || line >= line_starts.count {
        return "";
    }

    start := line_starts[line];
    end := ifx line + 1 < line_starts.count then line_starts[line + 1] - 1 else text.count;
    return slice(text, start, max(end, start) - start);
}

line_count :: (file: *Source_File) -> int {
    return file.line_starts.count;
}

line_text :: (file: *Source_File, line: int) -> string {
    return line_in_text(file.text, file.line_starts, line);
}

position_to_offset :: (file: *Source_File, position: Position) -> int {
    if position.line < 0 {
        return 0;
    }

    if position.line >= file.line_starts.count {
        return file.text.count;
    }

    text := line_text(file, position.line);
    column := clamp(position.character, 0, text.count);
    return file.line_starts[position.line] + column;
}

// Client encoding is UTF-16 by default.
byte_column_to_client :: (file: *Source_File, line: int, byte_column: int) -> int {
    if !file {
        return byte_column;
    }

    return client_column(line_text(file, line), byte_column, context.server.position_encoding_utf8);
}

client_column :: (text: string, byte_column: int, utf8: bool) -> int {
    return ifx utf8 then byte_column else utf16_column(text, byte_column);
}

utf16_column :: (text: string, byte_column: int) -> int {
    limit := clamp(byte_column, 0, text.count);
    units := 0;
    index := 0;

    while index < limit {
        bytes, char_units := utf8_sequence(text[index]);
        units += char_units;
        index += bytes;
    }

    return units + max(0, byte_column - text.count);
}

utf16_to_byte_column :: (text: string, utf16_column: int) -> int {
    units := 0;
    index := 0;

    while index < text.count && units < utf16_column {
        bytes, char_units := utf8_sequence(text[index]);
        units += char_units;
        index += bytes;
    }

    return min(index, text.count);
}

utf8_sequence :: (lead: u8) -> bytes: int, utf16_units: int {
    if lead >= 0xF0 {
        return 4, 2;
    }

    if lead >= 0xE0 {
        return 3, 1;
    }

    if lead >= 0xC0 {
        return 2, 1;
    }

    return 1, 1;
}

client_column_to_byte :: (file: *Source_File, line: int, client_column: int) -> int {
    if context.server.position_encoding_utf8 || !file {
        return client_column;
    }

    return utf16_to_byte_column(line_text(file, line), client_column);
}

apply_text_change :: (file: *Source_File, range: Range, new_text: string) {
    start := position_to_offset(file, range.start);
    end := position_to_offset(file, range.end);
    start_line := clamp(range.start.line, 0, line_count(file) - 1);
    end_line := clamp(range.end.line, 0, line_count(file) - 1);

    if end < start {
        start, end = end, start;
        start_line, end_line = end_line, start_line;
    }

    before := slice(file.text, 0, start);
    after := slice(file.text, end, file.text.count - end);

    inserted := copy_string(new_text,, temp);
    if ends_with(inserted, "\r") && begins_with(after, "\n") {
        inserted.count -= 1; // One line break with the \n after it
    }

    normalize_newlines(*inserted);

    replace_file_text(file, join(before, inserted, after));
    update_line_starts(file, start_line, end_line, start, inserted, inserted.count - (end - start));
}

update_line_starts :: (file: *Source_File, start_line: int, end_line: int, offset: int, inserted: string, size_change: int) {
    old_count := file.line_starts.count;
    added_lines := 0;

    for i: 0..inserted.count-1 {
        if inserted[i] == #char "\n" {
            added_lines += 1;
        }
    }

    line_change := added_lines - (end_line - start_line);

    if line_change > 0 {
        for 1..line_change {
            array_add(*file.line_starts, 0);
        }

        for < line: end_line + 1..old_count - 1 {
            file.line_starts[line + line_change] = file.line_starts[line] + size_change;
        }
    } else {
        for line: end_line + 1..old_count - 1 {
            file.line_starts[line + line_change] = file.line_starts[line] + size_change;
        }

        file.line_starts.count = old_count + line_change;
    }

    line := start_line;

    for i: 0..inserted.count-1 {
        if inserted[i] == #char "\n" {
            line += 1;
            file.line_starts[line] = offset + i + 1;
        }
    }
}

pool_allocator :: (pool: *Pool) -> Allocator {
    return {pool_allocator_proc, pool};
}

reset_file_analysis :: (file: *Source_File) {
    release(*file.pool);
    file.parsed_data = {};
    file.parsed = false;
}

is_identifier_byte :: (char: u8) -> bool {
    return (char >= #char "a" && char <= #char "z") || (char >= #char "A" && char <= #char "Z") || (char >= #char "0" && char <= #char "9") || char == #char "_" || char >= 0x80;
}

parse_noop_visit :: (node: *Node, data: *Source_File) {}

parse_source_file :: (file: *Source_File) {
    start := current_time_monotonic();
    defer context.server.message_timing.parse_ms += milliseconds_since(start);

    reset_file_analysis(file);

    {
        push_allocator(pool_allocator(*file.pool));

        nodes, lexer := parse_text(file.text, file.path, file);
        file.top_nodes = nodes;
        file.tokens = lexer.tokens;
        file.comments = lexer.comments;

        bind_file(file);
    }

    file.parsed = true;
}

parse_snippet :: (file: *Source_File, text: string, start: Position) -> []*Node {
    push_allocator(temp);

    nodes := parse_text(text, copy_string(file.path), file, start=start, continues_line=true);
    return nodes;
}

parse_text :: (text: string, path: string, user_data: *Source_File, parent: *Node = null, start := Position.{}, continues_line := false) -> [..]*Node, *Lexer {
    saved_logger := context.logger;
    context.logger = (message: string, data: *void, info: Log_Info) {};
    defer context.logger = saved_logger;

    lexer := New(Lexer);
    lexer.* = create_lexer(text, path);

    // Positions of the snippet are relative to start.
    shift :: (token: *Token, start: Position, continues_line: bool) {
        if continues_line && token.l0 == 0 {
            token.c0 += cast(s32) start.character;
        }

        if continues_line && token.l1 == 0 {
            token.c1 += cast(s32) start.character;
        }

        token.l0 += cast(s32) start.line;
        token.l1 += cast(s32) start.line;
    }

    for * lexer.tokens {
        shift(it, start, continues_line);
    }

    for * lexer.comments {
        shift(it, start, continues_line);
    }

    parser: Parser(*Source_File);
    parser.user_data = user_data;
    parser.node_visit = parse_noop_visit;
    parser.lexer = lexer;

    nodes: [..]*Node;

    while !end(lexer) {
        node := parse(*parser, parent);
        if node {
            array_add(*nodes, node);
        }
    }

    return nodes, lexer;
}

node_range :: (node: *Node) -> Range {
    return {{node.location.l0, node.location.c0}, {node.location.l1, node.location.c1}};
}

node_text :: (file: *Source_File, node: *Node) -> string {
    if !file || !node {
        return "";
    }

    return range_text(file, node_range(node));
}

range_text :: (file: *Source_File, range: Range) -> string {
    start := position_to_offset(file, range.start);
    end := position_to_offset(file, range.end);
    if end <= start {
        return "";
    }

    return slice(file.text, start, end - start);
}

starts_line :: (file: *Source_File, line: int, column: int) -> bool {
    text := line_text(file, line);
    return trim(slice(text, 0, min(column, text.count))).count == 0;
}

position_in_comment :: (file: *Source_File, position: Position) -> bool {
    for * file.comments {
        if position.line < it.l0 {
            break;
        }

        if !it.multiline {
            if position.line == it.l0 && position.character > it.c0 {
                return true;
            }

            continue;
        }

        start := Position.{it.l0, it.c0};
        end := Position.{it.l1, it.c1};
        if start < position && position < end {
            return true;
        }
    }

    return false;
}

// Line comments consume the newline, so their l1 is already the next line
comment_last_line :: (comment: *Comment_Token) -> int {
    if !comment.multiline {
        return comment.l0;
    }

    return comment.l1;
}
