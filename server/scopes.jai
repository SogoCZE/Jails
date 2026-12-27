Scope_Value_Kind :: enum u8 {
    NULL;
    LEXICAL;
    RETURNS;
    MADE;
    FOR_ITERATORS;
    FOR_BODY;
    PARAMETER;
}

Scope_Value :: struct {
    kind: Scope_Value_Kind;
    node: *Node;
    file: *Source_File;
    position: Position;
    parent: *Scope_Value;
    binder: *Procedure;
    env: *Poly_Env;
}

MAX_SCOPE_DEPTH :: 16;

new_scope_value :: (kind: Scope_Value_Kind, node: *Node) -> *Scope_Value {
    scope := New(Scope_Value,, result_allocator());
    scope.kind = kind;
    scope.node = node;
    return scope;
}

lexical_scope :: (node: *Node, position: Position, file: *Source_File) -> *Scope_Value {
    scope := new_scope_value(.LEXICAL, node);
    scope.position = position;
    scope.file = file;
    return scope;
}

scope_at :: (node: *Node) -> *Scope_Value {
    return lexical_scope(node, node_range(node).start, file_of_node(node));
}

scope_around :: (node: *Node) -> *Scope_Value {
    return lexical_scope(node.parent, node_range(node).start, file_of_node(node));
}

scope_eval :: (scope: *Scope_Value) -> Eval {
    return {ty=ty_scope, scope=scope};
}

same_scope :: (left: *Scope_Value, right: *Scope_Value) -> bool {
    return left && right && left.kind == right.kind && left.node == right.node;
}

eval_get_scope :: (directive: *Directive_Get_Scope, env: *Poly_Env) -> Eval {
    file := file_of_node(directive);
    argument := directive.argument;
    scope: *Scope_Value;

    if directive.scope_kind == {
        case .CURRENT;
            scope = scope_at(directive);
            scope.env = env;

        case .CALLER;
            scope = caller_scope(directive, env);

        case .MAKE;
            scope = new_scope_value(.MADE, directive);
            scope.parent = eval_expression(argument, env).scope;
            scope.binder = enclosing_procedure(directive);
            scope.env = env;

        case .PARENT;
            if argument {
                scope = parent_scope(eval_expression(argument, env));
            } else {
                scope = lexical_parent_scope(directive, file);
            }

        case .IDENT;
            scope = identifier_scope(directive);

        case .ARGUMENTS; #through;
        case .CONSTANTS;
            target := scope_target(argument, env);
            if target {
                scope = scope_at(target);
            }

        case .RETURNS;
            target := scope_target(argument, env);
            if target && target.kind == .PROCEDURE {
                scope = new_scope_value(.RETURNS, target);
                scope.parent = scope_at(target);
            }

        case .BODY;
            evaluated := eval_expression(argument, env);
            content: *Node;

            if evaluated.ty && evaluated.ty.kind == .CODE {
                content = code_content(evaluated.constant);
            } else {
                proc := procedure_of_type(evaluated.ty);
                content = ifx proc then proc.body else null;
            }

            if content {
                scope = lexical_scope(content, node_range(content).end, file_of_node(content));
            }
    }

    return scope_eval(scope);
}

scope_target :: (argument: *Node, env: *Poly_Env) -> *Node {
    evaluated := eval_expression(argument, env);
    proc := procedure_of_type(evaluated.ty);
    if proc {
        return proc;
    }

    return ifx is_struct_or_union(evaluated.ty) then evaluated.ty.node else null;
}

caller_scope :: (directive: *Directive_Get_Scope, env: *Poly_Env) -> *Scope_Value {
    decl := parent_declaration(directive);
    if !decl || !is_parameter(decl) {
        return null;
    }

    return parameter_scope(decl, env);
}

parameter_scope :: (decl: *Declaration, env: *Poly_Env) -> *Scope_Value {
    binding := find_binding(env, decl.name);
    if binding && binding.scope {
        return binding.scope;
    }

    return new_scope_value(.PARAMETER, decl);
}

