Symbol :: struct {
    name: string;
    detail: string;
    kind: LSP_Symbol_Kind;
    range: Range;
    selection: Range;
    children: [..]Symbol;
    deprecated: bool;
}

symbol_for_declaration :: (file: *Source_File, decl: *Declaration) -> Symbol {
    symbol: Symbol;
    symbol.children.allocator = temp;
    symbol.name = decl.name;

    kind := decl_kind(decl);
    symbol.kind = symbol_kind(kind);
    symbol.selection = decl_name_range(decl);
    symbol.range = decl_full_range(decl);

    if kind == .PROCEDURE || kind == .MACRO {
        proc := procedure_of_declaration(decl);
        if proc {
            symbol.detail = procedure_signature_text(proc);
            symbol.deprecated = is_deprecated(decl);

            if proc.body && is_ancestor(decl, proc) {
                add_nested_symbols(file, proc.body.members, *symbol.children);
            }
        }
    } else if kind == .STRUCT || kind == .UNION || kind == .ENUM {
        symbol.detail = decl_kind_name(kind);

        scope := type_body_scope(decl.expression);
        if scope {
            for member: scope.decls {
                child := symbol_for_declaration(file, member);
                if kind == .ENUM {
                    child.kind = symbol_kind(.ENUM_MEMBER);
                }

                array_add(*symbol.children, child);
            }
        }
    } else if decl.type_inst {
        symbol.detail = written_type_text(decl);
    } else if decl.expression && decl.const {
        text := collapse_whitespace(node_text(file, decl.expression));
        if text.count <= 60 {
            symbol.detail = text;
        }
    }

    return symbol;
}

add_nested_symbols :: (file: *Source_File, members: []*Node, out: *[..]Symbol) {
    for member: members {
        if !member {
            continue;
        }

        if member.kind == .DECLARATION {
            decl := cast(*Declaration) member;
            if !decl.const {
                continue;
            }

            kind := decl_kind(decl);
            if kind == .CONSTANT {
                continue;
            }

            array_add(out, symbol_for_declaration(file, decl));
        } else if member.kind == .BLOCK {
            add_nested_symbols(file, member.(*Block).members, out);
        }
    }
}

collect_file_symbols :: (file: *Source_File, out: *[..]Symbol) {
    symbols: [..]Symbol;
    symbols.allocator = temp;

    for file.top_decls {
        array_add(*symbols, symbol_for_declaration(file, it.decl));
    }

    for file.top_operators {
        array_add(*symbols, operator_symbol(file, it.overload));
    }

    for file.add_contexts {
        array_add(*symbols, symbol_for_declaration(file, it.decl));
    }

    for file.scope_directives {
        array_add(*symbols, scope_symbol(file, it));
    }

    quick_sort(symbols, (a: Symbol, b: Symbol) -> int {
        if a.range.start == b.range.start {
            return 0;
        }

        return ifx a.range.start < b.range.start then -1 else 1;
    });

    index := 0;
    nest_symbols(symbols, *index, {line_count(file), 0}, out);
}

nest_symbols :: (symbols: []Symbol, index: *int, end: Position, out: *[..]Symbol) {
    while index.* < symbols.count && symbols[index.*].range.start < end {
        symbol := symbols[index.*];
        index.* += 1;

        if symbol.kind == .NAMESPACE {
            nest_symbols(symbols, index, symbol.range.end, *symbol.children);
            if symbol.children.count == 0 {
                continue;
            }
        }

        array_add(out, symbol);
    }
}

scope_symbol :: (file: *Source_File, directive: *Directive_Set_Scope) -> Symbol {
    symbol: Symbol;
    symbol.children.allocator = temp;
    symbol.kind = .NAMESPACE;
    symbol.range = node_range(directive);
    symbol.selection = token_range(token_at(file, symbol.range.start));
    symbol.name = range_text(file, symbol.selection);
    return symbol;
}

operator_symbol :: (file: *Source_File, overload: *Operator_Overload) -> Symbol {
    symbol: Symbol;
    symbol.children.allocator = temp;
    symbol.name = operator_name(overload);
    symbol.kind = .OPERATOR;
    symbol.range = node_range(overload);
    symbol.selection = operator_name_range(overload);

    proc := operator_procedure(overload);
    if proc {
        symbol.detail = procedure_signature_text(proc);
    }

    return symbol;
}

to_document_symbol :: (file: *Source_File, symbol: *Symbol) -> LSP_Document_Symbol {
    result: LSP_Document_Symbol;
    result.name = ifx symbol.name.count > 0 then symbol.name else "_";
    result.detail = symbol.detail;
    result.kind = symbol.kind;
    if symbol.deprecated {
        result.tags.allocator = temp;
        array_add(*result.tags, .DEPRECATED);
    }

    result.range = to_lsp_range(file, symbol.range);
    result.selectionRange = to_lsp_range(file, symbol.selection);

    result.children.allocator = temp;

    for * symbol.children {
        array_add(*result.children, to_document_symbol(file, it));
    }

    return result;
}

