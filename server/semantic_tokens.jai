Semantic_Token_Type :: enum u32 {
    NAMESPACE;
    TYPE;
    STRUCT;
    ENUM;
    TYPE_PARAMETER;
    PARAMETER;
    VARIABLE;
    PROPERTY;
    ENUM_MEMBER;
    FUNCTION;
    MACRO;
    KEYWORD;
    DECORATOR;
}

Semantic_Token_Modifiers :: enum_flags u32 {
    DECLARATION;
    READONLY;
    STATIC;
    DEPRECATED;
    DEFAULT_LIBRARY;
    MODIFICATION;
}

semantic_tokens_legend :: () -> LSP_Semantic_Tokens_Legend {
    return {legend_names(Semantic_Token_Type), legend_names(Semantic_Token_Modifiers)};
}

legend_names :: ($T: Type) -> []string {
    names := enum_names(T);
    result := NewArray(names.count, string,, temp);

    for names {
        builder: String_Builder;
        builder.allocator = temp;
        upper_next := false;

        for char: cast([]u8) it {
            if char == #char "_" {
                upper_next = true;
                continue;
            }

            append(*builder, ifx upper_next then char else to_lower(char));
            upper_next = false;
        }

        result[it_index] = builder_to_string(*builder,, temp);
    }

    return result;
}

Semantic_Token :: struct {
    line: int;
    start: int;
    length: int;
    type: Semantic_Token_Type;
    modifiers: Semantic_Token_Modifiers;
}

token_type_for_kind :: (kind: Decl_Kind) -> Semantic_Token_Type {
    if kind == {
        case .VARIABLE;       return .VARIABLE;
        case .CONSTANT;       return .VARIABLE;
        case .PROCEDURE;      return .FUNCTION;
        case .MACRO;          return .MACRO; // @TODO: Should be macro?
        case .STRUCT;         return .STRUCT;
        case .UNION;          return .STRUCT;
        case .ENUM;           return .ENUM;
        case .ENUM_MEMBER;    return .ENUM_MEMBER;
        case .FIELD;          return .PROPERTY;
        case .PARAMETER;      return .PARAMETER;
        case .TYPE_PARAMETER; return .TYPE_PARAMETER;
        case .MODULE;         return .NAMESPACE;
        case .LIBRARY;        return .NAMESPACE;
        case .TYPE_ALIAS;     return .TYPE;
        case .LOOP_VARIABLE;  return .VARIABLE;
    }

    return .VARIABLE;
}

classify_declaration :: (decl: *Declaration, is_declaration: bool) -> Semantic_Token_Type, Semantic_Token_Modifiers {
    kind := decl_kind(decl);
    type := token_type_for_kind(kind);

    modifiers: Semantic_Token_Modifiers;
    if is_declaration {
        modifiers |= .DECLARATION;
    }

    if decl.const && (kind == .CONSTANT || kind == .ENUM_MEMBER) {
        modifiers |= .READONLY;
    }

    if kind == .VARIABLE && !enclosing_procedure(decl) {
        modifiers |= .STATIC;
    }

    file := file_of_node(decl);
    if file && (file.is_builtin || (file.module && file.module.kind != .PROGRAM && !file.in_workspace)) {
        modifiers |= .DEFAULT_LIBRARY;
    }

    if (kind == .PROCEDURE || kind == .MACRO) && is_deprecated(decl) {
        modifiers |= .DEPRECATED;
    }

    // Builtin aliases of primitives we show as types
    if file && file.is_builtin && primitive_type(decl.name) {
        type = .TYPE;
    }

    return type, modifiers;
}