scope_owner :: (node: *Node, file: *Source_File) -> *Node {
    current := node;

    while current && file {
        if get_scope(file, current) {
            return current;
        }

        current = current.parent;
    }

    return null;
}

lexical_parent_scope :: (node: *Node, file: *Source_File) -> *Scope_Value {
    owner := scope_owner(node, file);
    if !owner {
        return new_scope_value(.NULL, null);
    }

    return scope_around(owner);
}

parent_scope :: (evaluated: Eval) -> *Scope_Value {
    if evaluated.ty && evaluated.ty.kind == .CODE {
        return code_parent_scope(evaluated.constant);
    }

    scope := evaluated.scope;
    if !scope {
        return null;
    }

    if scope.kind == {
        case .LEXICAL;   return lexical_parent_scope(scope.node, scope.file);
        case .PARAMETER; return null;
    }

    return scope.parent;
}

code_parent_scope :: (code: *Node) -> *Scope_Value {
    if !code {
        return null;
    }

    return scope_around(code);
}

code_content :: (code: *Node) -> *Node {
    if code && code.kind == .DIRECTIVE_CODE {
        return code.(*Directive_Code).expression;
    }

    return code;
}

identifier_scope :: (directive: *Directive_Get_Scope) -> *Scope_Value {
    argument := directive.argument;
    if !argument || argument.kind != .IDENTIFIER {
        return null;
    }

    decls := lookup_identifier(cast(*Identifier) argument);
    if decls.count == 0 {
        return null;
    }

    decl := decls[0];
    file := file_of_node(decl);
    owner := scope_owner(decl.parent, file);
    if !owner {
        return lexical_scope(null, {}, file);
    }

    position := ifx is_ancestor(owner, directive) then node_range(directive).start else node_range(owner).end;
    return lexical_scope(owner, position, file);
}

scope_declarations_named :: (scope: *Scope_Value, name: string, result: *Member_Lookup, depth := 0) {
    if !scope || depth > MAX_SCOPE_DEPTH {
        return;
    }

    if scope.kind == {
        case .NULL;
            return;

        case .LEXICAL;
            for lookup_name(name, scope.node, scope.position, scope.file) {
                array_add_if_unique(*result.decls, it);
                result.env = lexical_env(scope, it);
            }

        case .PARAMETER;
            for passed_scopes(scope) {
                scope_declarations_named(it, name, result, depth + 1);
            }

        case;
            if !add_own_declarations(scope, name, result) {
                scope_declarations_named(scope.parent, name, result, depth + 1);
            }
    }
}

add_own_declarations :: (scope: *Scope_Value, name: string, result: *Member_Lookup) -> bool {
    count := result.decls.count;

    if scope.kind == .RETURNS {
        for scope.node.(*Procedure).returns {
            decl := ifx it then unwrap_declaration(it.expression) else null;
            if decl && (name.count == 0 || decl.name == name) {
                array_add_if_unique(*result.decls, decl);
            }
        }

        return result.decls.count > count;
    }

    for scope_members(scope) {
        if name.count == 0 || it.decl.name == name {
            array_add_if_unique(*result.decls, it.decl);
            result.env = it.env;
        }
    }

    return result.decls.count > count;
}

scope_members :: (scope: *Scope_Value, before: *Directive_Insert = null) -> [..]Member {
    result: [..]Member;
    result.allocator = temp;

    if !scope.binder {
        return result;
    }

    for ident: scope_bound_identifiers(scope) {
        for resolve_identifier_declarations(ident) {
            array_add(*result, {it, scope.env});
        }
    }

    ordered := before && enclosing_procedure(before) == scope.binder;

    for env: scope_expansions(scope) {
        for inserted_blocks(scope.binder, env) {
            if !same_scope(it.scope, scope) || (ordered && !(node_range(it.insert).start < node_range(before).start)) {
                continue;
            }

            for block_declarations(it.block) {
                add_member_once(*result, it, ifx is_ancestor(scope.binder, it) then scope.env else null);
            }
        }
    }

    return result;
}

