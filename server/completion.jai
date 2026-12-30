Completion_Item :: struct {
    label: string;
    kind: LSP_Completion_Item_Kind;
    label_detail: string;
    description: string;
    insert_text: string;
    is_snippet: bool;
    sort_text: string;
    filter_text: string;
    deprecated: bool;
    documentation: string;
    decl: *Declaration;
    command_retrigger: bool;
    removes_before: bool;
    removed_range: Range;
    method_style: bool; // value.proc becomes proc(value) -- "fake" methods
    named_argument: bool;
    value_type: *Ty;
    replaces: bool;
    replaced_range: Range;
    env: *Poly_Env;
}

Completion_List :: struct {
    items: [..]Completion_Item;
    replace_range: Range;
    incomplete: bool;
    seen: Table(string, bool);
    overloads: Table(string, [..]*Declaration);
    expected: *Ty;
    only_types: bool;
    iterating: *For;
}

SORT_LOCAL   :: "0";
SORT_MEMBER  :: "0";
SORT_FILE    :: "1";
SORT_IMPORT  :: "2";
SORT_BUILTIN :: "3";
SORT_KEYWORD :: "4";

handle_completion :: (request: *Request) {
    file, position := request_file_position(request);
    if !file {
        return;
    }

    list: Completion_List;
    list.items.allocator = temp;
    list.seen.allocator = temp;
    list.overloads.allocator = temp;

    prefix, prefix_range := word_prefix_at(file, position);
    list.replace_range = prefix_range;

    if !position_in_comment(file, position) {
        compute_completions(file, position, prefix, prefix_range, *list);
    }

    if prefix.count > 0 || list.only_types {
        filtered: [..]Completion_Item;
        filtered.allocator = temp;

        for list.items {
            if prefix.count > 0 && !fuzzy_match(trim_left(it.label, "."), prefix) {
                continue;
            }

            if list.only_types && !item_names_type(it) {
                continue;
            }

            array_add(*filtered, it);
        }

        list.items = filtered;
        list.incomplete = prefix.count > 0;
    }

    if list.expected || list.iterating {
        rank_by_expected_type(*list);
    }

    write_completion_list(request, file, *list);
}

fuzzy_match :: (candidate: string, pattern: string) -> bool {
    if pattern.count == 0 {
        return true;
    }

    if candidate.count == 0 {
        return false;
    }

    if to_lower(candidate[0]) != to_lower(pattern[0]) && !(candidate[0] == #char "_" && candidate.count > 1) {
        return false;
    }

    return fuzzy_match_anywhere(candidate, pattern);
}

compute_completions :: (file: *Source_File, position: Position, prefix: string, prefix_range: Range, list: *Completion_List) {
    cursor := token_before(file, position);
    if in_string_token(file, cursor, position) {
        complete_path_in_string(file, position, cursor, list);
        return;
    }

    if cursor >= 0 && position <= token_end(*file.tokens[cursor]) {
        kind := file.tokens[cursor].kind;

        if kind == .DIRECTIVE || kind == #char "#" {
            complete_directives(list);
            return;
        }

        if kind == .NOTE || kind == #char "@" {
            complete_notes(list);
            return;
        }

        if kind == .NUMBER {
            return;
        }
    }

    before := token_before(file, prefix_range.start);
    attached := before >= 0 && token_end(*file.tokens[before]) == prefix_range.start;

    dot_start := Position.{prefix_range.start.line, prefix_range.start.character - 1};
    dot := before >= 0 && token_start(*file.tokens[before]) == dot_start && array_find(DOT_TOKENS, file.tokens[before].kind);

    if dot {
        chain_end := before - 1;

        if ends_chain(file, chain_end) && touches_next(file, chain_end) {
            first := chain_start(file, chain_end);
            complete_members(file, position, prefix_range.start, first, chain_end, list);

            list.expected = completion_expected_type(file, position, token_start(*file.tokens[first]), prefix_range);
            set_position_kind(file, position, first - 1, list);

            return;
        }

        complete_inferred_members(file, position, token_start(*file.tokens[before]), list);
        return;
    }

    if attached && file.tokens[before].kind == .DOUBLE_DOT && !is_range_dots(file, before) {
        return; // Spread ..args or [..
    }

    field_position := complete_struct_literal_fields(file, position, list);

    complete_named_arguments(file, position, list);

    complete_general(file, position, list);

    if !field_position {
        list.expected = completion_expected_type(file, position, prefix_range.start, prefix_range);
        add_expected_enum_members(list);
        add_expected_lambdas(file, position, prefix_range, list);
    }

    set_position_kind(file, position, before, list);
}

DOT_TOKENS :: Token.Kind.[#char ".", .DOUBLE_DOT, .BEGIN_STRUCT_LITERAL, .BEGIN_ARRAY_LITERAL];

set_position_kind :: (file: *Source_File, position: Position, before: int, list: *Completion_List) {
    list.only_types = is_type_position(file, before);

    if is_loop_iterator_position(file, before) {
        list.iterating = cast(*For) node_at_position(file, position, cast(*void) null, (node: *Node, data: *void) -> bool {
            return node.kind == .FOR;
        });
    }
}

// for |, for < |, for it: |, for it, index: |, for * it: |
is_loop_iterator_position :: (file: *Source_File, before: int) -> bool {
    i := before;

    if token_kind(file, i) == #char ":" {
        i -= 1;

        while token_kind(file, i) == .IDENTIFIER || token_kind(file, i) == #char "," {
            i -= 1;
        }
    }

    while token_kind(file, i) == #char "<" || token_kind(file, i) == #char "*" {
        i -= 1;
    }

    return token_kind(file, i) == .KEYWORD_FOR;
}

item_names_type :: (item: Completion_Item) -> bool {
    if item.decl {
        return declaration_names_type(item.decl);
    }

    return array_find(string.["struct", "union", "enum", "enum_flags"], item.label);
}

