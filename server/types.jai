Type_Kind :: enum u8 {
    UNKNOWN;
    VOID;
    BOOL;
    INTEGER;
    FLOAT;
    STRING;
    TYPE;
    ANY;
    CODE;
    SCOPE;
    NULL;
    POINTER;
    ARRAY;
    STRUCT;
    UNION;
    ENUM;
    PROCEDURE;
    MODULE;
    POLYMORPHIC;
    CONTEXT;
    LIBRARY;
}

Array_Kind :: enum u8 {
    VIEW;
    DYNAMIC;
    FIXED;
}

Ty :: struct {
    kind: Type_Kind;
    name: string;
    elem: *Ty;
    array_kind: Array_Kind;
    dimension: string;
    dimension_node: *Node;
    node: *Node;
    decl: *Declaration;
    module: *Module;
    env: *Poly_Env;
    signed: bool;
    size: int;
    distinct: *Directive_Type;
}

Poly_Binding :: struct {
    name: string;
    value: Eval;
}

Poly_Env :: struct {
    bindings: [..]Poly_Binding;
    parent: *Poly_Env;
}

Eval :: struct {
    ty: *Ty;
    is_type: bool;
    untyped: bool;
    decl: *Declaration;
    constant: *Node;
    scope: *Scope_Value;
}

Member :: struct {
    decl: *Declaration;
    env: *Poly_Env;
}

Member_Lookup :: struct {
    decls: [..]*Declaration;
    env: *Poly_Env;
}

// Primitive types (on heap, live forever)
ty_unknown: *Ty;
ty_void: *Ty;
ty_bool: *Ty;
ty_s64: *Ty;
ty_u8: *Ty;
ty_float32: *Ty;
ty_float64: *Ty;
ty_string: *Ty;
ty_type: *Ty;
ty_any: *Ty;
ty_code: *Ty;
ty_scope: *Ty;
ty_null: *Ty;
ty_context: *Ty;

primitive_types: Table(string, *Ty);

init_primitive_types :: () {
    make :: (kind: Type_Kind, name: string, size := 0, signed := false) -> *Ty {
        type := New(Ty);
        type.kind = kind;
        type.name = name;
        type.size = size;
        type.signed = signed;
        table_add(*primitive_types, name, type);
        return type;
    }

    ty_unknown = New(Ty);
    ty_unknown.kind = .UNKNOWN;
    ty_unknown.name = "?";

    ty_void = make(.VOID, "void");
    ty_bool = make(.BOOL, "bool", 1);
    make(.INTEGER, "s8", 1, true);
    make(.INTEGER, "s16", 2, true);
    make(.INTEGER, "s32", 4, true);
    ty_s64 = make(.INTEGER, "s64", 8, true);
    ty_u8 = make(.INTEGER, "u8", 1);
    make(.INTEGER, "u16", 2);
    make(.INTEGER, "u32", 4);
    make(.INTEGER, "u64", 8);
    make(.INTEGER, "int", 8, true);
    make(.FLOAT, "float", 4);
    ty_float32 = make(.FLOAT, "float32", 4);
    ty_float64 = make(.FLOAT, "float64", 8);
    ty_string = make(.STRING, "string", 16);
    ty_type = make(.TYPE, "Type", 8);
    ty_any = make(.ANY, "Any", 16);
    ty_code = make(.CODE, "Code", 8);
    ty_scope = make(.SCOPE, "Scope", 8);
    ty_null = make(.NULL, "null", 8);

    ty_context = New(Ty);
    ty_context.kind = .CONTEXT;
    ty_context.name = "Context";
}

primitive_type :: (name: string) -> *Ty {
    ok, type := table_find(*primitive_types, name);
    if ok {
        return type;
    }

    return null;
}

// Caches (in analysis pool, reset every analysis generation)

reset_type_caches :: () {
    reset_analysis_caches(*context.server.caches, analysis_allocator());

    table_reset_keeping_memory(*context.server.decl_in_progress);
    table_reset_keeping_memory(*context.server.eval_in_progress);
    table_reset_keeping_memory(*context.server.call_in_progress);
    table_reset_keeping_memory(*context.server.scope_in_progress);

    clear_provisional_results();
}

new_ty :: (kind: Type_Kind) -> *Ty {
    type := New(Ty,, result_allocator());
    type.kind = kind;
    return type;
}

copy_ty :: (type: *Ty) -> *Ty {
    copy := New(Ty,, result_allocator());
    copy.* = type.*;
    return copy;
}

pointer_to :: (element: *Ty) -> *Ty {
    type := new_ty(.POINTER);
    type.elem = element;
    return type;
}

dereferenced :: (type: *Ty) -> *Ty {
    if type && type.kind == .POINTER && type.elem {
        return type.elem;
    }

    return type;
}

is_struct_or_union :: (type: *Ty) -> bool {
    return type && (type.kind == .STRUCT || type.kind == .UNION);
}

is_void_pointer :: (type: *Ty) -> bool {
    return type && type.kind == .POINTER && (!type.elem || type.elem.kind == .VOID);
}

array_of :: (element: *Ty, kind: Array_Kind, dimension := "") -> *Ty {
    type := new_ty(.ARRAY);
    type.elem = element;
    type.array_kind = kind;
    type.dimension = dimension;
    return type;
}

named_type :: (kind: Type_Kind, node: *Node, decl: *Declaration) -> *Ty {
    cacheable := is_cacheable_node(node);
    if cacheable {
        ok, existing := table_find(*context.server.named_type_cache, node);
        if ok {
            return existing;
        }
    }

    type := New(Ty,, ifx cacheable then analysis_allocator() else result_allocator());
    type.kind = kind;
    type.node = node;
    type.decl = decl;
    if decl {
        type.name = decl.name;
    }

    if cacheable {
        table_add(*context.server.named_type_cache, node, type);
    }

    return type;
}

Provisional_Results :: struct {
    evals: [..]*Node;
    decls: [..]*Declaration;
    calls: [..]*Procedure_Call;
    idents: [..]*Identifier;
    call_sites: [..]*Procedure;
    insertions: [..]*Node;
    caller_declarations: [..]*Procedure_Call;
    used_scopes: [..]*Using;
    poly_decls: [..]Poly_Declaration;
}

Poly_Declaration :: struct {
    decl: *Declaration;
    env: *Poly_Env;
    binding_count: int;
    cached: bool;
}

hash_poly_declaration :: (key: Poly_Declaration) -> u32 {
    return get_hash(key.decl, get_hash(key.env)) ^ cast,trunc(u32) (key.binding_count * 2 + xx key.cached);
}

poly_declaration :: (decl: *Declaration, env: *Poly_Env) -> Poly_Declaration {
    return {decl, env, ifx env then env.bindings.count, context.server.caching_depth > 0};
}

same_poly_declaration :: (left: Poly_Declaration, right: Poly_Declaration) -> bool {
    return left.decl == right.decl && left.env == right.env && left.binding_count == right.binding_count && left.cached == right.cached;
}

clear_provisional_results :: () {
    forget_provisional_results();

    table_reset_keeping_memory(*context.server.poly_decl_types);
    table_reset_keeping_memory(*context.server.constant_values);
    context.server.provisional.poly_decls.count = 0;
}

forget_provisional_results :: () {
    forget :: (cache: *Table($K, $V), keys: *[..]K) {
        for keys.* {
            table_remove(cache, it);
        }

        keys.count = 0;
    }

    server := context.server;
    forget(*server.eval_cache, *server.provisional.evals);
    forget(*server.decl_type_cache, *server.provisional.decls);
    forget(*server.call_cache, *server.provisional.calls);
    forget(*server.ident_cache, *server.provisional.idents);
    forget(*server.macro_call_sites_cache, *server.provisional.call_sites);
    forget(*server.code_insertions_cache, *server.provisional.insertions);
    forget(*server.caller_declarations_cache, *server.provisional.caller_declarations);
    forget(*server.used_scope_cache, *server.provisional.used_scopes);
}

value_of :: (type: *Ty, decl: *Declaration = null) -> Eval {
    return {ty=type, is_type=false, decl=decl};
}

type_value :: (type: *Ty, decl: *Declaration = null) -> Eval {
    return {ty=type, is_type=true, decl=decl};
}

unknown_eval :: () -> Eval {
    return {ty=ty_unknown};
}

is_known :: (evaluated: Eval) -> bool {
    return evaluated.ty != null && evaluated.ty.kind != .UNKNOWN;
}

// Recursion guard
MAX_EVAL_DEPTH :: 96;

// Declarations

type_of_declaration :: (decl: *Declaration, env: *Poly_Env = null) -> Eval {
    if !decl {
        return unknown_eval();
    }

    cacheable := !env && is_cacheable_node(decl);
    if cacheable {
        ok, cached := find_guarded(*context.server.decl_type_cache, *context.server.provisional.decls, decl);
        if ok {
            return cached;
        }
    }

    poly_decl := poly_declaration(decl, env);
    if env {
        ok, known := table_find(*context.server.poly_decl_types, poly_decl);
        if ok {
            return known;
        }
    }

    if context.server.eval_depth > MAX_EVAL_DEPTH {
        context.server.truncation_count += 1;
        return unknown_eval();
    }

    entry, ok := enter_guarded(*context.server.decl_in_progress, decl, cacheable);
    if !ok {
        return unknown_eval();
    }

    context.server.eval_depth += 1;
    result := compute_declaration_type(decl, env);
    context.server.eval_depth -= 1;
    leave_guarded(*context.server.decl_in_progress, decl, entry);

    if !result.ty {
        result.ty = ty_unknown;
    }

    if !result.decl {
        result.decl = decl;
    }

    result.untyped &&= decl.const;

    if cacheable {
        store_guarded(*context.server.decl_type_cache, *context.server.provisional.decls, decl, result, entry.truncations_before, !is_known(result));
    }

    if env {
        store_guarded(*context.server.poly_decl_types, *context.server.provisional.poly_decls, poly_decl, result, entry.truncations_before, !is_known(result));

        if context.server.decl_in_progress.count == 0 {
            for context.server.provisional.poly_decls {
                table_remove(*context.server.poly_decl_types, it);
            }

            context.server.provisional.poly_decls.count = 0;
        }
    }

    return result;
}

compute_declaration_type :: (decl: *Declaration, env: *Poly_Env) -> Eval {
    info, synthetic := synthetic_info(decl);
    if synthetic {
        return synthetic_declaration_type(decl, info, env);
    }

    if is_enum_body(decl.parent) {
        enum_eval := type_of_type_node(decl.parent.parent);
        if enum_eval.ty {
            return value_of(enum_eval.ty, decl);
        }
    }

    if decl.type_inst {
        if decl.type_inst.kind == .PROCEDURE {
            type := eval_type(decl.type_inst, env);
            type.decl = decl;
            return value_of(type, decl);
        }

        type := eval_type(decl.type_inst, env);

        if type && type.kind == .TYPE && is_type_parameter_decl(decl) {
            return type_variable(decl.name, decl, null, env);
        }

        result := value_of(type, decl);

        if type && type.kind == .SCOPE {
            if is_parameter(decl) {
                result.scope = parameter_scope(decl, env);
            } else {
                result.scope = eval_expression(decl.expression, env).scope;
            }
        }

        return result;
    }

    if decl.expression {
        expression := decl.expression;
        if expression.kind == {
            case .STRUCT; #through;
            case .UNION; #through;
            case .ENUM;
                return type_of_type_node(expression);

            case .PROCEDURE;
                type := named_type(.PROCEDURE, expression, decl);
                return value_of(type, decl);

            case .DIRECTIVE_IMPORT;
                return module_value(cast(*Directive_Import) expression, decl);

            case .DIRECTIVE_LIBRARY;
                type := new_ty(.LIBRARY);
                type.decl = decl;
                type.name = "library";
                return value_of(type, decl);
        }

        evaluated := eval_expression(expression, env);
        evaluated.decl = decl;
        return evaluated;
    }

    return unknown_eval();
}

is_type_parameter_decl :: (decl: *Declaration) -> bool {
    if decl.const {
        return true;
    }

    parent := decl.parent;
    if parent && parent.kind == .POLYMORPHIC_CONSTANT {
        return true;
    }

    return is_struct_parameter(decl);
}

type_of_type_node :: (node: *Node) -> Eval {
    kind: Type_Kind;

    if node.kind == {
        case .STRUCT; kind = .STRUCT;
        case .UNION;  kind = .UNION;
        case .ENUM;   kind = .ENUM;
        case;         return unknown_eval();
    }

    decl := parent_declaration(node);
    return type_value(named_type(kind, node, decl), decl);
}

module_value :: (node: *Directive_Import, decl: *Declaration = null) -> Eval {
    module := module_of_import_node(node, file_of_node(node));
    type := new_ty(.MODULE);
    type.module = module;
    type.decl = decl;
    type.name = ifx module then module.name else node.module;
    return value_of(type, decl);
}

restricted_type_parameter :: (info: Synthetic_Info) -> *Polymorphic_Constant {
    parent := ifx info.source then info.source.parent else null;
    if !parent || parent.kind != .POLYMORPHIC_CONSTANT || !parent.(*Polymorphic_Constant).restriction {
        return null;
    }

    return cast(*Polymorphic_Constant) parent;
}

