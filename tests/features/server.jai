WITHOUT_COMPILER :: "{\"compiler_diagnostics\":false}";

test_compiler_diagnostics :: () {
    workspace := temporary_workspace("compiler_diagnostics");

    broken := #string JAI
#import "Basic";

foo :: (a: int) -> int { return a; }

main :: () {
    x := foo("hi");
    print("%\n", x);
}
JAI

    path := write_file(workspace, "main.jai", broken);

    if !start_server(workspace) {
        return;
    }

    open_document(server, path);
    params := wait_diagnostics(server, {source="jai"}, COMPILER_TIMEOUT_MS);

    diagnostics: [..]*yyjson_val;
    diagnostics.allocator = temp;

    for json_array(json_get(params, "diagnostics")) {
        if json_string(json_get(it, "source")) == "jai" {
            array_add(*diagnostics, it);
        }
    }

    error := ifx diagnostics.count > 0 then diagnostics[0] else null;
    check("compiler error reported", diagnostics.count == 1 && contains(json_string(json_get(error, "message")), "Type mismatch"), params);

    argument := at(path, "foo(|\"hi\")");
    start := json_get(error, "range", "start");
    end := json_get(error, "range", "end");
    check("compiler error range", json_int(json_get(start, "line")) == argument.line && json_int(json_get(start, "character")) == argument.character && json_int(json_get(end, "character")) == argument.character + "\"hi\"".count, error);
    check("compiler related information", json_array(json_get(error, "relatedInformation")).count == 1, error);

    save_document(path, replace(broken, "foo(\"hi\")", "foo(1)",, temp));

    expect_no_compiler_errors("compiler errors cleared after fix", "main.jai");

    info_text := #string JAI
#import "Basic";
#import "Compiler";

#run compiler_report("A note from the program.", mode=.INFO);

main :: () {}
JAI

    clear_notifications(server);
    save_document(path, info_text);

    note_severity :: () -> int {
        for last_diagnostics("main.jai") {
            if contains(json_string(json_get(it, "message")), "A note from the program") {
                return json_int(json_get(it, "severity"));
            }
        }

        return -1;
    }

    wait_until(server, note_severity() >= 0, 30_000);
    info_severity := note_severity();

    INFORMATION :: 3;
    check("compiler info is reported as information", info_severity == INFORMATION, tprint("severity %", info_severity));

    other := write_file(workspace, "other.jai", "// helper() is missing\n");

    uses_helper := #string JAI
#import "Basic";
#load "other.jai";

main :: () {
    helper();
}
JAI

    clear_notifications(server);
    save_document(path, uses_helper);

    params = wait_diagnostics(server, {uri_suffix="main.jai", source="jai"}, COMPILER_TIMEOUT_MS);
    check("error about a missing procedure", json_array(json_get(params, "diagnostics")).count > 0, params);

    open_document(server, other, "helper :: () {}\n");
    write_entire_file(other, "helper :: () {}\n");
    notify(server, "textDocument/didSave", document_params(other));

    expect_no_compiler_errors("error cleared by saving another file", "main.jai");
}

test_added_strings :: () {
    workspace := temporary_workspace("added_strings");

    code := #string JAI
#import "Basic";

Test_T :: struct (N: s64) {
    #insert -> string {
        builder: String_Builder;
        for 0..N print_to_builder(*builder, "val%: string;", it);
        return builder_to_string(*builder);
    }
}

Lit :: struct {
    #insert "a: int; b: float;";
}

typed :: (x: $T) {
    #insert #run tprint("y: % = x;", T);
}

same :: (x: $T) {
    #insert "z := 1;";
}

main :: () {
    t: Test_T(2);
    l: Lit;
    typed(1);
    typed("s");
    same(1);
    same("s");
}
JAI

    path := write_file(workspace, "main.jai", code);

    if !start_server(workspace) {
        return;
    }

    open_document(server, path);

    info := wait_inserted_chunks(1);
    check("added strings read after a successful run", json_int(json_get(info, "generation")) == 1, info);

    all_well_formed := json_array(json_get(info, "chunks")).count > 0;

    for json_array(json_get(info, "chunks")) {
        if !json_bool(json_get(it, "parentsOk")) || json_bool(json_get(it, "syntaxErrors")) {
            all_well_formed = false;
        }
    }

    check("chunks parse without errors under their root", all_well_formed, info);

    generated := inserted_chunks_at(info, path, line_of(path, "#insert -> string"));
    check("chunk of #insert -> string", generated.count == 1 && chunk_names(generated[0]) == "val0 val1 val2", list_chunks(generated));

    file := ifx generated.count == 1 then json_string(json_get(generated[0], "file")) else "";
    check("chunk nodes are in the added strings file", contains(file, "/.build/.added_strings_w") && ends_with(file, ".jai"), file);

    literal := inserted_chunks_at(info, path, line_of(path, "#insert \"a: int;"));
    check("chunk of #insert of a literal", literal.count == 1 && chunk_names(literal[0]) == "a b", list_chunks(literal));

    typed := inserted_chunks_at(info, path, line_of(path, "#insert #run tprint"));
    check("every instance of polymorphic code has its chunk", typed.count == 2 && chunk_names(typed[0]) == "y" && chunk_names(typed[1]) == "y", list_chunks(typed));

    same := inserted_chunks_at(info, path, line_of(path, "#insert \"z := 1;\""));
    check("same code of more instances is kept once", same.count == 1 && json_int(json_get(same[0], "instances")) == 2, list_chunks(same));

    build_string := false;

    for json_array(json_get(info, "chunks")) {
        if json_string(json_get(it, "kind")) == "BUILD_STRING" && chunk_names(it) == "JAILS_DIAGNOSTICS_BUILD" {
            build_string = true;
        }
    }

    check("add_build_string of the diagnostics metaprogram", build_string, info);

    expect_hover("hover of #insert shows the generated code", at(path, "#i|nsert -> string"), "Generated code", "val0: string;val1: string;val2: string;", ".added_strings_w");
    expect_hover("hover of #insert shows every variant", at(path, "#i|nsert #run tprint"), "variant 2 of 2", "y: s64 = x;", "y: string = x;");
    expect_hover("hover of #insert shows the number of instances", at(path, "#i|nsert \"z := 1;\""), "2 instances", "z := 1;");

    change_settings("{\"hover_inserted_code\": false}");
    expect_hover("hover of #insert without the generated code when disabled", at(path, "#i|nsert -> string"), "#insert", "!Generated code");
    change_settings("{\"hover_inserted_code\": true}");

    broken := replace(code, "    #insert \"a: int; b: float;\";\n", "    #insert \"a: int; b: float;\";\n    #insert \"c: int;\";\n",, temp);
    broken = replace(broken, "    same(\"s\");\n", "    same(\"s\");\n    undefined_thing();\n",, temp);
    save_document(path, broken);

    _, failed := wait_diagnostics(server, {uri_suffix="main.jai", source="jai"}, COMPILER_TIMEOUT_MS);
    info = inserted_chunks();
    added_line := line_of(path, "#insert \"c: int;\"");
    check("failed run keeps the previous chunks", failed && json_int(json_get(info, "generation")) == 1 && inserted_chunks_at(info, path, added_line).count == 0, info);

    expect_hover("hover of #insert without generated code", at(path, "#i|nsert \"c: int;\""), "No generated code", "Inserts code");

    save_document(path, replace(broken, "    undefined_thing();\n", "",, temp));

    info = wait_inserted_chunks(2);
    added := inserted_chunks_at(info, path, added_line);
    check("successful run replaces the chunks", json_int(json_get(info, "generation")) == 2 && added.count == 1 && chunk_names(added[0]) == "c", info);
}

inserted_chunks :: () -> *yyjson_val {
    return execute_command("jails.insertedChunks");
}

// Compiler runs in the background, we ask until the chunks of the run are there.
wait_inserted_chunks :: (generation: int, timeout_ms := 30_000) -> *yyjson_val {
    wait_until(server, json_int(json_get(inserted_chunks(), "generation")) >= generation, timeout_ms);
    return inserted_chunks();
}

inserted_chunks_at :: (info: *yyjson_val, path: string, line: int) -> [..]*yyjson_val {
    result: [..]*yyjson_val;
    result.allocator = temp;

    for json_array(json_get(info, "chunks")) {
        if json_string(json_get(it, "insertPath")) == path && json_int(json_get(it, "insertLine")) == line {
            array_add(*result, it);
        }
    }

    return result;
}

