add_declaration_location :: (locations: *[..]LSP_Location, decl: *Declaration) -> bool {
    file := file_of_node(decl);
    if !file {
        return false;
    }

    array_add(locations, to_lsp_location(file, decl_name_range(decl)));
    return true;
}

file_location :: (path: string) -> LSP_Location {
    location: LSP_Location;
    location.uri = path_to_uri(path);
    return location;
}

handle_definition :: (request: *Request) {
    file, position := request_file_position(request);
    if !file {
        return;
    }

    locations: [..]LSP_Location;
    locations.allocator = temp;

    token := token_at(file, position);
    if token && token.kind == .STRING {
        target := import_or_load_target(file, position);
        if target.count > 0 && file_exists(target) {
            array_add(*locations, file_location(target));
            lsp_respond(request.id, locations);
            return;
        }
    }

    // "for" over a struct goes to the macro that expands it an overloaded operator to its `operator` declaration.
    _for := for_at_keyword(file, position);
    if _for {
        expansion := for_expansion_of(_for);
        if expansion.decl && add_declaration_location(*locations, expansion.decl) {
            lsp_respond(request.id, locations);
            return;
        }
    }

    operator_use := operator_use_at(file, position);
    resolution := resolve_operator_use(operator_use);
    overload_file := file_of_node(resolution.overload);
    if overload_file {
        array_add(*locations, to_lsp_location(overload_file, operator_name_range(resolution.overload)));
        lsp_respond(request.id, locations);
        return;
    }

    if is_operator_reference(operator_use.node) {
        for referenced_operators(cast(*Operator_Overload) operator_use.node) {
            array_add(*locations, to_lsp_location(file_of_node(it), operator_name_range(it)));
        }

        if locations.count > 0 {
            lsp_respond(request.id, locations);
            return;
        }
    }

    cursor := cursor_at(file, position);
    if cursor.decls.count == 0 {
        lsp_respond_null(request.id);
        return;
    }

    decls := cursor.decls;

    // A call that no overload fits (array_view() being written) goes to all of them
    if cursor.ident && is_callee(cursor.ident) {
        _, base := member_base_of(cursor.ident);
        resolution := resolve_call(cast(*Procedure_Call) cursor.ident.parent, base);
        if resolution.best.decl && !resolution.fits {
            candidates: [..]*Declaration;
            candidates.allocator = temp;

            for resolution.candidates {
                array_add(*candidates, it.decl);
            }

            decls = candidates;
        }
    }

    for decls {
        // string :: string; shows nothing, the members are in __String.
        structure := builtin_type_structure(it);
        add_declaration_location(*locations, ifx structure then structure else it);
    }

    lsp_respond(request.id, locations);
}

type_declaration_of :: (type: *Ty) -> *Declaration {
    inner := innermost_type(type);
    if !inner {
        return null;
    }

    structure := builtin_type_structure_of(inner);
    return ifx structure then structure else inner.decl;
}

value_type_declaration :: (evaluated: Eval) -> *Declaration {
    return ifx is_known(evaluated) then type_declaration_of(evaluated.ty) else null;
}

handle_type_definition :: (request: *Request) {
    file, position := request_file_position(request);
    if !file {
        return;
    }

    cursor := cursor_at(file, position);
    target := ifx cursor.ident then value_type_declaration(eval_expression(cursor.ident)) else null;

    if !target && cursor.decls.count > 0 {
        target = value_type_declaration(type_of_declaration(cursor.decls[0]));
    }

    if !target {
        lsp_respond_null(request.id);
        return;
    }

    locations: [..]LSP_Location;
    locations.allocator = temp;
    add_declaration_location(*locations, target);

    lsp_respond(request.id, locations);
}

handle_implementation :: (request: *Request) {
    first, cursor, file := request_target(request);
    if !first {
        return;
    }

    decls: [..]*Declaration;
    decls.allocator = temp;

    if declaration_is_procedure(first) {
        context_node: *Node = cursor.ident;
        if !context_node {
            context_node = first;
        }

        for lookup_name(first.name, context_node, cursor.position, file, stop_at_first=false) {
            if declaration_is_procedure(it) {
                array_add_if_unique(*decls, it);
            }
        }
    }

    if decls.count == 0 {
        for cursor.decls {
            array_add(*decls, it);
        }
    }

    locations: [..]LSP_Location;
    locations.allocator = temp;

    for decls {
        add_declaration_location(*locations, it);
    }

    lsp_respond(request.id, locations);
}