type_variable :: (name: string, decl: *Declaration, restriction: *Node, env: *Poly_Env) -> Eval {
    binding := find_binding(env, name);
    if binding {
        return binding.*;
    }

    type := new_ty(.POLYMORPHIC);
    type.name = name;
    type.decl = decl;

    if restriction {
        restriction_type := eval_type(restriction, env);
        if restriction_type && restriction_type.kind != .UNKNOWN {
            type.elem = restriction_type;
        }
    }

    return type_value(type, decl);
}

array_type_of :: (array_type: *Array_Type, element: *Ty, env: *Poly_Env = null) -> *Ty {
    if array_type.resizable {
        return array_of(element, .DYNAMIC);
    }

    dimension_node := array_type.dimension;
    if !dimension_node {
        return array_of(element, .VIEW);
    }

    if env && dimension_node.kind == .IDENTIFIER {
        binding := find_binding(env, dimension_node.(*Identifier).name);
        if binding && !binding.is_type && binding.constant {
            type := array_of(element, .FIXED, copy_string(constant_text(binding.constant),, result_allocator()));
            type.dimension_node = binding.constant;
            return type;
        }
    }

    dimension := node_text(file_of_node(dimension_node), dimension_node);
    type := array_of(element, .FIXED, ifx dimension.count > 0 then dimension else "N");
    type.dimension_node = dimension_node;
    type.env = env;
    return type;
}

module_of_import_node :: (node: *Directive_Import, file: *Source_File) -> *Module {
    if !file {
        return null;
    }

    info := import_info_of(file, node);
    if info {
        return info.module;
    }

    path := resolve_import_path(node, file);
    if path.count == 0 {
        return null;
    }

    ok, module := table_find(*context.server.modules_by_path, path);
    if ok {
        return module;
    }

    return null;
}

synthetic_declaration_type :: (decl: *Declaration, info: Synthetic_Info, env: *Poly_Env) -> Eval {
    if info.kind == {
        case .ENUM_MEMBER;
            enum_eval := type_of_type_node(info.owner);
            return value_of(enum_eval.ty, decl);

        case .LOOP_VALUE;
            return loop_value_type(cast(*For) info.owner, decl, false, env);

        case .LOOP_INDEX;
            return loop_value_type(cast(*For) info.owner, decl, true, env);

        case .TYPE_PARAMETER;
            restricted := restricted_type_parameter(info);
            return type_variable(decl.name, decl, ifx restricted then restricted.restriction else null, env);

        case .COMPOUND_ITEM;
            return compound_item_type(cast(*Compound_Declaration) info.owner, info.index, env);

        case .LAMBDA_ARGUMENT;
            expected := expected_type_of(info.owner);
            proc := procedure_of_type(expected.ty);
            if !proc || info.index >= proc.arguments.count {
                return unknown_eval();
            }

            arg := proc.arguments[info.index];
            arg_decl := unwrap_declaration(arg);
            arg_type: *Ty;

            if arg_decl && arg_decl.type_inst {
                arg_type = eval_type(arg_decl.type_inst, expected.ty.env);
            } else if !arg_decl {
                arg_type = eval_type(arg, expected.ty.env);
            }

            if arg_type && arg_type.kind != .UNKNOWN {
                return value_of(arg_type, decl);
            }
    }

    return unknown_eval();
}

compound_item_type :: (compound: *Compound_Declaration, index: int, env: *Poly_Env) -> Eval {
    type_decl := compound.type_inst;
    if !type_decl {
        return unknown_eval();
    }

    if type_decl.type_inst {
        return value_of(eval_type(type_decl.type_inst, env));
    }

    expression := type_decl.expression;
    if !expression {
        return unknown_eval();
    }

    if expression.kind == .COMMA_SEPARATED_EXPRESSION {
        comma := cast(*Comma_Separated_Expression) expression;
        if index < comma.members.count {
            return eval_expression(comma.members[index], env);
        }

        return unknown_eval();
    }

    if expression.kind == .PROCEDURE_CALL {
        return call_return_value(cast(*Procedure_Call) expression, index, env);
    }

    if expression.kind == .BINARY_OPERATION {
        binary_op := cast(*Binary_Operation) expression;
        if binary_op.operation == .DOT && binary_op.right && binary_op.right.kind == .PROCEDURE_CALL {
            base := eval_expression(binary_op.left, env);
            call := cast(*Procedure_Call) binary_op.right;
            callee := eval_member_chain(base, call.procedure, env);
            return call_value_for_callee(callee, call, index, env, base);
        }
    }

    return eval_expression(expression, env);
}

loop_value_type :: (_for: *For, decl: *Declaration, is_index: bool, env: *Poly_Env = null) -> Eval {
    return loop_item_type(_for, decl, is_index, env, _for.by_pointer);
}

loop_item_type :: (_for: *For, decl: *Declaration, is_index: bool, env: *Poly_Env, by_pointer: bool) -> Eval {
    iterator := _for.iterator;
    if !iterator {
        return unknown_eval();
    }

    if is_range(iterator) {
        if is_index {
            return value_of(ty_s64, decl);
        }

        right := eval_expression(iterator.(*Binary_Operation).right, env);
        if is_known(right) && (right.ty.kind == .INTEGER || right.ty.kind == .ENUM) {
            return value_of(right.ty, decl);
        }

        return value_of(ty_s64, decl);
    }

    iterated := eval_expression(iterator, env);
    type := iterated.ty;
    if !type {
        return unknown_eval();
    }

    if type.kind == {
        case .ARRAY;
            if is_index {
                return value_of(ty_s64, decl);
            }

            element := type.elem;
            if !element {
                element = ty_unknown;
            }

            if by_pointer {
                return value_of(pointer_to(element), decl);
            }

            return value_of(element, decl);

        case .STRING;
            if is_index {
                return value_of(ty_s64, decl);
            }

            if by_pointer {
                return value_of(pointer_to(ty_u8), decl);
            }

            return value_of(ty_u8, decl);
    }

    if is_named_expansion(_for) || is_struct_or_union(dereferenced(type)) {
        result := for_expansion_value(_for, iterated, is_index, by_pointer);
        if is_known(result) {
            result.decl = decl;
            return result;
        }
    }

    if is_index {
        return value_of(ty_s64, decl);
    }

    return unknown_eval();
}

can_iterate :: (_for: *For, type: *Ty) -> bool {
    if !type {
        return false;
    }

    if type.kind == .ARRAY || type.kind == .STRING {
        return true;
    }

    if !is_named_expansion(_for) && !is_struct_or_union(dereferenced(type)) {
        return false;
    }

    return matching_for_expansions(_for, value_of(type)).count > 0;
}

// for :name value
is_named_expansion :: (_for: *For) -> bool {
    return _for.expansion && _for.expansion.kind == .IDENTIFIER;
}

For_Expansion :: struct {
    decl: *Declaration;
    proc: *Procedure;
    env: *Poly_Env;
}

matching_for_expansions :: (_for: *For, iterated: Eval) -> [..]For_Expansion {
    result: [..]For_Expansion;
    result.allocator = temp;

    file := file_of_node(_for);
    target := dereferenced(iterated.ty);
    if !file || !target {
        return result;
    }

    name := "for_expansion";
    if is_named_expansion(_for) {
        name = _for.expansion.(*Identifier).name;
    }

    candidates := lookup_name(name, _for, node_range(_for).start, file, stop_at_first=false);

    for candidate: candidates {
        proc := procedure_of_declaration(candidate);
        if !proc || proc.arguments.count == 0 {
            continue;
        }

        first_parameter := unwrap_declaration(proc.arguments[0]);
        if !first_parameter || !first_parameter.type_inst {
            continue;
        }

        env := New(Poly_Env,, result_allocator());
        if !pattern_matches(first_parameter.type_inst, pointer_to(target), env) {
            continue;
        }

        // Body gets the iterated value through the first parameter...
        bind(env, first_parameter.name, value_of(pointer_to(target)));
        array_add(*result, {candidate, proc, env});
    }

    return result;
}

for_expansion_of :: (_for: *For) -> For_Expansion, iterated: Eval {
    iterator := _for.iterator;
    if !iterator {
        return {}, {};
    }

    custom := is_named_expansion(_for);
    iterated: Eval;

    if !is_range(iterator) {
        iterated = eval_expression(iterator);
        type := dereferenced(iterated.ty);
        if type && (custom || is_struct_or_union(type)) {
            matches := matching_for_expansions(_for, iterated);
            if matches.count > 0 {
                return matches[0], iterated;
            }
        }
    }

    if custom {
        decl, proc := procedure_of_identifier(cast(*Identifier) _for.expansion);
        return {decl, proc, null}, iterated;
    }

    return {}, iterated;
}

for_expansion_value :: (_for: *For, iterated: Eval, is_index: bool, by_pointer: bool) -> Eval {
    entry, ok := enter_guarded(*context.server.scope_in_progress, cast(*Node) _for, false);
    if !ok {
        return unknown_eval();
    }

    defer leave_guarded(*context.server.scope_in_progress, cast(*Node) _for, entry);

    for expansion: matching_for_expansions(_for, iterated) {
        proc := expansion.proc;
        env, iterators := for_expansion_env(_for, expansion);

        wanted := ifx is_index then "it_index" else "it";
        found: []*Declaration;
        bound: Member_Lookup;
        bound.decls.allocator = temp;

        if iterators && add_own_declarations(iterators, wanted, *bound) {
            found = bound.decls;
        } else {
            found = find_backticked_declarations(proc.body, wanted);
        }

        fallback: Eval;

        for found {
            info, synthetic := synthetic_info(it);
            if synthetic && (info.kind == .LOOP_VALUE || info.kind == .LOOP_INDEX) {
                loop := cast(*For) info.owner;
                result := loop_item_type(loop, null, info.kind == .LOOP_INDEX, env, conditional_by_pointer(loop, by_pointer));
                if is_known(result) {
                    return result;
                }

                continue;
            }

            result := type_of_declaration(it, env);
            if !is_known(result) {
                continue;
            }

            if is_index {
                return result;
            }

            expression := it.expression;
            takes_address := is_unary_pointer(expression);
            if found.count > 1 && takes_address == by_pointer {
                return result;
            }

            if !is_known(fallback) {
                fallback = result;
            }
        }

        if is_known(fallback) {
            if !is_index && by_pointer && fallback.ty.kind != .POINTER {
                return value_of(pointer_to(fallback.ty));
            }

            return fallback;
        }

        for loop: find_backticked_loops(proc.body, wanted) {
            declares_index := is_backticked_named(loop.index, wanted);
            result := loop_item_type(loop, null, declares_index, env, conditional_by_pointer(loop, by_pointer));
            if is_known(result) {
                return result;
            }
        }
    }

    return unknown_eval();
}

conditional_by_pointer :: (loop: *For, by_pointer: bool) -> bool {
    return loop.by_pointer || (loop.by_pointer_condition && by_pointer);
}

is_backticked_named :: (node: *Node, name: string) -> bool {
    return node && node.kind == .IDENTIFIER && node.(*Identifier).backticked && node.(*Identifier).name == name;
}

find_backticked_loops :: (root: *Node, name: string) -> []*For {
    return find_nodes(root, *For, *name, (node: *Node, name: *string) -> bool {
        if node.kind != .FOR {
            return false;
        }

        _for := cast(*For) node;
        return is_backticked_named(_for.value, name.*) || is_backticked_named(_for.index, name.*);
    });
}

find_backticked_declarations :: (root: *Node, name: string) -> []*Declaration {
    return find_nodes(root, *Declaration, *name, is_backticked_declaration);
}

is_backticked_declaration :: (node: *Node, name: *string) -> bool {
    return node.kind == .DECLARATION && node.(*Declaration).backticked && (name.count == 0 || node.(*Declaration).name == name.*);
}

procedure_of_declaration :: (decl: *Declaration) -> *Procedure {
    if !decl {
        return null;
    }

    expression := decl.expression;
    if expression {
        if expression.kind == .PROCEDURE {
            return cast(*Procedure) expression;
        }

        if expression.kind == .DIRECTIVE_BAKE_ARGUMENTS {
            inner := expression.(*Directive_Bake_Arguments).expression;
            if inner && inner.kind == .PROCEDURE {
                return cast(*Procedure) inner;
            }
        }
    }

    if decl.type_inst && decl.type_inst.kind == .PROCEDURE {
        return cast(*Procedure) decl.type_inst;
    }

    return procedure_of_type(type_of_declaration(decl).ty);
}

procedure_of_type :: (type: *Ty) -> *Procedure {
    if !type || type.kind != .PROCEDURE || !type.node || type.node.kind != .PROCEDURE {
        return null;
    }

    return cast(*Procedure) type.node;
}

is_deprecated :: (decl: *Declaration) -> bool {
    proc := procedure_of_declaration(decl);
    return proc && (proc.flags & .DEPRECATED);
}

procedure_of_identifier :: (ident: *Identifier) -> *Declaration, *Procedure {
    for resolve_identifier_declarations(ident) {
        proc := procedure_of_declaration(it);
        if proc {
            return it, proc;
        }
    }

    return null, null;
}

