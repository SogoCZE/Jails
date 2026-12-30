Module_Kind :: enum u8 {
    PROGRAM;
    MODULE;
    FILE_IMPORT;
    PRELOAD;
    RUNTIME_SUPPORT;
    BUILTIN;
}

Module :: struct {
    kind: Module_Kind;
    name: string;
    root_path: string;
    root: *Source_File;
    program: *Module;
    files: [..]*Source_File;
    graph_generation: int;

    // Rebuilt lazily for each analysis generation (memory is in the analysis pool)
    scope_generation: int = -1;
    using scope_data: Module_Scope_Data;

    context_type: *Ty;

    // #add_context members of the programs the module is compiled in
    added_context: []*Declaration;

    // Is the module imported by code that is compiled, see module_compiled().
    compiled_generation: int = -1;
    compiled_status: Static_Condition;
    compiled_in_progress: bool;
}

Module_Scope_Data :: struct {
    scope: Table(string, [..]*Declaration);
    exports: Table(string, [..]*Declaration);
    imports: [..]*Import_Info;
    export_imports: [..]*Import_Info; // Imports under #scope_export
    usings: [..]*Using;
    operators: [..]*Operator_Overload;
    export_operators: [..]*Operator_Overload;
}

Workspace :: struct {
    files_by_path: Table(string, *Source_File);
    files_by_path_data: Table(*u8, *Source_File); // Key is path.data, nodes point to it (node.location.file).
    all_files: [..]*Source_File;

    modules_by_path: Table(string, *Module);
    all_modules: [..]*Module;

    preload_module: *Module;
    runtime_support_module: *Module;
    builtin_module: *Module;

    graph_generation := 0;
    import_paths_generation := 0;
    workspace_parsed := false;
}

Symbol_Scope :: enum u8 {
    WORKSPACE;
    ALL; // Also the moduls imported from outside of the workspace
}

File_Lists :: Table(string, [..]string);

Config_Workspace :: struct {
    files: [..]string;
    import_dirs: [..]string; @json_alias(importDirs)
}

Config_Program :: struct {
    path: string;
    arguments: [..]string;
    import_dirs: [..]string; @json_alias(importDirs)
    workspaces: [..]Config_Workspace;
}

Config :: struct {
    local_modules: [..]string;
    programs: [..]Config_Program;
    detect_programs := true;
    exclude: [..]string; // Globs relative to the project root, see set_exclude()
    intermediate_path: string;
    jai_path: string;

    auto_insert_parentheses := true;
    auto_insert_assignment := true;
    workspace_symbol_scope := Symbol_Scope.ALL;

    compiler_diagnostics := true;
    compiler_diagnostics_on_open := true;
    diagnostics_output := false;
    diagnostics_timeout_ms := 60_000;
    extra_compiler_arguments: [..]string;

    hover := true;
    hover_inserted_code := true;
    hover_for_expansion := true;
    hover_layout := true;
    completion := true;
    fake_methods := true;
    snippets := true;
    signature_help := true;
    definition := true;
    type_definition := true;
    implementation := true;
    references := true;
    document_highlight := true;
    rename := true;
    update_imports_on_rename := true;
    document_symbols := true;
    workspace_symbols := true;
    semantic_tokens := true;
    folding_ranges := true;
    selection_ranges := true;
    document_links := true;
    call_hierarchy := true;
    type_hierarchy := true;
}

Config_Json :: struct {
    local_modules: *[..]string; @json_alias(localModules)
    roots: *[..]string;
    build_root: *string; @json_alias(buildRoot)
    programs: *[..]Config_Program;
    detect_programs: *bool; @json_alias(detectPrograms)
    exclude: *[..]string;
    intermediate_path: *string; @json_alias(intermediatePath)
    jai_path: *string; @json_alias(jaiPath)

    auto_insert_parentheses: *bool; @json_alias(autoInsertParentheses)
    auto_insert_assignment: *bool; @json_alias(autoInsertAssignment)
    workspace_symbol_scope: *string; @json_alias(workspaceSymbolScope)
    compiler_diagnostics: *bool; @json_alias(compilerDiagnostics)
    compiler_diagnostics_on_open: *bool; @json_alias(compilerDiagnosticsOnOpen)
    diagnostics_output: *bool; @json_alias(diagnosticsOutput)
    diagnostics_timeout_ms: *s64; @json_alias(diagnosticsTimeoutMs)
    compiler_arguments: *[..]string; @json_alias(compilerArguments)

    target_os: *string; @json_alias(targetOs) @json_alias(targetOS)
    target_cpu: *string; @json_alias(targetCpu) @json_alias(targetCPU)

    hover: *bool;
    hover_inserted_code: *bool; @json_alias(hoverInsertedCode)
    hover_for_expansion: *bool; @json_alias(hoverForExpansion)
    hover_layout: *bool; @json_alias(hoverLayout)
    completion: *bool;
    fake_methods: *bool; @json_alias(fakeMethods)
    snippets: *bool;
    signature_help: *bool; @json_alias(signatureHelp)
    definition: *bool;
    type_definition: *bool; @json_alias(typeDefinition)
    implementation: *bool;
    references: *bool;
    document_highlight: *bool; @json_alias(documentHighlight)
    rename: *bool;
    update_imports_on_rename: *bool; @json_alias(updateImportsOnRename)
    document_symbols: *bool; @json_alias(documentSymbols)
    workspace_symbols: *bool; @json_alias(workspaceSymbols)
    semantic_tokens: *bool; @json_alias(semanticTokens)
    folding_ranges: *bool; @json_alias(foldingRanges)
    selection_ranges: *bool; @json_alias(selectionRanges)
    document_links: *bool; @json_alias(documentLinks)
    call_hierarchy: *bool; @json_alias(callHierarchy)
    type_hierarchy: *bool; @json_alias(typeHierarchy)
}

