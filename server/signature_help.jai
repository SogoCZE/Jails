Call_Context :: struct {
    found: bool;
    open: int;
    arg_index: int;
    at_item_start: bool;
    named_argument: string;
    item_name: string;
    names_before: [..]string;
}

item_list_at :: (file: *Source_File, position: Position) -> Call_Context {
    result: Call_Context;
    cursor := token_before(file, position);

    open, commas := enclosing_bracket(file, cursor);
    if open < 0 {
        return result;
    }

    if is_bracket_kind(file.tokens[open].kind) {
        return result;
    }

    for commas {
        token := *file.tokens[it];
        if token.kind == .DOUBLE_COMMA && !(position < token_end(token)) {
            return result;
        }
    }

    result.open = open;
    result.arg_index = commas.count;
    result.names_before.allocator = temp;
    first := open + 1;

    for < commas {
        array_add(*result.names_before, item_designator(file, first, position));
        first = it + 1;
    }

    name, equals := item_designator(file, first, position);
    result.item_name = name;
    if equals >= 0 && token_start(*file.tokens[equals]) < position {
        result.named_argument = name;
    }

    result.at_item_start = first > cursor || (first == cursor && is_word_token(*file.tokens[cursor]) && position <= token_end(*file.tokens[cursor]));
    result.found = true;
    return result;
}

call_context_at :: (file: *Source_File, position: Position) -> Call_Context {
    result := item_list_at(file, position);
    if !result.found || file.tokens[result.open].kind != #char "(" {
        return {};
    }

    callee_end := result.open - 1;
    result.found = ends_chain(file, callee_end) && file.tokens[callee_end].l1 == file.tokens[result.open].l0;
    return result;
}

parse_expression_at :: (file: *Source_File, text: string, start: Position, position: Position) -> *Node {
    nodes := parse_snippet(file, text, start);
    if nodes.count == 0 {
        return null;
    }

    root := nodes[0];
    scope := scope_node_at_position(file, position);
    root.parent = scope;
    return root;
}

Call_Site :: struct {
    using call_context: Call_Context;
    callees: [..]Callee;
    written: Written_Call;
}

call_site_at :: (file: *Source_File, position: Position) -> Call_Site, ok: bool {
    site: Call_Site;
    site.call_context = call_context_at(file, position);
    if !site.found {
        return site, false;
    }

    callee := parse_chain_ending_at(file, site.open - 1, position);
    if !callee {
        return site, false;
    }

    site.callees = written_callees(callee, position);
    site.written = written_call(file, call_node_at(file, site.open), position);
    return site, site.callees.count > 0;
}

site_parameter_type :: (site: Call_Site, callee: Callee) -> *Ty, params: [..]*Declaration {
    params := callee_parameters(callee);
    index := parameter_index_at(params, site.call_context);
    if index < 0 {
        return null, params;
    }

    return parameter_type(params[index], written_call_env(site.written, callee_procedure(callee))), params;
}

written_callees :: (callee: *Node, position: Position) -> [..]Callee {
    result: [..]Callee;
    result.allocator = temp;

    name := rightmost_member(callee);
    if is_operator_reference(name) {
        add_operator_callees(*result, cast(*Operator_Overload) name);
        return result;
    }

    if !name || name.kind != .IDENTIFIER {
        return result;
    }

    decls: [..]*Declaration;
    decls.allocator = temp;

    for declarations_named_by(cast(*Identifier) name, position) {
        if procedure_of_declaration(it) || poly_struct_of_declaration(it) {
            array_add_if_unique(*decls, it);
        }
    }

    add_declaration_callees(*result, decls);
    return result;
}

Signature_Parameter :: struct {
    start: int;
    end: int;
}

Signature :: struct {
    label: string;
    parameters: [..]Signature_Parameter;
    documentation: string;
    callee: Callee;
    proc: *Procedure; // Null for a polymorphic struct
    params: [..]*Declaration;
}

