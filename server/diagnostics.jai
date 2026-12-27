Client_Range :: struct {
    start_line, start_character, end_line, end_character: int;
}

Related_Info :: struct {
    uri: string;
    range: Client_Range;
    message: string;
}

Stored_Diagnostic :: struct {
    range: Client_Range;
    severity: LSP_Diagnostic_Severity;
    message: string;
    related: [..]Related_Info;
}

Diagnostic_Store :: struct {
    lock: Mutex;
    compiler: Table(string, Table(string, [..]Stored_Diagnostic)); // Build target -> file -> diagnostics
    related_information: bool;
}

diagnostic_store: Diagnostic_Store;

Compiler_Job :: struct {
    thread: Thread;
    wake: Semaphore;
    lock: Mutex;
    queue: [..]string;
    settings: Compiler_Settings;
    running: string;
    restart: bool;
    quit: bool;
    process: *Process;
    metaprogram_dir: string;

    finished: [..]Compiler_Run; // The main thread takes them
}

Compiler_Run :: struct {
    target: string;
    succeeded: bool;
    shadow_failed: bool;
    report: Build_Report;
    added_strings: [..]Added_Strings_Text; // Only of a successful run
}

Added_Strings_Text :: struct {
    path: string;
    text: string;
}

free_added_strings_texts :: (list: *[..]Added_Strings_Text) {
    for list.* {
        free(it.path);
        free(it.text);
    }

    array_reset(list);
}

// The thread can't see the server state so we copy what a compiler run needs.
Compiler_Settings :: struct {
    jai_executable: string;
    project_root: string;
    shadow_path: string;
    module_dirs: [..]string;
    intermediate_path: string;
    extra_arguments: [..]string;
    timeout_ms: int;
    position_encoding_utf8: bool;
}

compiler_settings_from_server :: () -> Compiler_Settings {
    server := context.server;

    settings: Compiler_Settings;
    settings.jai_executable = server.jai_executable;
    settings.project_root = server.project_root;
    settings.shadow_path = ensure_compiler_shadow();
    settings.intermediate_path = server.config.intermediate_path;
    settings.extra_arguments = server.config.extra_compiler_arguments;
    settings.timeout_ms = server.config.diagnostics_timeout_ms;
    settings.position_encoding_utf8 = server.position_encoding_utf8;

    // The compiler finds the other directories by itself (next to the compiled file, set by metaprogram).
    settings.module_dirs = project_module_dirs();

    return copy_compiler_settings(settings);
}

copy_compiler_settings :: (source: Compiler_Settings) -> Compiler_Settings {
    settings := source;
    settings.jai_executable = copy_string(source.jai_executable);
    settings.project_root = copy_string(source.project_root);
    settings.shadow_path = copy_string(source.shadow_path);
    settings.intermediate_path = copy_string(source.intermediate_path);
    settings.module_dirs = copy_strings(source.module_dirs);
    settings.extra_arguments = copy_strings(source.extra_arguments);

    return settings;
}

free_compiler_settings :: (settings: *Compiler_Settings) {
    free(settings.jai_executable);
    free(settings.project_root);
    free(settings.shadow_path);
    free(settings.intermediate_path);
    free_strings(*settings.module_dirs);
    free_strings(*settings.extra_arguments);
    settings.* = {};
}

compiler_job: Compiler_Job;

init_diagnostics :: () {
    init(*diagnostic_store.lock);
    init(*compiler_job.lock);
    init(*compiler_job.wake);
}

free_diagnostic :: (diagnostic: *Stored_Diagnostic) {
    free(diagnostic.message);

    for diagnostic.related {
        free(it.uri);
        free(it.message);
    }

    array_free(diagnostic.related);
}

free_diagnostics :: (list: *[..]Stored_Diagnostic) {
    for * list.* {
        free_diagnostic(it);
    }

    array_free(list.*);
}

