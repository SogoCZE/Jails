BUILD_PROCEDURES :: string.["compiler_create_workspace", "add_build_file"];

Build_Workspace :: struct {
    files: [..]string; // add_build_file()
}

Build_Report :: struct {
    workspaces: [..]Build_Workspace;
    import_paths: [..]string; // set_build_options()
}

Build_Target :: struct {
    path: string;
    active: bool;
    metaprogram: bool;
    reported: bool; // The compiler already run it so we know what it builds
    report: Build_Report;
    covered: Table(string, bool); // Files that the target compiles
    requested_serial: int;
    added_strings: [..]Added_Strings_Text;
}

Waiting_Diagnostics :: struct {
    path: string;
    serial: int;
    only_new: bool;
}

free_build_report :: (report: *Build_Report) {
    for * report.workspaces {
        free_strings(*it.files);
    }

    free_strings(*report.import_paths);
    array_free(report.workspaces);

    report.* = {};
}

same_build_reports :: (a: Build_Report, b: Build_Report) -> bool {
    if a.workspaces.count != b.workspaces.count || !same_strings(a.import_paths, b.import_paths) {
        return false;
    }

    for a.workspaces {
        if !same_strings(it.files, b.workspaces[it_index].files) {
            return false;
        }
    }

    return true;
}

find_build_target :: (path: string) -> *Build_Target {
    for context.server.build_targets {
        if it.path == path {
            return it;
        }
    }

    return null;
}

active_build_targets :: () -> [..]*Build_Target {
    result: [..]*Build_Target;
    result.allocator = temp;

    for context.server.build_targets {
        if it.active {
            array_add(*result, it);
        }
    }

    return result;
}

get_or_add_build_target :: (path: string) -> *Build_Target {
    target := find_build_target(path);
    if target {
        return target;
    }

    target = New(Build_Target);
    target.path = copy_string(path);
    array_add(*context.server.build_targets, target);

    return target;
}

is_compiler_module_file :: (path: string) -> bool {
    return is_inside_directory(path, context.server.jai_modules_path);
}

// @TODO: This probably will go out later because we now detect project
// structure automaticly and it also limits stuff to one metaprogram (while configured in config file)
project_build_file :: () -> string {
    if context.server.config.build_root.count > 0 {
        return context.server.config.build_root;
    }

    return first_project_file(["build.jai", "first.jai", "make.jai"]);
}

// Program that runs code while it compiles and names a procedure that gives the compiler a program to build.
is_metaprogram :: (program: *Module) -> bool {
    runs_code := false;
    builds_programs := false;

    for module: program_modules(program) {
        if is_compiler_module_file(module.root_path) {
            continue;
        }

        for file: module.files {
            runs_code ||= file.runs_code;
            builds_programs ||= file.builds_programs;
        }
    }

    return runs_code && builds_programs;
}

add_covered_files :: (covered: *Table(string, bool), seed: string) {
    pending: [..]string;
    pending.allocator = temp;
    array_add(*pending, seed);

    index := 0;

    while index < pending.count {
        path := pending[index];
        index += 1;

        if table_contains(covered, path) || is_compiler_module_file(path) {
            continue;
        }

        file := load_file(path);
        if !file {
            continue;
        }

        table_add(covered, file.path, true);

        array_add(*pending, ..loaded_paths(file));

        for file.imports {
            if it.active && it.path.count > 0 {
                array_add(*pending, it.path);
            }
        }
    }
}

compute_covered_files :: (target: *Build_Target, build_file: string) {
    table_reset(*target.covered);
    add_covered_files(*target.covered, target.path);

    for workspace: target.report.workspaces {
        for workspace.files {
            add_covered_files(*target.covered, it);
        }
    }

    if target.path != build_file {
        return;
    }

    if context.server.config.roots.count > 0 {
        for context.server.config.roots {
            add_covered_files(*target.covered, it);
        }
    } else if target.report.workspaces.count == 0 {
        entry := find_entry_file();
        if entry.count > 0 {
            add_covered_files(*target.covered, entry);
        }
    }
}