chunk_names :: (chunk: *yyjson_val) -> string {
    names: [..]string;
    names.allocator = temp;

    for json_array(json_get(chunk, "names")) {
        array_add(*names, json_string(it));
    }

    return join(..names, " ",, temp);
}

list_chunks :: (chunks: []*yyjson_val) -> string {
    texts: [..]string;
    texts.allocator = temp;

    for chunks {
        array_add(*texts, json_text(it));
    }

    return join(..texts, "\n",, temp);
}

test_new_project :: () {
    workspace := temporary_workspace("new_project");
    path := write_file(workspace, "main.jai", "");

    if !start_server(workspace) {
        return;
    }

    open_document(server, path, "");
    save_document(path, "#import \"Basic\";\nmain :: () {\n    log();\n}\n");

    params, found := wait_diagnostics(server, {source="jai"}, COMPILER_TIMEOUT_MS);
    check("diagnostics after the first save", found && json_array(json_get(params, "diagnostics")).count > 0, params);

    related_uris: [..]string;

    for diagnostic: json_array(json_get(params, "diagnostics")) {
        for json_array(json_get(diagnostic, "relatedInformation")) {
            array_add(*related_uris, json_string(json_get(it, "location", "uri")));
        }
    }

    all_valid := related_uris.count > 0;

    for related_uris {
        if !begins_with(it, "file:///") || contains(it, "%20") {
            all_valid = false;
        }
    }

    check("related information URIs are valid", all_valid, related_uris);

    save_document(path, "#import \"Basic\";\nmain :: () {\n    log(\"hi\");\n}\n");

    expect_no_compiler_errors("diagnostics cleared after the fix", "main.jai");

    missing_directory_logged := false;

    for log_messages(server) {
        if contains(it, "Unable to open directory") {
            missing_directory_logged = true;
        }
    }

    check("no error for a missing modules directory", !missing_directory_logged);
}

// What the server compiles for diagnostics, paths from the workspace. Metaprograms have `*` in front.
build_targets :: (workspace: string) -> [..]string {
    result: [..]string;
    result.allocator = temp;

    for json_array(execute_command("jails.buildTargets")) {
        path := json_string(json_get(it, "path"));
        name := slice(path, workspace.count + 1, path.count - workspace.count - 1);
        array_add(*result, ifx json_bool(json_get(it, "metaprogram")) then tprint("*%", name) else name);
    }

    quick_sort(result, compare);
    return result;
}

COMPILER_TIMEOUT_MS :: 30_000;

// Opens the file and waits for its compiler error.
expect_compiler_error :: (name: string, path: string, uri_suffix: string, message_part: string) {
    open_document(server, path);
    params, found := wait_diagnostics(server, {uri_suffix=uri_suffix, source="jai"}, COMPILER_TIMEOUT_MS);
    check(name, found && contains(json_text(params), message_part), params);
}

expect_no_compiler_errors :: (name: string, uri_suffix: string) {
    _, cleared := wait_diagnostics(server, {uri_suffix=uri_suffix, require_empty=true}, COMPILER_TIMEOUT_MS);
    check(name, cleared);
}

expect_build_targets :: (name: string, workspace: string, wanted: string) {
    wait_until(server, list_text(build_targets(workspace)) == wanted, DEFAULT_TIMEOUT_MS);

    targets := list_text(build_targets(workspace));
    check(name, targets == wanted, targets);
}

// Compiler runs in the background, we wait until it compiled the targets (after the last clear_notifications).
wait_compiled :: (targets: ..string, timeout_ms := 60_000) -> bool {
    all_compiled :: (targets: []string) -> bool {
        for targets {
            if compiled_count(it) == 0 {
                return false;
            }
        }

        return true;
    }

    return wait_until(server, all_compiled(targets), timeout_ms);
}

compiled_count :: (target: string) -> int {
    count := 0;

    for log_messages(server) {
        if begins_with(it, "Compiler finished ") && contains(it, tprint("/% in ", target)) {
            count += 1;
        }
    }

    return count;
}

compiled_without_errors :: (target: string) -> bool {
    if !wait_compiled(target) {
        return false;
    }

    for log_messages(server) {
        if begins_with(it, "Compiler finished ") && contains(it, tprint("/% in ", target)) && !contains(it, "with exit code 0,") {
            return false;
        }
    }

    return true;
}

// Diagnostics of the file that were published last.
last_diagnostics :: (uri_suffix: string) -> []*yyjson_val {
    last: *yyjson_val;

    for notifications_of(server, "textDocument/publishDiagnostics") {
        if ends_with(json_string(json_get(it, "uri")), uri_suffix) {
            last = it;
        }
    }

    return json_array(json_get(last, "diagnostics"));
}

test_first_jai :: () {
    workspace := temporary_workspace("first_jai");
    write_file(workspace, "first.jai", "#run {\n    // add_build_file(\"src/main.jai\", w);\n}\n");
    write_file(workspace, "src/main.jai", "main :: () {}\n");

    if !start_server(workspace, WITHOUT_COMPILER) {
        return;
    }

    expect_build_targets("first.jai that builds nothing is not a build target", workspace, "[src/main.jai]");
}

// Messages shown to the user (window/showMessage) that have the text.
shown_messages :: (part: string) -> int {
    count := 0;

    for notifications_of(server, "window/showMessage") {
        if contains(json_string(json_get(it, "message")), part) {
            count += 1;
        }
    }

    return count;
}

// Folder of programs: every file with main is compiled on its own, nothing has to be set up.
test_programs_with_main :: () {
    workspace := temporary_workspace("programs_with_main");
    client := write_file(workspace, "client.jai", "#import \"Basic\";\n#load \"shared.jai\";\n\nmain :: () {\n    foo: s8 = 128;\n}\n");
    tool := write_file(workspace, "tools/server.jai", "#import \"Basic\";\n#load \"../shared.jai\";\n\nmain :: () {\n    bar: u8 = 256;\n}\n");
    shared := write_file(workspace, "shared.jai", "// main :: () {}\nNAME :: \"main :: () {}\";\n");
    library := write_file(workspace, "library.jai", "helper :: () {}\n");

    if !start_server(workspace) {
        return;
    }

    expect_build_targets("programs with main are the build targets", workspace, "[client.jai, tools/server.jai]");

    expect_compiler_error("error of the opened program", client, "client.jai", "Loss of information");

    expect_compiler_error("error of the other program", tool, "tools/server.jai", "signedness mismatch");

    _, cleared := wait_diagnostics(server, {uri_suffix="client.jai", require_empty=true}, 500);
    check("errors of the first program stay", !cleared);

    // Each program was compiled once, opening a file again compiles nothing.
    open_document(server, shared);
    open_document(server, library);
    request(server, "textDocument/documentSymbol", document_params(library));
    check("programs are compiled once when their files are opened", compiled_count("client.jai") == 1 && compiled_count("tools/server.jai") == 1);
    check("nobody is asked to set roots", shown_messages("`roots`") == 0);

    save_document(client, "#import \"Basic\";\n#load \"shared.jai\";\n\nmain :: () {\n}\n");
    save_document(tool, "#import \"Basic\";\n#load \"../shared.jai\";\n\nmain :: () {\n}\n");

    expect_no_compiler_errors("errors go away after the fix", "client.jai");

    // File of both programs is compiled in both, its error is shown once.
    wait_compiled("client.jai", "tools/server.jai");
    clear_notifications(server);
    save_document(shared, "NAME :: missing_name;\n");

    compiled := wait_compiled("client.jai", "tools/server.jai");
    errors := last_diagnostics("shared.jai");
    check("saved file is compiled in every program that loads it", compiled);
    check("the same error of more programs is shown once", errors.count == 1, tprint("% errors", errors.count));

    // Program that lost its main is not compiled anymore and its errors go away.
    save_document(shared, "NAME :: 1;\n");
    save_document(tool, "#load \"../shared.jai\";\n\nmain :: () {\n    bar: u8 = 256;\n}\n");
    _, found := wait_diagnostics(server, {uri_suffix="tools/server.jai", source="jai"}, COMPILER_TIMEOUT_MS);

    save_document(tool, "#load \"../shared.jai\";\n\nbar: u8 = 256;\n");
    _, cleared = wait_diagnostics(server, {uri_suffix="tools/server.jai", require_empty=true}, COMPILER_TIMEOUT_MS);

    targets := build_targets(workspace);
    check("program without main is not a build target", found && cleared && list_text(targets) == "[client.jai]", targets);
}