// Polymorphic structs

polymorphic_arguments_of :: (node: *Node) -> []*Node {
    if node && node.kind == .STRUCT {
        return node.(*Struct).polymorphic_arguments;
    }

    if node && node.kind == .UNION {
        return node.(*Union).polymorphic_arguments;
    }

    return [];
}

is_struct_parameter :: (decl: *Declaration) -> bool {
    if is_union_tag(decl) {
        return false;
    }

    parent := decl.parent;
    if parent && parent.kind == .POLYMORPHIC_CONSTANT {
        parent = parent.parent;
    }

    return parent && (parent.kind == .STRUCT || parent.kind == .UNION);
}

polymorphic_identifier :: (node: *Node) -> *Identifier {
    if !node || node.kind != .POLYMORPHIC_CONSTANT {
        return null;
    }

    expression := node.(*Polymorphic_Constant).expression;
    return ifx expression && expression.kind == .IDENTIFIER then cast(*Identifier) expression else null;
}

is_type_type_node :: (node: *Node) -> bool {
    return node && node.kind == .IDENTIFIER && node.(*Identifier).name == "Type";
}

struct_parameter_value_text :: (decl: *Declaration, env: *Poly_Env) -> string, is_type: bool {
    if !env || !is_struct_parameter(decl) {
        return "", false;
    }

    binding := find_binding(env, decl.name);
    given := binding && ((binding.is_type && binding.ty) || binding.constant);
    if !given {
        return "", false;
    }

    return binding_text(binding.*), binding.is_type;
}

poly_struct_parameters :: (type: *Ty) -> [..]*Declaration {
    if !type || !type.node || type.env {
        empty: [..]*Declaration;
        return empty;
    }

    return parameter_declarations(polymorphic_arguments_of(type.node));
}

parameter_declarations :: (arguments: []*Node) -> [..]*Declaration {
    params: [..]*Declaration;
    params.allocator = temp;

    for arguments {
        decl := unwrap_declaration(it);
        if decl {
            array_add(*params, decl);
        }
    }

    return params;
}

poly_struct_of_declaration :: (decl: *Declaration) -> *Ty {
    if !decl {
        return null;
    }

    evaluated := type_of_declaration(decl);
    if !evaluated.is_type || poly_struct_parameters(evaluated.ty).count == 0 {
        return null;
    }

    return evaluated.ty;
}

declaration_parameters :: (decl: *Declaration) -> [..]*Declaration {
    proc := procedure_of_declaration(decl);
    if proc {
        return procedure_parameters(proc);
    }

    poly_struct := poly_struct_of_declaration(decl);
    if poly_struct {
        return poly_struct_parameters(poly_struct);
    }

    empty: [..]*Declaration;
    return empty;
}

call_parameters :: (call: *Procedure_Call) -> [..]*Declaration {
    resolution := resolve_call(call);
    if resolution.best_proc {
        return procedure_parameters(resolution.best_proc);
    }

    callee := eval_expression(call.procedure);
    if callee.is_type {
        return poly_struct_parameters(callee.ty);
    }

    empty: [..]*Declaration;
    return empty;
}

// Poly environments

find_binding :: (env: *Poly_Env, name: string) -> *Eval {
    current := env;

    while current {
        for * current.bindings {
            if it.name == name {
                return *it.value;
            }
        }

        current = current.parent;
    }

    return null;
}

bind :: (env: *Poly_Env, name: string, value: Eval) {
    if !env {
        return;
    }

    for * env.bindings {
        if it.name == name {
            return;
        }
    }

    binding: Poly_Binding;
    binding.name = name;
    binding.value = value;
    array_add(*env.bindings, binding,, result_allocator());
}

// Expressions

eval_type :: (node: *Node, env: *Poly_Env = null) -> *Ty {
    if !node {
        return ty_unknown;
    }

    if node.kind == .PROCEDURE {
        type := new_ty(.PROCEDURE);
        type.node = node;
        type.env = env; // Keep bindings for procedure types like (T) -> R in polymorphic parameters
        return type;
    }

    evaluated := eval_expression(node, env);
    if !evaluated.ty {
        return ty_unknown;
    }

    return evaluated.ty;
}

eval_expression :: (node: *Node, env: *Poly_Env = null) -> Eval {
    if !node {
        return unknown_eval();
    }

    if env {
        return eval_expression_uncached(node, env);
    }

    // Snippet nodes are temporary, so we guard reentrance but never cache them
    cacheable := is_cacheable_node(node);
    if cacheable {
        ok, cached := find_guarded(*context.server.eval_cache, *context.server.provisional.evals, node);
        if ok {
            return cached;
        }
    }

    entry, ok := enter_guarded(*context.server.eval_in_progress, node, cacheable);
    if !ok {
        return unknown_eval();
    }

    result := eval_expression_uncached(node, null);
    leave_guarded(*context.server.eval_in_progress, node, entry);

    if cacheable {
        store_guarded(*context.server.eval_cache, *context.server.provisional.evals, node, result, entry.truncations_before, !is_known(result));
    }

    return result;
}

eval_expression_uncached :: (node: *Node, env: *Poly_Env) -> Eval {
    if context.server.eval_depth > MAX_EVAL_DEPTH {
        context.server.truncation_count += 1;
        return unknown_eval();
    }

    context.server.eval_depth += 1;
    defer context.server.eval_depth -= 1;

    if node.kind == {
        case .IDENTIFIER;
            return eval_identifier(cast(*Identifier) node, env);

        case .LITERAL;
            return eval_literal(cast(*Literal) node, env);

        case .BINARY_OPERATION;
            return eval_binary(cast(*Binary_Operation) node, env);

        case .UNARY_OPERATION;
            return eval_unary(cast(*Unary_Operation) node, env);

        case .ARRAY_TYPE;
            array_type := cast(*Array_Type) node;
            return type_value(array_type_of(array_type, eval_type(array_type.element_type, env), env));

        case .ARRAY_SUBSCRIPT;
            subscript := cast(*Array_Subscript) node;
            return subscript_value(subscript, eval_expression(subscript.expression, env), env);

        case .PROCEDURE_CALL;
            return call_return_value(cast(*Procedure_Call) node, 0, env);

        case .OPERATOR_OVERLOAD;
            return operator_reference_value(cast(*Operator_Overload) node);

        case .CAST;
            _cast := cast(*Cast) node;
            if _cast.cast_expression {
                return value_of(eval_type(_cast.cast_expression, env));
            }

            expected := expected_type_of(node);
            if is_known(expected) {
                return value_of(expected.ty);
            }

            return unknown_eval();

        case .PROCEDURE;
            type := named_type(.PROCEDURE, node, null);
            return value_of(type);

        case .STRUCT; #through;
        case .UNION; #through;
        case .ENUM;
            return type_of_type_node(node);

        case .DIRECTIVE_TYPE;
            directive := cast(*Directive_Type) node;
            type := eval_type(directive.expression, env);

            if type.kind == .UNKNOWN || (type.kind != .PROCEDURE && !directive.distinct) {
                return type_value(type);
            }

            type = copy_ty(type);

            // B_ID :: #type,distinct u64 has everything of u64 but doesn't convert from or to it.
            if directive.distinct {
                type.distinct = directive;
            }

            // Callback :: #type (...) names the procedure type.
            decl := parent_declaration(node);
            if decl && decl.expression == node {
                type.decl = decl;
                type.name = decl.name;
            }

            return type_value(type);

        case .DIRECTIVE_IMPORT;
            return module_value(cast(*Directive_Import) node);

        case .DIRECTIVE_RUN;
            directive := cast(*Directive_Run) node;
            if directive.returns.count > 0 && directive.returns[0].expression {
                return value_of(return_type_of(directive.returns, 0, env));
            }

            if directive.expression && directive.expression.kind == .BLOCK {
                return unknown_eval();
            }

            return eval_expression(directive.expression, env);

        case .DIRECTIVE_BAKE_ARGUMENTS;
            return eval_expression(node.(*Directive_Bake_Arguments).expression, env);

        case .DIRECTIVE_BAKE_CONSTANTS;
            return eval_expression(node.(*Directive_Bake_Constants).expression, env);

        case .IF;
            _if := cast(*If) node;
            if _if.if_kind == .IFX {
                return ifx_result(eval_expression(_if._then, env), eval_expression(_if._else, env));
            }

        case .COMMA_SEPARATED_EXPRESSION;
            comma := cast(*Comma_Separated_Expression) node;
            if comma.members.count == 1 {
                return eval_expression(comma.members[0], env);
            }

        case .POLYMORPHIC_CONSTANT;
            poly_constant := cast(*Polymorphic_Constant) node;
            poly_ident := polymorphic_identifier(poly_constant);
            if poly_ident {
                return type_variable(poly_ident.name, null, poly_constant.restriction, env);
            }

            if poly_constant.expression {
                return eval_expression(poly_constant.expression, env);
            }

        case .DIRECTIVE_CODE;
            code := value_of(ty_code);
            code.constant = node;
            return code;

        case .DIRECTIVE_GET_SCOPE;
            return eval_get_scope(cast(*Directive_Get_Scope) node, env);

        case .DIRECTIVE_FILE; #through;
        case .DIRECTIVE_FILEPATH; #through;
        case .DIRECTIVE_PROCEDURE_NAME; #through;
        case .DIRECTIVE_STRING;
            return value_of(ty_string);

        case .DIRECTIVE_LINE;
            return value_of(ty_s64);

        case .DIRECTIVE_CHAR;
            return {ty=ty_s64, untyped=true};

        case .DIRECTIVE_EXISTS;
            return value_of(ty_bool);

        case .DIRECTIVE_CONTEXT;
            return type_value(context_type_of(node));

        case .DIRECTIVE_LOCATION; #through;
        case .DIRECTIVE_CALLER_LOCATION;
            return value_of(named_type_by_name("Source_Code_Location"));

        case .DIRECTIVE_CALLER_CODE;
            return value_of(ty_code);

        case .DIRECTIVE_THIS;
            return eval_this(node);

        case .DECLARATION;
            return type_of_declaration(cast(*Declaration) node, env);

        case .RETURN_VALUE;
            return value_of(eval_type(node.(*Return_Value).expression, env));

        case .TYPE_INSTANTIATION;
            return type_value(eval_type(node.(*Type_Instantiation).expression, env));
    }

    return unknown_eval();
}

eval_this :: (node: *Node) -> Eval {
    current := node.parent;

    while current {
        if current.kind == .STRUCT || current.kind == .UNION || current.kind == .ENUM {
            return eval_expression(current);
        }

        if current.kind == .PROCEDURE {
            return value_of(named_type(.PROCEDURE, current, null));
        }

        current = current.parent;
    }

    return unknown_eval();
}

named_type_by_name :: (name: string) -> *Ty {
    decls: []*Declaration;

    if context.server.preload_module {
        decls = module_scope_named(context.server.preload_module, name);
    }

    if decls.count == 0 && context.server.runtime_support_module {
        decls = module_scope_named(context.server.runtime_support_module, name);
    }

    if decls.count == 0 {
        return ty_unknown;
    }

    evaluated := type_of_declaration(decls[0]);
    if !evaluated.ty {
        return ty_unknown;
    }

    return evaluated.ty;
}

eval_identifier :: (ident: *Identifier, env: *Poly_Env) -> Eval {
    in_member, base := member_base_of(ident, env);
    if in_member {
        return member_value(base, ident.name);
    }

    binding := find_binding(env, ident.name);
    if binding {
        return binding.*;
    }

    named_return := named_return_value(ident);
    if named_return {
        return type_of_declaration(named_return, env);
    }

    name := ident.name;
    if name == "context" {
        return value_of(context_type_of(ident));
    }

    if name == "null" {
        return value_of(ty_null);
    }

    decls := lookup_identifier(ident);

    primitive := primitive_type(name);
    if primitive {
        if decls.count == 0 || is_builtin_declaration(decls[0]) {
            decl: *Declaration;

            if decls.count > 0 {
                decl = decls[0];
            }

            return type_value(primitive, decl);
        }
    }

    if decls.count == 0 {
        return unknown_eval();
    }

    decl := pick_declaration(decls);

    decl_env := declaration_env(decl, env);

    // A name bound by #scope_bind has its type in the macro that binds it.
    if !env {
        decl_env = bound_declaration_env(ident, decl);
    }

    result := type_of_declaration(decl, decl_env);
    if env {
        result.ty = specialize_nested_type(result.ty, env);
    }

    result.decl = decl;
    return result;
}

// Struct declared inside poly struct (like Table.Entry) uses bindings of the outer struct
specialize_nested_type :: (type: *Ty, env: *Poly_Env) -> *Ty {
    if !type || !env || type.env {
        return type;
    }

    if !is_struct_or_union(type) {
        return type;
    }

    if !type.node || !in_bound_polymorphic_struct(type.node, env) {
        return type;
    }

    instance := copy_ty(type);
    instance.env = env;
    return instance;
}

declaration_env :: (decl: *Declaration, env: *Poly_Env) -> *Poly_Env {
    return ifx env && (enclosing_procedure(decl) || in_bound_polymorphic_struct(decl, env)) then env else null;
}