declaration_names_type :: (decl: *Declaration) -> bool {
    kind := decl_kind(decl);
    if kind == .STRUCT || kind == .UNION || kind == .ENUM || kind == .TYPE_ALIAS || kind == .TYPE_PARAMETER || kind == .MODULE {
        return true;
    }

    if kind == .PROCEDURE || kind == .MACRO {
        proc := procedure_of_declaration(decl);
        if proc && proc.returns.count == 1 {
            returned := return_type_of(proc.returns, 0);
            return returned && returned.kind == .TYPE;
        }
    }

    return false;
}

is_type_position :: (file: *Source_File, before: int) -> bool {
    i := before;

    // Pointers *T, **T
    while token_kind(file, i) == #char "*" {
        i -= 1;
    }

    if i < 0 {
        return false;
    }

    if token_kind(file, i) == {
        case #char ":";
            // for it: | wants the iterated value
            return !is_loop_iterator_position(file, i);

        case .ARROW_RIGHT;
            return true;

        case #char "]";
            open := matching_opening(file, i);
            if open < 0 {
                return false;
            }

            return open == 0 || !ends_value(*file.tokens[open - 1]) || !touches_next(file, open - 1);

        case #char "(";
            j := i - 1;

            while token_kind(file, j) == .IDENTIFIER && token_kind(file, j - 1) == #char "," {
                j -= 2;
            }

            return token_kind(file, j) == .KEYWORD_CAST || (token_kind(file, j) == .IDENTIFIER && file.tokens[j].string_value == "size_of");
    }

    return false;
}

add_declaration_item :: (list: *Completion_List, decl: *Declaration, sort_group: string) {
    if decl.name.count == 0 {
        return;
    }

    if begins_with(decl.name, "__") && is_builtin_declaration(decl) {
        return;
    }

    add_overload(list, decl);

    if !add_to_seen(*list.seen, decl.name) {
        return;
    }

    kind := decl_kind(decl);

    item: Completion_Item;
    item.label = decl.name;
    item.kind = completion_kind(kind);
    item.decl = decl;
    item.sort_text = tprint("%1%2", sort_group, decl.name);

    file := file_of_node(decl);

    if kind == .PROCEDURE || kind == .MACRO {
        proc := procedure_of_declaration(decl);
        if proc {
            item.label_detail = tprint(" %", procedure_signature_text(proc));
            item.deprecated = is_deprecated(decl);

            if context.server.client_snippets && context.server.config.auto_insert_parentheses {
                if proc.arguments.count == 0 {
                    item.insert_text = tprint("%()", decl.name);
                } else {
                    item.insert_text = tprint("%($0)", decl.name);
                    item.is_snippet = true;
                    item.command_retrigger = true;
                }
            }
        }
    } else if decl.type_inst {
        item.label_detail = tprint(": %", written_type_text(decl));
    } else if kind == .STRUCT {
        item.label_detail = " struct";
    } else if kind == .ENUM {
        item.label_detail = " enum";
    } else if kind == .UNION {
        item.label_detail = " union";
    } else if kind == .MODULE {
        item.label_detail = " module";
    } else if decl.const && decl.expression && is_literal_node(decl.expression) {
        item.label_detail = tprint(" :: %", collapse_whitespace(node_text(file, decl.expression)));
    } else if sort_group == SORT_LOCAL && (kind == .VARIABLE || kind == .PARAMETER || kind == .LOOP_VARIABLE) {
        // Types of locals are cheap to infer and very useful...
        type_text := value_type_text(decl);
        if type_text.count > 0 {
            item.label_detail = tprint(": %", type_text);
        }
    }

    if file {
        if file.is_builtin {
            item.description = "builtin";
        } else if file.module && file.module.kind != .PROGRAM {
            item.description = file.module.name;
        }
    }

    array_add(*list.items, item);
}

add_overload :: (list: *Completion_List, decl: *Declaration) {
    if !declaration_is_procedure(decl) {
        return;
    }

    procedures, added := find_or_add(*list.overloads, decl.name);
    if added {
        procedures.allocator = temp;
    }

    array_add_if_unique(procedures, decl);
}

other_overloads :: (list: *Completion_List, item: Completion_Item) -> int {
    if !item.decl || item.method_style || !declaration_is_procedure(item.decl) {
        return 0;
    }

    found, procedures := table_find(*list.overloads, item.decl.name);
    if !found {
        return 0;
    }

    return procedures.count - 1;
}

// "+2 overloads, Basic"
description_with_overloads :: (description: string, others: int) -> string {
    if others == 0 {
        return description;
    }

    overloads := other_overloads_text(others);

    if description.count == 0 {
        return overloads;
    }

    return tprint("%, %", overloads, description);
}

add_keyword_items :: (list: *Completion_List) {
    for KEYWORDS {
        if table_contains(*list.seen, it.name) {
            continue;
        }

        item: Completion_Item;
        item.label = it.name;
        item.kind = .KEYWORD;
        item.documentation = it.doc;
        item.sort_text = tprint("%1%2", SORT_KEYWORD, it.name);

        if it.snippet.count > 0 && context.server.client_snippets && context.server.config.snippets {
            snippet: Completion_Item;
            snippet.label = it.name;
            snippet.kind = .SNIPPET;
            snippet.label_detail = " ...";
            snippet.insert_text = it.snippet;
            snippet.is_snippet = true;
            snippet.documentation = it.doc;
            snippet.sort_text = tprint("%1%2~", SORT_KEYWORD, it.name);
            array_add(*list.items, snippet);
        }

        array_add(*list.items, item);
    }
}

complete_general :: (file: *Source_File, position: Position, list: *Completion_List) {
    visible := visible_declarations_at(file, position);

    being_defined := declaration_being_defined(file, position);

    for visible {
        if it.decl == being_defined {
            continue;
        }

        group := SORT_IMPORT;
        if it.local {
            group = SORT_LOCAL;
        } else if it.from_module == file.module {
            group = SORT_FILE;
        } else if it.from_module == context.server.builtin_module || it.from_module == context.server.preload_module || it.from_module == context.server.runtime_support_module {
            group = SORT_BUILTIN;
        }

        add_declaration_item(list, it.decl, group);
    }

    add_keyword_items(list);
}