// Paths of the config are relative to the project root.
test_config_paths :: () {
    workspace := temporary_workspace("config_paths");
    app := write_file(workspace, "src/app.jai", "#import \"Basic\";\n#import \"Helper\";\n\nmain :: () {\n    value := helper_value();\n    foo: s8 = 128;\n}\n");
    write_file(workspace, "libs/Helper/module.jai", "helper_value :: () -> int {\n    return 1;\n}\n");

    if !start_server(workspace, "{\"roots\":[\"src/app.jai\"],\"local_modules\":[\"libs\"],\"intermediate_path\":\"out/tmp\"}") {
        return;
    }

    expect_compiler_error("program compiles with an intermediate path", app, "src/app.jai", "Loss of information");

    intermediate, ok := is_directory(tprint("%/out/tmp", workspace));
    default_one := is_directory(tprint("%/src/.build", workspace));
    check("intermediate files are in the configured directory", ok && intermediate && !default_one);

    expect_hover("module from a configured directory", at(app, "helper_|value()"), "helper_value :: () -> int");
}

// A file loaded by more programs is in all of them.
test_shared_files :: () {
    workspace := temporary_workspace("shared_files");

    client := write_file(workspace, "client.jai", "#import \"Kit\";\n#load \"shared/shared.jai\";\n\nmain :: () {\n    value := shared_value() + nested_value();\n    kit := kit_value() + kit_internal();\n}\n\nOWNER :: \"client\";\n");
    tool := write_file(workspace, "tools/server.jai", "#load \"../shared/shared.jai\";\n\nmain :: () {\n    value := shared_value() + nested_value();\n    name := OWNER;\n}\n\nOWNER :: \"server\";\n");
    shared := write_file(workspace, "shared/shared.jai", "#load \"nested.jai\";\n\nshared_value :: () -> int {\n    return 1;\n}\n\nowner :: () -> string {\n    return OWNER;\n}\n");
    nested := write_file(workspace, "shared/nested.jai", "nested_value :: () -> int {\n    return 2;\n}\n");

    // File of a module that a program loads on its own.
    kit := write_file(workspace, "modules/Kit/module.jai", "#load \"internal.jai\";\n\nkit_value :: () -> int {\n    return kit_internal();\n}\n\n#scope_module\n\nKIT_BASE :: 3;\n");
    internal := write_file(workspace, "modules/Kit/internal.jai", "kit_internal :: () -> int {\n    return KIT_BASE;\n}\n");
    kit_test := write_file(workspace, "tests/kit_test.jai", "#load \"../modules/Kit/internal.jai\";\n\nmain :: () {\n    value := kit_internal();\n}\n\nKIT_BASE :: 5;\n");

    if !start_server(workspace, WITHOUT_COMPILER) {
        return;
    }

    expect_build_targets("programs that share files", workspace, "[client.jai, tests/kit_test.jai, tools/server.jai]");

    for string.[client, tool] {
        expect_definition("shared file from each program", at(it, "|shared_value()"), at(shared, "shared_value ::"));
        expect_definition("file that the shared file loads", at(it, "|nested_value()"), at(nested, "nested_value ::"));
    }

    expect_definition("each program sees its own declaration", at(tool, "name := |OWNER"), at(tool, "OWNER ::"));

    // The shared file sees the names of one of the programs.
    expect_hover("shared file sees a program that loads it", at(shared, "return |OWNER"), "OWNER : string :");

    expect_definition("file of a module from the program that imports it", at(client, "+ |kit_internal()"), at(internal, "kit_internal ::"));
    expect_definition("file of a module inside the module", at(kit, "return |kit_internal()"), at(internal, "kit_internal ::"));
    expect_definition("file of a module from the program that loads it", at(kit_test, "|kit_internal()"), at(internal, "kit_internal ::"));
    expect_definition("file of a module sees its module", at(internal, "return |KIT_BASE"), at(kit, "KIT_BASE ::"));

    // The program that loads the file of the module goes first.
    if !start_server(workspace, "{\"compiler_diagnostics\":false,\"roots\":[\"tests/kit_test.jai\",\"client.jai\"]}") {
        return;
    }

    expect_definition("file of a module sees its module after the program", at(internal, "return |KIT_BASE"), at(kit, "KIT_BASE ::"));
    expect_definition("module has its file after the program", at(client, "+ |kit_internal()"), at(internal, "kit_internal ::"));
}

// The program with main is found by its declaration, also when main is in a loaded file or under #if.
test_main_program :: () {
    workspace := temporary_workspace("main_program");
    write_file(workspace, "app.jai", "#load \"entry.jai\";\n");
    write_file(workspace, "entry.jai", "#if true {\n    main :: () {}\n}\n");
    write_file(workspace, "notes.jai", "// main :: () {}\nmain_text :: \"main :: () {}\";\n");
    write_file(workspace, "examples/demo.jai", "main :: () {}\n");
    write_file(workspace, "jails.json", "{\"exclude\": [\"examples\"]}\n");

    if !start_server(workspace, WITHOUT_COMPILER) {
        return;
    }

    expect_build_targets("root of the program with main", workspace, "[app.jai]");

    // Configured roots are compiled also without main, by the configured metaprogram when there is one.
    workspace = temporary_workspace("main_program_roots");
    write_file(workspace, "code/game.jai", "main :: () {}\n");
    write_file(workspace, "code/script.jai", "#run {}\n");
    write_file(workspace, "jails.json", "{\"roots\": [\"code/game.jai\", \"code/script.jai\"]}\n");

    if !start_server(workspace, WITHOUT_COMPILER) {
        return;
    }

    expect_build_targets("configured roots are build targets", workspace, "[code/game.jai, code/script.jai]");

    write_file(workspace, "build.jai", "#run {}\n");
    write_file(workspace, "jails.json", "{\"roots\": [\"code/game.jai\", \"code/script.jai\"], \"build_root\": \"build.jai\"}\n");

    if !start_server(workspace, WITHOUT_COMPILER) {
        return;
    }

    expect_build_targets("configured roots belong to the metaprogram", workspace, "[*build.jai]");
}

// Metaprogram tells us what it builds: the program is compiled through it and its import paths are known.
test_metaprogram :: () {
    workspace := temporary_workspace("metaprogram");

    write_file(workspace, "build.jai", #string JAI
#import "Basic";
#import "Compiler";

#run {
    set_build_options_dc(.{do_output = false});

    w := compiler_create_workspace("Game");

    paths: [..]string;
    options := get_build_options(w);
    array_add(*paths, ..options.import_path);
    array_add(*paths, "code/libs");
    options.import_path = paths;
    options.output_executable_name = "game";
    set_build_options(options, w);

    directory := "code";
    add_build_file(tprint("%/game.jai", directory), w);
}
JAI);

    game := write_file(workspace, "code/game.jai", "#import \"Basic\";\n#import \"Helper\";\n#load \"shared.jai\";\n\nmain :: () {\n    value := helper_value();\n    foo: s8 = 128;\n}\n");
    shared := write_file(workspace, "code/shared.jai", "SHARED :: 1;\n");
    write_file(workspace, "code/libs/Helper/module.jai", "helper_value :: () -> int {\n    return 1;\n}\n");
    tool := write_file(workspace, "tools/tool.jai", "#import \"Basic\";\n#load \"../code/shared.jai\";\n\nmain :: () {\n    bar: u8 = 256;\n}\n");

    if !start_server(workspace) {
        return;
    }

    expect_compiler_error("error of the program that the metaprogram builds", game, "code/game.jai", "Loss of information");

    expect_build_targets("the built program is not compiled on its own", workspace, "[*build.jai, tools/tool.jai]");

    files: [..]string;
    files.allocator = temp;

    for json_array(execute_command("jails.buildTargets")) {
        for json_array(json_get(it, "files")) {
            array_add(*files, json_string(it));
        }
    }

    check("file added with a path made at compile time", files.count == 1 && ends_with(files[0], "/code/game.jai"), list_text(files));

    expect_hover("module from an import path of the metaprogram", at(game, "helper_|value()"), "helper_value :: () -> int");

    expect_compiler_error("error of a program next to the metaprogram", tool, "tools/tool.jai", "signedness mismatch");
    check("the built program was compiled only by the metaprogram", compiled_count("code/game.jai") == 0 && compiled_count("build.jai") == 1);

    save_document(game, "#import \"Basic\";\n#import \"Helper\";\n#load \"shared.jai\";\n\nmain :: () {\n    value := helper_value();\n}\n");
    save_document(tool, "#import \"Basic\";\n#load \"../code/shared.jai\";\n\nmain :: () {\n}\n");

    expect_no_compiler_errors("error goes away after the fix", "code/game.jai");

    wait_compiled("build.jai", "tools/tool.jai");
    clear_notifications(server);
    save_document(shared, "SHARED :: missing_name;\n");

    compiled := wait_compiled("build.jai", "tools/tool.jai");
    errors := last_diagnostics("code/shared.jai");
    check("file of both is compiled by the metaprogram and by the program", compiled && errors.count == 1, tprint("% errors", errors.count));

    // Saving a file of one program does not compile the other one.
    clear_notifications(server);
    save_document(tool, "#import \"Basic\";\n#load \"../code/shared.jai\";\n\nmain :: () {\n    print(\"tool\\n\");\n}\n");

    compiled = wait_compiled("tools/tool.jai");
    check("only the program of the saved file is compiled", compiled && compiled_count("build.jai") == 0);

    // The metaprogram asks for an executable, we compile only for the errors.
    clear_notifications(server);
    save_document(shared, "SHARED :: 1;\n");

    executable := tprint("%/game%", workspace, ifx OS == .WINDOWS then ".exe" else "");
    compiled = wait_compiled("build.jai", "tools/tool.jai");
    check("nothing is written when the program compiles", compiled && last_diagnostics("code/shared.jai").count == 0 && !file_exists(executable));

    if !start_server(workspace, "{\"diagnostics_output\":true}") {
        return;
    }

    compiled = wait_compiled("build.jai");
    check("output is written when it is turned on", compiled && file_exists(executable));

    save_document(game, "#import \"Helper\";\n\nmain :: () {\n    value := helper_value();\n    foo: s8 = 128;\n}\n");

    if !start_server(workspace, WITHOUT_COMPILER) {
        return;
    }

    compiled = wait_compiled("build.jai");
    expect_build_targets("metaprogram runs also without diagnostics", workspace, "[*build.jai, tools/tool.jai]");
    expect_hover("so its import paths are known", at(game, "helper_|value()"), "helper_value :: () -> int");
    check("but nothing else is compiled or reported", compiled && compiled_count("tools/tool.jai") == 0 && last_diagnostics("code/game.jai").count == 0);
}

