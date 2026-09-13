VERSION :: "0.2.22";

MEMORY_DEBUG :: false;

Args :: struct {
    verbose: bool;
    profile: bool;
    jai_path: string;
    jai_exe_name: string;
}

User_Options :: struct {
    auto_insert_parentheses: bool;
    use_symbols_from_local_modules: bool;
}

Context_Model :: struct {
    pool: Pool;
    effective_type: *Struct;
    fields: []*Declaration;
}

Server :: struct {
    args: Args;
    quit := false;

    // This is from the config file
    local_modules: [..]string;
    roots: []string;
    build_root: string;
    intermediate_path: string;

    project_root: string;
    files: Table(string, *Program_File);
    files_to_be_analyzed: [..]*Program_File;
    context_model: Context_Model;

    memory_files_lock: Mutex;
    memory_files: Table(string, [..]u8); // @todo: This is probably dumb - store files as array of lines instead (is this good idea?) // @ToDo: Keep track of a modified flag per file

    diagnostics_metaprogram_path: string;

    user_options: User_Options;
}

server: Server;

// @TODO: move this to somewhere else
is_hex_digit :: (c: u32) -> bool {
    return (c >= #char "a" && c <= #char "f") || (c >= #char "A" && c <= #char "F") || (c >= #char "0" && c <= #char "9");
}

// @TODO: move this to somewhere else
decode_url :: (url: string) -> string {
    out_url := copy_string(url);

    i, j: int;
    hex: [2]u8 = .[#char "0", #char "0"];

    while i < out_url.count {

        defer {
            i += 1;
            j += 1;
        }

        if out_url[i] != #char "%" || i + 2 >= out_url.count {
            out_url[j] = out_url[i];
            continue;
        }

        if is_hex_digit(out_url[i+1]) && is_hex_digit(out_url[i+2]) {
            hex[0] = out_url[i+1];
            hex[1] = out_url[i+2];

            out_url[j] = xx string_to_int(xx hex, 16);
            i += 2;
        } else {
            out_url[j] = out_url[i];
        }
    }
    out_url.count = j;

    return out_url;
}

find_entry_file :: (root: string) -> string {

    contains_main_procedure :: (file: string) -> bool {
        content, ok := read_entire_file(file, log_errors=false);
        if !ok return false;
        defer free(content);

        return contains(content, "main ::") || contains(content, "main::");
    }

    COMMON_MAIN_PATH :: string.["src/main.jai", "main.jai"]; // Maybe build.jai ... etc?

    for path: COMMON_MAIN_PATH {
        full_path := join(root, path, separator = "/",, temp);
        if file_exists(full_path) && contains_main_procedure(full_path) {
            return path;
        }
    }


    MAX_SCANNED_FILES :: 5000;

    Scan :: struct {
        candidates: [..]string;
        scanned: int;
    }

    visit :: (info: *File_Visit_Info, scan: *Scan) {
        if info.is_directory {
            if starts_with(info.short_name, ".") || info.short_name == "node_modules" { // Probably silly... But you know...
                info.descend_into_directory = false;
            }
            return;
        }

        if scan.scanned >= MAX_SCANNED_FILES return;
        if !ends_with(info.full_name, ".jai") return;

        scan.scanned += 1;
        array_add(*scan.candidates, copy_string(info.full_name));
    }

    scan: Scan;
    scan.candidates.allocator = temp;
    {
        push_allocator(temp);
        visit_files(root, true, *scan, visit, visit_files=true, visit_directories=true);
    }

    for file: scan.candidates {
        if contains(file, "main.jai") && contains_main_procedure(file) {
            return replace(file, root, "");
        }
    }

    for file: scan.candidates {
        if contains_main_procedure(file) {
            return replace(file, root, "");
        }
    }

    return ""; // TODO: What we gonna do when we do not find any?
}

#if OS == .WINDOWS {
    DEFAULT_JAI_EXE_NAME :: "jai.exe";
} else #if OS == .MACOS {
    DEFAULT_JAI_EXE_NAME :: "jai-macos";
} else #if OS == .LINUX {
    DEFAULT_JAI_EXE_NAME :: "jai-linux";
}