clear_all_diagnostics :: (path: string) {
    lock(*diagnostic_store.lock);

    for * files: diagnostic_store.compiler {
        list := table_find_pointer(files, path);
        if list {
            free_diagnostics(list);
            zero_array(list);
        }
    }

    unlock(*diagnostic_store.lock);

    publish_diagnostics_for_path(path);
}

// The lock must be held...
clear_target_diagnostics_locked :: (target: string, paths: *[..]string) {
    files := table_find_pointer(*diagnostic_store.compiler, target);
    if !files {
        return;
    }

    for list, path: files.* {
        array_add_if_unique(paths, copy_string(path,, temp));
        copy := list;
        free_diagnostics(*copy);
        free(path);
    }

    deinit(files);
    files.* = {};
}

reset_compiler_diagnostics :: (target: string) {
    paths: [..]string;
    paths.allocator = temp;

    lock(*diagnostic_store.lock);
    clear_target_diagnostics_locked(target, *paths);
    unlock(*diagnostic_store.lock);

    for paths {
        publish_diagnostics_for_path(it);
    }
}

forget_compiler_diagnostics :: () {
    paths: [..]string;
    paths.allocator = temp;

    forgotten: [..]string;
    forgotten.allocator = temp;

    lock(*diagnostic_store.lock);

    for files, path: diagnostic_store.compiler {
        target := find_build_target(path);
        if !target || !target.active {
            array_add(*forgotten, path);
        }
    }

    for forgotten {
        clear_target_diagnostics_locked(it, *paths);
        table_remove(*diagnostic_store.compiler, it);
        free(it);
    }

    unlock(*diagnostic_store.lock);

    for paths {
        publish_diagnostics_for_path(it);
    }
}

same_diagnostic :: (stored: *Stored_Diagnostic, published: *LSP_Diagnostic) -> bool {
    if stored.severity != published.severity || stored.message != published.message {
        return false;
    }

    range := to_lsp_range(stored.range);
    start := published.range.start;
    end := published.range.end;

    return range.start.line == start.line && range.start.character == start.character && range.end.line == end.line && range.end.character == end.character;
}

publish_diagnostics_for_path :: (path: string) {
    diagnostics: [..]LSP_Diagnostic;
    diagnostics.allocator = temp;

    lock(*diagnostic_store.lock);
    {
        add_list :: (diagnostics: *[..]LSP_Diagnostic, list: *[..]Stored_Diagnostic) {
            for * stored: list.* {
                // File compiled in more programs has the same error from each of them.
                known := false;

                for * diagnostics.* {
                    if same_diagnostic(stored, it) {
                        known = true;
                        break;
                    }
                }

                if known {
                    continue;
                }

                diagnostic: LSP_Diagnostic;
                diagnostic.range = to_lsp_range(stored.range);
                diagnostic.severity = stored.severity;
                diagnostic.message = copy_string(stored.message,, temp);
                diagnostic.source = "jai";

                if stored.related.count > 0 && diagnostic_store.related_information {
                    diagnostic.relatedInformation.allocator = temp;

                    for related: stored.related {
                        information: LSP_Diagnostic_Related_Information;
                        information.location.uri = copy_string(related.uri,, temp);
                        information.location.range = to_lsp_range(related.range);
                        information.message = copy_string(related.message,, temp);
                        array_add(*diagnostic.relatedInformation, information);
                    }
                }

                array_add(diagnostics, diagnostic);
            }
        }

        for * files: diagnostic_store.compiler {
            list := table_find_pointer(files, path);
            if list {
                add_list(*diagnostics, list);
            }
        }
    }
    unlock(*diagnostic_store.lock);

    params: LSP_Publish_Diagnostics_Params;
    params.uri = path_to_uri(path);
    params.diagnostics = diagnostics;
    lsp_notify("textDocument/publishDiagnostics", params);
}

to_lsp_range :: (range: Client_Range) -> LSP_Range {
    return {{range.start_line, range.start_character}, {range.end_line, range.end_character}};
}

COMPILER_RUN_FINISHED :: "jails/compilerRunFinished";