apply_config_json :: (json_text: string) -> ok: bool, error: yyjson_read_err {
    ok, json, error := json_parse(json_text, Config_Json, JSON_READ_FLAGS_RELAXED,, temp);
    if ok {
        apply_config_values(json);
    }

    return ok, error;
}

apply_config_json :: (value: Raw_JSON_Value) -> bool {
    if !begins_with(value.json, "{") {
        return true;
    }

    return apply_config_json(value.json);
}

#scope_file

apply_config_values :: (json: Config_Json) {
    config := *context.server.config;

    set_string :: (target: *string, value: *string) {
        if !value {
            return;
        }

        free(target.*);
        target.* = copy_string(value.*);
    }

    set_bool :: (target: *bool, value: *bool) {
        if value {
            target.* = value.*;
        }
    }

    set_strings :: (target: *[..]string, value: *[..]string) {
        if !value {
            return;
        }

        free_strings(target);
        target.* = copy_strings(value.*);
    }

    set_path :: (target: *string, value: *string) {
        if !value {
            return;
        }

        free(target.*);
        target.* = ifx value.count > 0 then copy_string(project_path(value.*)) else "";
    }

    if json.local_modules {
        for json.local_modules.* {
            add_path_if_unique(*config.local_modules, project_path(it));
        }
    }

    if json.programs || json.roots || json.build_root {
        set_programs(*config.programs, programs_from_json(json));
    }

    set_exclude(*config.exclude, json.exclude);
    set_path(*config.intermediate_path, json.intermediate_path);
    set_string(*config.jai_path, json.jai_path);

    #insert -> string {
        builder: String_Builder;
        for type_info(Config_Json).members {
            if it.type == cast(*Type_Info) type_info(*bool) {
                print_to_builder(*builder, "set_bool(*config.%1, json.%1);\n", it.name);
            }
        }

        return builder_to_string(*builder);
    }

    if json.diagnostics_timeout_ms {
        config.diagnostics_timeout_ms = json.diagnostics_timeout_ms.*;
    }

    if json.workspace_symbol_scope {
        config.workspace_symbol_scope = ifx equal_nocase(json.workspace_symbol_scope.*, "all") then Symbol_Scope.ALL else .WORKSPACE;
    }

    set_strings(*config.extra_compiler_arguments, json.compiler_arguments);

    if json.target_os && json.target_os.count > 0 {
        set_target(*context.server.target_os, context.server.host_target_os, json.target_os.*);
    }

    if json.target_cpu && json.target_cpu.count > 0 {
        set_target(*context.server.target_cpu, context.server.host_target_cpu, json.target_cpu.*);
    }
}

// The old roots and build_root are programs too
programs_from_json :: (json: Config_Json) -> [..]Config_Program {
    programs: [..]Config_Program;
    programs.allocator = temp;

    if json.programs {
        array_add(*programs, ..json.programs.*);
    }

    has_build_root := json.build_root && json.build_root.count > 0;
    if has_build_root {
        array_add(*programs, {path=json.build_root.*});
    }

    if json.roots {
        for json.roots.* {
            if has_build_root {
                workspace: Config_Workspace;
                array_add(*workspace.files, it,, temp);
                array_add(*programs[programs.count - 1].workspaces, workspace,, temp);
            } else {
                array_add(*programs, {path=it});
            }
        }
    }

    return programs;
}

set_programs :: (target: *[..]Config_Program, value: []Config_Program) {
    project_paths :: (paths: []string) -> [..]string {
        result: [..]string;

        for paths {
            add_path_if_unique(*result, project_path(it));
        }

        return result;
    }

    free_config_programs(target);

    for program: value {
        if program.path.count == 0 {
            continue;
        }

        added := array_add(target);
        added.path = copy_string(project_path(program.path));
        added.arguments = copy_strings(program.arguments);
        added.import_dirs = project_paths(program.import_dirs);

        for program.workspaces {
            if it.files.count > 0 {
                array_add(*added.workspaces, {project_paths(it.files), project_paths(it.import_dirs)});
            }
        }
    }
}

free_config_programs :: (programs: *[..]Config_Program) {
    for * program: programs.* {
        free(program.path);
        free_strings(*program.arguments);
        free_strings(*program.import_dirs);

        for * program.workspaces {
            free_strings(*it.files);
            free_strings(*it.import_dirs);
        }

        array_free(program.workspaces);
    }

    array_reset(programs);
}