build_signature :: (callee: Callee, env: *Poly_Env = null) -> Signature {
    signature: Signature;

    proc := callee_procedure(callee);
    if proc {
        signature = procedure_signature(proc, callee_name(callee), env);
    } else {
        decl := callee.decl;
        poly_struct := poly_struct_of_declaration(decl);
        keyword := ifx poly_struct.node.kind == .UNION then "union" else "struct";

        signature.parameters.allocator = temp;
        signature.params = declaration_parameters(decl);
        signature.label = signature_text(file_of_node(poly_struct.node), polymorphic_arguments_of(poly_struct.node), null, env, tprint("% :: % ", decl.name, keyword), *signature.parameters, wrap=true);
    }

    signature.callee = callee;
    signature.documentation = callee_doc_comment(callee);
    return signature;
}

procedure_signature :: (proc: *Procedure, name: string, env: *Poly_Env) -> Signature {
    signature: Signature;
    signature.proc = proc;
    signature.parameters.allocator = temp;
    signature.params = procedure_parameters(proc);

    prefix := ifx name.count > 0 then tprint("% :: ", name) else "";
    label := signature_text(file_of_node(proc), proc.arguments, proc, env, prefix, *signature.parameters, wrap=true);
    signature.label = with_directives(label, proc);
    return signature;
}

procedure_type_signature :: (type: *Ty) -> Signature {
    if is_procedure_type_alias(type) {
        return build_signature({decl = type.decl}, type.env);
    }

    return procedure_signature(procedure_of_type(type), "", type.env);
}

struct_literal_signature :: (type: *Ty) -> Signature {
    signature: Signature;
    signature.callee.decl = type.decl;
    signature.parameters.allocator = temp;
    signature.params.allocator = temp;

    fields: [..]Signature_Item;
    fields.allocator = temp;

    for field: struct_fields(type) {
        array_add(*fields, {declaration_signature(field.decl, include_value=true, env=field.env), field.decl.name});
        array_add(*signature.params, field.decl);
    }

    signature.label = items_text(tprint("%.{", type_to_string(type)), fields, "}", *signature.parameters, wrap=true);

    if type.decl {
        signature.documentation = declaration_doc_comment(type.decl);
    }

    return signature;
}

struct_literal_items_at :: (file: *Source_File, position: Position) -> Call_Context, *Ty {
    items := item_list_at(file, position);
    if !items.found || !is_brace_token(*file.tokens[items.open]) {
        return items, null;
    }

    return items, struct_literal_type_at(file, items.open, position);
}

handle_signature_help :: (request: *Request) {
    file, position := request_file_position(request);
    if !file {
        return;
    }

    if position_in_comment(file, position) {
        lsp_respond_null(request.id);
        return;
    }

    site, ok := call_site_at(file, position);
    if ok {
        respond_call_signatures(request, site);
        return;
    }

    items, literal_type := struct_literal_items_at(file, position);
    if literal_type {
        signatures := Signature.[struct_literal_signature(literal_type)];
        respond_signatures(request, signatures, 0, items);
        return;
    }

    lambda_type := ifx items.found then lambda_type_at(file, items.open, position) else null;
    if lambda_type {
        signatures := Signature.[procedure_type_signature(lambda_type)];
        respond_signatures(request, signatures, 0, items);
        return;
    }

    lsp_respond_null(request.id);
}

respond_call_signatures :: (request: *Request, site: Call_Site) {
    call_context := site.call_context;

    signatures: [..]Signature;
    signatures.allocator = temp;

    for site.callees {
        array_add(*signatures, build_signature(it));
    }

    written := site.written;

    resolved := false;
    active := 0;

    for signature, index: signatures {
        if same_callee(signature.callee, written.resolution.best) {
            resolved = shown_parameter_index(signature.params, call_context) >= 0;
            active = index;
            break;
        }
    }

    if !resolved {
        active = 0;
        best_fits := -1;
        best_cost: Match_Cost;

        for signature, index: signatures {
            params := signature.params;

            fits := 0;
            if parameter_index_at(params, call_context, by_name=false) >= 0 {
                fits += 2;
            }

            if call_context.item_name.count > 0 && parameter_index_at(params, call_context) >= 0 {
                fits += 1;
            }

            cost: Match_Cost;
            if written.call && signature.proc {
                cost = call_cost(signature.proc, written.call, partial=true);
            }

            if fits > best_fits || (fits == best_fits && compare_cost(cost, best_cost) < 0) {
                best_fits = fits;
                best_cost = cost;
                active = index;
            }
        }
    }

    chosen := *signatures[active];
    env := written_call_env(written, chosen.proc);
    if env {
        chosen.* = build_signature(chosen.callee, env);
    }

    respond_signatures(request, signatures, active, call_context);
}