enqueue_compiler_runs :: (targets: []*Build_Target) {
    if targets.count == 0 {
        return;
    }

    settings := compiler_settings_from_server();

    lock(*compiler_job.lock);
    free_compiler_settings(*compiler_job.settings);
    compiler_job.settings = settings;

    for < target: targets {
        target.requested_serial = context.server.diagnostics_serial;

        found, index := array_find(compiler_job.queue, target.path);
        if found {
            free(compiler_job.queue[index]);
            array_ordered_remove_by_index(*compiler_job.queue, index);
        }

        array_insert_at(*compiler_job.queue, copy_string(target.path), 0);

        if compiler_job.running == target.path {
            compiler_job.restart = true;

            if compiler_job.process {
                kill_process(compiler_job.process);
            }
        }
    }

    unlock(*compiler_job.lock);
    signal(*compiler_job.wake);
}

start_diagnostics_thread :: () {
    thread_init(*compiler_job.thread, compiler_thread_proc);
    thread_start(*compiler_job.thread);
}

stop_diagnostics_thread :: () {
    lock(*compiler_job.lock);
    compiler_job.quit = true;
    if compiler_job.process {
        kill_process(compiler_job.process);
    }

    unlock(*compiler_job.lock);
    signal(*compiler_job.wake);
}

compiler_thread_proc :: (thread: *Thread) -> s64 {
    context.logger = lsp_logger;

    while true {
        wait_for(*compiler_job.wake);

        while true {
            target: string;
            settings: Compiler_Settings;

            lock(*compiler_job.lock);
            quit := compiler_job.quit;

            if !quit && compiler_job.queue.count > 0 {
                target = compiler_job.queue[0];
                array_ordered_remove_by_index(*compiler_job.queue, 0);
                settings = copy_compiler_settings(compiler_job.settings);
                compiler_job.running = target;
                compiler_job.restart = false;
            }

            unlock(*compiler_job.lock);

            if quit {
                return 0;
            }

            if target.count == 0 {
                break;
            }

            run_compiler_diagnostics(*settings, target);

            lock(*compiler_job.lock);
            compiler_job.running = "";
            unlock(*compiler_job.lock);

            free(target);
            free_compiler_settings(*settings);
            reset_temporary_storage();
        }
    }

    return 0;
}

METAPROGRAM_SOURCE :: #string JAI_METAPROGRAM
// Generated by Jails. Disables output when the language server compiles the project for diagnostics.
Plugin :: struct {
    #as using base: Metaprogram_Plugin;
    intermediate_path: string;
}

get_plugin :: () -> *Metaprogram_Plugin {
    plugin := New(Plugin);
    plugin.init = init;
    plugin.before_intercept = before_intercept;
    plugin.add_source = add_source;
    plugin.shutdown = (plugin: *Metaprogram_Plugin) { free(plugin); };
    return plugin;
}

init :: (base: *Metaprogram_Plugin, options: []string) -> bool {
    if options.count > 0 {
        plugin := cast(*Plugin) base;
        plugin.intermediate_path = copy_string(options[0]);
    }

    return true;
}

before_intercept :: (base: *Metaprogram_Plugin, flags: *Intercept_Flags) {
    plugin := cast(*Plugin) base;

    options := get_build_options(plugin.workspace);
    options.output_type = .NO_OUTPUT;

    if plugin.intermediate_path.count > 0 {
        options.intermediate_path = plugin.intermediate_path;
    }

    set_build_options(options, plugin.workspace);
}

add_source :: (plugin: *Metaprogram_Plugin) {
    add_build_string("JAILS_DIAGNOSTICS_BUILD :: true;", plugin.workspace);
}

#import "Compiler";
#import "Basic";
JAI_METAPROGRAM

ensure_metaprogram :: () -> bool {
    if compiler_job.metaprogram_dir.count > 0 {
        return true;
    }

    for base: builtin_directories() {
        directory := tprint("%/metaprogram", base);

        if write_file_if_changed(tprint("%/jails_diagnostics.jai", directory), METAPROGRAM_SOURCE) {
            compiler_job.metaprogram_dir = copy_string(directory);
            return true;
        }
    }

    return false;
}

