// jai build.jai                  debug build -> bin/jails
// jai build.jai - -release       optimized build
// jai build.jai - -very-debug    debug build with VERY_DEBUG optimization (more checks)
// jai build.jai - -tests         also builds the test runner -> bin/jails_tests
// jai build.jai - -vscode        build and open VS Code with vscode_extension installed (Windows, macOS, Linux)

#run {
    set_build_options_dc({do_output=false});

    root_options := get_build_options();
    args := root_options.compile_time_command_line;

    release := array_find(args, "-release");
    very_debug := array_find(args, "-very-debug");
    tests := array_find(args, "-tests");
    launch_vscode := array_find(args, "-vscode");

    make_directory_if_it_does_not_exist("./bin/");

    if !build_program("Jails", "jails", "./server/main.jai", release, very_debug) {
        return;
    }

    if tests {
        if !build_program("Jails tests", "jails_tests", "./tests/tests.jai", release, very_debug) {
            return;
        }
    }

    if launch_vscode {
        open_vscode();
    }
}

build_program :: (workspace_name: string, executable_name: string, main_file: string, release: bool, very_debug: bool) -> bool {
    w := compiler_create_workspace(workspace_name);
    if !w {
        print("Workspace creation failed.\n");
        return false;
    }

    options := get_build_options(w);
    copy_commonly_propagated_fields(get_build_options(), *options);
    options.output_executable_name = executable_name;
    options.output_path = "./bin";
    options.use_natvis_compatible_types = true;

    // Windows gives 1 MB by default, other systems 8 MB.
    if options.os_target == .WINDOWS {
        options.additional_linker_arguments = string.["/STACK:8388608"];
    }

    if !release && CPU == .X64 {
        options.backend = .X64;
    }

    if release {
        set_optimization(*options, .VERY_OPTIMIZED);

        // Stack traces do a store on every call, with them the parser is ~7x slower.
        options.stack_trace = false;
    }

    if very_debug {
        set_optimization(*options, .VERY_DEBUG);
    }

    #if #exists(JAILS_DIAGNOSTICS_BUILD) {
        options.output_type = .NO_OUTPUT;
    }

    import_path: [..]string;

    for options.import_path {
        array_add(*import_path, it);
    }

    array_add(*import_path, "./modules");
    options.import_path = import_path;

    set_build_options(options, w);

    compiler_begin_intercept(w);
    add_build_file(main_file, w);
    ok := message_loop(w);
    compiler_end_intercept(w);

    return ok;
}

message_loop :: (w: Workspace) -> bool {
    options := get_build_options(w);

    while true {
        message := compiler_wait_for_message();
        if message.kind != .COMPLETE {
            continue;
        }

        complete := cast(*Message_Complete) message;
        if complete.error_code != .NONE {
            return false;
        }

        break;
    }

    return true;
}

open_vscode :: () {
    vscode_extension_directory := join(get_working_directory(), "/editors/vscode_extension");
    vscode_extension_development_path := join("--extensionDevelopmentPath=", vscode_extension_directory);
    make_directory_if_it_does_not_exist("editors/vscode_extension/out/");

    vscode_path: string;

    #if OS == .WINDOWS {
        copy_file("bin/jails.exe", "editors/vscode_extension/out/jails-win32-x64.exe");

        username, ok := get_username();
        if !ok {
            log_error("Cannot resolve Windows username. Cannot launch vscode.");
            return;
        }

        vscode_path = tprint("C:/Users/%/AppData/Local/Programs/Microsoft VS Code/Code.exe", username);
        if !file_exists(vscode_path) {
            vscode_path = "C:/Program Files/Microsoft VS Code/Code.exe"; // Maybe its installed for all users
        }
    } else {
        platform := ifx OS == .MACOS then "darwin" else "linux";
        server_path := tprint("editors/vscode_extension/out/jails-%-%", platform, ifx CPU == .ARM64 then "arm64" else "x64");

        if file_exists(server_path) {
            file_delete(server_path);
        }

        if !copy_file("bin/jails", server_path) {
            return;
        }

        chmod(temp_c_string(server_path), 0x1ed); // 0755

        vscode_path = ifx OS == .MACOS then "/Applications/Visual Studio Code.app/Contents/Resources/app/bin/code" else "code";
    }

    print("%\n", vscode_extension_development_path);
    run_command(vscode_path, "--profile=jails_dev", vscode_extension_development_path);
}

#import "Basic";
#import "Compiler";
#import "File";
#import "File_Utilities";
#import "String";
#import "Process";
#import "System";

#if OS != .WINDOWS {
    #import "POSIX";
}