respond_signatures :: (request: *Request, signatures: []Signature, active: int, items: Call_Context) {
    help: LSP_Signature_Help;
    help.signatures = NewArray(signatures.count, LSP_Signature_Information,, temp);
    help.activeSignature = active;
    help.activeParameter = items.arg_index;

    for signature, index: signatures {
        active_parameter := shown_parameter_index(signature.params, items);
        if active_parameter < 0 {
            active_parameter = items.arg_index;
        }

        information := *help.signatures[index];
        information.label = signature.label;
        information.activeParameter = active_parameter;

        if signature.documentation.count > 0 {
            information.documentation = markup_content(signature.documentation);
        }

        information.parameters = NewArray(signature.parameters.count, LSP_Parameter_Information,, temp);

        for parameter, parameter_index: signature.parameters {
            // Offsets are in the position encoding we agreed with client.
            utf8 := context.server.position_encoding_utf8;
            information.parameters[parameter_index].label = [client_column(signature.label, parameter.start, utf8), client_column(signature.label, parameter.end, utf8)];
        }
    }

    lsp_respond(request.id, help);
}

Written_Call :: struct {
    call: *Procedure_Call; // Null when the call isn't parsed.
    resolution: Call_Resolution;
}

written_call :: (file: *Source_File, call: *Procedure_Call, position: Position) -> Written_Call {
    if !call {
        return {};
    }

    open_paren := call_open_paren(file, call);
    if open_paren >= 0 && call_is_closed(file, open_paren) {
        return {call, resolve_call(call)};
    }

    partial := call_with_arguments_before(file, call, position);
    return {partial, resolve_call_uncached(partial, {}, partial=true)};
}

written_call_env :: (written: Written_Call, proc: *Procedure) -> *Poly_Env {
    if !written.call || !proc || !is_polymorphic_procedure(proc) {
        return null;
    }

    if written.resolution.best_proc == proc {
        return written.resolution.env;
    }

    return infer_call_env(proc, written.call);
}

call_env_at :: (decl: *Declaration, ident: *Identifier) -> *Poly_Env {
    call := call_of_identifier(ident);
    if !call {
        return null;
    }

    proc := resolve_call(call).best_proc;
    if !proc || !is_polymorphic_procedure(proc) {
        return null;
    }

    if procedure_of_declaration(decl) != proc && !array_find(procedure_parameters(proc), decl) {
        return null;
    }

    written := written_call(file_of_node(call), call, node_range(ident).start);
    return written_call_env(written, proc);
}

call_of_identifier :: (ident: *Identifier) -> *Procedure_Call {
    if !ident || !ident.parent {
        return null;
    }

    parent := ident.parent;
    if is_callee(ident) {
        return cast(*Procedure_Call) parent;
    }

    owner := owner_of_named_value(ident);
    return ifx owner && owner.kind == .PROCEDURE_CALL then cast(*Procedure_Call) owner else null;
}

call_open_paren :: (file: *Source_File, call: *Procedure_Call) -> int {
    if !call.procedure {
        return -1;
    }

    callee_end := node_range(call.procedure).end;
    index := token_before(file, callee_end) + 1;
    if token_kind(file, index) != #char "(" || file.tokens[index].l0 != callee_end.line {
        return -1;
    }

    return index;
}

call_is_closed :: (file: *Source_File, open_paren: int) -> bool {
    close := closing_bracket_after(file, open_paren + 1);
    return token_kind(file, close) == #char ")";
}

call_with_arguments_before :: (file: *Source_File, call: *Procedure_Call, position: Position) -> *Procedure_Call {
    written: [..]*Node;
    written.allocator = temp;

    for call.arguments {
        if node_range(it).end <= position {
            array_add(*written, it);
        }
    }

    partial := New(Procedure_Call,, temp);
    partial.* = call.*;
    partial.arguments = written;
    return partial;
}

call_node_at :: (file: *Source_File, open_paren: int) -> *Procedure_Call {
    best: *Procedure_Call;

    for node: file.all_nodes {
        if node.kind == .PROCEDURE_CALL && call_open_paren(file, cast(*Procedure_Call) node) == open_paren {
            best = cast(*Procedure_Call) node;
        }
    }

    return best;
}