find_jai_path :: (executable_name: string) -> string, string {
    result: Process_Result;
    raw_path: string;
    err: string;

    #if OS == .WINDOWS {
        result, raw_path, err = run_command("where.exe", executable_name, capture_and_return_output=true);
        path_overwrite_separators(raw_path, #char "/");
        raw_path = trim(raw_path);
    } else {
        #if OS == .MACOS {
            result, raw_path, err = run_command("whereis", "-q", executable_name, capture_and_return_output=true);
        } else { // Linux does not have the -q argument.
            result, raw_path, err = run_command("whereis", executable_name, capture_and_return_output=true);
        }

        raw_path = replace(raw_path, tprint("%:", executable_name), "");
        raw_path = trim(raw_path);

        BUFFER_SIZE :: 4096;
        buf: [BUFFER_SIZE + 1] u8;

        length := readlink(to_c_string(raw_path), buf.data, BUFFER_SIZE);
        if length > 0 {
            resolved_path := to_string(buf.data);
            if begins_with(resolved_path, "/") {
                raw_path = resolved_path;
            }
        }
    }

    if raw_path.count == 0 {
        #if OS == .MACOS || OS == .LINUX {
            if executable_name == "jai" return "", "";
            path, exe_name := find_jai_path("jai");
            return path, exe_name;
        }

        return "", "";
    }

    while contains(raw_path, "//") raw_path = replace(raw_path, "//", "/");
    path := split(raw_path, "/");

    if path.count < 2 {
        log_error("Unexpected jai executable location '%', cannot derive the Jai path from it.", raw_path);
        return "", "";
    }

    pop(*path); // jai.exe or jai
    pop(*path); // bin

    return join(..path, separator="/"), executable_name;
}

Config_File :: struct {
    local_modules: []string;
    roots: []string;
    build_root: string;
    jai_path: string;
    intermediate_path: string;
    auto_insert_parentheses := true;
    use_symbols_from_local_modules := true;
}

load_config_file :: () {
    config_path := join(server.project_root, "/jails.json");
    if !file_exists(config_path) {
        log_error("Failed to find 'jails.json' in your project root. Tried: %", config_path);
        return;
    }
    log("Attempting to load config file: %", config_path);

    config_content := read_entire_file(config_path);

    ok, config := json_parse_string(config_content, Config_File);
    if !ok {
        log("Failed to parse config file %", config_path);
        return;
    }
    log("Loaded config file %", config_path);

    for config.local_modules {
        array_add_if_unique(*server.local_modules, it);
    }

    server.roots = config.roots;
    server.build_root = config.build_root;
    server.intermediate_path = config.intermediate_path;
    server.user_options.auto_insert_parentheses = config.auto_insert_parentheses;
    server.user_options.use_symbols_from_local_modules = config.use_symbols_from_local_modules;

    if config.jai_path.count > 0 {
        server.args.jai_path = config.jai_path;
    }
}