project_path :: (path: string) -> string {
    if context.server.project_root.count == 0 {
        return normalize_path(path);
    }

    return path_join_normalized(context.server.project_root, path);
}

set_target :: (target: *string, host_default: string, value: string) {
    reset_target(target, host_default);
    target.* = copy_string(to_upper_copy(value,, temp));
}

reset_target :: (target: *string, host_default: string) {
    if target.data != host_default.data {
        free(target.*);
    }

    target.* = host_default;
}

#scope_export

same_strings :: (a: []string, b: []string) -> bool {
    if a.count != b.count {
        return false;
    }

    for a {
        if it != b[it_index] {
            return false;
        }
    }

    return true;
}

add_to_file_list :: (lists: *File_Lists, file: string, path: string) {
    paths := table_find_pointer(lists, file);
    if !paths {
        empty: [..]string;
        paths = table_add(lists, copy_string(file), empty);
    }

    add_path_if_unique(paths, path);
}

file_list_of :: (lists: *File_Lists, file: string) -> []string {
    ok, paths := table_find(lists, file);
    if ok {
        return paths;
    }

    return [];
}

same_file_lists :: (a: *File_Lists, b: *File_Lists) -> bool {
    if a.count != b.count {
        return false;
    }

    for paths, file: a.* {
        if !same_strings(paths, file_list_of(b, file)) {
            return false;
        }
    }

    return true;
}

free_file_lists :: (lists: *File_Lists) {
    for *paths, file: lists.* {
        free_strings(paths);
        free(file);
    }

    table_reset(lists);
}

// Rules of .gitignore...
set_exclude :: (target: *[..]string, value: *[..]string) {
    if !value {
        return;
    }

    free_strings(target);

    for value.* {
        pattern := trim_right(trim(it), "/");
        anywhere := !contains(pattern, #char "/");
        pattern = trim_left(pattern, "/");

        if pattern.count == 0 {
            continue;
        }

        if anywhere {
            array_add(target, sprint("**/%", pattern));
        } else {
            array_add(target, copy_string(pattern));
        }
    }
}

is_excluded :: (path: string) -> bool {
    relative := path_in_directory(path, context.server.project_root);

    for pattern: context.server.config.exclude {
        for index: 1..relative.count {
            is_segment_end := index == relative.count || relative[index] == #char "/";
            if is_segment_end && glob_match(slice(relative, 0, index), pattern) {
                return true;
            }
        }
    }

    return false;
}

add_path_if_unique :: (list: *[..]string, path: string) {
    if array_find(list.*, path) {
        return;
    }

    array_add(list, copy_string(path));
}

free_config :: (config: *Config) {
    free_strings(*config.local_modules);
    free_strings(*config.exclude);
    free_strings(*config.extra_compiler_arguments);
    free_config_programs(*config.programs);
    free(config.intermediate_path);
    free(config.jai_path);
    config.* = {};
}

CONFIG_FILE_NAME :: "jails.json";

config_file_path :: () -> string {
    return tprint("%/%", context.server.project_root, CONFIG_FILE_NAME);
}

load_config_file :: () {
    path := config_file_path();

    content, ok := read_entire_file(path, log_errors=false);
    if !ok {
        return;
    }

    free(context.server.config_file_text);
    context.server.config_file_text = content;

    applied, error := apply_config_json(content);
    if !applied {
        log_error("Failed to parse config file %.", path);
        show_config_error(content, error);
        return;
    }

    free(context.server.config_path);
    context.server.config_path = copy_string(path);
    log("Loaded config file %", path);
}

show_config_error :: (content: string, error: yyjson_read_err) {
    line, column, character: u64;

    if error.msg && yyjson_locate_pos(content.data, cast(u64) content.count, error.pos, *line, *column, *character) {
        show_message(.ERROR, "Jails: invalid %:%:%: %.", CONFIG_FILE_NAME, line, column, to_string(error.msg));
    } else {
        show_message(.ERROR, "Jails: invalid %, see the log.", CONFIG_FILE_NAME);
    }
}

config_file_changed :: () -> bool {
    content := read_entire_file(config_file_path(), log_errors=false,, temp);

    return content != context.server.config_file_text;
}

reload_config :: () {
    old_os := copy_string(context.server.target_os,, temp);
    old_cpu := copy_string(context.server.target_cpu,, temp);
    old_jai_path := copy_string(context.server.config.jai_path,, temp);
    _, old_config := json_write(context.server.config,, temp);

    free_config(*context.server.config);

    reset_target(*context.server.target_os, context.server.host_target_os);
    reset_target(*context.server.target_cpu, context.server.host_target_cpu);

    free(context.server.config_path);
    free(context.server.config_file_text);
    context.server.config_path = "";
    context.server.config_file_text = "";

    load_config_file();

    if context.server.initialization_options {
        apply_config_json(context.server.initialization_options);
    }

    if context.server.editor_settings && !apply_config_json(context.server.editor_settings) {
        log_error("Invalid configuration from the editor.");
    }

    _, new_config := json_write(context.server.config,, temp);
    if new_config == old_config && old_os == context.server.target_os && old_cpu == context.server.target_cpu {
        return;
    }

    other_compiler := context.server.config.jai_path != old_jai_path;
    if other_compiler {
        setup_jai_installation();
    }

    setup_workspace();

    if other_compiler {
        setup_core_modules();
    }

    reparse_if_target_changed(old_os, old_cpu);

    context.server.errors_turned_off = !context.server.config.compiler_diagnostics;
    request_compiler_diagnostics(only_reports=context.server.errors_turned_off);

    request_client_refresh();

    log("Reloaded the configuration (%).", ifx context.server.config_path then context.server.config_path else "no jails.json");
}

Config_Watcher :: struct {
    thread: Thread;
    project_root: string;
}

config_watcher: Config_Watcher;

CONFIG_FILE_CHANGED :: "jails/configFileChanged";

start_config_watcher :: () {
    if context.server.project_root.count == 0 {
        return;
    }

    config_watcher.project_root = copy_string(context.server.project_root);
    thread_init(*config_watcher.thread, config_watcher_proc);
    thread_start(*config_watcher.thread);
}

handle_config_file_changed :: (request: *Request) {
    if config_file_changed() {
        reload_config();
    }
}

config_watcher_proc :: (thread: *Thread) -> s64 {
    context.logger = lsp_logger;

    on_change :: (watcher: *File_Watcher(bool), change: *File_Change, config_touched: *bool) {
        if path_filename(change.full_path) == CONFIG_FILE_NAME {
            config_touched.* = true;
        }
    }

    config_touched: bool;
    watcher: File_Watcher(bool);

    project_root := config_watcher.project_root;

    if !init(*watcher, on_change, *config_touched, merge_window_seconds=0.2, watch_recursively=false) || !add_directories(*watcher, project_root) {
        log_error("Could not watch % for jails.json changes.", project_root);
        return 0;
    }

    while true {
        config_touched = false;
        process_changes(*watcher);

        if config_touched {
            rpc_post_notification(CONFIG_FILE_CHANGED);
        }

        reset_temporary_storage();
        sleep_milliseconds(250);
    }

    return 0;
}

// Jai installation

#if OS == .WINDOWS {
    JAI_EXECUTABLE_NAMES :: string.["jai.exe", "jai"];
} else #if OS == .MACOS {
    JAI_EXECUTABLE_NAMES :: string.["jai-macos", "jai"];
} else {
    JAI_EXECUTABLE_NAMES :: string.["jai-linux", "jai"];
}