declaration_being_defined :: (file: *Source_File, position: Position) -> *Declaration {
    for decl: file.declarations {
        expression := decl.expression;
        if expression && (expression.kind == .PROCEDURE || expression.kind == .STRUCT || expression.kind == .UNION || expression.kind == .ENUM) {
            continue;
        }

        if !range_contains(node_range(decl), position) {
            continue;
        }

        if position <= decl_name_range(decl).end {
            continue;
        }

        return decl;
    }

    return null;
}

complete_members :: (file: *Source_File, position: Position, word_start: Position, first: int, last: int, list: *Completion_List) {
    chain := tokens_text(file, first, last);
    chain_start := token_start(*file.tokens[first]);
    node := parse_expression_at(file, chain, chain_start, position);
    if !node {
        return;
    }

    base: Eval;
    designator := false;
    literal_type := designator_literal_type(file, first, position);
    if literal_type {
        base = eval_member_chain(value_of(literal_type), node);
        designator = is_known(base);
    }

    if !designator {
        base = eval_expression(node);
    }

    if !is_known(base) {
        return;
    }

    if !designator && !base.is_type && base.ty.kind != .MODULE && context.server.config.fake_methods {
        add_method_style_items(file, position, word_start, chain, chain_start, node, base, list);
    }

    for members_of(base) {
        add_declaration_item(list, it.decl, SORT_MEMBER);

        if !it.env || list.items.count == 0 {
            continue;
        }

        last_item := *list.items[list.items.count - 1];
        if last_item.decl != it.decl {
            continue;
        }

        last_item.env = it.env;

        if !declaration_is_procedure(it.decl) {
            type_text := value_type_text(it.decl, it.env);
            if type_text.count > 0 {
                last_item.label_detail = tprint(": %", type_text);
            }

            value, is_type := struct_parameter_value_text(it.decl, it.env);
            if value.count > 0 {
                last_item.label_detail = ifx is_type then tprint(" = %", value) else tprint(" :: %", value);
            }
        }
    }

    if !designator && !base.is_type && base.ty.kind == .POINTER && !is_void_pointer(base.ty) {
        item: Completion_Item;
        item.label = "*";
        item.kind = .OPERATOR;
        item.label_detail = tprint(": %", type_to_string(base.ty.elem));
        item.description = "dereference";
        item.sort_text = tprint("%~*", SORT_MEMBER);
        item.value_type = base.ty.elem;
        array_add(*list.items, item);
    }
}

// After "value.|" we offer also procedures that take the value (or pointer to it) as first argument ("fake" methods...)
// I personally like this feature but some people might find it confusing so we maybe disable it by default??
add_method_style_items :: (file: *Source_File, position: Position, word_start: Position, chain: string, chain_start: Position, node: *Node, base: Eval, list: *Completion_List) {
    if chain_start.line != position.line {
        return;
    }

    value_type := base.ty;
    if value_type.kind == .UNKNOWN || value_type.kind == .NULL || value_type.kind == .VOID {
        return;
    }

    visible := visible_declarations_at(file, position);

    Added_Method :: struct {
        index: int;
        adjusted: bool;
    }

    added: Table(string, Added_Method);
    added.allocator = temp;

    for entry: visible {
        decl := entry.decl;
        if !decl.expression || decl.expression.kind != .PROCEDURE {
            continue;
        }

        existing := table_find_pointer(*added, decl.name);
        if existing && !existing.adjusted {
            continue;
        }

        proc := cast(*Procedure) decl.expression;
        if proc.arguments.count == 0 {
            continue;
        }

        first := unwrap_declaration(proc.arguments[0]);
        if !first || !first.type_inst {
            continue;
        }

        pattern := first.type_inst;

        inner := pattern;

        while is_unary_pointer(inner) {
            inner = inner.(*Unary_Operation).expression;
        }

        if !inner {
            continue;
        }

        if inner.kind == .POLYMORPHIC_CONSTANT && !inner.(*Polymorphic_Constant).restriction {
            continue;
        }

        if inner.kind == .IDENTIFIER && (inner.(*Identifier).name == "Any" || inner.(*Identifier).name == "Type" || inner.(*Identifier).name == "Code") {
            continue;
        }

        if is_spread(pattern) {
            continue;
        }

        actual, pass_address := passed_type(pattern, value_type);

        passed := dereferenced_argument(pattern, actual);
        adjusted := pass_address || passed != actual;
        actual = passed;

        if existing && adjusted {
            continue;
        }

        env := New(Poly_Env,, result_allocator());
        if !pattern_matches(pattern, actual, env) {
            continue;
        }

        if !contains_polymorphic(pattern) {
            expected := eval_type(pattern);
            if !expected || expected.kind == .UNKNOWN || !type_converts(expected, actual) {
                continue;
            }

            if expected.kind != actual.kind {
                continue;
            }

            // Every pointer converts to *void, so procs like free or NSAddressOfSymbol are only noise...
            if expected.kind == .POINTER && is_void_pointer(expected) && !is_void_pointer(actual) {
                continue;
            }
        }

        argument := ifx pass_address then tprint("*%", chain) else chain;

        item: Completion_Item;
        item.label = decl.name;
        item.kind = .METHOD;
        item.decl = decl;
        item.method_style = true;
        item.sort_text = tprint("5%", decl.name);
        item.description = tprint("%(%, ...)", decl.name, argument);

        // Value before dot is the first argument so table.Key_Type or T of the rest are known.
        bind_argument(env, first, value_of(actual));

        item.env = env;
        item.label_detail = tprint(" %", procedure_signature_text(proc, env));

        if proc.arguments.count > 1 && context.server.client_snippets {
            item.insert_text = tprint("%(%, $0)", decl.name, argument);
            item.is_snippet = true;
            item.command_retrigger = true;
        } else {
            item.insert_text = tprint("%(%)", decl.name, argument);
        }

        item.removes_before = true;
        item.removed_range = {chain_start, word_start};

        if existing {
            list.items[existing.index] = item;
            existing.adjusted = false;
        } else {
            table_add(*added, decl.name, {list.items.count, adjusted});
            array_add(*list.items, item);
        }
    }
}

