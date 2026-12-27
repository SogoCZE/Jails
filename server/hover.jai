handle_hover :: (request: *Request) {
    file, position := request_file_position(request);
    if !file {
        return;
    }

    if position_in_comment(file, position) {
        lsp_respond_null(request.id);
        return;
    }

    builder: String_Builder;
    builder.allocator = temp;
    range: Range;
    found := false;

    token := token_at(file, position);
    if token {
        range = token_range(token);
        name := token.string_value;

        if write_operator_use_hover(*builder, operator_use_at(file, position)) {
            found = true;
        } else if token.kind == .DIRECTIVE && name == "Context" {
            write_context_hover(*builder, file.module, with_variable=false);
            found = true;
        } else if token.kind == .DIRECTIVE {
            found = write_keyword_hover(*builder, tprint("#%", name), directive_doc(name));
            if found && name == "insert" && context.server.config.hover_inserted_code {
                write_inserted_code_hover(*builder, file.path, token.l0);
            }
        } else if is_keyword_kind(token.kind) {
            found = write_keyword_hover(*builder, name, keyword_doc(name));
            if found && token.kind == .KEYWORD_FOR && context.server.config.hover_for_expansion {
                write_for_expansion_hover(*builder, for_at_keyword(file, position));
            }
        } else if token.kind == .NUMBER {
            kind := token.number_kind;
            if kind == .FLOAT || kind == .SCIENTIFIC_FLOAT || kind == .HEX_FLOAT {
                markdown_code_block(*builder, tprint("%", formatFloat(token.float_value, mode=.SHORTEST, trailing_width=16)));
            } else {
                value := token.integer_value;
                markdown_code_block(*builder, tprint("% (decimal)\n0x% (hex)\n0b% (binary)", value, formatInt(value, base=16), formatInt(value, base=2)));
            }

            found = true;
        } else if token.kind == .STRING {
            target := import_or_load_target(file, position);
            if target.count > 0 {
                print_to_builder(*builder, "`%`", target);

                doc := file_leading_comment(target);
                if doc.count > 0 {
                    print_to_builder(*builder, "\n\n---\n\n%", doc);
                }

                found = true;
            }
        }
    }

    if !found {
        cursor := cursor_at(file, position);
        range = cursor.range;

        if cursor.decls.count > 0 && !is_context_declaration(cursor.decls[0]) {
            write_declaration_hover(*builder, cursor.decls, cursor.ident);
            found = true;
        } else if cursor.decls.count > 0 || (cursor.ident && cursor.ident.name == "context") {
            write_context_hover(*builder, file.module, with_variable=true);
            found = true;
        } else if cursor.ident {
            found = write_keyword_hover(*builder, cursor.ident.name, keyword_doc(cursor.ident.name));
        }
    }

    if !found {
        lsp_respond_null(request.id);
        return;
    }

    hover_range := to_lsp_range(file, range);

    hover: LSP_Hover;
    hover.contents.kind = LSP_MARKUP_MARKDOWN;
    hover.contents.value = builder_to_string(*builder,, temp);
    hover.range = *hover_range;
    lsp_respond(request.id, hover);
}

write_keyword_hover :: (builder: *String_Builder, name: string, doc: string) -> bool {
    if doc.count == 0 {
        return false;
    }

    markdown_code_block(builder, name);
    print_to_builder(builder, "\n%", doc);
    return true;
}

write_for_expansion_hover :: (builder: *String_Builder, _for: *For) {
    if !_for {
        return;
    }

    expansion, iterated := for_expansion_of(_for);
    if !expansion.decl {
        return;
    }

    append(builder, "\n\n---\n\n");

    if is_known(iterated) {
        print_to_builder(builder, "Expanded by `%` for `%`:\n", expansion.decl.name, eval_to_string(iterated));
    } else {
        print_to_builder(builder, "Expanded by `%`:\n", expansion.decl.name);
    }

    markdown_code_block(builder, declaration_signature(expansion.decl, env=expansion.env, wrap=true));

    names := member_names(code_insertions(_for.body).names);
    if names.count > 0 {
        print_to_builder(builder, "\nThe body also sees %.", names);
    }

    write_doc_and_location(builder, expansion.decl, declaration_doc_comment(expansion.decl));
}