Reference :: struct {
    file: *Source_File;
    range: Range;
    is_write: bool;
    ident: *Identifier;
}

// Declarations that are the same symbol
same_symbol :: (left: *Declaration, right: *Declaration) -> bool {
    if left == right {
        return true;
    }

    if !left || !right {
        return false;
    }

    if left.name != right.name {
        return false;
    }

    // Synthetic declarations made from same identifier in the source
    left_range := decl_name_range(left);
    right_range := decl_name_range(right);
    return left_range.start == right_range.start && left.location.file == right.location.file;
}

is_write_reference :: (ident: *Identifier) -> bool {
    // a.b = 1 writes to the member
    if is_member_name(ident) {
        return is_assigned(ident.parent);
    }

    return is_assigned(ident);
}

find_references :: (target: *Declaration, include_declaration: bool, only_file: *Source_File = null) -> [..]Reference {
    files: [..]*Source_File;
    if only_file {
        files.allocator = temp;
        array_add(*files, only_file);
    } else {
        files = files_that_can_see(target);
    }

    return references_in(target, files, include_declaration);
}

references_in :: (target: *Declaration, files: []*Source_File, include_declaration: bool) -> [..]Reference {
    result: [..]Reference;
    result.allocator = temp;

    target_file := file_of_node(target);

    if include_declaration && target_file && array_find(files, target_file) {
        array_add(*result, {file=target_file, range=decl_name_range(target), is_write=true});
    }

    name := target.name;

    for file: files {
        if !file_has_identifier(file, name) {
            continue;
        }

        for ident: file.identifiers {
            if ident.name != name {
                continue;
            }

            ok, own_decl := table_find(*file.ident_decl, ident);
            if ok && same_symbol(own_decl, target) {
                continue;
            }

            decls := resolve_identifier_declarations(ident);
            matched := false;

            for decls {
                if same_symbol(it, target) {
                    matched = true;
                }
            }

            if !matched {
                continue;
            }

            array_add(*result, {file=file, range=identifier_range(ident), is_write=is_write_reference(ident), ident=ident});
        }
    }

    return unique_references(result);
}

unique_references :: (references: []Reference) -> [..]Reference {
    unique: [..]Reference;
    unique.allocator = temp;

    for reference: references {
        duplicate := false;

        for existing: unique {
            if existing.file == reference.file && existing.range.start == reference.range.start {
                duplicate = true;
            }
        }

        if !duplicate {
            array_add(*unique, reference);
        }
    }

    return unique;
}

file_has_identifier :: (file: *Source_File, name: string) -> bool {
    if !file.name_hashes_ready {
        hashes := NewArray(file.identifiers.count, u32,, temp);

        for file.identifiers {
            hashes[it_index] = get_hash(it.name);
        }

        quick_sort(hashes, (a: u32, b: u32) -> int {
            if a == b {
                return 0;
            }

            return ifx a < b then -1 else 1;
        });

        unique := 0;

        for hashes {
            if unique == 0 || it != hashes[unique - 1] {
                hashes[unique] = it;
                unique += 1;
            }
        }

        hashes.count = unique;
        file.name_hashes = array_copy(hashes,, pool_allocator(*file.pool));
        file.name_hashes_ready = true;
    }

    wanted := get_hash(name);
    low := 0;
    high := file.name_hashes.count - 1;

    while low <= high {
        middle := (low + high) / 2;
        hash := file.name_hashes[middle];
        if hash == wanted {
            return true;
        }

        if hash < wanted {
            low = middle + 1;
        } else {
            high = middle - 1;
        }
    }

    return false;
}

request_target :: (request: *Request) -> *Declaration, Cursor, *Source_File {
    file, position := request_file_position(request);
    if !file {
        return null, {}, null;
    }

    cursor := cursor_at(file, position);
    if cursor.decls.count == 0 {
        lsp_respond_null(request.id);
        return null, cursor, file;
    }

    return cursor.decls[0], cursor, file;
}

handle_references :: (request: *Request) {
    target := request_target(request);
    if !target {
        return;
    }

    params, ok := request_params(request, LSP_Reference_Params);
    if !ok {
        lsp_respond_null(request.id);
        return;
    }

    references := find_references(target, params.reference_context.includeDeclaration);

    locations: [..]LSP_Location;
    locations.allocator = temp;

    for references {
        array_add(*locations, to_lsp_location(it.file, it.range));
    }

    lsp_respond(request.id, locations);
}