complete_inferred_members :: (file: *Source_File, position: Position, dot: Position, list: *Completion_List) {

    add_members_of :: (list: *Completion_List, type: *Ty, sort_group: string) {
        if type.kind != .ENUM && !is_struct_or_union(type) {
            return;
        }

        for members_of(type_value(type)) {
            if type.kind == .ENUM || it.decl.const {
                add_declaration_item(list, it.decl, sort_group);
            }
        }
    }

    // Overloaded procedure: we offer members of every overloads parameter type.
    overload_types := argument_types_of_overloads(file, position);
    if overload_types.count > 1 {
        for overload_types {
            if it.fits {
                add_members_of(list, it.type, SORT_MEMBER);
            }
        }

        for overload_types {
            if !it.fits {
                add_members_of(list, it.type, SORT_FILE);
            }
        }

        return;
    }

    expected := expected_type_at(file, position, dot);
    if !is_known(expected) {
        return;
    }

    add_members_of(list, expected.ty, SORT_MEMBER);
}

arguments_after :: (file: *Source_File, position: Position) -> int {
    _, commas := closing_bracket_after(file, token_before(file, position) + 1);
    return commas;
}

Overload_Argument_Type :: struct {
    type: *Ty;
    fits: bool;
}

argument_types_of_overloads :: (file: *Source_File, position: Position) -> [..]Overload_Argument_Type {
    result: [..]Overload_Argument_Type;
    result.allocator = temp;

    site, ok := call_site_at(file, position);
    if !ok || site.named_argument.count > 0 {
        return result;
    }

    argument_count := site.arg_index + 1 + arguments_after(file, position);

    for callee: site.callees {
        type, params := site_parameter_type(site, callee);
        if !type || type.kind == .UNKNOWN {
            continue;
        }

        fits := arity_fits(params, argument_count);
        existing: *Overload_Argument_Type;

        for * result {
            if it.type == type || (it.type.kind == type.kind && it.type.node && it.type.node == type.node) {
                existing = it;
            }
        }

        if existing {
            if fits {
                existing.fits = true;
            }
        } else {
            array_add(*result, {type, fits});
        }
    }

    return result;
}

argument_type :: (site: Call_Site) -> *Ty {
    for callee: site.callees {
        type := site_parameter_type(site, callee);
        if type && type.kind != .UNKNOWN {
            return type;
        }
    }

    return null;
}

expected_type_at :: (file: *Source_File, position: Position, dot: Position) -> Eval {
    unary := node_starting_at(file.all_nodes, dot, .UNARY_OPERATION);
    if unary && unary.(*Unary_Operation).operation == .DOT {
        evaluated := expected_type_of(unary);
        if is_known(evaluated) {
            return evaluated;
        }
    }

    before := token_before(file, dot);
    before_kind := token_kind(file, before);

    site, in_call := call_site_at(file, position);
    argument := ifx in_call then argument_type(site) else null;

    if argument && site.named_argument.count > 0 {
        return value_of(argument);
    }

    if before_kind == .KEYWORD_CASE {
        switch := node_at_position(file, position, cast(*void) null, (node: *Node, data: *void) -> bool {
            return node.kind == .IF && node.(*If).if_kind == .SWITCH;
        });

        subject_type := ifx switch then switch_subject_type(cast(*If) switch) else unknown_eval();
        if is_known(subject_type) {
            return subject_type;
        }
    }

    if array_find(VALUE_OPERATORS, before_kind) {
        colon := ifx before_kind == #char "=" then declared_type_colon(file, before) else -1;
        if colon >= 0 && colon + 1 < before {
            node := parse_expression_at(file, tokens_text(file, colon + 1, before - 1), token_start(*file.tokens[colon + 1]), position);
            type := ifx node then eval_type(node) else null;
            if type && type.kind != .UNKNOWN {
                return value_of(type);
            }
        }

        node := parse_chain_ending_at(file, before - 1, position);
        evaluated := eval_expression(node);
        if is_known(evaluated) {
            return value_of(evaluated.ty);
        }
    }

    if argument {
        return value_of(argument);
    }

    if before_kind == .KEYWORD_RETURN {
        scope := scope_node_at_position(file, position);
        proc := enclosing_procedure(scope);
        if proc && proc.returns.count > 0 {
            return value_of(return_type_of(proc.returns, 0));
        }
    }

    return unknown_eval();
}

VALUE_OPERATORS :: Token.Kind.[
    #char "=", .IS_EQUAL, .IS_NOT_EQUAL, .LESS_EQUAL, .GREATER_EQUAL, #char "|", #char "&", .PIPE_EQUAL, .BITWISE_AND_ASSIGNMENT,
];

complete_struct_literal_fields :: (file: *Source_File, position: Position, list: *Completion_List) -> bool {
    items, literal_type := struct_literal_items_at(file, position);
    if !literal_type || !items.at_item_start {
        return false;
    }

    for field: struct_fields(literal_type) {
        decl := field.decl;
        item := named_value_item(decl);
        item.label = decl.name;
        item.sort_text = tprint("0%", decl.name);
        if decl.type_inst {
            item.label_detail = tprint(": %", declaration_type_text(decl, field.env));
        }

        table_set(*list.seen, decl.name, true);
        array_add(*list.items, item);
    }

    return true;
}

Type_Match :: enum u8 {
    NONE;
    COMPATIBLE;
    EXACT;
}