add_member_once :: (members: *[..]Member, decl: *Declaration, env: *Poly_Env) {
    for members.* {
        if it.decl == decl {
            return;
        }
    }

    array_add(members, {decl, env});
}

scope_expansions :: (scope: *Scope_Value) -> [..]*Poly_Env {
    result: [..]*Poly_Env;
    result.allocator = temp;

    if !scope.env {
        for call: macro_call_sites(scope.binder) {
            _, call_env := called_macro(call);
            array_add(*result, expansion_env(scope.binder, call, call_env));
        }
    }

    if result.count == 0 {
        array_add(*result, scope.env);
    }

    return result;
}

block_declarations :: (block: *Node) -> []*Declaration {
    scope := get_scope(file_of_node(block), block);
    return ifx scope then cast([]*Declaration) scope.decls else [];
}

scope_bound_identifiers :: (scope: *Scope_Value) -> [..]*Identifier {
    result: [..]*Identifier;
    result.allocator = temp;

    if !scope.binder || !scope.binder.body {
        return result;
    }

    for bind: nodes_of_kind(scope.binder.body, *Directive_Bind_Scope, .DIRECTIVE_BIND_SCOPE) {
        if !same_scope(eval_expression(bind.scope, scope.env).scope, scope) {
            continue;
        }

        for bind.idents {
            if it && it.kind == .IDENTIFIER {
                array_add(*result, cast(*Identifier) it);
            }
        }
    }

    return result;
}

collect_scope_members :: (scope: *Scope_Value, out: *[..]Member, depth := 0) {
    if !scope || depth > MAX_SCOPE_DEPTH {
        return;
    }

    if scope.kind == {
        case .NULL;
            return;

        case .LEXICAL;
            visible: [..]Visible_Decl;
            visible.allocator = temp;
            collect_visible_declarations(scope.node, scope.position, scope.file, *visible, include_globals=false, scope_depth=depth + 1);

            for visible {
                add_member_once(out, it.decl, null);
            }

        case .PARAMETER;
            for passed_scopes(scope) {
                collect_scope_members(it, out, depth + 1);
            }

        case;
            collect_own_scope_members(scope, out, depth);
            collect_scope_members(scope.parent, out, depth + 1);
    }
}

lexical_env :: (scope: *Scope_Value, decl: *Declaration) -> *Poly_Env {
    owner := ifx scope.env then enclosing_procedure(scope.node) else null;
    return ifx owner && is_ancestor(owner, decl) then scope.env else null;
}

collect_own_scope_members :: (scope: *Scope_Value, out: *[..]Member, depth := 0) {
    if !scope || depth > MAX_SCOPE_DEPTH {
        return;
    }

    if scope.kind == {
        case .NULL;
            return;

        case .LEXICAL;
            walk: Scope_Walk;
            walk.file = scope.file;
            walk.position = scope.position;
            walk.node = scope_owner(scope.node, scope.file);

            block := ifx walk.node then get_scope(scope.file, walk.node) else null;
            if !block {
                return;
            }

            for block.decls {
                if decl_visible(*walk, it) {
                    add_member_once(out, it, scope.env);
                }
            }

            for using_node: block.usings {
                if using_visible(*walk, using_node) {
                    for all_members_from_using(using_node) {
                        add_member_once(out, it.decl, it.env);
                    }
                }
            }

        case .PARAMETER;
            for passed_scopes(scope) {
                collect_own_scope_members(it, out, depth + 1);
            }

        case;
            own: Member_Lookup;
            own.decls.allocator = temp;
            add_own_declarations(scope, "", *own);

            for own.decls {
                add_member_once(out, it, own.env);
            }
    }
}