run_compiler :: (command: []string, working_directory: string, timeout_ms: int) -> Process_Result, output: string, error: string, timeout: bool {
    process: Process;

    if !create_process(*process, ..command, working_directory=working_directory, capture_and_return_output=true) {
        return {type=.FAILED_TO_LAUNCH}, "", "", false;
    }

    defer deinit(*process);

    lock(*compiler_job.lock);
    stop := compiler_job.quit || compiler_job.restart;
    if !stop {
        compiler_job.process = *process;
    }

    unlock(*compiler_job.lock);

    defer {
        lock(*compiler_job.lock);
        compiler_job.process = null;
        unlock(*compiler_job.lock);
    }

    if stop {
        kill_process(*process);
        return {type=.EXITED, exit_code=1}, "", "", false;
    }

    output_builder: String_Builder;
    output_builder.allocator = temp;
    error_builder: String_Builder;
    error_builder.allocator = temp;

    output_buffer: [4096]u8;
    error_buffer: [4096]u8;
    start := current_time_monotonic();
    timed_out := false;

    while !process.output.eof || !process.error.eof {
        ok, output_bytes, error_bytes := read_from_process(*process, output_buffer, error_buffer, timeout_ms=100);
        if output_bytes > 0 {
            append(*output_builder, output_buffer.data, output_bytes);
        }

        if error_bytes > 0 {
            append(*error_builder, error_buffer.data, error_bytes);
        }

        if !ok {
            break;
        }

        if timeout_ms >= 0 && to_milliseconds(current_time_monotonic() - start) > timeout_ms {
            timed_out = true;
            kill_process(*process);
            break;
        }
    }

    success, result := get_process_result(*process, timeout_ms=5000);
    if !success || result.type == .STILL_RUNNING {
        kill_process(*process);
        success, result = get_process_result(*process, timeout_ms=1000);
    }

    return result, builder_to_string(*output_builder,, temp), builder_to_string(*error_builder,, temp), timed_out;
}

post_compiler_run :: (run: Compiler_Run) {
    lock(*compiler_job.lock);
    array_add(*compiler_job.finished, run);
    unlock(*compiler_job.lock);

    rpc_post_notification(COMPILER_RUN_FINISHED);
}