write_scope_hover :: (builder: *String_Builder, decl: *Declaration, ident: *Identifier) {
    call := ifx ident && is_callee(ident) then ident.parent else null;
    if call && call.parent && call.parent.kind == .USING {
        names := member_names(all_members_from_using(call.parent));
        if names.count > 0 {
            print_to_builder(builder, "\n\nBrings % into the scope.", names);
        }

        return;
    }

    evaluated := ifx ident then eval_expression(ident) else type_of_declaration(decl);
    scope := evaluated.scope;
    is_returned := decl.expression && decl.expression.kind == .PROCEDURE_CALL;
    if !scope || (scope.kind != .MADE && !is_returned) {
        return;
    }

    members: [..]Member;
    members.allocator = temp;
    collect_own_scope_members(scope, *members);

    names := member_names(members);
    if names.count > 0 {
        print_to_builder(builder, "\n\nHolds %.", names);
    }
}

member_names :: (members: []Member) -> string {
    names: [..]string;
    names.allocator = temp;

    for members {
        array_add_if_unique(*names, tprint("`%`", it.decl.name));
    }

    return join(..names, separator=", ",, temp);
}

write_operator_use_hover :: (builder: *String_Builder, use: Operator_Use) -> bool {
    resolution := resolve_operator_use(use);
    if resolution.overload {
        write_operator_hover(builder, resolution);
        return true;
    }

    if !is_operator_reference(use.node) {
        return false;
    }

    return write_operator_reference_hover(builder, cast(*Operator_Overload) use.node);
}

write_operator_hover :: (builder: *String_Builder, resolution: Operator_Resolution) {
    markdown_code_block(builder, operator_signature(resolution.match));

    use_text := operator_use_text(resolution);
    if resolution.used != resolution.wanted {
        print_to_builder(builder, "\nOverloaded operator, `%` calls `operator %` for `%`", operator_text(resolution.wanted), operator_text(resolution.used), use_text);
    } else {
        print_to_builder(builder, "\nOverloaded operator, called for `%`", use_text);
    }

    if resolution.swapped {
        append(builder, " (`#symmetric`, operands swapped)");
    }

    append(builder, ".");

    write_doc_and_location(builder, resolution.overload, operator_doc_comment(resolution.overload));
}

write_operator_reference_hover :: (builder: *String_Builder, reference: *Operator_Overload) -> bool {
    callees := operator_callees(reference);
    if callees.count == 0 {
        return false;
    }

    first := callees[0];
    markdown_code_block(builder, operator_signature({overload = first.overload, proc = callee_procedure(first)}));

    if callees.count > 1 {
        print_to_builder(builder, "\n\n*%*", other_overloads_text(callees.count - 1));
    }

    write_doc_and_location(builder, first.overload, operator_doc_comment(first.overload));
    return true;
}

other_overloads_text :: (others: int) -> string {
    return tprint("+% overload%", others, ifx others == 1 then "" else "s");
}

doc_and_location :: (node: *Node, doc: string) -> string {
    location := declaration_location_text(node);
    if doc.count > 0 && location.count > 0 {
        return tprint("%\n\n%", doc, location);
    }

    return ifx doc.count > 0 then doc else location;
}

write_doc_and_location :: (builder: *String_Builder, node: *Node, doc: string) {
    text := doc_and_location(node, doc);
    if text.count > 0 {
        append(builder, ifx doc.count > 0 then "\n\n---\n\n" else "\n\n");
        append(builder, text);
    }
}

write_context_hover :: (builder: *String_Builder, module: *Module, with_variable: bool) {
    members: [..]Member;
    members.allocator = temp;
    collect_context_members(module, *members);

    if with_variable {
        markdown_code_block(builder, "context: #Context;");
        append(builder, "\n");
    }

    append(builder, "The implicit context of the current procedure, passed to every call.\n");

    code: String_Builder;
    code.allocator = temp;
    append(*code, "#Context :: struct {\n");

    first_added := true;

    for members {
        decl := it.decl;
        is_added := decl.parent && decl.parent.kind == .DIRECTIVE_ADD_CONTEXT;

        if is_added && first_added {
            append(*code, "\n");
            first_added = false;
        }

        print_to_builder(*code, "    %;", declaration_signature(decl, include_value=true));

        if is_added {
            print_to_builder(*code, " // #add_context in %", context_member_origin(decl));
        }

        append(*code, "\n");
    }

    append(*code, "}");
    markdown_code_block(builder, builder_to_string(*code,, temp));
}