in_bound_polymorphic_struct :: (node: *Node, env: *Poly_Env) -> bool {
    current := node.parent;

    while current {
        outer_arguments := polymorphic_arguments_of(current);
        if outer_arguments.count > 0 {
            for outer_arguments {
                parameter := unwrap_declaration(it);
                if parameter && find_binding(env, parameter.name) {
                    return true;
                }
            }

            return false;
        }

        current = current.parent;
    }

    return false;
}

// Scope and Type are not reserved names, a declaration of the program hides them...
// @TODO: Weird?!
is_hidden_builtin_type :: (ident: *Identifier) -> bool {
    if ident.name != "Scope" && ident.name != "Type" {
        return false;
    }

    decls := resolve_identifier_declarations(ident);
    return decls.count > 0 && !is_builtin_declaration(decls[0]);
}

is_builtin_declaration :: (decl: *Declaration) -> bool {
    file := file_of_node(decl);
    return file && file.is_builtin;
}

Compiled_Pick :: struct {
    decl: *Declaration;
    in_progress: bool;
    in_cycle: bool;
}

pick_declaration :: (decls: []*Declaration) -> *Declaration {
    first: *Declaration;
    count := 0;

    for decls {
        if !declaration_is_procedure(it) {
            count += 1;
            if !first {
                first = it;
            }
        }
    }

    if !first {
        return decls[0];
    }

    if count == 1 || !is_cacheable_node(first) {
        return first;
    }

    // Kept, so the type of a name and what we say about it are always from the same declaration.
    pick, is_new := find_or_add(*context.server.compiled_picks, first);
    if is_new {
        pick.* = {decl=first, in_progress=true};
        compiled_decl := first_compiled(decls);

        pick = table_find_pointer(*context.server.compiled_picks, first);
        pick.in_progress = false;
        if !pick.in_cycle {
            pick.decl = compiled_decl;
        }
    } else if pick.in_progress {
        pick.in_cycle = true;
    }

    return ifx array_find(decls, pick.decl) then pick.decl else first;
}

first_compiled :: (decls: []*Declaration) -> *Declaration {
    first: *Declaration;

    for decls {
        if declaration_is_procedure(it) {
            continue;
        }

        if compiled(it) != .FALSE {
            return it;
        }

        if !first {
            first = it;
        }
    }

    return first;
}

eval_literal :: (literal: *Literal, env: *Poly_Env) -> Eval {
    if literal.value_type == {
        case .INT;    return {ty=ty_s64, untyped=true};
        case .FLOAT;  return {ty=ifx literal.float64_literal then ty_float64 else ty_float32, untyped=true};
        case .STRING; return value_of(ty_string);
        case .BOOL;   return value_of(ty_bool);

        case .STRUCT;
            type_node := literal.struct_literal_info.type;
            if type_node {
                type := eval_in_context(type_node, env);
                if is_known(type) {
                    return value_of(type.ty);
                }
            }

            expected := expected_type_of(literal);
            if is_known(expected) {
                return value_of(expected.ty);
            }

            return unknown_eval();

        case .ARRAY;
            info := literal.array_literal_info;
            element: *Ty;

            if info.element_type {
                element = eval_type(info.element_type, env);
            } else {
                expected := expected_type_of(literal);
                if is_known(expected) && expected.ty.kind == .ARRAY {
                    return value_of(expected.ty);
                }

                if info.elements.count > 0 {
                    element = eval_expression(info.elements[0], env).ty;
                }
            }

            if !element {
                element = ty_unknown;
            }

            type := array_of(element, .FIXED, sprint("%", info.elements.count,, result_allocator()));
            type.dimension_node = literal;
            return value_of(type);
    }

    return unknown_eval();
}

is_comparison :: (op: _Operator) -> bool {
    if op == {
        case .IS_EQUAL; #through;
        case .IS_NOT_EQUAL; #through;
        case .LESS; #through;
        case .GREATER; #through;
        case .LESS_EQUAL; #through;
        case .GREATER_EQUAL; #through;
        case .LOGICAL_AND; #through;
        case .LOGICAL_OR;
            return true;
    }

    return false;
}

eval_binary :: (binary_op: *Binary_Operation, env: *Poly_Env) -> Eval {
    if binary_op.operation == .DOT {
        if !binary_op.right {
            return unknown_eval();
        }

        return eval_member_chain(eval_in_context(binary_op.left, env), binary_op.right, env);
    }

    if is_comparison(binary_op.operation) {
        return value_of(ty_bool);
    }

    left := eval_expression(binary_op.left, env);
    if binary_op.operation == .RANGE {
        return left;
    }

    right := eval_expression(binary_op.right, env);

    left_number := !left.is_type && is_number_type(left.ty);
    if is_arithmetic_operator(binary_op.operation) && (is_struct_operand(left) || left_number) {
        overloaded := overload_result(resolve_binary(binary_op, left, right));
        if is_known(overloaded) {
            return overloaded;
        }
    }

    if is_known(left) && !is_number_value(left) {
        if left.ty.kind == .POINTER && binary_op.operation == .SUBTRACTION && is_known(right) && right.ty.kind == .POINTER {
            return value_of(ty_s64);
        }

        return value_of(left.ty);
    }

    return arithmetic_result(binary_op.operation, left, right);
}

is_number_type :: (type: *Ty) -> bool {
    return type && (type.kind == .INTEGER || type.kind == .FLOAT);
}

is_number_value :: (value: Eval) -> bool {
    return !value.is_type && value.ty && (is_number_type(value.ty) || value.ty.kind == .ENUM);
}

arithmetic_result :: (operation: _Operator, left: Eval, right: Eval) -> Eval {
    if !is_known(left) {
        return ifx is_known(right) then value_of(right.ty) else unknown_eval();
    }

    if !is_known(right) || is_shift_operator(operation) {
        return {ty=left.ty, untyped=left.untyped && is_shift_operator(operation)};
    }

    return dominant_number_type(left, right);
}

ifx_result :: (then_eval: Eval, else_eval: Eval) -> Eval {
    if is_known(then_eval) && is_known(else_eval) && is_number_value(then_eval) && is_number_value(else_eval) && !(then_eval.untyped && else_eval.untyped) {
        return dominant_number_type(then_eval, else_eval);
    }

    return ifx is_known(then_eval) then then_eval else else_eval;
}

dominant_number_type :: (left: Eval, right: Eval) -> Eval {
    if left.ty.kind == .ENUM {
        return value_of(left.ty);
    }

    if right.ty.kind == .ENUM {
        return value_of(right.ty);
    }

    if left.untyped && right.untyped {
        wider := right.ty.kind == .FLOAT && (left.ty.kind != .FLOAT || right.ty.size > left.ty.size);
        return {ty=ifx wider then right.ty else left.ty, untyped=true};
    }

    yield :: (constant: Eval, typed: Eval) -> Eval {
        if constant.ty.kind == .FLOAT && typed.ty.kind == .INTEGER {
            return value_of(constant.ty);
        }

        return value_of(typed.ty);
    }

    if left.untyped {
        return yield(left, right);
    }

    if right.untyped {
        return yield(right, left);
    }

    if is_number_value(right) && right.ty.kind == left.ty.kind && right.ty.size > left.ty.size {
        return value_of(right.ty);
    }

    return value_of(left.ty);
}

eval_unary :: (unary_op: *Unary_Operation, env: *Poly_Env) -> Eval {
    if unary_op.operation == {
        case .POINTER;
            inner := eval_expression(unary_op.expression, env);
            if !inner.ty {
                return unknown_eval();
            }

            if inner.is_type {
                return type_value(pointer_to(inner.ty));
            }

            return value_of(pointer_to(inner.ty));

        case .POINTER_DEREFERENCE;
            inner := eval_expression(unary_op.expression, env);
            if inner.ty && inner.ty.kind == .POINTER && inner.ty.elem {
                return value_of(inner.ty.elem);
            }

            return unknown_eval();

        case .NEGATE;
            return value_of(ty_bool);

        case .ELLIPSIS;
            inner := eval_expression(unary_op.expression, env);
            if !inner.ty {
                return unknown_eval();
            }

            return type_value(array_of(inner.ty, .VIEW));

        case .DOT;
            expected := expected_type_of(unary_op);
            if is_known(expected) && unary_op.expression && unary_op.expression.kind == .IDENTIFIER {
                member, found := member_value(type_value(expected.ty), unary_op.expression.(*Identifier).name);
                return ifx found then member else value_of(expected.ty);
            }

            return unknown_eval();

        case;
            return eval_expression(unary_op.expression, env);
    }

    return unknown_eval();
}

subscript_value :: (subscript: *Array_Subscript, base: Eval, env: *Poly_Env) -> Eval {
    type := base.ty;
    if !type {
        return unknown_eval();
    }

    if type.kind == .ARRAY && type.elem {
        return value_of(type.elem);
    }

    if type.kind == .STRING {
        return value_of(ty_u8);
    }

    if type.kind == .POINTER && type.elem {
        return value_of(type.elem);
    }

    return overload_result(resolve_subscript(subscript, base, env, reading=true));
}

member_base_of :: (node: *Node, env: *Poly_Env = null) -> bool, Eval {
    parent := node.parent;
    if !parent {
        return false, {};
    }

    // using,except(name) lists members of what it uses.
    if parent.kind == .USING && array_find(parent.(*Using).filters, node) {
        return true, eval_using_target(cast(*Using) parent);
    }

    if parent.kind == .BINARY_OPERATION {
        binary_op := cast(*Binary_Operation) parent;

        // Designator in struct literal starts at a member of the literal type: { items[0].name = x }.
        if binary_op.operation == .ASSIGN {
            literal := designated_literal(binary_op);
            if !literal || node != binary_op.left {
                return false, {};
            }

            literal_type := eval_expression(literal, env);
            return true, value_of(literal_type.ty);
        }

        if binary_op.operation == .DOT && node == binary_op.right {
            return true, eval_in_context(binary_op.left, env);
        }
    }

    if keeps_member_context(parent, node) {
        in_member, base := member_base_of(parent, env);
        return in_member, base;
    }

    return false, {};
}

keeps_member_context :: (parent: *Node, node: *Node) -> bool {
    if parent.kind == {
        case .BINARY_OPERATION;
            binary_op := cast(*Binary_Operation) parent;
            return binary_op.operation == .DOT && node == binary_op.left;

        case .PROCEDURE_CALL;
            return node == parent.(*Procedure_Call).procedure;

        case .ARRAY_SUBSCRIPT;
            return node == parent.(*Array_Subscript).expression;

        case .CAST;
            _cast := cast(*Cast) parent;
            return _cast.postfix && node == _cast.expression;

        case .UNARY_OPERATION;
            unary_op := cast(*Unary_Operation) parent;
            return unary_op.operation == .POINTER_DEREFERENCE && !unary_op.is_prefix_dereference && node == unary_op.expression;

        case .LITERAL;
            literal := cast(*Literal) parent;
            return (literal.value_type == .STRUCT && node == literal.struct_literal_info.type) || (literal.value_type == .ARRAY && node == literal.array_literal_info.element_type);
    }

    return false;
}

eval_in_context :: (node: *Node, env: *Poly_Env) -> Eval {
    in_member, base := member_base_of(node, env);
    if in_member {
        return eval_member_chain(base, node, env);
    }

    return eval_expression(node, env);
}

declarations_named_by :: (ident: *Identifier, position: Position) -> []*Declaration {
    in_member, base := member_base_of(ident);
    if in_member {
        return lookup_member(base, ident.name).decls;
    }

    return lookup_name(ident.name, ident, position, file_of_node(ident), stop_at_first=false);
}

designated_literal :: (designator: *Binary_Operation) -> *Literal {
    if designator.operation != .ASSIGN || !designator.parent || designator.parent.kind != .LITERAL {
        return null;
    }

    literal := cast(*Literal) designator.parent;
    if literal.value_type != .STRUCT || literal.struct_literal_info.type == designator {
        return null;
    }

    return literal;
}

eval_member_chain :: (base: Eval, node: *Node, env: *Poly_Env = null) -> Eval {
    if !node {
        return unknown_eval();
    }

    if node.kind == {
        case .IDENTIFIER;
            return member_value(base, node.(*Identifier).name);

        case .BINARY_OPERATION;
            binary_op := cast(*Binary_Operation) node;
            if binary_op.operation == .DOT {
                left := eval_member_chain(base, binary_op.left, env);
                return eval_member_chain(left, binary_op.right, env);
            }

            return unknown_eval();

        case .CAST;
            _cast := cast(*Cast) node;
            if _cast.cast_expression {
                return value_of(eval_type(_cast.cast_expression, env));
            }

            return unknown_eval();

        case .UNARY_OPERATION;
            unary_op := cast(*Unary_Operation) node;
            if unary_op.operation == .POINTER_DEREFERENCE {
                inner := eval_member_chain(base, unary_op.expression, env);
                if inner.ty && inner.ty.kind == .POINTER && inner.ty.elem {
                    return value_of(inner.ty.elem);
                }
            }

            return unknown_eval();

        case .PROCEDURE_CALL;
            call := cast(*Procedure_Call) node;
            callee := eval_member_chain(base, call.procedure, env);
            return call_value_for_callee(callee, call, 0, env, base);

        case .OPERATOR_OVERLOAD;
            return operator_reference_value(cast(*Operator_Overload) node);

        case .ARRAY_SUBSCRIPT;
            subscript := cast(*Array_Subscript) node;
            return subscript_value(subscript, eval_member_chain(base, subscript.expression, env), env);

        case .LITERAL;
            literal := cast(*Literal) node;
            if literal.value_type == .STRUCT && literal.struct_literal_info.type {
                literal_type := eval_member_chain(base, literal.struct_literal_info.type, env);
                return value_of(literal_type.ty);
            }

            if literal.value_type == .ARRAY && literal.array_literal_info.element_type {
                element_type := eval_member_chain(base, literal.array_literal_info.element_type, env);
                type := array_of(element_type.ty, .FIXED);
                type.dimension_node = literal;
                return value_of(type);
            }
    }

    return unknown_eval();
}

