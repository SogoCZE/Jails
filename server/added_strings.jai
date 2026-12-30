// !! Very experimental feature !!

ADDED_STRINGS_PREFIX :: ".added_strings_w";
ADDED_STRINGS_WORKSPACE_PREFIX :: "// Workspace: ";

Inserted_AST_Kind :: enum u8 {
    INSERT;
    BUILD_STRING;
}

Insert_Location :: struct {
    path: string;
    line: int;
}

Inserted_AST_Chunk :: struct {
    kind: Inserted_AST_Kind;
    root: *Block;
    insert_location: Insert_Location;
    file: string;
    workspace: string;
    range: Range;
    text: string;
    instances: int;
    syntax_errors: bool;
}

Added_Strings_File :: struct {
    path: string;
    workspace: string;
    text: string;
}

// Owned by the main thread (context.server.added_ast), replaced as a whole after each successful run...
Added_AST :: struct {
    pool: Pool;
    generation: int;
    files: [..]Added_Strings_File;
    chunks: [..]*Inserted_AST_Chunk;
    chunks_by_insert_path: Table(string, [..]*Inserted_AST_Chunk);
}

inserted_chunks_at :: (path: string, line: int) -> []*Inserted_AST_Chunk {
    chunks := inserted_chunks_in_file(path);

    low := 0;
    high := chunks.count;

    while low < high {
        middle := (low + high) / 2;
        if chunks[middle].insert_location.line < line {
            low = middle + 1;
        } else {
            high = middle;
        }
    }

    end := low;

    while end < chunks.count && chunks[end].insert_location.line == line {
        end += 1;
    }

    return array_view(chunks, low, end - low);
}

inserted_chunks_in_file :: (path: string) -> []*Inserted_AST_Chunk {
    added := context.server.added_ast;
    if !added {
        return [];
    }

    list := table_find_pointer(*added.chunks_by_insert_path, path);
    if !list {
        return [];
    }

    return list.*;
}

INSERTED_HOVER_MAX_CHUNKS :: 5;

write_inserted_code_hover :: (builder: *String_Builder, path: string, line: int) {
    chunks := inserted_chunks_at(path, line);

    if chunks.count == 0 {
        append(builder, "\n\n---\n\n_No generated code from the last successful compiler run._");
        return;
    }

    shown := min(chunks.count, INSERTED_HOVER_MAX_CHUNKS);

    for i: 0..shown-1 {
        chunk := chunks[i];
        append(builder, "\n\n---\n\n**Generated code**");

        if chunks.count > 1 {
            print_to_builder(builder, ", variant % of %", i + 1, chunks.count);
        }

        if chunk.instances > 1 {
            print_to_builder(builder, ", % instances", chunk.instances);
        }

        print_to_builder(builder, " in %\n\n", inserted_code_link(chunk));
        markdown_code_block(builder, chunk.text);
    }

    if chunks.count > shown {
        print_to_builder(builder, "\n\n% more variants are not shown.", chunks.count - shown);
    }
}

inserted_code_link :: (chunk: *Inserted_AST_Chunk) -> string {
    line := chunk.range.start.line + 1;
    return tprint("[`%:%`](%#L%)", path_filename(chunk.file), line, path_to_uri(chunk.file), line);
}

collect_added_strings :: (settings: *Compiler_Settings, target_path: string, run_start: Apollo_Time) -> [..]Added_Strings_Text {
    Visit :: struct {
        since: Apollo_Time;
        list: [..]Added_Strings_Text;
    }

    visit: Visit;
    visit.since = run_start - seconds_to_apollo(2);

    visit_file :: (info: *File_Visit_Info, visit: *Visit) {
        name := info.short_name;
        if !begins_with(name, ADDED_STRINGS_PREFIX) || !ends_with(name, ".jai") {
            return;
        }

        modification_time, _, ok := file_modtime_and_size(info.full_name);
        if !ok || modification_time < visit.since {
            return;
        }

        text, read_ok := read_entire_file(info.full_name, log_errors=false);
        if !read_ok {
            return;
        }

        array_add(*visit.list, {copy_string(info.full_name), text});
    }

    directory := added_strings_directory(settings, target_path);
    if directory_exists(directory) {
        visit_files(directory, false, *visit, visit_file);
    }

    quick_sort(visit.list, (a: Added_Strings_Text, b: Added_Strings_Text) -> int { return compare(a.path, b.path); });

    return visit.list;
}