built_by_metaprogram :: (path: string, except: *Build_Target = null) -> bool {
    for context.server.build_targets {
        if it != except && it.active && it.metaprogram && table_contains(*it.covered, path) {
            return true;
        }
    }

    return false;
}

add_metaprogram_target :: (path: string) {
    target := get_or_add_build_target(path);
    target.active = true;
    target.metaprogram = true;
}

add_program_target :: (path: string) {
    if built_by_metaprogram(path) {
        return;
    }

    target := get_or_add_build_target(path);
    if target.active {
        return;
    }

    target.active = true;
    compute_covered_files(target, "");
}

compute_build_targets :: () {
    for context.server.build_targets {
        it.active = false;
        it.metaprogram = false;
    }

    programs: [..]*Module;
    programs.allocator = temp;

    for module: context.server.all_modules {
        if module.kind != .PROGRAM || !is_in_graph(module) {
            continue;
        }

        if !module.root || !module.root.in_workspace || is_compiler_module_file(module.root_path) {
            continue;
        }

        array_add(*programs, module);
    }

    for programs {
        if is_metaprogram(it) {
            add_metaprogram_target(it.root_path);
        }
    }

    build_file := project_build_file();
    if build_file.count > 0 {
        add_metaprogram_target(build_file);
    }

    for active_build_targets() {
        compute_covered_files(it, build_file);
    }

    // A metaprogram built by another one is compiled the way that one sets it up.
    for active_build_targets() {
        if it.path != build_file && built_by_metaprogram(it.path, except=it) {
            it.active = false;
        }
    }

    for context.server.config.roots {
        add_program_target(it);
    }

    for programs {
        if module_has_main(it) {
            add_program_target(it.root_path);
        }
    }

    forget_compiler_diagnostics();
}

update_build_targets :: () {
    ensure_workspace_parsed();

    // Targets change the roots and module directories of the analysis so we may have to look again...
    for 1..2 {
        ensure_analysis();

        if context.server.build_targets_generation == context.server.graph_generation {
            return;
        }

        compute_build_targets();
        context.server.build_targets_generation = context.server.graph_generation;

        if !detect_roots_and_module_dirs() {
            break;
        }

        load_project_files();
    }

    paths: [..]string;
    paths.allocator = temp;

    for active_build_targets() {
        array_add(*paths, it.path);
    }

    listed := join(..paths, separator=", ",, temp);
    if listed != context.server.build_targets_logged {
        free(context.server.build_targets_logged);
        context.server.build_targets_logged = copy_string(listed);
        log("Build targets: %", listed);
    }
}

add_targets_covering :: (targets: *[..]*Build_Target, path: string, only_new: bool) -> found: bool {
    found := false;

    for active_build_targets() {
        if !table_contains(*it.covered, path) {
            continue;
        }

        found = true;

        if !(only_new && it.requested_serial > 0) {
            array_add_if_unique(targets, it);
        }
    }

    return found;
}

add_unreported_metaprograms :: (targets: *[..]*Build_Target, only_new: bool) -> waiting: bool {
    waiting := false;

    for active_build_targets() {
        if !it.metaprogram || it.reported {
            continue;
        }

        waiting = true;

        if !(only_new && it.requested_serial > 0) {
            array_add(targets, it);
        }
    }

    return waiting;
}

add_targets_of :: (targets: *[..]*Build_Target, path: string, only_new: bool) {
    if path.count == 0 {
        for active_build_targets() {
            if it.metaprogram {
                array_add_if_unique(targets, it);
            }
        }

        for context.server.all_files {
            if it.is_open {
                add_targets_covering(targets, it.path, false);
            }
        }

        return;
    }

    found := add_targets_covering(targets, path, only_new);

    if !found && !only_new {
        target := find_build_target(project_build_file());
        if target && target.active {
            array_add(targets, target);
        }
    }
}