used_scope_members :: (the_using: *Using, scope: *Scope_Value) -> []Member {
    cacheable := is_cacheable_node(the_using);
    if cacheable {
        found, cached := find_guarded(*context.server.used_scope_cache, *context.server.provisional.used_scopes, the_using);
        if found {
            return cached;
        }
    }

    entry, ok := enter_guarded(*context.server.scope_in_progress, cast(*Node) the_using, cacheable);
    if !ok {
        return [];
    }

    members: [..]Member;
    members.allocator = result_allocator();
    collect_own_scope_members(scope, *members);

    leave_guarded(*context.server.scope_in_progress, cast(*Node) the_using, entry);

    if cacheable {
        store_guarded(*context.server.used_scope_cache, *context.server.provisional.used_scopes, the_using, cast([]Member) members, entry.truncations_before, true);
    }

    return members;
}

macro_call_sites :: (proc: *Procedure) -> []*Procedure_Call {
    decl := parent_declaration(proc);
    if !decl {
        return [];
    }

    found, cached := find_guarded(*context.server.macro_call_sites_cache, *context.server.provisional.call_sites, proc);
    if found {
        return cached;
    }

    entry, ok := enter_guarded(*context.server.scope_in_progress, cast(*Node) proc, false);
    if !ok {
        return [];
    }

    calls: [..]*Procedure_Call;
    calls.allocator = analysis_allocator();

    for references_in(decl, files_that_can_name(decl), false) {
        if it.ident && is_callee(it.ident) {
            array_add(*calls, cast(*Procedure_Call) it.ident.parent);
        }
    }

    leave_guarded(*context.server.scope_in_progress, cast(*Node) proc, entry);
    store_guarded(*context.server.macro_call_sites_cache, *context.server.provisional.call_sites, proc, cast([]*Procedure_Call) calls, entry.truncations_before, true);

    return calls;
}

passed_scopes :: (scope: *Scope_Value) -> [..]*Scope_Value {
    result: [..]*Scope_Value;
    result.allocator = temp;

    param := cast(*Declaration) scope.node;
    proc := enclosing_procedure(param);

    for call: macro_call_sites(proc) {
        array_add(*result, passed_scope(call, proc, param));
    }

    return result;
}

passed_scope :: (call: *Procedure_Call, proc: *Procedure, param: *Declaration, outer: *Poly_Env = null) -> *Scope_Value {
    for match_arguments(proc, call) {
        if it.param == param {
            return eval_expression(it.arg, outer).scope;
        }
    }

    default := param.expression;
    if default && default.kind == .DIRECTIVE_GET_SCOPE && default.(*Directive_Get_Scope).scope_kind == .CALLER {
        return scope_at(call);
    }

    return eval_expression(default).scope;
}

expansion_env :: (proc: *Procedure, call: *Procedure_Call, call_env: *Poly_Env, outer: *Poly_Env = null) -> *Poly_Env {
    env := New(Poly_Env,, result_allocator());
    env.parent = call_env;

    params := procedure_parameters(proc);
    matches := match_parameters(params, call.arguments);

    for param: params {
        type := type_of_declaration(param).ty;
        if !type || (type.kind != .SCOPE && type.kind != .CODE) {
            continue;
        }

        if type.kind == .SCOPE {
            bind(env, param.name, scope_eval(passed_scope(call, proc, param, outer)));
            continue;
        }

        value := value_of(ty_code);

        for matches {
            if it.param == param {
                value.constant = eval_expression(it.arg, outer).constant;
            }
        }

        bind(env, param.name, value);
    }

    return env;
}

FOR_EXPANSION_BODY :: 1;
FOR_EXPANSION_ITERATORS :: 3;
FOR_EXPANSION_BODY_SCOPE :: 4;

for_expansion_env :: (_for: *For, expansion: For_Expansion) -> *Poly_Env, iterators: *Scope_Value {
    env := New(Poly_Env,, result_allocator());
    env.parent = expansion.env;

    params := procedure_parameters(expansion.proc);
    if params.count > FOR_EXPANSION_BODY {
        body := value_of(ty_code);
        body.constant = _for.body;
        bind(env, params[FOR_EXPANSION_BODY].name, body);
    }

    if params.count <= FOR_EXPANSION_BODY_SCOPE {
        return env, null;
    }

    iterators := new_scope_value(.FOR_ITERATORS, _for);
    iterators.parent = scope_around(_for);
    iterators.binder = expansion.proc;
    iterators.env = env;

    body_scope := new_scope_value(.FOR_BODY, _for);
    body_scope.parent = iterators;

    bind(env, params[FOR_EXPANSION_ITERATORS].name, scope_eval(iterators));
    bind(env, params[FOR_EXPANSION_BODY_SCOPE].name, scope_eval(body_scope));

    return env, iterators;
}