added_strings_directory :: (settings: *Compiler_Settings, target_path: string) -> string {
    if settings.intermediate_path.count > 0 {
        return settings.intermediate_path;
    }

    return tprint("%/.build", path_directory(target_path));
}

rebuild_added_ast :: () {
    texts: [..]Added_Strings_Text;
    texts.allocator = temp;

    for target: active_build_targets() {
        array_add(*texts, ..target.added_strings);
    }

    start := current_time_monotonic();

    added := build_added_ast(texts);
    old := context.server.added_ast;
    added.generation = ifx old then old.generation + 1 else 1;
    context.server.added_ast = added;
    free_added_ast(old);

    instances := 0;

    for added.chunks {
        instances += it.instances;
    }

    log("Inserted code: % chunks (% generated) from % files in % ms.", added.chunks.count, instances, added.files.count, format_ms(milliseconds_since(start)));
}

build_added_ast :: (texts: []Added_Strings_Text) -> *Added_AST {
    added := New(Added_AST);
    set_allocators(*added.pool, context.default_allocator);

    allocator := pool_allocator(*added.pool);
    added.files.allocator = allocator;
    added.chunks.allocator = allocator;
    added.chunks_by_insert_path.allocator = allocator;

    seen: Table(string, *Inserted_AST_Chunk);
    seen.allocator = temp;

    for texts {
        add_added_strings_file(added, it.path, it.text, *seen);
    }

    for list: added.chunks_by_insert_path {
        for i: 1..list.count-1 {
            chunk := list[i];
            j := i;

            while j > 0 && list[j - 1].insert_location.line > chunk.insert_location.line {
                list[j] = list[j - 1];
                j -= 1;
            }

            list[j] = chunk;
        }
    }

    return added;
}

free_added_ast :: (added: *Added_AST) {
    if !added {
        return;
    }

    release(*added.pool);
    free(added);
}

Added_Strings_Header :: struct {
    prefix: string;
    kind: Inserted_AST_Kind;
}

ADDED_STRINGS_HEADERS :: Added_Strings_Header.[
    {"// #insert text. Generated from ", .INSERT},
    {"// String added via add_build_string() from ", .BUILD_STRING},
    {"// String added via add_build_string_scoped_by_message() from ", .BUILD_STRING},
];