// Member lookup

builtin_struct :: (name: string) -> *Ty {
    decl := builtin_declaration_named(name);
    return ifx decl then type_of_declaration(decl).ty else null;
}

member_container_type :: (type: *Ty) -> *Ty {
    container := builtin_struct(builtin_container_name(type));
    if !container || type.kind != .ARRAY {
        return container;
    }

    if container.kind != .STRUCT {
        return null;
    }

    instance := copy_ty(container);
    env := New(Poly_Env,, result_allocator());
    bind(env, "T", type_value(ifx type.elem then type.elem else ty_unknown));
    instance.env = env;

    return instance;
}

literal_fields_struct :: (type: *Ty) -> *Ty {
    if is_struct_or_union(type) {
        return type;
    }

    if type && (type.kind == .STRING || (type.kind == .ARRAY && type.array_kind == .VIEW)) {
        return member_container_type(type);
    }

    return null;
}

Member_Source :: struct {
    Kind :: enum u8 {
        NONE;
        MODULE;
        TYPE;
        CONTEXT;
        SCOPE;
    }

    kind: Kind;
    type: *Ty;
}

member_source :: (base: Eval) -> Member_Source {
    type := base.ty;
    if !type {
        return {};
    }

    if type.kind == .MODULE {
        return ifx type.module then Member_Source.{.MODULE, type} else .{};
    }

    if type.kind == .SCOPE {
        return ifx base.scope && !base.is_type then Member_Source.{.SCOPE, type} else .{};
    }

    restriction_of :: (type: *Ty) -> *Ty {
        return ifx type.kind == .POLYMORPHIC && type.elem then type.elem else type;
    }

    type = restriction_of(type);

    if base.is_type {
        if type.kind == .ENUM || is_struct_or_union(type) {
            return {.TYPE, type};
        }

        return ifx type.kind == .CONTEXT then Member_Source.{.CONTEXT, type} else .{};
    }

    type = restriction_of(dereferenced(type));

    if type.kind == {
        case .STRUCT; #through;
        case .UNION;
            return {.TYPE, type};

        case .CONTEXT;
            return {.CONTEXT, type};

        case .ARRAY; #through;
        case .STRING; #through;
        case .ANY;
            container := member_container_type(type);
            if container {
                return {.TYPE, container};
            }
    }

    return {};
}

lookup_member :: (base: Eval, name: string) -> Member_Lookup {
    result: Member_Lookup;
    result.decls.allocator = temp;

    source := member_source(base);
    if source.kind == {
        case .MODULE;
            module := source.type.module;
            array_add(*result.decls, ..module_exports_named(module, name));

            if result.decls.count == 0 && module.kind == .FILE_IMPORT {
                array_add(*result.decls, ..module_scope_named(module, name));
            }

        case .TYPE;
            members_named(source.type, name, *result, 0);

        case .CONTEXT;
            context_members_named(source.type.module, name, *result);

        case .SCOPE;
            scope_declarations_named(base.scope, name, *result);
    }

    return result;
}

member_value :: (base: Eval, name: string) -> Eval, found: bool {
    lookup := lookup_member(base, name);
    if lookup.decls.count == 0 {
        return unknown_eval(), false;
    }

    decl := pick_declaration(lookup.decls);
    result := type_of_declaration(decl, lookup.env);
    result.decl = decl;
    return result, true;
}

type_block :: (type: *Ty) -> *Block {
    return ifx type then type_body_block(type.node) else null;
}

type_scopes :: (type: *Ty) -> body: *Scope_Decls, parameters: *Scope_Decls {
    block := type_block(type);
    file := file_of_node(block);
    if !file {
        return null, null;
    }

    return get_scope(file, block), get_scope(file, type.node);
}

used_struct_type :: (using_node: *Node, env: *Poly_Env) -> *Ty {
    decl := unwrap_declaration(using_node);
    if !decl {
        return null;
    }

    used := dereferenced(type_of_declaration(decl, env).ty);
    return ifx is_struct_or_union(used) then used else null;
}

members_named :: (type: *Ty, name: string, result: *Member_Lookup, depth: int) {
    if depth > 8 {
        return;
    }

    scope, parameters := type_scopes(type);
    if !scope {
        return;
    }

    add_named :: (scope: *Scope_Decls, name: string, result: *Member_Lookup, env: *Poly_Env) -> bool {
        if !scope {
            return false;
        }

        for decl: scope.decls {
            if decl.name == name {
                array_add(*result.decls, decl);
                result.env = env;
            }
        }

        return result.decls.count > 0;
    }

    if add_named(scope, name, result, type.env) || add_named(parameters, name, result, type.env) {
        return;
    }

    for using_node: scope.usings {
        used_type := used_struct_type(using_node, type.env);
        if used_type {
            members_named(used_type, name, result, depth + 1);

            if result.decls.count > 0 {
                return;
            }
        }
    }
}

context_members_named :: (module: *Module, name: string, result: *Member_Lookup) {
    members: [..]Member;
    members.allocator = temp;
    collect_context_members(module, *members);

    for members {
        if it.decl.name == name {
            array_add(*result.decls, it.decl);
        }
    }
}

members_of :: (base: Eval) -> []Member {
    members: [..]Member;
    members.allocator = temp;
    collect_members(base, *members);
    return members;
}

collect_members :: (base: Eval, out: *[..]Member) {
    source := member_source(base);
    if source.kind == {
        case .MODULE;
            module := source.type.module;
            ensure_module_scope(module);

            if module.kind == .FILE_IMPORT {
                for decls: module.scope {
                    for decls {
                        array_add(out, {it, null});
                    }
                }
            } else {
                for module_exports(module) {
                    array_add(out, {it.decl, null});
                }
            }

        case .TYPE;
            collect_type_members(source.type, out, 0, base.is_type);

        case .CONTEXT;
            collect_context_members(source.type.module, out);

        case .SCOPE;
            collect_scope_members(base.scope, out);
    }
}

collect_type_members :: (type: *Ty, out: *[..]Member, depth: int, is_type: bool) {
    if depth > 8 {
        return;
    }

    scope, parameters := type_scopes(type);
    if !scope {
        return;
    }

    for decl: scope.decls {
        if is_type && type.kind != .ENUM && !decl.const {
            continue;
        }

        array_add(out, {decl, type.env});
    }

    // Poly struct parameters are members too: Table.Key_Type or table.LOAD_FACTOR_PERCENT.
    if parameters {
        for decl: parameters.decls {
            array_add(out, {decl, type.env});
        }
    }

    for using_node: scope.usings {
        used_type := used_struct_type(using_node, type.env);
        if used_type {
            collect_type_members(used_type, out, depth + 1, is_type);
        }
    }
}

collect_context_members :: (module: *Module, out: *[..]Member) {
    base := named_type_by_name("Context_Base");
    if base && base.kind == .STRUCT {
        collect_type_members(base, out, 0, false);
    }

    for added_context_members(module) {
        array_add(out, {it, null});
    }
}

context_type_of :: (node: *Node) -> *Ty {
    file := file_of_node(node);
    module := ifx file then file.module else null;
    if !module {
        return ty_context;
    }

    if !module.context_type {
        module.context_type = New(Ty,, context.default_allocator);
        module.context_type.* = ty_context.*;
        module.context_type.module = module;
    }

    return module.context_type;
}

added_context_members :: (module: *Module) -> []*Declaration {
    if !module {
        return [];
    }

    if context.server.added_context_generation != context.server.analysis_generation {
        collect_added_context();
    }

    return module.added_context;
}

collect_added_context :: () {
    context.server.added_context_generation = context.server.analysis_generation;

    for context.server.all_modules {
        it.added_context = [];
    }

    push_allocator(analysis_allocator());

    for program: context.server.all_modules {
        if program.kind != .PROGRAM || !is_in_graph(program) {
            continue;
        }

        modules := program_modules(program);

        count := 0;

        for module: modules {
            for file: module.files {
                for file.add_contexts {
                    if it.active {
                        count += 1;
                    }
                }
            }
        }

        if count == 0 {
            continue;
        }

        added: [..]*Declaration;
        array_reserve(*added, count);

        for module: modules {
            for file: module.files {
                for file.add_contexts {
                    if it.active {
                        array_add(*added, it.decl);
                    }
                }
            }
        }

        for module: modules {
            if module.added_context.count == 0 {
                module.added_context = added;
                continue;
            }

            merged: [..]*Declaration;
            array_reserve(*merged, module.added_context.count + added.count);
            array_add(*merged, ..module.added_context);

            for added {
                array_add_if_unique(*merged, it);
            }

            module.added_context = merged;
        }
    }
}

Callee :: struct {
    decl: *Declaration;
    overload: *Operator_Overload;
}

Call_Resolution :: struct {
    candidates: [..]Callee;
    best: Callee;
    best_proc: *Procedure;
    env: *Poly_Env;
    fits: bool;
}

same_callee :: (left: Callee, right: Callee) -> bool {
    return left.decl == right.decl && left.overload == right.overload;
}

callee_procedure :: (callee: Callee) -> *Procedure {
    if callee.overload {
        return operator_procedure(callee.overload);
    }

    return procedure_of_declaration(callee.decl);
}

callee_parameters :: (callee: Callee) -> [..]*Declaration {
    if callee.overload {
        return procedure_parameters(operator_procedure(callee.overload));
    }

    return declaration_parameters(callee.decl);
}

callee_name :: (callee: Callee) -> string {
    return ifx callee.overload then operator_name(callee.overload) else callee.decl.name;
}

callee_doc_comment :: (callee: Callee) -> string {
    return ifx callee.overload then operator_doc_comment(callee.overload) else declaration_doc_comment(callee.decl);
}

add_declaration_callees :: (result: *[..]Callee, decls: []*Declaration) {
    for decls {
        array_add(result, {decl = it});
    }
}

callee_candidates :: (call: *Procedure_Call, base: Eval) -> [..]Callee {
    result: [..]Callee;
    result.allocator = temp;

    callee := call.procedure;
    if !callee {
        return result;
    }

    if callee.kind == .IDENTIFIER {
        ident := cast(*Identifier) callee;
        if base.ty {
            add_declaration_callees(*result, lookup_member(base, ident.name).decls);
        } else {
            add_declaration_callees(*result, declarations_named_by(ident, node_range(ident).start));
        }
    } else if is_operator_reference(callee) {
        add_operator_callees(*result, cast(*Operator_Overload) callee);
    } else {
        evaluated := eval_expression(callee);
        if evaluated.decl {
            array_add(*result, {decl = evaluated.decl});
        }
    }

    return result;
}

resolve_call :: (call: *Procedure_Call, base: Eval = {}) -> Call_Resolution {
    cacheable := !base.ty && is_cacheable_node(call);
    if cacheable {
        ok, cached := find_guarded(*context.server.call_cache, *context.server.provisional.calls, call);
        if ok {
            return cached;
        }
    }

    entry, ok := enter_guarded(*context.server.call_in_progress, call, cacheable);
    if !ok {
        return {};
    }

    result := resolve_call_uncached(call, base);
    leave_guarded(*context.server.call_in_progress, call, entry);

    if cacheable {
        stored := result;
        zero_array(*stored.candidates);
        array_copy(*stored.candidates, result.candidates,, analysis_allocator());
        store_guarded(*context.server.call_cache, *context.server.provisional.calls, call, stored, entry.truncations_before, result.best_proc == null);
    }

    return result;
}

resolve_call_uncached :: (call: *Procedure_Call, base: Eval, partial := false) -> Call_Resolution {
    result: Call_Resolution;
    result.candidates = callee_candidates(call, base);

    best_cost: Match_Cost;

    for candidate: result.candidates {
        proc := callee_procedure(candidate);
        if !proc {
            continue;
        }

        cost := call_cost(proc, call, partial);
        if !result.best_proc || compare_cost(cost, best_cost) < 0 {
            best_cost = cost;
            result.best = candidate;
            result.best_proc = proc;
        }
    }

    if result.best_proc {
        result.env = infer_call_env(result.best_proc, call);
        result.fits = best_cost.mismatches == 0;
    }

    return result;
}