is_context_declaration :: (decl: *Declaration) -> bool {
    return decl.name == "context" && is_builtin_declaration(decl);
}

context_member_origin :: (decl: *Declaration) -> string {
    module, path_line := node_origin(decl);
    if module.count > 0 {
        return tprint("module %, %", module, path_line);
    }

    return path_line;
}

write_declaration_hover :: (builder: *String_Builder, decls: []*Declaration, ident: *Identifier) {
    decl := decls[0];
    kind := decl_kind(decl);
    code := hover_signature(decl, ident);
    structure := builtin_type_structure(decl);

    // Small types show the body right after the signature: Range :: struct {.
    if kind == .STRUCT || kind == .ENUM || kind == .UNION || structure {
        body := small_type_body(ifx structure then structure else decl);
        if body.count > 0 {
            code = tprint("%1%2 %3", code, ifx structure then " :: struct" else "", body);
        }
    }

    markdown_code_block(builder, code);
    write_scope_hover(builder, decl, ident);

    if context.server.config.hover_layout {
        write_layout_hover(builder, decl, ident, kind);
    }

    if decls.count > 1 {
        procedures := 0;

        for decls {
            if declaration_is_procedure(it) {
                procedures += 1;
            }
        }

        if procedures > 1 {
            print_to_builder(builder, "\n\n*%*", other_overloads_text(procedures - 1));
        }
    }

    write_doc_and_location(builder, decl, declaration_doc_comment(decl));
}

// Long values like lookup tables would make the hover unreadable
HOVER_VALUE_MAX_LENGTH :: 300;

hover_signature :: (decl: *Declaration, ident: *Identifier) -> string {
    if is_builtin_type_declaration(decl) {
        return decl.name;
    }

    kind := decl_kind(decl);
    env := context_env(decl, ident);

    if kind == .VARIABLE || kind == .CONSTANT || kind == .FIELD || kind == .PARAMETER || kind == .LOOP_VARIABLE {
        // We use type from the context so polymorphic members show the real types...
        type_text: string;

        if ident {
            evaluated := eval_expression(ident);

            if is_known(evaluated) && !evaluated.is_type {
                type_text = eval_to_string(evaluated);
            }
        }

        if type_text.count == 0 {
            evaluated := type_of_declaration(decl);

            if is_known(evaluated) {
                type_text = eval_to_string(evaluated);
            }
        }

        if type_text.count == 0 {
            type_text = declaration_type_text(decl);
        }

        if kind == .PARAMETER && decl.type_inst && contains_restriction(decl.type_inst) {
            evaluated := ifx ident then eval_expression(ident) else type_of_declaration(decl);
            if !is_known(evaluated) || contains_unbound_polymorphic(evaluated.ty) {
                type_text = declaration_type_text(decl);
            }
        }

        if kind == .PARAMETER {
            bound := bound_type(decl.type_inst, env, decl.name);
            if bound {
                type_text = type_to_string(bound);
            }
        }

        prefix := "";
        if kind == .FIELD {
            prefix = "(field) ";
        }

        if kind == .FIELD && decl.parent && decl.parent.kind == .DIRECTIVE_ADD_CONTEXT {
            prefix = "(context field) ";
        }

        if kind == .PARAMETER {
            prefix = "(parameter) ";
        }

        if kind == .LOOP_VARIABLE {
            prefix = "(loop variable) ";
        }

        instance_value := struct_parameter_value_text(decl, env);

        if decl.const && (decl.expression || instance_value.count > 0) {
            value_text := ifx instance_value.count > 0 then instance_value else declaration_value_text(decl, HOVER_VALUE_MAX_LENGTH);

            if decl.type_inst {
                return tprint("%1%2 : %3 : %4", prefix, decl.name, declaration_type_text(decl), value_text);
            }

            if type_text.count == 0 || value_shows_type(decl.expression) || type_of_declaration(decl).is_type {
                return tprint("%1%2 :: %3", prefix, decl.name, value_text);
            }

            return tprint("%1%2 : %3 : %4", prefix, decl.name, type_text, value_text);
        }

        if type_text.count > 0 {
            if decl.expression && (kind == .FIELD || (kind == .VARIABLE && decl.type_inst)) {
                return tprint("%1%2: %3 = %4", prefix, decl.name, type_text, declaration_value_text(decl, HOVER_VALUE_MAX_LENGTH));
            }

            return tprint("%1%2: %3", prefix, decl.name, type_text);
        }

        return tprint("%1%2", prefix, decl.name);
    }

    prefix := ifx kind == .MACRO then "(macro) " else "";

    return tprint("%1%2", prefix, declaration_signature(decl, env=env, wrap=true));
}

