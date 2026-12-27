make_hierarchy_item :: (decl: *Declaration) -> LSP_Hierarchy_Item, bool {
    item: LSP_Hierarchy_Item;
    file := file_of_node(decl);
    if !file {
        return item, false;
    }

    kind := decl_kind(decl);
    item.name = decl.name;
    item.kind = symbol_kind(kind);

    if kind == .PROCEDURE || kind == .MACRO {
        proc := procedure_of_declaration(decl);
        if proc {
            item.detail = procedure_signature_text(proc);
        }
    } else {
        item.detail = declaration_location_text(decl);
    }

    item.uri = path_to_uri(file.path);

    name_range := decl_name_range(decl);
    item.range = to_lsp_range(file, decl_full_range(decl));
    item.selectionRange = to_lsp_range(file, name_range);

    item.data = New(LSP_Declaration_Data,, temp);
    item.data.path = file.path;
    item.data.line = name_range.start.line;
    item.data.character = name_range.start.character;
    return item, true;
}

add_hierarchy_item :: (items: *[..]LSP_Hierarchy_Item, decl: *Declaration) {
    item, ok := make_hierarchy_item(decl);
    if ok {
        array_add(items, item);
    }
}

declaration_from_item :: (item: LSP_Hierarchy_Item) -> *Declaration {
    path := ifx item.data then item.data.path else "";
    if path.count == 0 {
        path = uri_to_path(item.uri);
    }

    file := get_file(path);
    if !file {
        return null;
    }

    position: Position;

    if item.data {
        position = {item.data.line, item.data.character};
    } else {
        position = read_position(file, item.selectionRange.start);
    }

    return declaration_at_position(file, position);
}

request_item_target :: (request: *Request) -> *Declaration {
    params, ok := request_params(request, LSP_Hierarchy_Item_Params);
    target := ifx ok then declaration_from_item(params.item) else null;
    if !target {
        lsp_respond_null(request.id);
    }

    return target;
}

handle_prepare_call_hierarchy :: (request: *Request) {
    target := request_target(request);
    if !target {
        return;
    }

    if !procedure_of_declaration(target) {
        lsp_respond_null(request.id);
        return;
    }

    respond_hierarchy_item(request, target);
}

respond_hierarchy_item :: (request: *Request, decl: *Declaration) {
    items: [..]LSP_Hierarchy_Item;
    items.allocator = temp;
    add_hierarchy_item(*items, decl);
    lsp_respond(request.id, items);
}

enclosing_procedure_declaration :: (node: *Node) -> *Declaration {
    current := node.parent;

    while current {
        if current.kind == .PROCEDURE && parent_declaration(current) {
            return parent_declaration(current);
        }

        current = current.parent;
    }

    return null;
}

Call_Group :: struct {
    decl: *Declaration;
    file: *Source_File;
    ranges: [..]Range;
}

add_call :: (groups: *[..]Call_Group, decl: *Declaration, file: *Source_File, range: Range) {
    for * groups.* {
        if it.decl == decl {
            array_add(*it.ranges, range);
            return;
        }
    }

    group: Call_Group;
    group.decl = decl;
    group.file = file;
    group.ranges.allocator = temp;
    array_add(*group.ranges, range);
    array_add(groups, group);
}

call_ranges :: (group: Call_Group) -> []LSP_Range {
    result := NewArray(group.ranges.count, LSP_Range,, temp);

    for group.ranges {
        result[it_index] = to_lsp_range(group.file, it);
    }

    return result;
}

handle_incoming_calls :: (request: *Request) {
    ensure_analysis();

    target := request_item_target(request);
    if !target {
        return;
    }

    callers: [..]Call_Group;
    callers.allocator = temp;

    for reference: find_references(target, false) {
        if !reference.ident || !is_callee(reference.ident) {
            continue;
        }

        caller := enclosing_procedure_declaration(reference.ident);
        if caller && file_of_node(caller) {
            add_call(*callers, caller, reference.file, reference.range);
        }
    }

    calls: [..]LSP_Call_Hierarchy_Incoming_Call;
    calls.allocator = temp;

    for callers {
        from, ok := make_hierarchy_item(it.decl);
        if ok {
            array_add(*calls, {from, call_ranges(it)});
        }
    }

    lsp_respond(request.id, calls);
}