test_programs :: () {
    workspace := temporary_workspace("programs");

    write_file(workspace, "first.jai", #string JAI
#import "Basic";
#import "Compiler";

#run {
    set_build_options_dc(.{do_output = false});

    release := array_find(get_build_options(1).compile_time_command_line, "-release");
    add_build_file(ifx release then "release.jai" else "debug.jai", compiler_create_workspace("App"));
}
JAI);

    write_file(workspace, "debug.jai", "main :: () {}\n");
    release := write_file(workspace, "release.jai", "main :: () {\n    foo: s8 = 128;\n}\n");
    write_file(workspace, "jails.json", "{\"programs\": [{\"path\": \"first.jai\", \"arguments\": [\"-release\"]}], \"detect_programs\": false}\n");

    if !start_server(workspace) {
        return;
    }

    expect_compiler_error("program is compiled with its arguments", release, "release.jai", "Loss of information");
    expect_build_targets("only the configured program is compiled", workspace, "[*first.jai]");

    write_file(workspace, "jails.json", "{\"programs\": [{\"path\": \"first.jai\"}, {\"path\": \"first.jai\", \"arguments\": [\"-release\"]}]}\n");

    if !start_server(workspace, WITHOUT_COMPILER) {
        return;
    }

    expect_build_targets("programs are added to the detected ones", workspace, "[*first.jai, *first.jai]");

    write_file(workspace, "jails.json", "{\"programs\": [{\"path\": \"first.jai\", \"workspaces\": [{\"files\": [\"release.jai\"]}]}]}\n");
    expect_build_targets("configured workspace belongs to the metaprogram", workspace, "[*first.jai]");

    write_file(workspace, "jails.json", "{}\n");
    expect_build_targets("workspace removed from the config is forgotten", workspace, "[*first.jai, release.jai]");

    write_file(workspace, "jails.json", "{\"roots\": [\"debug.jai\"]}\n");

    if !start_server(workspace) {
        return;
    }

    expect_build_targets("configured program is built by the detected metaprogram", workspace, "[*first.jai, release.jai]");
    check("and it is not compiled on its own", compiled_count("first.jai") == 1 && compiled_count("debug.jai") == 0);
}

test_program_modules :: () {
    PROGRAM :: "#import \"Lib\";\n\nmain :: () {\n    value := lib_value();\n}\n";

    workspace := temporary_workspace("program_modules");
    write_file(workspace, "client/libs/Lib/module.jai", "lib_value :: () -> int { return 1; }\n");
    write_file(workspace, "client/modules/Lib/module.jai", "lib_value :: () -> bool { return true; }\n");
    write_file(workspace, "server/libs/Lib/module.jai", "lib_value :: () -> string { return \"\"; }\n");
    client := write_file(workspace, "client/client.jai", PROGRAM);
    server := write_file(workspace, "server/server.jai", PROGRAM);

    write_file(workspace, "jails.json", #string JSON
{
    "programs": [
        {"path": "client/client.jai", "import_dirs": ["client/libs"], "workspaces": [{"files": ["client/client.jai"]}]},
        {"path": "server/server.jai", "import_dirs": ["server/libs"]}
    ]
}
JSON);

    if !start_server(workspace) {
        return;
    }

    expect_hover("module of the first program", at(client, "lib_|value()"), "lib_value :: () -> int");
    expect_hover("module of the second program", at(server, "lib_|value()"), "lib_value :: () -> string");

    check("both programs compile with their modules", compiled_without_errors("client/client.jai") && compiled_without_errors("server/server.jai"));

    write_file(workspace, "jails.json", #string JSON
{
    "programs": [
        {
            "path": "build.jai",
            "workspaces": [
                {"files": ["client/client.jai"], "import_dirs": ["client/libs"]},
                {"files": ["server/server.jai"], "import_dirs": ["server/libs"]}
            ]
        }
    ]
}
JSON);

    if !start_server(workspace, WITHOUT_COMPILER) {
        return;
    }

    expect_hover("module of the first configured workspace", at(client, "lib_|value()"), "lib_value :: () -> int");
    expect_hover("module of the second configured workspace", at(server, "lib_|value()"), "lib_value :: () -> string");

    write_file(workspace, "jails.json", "{}\n");
    write_file(workspace, "build.jai", #string JAI
#import "Basic";
#import "Compiler";

#run {
    set_build_options_dc(.{do_output = false});

    for string.["client", "server"] {
        w := compiler_create_workspace(it);

        paths: [..]string;
        options := get_build_options(w);
        array_add(*paths, ..options.import_path);
        array_add(*paths, tprint("%/libs", it));
        options.import_path = paths;
        set_build_options(options, w);

        add_build_file(tprint("%/%.jai", it, it), w);
    }
}
JAI);

    if !start_server(workspace) {
        return;
    }

    wait_compiled("build.jai");
    expect_build_targets("both programs are built by the metaprogram", workspace, "[*build.jai]");
    expect_hover("import path of the first workspace", at(client, "lib_|value()"), "lib_value :: () -> int");
    expect_hover("import path of the second workspace", at(server, "lib_|value()"), "lib_value :: () -> string");
}