context_env :: (decl: *Declaration, ident: *Identifier) -> *Poly_Env {
    env := call_env_at(decl, ident);
    if env {
        return env;
    }

    return ifx is_struct_parameter(decl) then member_env(ident) else null;
}

member_env :: (ident: *Identifier) -> *Poly_Env {
    if !ident {
        return null;
    }

    in_member, base := member_base_of(ident);
    return ifx in_member then lookup_member(base, ident.name).env else null;
}

write_layout_hover :: (builder: *String_Builder, decl: *Declaration, ident: *Identifier, kind: Decl_Kind) {
    if kind == .FIELD {
        env := member_env(ident);
        if env {
            chain := member_chain(ident);
            if chain == ident || !certain_names(chain) {
                return;
            }
        }

        field, found := field_layout(decl, env);
        if !found {
            return;
        }

        print_to_builder(builder, "\n\n**Offset:** %", bytes_text(field.offset));
        write_layout_line(builder, "Size", bytes_text(field.size));
        write_layout_line(builder, "Alignment", bytes_text(field.align));

        if field.overlay {
            write_layout_line(builder, "Overlay", "takes no space of its own");
        } else if field.padding > 0 {
            write_layout_line(builder, "Padding after", bytes_text(field.padding));
        }

        return;
    }

    if ident && is_callee(ident) && is_builtin_declaration(decl) {
        layout := size_of_call_layout(cast(*Procedure_Call) ident.parent);
        if layout.known {
            print_to_builder(builder, "\n\n**Value:** %", bytes_text(layout.size));
        }

        return;
    }

    evaluated: Eval;
    certain: bool;

    if ident {
        used := used_type(ident);
        evaluated = eval_expression(used);
        certain = certain_names(used);
    } else {
        evaluated = type_of_declaration(decl);
        certain = certain_type(decl);
    }

    if evaluated.is_type {
        layout := layout_of(evaluated.ty);
        if layout.known && certain {
            print_to_builder(builder, "\n\n**Size:** %", bytes_text(layout.size));
            write_layout_line(builder, "Alignment", bytes_text(layout.align));
        }

        return;
    }

    if (kind != .CONSTANT && kind != .ENUM_MEMBER) || !decl.expression || is_number_literal(decl.expression) {
        return;
    }

    value, known := declaration_integer(decl);
    if !known {
        return;
    }

    print_to_builder(builder, "\n\n**Value:** %", value);

    if value > 9 {
        print_to_builder(builder, " (0x%)", formatInt(value, base=16));
    }
}

write_layout_line :: (builder: *String_Builder, label: string, value: string) {
    print_to_builder(builder, "  \n**%:** %", label, value);
}

member_chain :: (ident: *Identifier) -> *Node {
    node: *Node = ident;

    while node.parent && (is_member_name(node) || keeps_member_context(node.parent, node)) {
        node = node.parent;
    }

    return node;
}

used_type :: (ident: *Identifier) -> *Node {
    node: *Node = ident;

    while is_member_name(node) {
        node = node.parent;
    }

    if is_callee(node) && eval_expression(node.parent).is_type {
        return node.parent;
    }

    return ident;
}