Argument_Match :: struct {
    param: *Declaration;
    arg: *Node;
    arg_node: *Node;
    param_index: int;
}

procedure_parameters :: (proc: *Procedure) -> [..]*Declaration {
    return parameter_declarations(proc.arguments);
}

is_varargs_param :: (decl: *Declaration) -> bool {
    return is_spread(decl.type_inst);
}

has_varargs :: (params: []*Declaration) -> bool {
    return params.count > 0 && is_varargs_param(params[params.count - 1]);
}

parameter_arity :: (params: []*Declaration) -> required: int, varargs: bool {
    required := 0;
    varargs := false;

    for params {
        if is_varargs_param(it) {
            varargs = true;
        } else if !it.expression {
            required += 1;
        }
    }

    return required, varargs;
}

arity_fits :: (params: []*Declaration, count: int) -> bool {
    required, varargs := parameter_arity(params);
    return required <= count && (count <= params.count || varargs);
}

parameter_index_for_argument :: (params: []*Declaration, index: int, name := "") -> int {
    if name.count > 0 {
        for params {
            if it.name == name {
                return it_index;
            }
        }

        return -1;
    }

    if index < params.count {
        return index;
    }

    return ifx has_varargs(params) then params.count - 1 else -1;
}

parameter_type :: (param: *Declaration, env: *Poly_Env = null) -> *Ty {
    if !param.type_inst {
        return type_of_declaration(param).ty;
    }

    type := bound_type(param.type_inst, env, param.name);
    if !type {
        type = eval_type(param.type_inst, env);
    }

    if is_varargs_param(param) && type && type.kind == .ARRAY && type.elem {
        type = type.elem;
    }

    return type;
}

named_argument :: (arg: *Node) -> string, *Node {
    if arg && arg.kind == .BINARY_OPERATION {
        binary_op := cast(*Binary_Operation) arg;
        if binary_op.operation == .ASSIGN && binary_op.left && binary_op.left.kind == .IDENTIFIER {
            return binary_op.left.(*Identifier).name, binary_op.right;
        }
    }

    return "", arg;
}

match_arguments :: (proc: *Procedure, call: *Procedure_Call) -> [..]Argument_Match {
    return match_parameters(procedure_parameters(proc), call.arguments);
}

match_parameters :: (params: []*Declaration, arguments: []*Node) -> [..]Argument_Match {
    matches: [..]Argument_Match;
    matches.allocator = temp;

    positional := 0;

    for arg: arguments {
        name, value := named_argument(arg);

        if (value && value.kind == .DECLARATION) || arg.kind == .DECLARATION {
            continue;
        }

        index := next_parameter(params, *positional, name);
        if index < 0 {
            continue;
        }

        array_add(*matches, {params[index], value, arg, index});
    }

    return matches;
}

next_parameter :: (params: []*Declaration, positional: *int, name: string) -> int {
    index := parameter_index_for_argument(params, positional.*, name);
    if index >= 0 && !is_varargs_param(params[index]) {
        positional.* = index + 1;
    }

    return index;
}

parameter_index_at :: (params: []*Declaration, items: Call_Context, by_name := true) -> int {
    positional := 0;

    for items.names_before {
        next_parameter(params, *positional, it);
    }

    return parameter_index_for_argument(params, positional, ifx by_name then items.item_name else "");
}

shown_parameter_index :: (params: []*Declaration, items: Call_Context) -> int {
    index := parameter_index_at(params, items);
    if index < 0 && items.item_name.count > 0 {
        index = parameter_index_at(params, items, by_name=false);
    }

    return index;
}

contains_polymorphic :: (node: *Node) -> bool {
    return nodes_of_kind(node, *Polymorphic_Constant, .POLYMORPHIC_CONSTANT, limit=1).count > 0;
}

contains_restriction :: (node: *Node) -> bool {
    return find_node(node, *Polymorphic_Constant, cast(*void) null, (child: *Node, data: *void) -> bool {
        return child.kind == .POLYMORPHIC_CONSTANT && child.(*Polymorphic_Constant).restriction != null;
    }) != null;
}

restriction_type_list :: (restriction: *Node) -> []*Node, bool {
    list := restriction;

    if list.kind == .IDENTIFIER {
        decls := resolve_identifier_declarations(cast(*Identifier) list);
        if decls.count == 0 || !decls[0].const || !decls[0].expression {
            return [], false;
        }

        list = decls[0].expression;
    }

    if list.kind != .LITERAL || list.(*Literal).value_type != .ARRAY {
        return [], false;
    }

    return list.(*Literal).array_literal_info.elements, true;
}

has_interface_members :: (actual: *Ty, wanted: *Ty) -> bool {
    members: [..]Member;
    members.allocator = temp;
    collect_type_members(wanted, *members, 0, false);

    for members {
        member := lookup_member(value_of(actual), it.decl.name);
        if member.decls.count == 0 {
            return false;
        }

        expected := type_of_declaration(it.decl, it.env);
        found := type_of_declaration(member.decls[0], member.env);
        if !type_converts(expected.ty, found.ty) {
            return false;
        }
    }

    return true;
}

contains_unbound_polymorphic :: (type: *Ty) -> bool {
    inner := innermost_type(type);
    return inner && inner.kind == .POLYMORPHIC;
}

innermost_type :: (type: *Ty) -> *Ty {
    while type && (type.kind == .POINTER || type.kind == .ARRAY) && type.elem {
        type = type.elem;
    }

    return type;
}

passed_type :: (pattern: *Node, actual: *Ty) -> *Ty, address_taken: bool {
    if actual && actual.kind != .POINTER && is_unary_pointer(pattern) {
        return pointer_to(actual), true;
    }

    return actual, false;
}

dereferenced_argument :: (pattern: *Node, actual: *Ty, env: *Poly_Env = null) -> *Ty {
    if !pattern || !actual || actual.kind != .POINTER || !is_struct_or_union(actual.elem) || is_unary_pointer(pattern) {
        return actual;
    }

    if is_spread(pattern) {
        return actual;
    }

    if contains_polymorphic(pattern) {
        if pattern.kind == .POLYMORPHIC_CONSTANT && !pattern.(*Polymorphic_Constant).restriction {
            return actual;
        }

        return actual.elem;
    }

    expected := eval_type(pattern, env);
    if is_struct_or_union(expected) && same_type(expected, actual.elem) {
        return actual.elem;
    }

    return actual;
}

// Pattern can contain $T, we bind the type variables into env..
pattern_matches :: (pattern: *Node, actual: *Ty, env: *Poly_Env) -> bool {
    if !pattern || !actual {
        return true;
    }

    if actual.kind == .UNKNOWN {
        return true;
    }

    if pattern.kind == {
        case .POLYMORPHIC_CONSTANT;
            poly_constant := cast(*Polymorphic_Constant) pattern;
            poly_ident := polymorphic_identifier(poly_constant);
            if poly_ident {
                bind(env, poly_ident.name, type_value(actual));
            }

            if poly_constant.restriction {
                // $T/.[s64, s32] or $T/Scalar (Scalar :: Type.[float32, float64]): one of the listed types.
                listed, is_list := restriction_type_list(poly_constant.restriction);
                if is_list {
                    if actual.kind == .POLYMORPHIC {
                        return true;
                    }

                    for listed {
                        listed_type := eval_type(it, env);
                        if !listed_type || listed_type.kind == .UNKNOWN || listed_type_accepts(listed_type, actual) {
                            return true;
                        }
                    }

                    return false;
                }

                restriction := eval_type(poly_constant.restriction, env);
                if is_struct_or_union(restriction) && actual.kind != .POLYMORPHIC {
                    if poly_constant.restrictions_interface {
                        if actual.kind != .STRUCT && actual.kind != .UNION && actual.kind != .CONTEXT {
                            return false;
                        }

                        return has_interface_members(actual, restriction);
                    }

                    // The type itself or its polymorphic instance, e.g. $T/Table accepts Table(string, int).
                    return actual.kind == restriction.kind && actual.node == restriction.node;
                }
            }

            return true;

        case .UNARY_OPERATION;
            unary_op := cast(*Unary_Operation) pattern;
            if unary_op.operation == .POINTER {
                if actual.kind != .POINTER {
                    return actual.kind == .NULL;
                }

                return pattern_matches(unary_op.expression, actual.elem, env);
            }

            if unary_op.operation == .ELLIPSIS {
                if actual.kind == .ARRAY && unary_op.expression && unary_op.expression.kind == .POLYMORPHIC_CONSTANT {
                    return pattern_matches(unary_op.expression, actual.elem, env);
                }

                return pattern_matches(unary_op.expression, actual, env);
            }

        case .ARRAY_TYPE;
            array_type := cast(*Array_Type) pattern;
            if actual.kind != .ARRAY {
                return false;
            }

            if array_type.resizable && actual.array_kind != .DYNAMIC {
                return false;
            }

            if array_type.dimension && !count_matches(array_type.dimension, actual, env) {
                return false;
            }

            return pattern_matches(array_type.element_type, actual.elem, env);

        case .PROCEDURE_CALL;
            // Poly struct instance pattern: Table($K, $V)
            call := cast(*Procedure_Call) pattern;
            if !is_struct_or_union(actual) {
                return false;
            }

            callee := eval_type(call.procedure, env);
            if callee && callee.node && callee.node != actual.node {
                return false;
            }

            if actual.env {
                params := parameter_declarations(polymorphic_arguments_of(actual.node));

                for match: match_parameters(params, call.arguments) {
                    arg := match.arg;
                    bound := find_binding(actual.env, match.param.name);
                    if !arg || !bound {
                        continue;
                    }

                    if !bound.is_type && arg.kind == .POLYMORPHIC_CONSTANT {
                        poly_ident := polymorphic_identifier(arg);
                        if poly_ident {
                            bind(env, poly_ident.name, bound.*);
                        }

                        continue;
                    }

                    if contains_polymorphic(arg) {
                        if !pattern_matches(arg, bound.ty, env) {
                            return false;
                        }
                    } else if !same_binding(struct_argument_value(arg, env), bound.*) {
                        return false;
                    }
                }
            }

            return true;

        case .PROCEDURE;
            given := procedure_of_type(actual);
            if !given {
                return true;
            }

            expected := cast(*Procedure) pattern;

            expected_params := procedure_parameters(expected);
            given_params := procedure_parameters(given);
            for expected_params {
                if it_index >= given_params.count {
                    break;
                }

                if it.type_inst && contains_polymorphic(it.type_inst) {
                    pattern_matches(it.type_inst, parameter_type(given_params[it_index], actual.env), env);
                }
            }

            for expected.returns {
                if !it || !it.expression || !contains_polymorphic(it.expression) {
                    continue;
                }

                expression := it.expression;
                if expression.kind == .DECLARATION {
                    expression = expression.(*Declaration).type_inst;
                }

                pattern_matches(expression, return_type_of(given.returns, it_index, actual.env), env);
            }

            return true;

        case .IDENTIFIER;
            expected := eval_type(pattern, env);
            if !expected || expected.kind == .UNKNOWN || expected.kind == .POLYMORPHIC {
                return true;
            }

            return type_converts(expected, actual);
    }

    return true;
}

count_matches :: (dimension: *Node, actual: *Ty, env: *Poly_Env) -> bool {
    if actual.array_kind != .FIXED {
        return false;
    }

    poly_ident := polymorphic_identifier(dimension);
    if !poly_ident {
        wanted, wanted_known := constant_integer(dimension, env);
        count, count_known := fixed_array_count(actual);
        return !wanted_known || !count_known || wanted == count;
    }

    node := actual.dimension_node;
    count := value_of(ty_s64);
    if node && !(node.kind == .LITERAL && node.(*Literal).value_type == .ARRAY) {
        count.constant = node;
    }

    bind(env, poly_ident.name, count);
    return true;
}

infer_call_env :: (proc: *Procedure, call: *Procedure_Call, outer: *Poly_Env = null) -> *Poly_Env {
    env := New(Poly_Env,, result_allocator());

    for match: match_arguments(proc, call) {
        if !binds_from_argument(match.param) {
            continue;
        }

        bind_argument(env, match.param, eval_expression(match.arg, outer), match.arg);
    }

    return env;
}

binds_from_argument :: (param: *Declaration) -> bool {
    if is_type_parameter_decl(param) {
        return true;
    }

    return param.type_inst && (contains_polymorphic(param.type_inst) || is_generic_struct_pattern(param.type_inst));
}

is_polymorphic_procedure :: (proc: *Procedure) -> bool {
    for proc.arguments {
        param := unwrap_declaration(it);
        if param && binds_from_argument(param) {
            return true;
        }
    }

    return false;
}

is_type_type_parameter :: (param: *Declaration) -> bool {
    return is_type_parameter_decl(param) && is_type_type_node(param.type_inst);
}