test_module_directories :: () {
    BUILD :: #string JAI
#import "Basic";
#import "Compiler";

#run {
    set_build_options_dc(.{do_output = false});

    w := compiler_create_workspace("Game");
    options := get_build_options(w);
    default := options.import_path;

    options.import_path = .["src/modules"];
    set_build_options(options, w);

    options.import_path = %;
    set_build_options(options, w);

    add_build_file("src/main.jai", w);
}
JAI

    workspace := temporary_workspace("module_directories");
    write_file(workspace, "src/modules/Lib/module.jai", "lib_value :: () -> int { return 1; }\n");
    write_file(workspace, "modules/Lib/module.jai", "lib_value :: () -> string { return \"\"; }\n");
    main := write_file(workspace, "src/main.jai", "#import \"Lib\";\n\nmain :: () {\n    value: int = lib_value();\n}\n");

    if !start_server(workspace) {
        return;
    }

    open_document(server, main);
    check("compiler finds the module next to the program", compiled_without_errors("src/main.jai"));
    expect_hover("and the analysis too", at(main, "lib_|value()"), "lib_value :: () -> int");

    tool := write_file(workspace, "tools/tool.jai", "#import \"Lib\";\n\nmain :: () {\n    value := lib_value();\n}\n");
    expect_compiler_error("modules in the project root are only for programs next to them", tool, "tools/tool.jai", "Unable to find a module");
    expect_no_definition("and the analysis doesn't find them either", at(tool, "lib_|value()"));
    expect_completion("or offer them", {tool, "#import \"Lib\""}, "#import \"", "Basic", "!Lib");

    write_file(workspace, "jails.json", "{\"programs\": [{\"path\": \"build.jai\", \"workspaces\": [{\"files\": [\"src/main.jai\"], \"import_dirs\": [\"src/modules\"]}]}]}\n");
    build := write_file(workspace, "build.jai", tprint(BUILD, "default"));

    if !start_server(workspace) {
        return;
    }

    expect_compiler_error("compiler uses the last import path of the workspace", main, "src/main.jai", "Type mismatch");
    expect_hover("and the analysis too, also when the config says something else", at(main, "lib_|value()"), "lib_value :: () -> string");

    write_file(workspace, "modules/Only/module.jai", "only :: 1;\n");
    save_document(main, "#import \"Only\";\n\nmain :: () {\n    value := only;\n}\n");
    expect_definition_in("default import path is next to the metaprogram", at(main, "on|ly;"), "/modules/Only/module.jai");

    save_document(build, tprint(BUILD, ".[\"src/modules\", default[default.count - 1]]"));
    expect_compiler_error("but not when the metaprogram replaces it", main, "src/main.jai", "Unable to find a module");
    expect_no_definition("and the analysis doesn't search it either", at(main, "on|ly;"));

    save_document(build, tprint(BUILD, ".[\"src/modules\"]"));
    expect_compiler_error("error without a location is in the metaprogram", build, "build.jai", "'Runtime_Support'");
}

test_replaced_module :: () {
    PROGRAM :: "#import \"Hash\";\n\nmain :: () {\n    value: % = get_hash(1);\n}\n";

    workspace := temporary_workspace("replaced_module");
    write_file(workspace, "client/modules/Hash/module.jai", "get_hash :: (x: int) -> string { return \"\"; }\n");
    client := write_file(workspace, "client/client.jai", tprint(PROGRAM, "string"));
    server := write_file(workspace, "server/server.jai", tprint(PROGRAM, "u32"));
    tool := write_file(workspace, "tools/tool.jai", tprint(PROGRAM, "u32"));
    write_file(workspace, "jails.json", "{\"programs\": [{\"path\": \"client/client.jai\"}, {\"path\": \"server/server.jai\"}], \"detect_programs\": false}\n");

    if !start_server(workspace) {
        return;
    }

    expect_definition_in("module of the program replaces the standard one", at(client, "get_|hash(1)"), "client/modules/Hash/module.jai");
    expect_definition_in("but not for another program", at(server, "get_|hash(1)"), "/modules/Hash.jai");
    expect_definition_in("or for one that is not in the config", at(tool, "get_|hash(1)"), "/modules/Hash.jai");
    check("the same as in the compiler", compiled_without_errors("client/client.jai") && compiled_without_errors("server/server.jai"));
}

test_shared_module :: () {
    PROGRAMS :: string.["client", "server"];

    workspace := temporary_workspace("shared_module");
    write_file(workspace, "jails.json", "{\"programs\": [{\"path\": \"client/client.jai\", \"import_dirs\": [\"modules\"]}, {\"path\": \"server/server.jai\", \"import_dirs\": [\"modules\"]}]}\n");
    write_file(workspace, "modules/Shared/module.jai", "#import \"Lib\";\n\nshared :: () {\n    lib();\n}\n");

    for PROGRAMS {
        write_file(workspace, tprint("%/modules/Lib/module.jai", it), "lib :: () {}\n");
        write_file(workspace, tprint("%/%.jai", it, it), "#import \"Shared\";\n\nmain :: () {\n    shared();\n}\n");
    }

    if !start_server(workspace) {
        return;
    }

    for PROGRAMS {
        open_document(server, tprint("%/%/%.jai", workspace, it, it));
    }

    wait_compiled("client/client.jai", "server/server.jai");

    for PROGRAMS {
        other := PROGRAMS[1 - it_index];
        clear_notifications(server);
        save_document(tprint("%/%/modules/Lib/module.jai", workspace, it), "lib :: () {\n    foo: s8 = 128;\n}\n");

        _, found := wait_diagnostics(server, {uri_suffix=tprint("%/modules/Lib/module.jai", it), source="jai"}, COMPILER_TIMEOUT_MS);
        check(tprint("module of % imported by a shared module", it), found && compiled_count(tprint("%/%.jai", other, other)) == 0);
    }
}

test_main_analysis :: () {
    workspace := temporary_workspace("main_analysis");
    main := write_file(workspace, "src/main.jai", "#import \"Lib\";\n#load \"types.jai\";\n#load \"shared.jai\";\n\nmain :: () {\n    value := lib_value();\n}\n");
    shared := write_file(workspace, "src/shared.jai", "use :: (thing: Thing) {}\n");
    write_file(workspace, "src/types.jai", "Thing :: struct { size: int; }\n");
    write_file(workspace, "src/modules/Lib/module.jai", "lib_value :: () -> int { return 1; }\n");
    write_file(workspace, "old/notes.jai", "#load \"../src/shared.jai\";\n");

    if !start_server(workspace, WITHOUT_COMPILER) {
        return;
    }

    expect_hover("module next to the program", at(main, "lib_|value()"), "lib_value :: () -> int");
    expect_hover("file is analyzed in the program with main", at(shared, "thing: |Thing"), "Thing :: struct");
}

// Files that a metaprogram adds to one workspace are one program.
test_metaprogram_files :: () {
    workspace := temporary_workspace("metaprogram_files");

    write_file(workspace, "build.jai", #string JAI
#import "Basic";
#import "Compiler";

#run {
    set_build_options_dc(.{do_output = false});

    build("game", "values", "main", "names");
    build("editor", "editor", "values");
}

build :: (name: string, files: ..string) {
    w := compiler_create_workspace(name);

    options := get_build_options(w);
    options.output_executable_name = name;
    set_build_options(options, w);

    for files {
        add_build_file(tprint("src/%.jai", it), w);
    }
}
JAI);

    // The usual entry file is not the first one.
    values := write_file(workspace, "src/values.jai", "VALUE :: 10;\n");
    game := write_file(workspace, "src/main.jai", "#import \"Basic\";\n\nmain :: () {\n    print(\"% %\\n\", game_name(), VALUE);\n    foo: s8 = 128;\n}\n\nGAME :: \"game\";\n");
    names := write_file(workspace, "src/names.jai", "game_name :: () -> string {\n    return GAME;\n}\n");
    editor := write_file(workspace, "src/editor.jai", "#import \"Basic\";\n\nmain :: () {\n    print(\"% %\\n\", VALUE, GAME);\n}\n\nGAME :: \"editor\";\n");

    if !start_server(workspace) {
        return;
    }

    expect_compiler_error("error of a program made of added files", game, "src/main.jai", "Loss of information");

    expect_build_targets("added files are not compiled on their own", workspace, "[*build.jai]");

    expect_definition("declaration in the first added file", at(game, "game_name(), |VALUE"), at(values, "VALUE ::"));
    expect_definition("declaration in a file added later", at(game, "|game_name()"), at(names, "game_name ::"));
    expect_definition("declaration in a file added before", at(names, "return |GAME"), at(game, "GAME ::"));

    // Another workspace with one of the files.
    expect_definition("file added to more workspaces", at(editor, "|VALUE, GAME"), at(values, "VALUE ::"));
    expect_definition("workspaces do not see the files of each other", at(editor, "VALUE, |GAME"), at(editor, "GAME ::"));
}