request_compiler_diagnostics :: (path := "", only_new := false) {
    server := context.server;

    if server.jai_executable.count == 0 {
        return;
    }

    update_build_targets();

    server.diagnostics_serial += 1;

    targets: [..]*Build_Target;
    targets.allocator = temp;

    if add_unreported_metaprograms(*targets, only_new) {
        array_add(*server.diagnostics_waiting, {copy_string(path), server.diagnostics_serial, only_new});
    } else {
        add_targets_of(*targets, path, only_new);
    }

    enqueue_compiler_runs(targets);
}

run_waiting_diagnostics :: () {
    server := context.server;

    if server.diagnostics_waiting.count == 0 {
        return;
    }

    update_build_targets();

    targets: [..]*Build_Target;
    targets.allocator = temp;

    if add_unreported_metaprograms(*targets, only_new=true) {
        enqueue_compiler_runs(targets);
        return;
    }

    for entry: server.diagnostics_waiting {
        wanted: [..]*Build_Target;
        wanted.allocator = temp;
        add_targets_of(*wanted, entry.path, entry.only_new);

        for wanted {
            if it.requested_serial < entry.serial {
                array_add_if_unique(*targets, it);
            }
        }

        free(entry.path);
    }

    array_reset(*server.diagnostics_waiting);
    enqueue_compiler_runs(targets);
}

handle_compiler_run_finished :: (request: *Request) {
    server := context.server;

    lock(*compiler_job.lock);
    runs := compiler_job.finished;
    zero_array(*compiler_job.finished);
    unlock(*compiler_job.lock);

    defer array_free(runs);

    reports_changed := false;
    added_strings_changed := false;

    for * run: runs {
        defer {
            free(run.target);
            free_build_report(*run.report);
            free_added_strings_texts(*run.added_strings);
        }

        target := find_build_target(run.target);
        if !target {
            continue;
        }

        if run.shadow_failed {
            disable_compiler_shadow();
            enqueue_compiler_runs([target]);
            continue;
        }

        target.reported = true;

        // Failed run can end before the metaprogram adds its files so we keep what we know
        has_report := run.report.workspaces.count > 0 || run.report.import_paths.count > 0;

        if (run.succeeded || has_report) && !same_build_reports(run.report, target.report) {
            free_build_report(*target.report);
            target.report = run.report;
            run.report = {};
            reports_changed = true;

            for target.report.workspaces {
                log("% builds %.", target.path, it.files);
            }

            log("Import paths of %: %", target.path, target.report.import_paths);
        }

        if run.succeeded {
            free_added_strings_texts(*target.added_strings);
            target.added_strings = run.added_strings;
            zero_array(*run.added_strings);
            added_strings_changed = true;
        }
    }

    if added_strings_changed {
        rebuild_added_ast();
    }

    if reports_changed {
        server.build_targets_generation = -1;
        update_build_targets();
        request_client_refresh();
    }

    forget_compiler_diagnostics();
    run_waiting_diagnostics();
}

BUILD_REPORT_MARKER :: "<jails_build>";

parse_build_report :: (output: string, project_root: string, shadow_path: string) -> Build_Report {
    report: Build_Report;

    numbers: [..]string;
    numbers.allocator = temp;

    for line: split(output, "\n",, temp) {
        marker := find_index_from_left(line, BUILD_REPORT_MARKER);
        if marker < 0 {
            continue;
        }

        fields := split(trim_right(slice(line, marker, line.count - marker), "\r"), "\t",, temp);
        if fields.count < 5 || fields[4].count == 0 {
            continue;
        }

        path := fields[4];
        if !is_absolute_path(path) {
            path = tprint("%/%", path_directory(normalize_path(fields[3])), path);
        }

        path = normalize_compiler_path(path, project_root);

        if path == shadow_path {
            continue;
        }

        if fields[1] == {
            case "file";
                found, index := array_find(numbers, fields[2]);
                if !found {
                    index = numbers.count;
                    array_add(*numbers, fields[2]);
                    array_add(*report.workspaces, {});
                }

                add_path_if_unique(*report.workspaces[index].files, path);

            case "import_path";
                add_path_if_unique(*report.import_paths, path);
        }
    }

    // The same program built more times (debug and release)
    for * workspace, index: report.workspaces {
        for earlier: 0..index - 1 {
            if same_strings(workspace.files, report.workspaces[earlier].files) {
                free_strings(*workspace.files);
                remove workspace;
                break;
            }
        }
    }

    return report;
}