handle_document_highlight :: (request: *Request) {
    target, _, file := request_target(request);
    if !target {
        return;
    }

    references := find_references(target, true, file);

    highlights: [..]LSP_Document_Highlight;
    highlights.allocator = temp;

    for references {
        highlight: LSP_Document_Highlight;
        highlight.range = to_lsp_range(file, it.range);
        highlight.kind = ifx it.is_write then .WRITE else .READ;
        array_add(*highlights, highlight);
    }

    lsp_respond(request.id, highlights);
}

can_rename :: (decl: *Declaration) -> bool, string {
    file := file_of_node(decl);
    if !file {
        return false, "Unknown symbol.";
    }

    if file.is_builtin {
        return false, "Cannot rename builtin symbols.";
    }

    if !file.in_workspace && !file.is_open {
        return false, "Cannot rename symbols declared outside of the workspace.";
    }

    // `it` and it_index that the loop doesn't name.
    info, synthetic := synthetic_info(decl);
    if synthetic && info.implicit {
        return false, "Cannot rename implicit loop variables.";
    }

    // @TODO: This is maybe not needed??
    if declaration_is_procedure(decl) && (decl.name == "main" || decl.name == "for_expansion") {
        return false, tprint("Cannot rename '%', the compiler looks for it by this name.", decl.name);
    }

    return true, "";
}

rename_target :: (request: *Request) -> *Declaration, Cursor, *Source_File {
    target, cursor, file := request_target(request);
    if !target {
        return null, cursor, file;
    }

    ok, reason := can_rename(target);
    if !ok {
        lsp_respond_error(request.id, .REQUEST_FAILED, reason);
        return null, cursor, file;
    }

    return target, cursor, file;
}

is_valid_identifier :: (name: string) -> bool {
    push_allocator(temp);

    tokens := create_lexer(name, "").tokens;
    if tokens.count != 1 || tokens[0].kind != .IDENTIFIER || tokens[0].string_value != name {
        return false;
    }

    if is_keyword(name) && name != "it" && name != "it_index" && name != "context" {
        return false;
    }

    return true;
}

alternative_declarations :: (decl: *Declaration) -> [..]*Declaration {
    result: [..]*Declaration;
    result.allocator = temp;
    array_add(*result, decl);

    file := file_of_node(decl);
    branches := enclosing_static_branches(decl);
    if !file || branches.count == 0 {
        return result;
    }

    for other: file.declarations {
        if other.name != decl.name || other == decl {
            continue;
        }

        for branch: enclosing_static_branches(other) {
            for branches {
                if it._if == branch._if && it.node != branch.node {
                    array_add_if_unique(*result, other);
                }
            }
        }
    }

    return result;
}

Enclosing_Branch :: struct {
    _if: *If;
    node: *Node;
}

enclosing_static_branches :: (decl: *Declaration) -> [..]Enclosing_Branch {
    result: [..]Enclosing_Branch;
    result.allocator = temp;

    child: *Node = decl;
    parent := decl.parent;

    while parent {
        if is_compile_time_if(parent) {
            _if := cast(*If) parent;

            if _if.if_kind != .SWITCH {
                array_add(*result, {_if, child});
            }
        } else if parent.kind == .CASE {
            _if := enclosing_switch(cast(*Case) parent);
            if !is_compile_time_if(_if) {
                break;
            }

            array_add(*result, {_if, parent});
        } else if parent.kind != .BLOCK {
            break;
        }

        child = parent;
        parent = parent.parent;
    }

    return result;
}

handle_prepare_rename :: (request: *Request) {
    target, cursor, file := rename_target(request);
    if !target {
        return;
    }

    result: LSP_Prepare_Rename_Result;
    result.range = to_lsp_range(file, cursor.range);
    result.placeholder = target.name;
    lsp_respond(request.id, result);
}

handle_rename :: (request: *Request) {
    target := rename_target(request);
    if !target {
        return;
    }

    params, params_ok := request_params(request, LSP_Rename_Params);
    if !params_ok {
        lsp_respond_null(request.id);
        return;
    }

    new_name := params.newName;

    if !is_valid_identifier(new_name) {
        lsp_respond_error(request.id, .REQUEST_FAILED, tprint("'%' is not a valid identifier.", new_name));
        return;
    }

    references: [..]Reference;
    references.allocator = temp;

    for alternative_declarations(target) {
        array_add(*references, ..find_references(it, true));
    }

    edits: [..]File_Edit;
    edits.allocator = temp;

    for unique_references(references) {
        array_add(*edits, {it.file, it.range, new_name});
    }

    lsp_respond(request.id, workspace_edit_of(edits));
}