// The matcher of `exclude` (server/glob.jai is loaded into the tests).
test_glob :: () {
    Case :: struct {
        path: string;
        pattern: string;
        matches: bool;
    }

    CASES :: Case.[
        {"src/main.jai", "src/main.jai", true},
        {"src/main.jai", "src/other.jai", false},
        {"src/main.jai", "src", false},
        {"src", "src/main.jai", false},

        {"main.jai", "*.jai", true},
        {"src/main.jai", "*.jai", false},
        {"src/main.jai", "*/*.jai", true},
        {"src/main.jai", "s*/m*n.jai", true},
        {"gen_types.jai", "gen_*.jai", true},
        {"types.gen.jai", "*.gen.jai", true},
        {"xaxxb", "*a*b", true},
        {"xaxxc", "*a*b", false},
        {"abc", "a*", true},
        {"abc", "a**c", true},
        {"abc", "*", true},
        {"", "*", false},

        {"main.jai", "**/*.jai", true},
        {"a/b/c.jai", "**/*.jai", true},
        {"a/b/c.txt", "**/*.jai", false},
        {"examples", "**/examples", true},
        {"a/b/examples", "**/examples", true},
        {"a/examples/b", "**/examples", false},
        {"src", "src/**", true},
        {"src/a/b.jai", "src/**", true},
        {"other/src", "src/**", false},
        {"a/b", "a/**/b", true},
        {"a/x/y/b", "a/**/b", true},
        {"a/x/y/c", "a/**/b", false},
        {"a/x/b/y/b", "a/**/b", true},
        {"anything/at/all", "**", true},

        {"main.jai", "?ain.jai", true},
        {"ain.jai", "?ain.jai", false},
        {"a/b", "a?b", false},
        {"Main.jai", "[mM]ain.jai", true},
        {"pain.jai", "[mM]ain.jai", false},
        {"b1", "[a-c][0-9]", true},
        {"d1", "[a-c][0-9]", false},
        {"d1", "[!a-c]1", true},
        {"a1", "[^a-c]1", false},
        {"-", "[a-]", true},
        {"]", "[]]", true},
        {"file[", "file[", true},
        {"file[1", "file[1", true},
        {"filex", "file[", false},
    ];

    for CASES {
        name := tprint("`%` % `%`", it.pattern, ifx it.matches then "matches" else "doesn't match", it.path);
        check(name, glob_match(it.path, it.pattern) == it.matches);
    }
}

// Excluded paths are not a part of the workspace, but the files loaded from them are still analyzed.
test_exclude :: () {
    workspace := temporary_workspace("exclude");
    main := write_file(workspace, "main.jai", "#load \"vendor/lib.jai\";\n\nmain :: () {\n    vendor_helper();\n}\n");
    write_file(workspace, "vendor/lib.jai", "vendor_helper :: () {}\n");
    write_file(workspace, "examples/demo.jai", "demo_symbol :: () {}\n");
    write_file(workspace, "tools/examples/nested.jai", "nested_demo_symbol :: () {}\n");
    write_file(workspace, "src/generated/types.jai", "generated_symbol :: () {}\n");
    write_file(workspace, "src/keep.jai", "kept_symbol :: () {}\n");
    write_file(workspace, "src/types.gen.jai", "suffix_symbol :: () {}\n");
    write_file(workspace, "jails.json", "{\"exclude\": [\"examples\", \"/vendor/\", \"src/gen*\", \"*.gen.jai\"]}\n");

    if !start_server(workspace, "{\"compiler_diagnostics\":false,\"workspace_symbol_scope\":\"workspace\"}") {
        return;
    }

    open_document(server, main);

    found :: (name: string) -> bool {
        result := request(server, "workspace/symbol", tprint("{\"query\":%}", json_quote(name)));
        return has(labels_of(json_array(result), "name"), name);
    }

    check("file outside of the excluded paths", found("kept_symbol"));
    check("excluded name at the root", !found("demo_symbol"));
    check("excluded name deeper in the project", !found("nested_demo_symbol"));
    check("excluded directory by a wildcard", !found("generated_symbol"));
    check("excluded file by a wildcard", !found("suffix_symbol"));
    check("excluded file loaded by the program", !found("vendor_helper"));
    expect_definition_in("definition in an excluded file", at(main, "vendor_|helper();"), "vendor/lib.jai", "vendor_helper ::");

    sleep_milliseconds(300); // Watcher needs some time to start.
    write_file(workspace, "jails.json", "{\"exclude\": [\"tools/**\"]}\n");

    applied := wait_until(server, found("demo_symbol"), 10_000);
    check("changed exclude brings the files back", applied && found("vendor_helper") && found("generated_symbol"));
    check("changed exclude is applied", !found("nested_demo_symbol"));
}

// Commands of VS Code are sent only to the client that asks for them in the initialization options.
test_vscode_commands :: () {
    workspace := temporary_workspace("vscode_commands");
    path := write_file(workspace, "main.jai", "main :: () {\n    helper_pr\n}\n\nhelper_proc :: (count: int) {}\n");
    after_helper_pr := Position.{path, 1, 13, false};

    item_command :: (position: Position) -> string {
        item := item_labeled(completion_items_at(position), "helper_proc");
        return json_string(json_get(json_get(item, "command"), "command"));
    }

    if !start_server(workspace, WITHOUT_COMPILER) {
        return;
    }

    open_document(server, path);
    check("no command by default", item_command(after_helper_pr) == "", item_command(after_helper_pr));

    if !start_server(workspace, "{\"compiler_diagnostics\":false,\"vscodeCommands\":true}") {
        return;
    }

    open_document(server, path);
    check("command for the VS Code client", item_command(after_helper_pr) == "editor.action.triggerParameterHints", item_command(after_helper_pr));
}

// Name :: #import in one file (also under #if) and using Name; in a #load-ed file brings the module's declarations.
test_using_named_import_in_loaded_file :: () {
    USE :: "subwindow_object: Subwindow_Info;\n";
    USING :: "#scope_file\nusing GetRect;\n";
    FLAG :: "GET_RECT :: true;\n";
    IMPORT :: "GetRect :: #import \"GetRect_LeftHanded\";\n";
    IMPORT_IN_IF :: "#if GET_RECT {\n    GetRect :: #import \"GetRect_LeftHanded\";\n}\n";
    LOAD_AND_MAIN :: "#load \"ui.jai\";\nmain :: () {}\n";

    // The files are given in parts. With module_parts, ui.jai is loaded by the module MyUI and not by main.jai.
    expect_using :: (name: string, main_parts: []string, ui_parts: []string, module_parts: []string = []) {
        workspace := temporary_workspace("using_named_import");
        write_file(workspace, "modules/GetRect_LeftHanded/module.jai", "Subwindow_Info :: struct {\n    x: int;\n}\n");
        write_file(workspace, "main.jai", join(..main_parts,, temp));

        ui_name := "ui.jai";
        if module_parts.count > 0 {
            write_file(workspace, "modules/MyUI/module.jai", join(..module_parts,, temp));
            ui_name = "modules/MyUI/ui.jai";
        }

        ui_text := join(..ui_parts,, temp);
        ui_path := write_file(workspace, ui_name, ui_text);

        if !start_server(workspace, "{\"compiler_diagnostics\":false, \"local_modules\":[\"modules\"]}") {
            return;
        }

        open_document(server, ui_path, ui_text);
        expect_definition_in(tprint("using of a named import: %", name), at(ui_path, "subwindow_object: Su|bwindow_Info"), "GetRect_LeftHanded/module.jai");

        stop_own_server();
    }

    expect_using("plain", [IMPORT, LOAD_AND_MAIN], [USE, USING]);
    expect_using("under #if", [FLAG, IMPORT_IN_IF, LOAD_AND_MAIN], [USE, USING]);
    expect_using("without #scope_file", [FLAG, IMPORT_IN_IF, LOAD_AND_MAIN], [USE, "using GetRect;\n"]);
    expect_using("#load without semicolon", [FLAG, IMPORT_IN_IF, "#load \"ui.jai\"\nmain :: () {}\n"], [USE, USING]);
    expect_using("unknown condition", [IMPORT_IN_IF, LOAD_AND_MAIN], [USE, USING]);
    expect_using("using before use", [FLAG, IMPORT_IN_IF, LOAD_AND_MAIN], [USING, "#scope_export\n", USE]);
    expect_using("module parameter", ["#import \"MyUI\"(GET_RECT=true);\nmain :: () {}\n"], [USE, USING], ["#module_parameters(GET_RECT := false);\n", IMPORT_IN_IF, "#load \"ui.jai\";\n"]);

    // Named return of a procedure type took the `;` and parsing went on through the struct and the import (firebricks).
    expect_using("import after a named return of a procedure type", [LOAD_AND_MAIN], [USE, "Text_Validator :: struct {\n    proc: (new_text: string, data: *void) -> valid: bool;\n    data: *void;\n}\n#import \"GetRect_LeftHanded\";\n"]);
}