SHADOW_PREFIX :: "__jails_";
COMPILER_SHADOW_FILE :: "jails_build_report.jai";

Shadowed_Procedure :: struct {
    name: string;
    arguments: []string;
}

SHADOWED_PROCEDURES :: Shadowed_Procedure.[
    {"add_build_file", ["filename", "w", "loc"]},
    {"set_build_options", ["options", "w", "loc"]},
];

COMPILER_SHADOW_SOURCE :: #string JAI_SHADOW
// Generated by Jails. These report what a metaprogram builds then they call the real procedure.
// The programs are compiled for their errors only so they have no output...

add_build_file :: (filename: string, w: Workspace, loc := #caller_location) {
    __jails_report("file", w, loc.fully_pathed_filename, filename);
    __jails_add_build_file(filename, w, loc);
}

set_build_options :: (options: Build_Options, w: Workspace = -1, loc := #caller_location) {
    for options.import_path {
        __jails_report("import_path", w, loc.fully_pathed_filename, it);
    }

    changed := options;

    #if !__JAILS_KEEP_OUTPUT {
        changed.output_type = .NO_OUTPUT;
    }

    paths: [__JAILS_MAX_IMPORT_PATHS] string;

    if options.import_path.count < __JAILS_MAX_IMPORT_PATHS {
        paths[0] = __JAILS_SHADOW_PATH;
        count := 1;

        for options.import_path {
            if it != __JAILS_SHADOW_PATH {
                paths[count] = it;
                count += 1;
            }
        }

        changed.import_path = .{count, paths.data};
    }

    __jails_set_build_options(changed, w, loc);
}

#scope_module

__JAILS_MAX_IMPORT_PATHS :: 64;

__jails_report :: (kind: string, w: Workspace, file: string, path: string) {
    Basic :: #import "Basic";
    write_string(Basic.tprint("<jails_build>\t%\t%\t%\t%\n", kind, w, file, path));
}
JAI_SHADOW

shadowed_text :: (file: *Source_File) -> string, renamed: int {

    Edit :: struct {
        offset: int;
        text: string;
    }

    arguments_are_named :: (procedure: *Procedure, names: []string) -> bool {
        if procedure.arguments.count != names.count {
            return false;
        }

        for procedure.arguments {
            if it.kind != .DECLARATION || it.(*Declaration).name != names[it_index] {
                return false;
            }
        }

        return true;
    }

    edits: [..]Edit;
    edits.allocator = temp;

    renamed := 0;

    for procedure: SHADOWED_PROCEDURES {
        decl: *Declaration;
        matches := 0;

        for file.top_decls {
            if it.decl.name == procedure.name {
                decl = it.decl;
                matches += 1;
            }
        }

        if matches != 1 || !decl.expression || decl.expression.kind != .PROCEDURE {
            continue;
        }

        header := cast(*Procedure) decl.expression;
        if !(header.flags & .COMPILER) || !arguments_are_named(header, procedure.arguments) {
            continue;
        }

        name := token_index_at(file, node_range(decl).start);
        if name < 0 || file.tokens[name].kind != .IDENTIFIER || file.tokens[name].string_value != procedure.name {
            continue;
        }

        directive := -1;

        for index: name + 1..file.tokens.count - 1 {
            token := *file.tokens[index];
            if token.kind == #char ";" {
                break;
            }

            if token.kind == .DIRECTIVE && token.string_value == "compiler" {
                directive = index;
                break;
            }
        }

        if directive < 0 || directive + 1 >= file.tokens.count || file.tokens[directive + 1].kind == .STRING {
            continue;
        }

        array_add(*edits, {position_to_offset(file, token_start(*file.tokens[name])), SHADOW_PREFIX});
        array_add(*edits, {position_to_offset(file, token_end(*file.tokens[directive])), tprint(" \"%\"", procedure.name)});

        renamed += 1;
    }

    quick_sort(edits, (a, b) => a.offset - b.offset);

    builder: String_Builder;
    builder.allocator = temp;
    written := 0;

    for edits {
        append(*builder, slice(file.text, written, it.offset - written));
        append(*builder, it.text);
        written = it.offset;
    }

    append(*builder, slice(file.text, written, file.text.count - written));

    return builder_to_string(*builder,, temp), renamed;
}