Code_Insertion :: struct {
    names: []Member;
    elsewhere: []*Scope_Value;
    hidden: bool;
}

Insert_Site :: struct {
    insert: *Directive_Insert;
    scope: *Scope_Value;
}

Inserted_Block :: struct {
    insert: *Directive_Insert;
    scope: *Scope_Value;
    block: *Node;
}

inserted_code :: (node: *Node, child: *Node) -> *Node {
    if node.kind == .DIRECTIVE_CODE {
        return node;
    }

    if node.kind == .FOR && child && node.(*For).body == child {
        return child;
    }

    return null;
}

insert_scope :: (insert: *Directive_Insert, env: *Poly_Env) -> *Scope_Value {
    if insert.scope {
        return eval_expression(insert.scope, env).scope;
    }

    return scope_at(insert);
}

passed_code :: (node: *Node, env: *Poly_Env) -> *Node {
    if !node {
        return null;
    }

    if node.kind == .DIRECTIVE_CODE {
        return node;
    }

    if node.kind != .IDENTIFIER {
        return null;
    }

    binding := find_binding(env, node.(*Identifier).name);
    return ifx binding && binding.ty && binding.ty.kind == .CODE then binding.constant else null;
}

// #insert,scope() of a macro body
scoped_inserts :: (body: *Node, limit := -1) -> [..]*Directive_Insert {
    unused: int;
    return find_nodes(body, *Directive_Insert, *unused, (node: *Node, unused: *int) -> bool {
        return node.kind == .DIRECTIVE_INSERT && node.(*Directive_Insert).scoped;
    }, limit);
}

inserted_blocks :: (macro: *Procedure, env: *Poly_Env) -> [..]Inserted_Block {
    result: [..]Inserted_Block;
    result.allocator = temp;

    if !macro.body {
        return result;
    }

    for insert: scoped_inserts(macro.body) {
        block := code_content(passed_code(insert.expression, env));
        if !block || block.kind != .BLOCK {
            continue;
        }

        scope := insert_scope(insert, env);
        if scope {
            array_add(*result, {insert, scope, block});
        }
    }

    return result;
}