completion_type_match :: (expected: *Ty, actual: *Ty) -> Type_Match {
    if !expected || !actual {
        return .NONE;
    }

    if expected.kind == .UNKNOWN || actual.kind == .UNKNOWN || expected.kind == .ANY {
        return .NONE;
    }

    if expected.kind == .POLYMORPHIC || actual.kind == .POLYMORPHIC {
        return .NONE;
    }

    ok, cost := argument_cost(expected, value_of(actual));
    if !ok {
        return .NONE;
    }

    if is_free(cost) && (expected.kind != .PROCEDURE || expected == actual) {
        return .EXACT;
    }

    return .COMPATIBLE;
}

completion_expected_type :: (file: *Source_File, position: Position, start: Position, prefix_range: Range) -> *Ty {
    ident := ifx prefix_range.end != prefix_range.start then node_starting_at(file.identifiers, prefix_range.start) else null;
    if ident {
        node: *Node = ident;

        while is_member_name(node) || is_callee(node) {
            node = node.parent;
        }

        expected := expected_type_of(node);
        if is_known(expected) {
            return expected.ty;
        }
    }

    before := token_before(file, start);
    if before < 0 {
        return null;
    }

    if token_kind(file, before) == {
        case .DIRECTIVE;
            if file.tokens[before].string_value == "if" {
                return ty_bool; // #if |
            }

        case .KEYWORD_IF; #through;
        case .KEYWORD_IFX; #through;
        case .KEYWORD_WHILE; #through;
        case .LOGICAL_AND; #through;
        case .LOGICAL_OR; #through;
        case #char "!";
            return ty_bool;

        case .DOUBLE_DOT;
            if is_range_dots(file, before) {
                return ty_s64;
            }

        case #char "=";
            member, is_designator := designator_value_type(file, before, position);
            if is_designator {
                return member;
            }
    }

    expected := expected_type_at(file, position, start);
    if is_known(expected) {
        return expected.ty;
    }

    return null;
}

add_expected_enum_members :: (list: *Completion_List) {
    expected := list.expected;
    if !expected || expected.kind != .ENUM {
        return;
    }

    for members_of(type_value(expected)) {
        decl := it.decl;
        if !decl.const || decl.name.count == 0 {
            continue;
        }

        item: Completion_Item;
        item.label = tprint(".%", decl.name);
        item.filter_text = decl.name;
        item.kind = .ENUM_MEMBER;
        item.decl = decl;
        item.sort_text = tprint("%1%2", SORT_MEMBER, decl.name);
        array_add(*list.items, item);
    }
}

add_expected_lambdas :: (file: *Source_File, position: Position, prefix_range: Range, list: *Completion_List) {
    if !context.server.config.snippets || prefix_range.start != prefix_range.end {
        return;
    }

    type := list.expected;
    replaces := false;
    replaced_range: Range;
    after: Token.Kind;

    if !procedure_of_type(type) {
        open := token_before(file, position);
        close := open + 1;
        if open < 0 || token_end(*file.tokens[open]) != position || token_kind(file, close) != #char ")" || file.tokens[close].l0 != position.line {
            return;
        }

        type = lambda_type_at(file, open, position);
        if !type {
            return;
        }

        replaces = true;
        replaced_range = {token_start(*file.tokens[open]), token_end(*file.tokens[close])};
        after = token_kind(file, close + 1);
    }

    forms: [..]Lambda_Form;
    forms.allocator = temp;

    if after == {
        case #char "{";      array_add(*forms, {typed=true, returns=true});
        case .ARROW_RIGHT;   array_add(*forms, {typed=true});
        case .QUICK_LAMBDA;  array_add(*forms, {});
        case;                array_add(*forms, {typed=true, returns=true, body=true}, {body=true});
    }

    for form: forms {
        plain := lambda_text(type, form, false);

        item: Completion_Item;
        item.label = trim_right(plain);
        item.kind = .SNIPPET;
        item.value_type = type;
        item.sort_text = tprint("%1 %2", SORT_LOCAL, it_index);
        item.replaces = replaces;
        item.replaced_range = replaced_range;

        if context.server.client_snippets {
            item.insert_text = lambda_text(type, form, true);
            item.is_snippet = true;
        } else {
            item.insert_text = plain;
        }

        array_add(*list.items, item);
    }
}

Lambda_Form :: struct {
    typed: bool;
    returns: bool;
    body: bool;
}

lambda_text :: (type: *Ty, form: Lambda_Form, snippet: bool) -> string {
    escaped :: (text: string) -> string #expand {
        return ifx snippet then snippet_escaped(text) else text;
    }

    proc := procedure_of_type(type);
    file := file_of_node(proc);

    builder: String_Builder;
    builder.allocator = temp;
    append(*builder, "(");

    placeholders := 0;

    for signature_items(file, proc.arguments, type.env) {
        if it_index > 0 {
            append(*builder, ", ");
        }

        if it.name.count > 0 {
            append(*builder, ifx form.typed then escaped(it.text) else it.name);
            continue;
        }

        name := tprint("argument_%", it_index + 1);
        if snippet {
            placeholders += 1;
            print_to_builder(*builder, "${%:%}", placeholders, name);
        } else {
            append(*builder, name);
        }

        if form.typed {
            print_to_builder(*builder, ": %", escaped(it.text));
        }
    }

    append(*builder, ")");

    if form.returns {
        returns: String_Builder;
        returns.allocator = temp;
        append_returns(*returns, file, proc, type.env);
        append(*builder, escaped(builder_to_string(*returns,, temp)));
    }

    if form.body {
        if form.typed {
            append(*builder, ifx snippet then " {\n\t$0\n}" else " {}");
        } else {
            append(*builder, ifx snippet then " => $0" else " => ");
        }
    }

    return builder_to_string(*builder,, temp);
}