compute_semantic_tokens :: (file: *Source_File, range: Range, has_range: bool) -> [..]Semantic_Token {
    tokens: [..]Semantic_Token;
    tokens.allocator = temp;

    in_range :: (range: Range, position: Position, has_range: bool) -> bool {
        if !has_range {
            return true;
        }

        return range.start.line <= position.line && position.line <= range.end.line;
    }

    for decl: file.declarations {
        _, synthetic := synthetic_info(decl);
        if synthetic {
            continue;
        }

        if decl.name.count == 0 {
            continue;
        }

        name_range := decl_name_range(decl);
        if !in_range(range, name_range.start, has_range) {
            continue;
        }

        if range_text(file, name_range) != decl.name {
            continue;
        }

        type, modifiers := classify_declaration(decl, true);
        array_add(*tokens, {name_range.start.line, name_range.start.character, decl.name.count, type, modifiers});
    }

    for ident: file.identifiers {
        ident_range := identifier_range(ident);
        if !in_range(range, ident_range.start, has_range) {
            continue;
        }

        if range_text(file, ident_range) != ident.name {
            continue;
        }

        type := Semantic_Token_Type.TYPE;
        modifiers := Semantic_Token_Modifiers.DEFAULT_LIBRARY;

        ok, own_decl := table_find(*file.ident_decl, ident);
        if ok {
            type, modifiers = classify_declaration(own_decl, true);
        } else if !primitive_type(ident.name) || is_hidden_builtin_type(ident) {
            decls := resolve_identifier_declarations(ident);
            if decls.count == 0 {
                continue;
            }

            type, modifiers = classify_declaration(decls[0], false);
            if is_write_reference(ident) {
                modifiers |= .MODIFICATION;
            }
        }

        array_add(*tokens, {ident_range.start.line, ident_range.start.character, ident.name.count, type, modifiers});
    }

    for * token: file.tokens {
        if token.kind != .NOTE {
            continue;
        }

        if !in_range(range, token_start(token), has_range) {
            continue;
        }

        array_add(*tokens, {line=token.l0, start=token.c0, length=token.c1 - token.c0, type=.DECORATOR});
    }

    compare :: (left: Semantic_Token, right: Semantic_Token) -> s64 {
        if left.line != right.line {
            return left.line - right.line;
        }

        return left.start - right.start;
    }

    quick_sort(tokens, compare);

    result: [..]Semantic_Token;
    result.allocator = temp;

    for tokens {
        if result.count > 0 {
            last_token := result[result.count - 1];
            if last_token.line == it.line && it.start < last_token.start + last_token.length {
                continue;
            }
        }

        array_add(*result, it);
    }

    return result;
}

respond_semantic_tokens :: (request: *Request, file: *Source_File, tokens: []Semantic_Token) {
    data: [..]u32;
    data.allocator = temp;
    array_reserve(*data, tokens.count * 5);

    previous_line := 0;
    previous_start := 0;

    for tokens {
        start := byte_column_to_client(file, it.line, it.start);
        end := byte_column_to_client(file, it.line, it.start + it.length);
        delta_line := it.line - previous_line;
        delta_start := ifx delta_line == 0 then start - previous_start else start;

        array_add(*data, cast(u32) delta_line, cast(u32) delta_start, cast(u32) (end - start), cast(u32) it.type, cast(u32) it.modifiers);

        previous_line = it.line;
        previous_start = start;
    }

    result: LSP_Semantic_Tokens;
    result.data = data;
    lsp_respond(request.id, result);
}

handle_semantic_tokens_full :: (request: *Request) {
    file := request_file(request);
    if !file {
        return;
    }

    tokens := compute_semantic_tokens(file, {}, false);
    respond_semantic_tokens(request, file, tokens);
}

handle_semantic_tokens_range :: (request: *Request) {
    file := request_file(request);
    if !file {
        return;
    }

    params, ok := request_params(request, LSP_Text_Document_Range_Params);
    if !ok {
        lsp_respond_null(request.id);
        return;
    }

    range := read_range(file, params.range);
    tokens := compute_semantic_tokens(file, range, true);
    respond_semantic_tokens(request, file, tokens);
}
