relative_path :: (from_directory: string, to_path: string) -> string {
    from_parts := split(from_directory, "/",, temp);
    to_parts := split(to_path, "/",, temp);

    common := 0;

    while common < from_parts.count && common < to_parts.count && from_parts[common] == to_parts[common] {
        common += 1;
    }

    // Nothing leads from one drive to another.
    if common == 0 {
        return to_path;
    }

    parts: [..]string;
    parts.allocator = temp;

    for common..from_parts.count-1 {
        if from_parts[it].count == 0 {
            continue;
        }

        array_add(*parts, "..");
    }

    for common..to_parts.count-1 {
        array_add(*parts, to_parts[it]);
    }

    return join(..parts, separator="/",, temp);
}

handle_will_rename_files :: (request: *Request) {
    ensure_analysis();
    ensure_workspace_parsed();

    params, ok := request_params(request, LSP_Rename_Files_Params);
    if !ok {
        lsp_respond_null(request.id);
        return;
    }

    Rename :: struct {
        old_path: string;
        new_path: string;
    }

    renames: [..]Rename;
    renames.allocator = temp;

    for params.files {
        array_add(*renames, {uri_to_path(it.oldUri), uri_to_path(it.newUri)});
    }

    // New location of the (old) absolute path, or "" when it is not renamed.
    renamed_location :: (renames: []Rename, path: string) -> string {
        for renames {
            if path == it.old_path {
                return it.new_path;
            }

            if is_inside_directory(path, it.old_path) {
                return tprint("%/%", it.new_path, path_in_directory(path, it.old_path));
            }
        }

        return "";
    }

    edits: [..]File_Edit;
    edits.allocator = temp;

    for file: parsed_files(with_builtin=false) {
        if !file.in_workspace && !file.is_open {
            continue;
        }

        // The file itself can be moved too, so we compute relative paths from its new directory
        new_file_path := renamed_location(renames, file.path);
        directory := path_directory(ifx new_file_path.count > 0 then new_file_path else file.path);

        for node: file.all_nodes {
            target: string;

            if node.kind == .DIRECTIVE_LOAD {
                target = load_target_path(file, cast(*Directive_Load) node);
            } else if node.kind == .DIRECTIVE_IMPORT {
                import := cast(*Directive_Import) node;
                if import.import_kind != .FILE && import.import_kind != .DIR {
                    continue;
                }

                // #import,dir is the directory, not its module.jai.
                target = path_from_file(file, import.module);
            }

            if target.count == 0 {
                continue;
            }

            new_target := renamed_location(renames, target);
            if new_target.count == 0 {
                // Only the loading file moved, its relative paths still need update.
                if new_file_path.count == 0 {
                    continue;
                }

                new_target = target;
            }

            range, found := directive_path_range(file, node);
            new_text := relative_path(directory, new_target);
            if found && new_text != range_text(file, range) {
                array_add(*edits, {file, range, new_text});
            }
        }
    }

    if edits.count == 0 {
        lsp_respond_null(request.id);
        return;
    }

    lsp_respond(request.id, workspace_edit_of(edits));
}

handle_did_rename_files :: (request: *Request) {
    params, params_ok := request_params(request, LSP_Rename_Files_Params);
    if !params_ok {
        return;
    }

    for params.files {
        old_path := uri_to_path(it.oldUri);
        new_path := uri_to_path(it.newUri);

        forget_path_on_disk(old_path);

        new_files: [..]string;
        new_files.allocator = temp;

        if directory_exists(new_path) {
            find_project_files(new_path, *new_files);
        } else if ends_with(new_path, ".jai") {
            array_add(*new_files, new_path);
        }

        for new_files {
            file := track_file(it);
            if !file.is_open {
                reload_from_disk(file);
            }
        }
    }

    import_paths_changed();
}