snippet_escaped :: (text: string) -> string {
    builder: String_Builder;
    builder.allocator = temp;

    for text {
        if it == #char "$" || it == #char "}" || it == #char "\\" {
            append(*builder, "\\");
        }

        append(*builder, it);
    }

    return builder_to_string(*builder,, temp);
}

Relevance :: enum u8 {
    VALUE;
    CALL;
    CONVERTIBLE;
    OTHER;
    TYPE;
}

rank_by_expected_type :: (list: *Completion_List) {
    expected_kind := expected_type_kind(list);

    for * list.items {
        relevance := Relevance.OTHER;

        if it.decl {
            relevance = declaration_relevance(it.decl, list);

            if it.named_argument {
                relevance = .VALUE;
            }
        } else if it.value_type {
            if expected_match(list, it.value_type) == {
                case .EXACT;      relevance = .VALUE;
                case .COMPATIBLE; relevance = .CONVERTIBLE;
            }
        } else if it.kind == .KEYWORD {
            fits := (expected_kind == .BOOL && (it.label == "true" || it.label == "false")) || ((expected_kind == .POINTER || expected_kind == .PROCEDURE) && it.label == "null");
            if fits {
                it.sort_text = tprint("0%1%2~%3", cast(int) Relevance.VALUE, SORT_LOCAL, it.label);
                continue;
            }
        }

        tier := ifx it.method_style then "1" else "0";
        it.sort_text = tprint("%1%2%3", tier, cast(int) relevance, it.sort_text);
    }
}

expected_type_kind :: (list: *Completion_List) -> Type_Kind {
    return ifx list.expected then list.expected.kind else .UNKNOWN;
}

expected_match :: (list: *Completion_List, actual: *Ty) -> Type_Match {
    if list.iterating {
        return ifx can_iterate(list.iterating, actual) then Type_Match.EXACT else .NONE;
    }

    return completion_type_match(list.expected, actual);
}

declaration_relevance :: (decl: *Declaration, list: *Completion_List) -> Relevance {
    kind := decl_kind(decl);
    expected_kind := expected_type_kind(list);

    if kind == .PROCEDURE || kind == .MACRO {
        proc := procedure_of_declaration(decl);
        if !proc {
            return .OTHER;
        }

        if expected_kind == .PROCEDURE {
            return .CONVERTIBLE;
        }

        if proc.returns.count == 0 {
            return .OTHER;
        }

        if expected_match(list, return_type_of(proc.returns, 0)) == {
            case .EXACT;      return .CALL;
            case .COMPATIBLE; return .CONVERTIBLE;
        }

        return .OTHER;
    }

    evaluated := type_of_declaration(decl);
    if evaluated.is_type {
        return ifx expected_kind == .TYPE then Relevance.VALUE else .TYPE;
    }

    if expected_match(list, evaluated.ty) == {
        case .EXACT;      return .VALUE;
        case .COMPATIBLE; return .CONVERTIBLE;
    }

    return .OTHER;
}

struct_literal_type_at :: (file: *Source_File, brace: int, position: Position) -> *Ty {
    is_struct :: (type: *Ty) -> bool {
        return literal_fields_struct(type) != null;
    }

    return literal_type_at(file, brace, position, is_struct);
}

literal_type_at :: (file: *Source_File, open: int, position: Position, wanted: (type: *Ty) -> bool) -> *Ty {
    open_kind := token_kind(file, open);
    array := is_bracket_kind(open_kind);
    dotted := open_kind == .BEGIN_STRUCT_LITERAL || open_kind == .BEGIN_ARRAY_LITERAL;
    start_position := token_start(*file.tokens[open]);

    // Type.{, Type.[
    if dotted && ends_chain(file, open - 1) && touches_next(file, open - 1) {
        node := parse_chain_ending_at(file, open - 1, position);
        evaluated := eval_expression(node);
        if !evaluated.is_type {
            return null;
        }

        type := ifx array then array_of(evaluated.ty, .VIEW) else evaluated.ty;
        return ifx wanted(type) then type else null;
    }

    value_type := ifx array then Literal.Value_Type.ARRAY else .STRUCT;
    literal := node_starting_at(file.all_nodes, start_position, .LITERAL);
    if literal && literal.(*Literal).value_type == value_type {
        evaluated := eval_expression(literal);
        if is_known(evaluated) && wanted(evaluated.ty) {
            return evaluated.ty;
        }
    }

    if !dotted && !starts_value(token_kind(file, open - 1)) {
        return null;
    }

    type := value_type_at(file, open, position);
    return ifx type && wanted(type) then type else null;
}

starts_value :: (kind: Token.Kind) -> bool {
    if kind == {
        case #char "="; #through;
        case #char "("; #through;
        case #char ","; #through;
        case #char "["; #through;
        case .BEGIN_ARRAY_LITERAL; #through;
        case .KEYWORD_RETURN;
            return true;
    }

    return false;
}

value_type_at :: (file: *Source_File, first: int, position: Position) -> *Ty {
    before := first - 1;
    before_kind := token_kind(file, before);

    if is_bracket_kind(before_kind) {
        is_array :: (type: *Ty) -> bool {
            return type.kind == .ARRAY;
        }

        outer := literal_type_at(file, before, position, is_array);
        return ifx outer then outer.elem else null;
    }

    if before_kind == #char "=" {
        member, is_designator := designator_value_type(file, before, position);
        if is_designator {
            return member;
        }
    }

    start := token_start(*file.tokens[first]);
    evaluated := expected_type_at(file, start, start);
    return ifx is_known(evaluated) then evaluated.ty else null;
}

lambda_type_at :: (file: *Source_File, open: int, position: Position) -> *Ty {
    if token_kind(file, open) != #char "(" || !starts_value(token_kind(file, open - 1)) {
        return null;
    }

    type := value_type_at(file, open, position);
    return ifx procedure_of_type(type) then type else null;
}