is_number_literal :: (node: *Node) -> bool {
    if node.kind == .UNARY_OPERATION && (node.(*Unary_Operation).operation == .MINUS || node.(*Unary_Operation).operation == .PLUS) {
        node = node.(*Unary_Operation).expression;
    }

    return is_literal_node(node);
}

bytes_text :: (count: s64) -> string {
    return tprint("% byte%", count, ifx count == 1 then "" else "s");
}

small_type_body :: (decl: *Declaration) -> string {
    file := file_of_node(decl);
    if !file || !decl.expression {
        return "";
    }

    block := type_body_block(decl.expression);
    if !block {
        return "";
    }

    range := node_range(block);
    if range.end.line - range.start.line > 40 {
        lines: [..]string;
        lines.allocator = temp;
        array_add(*lines, "{");

        shown := 0;
        scope := get_scope(file, block);
        if scope {
            for scope.decls {
                if shown >= 30 {
                    array_add(*lines, "    ...");
                    break;
                }

                array_add(*lines, tprint("    %;", declaration_signature(it, false)));
                shown += 1;
            }
        }

        array_add(*lines, "}");
        return join(..lines, separator="\n",, temp);
    }

    text := range_text(file, range);
    return dedent(text);
}

dedent :: (text: string) -> string {
    lines := split(text, "\n",, temp);
    if lines.count <= 1 {
        return text;
    }

    min_indent := 1000;

    for i: 1..lines.count-1 {
        line := lines[i];
        if trim(line).count == 0 {
            continue;
        }

        indent := 0;

        while indent < line.count && (line[indent] == #char " " || line[indent] == #char "\t") {
            indent += 1;
        }

        min_indent = min(min_indent, indent);
    }

    strip := ifx min_indent == 1000 then 0 else min_indent;

    result: [..]string;
    result.allocator = temp;
    array_add(*result, lines[0]);

    for i: 1..lines.count-1 {
        line := lines[i];
        if line.count >= strip {
            array_add(*result, slice(line, strip, line.count - strip));
        } else {
            array_add(*result, trim_left(line));
        }
    }

    return join(..result, separator="\n",, temp);
}

declaration_location_text :: (decl: *Node) -> string {
    file := file_of_node(decl);
    if file && file.is_builtin {
        return "*builtin*";
    }

    module, path_line := node_origin(decl);
    if module.count > 0 {
        return tprint("*module `%`* - %", module, path_line);
    }

    return path_line;
}

node_origin :: (node: *Node) -> module: string, path_line: string {
    file := file_of_node(node);
    if !file {
        return "", "";
    }

    line := node.location.l0 + 1;
    module := file.module;
    if module && (module.kind == .MODULE || module.kind == .PRELOAD || module.kind == .RUNTIME_SUPPORT) {
        return module.name, tprint("%:%", path_filename(file.path), line);
    }

    root := context.server.project_root;
    if file.in_workspace && root.count > 0 {
        return "", tprint("%:%", path_in_directory(file.path, root), line);
    }

    return "", tprint("%:%", path_filename(file.path), line);
}

file_leading_comment :: (path: string) -> string {
    target := load_file(path);
    if !target {
        return "";
    }

    first_token_line := ifx target.tokens.count > 0 then target.tokens[0].l0 else line_count(target);

    lines: [..]string;
    lines.allocator = temp;

    for * target.comments {
        if it.l0 >= first_token_line {
            break;
        }

        array_add(*lines, clean_comment_text(it.string_value, it.multiline));
    }

    text := trim(join(..lines, separator="\n",, temp));

    // Keep hovers short.
    parts := split(text, "\n",, temp);
    if parts.count > 25 {
        parts.count = 25;
        text = tprint("%\n...", join(..parts, separator="\n",, temp));
    }

    return text;
}

import_or_load_target :: (file: *Source_File, position: Position) -> string {
    for node: file.all_nodes {
        if (node.kind == .DIRECTIVE_LOAD || node.kind == .DIRECTIVE_IMPORT) && range_contains(node_range(node), position) {
            return directive_target_path(file, node);
        }
    }

    return "";
}
