server: *Client;
shared_server: *Client;

WORKSPACE: string;
MAIN: string;
ENTITIES: string;
ADVANCED: string;
LITERALS: string;
POLY_STRUCTS: string;
EXPECTED_TYPES: string;
RESTRICTIONS: string;
AUTO_DEREFERENCE: string;
FOR_EXPANSION: string;
OPERATORS: string;
OTHER_PROGRAM: string;
SYNTAX: string;
USING_FILTERS: string;
REEXPORTED_OVERLOADS: string;
LOCAL_IMPORTS: string;
SCOPES: string;
SCOPED_MODULE: string;
OWN_SCOPE: string;
SCOPE_USING: string;
LAYOUT: string;

IN_MAIN: Spot;

passed: int;
failed: int;
failures: [..]string;
document_version := 100;

Test :: struct {
    name: string;
    run: ();
}

TESTS :: Test.[
    {"hover", test_hover},
    {"definition", test_definition},
    {"completion", test_completion},
    {"signature_help", test_signature_help},
    {"references", test_references},
    {"symbols", test_symbols},
    {"semantic_tokens", test_semantic_tokens},
    {"misc", test_misc},
    {"actions", test_actions},
    {"diagnostics", test_diagnostics},

    {"advanced", test_advanced},
    {"literals", test_literals},
    {"array_literals", test_array_literals},
    {"poly_struct_arguments", test_poly_struct_arguments},
    {"builtin_types", test_builtin_types},
    {"restrictions", test_restrictions},
    {"auto_dereference", test_auto_dereference},
    {"pointer_levels", test_pointer_levels},
    {"for_expansion", test_for_expansion},
    {"operators", test_operators},
    {"language_rules", test_language_rules},
    {"using_filters", test_using_filters},
    {"reexported_overloads", test_reexported_overloads},
    {"local_imports", test_local_imports},
    {"scopes", test_scopes},
    {"using of scopes", test_using_scopes},
    {"layout", test_layout},
    {"recursive_code", test_recursive_code},
    {"inferred_types", test_inferred_types},
    {"procedure_signatures", test_procedure_signatures},
    {"constant_chain", test_constant_chain},
    {"enum_chain", test_enum_chain},
    {"compiled_branches", test_compiled_branches},
    {"literal_in_overload", test_literal_in_overload},
    {"parser", test_parser},
    {"deep_nesting", test_deep_nesting},
    {"rename", test_rename},

    {"expected_type_completion", test_expected_type_completion},
    {"type_position_completion", test_type_position_completion},
    {"loop_iterator_completion", test_loop_iterator_completion},
    {"lambdas", test_lambdas},
    {"token_context", test_token_context},

    {"compiler_diagnostics", test_compiler_diagnostics},
    {"added_strings", test_added_strings},
    {"new_project", test_new_project},
    {"first_jai", test_first_jai},
    {"vscode_commands", test_vscode_commands},
    {"glob", test_glob},
    {"exclude", test_exclude},
    {"programs_with_main", test_programs_with_main},
    {"config_paths", test_config_paths},
    {"shared_files", test_shared_files},
    {"main_program", test_main_program},
    {"main_analysis", test_main_analysis},
    {"programs", test_programs},
    {"program_modules", test_program_modules},
    {"module_directories", test_module_directories},
    {"replaced_module", test_replaced_module},
    {"shared_module", test_shared_module},
    {"metaprogram", test_metaprogram},
    {"metaprogram_files", test_metaprogram_files},
    {"using_named_import", test_using_named_import_in_loaded_file},
    {"config_reload", test_config_reload},
    {"config_files", test_config_files},
    {"feature_toggles", test_feature_toggles},
    {"editor_settings", test_editor_settings},
    {"moved_files", test_moved_files},
    {"imported_program", test_imported_program},
    {"message_queue", test_message_queue},
    {"text_changes", test_text_changes},
    {"parent_watchdog", test_parent_watchdog},
];

run_feature_tests :: (filter: string) -> success: bool {
    source :: (name: string) -> string {
        return sprint("%/src/%.jai", WORKSPACE, name);
    }

    WORKSPACE = sprint("%/tests/workspace", repository_root());
    MAIN = source("main");
    ENTITIES = source("entities");
    ADVANCED = source("advanced");
    LITERALS = source("literals");
    POLY_STRUCTS = source("poly_structs");
    EXPECTED_TYPES = source("expected_types");
    RESTRICTIONS = source("restrictions");
    AUTO_DEREFERENCE = source("auto_dereference");
    FOR_EXPANSION = source("for_expansion");
    OPERATORS = source("operators");
    OTHER_PROGRAM = source("other_program");
    SYNTAX = source("syntax");
    USING_FILTERS = source("using_filters");
    REEXPORTED_OVERLOADS = source("reexported_overloads");
    LOCAL_IMPORTS = source("local_imports");
    SCOPES = source("scopes");
    OWN_SCOPE = source("own_scope");
    SCOPE_USING = source("scope_using");
    LAYOUT = source("layout");
    SCOPED_MODULE = sprint("%/src/modules/Scoped/module.jai", WORKSPACE);

    IN_MAIN = {MAIN, "print(\"% % % %"};

    shared_server = start_client(WORKSPACE);
    if !shared_server {
        print("Could not start the server.\n");
        return false;
    }

    server = shared_server;
    open_document(server, MAIN);

    for TESTS {
        if filter && !contains(it.name, filter) {
            continue;
        }

        print("%\n", it.name);
        it.run();

        stop_own_server();
        reset_temporary_storage();
    }

    stop_client(shared_server);

    print("\n% passed, % failed\n", passed, failed);

    if failures.count > 0 {
        print("Failures: %\n", join(..failures, ", "));
    }

    return failed == 0;
}

check :: (name: string, condition: bool, detail := "") {
    if condition {
        passed += 1;
        print("  ok   %\n", name);
    } else {
        failed += 1;
        array_add(*failures, copy_string(name));
        print("  FAIL % %\n", name, detail);
    }
}

check :: (name: string, condition: bool, json: *yyjson_val) {
    check(name, condition, json_text(json));
}

check :: (name: string, condition: bool, values: []string) {
    check(name, condition, list_text(values));
}

check :: (name: string, condition: bool, target: Target) {
    check(name, condition, target_text(target));
}

check :: (name: string, condition: bool, targets: []Target) {
    texts: [..]string;
    texts.allocator = temp;

    for targets {
        array_add(*texts, target_text(it));
    }

    check(name, condition, texts);
}

#load "features/helpers.jai";
#load "features/basics.jai";
#load "features/language.jai";
#load "features/completion_ranking.jai";
#load "features/server.jai";