resolve_real_path :: (path: string) -> string {
    #if OS == .WINDOWS {
        return path;
    } else {
        buffer: [4096]u8;
        result := realpath(temp_c_string(path), buffer.data);
        if !result {
            return path;
        }

        return copy_string(to_string(result),, temp);
    }
}

// Without jai_path we take the first compiler in PATH
setup_jai_installation :: () {
    configured := context.server.config.jai_path;
    if configured.count == 0 {
        configured = context.server.args_jai_path;
    }

    executable: string;
    directory: string;

    if configured.count > 0 {
        path := normalize_path(expand_home_directory(configured));

        if directory_exists(path) {
            // The root of the installation or its bin directory
            directory = path;
            executable = find_jai_executable_in_directory(path);
            if executable.count == 0 {
                executable = find_jai_executable_in_directory(tprint("%/bin", path));
            }
        } else {
            executable = existing_executable(path);
        }

        if executable.count == 0 {
            log_error("`jai_path` % is not a compiler binary, the bin directory or the root of a Jai installation.", path);
        }
    } else {
        executable = find_jai_executable_in_path();
    }

    modules_path := "";
    if executable.count > 0 {
        executable = normalize_path(resolve_real_path(executable));
        modules_path = query_jai_modules_path(executable);
    }

    if modules_path.count == 0 {
        modules_path = guess_jai_modules_path(executable, directory);
    }

    free(context.server.jai_executable);
    free(context.server.jai_modules_path);
    context.server.jai_executable = copy_string(executable);
    context.server.jai_modules_path = copy_string(modules_path);

    context.server.compiler_shadow_checked = false;

    if executable.count == 0 {
        log_error("Could not find the Jai compiler, compiler errors are off. Put `jai` into your PATH or set `jai_path` in jails.json / initializationOptions.");
        show_message(.WARNING, "Jails: Jai compiler not found, set `jai_path`.");
    } else if modules_path.count == 0 {
        log_error("Could not find the modules of the compiler %, Basic and other modules are not resolved.", executable);
        show_message(.WARNING, "Jails: Jai modules not found, see the log.");
    }
}

existing_executable :: (path: string) -> string {
    if file_exists(path) && !directory_exists(path) {
        return path;
    }

    #if OS == .WINDOWS {
        with_extension := tprint("%.exe", path);
        if file_exists(with_extension) {
            return with_extension;
        }
    }

    return "";
}

expand_home_directory :: (path: string) -> string {
    #if OS != .WINDOWS {
        if path == "~" || begins_with(path, "~/") {
            home := get_environment_variable("HOME");
            if home.count > 0 {
                return tprint("%1%2", home, slice(path, 1, path.count - 1));
            }
        }
    }

    return path;
}