code_insertions :: (code: *Node) -> Code_Insertion {
    found, cached := find_guarded(*context.server.code_insertions_cache, *context.server.provisional.insertions, code);
    if found {
        return cached;
    }

    entry, ok := enter_guarded(*context.server.scope_in_progress, code, true);
    if !ok {
        return {};
    }

    sites: [..]Insert_Site;
    sites.allocator = temp;
    expanding: [..]*Procedure;
    expanding.allocator = temp;
    plain := false;
    is_loop_body := code.kind != .DIRECTIVE_CODE;

    if is_loop_body {
        _for := cast(*For) code.parent;
        expansion := for_expansion_of(_for);
        if expansion.proc {
            env := for_expansion_env(_for, expansion);
            add_macro_insertions(expansion.proc, env, code, *sites, *plain, *expanding);
        }
    } else {
        parent := code.parent;
        if parent && parent.kind == .DIRECTIVE_INSERT {
            insert := cast(*Directive_Insert) parent;
            scope := ifx insert.scoped then insert_scope(insert, null) else null;
            if scope_chain_known(scope, true) {
                array_add(*sites, {insert, scope});
            } else {
                plain = true;
            }
        } else if parent && parent.kind == .DECLARATION && parent.(*Declaration).expression == code {
            for find_references(cast(*Declaration) parent, false, file_of_node(code)) {
                if it.ident {
                    add_argument_insertions(it.ident, code, *sites, *plain, *expanding);
                }
            }
        } else {
            add_argument_insertions(code, code, *sites, *plain, *expanding);
        }
    }

    names: [..]Member;
    names.allocator = analysis_allocator();
    elsewhere: [..]*Scope_Value;
    elsewhere.allocator = analysis_allocator();
    around := false;
    own_block := code_content(code);

    for site: sites {
        first := names.count;
        current := site.scope;

        for 1..MAX_SCOPE_DEPTH {
            if !current || current.kind == .NULL {
                break;
            }

            if current.kind == .LEXICAL || current.kind == .PARAMETER {
                if current.node && current.kind == .LEXICAL && is_ancestor(current.node, code) {
                    around = true;
                } else {
                    array_add(*elsewhere, current);
                }

                break;
            }

            nearer := names.count;

            for member: scope_members(current, site.insert) {
                decl := member.decl;

                if (is_loop_body && (decl.name == "it" || decl.name == "it_index")) || decl.parent == own_block {
                    continue;
                }

                shadowed := false;

                for index: first..nearer-1 {
                    if names[index].decl.name == decl.name {
                        shadowed = true;
                    }
                }

                if !shadowed {
                    array_add(*names, member);
                }
            }

            current = current.parent;
        }
    }

    result: Code_Insertion;
    result.names = names;
    result.elsewhere = elsewhere;
    result.hidden = sites.count > 0 && !plain && !around;

    leave_guarded(*context.server.scope_in_progress, code, entry);
    store_guarded(*context.server.code_insertions_cache, *context.server.provisional.insertions, code, result, entry.truncations_before, true);

    return result;
}

add_argument_insertions :: (argument: *Node, code: *Node, sites: *[..]Insert_Site, plain: *bool, expanding: *[..]*Procedure, outer: *Poly_Env = null) {
    call := call_of_argument(argument);
    proc, call_env := called_macro(call);
    if !proc {
        plain.* = true;
        return;
    }

    env := expansion_env(proc, call, call_env, outer);
    add_macro_insertions(proc, env, code, sites, plain, expanding);
}

called_macro :: (call: *Procedure_Call) -> *Procedure, env: *Poly_Env {
    if !call {
        return null, null;
    }

    base: Eval;
    if call.procedure && call.procedure.kind == .IDENTIFIER {
        _, base = member_base_of(call.procedure);
    }

    resolution := resolve_call(call, base);
    proc := resolution.best_proc;
    if !proc || !(proc.flags & .MACRO) {
        return null, null;
    }

    return proc, resolution.env;
}

call_of_argument :: (argument: *Node) -> *Procedure_Call {
    parent := argument.parent;

    if parent && parent.kind == .BINARY_OPERATION && parent.(*Binary_Operation).operation == .ASSIGN && parent.(*Binary_Operation).right == argument {
        argument = parent;
        parent = parent.parent;
    }

    if !parent || parent.kind != .PROCEDURE_CALL || !array_find(parent.(*Procedure_Call).arguments, argument) {
        return null;
    }

    return cast(*Procedure_Call) parent;
}

add_macro_insertions :: (proc: *Procedure, env: *Poly_Env, code: *Node, sites: *[..]Insert_Site, plain: *bool, expanding: *[..]*Procedure) {
    if !proc.body {
        plain.* = true;
        return;
    }

    if array_find(expanding.*, proc) {
        return;
    }

    array_add(expanding, proc);
    defer pop(expanding);

    nodes := find_nodes(proc.body, *Node, env, (node: *Node, env: *Poly_Env) -> bool {
        return node.kind == .DIRECTIVE_INSERT || node.kind == .PROCEDURE_CALL;
    });

    used := false;

    for node: nodes {
        if node.kind == .DIRECTIVE_INSERT {
            insert := cast(*Directive_Insert) node;
            if passed_code(insert.expression, env) != code {
                continue;
            }

            used = true;

            if !insert.scoped {
                plain.* = true;
                continue;
            }

            scope := insert_scope(insert, env);
            if scope_chain_known(scope) {
                array_add(sites, {insert, scope});
            } else {
                plain.* = true;
            }

            continue;
        }

        call := cast(*Procedure_Call) node;

        for call.arguments {
            _, value := named_argument(it);
            if value && value.kind == .IDENTIFIER && passed_code(value, env) == code {
                used = true;
                add_argument_insertions(value, code, sites, plain, expanding, env);
            }
        }
    }

    if !used {
        plain.* = true;
    }
}