// For clients without hierarchical symbols
add_symbol_information :: (symbols: *[..]LSP_Symbol_Information, file: *Source_File, symbol: *Symbol, container: string) {
    information: LSP_Symbol_Information;
    information.name = ifx symbol.name.count > 0 then symbol.name else "_";
    information.kind = symbol.kind;
    information.location = to_lsp_location(file, symbol.selection);
    information.containerName = container;
    array_add(symbols, information);

    for * symbol.children {
        add_symbol_information(symbols, file, it, symbol.name);
    }
}

handle_document_symbol :: (request: *Request) {
    file := request_file(request);
    if !file {
        return;
    }

    symbols: [..]Symbol;
    symbols.allocator = temp;
    collect_file_symbols(file, *symbols);

    if context.server.client_hierarchical_symbols {
        document_symbols: [..]LSP_Document_Symbol;
        document_symbols.allocator = temp;

        for * symbols {
            array_add(*document_symbols, to_document_symbol(file, it));
        }

        lsp_respond(request.id, document_symbols);
    } else {
        symbol_informations: [..]LSP_Symbol_Information;
        symbol_informations.allocator = temp;

        for * symbols {
            add_symbol_information(*symbol_informations, file, it, "");
        }

        lsp_respond(request.id, symbol_informations);
    }
}

MAX_WORKSPACE_SYMBOLS :: 1000;

Symbol_Match :: struct {
    file: *Source_File;
    decl: *Declaration;
    name: string;
    kind: LSP_Symbol_Kind;
    rank: int;
}

handle_workspace_symbol :: (request: *Request) {
    ensure_analysis();
    ensure_workspace_parsed();

    params, ok := request_params(request, LSP_Workspace_Symbol_Params);
    if !ok {
        lsp_respond_null(request.id);
        return;
    }

    matches: [..]Symbol_Match;
    matches.allocator = temp;

    for file: parsed_files(with_builtin=false) {
        if !in_symbol_scope(file) {
            continue;
        }

        container := ifx in_queried_module(file, params.query) then file.module.name else "";

        for * file.top_decls {
            add_symbol_matches(*matches, file, it.decl, container, params.query);
        }
    }

    quick_sort(matches, (a: Symbol_Match, b: Symbol_Match) -> int {
        if a.rank != b.rank {
            return a.rank - b.rank;
        }

        if a.file.in_workspace != b.file.in_workspace {
            return ifx a.file.in_workspace then -1 else 1;
        }

        if a.name.count != b.name.count {
            return a.name.count - b.name.count;
        }

        return compare(a.name, b.name);
    });

    if matches.count > MAX_WORKSPACE_SYMBOLS {
        matches.count = MAX_WORKSPACE_SYMBOLS;
    }

    symbols: [..]LSP_Symbol_Information;
    symbols.allocator = temp;
    array_reserve(*symbols, matches.count);

    for matches {
        information: LSP_Symbol_Information;
        information.name = it.name;
        information.kind = it.kind;
        information.location = to_lsp_location(it.file, decl_name_range(it.decl));

        module := it.file.module;
        if module && module.kind == .MODULE {
            information.containerName = module.name;
        }

        array_add(*symbols, information);
    }

    lsp_respond(request.id, symbols);
}

in_symbol_scope :: (file: *Source_File) -> bool {
    module := file.module;

    if context.server.config.workspace_symbol_scope == .ALL && module && module.kind != .PROGRAM {
        return true;
    }

    return file.in_workspace;
}

in_queried_module :: (file: *Source_File, query: string) -> bool {
    module := file.module;
    if !module || module.kind != .MODULE || query.count <= module.name.count {
        return false;
    }

    return query[module.name.count] == #char "." && begins_with_nocase(query, module.name);
}

add_symbol_matches :: (matches: *[..]Symbol_Match, file: *Source_File, decl: *Declaration, container: string, query: string) {
    if decl.name.count == 0 {
        return;
    }

    name := decl.name;
    rank := symbol_match_rank(name, query);

    if container.count > 0 {
        name = tprint("%.%", container, name);

        qualified_rank := symbol_match_rank(name, query);
        if rank < 0 || (qualified_rank >= 0 && qualified_rank < rank) {
            rank = qualified_rank;
        }
    }

    if rank >= 0 {
        match := array_add(matches);
        match.file = file;
        match.decl = decl;
        match.name = name;
        match.kind = symbol_kind(decl_kind(decl, false));
        match.rank = rank;
    }

    if query.count == 0 {
        return;
    }

    scope := type_body_scope(decl.expression);
    if !scope || equal_nocase(query, tprint("%.", container)) {
        return;
    }

    for member: scope.decls {
        add_symbol_matches(matches, file, member, name, query);
    }
}

// Lower is better, -1 for no match.
symbol_match_rank :: (name: string, query: string) -> int {
    if !fuzzy_match_anywhere(name, query) {
        return -1;
    }

    if equal_nocase(name, query) {
        return 0;
    }

    if begins_with_nocase(name, query) {
        return 1;
    }

    return ifx contains_nocase(name, query) then 2 else 3;
}

fuzzy_match_anywhere :: (candidate: string, pattern: string) -> bool {
    j := 0;

    for i: 0..candidate.count-1 {
        if j < pattern.count && to_lower(candidate[i]) == to_lower(pattern[j]) {
            j += 1;
        }
    }

    return j == pattern.count;
}