bind_argument :: (env: *Poly_Env, param: *Declaration, arg_eval: Eval, arg: *Node = null) {

    if is_type_type_parameter(param) {
        if arg_eval.ty {
            bind(env, param.name, type_value(arg_eval.ty));
        }

        return;
    }

    if is_type_parameter_decl(param) {
        value := arg_eval;
        if !value.constant {
            value.constant = arg;
        }

        if value.ty || value.constant {
            bind(env, param.name, value);
        }

        return;
    }

    if !param.type_inst || !is_known(arg_eval) {
        return;
    }

    passed := ifx arg_eval.is_type then arg_eval.ty else dereferenced_argument(param.type_inst, arg_eval.ty, env);

    if !contains_polymorphic(param.type_inst) {
        if is_generic_struct_pattern(param.type_inst) {
            type := instantiate_generic_pattern(param.type_inst, passed);
            bind(env, param.name, value_of(ifx type then type else passed));
        }

        return;
    }

    if arg_eval.is_type {
        pattern_matches(param.type_inst, ty_type, env);
    } else {
        bind(env, param.name, value_of(passed));
        pattern_matches(param.type_inst, passed, env);
    }
}

instantiate_generic_pattern :: (pattern: *Node, actual: *Ty) -> *Ty {
    if !pattern || !actual {
        return null;
    }

    if is_unary_pointer(pattern) {
        if actual.kind != .POINTER {
            return null;
        }

        element := instantiate_generic_pattern(pattern.(*Unary_Operation).expression, actual.elem);
        return ifx element then pointer_to(element) else null;
    }

    if pattern.kind == .ARRAY_TYPE {
        array_type := cast(*Array_Type) pattern;
        if actual.kind != .ARRAY {
            return null;
        }

        element := instantiate_generic_pattern(array_type.element_type, actual.elem);
        if !element {
            return null;
        }

        return array_type_of(array_type, element);
    }

    if !is_struct_or_union(actual) {
        return null;
    }

    return actual;
}

is_generic_struct_pattern :: (node: *Node) -> bool {
    current := node;

    while current {
        if is_unary_pointer(current) {
            current = current.(*Unary_Operation).expression;
        } else if current.kind == .ARRAY_TYPE {
            current = current.(*Array_Type).element_type;
        } else {
            break;
        }
    }

    is_name := current && (current.kind == .IDENTIFIER || (current.kind == .BINARY_OPERATION && current.(*Binary_Operation).operation == .DOT && current.(*Binary_Operation).right && current.(*Binary_Operation).right.kind == .IDENTIFIER));
    if !is_name {
        return false;
    }

    type := eval_type(current);
    if !type || type.env || !is_struct_or_union(type) {
        return false;
    }

    return polymorphic_arguments_of(type.node).count > 0;
}

struct_argument_value :: (arg: *Node, env: *Poly_Env) -> Eval {
    value := eval_expression(arg, env);

    if !value.is_type && !value.constant {
        value.constant = arg;
    }

    return value;
}

call_return_value :: (call: *Procedure_Call, index: int, env: *Poly_Env) -> Eval {
    callee := eval_expression(call.procedure, env);
    return call_value_for_callee(callee, call, index, env, {});
}

call_value_for_callee :: (callee: Eval, call: *Procedure_Call, index: int, env: *Poly_Env, base: Eval) -> Eval {
    if !callee.ty {
        return unknown_eval();
    }

    if callee.is_type {
        type := callee.ty;
        if is_struct_or_union(type) {
            params := parameter_declarations(polymorphic_arguments_of(type.node));
            if params.count > 0 {
                instance := copy_ty(type);
                instance_env := New(Poly_Env,, result_allocator());

                for match: match_parameters(params, call.arguments) {
                    bind(instance_env, match.param.name, struct_argument_value(match.arg, env));
                }

                instance.env = instance_env;
                return type_value(instance, callee.decl);
            }
        }

        return callee;
    }

    if callee.decl && is_builtin_declaration(callee.decl) {
        name := callee.decl.name;
        if name == "type_of" && call.arguments.count > 0 {
            argument := eval_expression(call.arguments[0], env);
            if argument.is_type {
                return type_value(ty_type);
            }

            return type_value(argument.ty);
        }

        if name == "type_info" && call.arguments.count > 0 {
            argument := eval_expression(call.arguments[0], env);
            info_name := "Type_Info";
            type := argument.ty;
            if type && type.kind == .POLYMORPHIC && type.elem {
                type = type.elem;
            }

            if type {
                if type.kind == {
                    case .ENUM;      info_name = "Type_Info_Enum";
                    case .STRUCT;    info_name = "Type_Info_Struct";
                    case .UNION;     info_name = "Type_Info_Struct";
                    case .POINTER;   info_name = "Type_Info_Pointer";
                    case .ARRAY;     info_name = "Type_Info_Array";
                    case .PROCEDURE; info_name = "Type_Info_Procedure";
                    case .INTEGER;   info_name = "Type_Info_Integer";
                    case .FLOAT;     info_name = "Type_Info_Float";
                    case .STRING;    info_name = "Type_Info_String";
                }
            }

            info := named_type_by_name(info_name);
            if info && info.kind != .UNKNOWN {
                return value_of(pointer_to(info));
            }
        }
    }

    resolution: Call_Resolution;

    named := callee.decl && call.procedure && call.procedure.kind == .IDENTIFIER;
    if callee.ty.kind == .PROCEDURE && (named || is_operator_reference(call.procedure)) {
        resolution = resolve_call(call, base);
    }

    proc: *Procedure;
    call_env: *Poly_Env;

    if resolution.best_proc {
        proc = resolution.best_proc;
        call_env = resolution.env;
    } else {
        proc = procedure_of_type(callee.ty);
    }

    if !proc {
        return unknown_eval();
    }

    if !call_env || env || callee.ty.env {
        call_env = infer_call_env(proc, call, env);
        call_env.parent = callee.ty.env;
    }

    if index >= proc.returns.count {
        return value_of(ty_void);
    }

    constant, found := macro_constant_value(proc, call, call_env, env);
    if found {
        return constant;
    }

    return value_of(return_type_of(proc.returns, index, call_env));
}

return_type_of :: (returns: []*Return_Value, index: int, env: *Poly_Env = null) -> *Ty {
    if index < 0 || index >= returns.count || !returns[index] {
        return null;
    }

    expression := returns[index].expression;
    if expression && expression.kind == .DECLARATION {
        return type_of_declaration(cast(*Declaration) expression, env).ty;
    }

    return eval_type(expression, env);
}

expected_type_of :: (node: *Node) -> Eval {
    parent := node.parent;
    if !parent {
        return unknown_eval();
    }

    if parent.kind == {
        case .DECLARATION;
            decl := cast(*Declaration) parent;
            if node == decl.expression && decl.type_inst {
                return value_of(eval_type(decl.type_inst));
            }

        case .BINARY_OPERATION;
            binary_op := cast(*Binary_Operation) parent;
            if binary_op.operation == .LOGICAL_AND || binary_op.operation == .LOGICAL_OR {
                return value_of(ty_bool);
            }

            if node == binary_op.right && binary_op.left {
                if binary_op.operation == .ASSIGN && binary_op.parent && binary_op.parent.kind == .PROCEDURE_CALL {
                    if array_find(binary_op.parent.(*Procedure_Call).context_changes, parent) {
                        name := named_argument(parent);
                        return value_of(member_value(value_of(context_type_of(node)), name).ty);
                    }

                    return expected_type_of_argument(cast(*Procedure_Call) binary_op.parent, binary_op);
                }

                if binary_op.operation != .DOT {
                    left := eval_expression(binary_op.left);
                    if is_known(left) {
                        return value_of(left.ty);
                    }
                }
            }

            if node == binary_op.left && binary_op.right && binary_op.operation != .DOT {
                right := eval_expression(binary_op.right);
                if is_known(right) {
                    return value_of(right.ty);
                }
            }

            // (.A | .B), both sides are inferred so we use context of the whole expression
            if binary_op.operation == .PIPE || binary_op.operation == .BITWISE_AND || binary_op.operation == .BITWISE_XOR || binary_op.operation == .IS_EQUAL || binary_op.operation == .IS_NOT_EQUAL {
                return expected_type_of(binary_op);
            }

        case .PROCEDURE_CALL;
            call := cast(*Procedure_Call) parent;
            if node == call.procedure {
                return unknown_eval();
            }

            return expected_type_of_argument(call, node);

        case .RETURN;
            _return := cast(*Return) parent;
            index := 0;

            for _return.returns {
                if it == node {
                    index = it_index;
                }
            }

            proc := returned_procedure(_return);
            if proc && index < proc.returns.count {
                return value_of(return_type_of(proc.returns, index));
            }

        // .TAG ,, member: T; of a tagged union
        case .TAGGED_UNION_BINDING;
            block := parent.parent;
            _union := ifx block then block.parent else null;
            if node == parent.(*Tagged_Union_Binding).tag && _union && _union.kind == .UNION {
                return tag_type(cast(*Union) _union);
            }

        // Places that take a scope: defer,scope(s), push_context,defer_pop(s), #insert,scope(s), #scope_bind(s)(...), #scope_make(s)
        case .DEFER;
            if node == parent.(*Defer).scope {
                return value_of(ty_scope);
            }

        case .PUSH_CONTEXT;
            if node == parent.(*Push_Context).defer_pop_scope {
                return value_of(ty_scope);
            }

        case .DIRECTIVE_INSERT;
            if node == parent.(*Directive_Insert).scope {
                return value_of(ty_scope);
            }

        case .DIRECTIVE_BIND_SCOPE;
            if node == parent.(*Directive_Bind_Scope).scope {
                return value_of(ty_scope);
            }

        case .DIRECTIVE_GET_SCOPE;
            if parent.(*Directive_Get_Scope).scope_kind == .MAKE {
                return value_of(ty_scope);
            }

        case .CASE;
            _case := cast(*Case) parent;
            if node == _case.expression {
                switch_if := enclosing_switch(_case);
                subject_type := ifx switch_if then switch_subject_type(switch_if) else unknown_eval();
                if is_known(subject_type) {
                    return subject_type;
                }
            }

        case .LITERAL;
            literal := cast(*Literal) parent;
            if literal.value_type == .STRUCT {
                // Positional struct literal member
                index := -1;

                for literal.struct_literal_info.body {
                    if it == node {
                        index = it_index;
                    }
                }

                if index >= 0 {
                    literal_type := eval_expression(literal);
                    if is_known(literal_type) {
                        fields := struct_fields(literal_type.ty);
                        if index < fields.count {
                            return value_of(type_of_declaration(fields[index].decl, fields[index].env).ty);
                        }
                    }
                }
            } else if literal.value_type == .ARRAY {
                if literal.array_literal_info.element_type {
                    return value_of(eval_type(literal.array_literal_info.element_type));
                }

                outer := expected_type_of(literal);
                if is_known(outer) && outer.ty.kind == .ARRAY && outer.ty.elem {
                    return value_of(outer.ty.elem);
                }
            }

        case .IF;
            _if := cast(*If) parent;
            if node == _if.condition && _if.if_kind != .SWITCH {
                return value_of(ty_bool);
            }

            if _if.if_kind == .IFX && (node == _if._then || node == _if._else) {
                outer := expected_type_of(parent);
                if is_known(outer) {
                    return outer;
                }

                other := ifx node == _if._then then _if._else else _if._then;
                if other && !(other.kind == .UNARY_OPERATION && other.(*Unary_Operation).operation == .DOT) {
                    evaluated := eval_expression(other);
                    if is_known(evaluated) {
                        return value_of(evaluated.ty);
                    }
                }
            }

        case .COMMA_SEPARATED_EXPRESSION;
            comma := cast(*Comma_Separated_Expression) parent;
            if comma.members.count == 1 {
                return expected_type_of(parent);
            }

        case .WHILE;
            if node == parent.(*While).expression {
                return value_of(ty_bool);
            }

        case .UNARY_OPERATION;
            unary_op := cast(*Unary_Operation) parent;
            if unary_op.operation == .NEGATE {
                return value_of(ty_bool);
            }

            if unary_op.operation == .MINUS || unary_op.operation == .PLUS {
                return expected_type_of(parent);
            }

        case .CAST;
            _cast := cast(*Cast) parent;
            if node == _cast.expression && _cast.cast_expression && !_cast.auto {
                type := eval_type(_cast.cast_expression);
                if type && type.kind != .UNKNOWN {
                    return value_of(type);
                }
            }

        case .ARRAY_SUBSCRIPT;
            subscript := cast(*Array_Subscript) parent;
            if node == subscript.subscript {
                return value_of(ty_s64);
            }
    }

    return unknown_eval();
}

tag_type :: (_union: *Union) -> Eval {
    tag := unwrap_declaration(_union.tag);
    return value_of(ifx tag then type_of_declaration(tag).ty else eval_type(_union.tag));
}

enclosing_switch :: (_case: *Case) -> *If {
    current := _case.parent;

    while current {
        if current.kind == .IF {
            _if := cast(*If) current;
            if _if.if_kind == .SWITCH {
                return _if;
            }
        }

        if current.kind == .PROCEDURE {
            return null;
        }

        current = current.parent;
    }

    return null;
}

switch_subject_type :: (_if: *If) -> Eval {
    evaluated := eval_expression(switch_subject(_if));
    return ifx is_known(evaluated) then value_of(evaluated.ty) else unknown_eval();
}