scope_chain_known :: (scope: *Scope_Value, parameters_known := false) -> bool {
    current := scope;

    for 1..MAX_SCOPE_DEPTH {
        if !current {
            return false;
        }

        if current.kind == .PARAMETER {
            return parameters_known && macro_call_sites(enclosing_procedure(current.node)).count > 0;
        }

        if current.kind == .NULL || current.kind == .LEXICAL {
            return true;
        }

        current = current.parent;
    }

    return false;
}

add_inserted_declarations :: (code: *Node, name: string, result: *[..]*Declaration) -> hidden: bool {
    insertion := code_insertions(code);

    for insertion.names {
        if it.decl.name == name {
            array_add_if_unique(result, it.decl);
        }
    }

    if result.count > 0 {
        return false;
    }

    for insertion.elsewhere {
        elsewhere: Member_Lookup;
        elsewhere.decls.allocator = temp;
        scope_declarations_named(it, name, *elsewhere);

        for elsewhere.decls {
            array_add_if_unique(result, it);
        }
    }

    return insertion.hidden;
}

bound_declaration_env :: (ident: *Identifier, decl: *Declaration) -> *Poly_Env {
    macro := enclosing_procedure(decl);
    if !macro || !(macro.flags & .MACRO) || is_ancestor(macro, ident) {
        return null;
    }

    walk := scope_walk(ident, file_of_node(ident), node_range(ident).start);

    while next_scope(*walk) {
        code := inserted_code(walk.node, walk.child);

        if code {
            for code_insertions(code).names {
                if it.decl == decl {
                    return env_with_bindings(it.env);
                }
            }
        }

        if !walk.scope {
            continue;
        }

        for using_node: walk.scope.usings {
            if !using_visible(*walk, using_node) {
                continue;
            }

            for all_members_from_using(using_node) {
                if it.decl == decl {
                    return env_with_bindings(it.env);
                }
            }
        }
    }

    return null;
}

env_with_bindings :: (env: *Poly_Env) -> *Poly_Env {
    current := env;

    while current {
        if current.bindings.count > 0 {
            return env;
        }

        current = current.parent;
    }

    return null;
}

caller_declarations :: (call: *Procedure_Call, macro: *Procedure) -> []*Declaration {
    found, cached := find_guarded(*context.server.caller_declarations_cache, *context.server.provisional.caller_declarations, call);
    if found {
        return cached;
    }

    entry, ok := enter_guarded(*context.server.scope_in_progress, cast(*Node) call, false);
    if !ok {
        return [];
    }

    decls: [..]*Declaration;
    decls.allocator = analysis_allocator();
    array_add(*decls, ..find_backticked_declarations(macro.body, ""));

    if scoped_inserts(macro.body, limit=1).count > 0 {
        file := file_of_node(call);
        target := scope_owner(call, file);
        _, call_env := called_macro(call);
        env := expansion_env(macro, call, call_env);

        for inserted_blocks(macro, env) {
            scope := it.scope;
            if scope.kind == .LEXICAL && scope.file == file && scope_owner(scope.node, file) == target {
                array_add(*decls, ..block_declarations(it.block));
            }
        }
    }

    leave_guarded(*context.server.scope_in_progress, cast(*Node) call, entry);
    store_guarded(*context.server.caller_declarations_cache, *context.server.provisional.caller_declarations, call, cast([]*Declaration) decls, entry.truncations_before, true);

    return decls;
}