// `files` of a workspace in jails.json add a generated file to the program without a #load.
test_config_files :: () {
    workspace := temporary_workspace("config_files");

    main_text := #string JAI
main :: () {
    value := generated_value;
    other := generated_other;
}

Base :: struct {
    x: int;
}
JAI

    main_path := write_file(workspace, "main.jai", main_text);
    generated_path := write_file(workspace, ".build/generated.jai", "generated_value: Base;\n");
    write_file(workspace, "jails.json", "{\"programs\": [{\"path\": \"main.jai\", \"workspaces\": [{\"files\": [\"main.jai\", \".build/generated.jai\"]}]}]}\n");

    if !start_server(workspace, WITHOUT_COMPILER) {
        return;
    }

    open_document(server, main_path, main_text);

    expect_definition("declaration of the added file is visible in the program", at(main_path, "value := |generated_value"), at(generated_path, "generated_value: Base"));
    expect_definition("added file sees the program", at(generated_path, "generated_value: |Base"), at(main_path, "Base :: struct"));
    expect_no_definition("not yet generated declaration isn't found", at(main_path, "other := |generated_other"));

    // The metaprogram writes the file again, the editor reports the change.
    write_entire_file(generated_path, "generated_value: Base;\ngenerated_other: int;\n");
    notify(server, "workspace/didChangeWatchedFiles", tprint("{\"changes\":[{\"uri\":%,\"type\":2}]}", json_quote(path_to_uri(generated_path))));

    expect_definition("regenerated file is reloaded", at(main_path, "other := |generated_other"), at(generated_path, "generated_other: int"));
}

// jails.json is created, changed or deleted while server runs, config is rebuilt without restart.
test_config_reload :: () {
    workspace := temporary_workspace("config_reload");
    path := write_file(workspace, "main.jai", "main :: () {}\n");
    config_path := tprint("%/jails.json", workspace);

    if !start_server(workspace, WITHOUT_COMPILER) {
        return;
    }

    open_document(server, path, "main :: () {\n    helper_pr\n}\n\nhelper_proc :: () {}\n");

    wait_for_parentheses :: (path: string, expect_parentheses: bool) -> bool {
        inserts_as_expected :: (path: string, expect_parentheses: bool) -> bool {
            after_helper_pr := Position.{path, 1, 13, false};
            item := item_labeled(completion_items_at(after_helper_pr), "helper_proc");
            return item && (inserted_text(item) == "helper_proc()") == expect_parentheses;
        }

        return wait_until(server, inserts_as_expected(path, expect_parentheses), 10_000);
    }

    check("parentheses inserted by default", wait_for_parentheses(path, true));

    sleep_milliseconds(300); // Watcher needs some time to start.
    write_entire_file(config_path, "{\"auto_insert_parentheses\": false}\n");
    check("created jails.json is applied", wait_for_parentheses(path, false));

    write_entire_file(config_path, "{\"auto_insert_parentheses\": true}\n");
    check("changed jails.json is applied", wait_for_parentheses(path, true));

    write_entire_file(config_path, "{\"autoInsertParentheses\": false}\n");
    check("camelCase keys in a changed jails.json", wait_for_parentheses(path, false));

    file_delete(config_path);
    check("deleted jails.json resets to the defaults", wait_for_parentheses(path, true));
}

// Every feature can be turned off in the config, its requests are then answered with null.
test_feature_toggles :: () {
    workspace := temporary_workspace("feature_toggles");

    text := #string JAI
main :: () {
    helper();
    items: [..]int;
    items.
}

helper :: () {}
take :: (list: [..]int) {}
JAI

    path := write_file(workspace, "main.jai", text);

    if !start_server(workspace, "{\"compiler_diagnostics\":false, \"hover\":false, \"definition\":false, \"fake_methods\":false, \"semantic_tokens\":false}") {
        return;
    }

    open_document(server, path, text);

    on_helper := at(path, "h|elper();");
    after_dot := at(path, "items.|");

    hover, error := position_request("textDocument/hover", on_helper);
    check("disabled hover answers null", !error && json_is_null(hover), ifx error else json_text(hover));
    definition:, error = position_request("textDocument/definition", on_helper);
    check("disabled definition answers null", !error && json_is_null(definition), ifx error else json_text(definition));
    tokens:, error = request(server, "textDocument/semanticTokens/full", document_params(path));
    check("disabled semantic tokens answer null", !error && json_is_null(tokens), ifx error else json_text(tokens));

    labels := labels_of(completion_items_at(after_dot));
    check("completion without fake methods", has(labels, "count") && !has(labels, "take"), labels);

    // Editor settings turn them back on (camelCase keys in the "jails" section).
    change_settings("{\"jails\": {\"hover\": true, \"definition\": true, \"fakeMethods\": true, \"semanticTokens\": true}}");

    expect_hover("enabled hover", on_helper, "helper :: ()");
    expect_definition("enabled definition", on_helper, at(path, "helper :: ()"));
    tokens = request(server, "textDocument/semanticTokens/full", document_params(path));
    check("enabled semantic tokens", json_array(json_get(tokens, "data")).count > 0, tokens);

    labels = labels_of(completion_items_at(after_dot));
    check("completion with fake methods", has_all(labels, "count", "take"), labels);

    change_settings("{\"jails\": {\"completion\": false}}");
    completion:, error = position_request("textDocument/completion", after_dot);
    check("disabled completion answers null", !error && json_is_null(completion), ifx error else json_text(completion));
}

// Cancelled and outdated requests are answered without computing them, waiting changes of a document are applied together.
test_message_queue :: () {
    workspace := temporary_workspace("message_queue");
    text := "main :: () {\n    value := 1;\n    value += 2;\n}\n";
    path := write_file(workspace, "main.jai", text);

    if !start_server(workspace, WITHOUT_COMPILER, extra_args=["-verbose"]) {
        return;
    }

    open_document(server, path, text);
    request(server, "textDocument/hover", position_params(path, 1, 5));
    clear_notifications(server);

    // Server sleeps on this one, everything after it waits in the queue.
    busy := send_request(server, "workspace/executeCommand", "{\"command\":\"jails.sleep\",\"arguments\":[300]}");

    cancelled := send_request(server, "textDocument/hover", position_params(path, 1, 5));
    notify(server, "$/cancelRequest", tprint("{\"id\":%}", cancelled));

    outdated := send_request(server, "textDocument/semanticTokens/full", document_params(path));
    change_document(server, path, "main :: () {\n    value := 1;\n}\n", 2);
    change_document(server, path, "main :: () {\n    other := 1;\n}\n", 3);
    final_text := "main :: () {\n    other := 1;\n    other += 2;\n}\n";
    change_document(server, path, final_text, 4);

    current := send_request(server, "textDocument/semanticTokens/full", document_params(path));
    hover := send_request(server, "textDocument/hover", position_params(path, 2, 5));

    _, busy_error := wait_response(server, busy);
    check("busy request answered", !busy_error, busy_error);

    _, cancelled_error := wait_response(server, cancelled);
    check("cancelled request gets RequestCancelled", contains(cancelled_error, "-32800"), cancelled_error);

    _, outdated_error := wait_response(server, outdated);
    check("request outdated by a waiting change gets ContentModified", contains(outdated_error, "-32801"), outdated_error);

    tokens, current_error := wait_response(server, current);
    check("request after the changes is answered", !current_error && json_array(json_get(tokens, "data")).count > 0, current_error);

    hover_result, hover_error := wait_response(server, hover);
    hover_value := json_string(json_get(hover_result, "contents", "value"));
    check("hover sees the last change", !hover_error && contains(hover_value, "other"), tprint("% %", hover_error, hover_value));

    merged := false;

    for log_messages(server) {
        if contains(it, "2 more changes merged") {
            merged = true;
        }
    }

    check("waiting changes are merged", merged, join(..log_messages(server), "\n",, temp));

    server_text := json_string(execute_command("jails.documentText", json_quote(path_to_uri(path))));
    check("merged changes give the same text", server_text == final_text, server_text);

    // Clients cancel also requests that were answered already, the cancel is then the only message in the queue.
    answered := send_request(server, "textDocument/hover", position_params(path, 2, 5));
    wait_response(server, answered);
    notify(server, "$/cancelRequest", tprint("{\"id\":%}", answered));
    sleep_milliseconds(100);

    _, after_cancel_error := request(server, "textDocument/hover", position_params(path, 2, 5));
    check("cancel of an answered request is ignored", !after_cancel_error && is_alive(server), after_cancel_error);
}