create_diagnostics_metaprogram :: () {
    METAPROGRAM_SOURCE := #run -> string {
        project_dir := join(path_strip_filename(#file), "..");
        metaprogram_dir := tprint("%/metaprogram", project_dir);
        return read_entire_file(tprint("%/jails_diagnostics.jai", metaprogram_dir));
    };

    jails_exe_dir := trim_right(path_strip_filename(get_path_of_running_executable()), "/");
    metaprogram_dir := sprint("%/metaprogram", jails_exe_dir);
    if !make_directory_if_it_does_not_exist(metaprogram_dir) {
        log_error("Failed to create metaprogram directory!");
        return;
    }

    metaprogram_source_file_path := tprint("%/jails_diagnostics.jai", metaprogram_dir);

    if !write_entire_file(metaprogram_source_file_path, METAPROGRAM_SOURCE) {
        log_error("Failed to create metaprogram file!");
        return;
    }

    server.diagnostics_metaprogram_path = metaprogram_dir;
    log("Metaprogram file created! (%)", metaprogram_source_file_path);
}

get_root_from_initialization :: (body: LSP_Request_Message_Initialize) -> (bool, string) {
    if body.params.workspaceFolders != null && body.params.workspaceFolders.count > 0 {
        log("Workspace folders: %", body.params.workspaceFolders.*);
        uri: string = body.params.workspaceFolders.*[0].uri;
        if (uri.count > 0) {
            return true, normalize_and_copy_path(uri);
        }
    }

    if body.params.rootUri != null {
        log("Root URI: %", body.params.rootUri.*);
        uri := body.params.rootUri.*;
        if (uri.count > 0) {
            return true, normalize_and_copy_path(uri);
        }
    }

    if body.params.rootPath != null {
        log("Root Path: %", body.params.rootPath.*);
        uri := body.params.rootPath.*;
        if (uri.count > 0) {
            return true, normalize_and_copy_path(uri);
        }
    }

    return false, "";
}

handle_request :: (request: LSP_Request_Message, raw_request: string) {
    // log("Got %", request.method);

    if request.method == {
        case "shutdown";
            server.quit = true;
            lsp_respond(request.id, null);
        case "initialize";
            log("Jails version: %", VERSION);

            success, body := json_parse_string(raw_request, LSP_Request_Message_Initialize,, temp);
            if !success {
                log_error("Unable to parse initialize message");
                // @Incomplete: report error back!
                return;
            }

            create_diagnostics_metaprogram();

            // The order of precedence for establishing our project_root is:
            // - workspaceFolder (initially we only use the first path specified)
            // - rootUri
            // - rootPath
            // - cwd

            gotRootFromInitialization, rootFromInitialization := get_root_from_initialization(body);
            if gotRootFromInitialization {
                server.project_root = rootFromInitialization;
            } else {
                log_error("Unable to determine the project root!");

                cwd := get_working_directory();
                if (cwd.count > 0) {
                    // This isn't inherently erroneous, but this is useful info for the error log.
                    log_error("Falling back to the current working directory as the project root.");
                    server.project_root = normalize_and_copy_path(cwd);
                } else {
                    log_error("Unable to fallback to the current working directory as the project root. Exiting.");
                    return;
                }
            }

            log("Project Root: %", server.project_root);
            load_config_file();

            if server.build_root.count == 0 {
                server.build_root = find_entry_file(server.project_root);
            }

            if server.roots.count == 0 {
                roots := NewArray(1, string);
                roots[0] = ifx server.build_root.count > 0 then server.build_root else find_entry_file(server.project_root);
                server.roots = roots;
            }

            // Include $workingDirectory/modules as a default local module path (like a compiler)
            array_add_if_unique(*server.local_modules, "modules");

            log("Server.local_modules: %", server.local_modules);
            log("Server.roots: %", server.roots);
            log("Server.intermediate_path: %", server.intermediate_path);

            for root: server.roots {
                absolute_path: string;
                if starts_with(root, "/") {
                    absolute_path = root;
                } else {
                    absolute_path = join(server.project_root, root, separator="/",, temp);
                }

                absolute_path = normalize_path(absolute_path,, temp);
                parse_file(absolute_path, true);
            }

            // Parse Runtime Support and Preload
            {
                parse_file(tprint("%/modules/Runtime_Support.jai", server.args.jai_path), true);
                parse_file(tprint("%/modules/Preload.jai", server.args.jai_path), true);
            }


            analyze_files();

            to_send: LSP_Result_Initialize;
            lsp_respond(body.id, to_send);

            run_diagnostics();

        case "textDocument/definition";
            success, body := json_parse_string(raw_request, LSP_Request_Message_Definition,, temp);
            if !success {
                log_error("Unable to parse textDocument/definition message");
                return;
            }

            handle_goto(body);

        case "textDocument/didSave";
            success, body := json_parse_string(raw_request, LSP_Did_Save_Text_Document,, temp);
            if !success {
                log_error("Unable to parse textDocument/divSave message");
                return;
            }

            run_diagnostics();

            file_path := normalize_path(body.params.textDocument.uri,, temp);

            parse_file(file_path, true);
            analyze_files();

        case "textDocument/didOpen";
            success, body := json_parse_string(raw_request, LSP_Did_Open_Text_Document,, temp);
            if !success {
                log_error("Unable to parse textDocument/didOpen message");
                return;
            }

            file_path := normalize_path(body.params.textDocument.uri,, temp);

            content := body.params.textDocument.text;

            create_memory_file(file_path, content);

            parse_file(file_path);
            analyze_files();
            // run_diagnostics();

            log("File_path: %", file_path);

        case "textDocument/didChange";
            success, body := json_parse_string(raw_request, LSP_Did_Change_Text_Document,, temp);
            if !success {
                log_error("Unable to parse textDocument/didChange message");
                return;
            }

            file_path := normalize_path(body.params.textDocument.uri,, temp);
            edit_memory_file(file_path, body.params.contentChanges);
            parse_file(file_path, true);
            analyze_files();

        case "textDocument/documentSymbol";
            success, body := json_parse_string(raw_request, LSP_Request_Message_Document_Symbol,, temp);
            if !success {
                log_error("Unable to parse textDocument/documentSymbol message");
                return;
            }

            log("workspace/documentSymbol");

            handle_document_symbol(body);

        case "workspace/symbol";
            success, body := json_parse_string(raw_request, LSP_Request_Message_Workspace_Symbol,, temp);
            if !success {
                log_error("Unable to parse workspace/symbol message");
                return;
            }

            log("workspace/symbol");

            handle_workspace_symbol(body);

        case "textDocument/didClose";
            success, body := json_parse_string(raw_request, LSP_Did_Close_Text_Document,, temp);
            if !success {
                log_error("Unable to parse textDocument/dicClose message");
                return;
            }

            file_path := normalize_path(body.params.textDocument.uri,, temp);
            remove_memory_file(file_path);

        case "textDocument/completion";
            success, body := json_parse_string(raw_request, LSP_Request_Message_Completion,, temp);
            if !success {
                log_error("Unable to parse textDocument/completion message");
                return;
            }

            handle_completitions(body);

        case "textDocument/signatureHelp";
            success, body := json_parse_string(raw_request, LSP_Request_Message_Signature_Help,, temp);
            if !success {
                log_error("Unable to parse textDocument/completion message");
                return;
            }

            handle_signature_help(body);

        case "textDocument/hover";
            // success, body := json_parse_string(raw_request, LSP_Request_Message_Hover,, temp);
            // if !success {
            //     log_error("Unable to parse textDocument/completion message");
            //     return;
            // }

            // handle_hover(body);
    }
}

main :: () {
    init_lsp_output();

    context.logger = lsp_log;

    success: bool;
    success, server.args = parse_arguments(Args);
    if !success {
        log_error("Could not parse arguments");
        exit(1);
    }

    if server.args.jai_path.count == 0 {
        server.args.jai_path, server.args.jai_exe_name = find_jai_path(DEFAULT_JAI_EXE_NAME);
        if !server.args.jai_path {
            log_error("Failed to resolve Jai path");
            // @TODO: Send this fatal error over LSP somehow?
        } else {
            log("Jai path: % (%)", server.args.jai_path, server.args.jai_exe_name);
        }
    }

    log("Args are %", server.args);

    defer deinit(*server.files);

    set_allocators(*server.context_model.pool, context.default_allocator);

    server.files_to_be_analyzed.allocator = context.default_allocator;

    init_memory_files();
    defer deinit_memory_files();

    init_diagnostics();
    start_diagnostics_thread();

    start_parent_watchdog();

    while !server.quit {
        body, success, closed := read_message_from_stdin(,, temp);
        if closed {
            // The editor closed our stdin. Without this we would spin here forever at 100% CPU.
            log("Input closed, shutting down.");
            break;
        }
        if !success {
            log("Failed to read message. Skipping.");
            continue;
        }

        parseOK, request := json_parse_string(body, LSP_Request_Message,, temp);
        if !parseOK {
            log_error("Unable to parse as json:\n%\n\n", body);
            continue;
        }

        handle_request(request, body);

        reset_temporary_storage();
        #if MEMORY_DEBUG report_memory_leaks();
    }

    log("Shutdown");
    release(*server.context_model.pool);
    exit(0);
}

#import "Compiler";
#import "Basic"()(MEMORY_DEBUGGER=MEMORY_DEBUG);
#import "Print_Vars";
#import "Command_Line";
#import "File";
#import "File_Utilities";
#import "jaison";
#import "unicode_utils";
#import "String";
#import "Shared_Memory_Channel";
#import "Hash_Table";
#import "Random";
#import "Process";
#import "Reflection";
#import "Thread";
#import "Pool";
#import "jai_parser";
#import "Default_Allocator";
#import "System";

#load "rpc.jai";
#load "lsp_interface.jai";
#load "program.jai";
#load "diagnostics.jai";
#load "memory_files.jai";

#load "completition.jai";
#load "goto.jai";
#load "signature_help.jai";
#load "hover.jai";
#load "symbols.jai";
#load "utils.jai";

#if OS == .WINDOWS {
    #import "Windows";
} else {
    #import "POSIX";
}