constant_return :: (proc: *Procedure) -> *Return {
    if !(proc.flags & .MACRO) || !proc.body || proc.returns.count != 1 {
        return null;
    }

    _return := find_node(proc.body, *Return, proc, (node: *Node, proc: *Procedure) -> bool {
        return node.kind == .RETURN && node.(*Return).macro_constant && enclosing_procedure(node) == proc;
    });

    return ifx _return && _return.returns.count == 1 then _return else null;
}

macro_constant_value :: (proc: *Procedure, call: *Procedure_Call, call_env: *Poly_Env, outer: *Poly_Env) -> Eval, found: bool {
    _return := constant_return(proc);
    if !_return {
        return {}, false;
    }

    env := expansion_env(proc, call, call_env, outer);

    entry, ok := enter_guarded(*context.server.scope_in_progress, cast(*Node) _return, false);
    if !ok {
        return {}, false;
    }

    value := eval_expression(_return.returns[0], env);
    leave_guarded(*context.server.scope_in_progress, cast(*Node) _return, entry);

    if !is_known(value) {
        return {}, false;
    }

    scope := value.scope;
    if scope && scope.kind == .LEXICAL && is_ancestor(proc, scope.node) {
        returned := New(Scope_Value,, result_allocator());
        returned.* = scope.*;
        returned.position = node_range(_return).start;
        value.scope = returned;
    }

    if !value.is_type && !value.scope && !value.constant {
        value.constant = _return.returns[0];
    }

    value.decl = null;
    return value, true;
}

returned_procedure :: (_return: *Return) -> *Procedure {
    proc := enclosing_procedure(_return);
    if !_return.invoker && !_return.backticked {
        return proc;
    }

    visited: [..]*Procedure;
    visited.allocator = temp;

    return invoker_of(proc, *visited);
}

invoker_of :: (proc: *Procedure, visited: *[..]*Procedure) -> *Procedure {
    if !proc || !(proc.flags & .MACRO) {
        return proc;
    }

    if array_find(visited.*, proc) {
        return null;
    }

    array_add(visited, proc);

    for call: macro_call_sites(proc) {
        invoker := invoker_of(enclosing_procedure(call), visited);
        if invoker {
            return invoker;
        }
    }

    return null;
}

is_bound_by_macro :: (decl: *Declaration) -> bool {
    macro := enclosing_procedure(decl);
    if !macro || !(macro.flags & .MACRO) || !macro.body || enclosing_procedure(macro.parent) {
        return false;
    }

    if decl.backticked {
        return true;
    }

    code := ifx decl.parent then decl.parent.parent else null;
    if code && code.kind == .DIRECTIVE_CODE && code.parent && code.parent.kind == .DIRECTIVE_INSERT && code.parent.(*Directive_Insert).scoped {
        return true;
    }

    for bind: nodes_of_kind(macro.body, *Directive_Bind_Scope, .DIRECTIVE_BIND_SCOPE) {
        for bind.idents {
            if is_identifier_named(it, decl.name) && array_find(resolve_identifier_declarations(cast(*Identifier) it), decl) {
                return true;
            }
        }
    }

    _return := constant_return(macro);
    if !_return {
        return false;
    }

    scope := eval_expression(_return.returns[0]).scope;
    if !scope || scope.kind != .LEXICAL {
        return false;
    }

    return scope_owner(scope.node, scope.file) == scope_owner(decl.parent, scope.file);
}

is_seen_through_scope :: (decl: *Declaration) -> bool {
    proc := enclosing_procedure(decl);

    while proc && enclosing_procedure(proc.parent) {
        proc = enclosing_procedure(proc.parent);
    }

    if !proc || !proc.body {
        return false;
    }

    for call: nodes_of_kind(proc.body, *Procedure_Call, .PROCEDURE_CALL) {
        macro := called_macro(call);
        if !macro {
            continue;
        }

        for procedure_parameters(macro) {
            type := type_of_declaration(it).ty;
            if type && type.kind == .SCOPE {
                return true;
            }
        }
    }

    return false;
}