find_jai_executable_in_directory :: (directory: string) -> string {
    if context.server.args_jai_exe_name.count > 0 {
        executable := existing_executable(tprint("%/%", directory, context.server.args_jai_exe_name));
        if executable.count > 0 {
            return executable;
        }
    }

    for name: JAI_EXECUTABLE_NAMES {
        executable := existing_executable(tprint("%/%", directory, name));
        if executable.count > 0 {
            return executable;
        }
    }

    return "";
}

find_jai_executable_in_path :: () -> string {
    env_path := get_environment_variable("PATH");

    #if OS == .WINDOWS {
        separator :: ";";
    } else {
        separator :: ":";
    }

    for directory: split(env_path, separator,, temp) {
        if directory.count == 0 {
            continue;
        }

        executable := find_jai_executable_in_directory(directory);
        if executable.count > 0 {
            return executable;
        }
    }

    return "";
}

JAI_MODULES_QUERY_BEGIN :: "<jails_modules_path>";
JAI_MODULES_QUERY_END   :: "</jails_modules_path>";

JAI_MODULES_QUERY_FORMAT :: #string DONE
#import "Compiler"; #import "Basic"; #run { set_build_options_dc(.{do_output = false}); paths := get_build_options().import_path; if paths.count > 0 { print("%1%3%2\n", paths[paths.count-1]); } }
DONE

JAI_MODULES_QUERY :: #run sprint(JAI_MODULES_QUERY_FORMAT, JAI_MODULES_QUERY_BEGIN, JAI_MODULES_QUERY_END, "%");

JAI_MODULES_QUERY_TIMEOUT_MS :: 10000;

query_jai_modules_path :: (executable: string) -> string {
    result, output, error, timeout := run_command(executable, "-add", JAI_MODULES_QUERY, working_directory=get_temp_directory(), capture_and_return_output=true, timeout_ms=JAI_MODULES_QUERY_TIMEOUT_MS,, temp);

    if timeout || result.type != .EXITED {
        log_error("Failed to ask the compiler % for its modules path.", executable);
        return "";
    }

    found, _, rest := split_from_left(output, JAI_MODULES_QUERY_BEGIN);
    if !found {
        log_error("The compiler % did not report its modules path (exit code %):\n%\n%", executable, result.exit_code, output, error);
        return "";
    }

    path: string;
    found, path = split_from_left(rest, JAI_MODULES_QUERY_END);
    if !found || path.count == 0 {
        log_error("The compiler % reported an invalid modules path:\n%", executable, output);
        return "";
    }

    return normalize_path(path);
}

guess_jai_modules_path :: (executable: string, directory: string) -> string {
    candidates: [..]string;
    candidates.allocator = temp;

    if executable.count > 0 {
        array_add(*candidates, tprint("%/modules", path_directory(path_directory(executable))));
    }

    if directory.count > 0 {
        array_add(*candidates, tprint("%/modules", directory));
        array_add(*candidates, tprint("%/modules", path_directory(directory)));
    }

    for candidates {
        if file_exists(tprint("%/Preload.jai", it)) {
            return it;
        }
    }

    return "";
}

get_environment_variable :: (name: string) -> string {
    value := getenv(temp_c_string(name));
    if !value {
        return "";
    }

    return copy_string(to_string(value),, temp);
}

MAX_WORKSPACE_FILES :: 10_000;

scan_workspace_files :: () {
    free_strings(*context.server.workspace_files);

    if context.server.project_root.count == 0 {
        return;
    }

    // Editor without a project may report home dir (or /) as root, we don't wanna crawl it...
    home := normalize_path(get_environment_variable(ifx OS == .WINDOWS then "USERPROFILE" else "HOME"));
    root := context.server.project_root;
    if (home.count > 0 && root == home) || (root.count == 2 && root[1] == #char ":") {
        log("Not scanning % for workspace files (home or file system root).", root);
        return;
    }

    find_project_files(root, *context.server.workspace_files);
}

// Adds .jai files of the directory (in the project) without the excluded ones
find_project_files :: (directory: string, files: *[..]string) {
    if directory != context.server.project_root && !is_in_project(directory) {
        return;
    }

    visit :: (info: *File_Visit_Info, files: *[..]string) {
        if info.is_directory {
            name := info.short_name;
            if begins_with(name, ".") || name == "node_modules" || name == BUILTIN_DIRECTORY || is_excluded(normalize_path(info.full_name)) {
                info.descend_into_directory = false;
            }

            return;
        }

        if files.count >= MAX_WORKSPACE_FILES {
            return;
        }

        if !ends_with(info.short_name, ".jai") {
            return;
        }

        path := normalize_path(info.full_name);
        if is_excluded(path) {
            return;
        }

        array_add(files, copy_string(path,, files.allocator));
    }

    visit_files(directory, true, files, visit, visit_files=true, visit_directories=true, follow_directory_symlinks=false);
}