designator_value_type :: (file: *Source_File, equals: int, position: Position) -> type: *Ty, is_designator: bool {
    node, designator_start := parse_chain_ending_at(file, equals - 1, position);
    if designator_start >= equals {
        return null, false;
    }

    literal_type := designator_literal_type(file, designator_start, position);
    if !literal_type {
        return null, false;
    }

    if !node {
        return null, true;
    }

    member := eval_member_chain(value_of(literal_type), node);
    return ifx is_known(member) then member.ty else null, true;
}

designator_literal_type :: (file: *Source_File, first: int, position: Position) -> *Ty {
    brace := first - 1;

    if token_kind(file, brace) == #char "," {
        brace = enclosing_bracket(file, brace - 1);
    }

    if brace < 0 || !is_brace_token(*file.tokens[brace]) {
        return null;
    }

    return struct_literal_type_at(file, brace, position);
}

visible_declarations_at :: (file: *Source_File, position: Position) -> [..]Visible_Decl {
    visible: [..]Visible_Decl;
    visible.allocator = temp;
    collect_visible_declarations(scope_node_at_position(file, position), position, file, *visible);
    return visible;
}

named_value_item :: (decl: *Declaration) -> Completion_Item {
    item: Completion_Item;
    item.kind = .FIELD;
    item.decl = decl;

    if !context.server.config.auto_insert_assignment {
        item.insert_text = decl.name;
    } else if context.server.client_snippets {
        item.insert_text = tprint("% = $0", decl.name);
        item.is_snippet = true;
    } else {
        item.insert_text = tprint("% = ", decl.name);
    }

    return item;
}

complete_named_arguments :: (file: *Source_File, position: Position, list: *Completion_List) {
    site, ok := call_site_at(file, position);
    if !ok || !site.at_item_start {
        return;
    }

    added: Table(string, bool);
    added.allocator = temp;

    for callee: site.callees {
        for parameter: callee_parameters(callee) {
            if parameter.name.count == 0 || table_contains(*added, parameter.name) {
                continue;
            }

            table_add(*added, parameter.name, true);

            item := named_value_item(parameter);
            item.named_argument = true;

            if context.server.config.auto_insert_assignment {
                item.label = tprint("% = ", parameter.name);
            } else {
                item.label = parameter.name;
            }

            item.filter_text = parameter.name;
            item.sort_text = tprint("0~%", parameter.name);
            item.description = "named argument";
            if parameter.type_inst {
                item.label_detail = tprint(" %", written_type_text(parameter));
            }

            array_add(*list.items, item);
        }
    }
}

// Notes (@Something) used anywhere in parsed program
// @TODO: This is kinda useful but kinda weird... Dunno if I want to keep it here
complete_notes :: (list: *Completion_List) {
    seen: Table(string, int);
    seen.allocator = temp;

    for file: parsed_files(with_builtin=false) {
        for * token: file.tokens {
            if token.kind != .NOTE {
                continue;
            }

            name := token.string_value;
            if name.count == 0 {
                continue;
            }

            entry, added := find_or_add(*seen, name);
            if added {
                entry.* = 0;
            }

            entry.* += 1;
        }
    }

    for count, name: seen {
        item: Completion_Item;
        item.label = name;
        item.kind = .REFERENCE;
        item.label_detail = tprint(" (% uses)", count);
        item.sort_text = name;
        array_add(*list.items, item);
    }
}

complete_directives :: (list: *Completion_List) {
    for DIRECTIVES {
        item: Completion_Item;
        item.label = it.name;
        item.kind = .KEYWORD;
        item.documentation = it.doc;
        item.sort_text = it.name;

        if it.snippet.count > 0 && context.server.client_snippets {
            item.insert_text = it.snippet;
            item.is_snippet = true;
        }

        array_add(*list.items, item);
    }
}

// @TODO: We might need to clean this procedure... Its kinda messy
complete_path_in_string :: (file: *Source_File, position: Position, string_index: int, list: *Completion_List) {
    string_token := *file.tokens[string_index];
    if string_token.l0 != position.line {
        return; // Here string
    }

    line := line_text(file, position.line);
    quote := cast(int) string_token.c0;
    column := min(position.character, line.count);
    typed := slice(line, quote + 1, column - quote - 1);

    slash := find_index_from_right(typed, #char "/");
    name_start := quote + 1 + slash + 1;
    list.replace_range = {{position.line, name_start}, {position.line, column}};

    // #import ", #import,dir ", #import,file ", #load "
    directive := string_index - 1;
    option := "";
    if token_kind(file, directive) == .IDENTIFIER && token_kind(file, directive - 1) == #char "," {
        option = file.tokens[directive].string_value;
        directive -= 2;
    }

    directive_name := ifx token_kind(file, directive) == .DIRECTIVE then file.tokens[directive].string_value else "";
    is_import := directive_name == "import" && option == "";
    is_import_dir := directive_name == "import" && option == "dir";
    is_import_file := directive_name == "import" && option == "file";
    is_load := directive_name == "load" && option == "";

    if is_import {
        seen: Table(string, bool);
        seen.allocator = temp;

        for directory: module_dirs_of(program_of_file(file)) {
            visit :: (info: *File_Visit_Info, data: *Import_Visit_Data) {
                name := info.short_name;
                if begins_with(name, ".") {
                    return;
                }

                module_name: string;

                if info.is_directory {
                    if !file_exists(tprint("%/module.jai", info.full_name)) {
                        return;
                    }

                    module_name = name;
                } else {
                    if !ends_with(name, ".jai") {
                        return;
                    }

                    module_name = slice(name, 0, name.count - 4);
                }

                module_name = copy_string(module_name,, temp);
                if !add_to_seen(data.seen, module_name) {
                    return;
                }

                item: Completion_Item;
                item.label = module_name;
                item.kind = .MODULE;
                item.description = copy_string(data.dir,, temp);
                item.sort_text = item.label;
                array_add(*data.list.items, item);
            }

            data: Import_Visit_Data;
            data.list = list;
            data.seen = *seen;
            data.dir = directory;
            if directory_exists(directory) {
                visit_files(directory, false, *data, visit, visit_files=true, visit_directories=true);
            }
        }

        return;
    }

    if is_load || is_import_file || is_import_dir {
        base := path_directory(file.path);
        sub_directory := ifx slash >= 0 then slice(typed, 0, slash) else "";
        directory := ifx sub_directory.count > 0 then path_join_normalized(base, sub_directory) else base;

        visit :: (info: *File_Visit_Info, data: *Load_Visit_Data) {
            name := info.short_name;
            if begins_with(name, ".") {
                return;
            }

            if info.is_directory {
                item: Completion_Item;
                item.label = tprint("%/", name);
                item.kind = .FOLDER;
                item.sort_text = tprint("0%", name);
                item.command_retrigger = true;
                array_add(*data.list.items, item);
                return;
            }

            if data.dirs_only {
                return;
            }

            if !ends_with(name, ".jai") {
                return;
            }

            if normalize_path(info.full_name) == data.self {
                return;
            }

            item: Completion_Item;
            item.label = copy_string(name,, temp);
            item.kind = .FILE;
            item.sort_text = tprint("1%", name);
            array_add(*data.list.items, item);
        }

        data: Load_Visit_Data;
        data.list = list;
        data.dirs_only = is_import_dir;
        data.self = file.path;
        if directory_exists(directory) {
            visit_files(directory, false, *data, visit, visit_files=true, visit_directories=true);
        }
    }
}