ensure_compiler_shadow :: () -> string {
    server := context.server;
    keeps_output := server.config.diagnostics_output;

    if server.compiler_shadow_checked && server.compiler_shadow_keeps_output == keeps_output {
        return server.compiler_shadow_path;
    }

    free(server.compiler_shadow_path);
    server.compiler_shadow_path = "";
    server.compiler_shadow_checked = true;
    server.compiler_shadow_keeps_output = keeps_output;

    entry := module_entry_in_directory(server.jai_modules_path, "Compiler");
    if !ends_with(entry, "/module.jai") {
        log("Compiler module not found, the metaprograms are not asked what they build.");
        return "";
    }

    source_directory := path_directory(entry);

    Shadow_File :: struct {
        path: string;
        text: string;
    }

    files: [..]Shadow_File;
    files.allocator = temp;

    // The files that the module loads
    paths: [..]string;
    paths.allocator = temp;
    array_add(*paths, entry);

    renamed := 0;

    index := 0;

    while index < paths.count {
        path := paths[index];
        index += 1;

        file := load_file(path);
        if !file || !is_inside_directory(path, source_directory) {
            log_error("Could not copy % of the Compiler module.", path);
            return "";
        }

        for file.loads {
            array_add_if_unique(*paths, it.path);
        }

        text, count := shadowed_text(file);
        renamed += count;

        if path == entry {
            text = tprint("%\n#load \"%\";\n", text, COMPILER_SHADOW_FILE);
        }

        array_add(*files, {path_in_directory(path, source_directory), text});
    }

    if renamed != SHADOWED_PROCEDURES.count {
        log("The Compiler module has different procedures than we expect, so we dont know what the metaprograms build and cant turn off their output.");
        return "";
    }

    for base: builtin_directories() {
        // Servers with another compiler or settings have their own copy
        key := get_hash(tprint("%|%", server.jai_modules_path, keeps_output));
        directory := tprint("%/compiler_%", base, formatInt(key, base=16));
        source := tprint("%\n__JAILS_SHADOW_PATH :: \"%\";\n__JAILS_KEEP_OUTPUT :: %;\n", COMPILER_SHADOW_SOURCE, directory, keeps_output);

        written := write_file_if_changed(tprint("%/Compiler/%", directory, COMPILER_SHADOW_FILE), source);

        for files {
            written &&= write_file_if_changed(tprint("%/Compiler/%", directory, it.path), it.text);
        }

        if written {
            server.compiler_shadow_path = copy_string(directory);
            log("Shadow of the Compiler module: %", directory);
            return server.compiler_shadow_path;
        }
    }

    log_error("Failed to write the shadow of the Compiler module.");
    return "";
}

disable_compiler_shadow :: () {
    server := context.server;

    if server.compiler_shadow_path.count == 0 {
        return;
    }

    log_error("The shadow of the Compiler module does not compile with this compiler, the metaprograms are not asked what they build.");
    free(server.compiler_shadow_path);
    server.compiler_shadow_path = "";
}

Build_Target_Info :: struct {
    path: string;
    metaprogram: bool;
    files: []string;
    importPaths: []string;
}

build_targets_info :: () -> []Build_Target_Info {
    update_build_targets();

    result: [..]Build_Target_Info;
    result.allocator = temp;

    for target: active_build_targets() {
        files: [..]string;
        files.allocator = temp;

        for workspace: target.report.workspaces {
            for workspace.files {
                array_add_if_unique(*files, it);
            }
        }

        array_add(*result, {target.path, target.metaprogram, files, target.report.import_paths});
    }

    return result;
}