setup_workspace :: () {
    scan_workspace_files();

    for context.server.all_files {
        if !it.is_builtin {
            it.in_workspace = is_in_project(it.path);
        }
    }

    context.server.workspace_parsed = false;
    context.server.build_targets_generation = -1;

    update_programs();
    import_paths_changed();

    log("Project root: %", context.server.project_root);
    log("Jai compiler: %", context.server.jai_executable);
    log("Jai modules: %", context.server.jai_modules_path);
    log("Workspace files: %", context.server.workspace_files.count);
}


update_programs :: () -> changed: bool {
    server := context.server;

    roots: [..]string;
    files: File_Lists;
    module_dirs: File_Lists;

    add_dirs :: (module_dirs: *File_Lists, program: string, directories: []string) {
        for directories {
            if directory_exists(it) {
                add_to_file_list(module_dirs, program, it);
            }
        }
    }

    for target: active_build_targets() {
        add_dirs(*module_dirs, target.path, module_dirs_of_target(target));
        add_dirs(*module_dirs, target.path, .[server.jai_modules_path]);

        for workspaces_of(target) {
            program := it.files[0];
            add_path_if_unique(*roots, program);
            add_dirs(*module_dirs, program, it.import_paths);

            for index: 1..it.files.count - 1 {
                add_to_file_list(*files, program, it.files[index]);
            }
        }
    }

    for server.config.programs {
        target := find_build_target(build_target_key(it.path, it.arguments));
        if !target || target.active {
            add_path_if_unique(*roots, it.path);
        }
    }

    changed := !same_strings(roots, server.roots) || !same_file_lists(*files, *server.program_files) || !same_file_lists(*module_dirs, *server.program_module_dirs);
    if changed {
        import_paths_changed();
        log("Roots: %", roots);

        for paths, program: module_dirs {
            log("Module directories of %: %", program, paths);
        }
    }

    free_strings(*server.roots);
    free_file_lists(*server.program_files);
    free_file_lists(*server.program_module_dirs);

    server.roots = roots;
    server.program_files = files;
    server.program_module_dirs = module_dirs;

    return changed;
}

// The same order as "jai <path>"
module_dirs_of_program :: (path: string) -> [..]string {
    result: [..]string;
    result.allocator = temp;

    array_add(*result, ..context.server.config.local_modules);
    array_add(*result, modules_directory_of_root(path));

    return result;
}

// Compiler also searches the modules directory next to the compiled file
modules_directory_of_root :: (root: string) -> string {
    return normalize_path(tprint("%/modules", path_directory(root)));
}

module_has_main :: (module: *Module) -> bool {
    for module_scope_named(module, "main") {
        if it.expression && it.expression.kind == .PROCEDURE {
            return true;
        }
    }

    return false;
}

directory_exists :: (path: string) -> bool {
    exists, ok := is_directory(path);
    return ok && exists;
}

// Module resolution

module_entry_in_directory :: (directory: string, name: string) -> string {
    candidate := tprint("%/%/module.jai", directory, name);
    if file_exists(candidate) {
        return candidate;
    }

    candidate = tprint("%/%.jai", directory, name);
    if file_exists(candidate) {
        return candidate;
    }

    return "";
}

load_target_path :: (file: *Source_File, load: *Directive_Load) -> string {
    return path_from_file(file, load.file);
}

path_from_file :: (file: *Source_File, relative: string) -> string {
    if relative.count == 0 {
        return "";
    }

    return path_join_normalized(path_directory(file.path), relative);
}

import_info_of :: (file: *Source_File, node: *Directive_Import) -> *Import_Info {
    for * file.imports {
        if it.node == node {
            return it;
        }
    }

    return null;
}

import_target_path :: (file: *Source_File, node: *Directive_Import) -> string {
    info := import_info_of(file, node);
    if info && info.path.count > 0 {
        return info.path;
    }

    return resolve_import_path(node, file);
}

directive_target_path :: (file: *Source_File, node: *Node) -> string {
    if node.kind == .DIRECTIVE_LOAD {
        return load_target_path(file, cast(*Directive_Load) node);
    }

    if node.kind == .DIRECTIVE_IMPORT {
        return import_target_path(file, cast(*Directive_Import) node);
    }

    return "";
}

directive_path_range :: (file: *Source_File, node: *Node) -> Range, found: bool {
    index := token_index_at(file, node_range(node).start);
    if index < 0 {
        return {}, false;
    }

    for i: index..min(index + 6, file.tokens.count - 1) {
        token := *file.tokens[i];
        if token.kind == .STRING {
            range := token_range(token);
            range.start.character += 1;
            range.end.character = max(range.end.character - 1, 0);
            return range, true;
        }
    }

    return {}, false;
}

program_of_file :: (file: *Source_File) -> string {
    if file.module && file.module.program {
        return file.module.program.root_path;
    }

    return "";
}

module_dirs_of :: (program: string) -> []string {
    known := file_list_of(*context.server.program_module_dirs, program);
    if known.count > 0 {
        return known;
    }

    result: [..]string;
    result.allocator = temp;

    if program.count > 0 {
        array_add(*result, ..module_dirs_of_program(program));
    }

    if context.server.jai_modules_path.count > 0 {
        array_add(*result, context.server.jai_modules_path);
    }

    return result;
}