switch_subject :: (_if: *If) -> *Node {
    condition := _if.condition;

    while condition && condition.kind == .BINARY_OPERATION {
        binary_op := cast(*Binary_Operation) condition;
        if !binary_op.right {
            return binary_op.left;
        }

        condition = binary_op.right;
    }

    return null;
}

expected_type_of_argument :: (call: *Procedure_Call, arg: *Node) -> Eval {
    resolution := resolve_call(call);
    if !resolution.best_proc {
        return expected_type_of_struct_argument(call, arg);
    }

    return argument_parameter_type(procedure_parameters(resolution.best_proc), call, arg, resolution.env);
}

argument_parameter_type :: (params: []*Declaration, call: *Procedure_Call, arg: *Node, env: *Poly_Env = null) -> Eval {
    for match: match_parameters(params, call.arguments) {
        if match.arg_node == arg || match.arg == arg {
            return value_of(parameter_type(match.param, env));
        }
    }

    return unknown_eval();
}

expected_type_of_struct_argument :: (call: *Procedure_Call, arg: *Node) -> Eval {
    return argument_parameter_type(call_parameters(call), call, arg);
}

struct_fields :: (type: *Ty) -> [..]Member {
    result: [..]Member;
    result.allocator = temp;

    struct_type := literal_fields_struct(type);
    scope := ifx struct_type then type_scopes(struct_type) else null;
    if !scope {
        return result;
    }

    for scope.decls {
        if !it.const {
            array_add(*result, {it, struct_type.env});
        }
    }

    return result;
}

// Display

type_to_string :: (type: *Ty, depth := 0) -> string {
    if !type {
        return "?";
    }

    if depth > 8 {
        return "...";
    }

    if type.distinct && type.name {
        return type.name;
    }

    if type.kind == {
        case .UNKNOWN; return "?";
        case .POINTER; return tprint("*%", type_to_string(type.elem, depth + 1));

        case .ARRAY;
            if type.array_kind == {
                case .VIEW;    return tprint("[] %", type_to_string(type.elem, depth + 1));
                case .DYNAMIC; return tprint("[..] %", type_to_string(type.elem, depth + 1));
                case .FIXED;   return tprint("[%] %", type.dimension, type_to_string(type.elem, depth + 1));
            }

        case .STRUCT; #through;
        case .UNION; #through;
        case .ENUM;
            name := type.name;
            if name.count == 0 {
                if type.kind == .STRUCT {
                    name = "struct";
                } else if type.kind == .UNION {
                    name = "union";
                } else {
                    name = "enum";
                }
            }

            if type.env && type.env.bindings.count > 0 {
                poly_args := polymorphic_arguments_of(type.node);
                if poly_args.count > 0 {
                    builder: String_Builder;
                    builder.allocator = temp;
                    append(*builder, name);
                    append(*builder, "(");

                    first := true;

                    for poly_args {
                        parameter := unwrap_declaration(it);
                        if !parameter {
                            continue;
                        }

                        binding := find_binding(type.env, parameter.name);
                        if !binding {
                            continue;
                        }

                        if !first {
                            append(*builder, ", ");
                        }

                        first = false;
                        append(*builder, binding_text(binding.*, depth + 1));
                    }

                    append(*builder, ")");
                    return builder_to_string(*builder,, temp);
                }
            }

            return name;

        case .PROCEDURE;
            if is_procedure_type_alias(type) {
                return type.name;
            }

            proc := procedure_of_type(type);
            if proc {
                return procedure_signature_text(proc, type.env);
            }

            return "procedure";

        case .MODULE;
            return tprint("module %", type.name);

        case .POLYMORPHIC;
            return type.name;

        case .CONTEXT;
            return "Context";
    }

    return type.name;
}

is_procedure_type_alias :: (type: *Ty) -> bool {
    return type.kind == .PROCEDURE && type.decl && type.decl.expression && type.decl.expression.kind == .DIRECTIVE_TYPE;
}

constant_text :: (node: *Node) -> string {
    return collapse_whitespace(node_text(file_of_node(node), node));
}

binding_text :: (binding: Eval, depth := 0) -> string {
    if !binding.is_type && binding.constant {
        return constant_text(binding.constant);
    }

    return eval_to_string(binding, depth);
}

eval_to_string :: (evaluated: Eval, depth := 0) -> string {
    return type_to_string(evaluated.ty, depth);
}

// Signatures

procedure_signature_text :: (proc: *Procedure, env: *Poly_Env = null, prefix_length := 0, wrap := false) -> string {
    file := file_of_node(proc);
    if !file {
        return "(...)";
    }

    return signature_text(file, proc.arguments, proc, env, wrap=wrap, wrapped_prefix_length=prefix_length);
}

signature_text :: (file: *Source_File, arguments: []*Node, proc: *Procedure, env: *Poly_Env, prefix := "", ranges: *[..]Signature_Parameter = null, wrap := false, wrapped_prefix_length := 0) -> string {
    parameters := signature_items(file, arguments, env);

    returns: String_Builder;
    returns.allocator = temp;

    if proc {
        append_returns(*returns, file, proc, env);
    }

    return items_text(tprint("%(", prefix), parameters, tprint(")%", builder_to_string(*returns,, temp)), ranges, wrap, wrapped_prefix_length);
}

items_text :: (open: string, items: []Signature_Item, close: string, ranges: *[..]Signature_Parameter, wrap: bool, wrapped_prefix_length := 0) -> string {
    first_range := ifx ranges then ranges.count else 0;

    build :: (one_per_line: bool) -> string #expand {
        if ranges {
            ranges.count = first_range;
        }

        builder: String_Builder;
        builder.allocator = temp;
        append_items(*builder, open, items, close, ranges, one_per_line);
        return builder_to_string(*builder,, temp);
    }

    text := build(false);
    if wrap && should_wrap(wrapped_prefix_length + text.count, items.count) {
        text = build(true);
    }

    return text;
}

// Longer signatures have one parameter per line
SIGNATURE_WRAP_WIDTH :: 80;

// @TODO: Is this ok?? I dont like we have to wrap in the first place...
should_wrap :: (signature_length: int, item_count: int) -> bool {
    return item_count > 1 && signature_length > SIGNATURE_WRAP_WIDTH;
}

Signature_Item :: struct {
    text: string;
    name: string;
}

signature_items :: (file: *Source_File, arguments: []*Node, env: *Poly_Env) -> [..]Signature_Item {
    items: [..]Signature_Item;
    items.allocator = temp;

    for arg: arguments {
        param := unwrap_declaration(arg);
        array_add(*items, {parameter_text(file, arg, param, env), ifx param then param.name else ""});
    }

    return items;
}

append_items :: (builder: *String_Builder, open: string, items: []Signature_Item, close: string, ranges: *[..]Signature_Parameter, one_per_line: bool) {
    append(builder, open);

    for items {
        if it_index > 0 {
            append(builder, ifx one_per_line then "," else ", ");
        }

        if one_per_line {
            append(builder, "\n    ");
        }

        start := builder_string_length(builder);
        append(builder, it.text);

        if ranges {
            array_add(ranges, {start, start + it.text.count});
        }
    }

    if one_per_line && items.count > 0 {
        append(builder, "\n");
    }

    append(builder, close);
}

parameter_text :: (file: *Source_File, arg: *Node, param: *Declaration, env: *Poly_Env) -> string {
    if env {
        // Procedure types like (Key_Type) -> u32 have only the types.
        type_node := ifx param then param.type_inst else arg;
        specialized := specialized_node_text(file, arg, type_node, env, ifx param then param.name else "");
        if specialized.count > 0 {
            return specialized;
        }
    }

    text := collapse_whitespace(node_text(file, arg));
    if text.count > 0 {
        return text;
    }

    return ifx param then param.name else "?";
}

append_returns :: (builder: *String_Builder, file: *Source_File, proc: *Procedure, env: *Poly_Env) {
    if proc.returns.count == 0 {
        return;
    }

    append(builder, " -> ");

    returns: [..]string;
    returns.allocator = temp;

    for proc.returns {
        array_add(*returns, return_value_text(file, it, env));
    }

    joined := join(..returns, separator=", ",, temp);
    if proc.returns_surrounded_with_parens || proc.returns.count > 1 && contains(joined, ":") {
        print_to_builder(builder, "(%)", joined);
    } else {
        append(builder, joined);
    }
}

procedure_directives_text :: (proc: *Procedure) -> string {
    file := file_of_node(proc);
    if !file {
        return "";
    }

    header_end := Position.{proc.header_location.l1, proc.header_location.c1};
    index := token_index_at(file, header_end);
    if index < 0 || token_start(*file.tokens[index]) < header_end {
        index += 1;
    }

    modify_start, modify_end: Position;
    if proc.modify_block {
        modify := node_range(proc.modify_block);
        modify_start, modify_end = modify.start, modify.end;
    }

    parts: [..]string;
    parts.allocator = temp;
    last_line := -1;

    while index < file.tokens.count {
        token := *file.tokens[index];
        if proc.modify_block && token_start(token) == modify_start {
            array_add(*parts, "{...}");

            while index < file.tokens.count && token_start(*file.tokens[index]) < modify_end {
                index += 1;
            }

            last_line = modify_end.line;
            continue;
        }

        is_argument := (token.kind == .IDENTIFIER || token.kind == .STRING) && parts.count > 0 && token.l0 == last_line;
        if token.kind != .DIRECTIVE && !is_argument {
            break;
        }

        array_add(*parts, range_text(file, token_range(token)));
        last_line = token.l1;
        index += 1;
    }

    return join(..parts, separator=" ",, temp);
}

with_directives :: (signature: string, proc: *Procedure) -> string {
    directives := procedure_directives_text(proc);
    return ifx directives.count > 0 then tprint("% %", signature, directives) else signature;
}

return_value_text :: (file: *Source_File, return_value: *Return_Value, env: *Poly_Env = null) -> string {
    text := collapse_whitespace(node_text(file, return_value));
    outer: *Node = return_value;
    if text.count == 0 && return_value.expression {
        text = collapse_whitespace(node_text(file, return_value.expression));
        outer = return_value.expression;
    }

    if env && return_value.expression {
        type_node := return_value.expression;
        if type_node.kind == .DECLARATION {
            type_node = type_node.(*Declaration).type_inst;
        }

        specialized := specialized_node_text(file, outer, type_node, env);
        if specialized.count > 0 {
            text = specialized;
        }
    }

    if return_value.must {
        text = tprint("% #must", text);
    }

    return text;
}

specialized_node_text :: (file: *Source_File, outer: *Node, type_node: *Node, env: *Poly_Env, param_name := "") -> string {
    if !file || !outer || !type_node {
        return "";
    }

    // ..T keeps the dots, only T is bound
    if is_spread(type_node) {
        type_node = type_node.(*Unary_Operation).expression;
    }

    type := bound_type(type_node, env, param_name);
    if !type {
        return "";
    }

    outer_start := position_to_offset(file, node_range(outer).start);
    outer_end := position_to_offset(file, node_range(outer).end);
    type_start := position_to_offset(file, node_range(type_node).start);
    type_end := position_to_offset(file, node_range(type_node).end);
    if type_start < outer_start || type_end > outer_end || type_end <= type_start {
        return "";
    }

    before := slice(file.text, outer_start, type_start - outer_start);
    after := slice(file.text, type_end, outer_end - type_end);
    return collapse_whitespace(tprint("%1%2%3", before, type_to_string(type), after));
}

bound_type :: (type_node: *Node, env: *Poly_Env, param_name := "") -> *Ty {
    if !type_node || !env || env.bindings.count == 0 {
        return null;
    }

    if param_name.count > 0 && is_generic_struct_pattern(type_node) {
        binding := find_binding(env, param_name);
        if !binding || binding.is_type || !is_known(binding.*) {
            return null;
        }

        return binding.ty;
    }

    uses_bindings := find_node(type_node, *Node, env, (node: *Node, env: *Poly_Env) -> bool {
        return node.kind == .POLYMORPHIC_CONSTANT || (node.kind == .IDENTIFIER && find_binding(env, node.(*Identifier).name) != null);
    });

    if !uses_bindings {
        return null;
    }

    type := eval_type(type_node, env);
    inner := innermost_type(type);
    if !inner || inner.kind == .UNKNOWN || inner.kind == .POLYMORPHIC {
        return null;
    }

    return type;
}

collapse_whitespace :: (text: string) -> string {
    if text.count == 0 {
        return "";
    }

    needs_work := false;

    for i: 0..text.count-1 {
        char := text[i];
        if char == #char "\n" || char == #char "\r" || char == #char "\t" {
            needs_work = true;
            break;
        }

        if char == #char " " && i + 1 < text.count && text[i+1] == #char " " {
            needs_work = true;
            break;
        }
    }

    if !needs_work {
        return trim(text);
    }

    result := talloc_string(text.count);
    count := 0;
    last_space := false;

    for i: 0..text.count-1 {
        char := text[i];
        if char == #char "\n" || char == #char "\r" || char == #char "\t" || char == #char " " {
            if !last_space {
                result[count] = #char " ";
                count += 1;
            }

            last_space = true;
            continue;
        }

        last_space = false;
        result[count] = char;
        count += 1;
    }

    result.count = count;
    return trim(result);
}