run_compiler_diagnostics :: (settings: *Compiler_Settings, target: string) {
    run: Compiler_Run;
    run.target = copy_string(target);

    if !ensure_metaprogram() {
        log_error("Diagnostics: failed to create the metaprogram plugin.");
        post_compiler_run(run);
        return;
    }

    command: [..]string;
    command.allocator = temp;

    array_add(*command, settings.jai_executable);
    array_add(*command, target);
    array_add(*command, "-quiet");
    array_add(*command, "-no_color");

    #if CPU == .X64 {
        array_add(*command, "-x64");
    }

    if settings.shadow_path.count > 0 {
        array_add(*command, "-import_dir");
        array_add(*command, settings.shadow_path);
    }

    for settings.module_dirs {
        if !directory_exists(it) {
            continue;
        }

        array_add(*command, "-import_dir");
        array_add(*command, it);
    }

    for settings.extra_arguments {
        array_add(*command, it);
    }

    array_add(*command, "+jails_diagnostics");

    if settings.intermediate_path.count > 0 {
        array_add(*command, settings.intermediate_path);
    }
    array_add(*command, "---");
    array_add(*command, "import_dir");
    array_add(*command, compiler_job.metaprogram_dir);

    log("Running compiler diagnostics: %", command);
    start := current_time_monotonic();
    wall_start := current_time_consensus();

    token := create_progress();
    send_progress(token, "begin", "Jai", tprint("compiling %", path_filename(target)));

    reset_compiler_diagnostics(target);

    result, output, error, timeout := run_compiler(command, settings.project_root, settings.timeout_ms);

    elapsed := to_milliseconds(current_time_monotonic() - start);
    send_progress(token, "end", "", tprint("done in % ms", elapsed));

    if token.count > 0 {
        free(token);
    }

    lock(*compiler_job.lock);
    stopped := compiler_job.quit || compiler_job.restart;
    unlock(*compiler_job.lock);

    if stopped {
        free(run.target);
        return;
    }

    if timeout {
        log_error("Diagnostics: the compiler did not finish % within % ms.", target, settings.timeout_ms);
        post_compiler_run(run);
        return;
    }

    if result.type == .FAILED_TO_LAUNCH {
        log_error("Diagnostics: failed to launch the compiler %.", settings.jai_executable);
        post_compiler_run(run);
        return;
    }

    combined := tprint("%\n%", output, error);
    diagnostics := parse_compiler_output(combined, settings);
    log("Compiler finished % in % ms with exit code %, % diagnostics.", target, elapsed, result.exit_code, diagnostics.count);

    if result.exit_code != 0 && diagnostics.count == 0 {
        log_error("Diagnostics: compilation failed without a recognizable error:\n%", combined);
    }

    run.succeeded = result.type == .EXITED && result.exit_code == 0;

    shadow_path := normalize_compiler_path(settings.shadow_path, settings.project_root);

    for diagnostics {
        if it.diagnostic.severity == .ERROR {
            run.succeeded = false;
        }

        if is_inside_directory(it.path, shadow_path) {
            run.shadow_failed = true;
        }
    }

    if run.shadow_failed {
        log_error("Diagnostics: the shadow of the Compiler module failed to compile:\n%", combined);

        for * diagnostics {
            free_diagnostic(*it.diagnostic);
        }

        post_compiler_run(run);
        return;
    }

    run.report = parse_build_report(combined, settings.project_root, shadow_path);

    if run.succeeded {
        run.added_strings = collect_added_strings(settings, target, wall_start);
    }

    new_table: Table(string, [..]Stored_Diagnostic);

    for diagnostics {
        array_add(find_or_add(*new_table, it.path), it.diagnostic);
    }

    paths_to_publish: [..]string;
    paths_to_publish.allocator = temp;

    lock(*diagnostic_store.lock);
    clear_target_diagnostics_locked(target, *paths_to_publish);

    files := table_find_pointer(*diagnostic_store.compiler, target);
    if !files {
        files = table_add(*diagnostic_store.compiler, copy_string(target), {});
    }

    for list, path: new_table {
        table_add(files, copy_string(path), list);
        array_add_if_unique(*paths_to_publish, copy_string(path,, temp));
    }

    unlock(*diagnostic_store.lock);

    deinit(*new_table);

    for paths_to_publish {
        publish_diagnostics_for_path(it);
    }

    post_compiler_run(run);
}

Parsed_Diagnostic :: struct {
    path: string;
    diagnostic: Stored_Diagnostic;
}

Text_Lines :: struct {
    text: string;
    line_starts: [..]int;
}