resolve_import_path :: (import: *Directive_Import, from_file: *Source_File) -> string {
    return resolve_import_path(import, from_file, program_of_file(from_file));
}

resolve_import_path :: (import: *Directive_Import, from_file: *Source_File, program: string) -> string {
    if import.module.count == 0 {
        return "";
    }

    if import.import_kind == {
        case .MODULE;
            for module_dirs_of(program) {
                entry := module_entry_in_directory(it, import.module);
                if entry.count > 0 {
                    return normalize_path(entry);
                }
            }

            return "";

        case .FILE;
            return path_from_file(from_file, import.module);

        case .DIR;
            candidate := tprint("%/module.jai", path_from_file(from_file, import.module));
            if file_exists(candidate) {
                return candidate;
            }

            return "";

        case .STRING;
            return "";
    }

    return "";
}

import_paths_changed :: () {
    context.server.import_paths_generation += 1;
    mark_analysis_dirty();
}

get_or_create_module :: (path: string, kind: Module_Kind, name: string) -> *Module {
    ok, existing := table_find(*context.server.modules_by_path, path);
    if ok {
        first_in_graph := !is_in_graph(existing);
        imported := existing.kind == .PROGRAM && !array_find(context.server.roots, path);

        if existing.kind != kind && (first_in_graph || imported) {
            existing.kind = kind;
            free(existing.name);
            existing.name = copy_string(name);
            existing.scope_generation = -1;
        }

        return existing;
    }

    module := New(Module);
    module.kind = kind;
    module.name = copy_string(name);
    module.root_path = copy_string(path);
    table_add(*context.server.modules_by_path, module.root_path, module);
    array_add(*context.server.all_modules, module);

    return module;
}

// Graph

is_in_graph :: (module: *Module) -> bool {
    return module.graph_generation == context.server.graph_generation;
}

enqueue_module :: (queue: *[..]*Module, module: *Module, generation: int, program: *Module) {
    if module.graph_generation == generation {
        return;
    }

    module.graph_generation = generation;
    module.program = program;
    array_reset(*module.files);
    array_add(queue, module);
}

rebuild_graph :: () {
    context.server.graph_generation += 1;
    generation := context.server.graph_generation;

    queue: [..]*Module;
    queue.allocator = temp;

    if context.server.builtin_module {
        enqueue_module(*queue, context.server.builtin_module, generation, null);
    }

    if context.server.preload_module {
        enqueue_module(*queue, context.server.preload_module, generation, null);
    }

    if context.server.runtime_support_module {
        enqueue_module(*queue, context.server.runtime_support_module, generation, null);
    }

    for root: context.server.roots {
        module := get_or_create_module(root, .PROGRAM, path_filename(root));
        enqueue_module(*queue, module, generation, module);
    }

    process_queue :: (queue: *[..]*Module, generation: int) {
        index := 0;

        while index < queue.count {
            module := queue.*[index];
            index += 1;
            build_module_files(module, generation, queue);
        }

        queue.count = 0;
    }

    process_queue(*queue, generation);

    loaded: Table(string, bool);
    loaded.allocator = temp;

    for file: parsed_files() {
        for loaded_paths(file) {
            table_set(*loaded, it, true);
        }
    }

    for paths: context.server.program_files {
        for paths {
            table_set(*loaded, it, true);
        }
    }

    orphans: [..]*Source_File;
    orphans.allocator = temp;

    for pass: 0..2 {
        for file: context.server.all_files {
            if file.graph_generation == generation {
                continue;
            }

            if file.is_builtin {
                continue;
            }

            if !(file.is_open || file.in_workspace) {
                continue;
            }

            file_pass := ifx file.has_main then 0 else 1;
            if table_contains(*loaded, file.path) {
                file_pass = 2;
            }

            if file_pass != pass {
                continue;
            }

            array_add(*orphans, file);
        }
    }

    for file: orphans {
        if file.graph_generation == generation {
            continue;
        }

        if !file.parsed {
            continue;
        }

        module := get_or_create_module(file.path, .PROGRAM, path_filename(file.path));
        enqueue_module(*queue, module, generation, module);
        process_queue(*queue, generation);
    }
}

loaded_paths :: (file: *Source_File) -> [..]string {
    paths: [..]string;
    paths.allocator = temp;

    for file.loads {
        if it.active {
            array_add(*paths, it.path);
        }
    }

    return paths;
}