Import_Visit_Data :: struct {
    list: *Completion_List;
    seen: *Table(string, bool);
    dir: string;
}

Load_Visit_Data :: struct {
    list: *Completion_List;
    dirs_only: bool;
    self: string;
}

Completion_Item_Members :: struct {
    label_details: LSP_Completion_Item_Label_Details;
    text_edit: LSP_Completion_Text_Edit;
    removed: [1]LSP_Text_Edit;
    replace_range: LSP_Range;
    data: LSP_Completion_Item_Data;
}

write_completion_list :: (request: *Request, file: *Source_File, list: *Completion_List) {
    replace_range := to_lsp_range(file, list.replace_range);

    trigger_suggest: LSP_Command;
    trigger_suggest.title = "Trigger suggest";
    trigger_suggest.command = "editor.action.triggerSuggest";

    trigger_parameter_hints: LSP_Command;
    trigger_parameter_hints.title = "Trigger parameter hints";
    trigger_parameter_hints.command = "editor.action.triggerParameterHints";

    items := NewArray(list.items.count, LSP_Completion_Item,, temp);
    members := NewArray(list.items.count, Completion_Item_Members,, temp);

    for list.items {
        item := *items[it_index];
        storage := *members[it_index];
        others := other_overloads(list, it);
        description := description_with_overloads(it.description, others);

        item.label = it.label;
        item.kind = it.kind;

        if context.server.client_label_details {
            if it.label_detail.count > 0 || description.count > 0 {
                storage.label_details.detail = it.label_detail;
                storage.label_details.description = description;
                item.labelDetails = *storage.label_details;
            }
        } else {
            // Clients without labelDetails get the same info in detail (@TODO: what are those clients??)
            item.detail = trim(tprint("% %", trim(it.label_detail), description));
        }

        if it.documentation.count > 0 {
            item.documentation = markup_content(it.documentation);
        }

        item.sortText = it.sort_text;
        item.filterText = it.filter_text;
        if it.deprecated {
            item.tags.allocator = temp;
            array_add(*item.tags, .DEPRECATED);
        }

        storage.text_edit.newText = ifx it.insert_text.count > 0 then it.insert_text else it.label;
        storage.text_edit.range = *replace_range;
        if it.replaces {
            storage.replace_range = to_lsp_range(file, it.replaced_range);
            storage.text_edit.range = *storage.replace_range;
        }

        item.textEdit = *storage.text_edit;

        if it.removes_before {
            storage.removed[0] = {range = to_lsp_range(file, it.removed_range), newText = ""};
            item.additionalTextEdits = storage.removed;
        }
        if it.is_snippet {
            item.insertTextFormat = .SNIPPET;
        }

        if it.command_retrigger && context.server.client_vscode_commands {
            item.command = ifx it.kind == .FOLDER then *trigger_suggest else *trigger_parameter_hints;
        }

        if it.decl {
            decl_file := file_of_node(it.decl);
            if decl_file {
                storage.data = {decl_file.path, it.decl.location.l0, it.decl.location.c0, it.decl.name, "", others};
                if it.env {
                    storage.data.signature = declaration_signature(it.decl, env=it.env);
                }
                item.data = *storage.data;
            }
        }
    }

    completion_list: LSP_Completion_List;
    completion_list.isIncomplete = list.incomplete;
    completion_list.items = items;

    lsp_respond(request.id, completion_list);
}

handle_completion_resolve :: (request: *Request) {
    ensure_analysis();

    item, ok := request_params(request, LSP_Completion_Item);
    if !ok {
        lsp_respond_null(request.id);
        return;
    }

    decl: *Declaration;

    if item.data {
        data := item.data;
        file := get_file(data.path);
        if file {
            for file.declarations {
                if it.name == data.name && it.location.l0 == data.line && it.location.c0 == data.column {
                    decl = it;
                    break;
                }
            }
        }
    }

    if decl {
        item.detail = ifx item.data.signature.count > 0 then item.data.signature else declaration_signature(decl);
        item.documentation = null;

        documentation := doc_and_location(decl, declaration_doc_comment(decl));
        if item.data.overloads > 0 {
            overloads := tprint("*%*", other_overloads_text(item.data.overloads));
            documentation = ifx documentation.count > 0 then tprint("%\n\n%", overloads, documentation) else overloads;
        }

        if documentation.count > 0 {
            item.documentation = markup_content(documentation);
        }
    }

    lsp_respond(request.id, item);
}