// The server exits when the process from processId of initialize dies, even though its stdin stays open.
test_parent_watchdog :: () {
    // A process standing in for the editor, it would live for minutes if we didn't kill it.
    editor: Process;
    #if OS == .WINDOWS {
        started := create_process(*editor, "ping", "-n", "300", "127.0.0.1", capture_and_return_output=true);
        pid := cast(int) editor.info.dwProcessId;
    } else {
        started := create_process(*editor, "sleep", "300", capture_and_return_output=true);
        pid := cast(int) editor.pid;
    }

    if !started {
        check("server exits when the client process dies", false, "could not start the fake editor");
        return;
    }

    defer deinit(*editor);

    if !start_server(WORKSPACE, process_id=pid) {
        kill_process(*editor);
        return;
    }

    check("server runs while the client process lives", is_alive(server));

    kill_process(*editor);
    get_process_result(*editor, 2_000);

    // POSIX polls every 2 seconds, Windows waits on the process handle.
    exited := wait_for_exit(server, 6_000);
    check("server exits when the client process dies", exited && server.exit_code == 0, tprint("exited: %, exit code: %", exited, server.exit_code));
}

// The editor sends all of its settings again, the ones that are gone go back to the defaults.
test_editor_settings :: () {
    workspace := temporary_workspace("editor_settings");
    text := "#import \"Extra\";\n\nmain :: () {\n    value := extra_value();\n    helper_pr\n}\n\nhelper_proc :: () {}\n";
    path := write_file(workspace, "main.jai", text);
    write_file(workspace, "libs/Extra/module.jai", "extra_value :: () -> int {\n    return 1;\n}\n");
    write_file(workspace, "examples/demo.jai", "demo_symbol :: () {}\n");

    if !start_server(workspace, "{\"compiler_diagnostics\":false,\"workspace_symbol_scope\":\"workspace\"}") {
        return;
    }

    open_document(server, path, text);

    found :: (name: string) -> bool {
        result := request(server, "workspace/symbol", tprint("{\"query\":%}", json_quote(name)));
        return has(labels_of(json_array(result), "name"), name);
    }

    completed :: (path: string) -> string {
        items := completion_items_at(at(path, "helper_pr|"));
        return inserted_text(item_labeled(items, "helper_proc"));
    }

    messages := log_messages(server);
    executable := ifx OS == .WINDOWS then "/bin/jails.exe)" else "/bin/jails)";
    check("log starts with the version and the executable", messages.count > 0 && begins_with(messages[0], "Jails ") && ends_with(messages[0], executable), messages);

    in_value := at(path, "extra_|value()");
    expect_hover("module is not found without the setting", in_value, "!extra_value ::");

    change_settings("{\"jails\": {\"localModules\": [\"libs\"], \"exclude\": [\"examples\"], \"autoInsertParentheses\": false}}");
    expect_hover("local_modules from the editor", in_value, "extra_value :: () -> int");
    check("exclude from the editor", !found("demo_symbol"));
    check("other settings from the editor", completed(path) == "helper_proc", completed(path));

    change_settings("{\"jails\": {}}");
    expect_hover("removed local_modules", in_value, "!extra_value ::");
    check("removed exclude", found("demo_symbol"));
    check("removed setting goes back to the default", completed(path) == "helper_proc()", completed(path));
}

// More changes in one didChange, each has positions in the text after the previous ones.
test_text_changes :: () {
    workspace := temporary_workspace("text_changes");
    path := write_file(workspace, "main.jai", "first :: 1;\nsecond :: 2;\nthird :: 3;\n");

    if !start_server(workspace, WITHOUT_COMPILER) {
        return;
    }

    open_document(server, path);

    Change :: struct {
        start_line, start_character, end_line, end_character: int;
        text: string;
    }

    expect_text :: (name: string, path: string, wanted: string, changes: ..Change) #expand {
        parts: [..]string;
        parts.allocator = temp;

        for changes {
            range := range_json(it.start_line, it.start_character, it.end_line, it.end_character);
            array_add(*parts, tprint("{\"range\":%,\"text\":%}", range, json_quote(it.text)));
        }

        version += 1;
        notify(server, "textDocument/didChange", tprint("{\"textDocument\":{\"uri\":%,\"version\":%},\"contentChanges\":[%]}", json_quote(path_to_uri(path)), version, join(..parts, separator=",",, temp)));

        text := json_string(execute_command("jails.documentText", json_quote(path_to_uri(path))));
        check(name, text == wanted, text);
    }

    version := 1;

    expect_text("lines added by a change move the next one", path, "zero :: 0;\nhalf :: 0;\nfirst :: 1;\nsecond :: 22;\nthird :: 3;\n",
        {0, 0, 0, 0, "zero :: 0;\nhalf :: 0;\n"}, {3, 10, 3, 11, "22"});
    expect_text("lines removed by a change move the next one", path, "zero :: 0;\nsecond :: 22;\nthird :: 4;\n",
        {1, 0, 3, 0, ""}, {2, 9, 2, 10, "4"});
    expect_text("CRLF in a change is one line break", path, "zero :: 0;\na :: 1;\nb :: 2;\nthird :: 5;\n",
        {1, 0, 1, 13, "a :: 1;\r\nb :: 2;"}, {3, 9, 3, 10, "5"});
    expect_text("change past the end", path, "zero :: 0;\na :: 1;\nb :: 2;\nthird :: 5;\nlast :: 6;\n",
        {100, 0, 100, 0, "last :: 6;"}, {4, 100, 4, 100, "\n"});
    expect_text("text written again from nothing", path, "main :: () {}\n",
        {0, 0, 100, 0, ""}, {0, 0, 0, 0, "\n"}, {0, 0, 0, 0, "main :: () {}"});
}

// Files that appear, move or disappear while the server runs.
test_moved_files :: () {
    workspace := temporary_workspace("moved_files");
    text := "#import \"Foo\";\n#load \"parts/part.jai\";\n\nmain :: () {\n    foo_proc();\n    part_proc();\n}\n";
    main := write_file(workspace, "main.jai", text);
    part := write_file(workspace, "parts/part.jai", "part_proc :: () {}\n");
    old_module := write_file(workspace, "modules/Foo.jai", "foo_proc :: () {}\n");
    tool := write_file(workspace, "tool.jai", "main :: () {}\n\ntool_proc :: () {}\n");

    if !start_server(workspace, WITHOUT_COMPILER) {
        return;
    }

    open_document(server, main, text);

    found :: (name: string) -> [..]string {
        result := request(server, "workspace/symbol", tprint("{\"query\":%}", json_quote(name)));
        return labels_of(json_array(result), "name");
    }

    rename_params :: (old_path: string, new_path: string) -> string {
        return tprint("{\"files\":[{\"oldUri\":%,\"newUri\":%}]}", json_quote(path_to_uri(old_path)), json_quote(path_to_uri(new_path)));
    }

    expect_definition_in("module in one file", at(main, "foo_|proc();"), "modules/Foo.jai", "foo_proc ::");

    file_delete(old_module);
    new_module := write_file(workspace, "modules/Foo/module.jai", "foo_proc :: () {}\n");
    notify(server, "workspace/didRenameFiles", rename_params(old_module, new_module));
    expect_definition_in("module moved into a directory", at(main, "foo_|proc();"), "modules/Foo/module.jai", "foo_proc ::");

    file_delete(part);
    write_file(workspace, "pieces/part.jai", "part_proc :: () {}\n");
    notify(server, "workspace/didRenameFiles", rename_params(tprint("%/parts", workspace), tprint("%/pieces", workspace)));
    check("renamed directory has its symbols once", count_of(found("part_proc"), "part_proc") == 1, found("part_proc"));

    delete_directory(tprint("%/pieces", workspace));
    notify(server, "workspace/didChangeWatchedFiles", tprint("{\"changes\":[{\"uri\":%,\"type\":3}]}", json_quote(path_to_uri(tprint("%/pieces", workspace)))));
    check("deleted directory has no symbols", count_of(found("part_proc"), "part_proc") == 0, found("part_proc"));

    open_document(server, tool);
    file_delete(tool);
    notify(server, "textDocument/didClose", document_params(tool));
    check("file deleted while it was open is forgotten", count_of(found("tool_proc"), "tool_proc") == 0, found("tool_proc"));
}

// A program that something imports for a while is a program again when the import is gone.
test_imported_program :: () {
    workspace := temporary_workspace("imported_program");
    text := "main :: () {}\n";
    main := write_file(workspace, "main.jai", text);
    write_file(workspace, "tool.jai", "main :: () {}\n");

    if !start_server(workspace, WITHOUT_COMPILER) {
        return;
    }

    open_document(server, main, text);
    expect_build_targets("two programs", workspace, "[main.jai, tool.jai]");

    change_document(server, main, "#import,file \"tool.jai\";\nmain :: () {}\n", 2);
    expect_build_targets("imported program is not compiled on its own", workspace, "[main.jai]");

    change_document(server, main, text, 3);
    expect_build_targets("it is compiled again without the import", workspace, "[main.jai, tool.jai]");
}