build_module_files :: (module: *Module, generation: int, queue: *[..]*Module) {
    root := load_file(module.root_path);
    module.root = root;
    if !root {
        return;
    }

    pending: [..]*Source_File;
    pending.allocator = temp;
    array_add(*pending, root);

    add_pending :: (pending: *[..]*Source_File, path: string) {
        file := load_file(path);
        if file {
            array_add_if_unique(pending, file);
        }
    }

    if module.kind == .PROGRAM {
        for file_list_of(*context.server.program_files, module.root_path) {
            add_pending(*pending, it);
        }
    }

    index := 0;

    while index < pending.count {
        file := pending[index];
        index += 1;

        if file.graph_generation != generation {
            file.graph_generation = generation;
            file.module = module;
            file.in_more_modules = false;
        } else if file.module != module {
            file.in_more_modules = true;

            if file.module.kind == .PROGRAM && module.kind != .PROGRAM {
                file.module = module;
            }
        }

        array_add(*module.files, file);

        for loaded_paths(file) {
            add_pending(*pending, it);
        }

        for *import_info: file.imports {
            if !import_info.active {
                continue;
            }

            outdated := import_info.path_generation != context.server.import_paths_generation;
            other_program := file.module == module && import_info.path_program != module.program;

            if import_info.path.count == 0 || outdated || other_program {
                import_info.path_generation = context.server.import_paths_generation;
                import_info.path_program = file.module.program;
                import_info.path = resolve_import_path(import_info.node, file);
            }

            if import_info.path.count == 0 {
                import_info.module = null;
                continue;
            }

            kind := ifx import_info.node.import_kind == .MODULE then Module_Kind.MODULE else .FILE_IMPORT;
            name := ifx import_info.node.import_kind == .MODULE then import_info.node.module else path_filename(import_info.path);
            target := get_or_create_module(import_info.path, kind, name);
            import_info.module = target;
            import_info.path = target.root_path;

            enqueue_module(queue, target, generation, module.program);
        }
    }
}

modules_of_file :: (file: *Source_File) -> [..]*Module {
    result: [..]*Module;
    result.allocator = temp;

    if !file.module {
        return result;
    }

    array_add(*result, file.module);

    if !file.in_more_modules {
        return result;
    }

    for context.server.all_modules {
        if it != file.module && is_in_graph(it) && array_find(it.files, file) {
            array_add(*result, it);
        }
    }

    return result;
}

program_modules :: (program: *Module) -> [..]*Module {
    result: [..]*Module;
    result.allocator = temp;

    seen: Table(*Module, bool);
    seen.allocator = temp;

    add :: (result: *[..]*Module, seen: *Table(*Module, bool), module: *Module) {
        if add_to_seen(seen, module) {
            array_add(result, module);
        }
    }

    add(*result, *seen, program);

    for always_visible_modules(program) {
        add(*result, *seen, it);
    }

    index := 0;

    while index < result.count {
        module := result[index];
        index += 1;

        for file: module.files {
            for file.imports {
                if it.active && it.module {
                    add(*result, *seen, it.module);
                }
            }
        }
    }

    return result;
}

setup_core_modules :: () {
    context.server.preload_module = null;
    context.server.runtime_support_module = null;

    if context.server.jai_modules_path.count > 0 {
        preload_path := tprint("%/Preload.jai", context.server.jai_modules_path);
        if file_exists(preload_path) {
            context.server.preload_module = get_or_create_module(preload_path, .PRELOAD, "Preload");
        }

        runtime_path := tprint("%/Runtime_Support.jai", context.server.jai_modules_path);
        if file_exists(runtime_path) {
            context.server.runtime_support_module = get_or_create_module(runtime_path, .RUNTIME_SUPPORT, "Runtime_Support");
        }
    }

    builtin_path := write_builtin_file();
    if builtin_path.count > 0 {
        context.server.builtin_module = get_or_create_module(builtin_path, .BUILTIN, "Builtin");
        file := get_or_create_file(builtin_path);
        file.is_builtin = true;
        file.in_workspace = false;
    }
}

BUILTIN_DIRECTORY :: "jails_builtin";

builtin_directories :: () -> [2]string {
    directories: [2]string;
    directories[0] = tprint("%/%", path_directory(normalize_path(get_path_of_running_executable())), BUILTIN_DIRECTORY);
    directories[1] = tprint("%/%", get_temp_directory(), BUILTIN_DIRECTORY);

    return directories;
}

write_builtin_file :: () -> string {
    source := tprint(#string DONE
%1
// The operating system the program is compiled for (compile-time constant).
OS :: Operating_System_Tag.%2;

// The CPU architecture the program is compiled for (compile-time constant).
CPU :: CPU_Tag.%3;
DONE, BUILTIN_SOURCE, context.server.target_os, context.server.target_cpu);

    for directory: builtin_directories() {
        path := tprint("%/builtin.jai", directory);

        if write_file_if_changed(path, source) {
            return normalize_path(path);
        }
    }

    log_error("Failed to write the builtin declarations file.");
    return "";
}

get_temp_directory :: () -> string {
    #if OS == .WINDOWS {
        directory := get_environment_variable("TEMP");
        if directory.count > 0 {
            return normalize_path(directory);
        }

        return "C:/Temp";
    } else {
        directory := get_environment_variable("TMPDIR");
        if directory.count > 0 {
            return trim_right(directory, "/");
        }

        return "/tmp";
    }
}

ensure_workspace_parsed :: () {
    if context.server.workspace_parsed {
        return;
    }

    if parse_workspace_files() {
        mark_analysis_dirty();
        ensure_analysis();
    }
}

parse_workspace_files :: () -> bool {
    context.server.workspace_parsed = true;

    any_new := false;

    for path: context.server.workspace_files {
        file := get_or_create_file(path);
        file.in_workspace = true;
        if !file.parsed {
            ensure_file_loaded(file);
            any_new = true;
        }
    }

    return any_new;
}