handle_outgoing_calls :: (request: *Request) {
    ensure_analysis();

    target := request_item_target(request);
    if !target {
        return;
    }

    proc := procedure_of_declaration(target);
    if !proc || !proc.body {
        no_calls: []LSP_Call_Hierarchy_Outgoing_Call;
        lsp_respond(request.id, no_calls);
        return;
    }

    file := file_of_node(target);

    callees: [..]Call_Group;
    callees.allocator = temp;

    Data :: struct {
        calls: [..]*Procedure_Call;
    }

    data: Data;
    data.calls.allocator = temp;
    walk_tree(proc.body, *data, (node: *Node, data: *Data) -> bool {
        if node.kind == .PROCEDURE {
            return false; // Nested procedures have their own calls.
        }

        if node.kind == .PROCEDURE_CALL {
            array_add(*data.calls, cast(*Procedure_Call) node);
        }

        return true;
    });

    for call: data.calls {
        callee := call.procedure;
        if !callee || callee.kind != .IDENTIFIER {
            continue;
        }

        ident := cast(*Identifier) callee;
        decls := resolve_identifier_declarations(ident);
        if decls.count == 0 {
            continue;
        }

        decl := decls[0];
        if procedure_of_declaration(decl) && file_of_node(decl) {
            add_call(*callees, decl, file, identifier_range(ident));
        }
    }

    calls: [..]LSP_Call_Hierarchy_Outgoing_Call;
    calls.allocator = temp;

    for callees {
        to, ok := make_hierarchy_item(it.decl);
        if ok {
            array_add(*calls, {to, call_ranges(it)});
        }
    }

    lsp_respond(request.id, calls);
}

struct_type_of_declaration :: (decl: *Declaration) -> *Ty {
    evaluated := type_of_declaration(decl);
    if !evaluated.is_type || !evaluated.ty {
        return null;
    }

    if !is_struct_or_union(evaluated.ty) {
        return null;
    }

    return evaluated.ty;
}

handle_prepare_type_hierarchy :: (request: *Request) {
    target := request_target(request);
    if !target {
        return;
    }

    if !struct_type_of_declaration(target) {
        decl := value_type_declaration(type_of_declaration(target));
        if !decl || !struct_type_of_declaration(decl) {
            lsp_respond_null(request.id);
            return;
        }

        target = decl;
    }

    respond_hierarchy_item(request, target);
}

supertypes_of :: (decl: *Declaration) -> [..]*Declaration {
    result: [..]*Declaration;
    result.allocator = temp;

    type := struct_type_of_declaration(decl);
    if !type {
        return result;
    }

    scope := type_scopes(type);
    if !scope {
        return result;
    }

    for using_node: scope.usings {
        used := used_struct_type(using_node, null);
        if used && used.decl {
            array_add_if_unique(*result, used.decl);
        }
    }

    return result;
}

handle_type_hierarchy_supertypes :: (request: *Request) {
    ensure_analysis();

    target := request_item_target(request);
    if !target {
        return;
    }

    items: [..]LSP_Hierarchy_Item;
    items.allocator = temp;

    for supertypes_of(target) {
        add_hierarchy_item(*items, it);
    }

    lsp_respond(request.id, items);
}

handle_type_hierarchy_subtypes :: (request: *Request) {
    ensure_analysis();
    ensure_workspace_parsed();

    target := request_item_target(request);
    if !target {
        return;
    }

    items: [..]LSP_Hierarchy_Item;
    items.allocator = temp;

    for file: parsed_files() {
        if !contains(file.text, target.name) {
            continue;
        }

        for decl: file.declarations {
            if !decl.expression || decl.expression.kind != .STRUCT {
                continue;
            }

            for supertypes_of(decl) {
                if it == target {
                    add_hierarchy_item(*items, decl);
                    break;
                }
            }
        }
    }

    lsp_respond(request.id, items);
}