parse_added_strings_header :: (line: string) -> kind: Inserted_AST_Kind, location: Insert_Location, ok: bool {
    for header: ADDED_STRINGS_HEADERS {
        if !begins_with(line, header.prefix) {
            continue;
        }

        rest := slice(line, header.prefix.count, line.count - header.prefix.count);
        if !ends_with(rest, ".") {
            break;
        }

        rest.count -= 1;

        colon := find_index_from_right(rest, #char ":");
        if colon <= 0 {
            break;
        }

        number, number_ok := string_to_int(slice(rest, colon + 1, rest.count - colon - 1));
        if !number_ok || number < 1 {
            break;
        }

        location: Insert_Location;
        location.path = normalize_compiler_path(slice(rest, 0, colon), context.server.project_root);
        location.line = number - 1;
        return header.kind, location, true;
    }

    return .INSERT, {}, false;
}

add_added_strings_file :: (added: *Added_AST, path: string, source: string, seen: *Table(string, *Inserted_AST_Chunk)) {
    push_allocator(pool_allocator(*added.pool));

    file: Added_Strings_File;
    file.path = copy_string(normalize_compiler_path(path, context.server.project_root));
    file.text = copy_string(source);
    normalize_newlines(*file.text);

    text := file.text;

    line_starts: [..]int;
    line_starts.allocator = temp;
    compute_line_starts(text, *line_starts);

    first_line := line_in_text(text, line_starts, 0);
    if begins_with(first_line, ADDED_STRINGS_WORKSPACE_PREFIX) {
        file.workspace = slice(first_line, ADDED_STRINGS_WORKSPACE_PREFIX.count, first_line.count - ADDED_STRINGS_WORKSPACE_PREFIX.count);
    }

    Header :: struct {
        kind: Inserted_AST_Kind;
        location: Insert_Location;
        line: int;
    }

    headers: [..]Header;
    headers.allocator = temp;

    line := 0;

    while line + 2 < line_starts.count {
        if line_in_text(text, line_starts, line) == "//" && line_in_text(text, line_starts, line + 2) == "//" {
            kind, location, ok := parse_added_strings_header(line_in_text(text, line_starts, line + 1));
            if ok {
                array_add(*headers, {kind, location, line});
                line += 3;
                continue;
            }
        }

        line += 1;
    }

    for header, header_index: headers {
        first := header.line + 3;
        last := ifx header_index + 1 < headers.count then headers[header_index + 1].line else line_starts.count;

        while last > first && trim(line_in_text(text, line_starts, last - 1)).count == 0 {
            last -= 1;
        }

        range: Range;
        start_offset := text.count;
        end_offset := text.count;

        if first < line_starts.count {
            range.start = {first, 0};
            range.end = range.start;
            start_offset = line_starts[first];
            end_offset = start_offset;
        } else {
            range.start = offset_position(line_starts, text.count);
            range.end = range.start;
        }

        if last > first {
            last_line := line_in_text(text, line_starts, last - 1);
            range.end = {last - 1, last_line.count};
            end_offset = line_starts[last - 1] + last_line.count;
        }

        chunk_text := slice(text, start_offset, end_offset - start_offset);

        key := tprint("%|%|%|%", header.kind, header.location.path, header.location.line, chunk_text);
        found, existing := table_find(seen, key);
        if found {
            existing.instances += 1;
            continue;
        }

        chunk := New(Inserted_AST_Chunk);
        chunk.kind = header.kind;
        chunk.insert_location.path = copy_string(header.location.path);
        chunk.insert_location.line = header.location.line;
        chunk.file = file.path;
        chunk.workspace = file.workspace;
        chunk.range = range;
        chunk.text = chunk_text;
        chunk.instances = 1;
        parse_inserted_chunk(chunk);

        table_add(seen, key, chunk);
        array_add(*added.chunks, chunk);

        list, list_added := find_or_add(*added.chunks_by_insert_path, chunk.insert_location.path);
        if list_added {
            list.allocator = context.allocator;
        }

        array_add(list, chunk);
    }

    array_add(*added.files, file);
}

offset_position :: (line_starts: []int, offset: int) -> Position {
    line := line_starts.count - 1;
    return {line, offset - line_starts[line]};
}

parse_inserted_chunk :: (chunk: *Inserted_AST_Chunk) {
    root := New(Block);
    root.location.file = chunk.file;
    root.location.l0 = chunk.range.start.line;
    root.location.c0 = chunk.range.start.character;
    root.location.l1 = chunk.range.end.line;
    root.location.c1 = chunk.range.end.character;

    members, lexer := parse_text(chunk.text, chunk.file, null, root, {chunk.range.start.line, 0});
    root.members = members;
    chunk.root = root;
    chunk.syntax_errors = lexer.has_syntax_errors;
}

Inserted_Chunk_Info :: struct {
    kind: string;
    insertPath: string;
    insertLine: int;
    file: string;
    workspace: string;
    startLine: int;
    endLine: int;
    instances: int;
    syntaxErrors: bool;
    parentsOk: bool;
    names: []string;
}

Inserted_Chunks_Info :: struct {
    generation: int;
    chunks: []Inserted_Chunk_Info;
}

inserted_chunks_info :: () -> Inserted_Chunks_Info {
    result: Inserted_Chunks_Info;

    added := context.server.added_ast;
    if !added {
        return result;
    }

    result.generation = added.generation;

    chunks: [..]Inserted_Chunk_Info;
    chunks.allocator = temp;

    for chunk: added.chunks {
        info: Inserted_Chunk_Info;
        info.kind = tprint("%", chunk.kind);
        info.insertPath = chunk.insert_location.path;
        info.insertLine = chunk.insert_location.line;
        info.file = chunk.file;
        info.workspace = chunk.workspace;
        info.startLine = chunk.range.start.line;
        info.endLine = chunk.range.end.line;
        info.instances = chunk.instances;
        info.syntaxErrors = chunk.syntax_errors;
        info.parentsOk = true;

        names: [..]string;
        names.allocator = temp;

        for member: chunk.root.members {
            if member.parent != chunk.root {
                info.parentsOk = false;
            }

            if member.kind == .DECLARATION {
                array_add(*names, member.(*Declaration).name);
            }
        }

        info.names = names;
        array_add(*chunks, info);
    }

    result.chunks = chunks;
    return result;
}