// Parent watchdog.
//
// The main thread can be blocked for a long time (e.g. in parse_files_drain), so it can't be trusted to notice
// that the editor went away. Previously a stuck parse meant jails outlived the editor forever, burning CPU.
// This thread polls the parent pid and exits as soon as we get re-parented (parent died).
parent_watchdog_thread: Thread;

start_parent_watchdog :: () {
    thread_init(*parent_watchdog_thread, parent_watchdog);
    thread_start(*parent_watchdog_thread);
}

#if OS == .WINDOWS {
    // The Windows module does not expose these, so we bind what we need ourselves.
    watchdog_kernel32 :: #library,system "kernel32";

    WATCHDOG_TH32CS_SNAPPROCESS :: 0x00000002;
    WATCHDOG_SYNCHRONIZE        :: 0x00100000;
    WATCHDOG_WAIT_FOREVER       :: 0xFFFFFFFF;

    Watchdog_PROCESSENTRY32W :: struct {
        dwSize:              u32;
        cntUsage:            u32;
        th32ProcessID:       u32;
        th32DefaultHeapID:   u64;
        th32ModuleID:        u32;
        cntThreads:          u32;
        th32ParentProcessID: u32;
        pcPriClassBase:      s32;
        dwFlags:             u32;
        szExeFile:           [260]u16;
    }

    watchdog_CreateToolhelp32Snapshot :: (dwFlags: u32, th32ProcessID: u32) -> HANDLE #foreign watchdog_kernel32 "CreateToolhelp32Snapshot";
    watchdog_Process32FirstW :: (hSnapshot: HANDLE, lppe: *Watchdog_PROCESSENTRY32W) -> s32 #foreign watchdog_kernel32 "Process32FirstW";
    watchdog_Process32NextW  :: (hSnapshot: HANDLE, lppe: *Watchdog_PROCESSENTRY32W) -> s32 #foreign watchdog_kernel32 "Process32NextW";
    watchdog_OpenProcess :: (dwDesiredAccess: u32, bInheritHandle: s32, dwProcessId: u32) -> HANDLE #foreign watchdog_kernel32 "OpenProcess";

    get_parent_process_id :: () -> u32 {
        my_pid := GetCurrentProcessId();

        snapshot := watchdog_CreateToolhelp32Snapshot(WATCHDOG_TH32CS_SNAPPROCESS, 0);
        if snapshot == INVALID_HANDLE_VALUE return 0;
        defer CloseHandle(snapshot);

        entry: Watchdog_PROCESSENTRY32W;
        entry.dwSize = size_of(Watchdog_PROCESSENTRY32W);

        if watchdog_Process32FirstW(snapshot, *entry) == 0 return 0;

        while true {
            if entry.th32ProcessID == my_pid return entry.th32ParentProcessID;
            if watchdog_Process32NextW(snapshot, *entry) == 0 break;
        }

        return 0;
    }

    parent_watchdog :: (thread: *Thread) -> s64 {
        parent_pid := get_parent_process_id();
        if parent_pid == 0 {
            log_error("Parent watchdog: could not determine the parent process, relying on stdin EOF only.");
            return 0;
        }

        handle := watchdog_OpenProcess(WATCHDOG_SYNCHRONIZE, 0, parent_pid);
        if handle == null {
            log_error("Parent watchdog: could not open the parent process %, relying on stdin EOF only.", parent_pid);
            return 0;
        }

        // Blocks until the parent process terminates.
        WaitForSingleObject(handle, WATCHDOG_WAIT_FOREVER);
        log("Parent process % is gone, exiting.", parent_pid);
        exit(0);

        return 0;
    }
} else {
    parent_watchdog :: (thread: *Thread) -> s64 {
        initial_parent := getppid();

        while true {
            sleep_milliseconds(1000);
            if getppid() != initial_parent {
                log("Parent process % is gone, exiting.", initial_parent);
                exit(0);
            }
        }
        return 0;
    }
}