// Parses lines like "/path/file.jai:12,5: Error: message" and after them source excerpt with ^^^ markers.
parse_compiler_output :: (text: string, settings: *Compiler_Settings) -> [..]Parsed_Diagnostic {
    result: [..]Parsed_Diagnostic;
    result.allocator = temp;

    lines := split(text, "\n",, temp);

    source_files: Table(string, Text_Lines);
    source_files.allocator = temp;

    current_index := -1;
    i := 0;

    while i < lines.count {
        line := trim_right(lines[i], "\r");
        i += 1;

        path, line_number, column, kind, message, ok := parse_location_line(line, settings.project_root);
        if !ok {
            continue;
        }

        width := 0;
        j := i;

        while j < lines.count && j < i + 12 {
            // The compiler output has CRLF on Windows, with the \r the caret line wont be recognized.
            excerpt_line := trim_right(lines[j], "\r");
            if parse_location_line_ok(excerpt_line, settings.project_root) {
                break;
            }

            caret := find_index_from_left(excerpt_line, #char "^");
            if caret >= 0 && trim(excerpt_line, " \t^").count == 0 {
                caret_count := 0;

                for caret_index: caret..excerpt_line.count-1 {
                    if excerpt_line[caret_index] == #char "^" {
                        caret_count += 1;
                    }
                }

                width = caret_count;
                break;
            }

            j += 1;
        }

        if width == 0 {
            width = 1;
        }

        file_text := read_file_line_for_diagnostic(*source_files, path, line_number - 1);
        range: Client_Range;
        range.start_line = max(0, line_number - 1);
        range.end_line = range.start_line;
        byte_column := max(0, column - 1);
        range.start_character = client_column(file_text, byte_column, settings.position_encoding_utf8);
        range.end_character = client_column(file_text, byte_column + width, settings.position_encoding_utf8);

        // Info belongs to the previous error (compiler stops after error) or is alone.
        if kind == "Info" && current_index >= 0 {
            previous := *result[current_index].diagnostic;
            if previous.severity == .ERROR || begins_with(message, "...") {
                info: Related_Info;
                info.uri = copy_string(path_to_uri(path));
                info.range = range;
                info.message = copy_string(message);
                array_add(*previous.related, info);
                continue;
            }
        }

        parsed: Parsed_Diagnostic;
        parsed.path = copy_string(path,, temp);
        parsed.diagnostic.range = range;
        if kind == {
            case "Error";   parsed.diagnostic.severity = .ERROR;
            case "Warning"; parsed.diagnostic.severity = .WARNING;
            case;           parsed.diagnostic.severity = .INFORMATION;
        }

        parsed.diagnostic.message = copy_string(message);
        array_add(*result, parsed);
        current_index = result.count - 1;
    }

    return result;
}

parse_location_line_ok :: (line: string, project_root: string) -> bool {
    _, _, _, _, _, ok := parse_location_line(line, project_root);
    return ok;
}

parse_location_line :: (line: string, project_root: string) -> path: string, line: int, column: int, kind: string, message: string, ok: bool {
    KINDS :: string.[": Error: ", ": Warning: ", ": Info: "];

    for marker: KINDS {
        index := find_index_from_left(line, marker);
        if index < 0 {
            continue;
        }

        // Related locations (e.g. overloads that didn't match) are indented.
        location := trim(slice(line, 0, index));
        message := slice(line, index + marker.count, line.count - index - marker.count);

        // Location format: path:line,column
        colon := find_index_from_right(location, #char ":");
        if colon <= 0 {
            continue;
        }

        path := slice(location, 0, colon);
        numbers := slice(location, colon + 1, location.count - colon - 1);
        comma := find_index_from_left(numbers, #char ",");
        if comma < 0 {
            continue;
        }

        line_number, line_ok := string_to_int(slice(numbers, 0, comma));
        column, column_ok := string_to_int(slice(numbers, comma + 1, numbers.count - comma - 1));
        if !line_ok || !column_ok {
            continue;
        }

        kind := trim(marker, ": ");
        path = normalize_compiler_path(path, project_root);

        return path, line_number, column, kind, trim(message), true;
    }

    return "", 0, 0, "", "", false;
}

normalize_compiler_path :: (path: string, project_root: string) -> string {
    result := normalize_path(path);

    #if OS == .MACOS {
        // @TODO: I'm not sure about this:
        // Compiler reports real paths (/private/tmp/...) but editor may use /tmp/...
        if begins_with(result, "/private/") && !begins_with(project_root, "/private/") {
            stripped := slice(result, 8, result.count - 8);
            if file_exists(stripped) {
                result = stripped;
            }
        }
    }

    return result;
}

read_file_line_for_diagnostic :: (source_files: *Table(string, Text_Lines), path: string, line: int) -> string {
    file, is_new := find_or_add(source_files, path);
    if is_new {
        file.text = read_entire_file(path, log_errors=false,, temp);
        file.line_starts.allocator = temp;
        compute_line_starts(file.text, *file.line_starts);
    }

    return line_in_text(file.text, file.line_starts, line);
}
