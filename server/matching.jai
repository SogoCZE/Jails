Match_Cost :: struct {
    mismatches: s32;

    packed_varargs: s32;
    polymorphic_params: s32;
    conversions: s32;
    base_conversions: s32;
    integer_to_float: s32;
    literal_bits: s32;

    unrestricted_params: s32;
}

compare_cost :: (a: Match_Cost, b: Match_Cost) -> int {
    #insert -> string {
        builder: String_Builder;
        for type_info(Match_Cost).members {
            print_to_builder(*builder, "if a.% != b.% return ifx a.% < b.% then -1 else 1;\n", it.name, it.name, it.name, it.name);
        }

        append(*builder, "return 0;\n");
        return builder_to_string(*builder);
    }
}

add_cost :: (total: *Match_Cost, cost: Match_Cost) {
    #insert -> string {
        builder: String_Builder;
        for type_info(Match_Cost).members {
            print_to_builder(*builder, "total.% += cost.%;\n", it.name, it.name);
        }

        return builder_to_string(*builder);
    }
}

is_free :: (cost: Match_Cost) -> bool {
    return compare_cost(cost, {}) == 0;
}

// Unknown types fit we never reject an overload for what we cant evaluate...
argument_cost :: (wanted: *Ty, given: Eval, node: *Node = null) -> ok: bool, Match_Cost {
    cost: Match_Cost;
    actual := given.ty;

    if !wanted || !actual || wanted.kind == .UNKNOWN || actual.kind == .UNKNOWN || wanted.kind == .POLYMORPHIC || actual.kind == .POLYMORPHIC {
        return true, cost;
    }

    if wanted.kind == .TYPE {
        return given.is_type || actual.kind == .TYPE, cost;
    }

    if wanted == actual {
        return true, cost;
    }

    if wanted.kind == .ANY || wanted.kind == .CODE {
        cost.conversions = 1;
        return true, cost;
    }

    if wanted.distinct != actual.distinct && !given.untyped && actual.kind != .NULL {
        return false, cost;
    }

    if is_number_type(wanted) && is_number_type(actual) {
        ok, cost := number_cost(wanted, given, node);
        return ok, cost;
    }

    if wanted.kind == {
        case .ENUM;
            if actual.kind == .ENUM {
                return wanted.node == actual.node, cost;
            }

            cost.conversions = 1;
            return given.untyped && actual.kind == .INTEGER, cost;

        case .POINTER;
            if actual.kind == .NULL {
                cost.conversions = 1;
                return true, cost;
            }

            if actual.kind == .STRING {
                // A string literal is a *u8.
                cost.conversions = 1;
                return is_string_literal(node) && is_8_bit_number(wanted.elem), cost;
            }

            if actual.kind != .POINTER {
                return false, cost;
            }

            if same_type(wanted.elem, actual.elem) {
                return true, cost;
            }

            // Any pointer to *void and back
            if is_void_type(wanted.elem) || is_void_type(actual.elem) {
                cost.conversions = 1;
                return true, cost;
            }

            // *Derived to *Base
            cost.base_conversions = 1;
            return converts_through_as(actual.elem, wanted.elem), cost;

        case .STRUCT; #through;
        case .UNION;
            if actual.kind == .POINTER && actual.elem && same_type(wanted, actual.elem) {
                // A pointer dereferences automatically, one level
                cost.conversions = 1;
                return true, cost;
            }

            if same_type(wanted, actual) {
                return true, cost;
            }

            cost.base_conversions = 1;
            return converts_through_as(actual, wanted), cost;

        case .ARRAY;
            if actual.kind != .ARRAY || !same_type(wanted.elem, actual.elem) {
                return false, cost;
            }

            if wanted.array_kind == actual.array_kind {
                return wanted.array_kind != .FIXED || same_array_count(wanted, actual), cost;
            }

            // [N]T and [..]T to []T, nothing else
            cost.conversions = 1;
            return wanted.array_kind == .VIEW, cost;

        case .INTEGER;
            // A one-character string literal is a u8.
            cost.conversions = 1;
            return actual.kind == .STRING && wanted.size == 1 && !wanted.signed && is_string_literal(node, 1), cost;

        case .PROCEDURE;
            return actual.kind == .NULL || same_type(wanted, actual), cost;

        case .SCOPE;
            return actual.kind == .SCOPE || actual.kind == .NULL, cost;
    }

    return wanted.kind == actual.kind, cost;
}

number_cost :: (wanted: *Ty, given: Eval, node: *Node) -> ok: bool, Match_Cost {
    cost: Match_Cost;
    actual := given.ty;

    if same_type(wanted, actual) {
        return true, cost;
    }

    if given.untyped {
        if wanted.kind == .INTEGER {
            if actual.kind == .FLOAT {
                return false, cost;
            }

            value, known := constant_integer(node);
            if known && !integer_fits(wanted, value) {
                return false, cost;
            }
        } else if actual.kind == .FLOAT && actual.size > wanted.size {
            return false, cost; // A float64 literal (8 or more digits) doesnt fit into float32
        }

        if wanted.kind == .FLOAT && actual.kind == .INTEGER {
            cost.integer_to_float = 1;
        }

        literal_bits := ifx actual.kind == .FLOAT then actual.size * 8 else 0;
        cost.literal_bits = cast(s32) max(0, wanted.size * 8 - literal_bits);
        return true, cost;
    }

    cost.conversions = 1;

    if wanted.kind != actual.kind || wanted.size < actual.size {
        return false, cost;
    }

    if wanted.kind == .INTEGER && wanted.signed != actual.signed {
        return wanted.signed && wanted.size > actual.size, cost;
    }

    return true, cost;
}

integer_fits :: (type: *Ty, value: int) -> bool {
    if type.size >= 8 {
        return type.signed || value >= 0;
    }

    bits := type.size * 8;
    if type.signed {
        limit := 1 << (bits - 1);
        return value >= -limit && value < limit;
    }

    return value >= 0 && value < 1 << bits;
}

is_string_literal :: (node: *Node, count := -1) -> bool {
    if !node || node.kind != .LITERAL || node.(*Literal).value_type != .STRING {
        return false;
    }

    return count < 0 || node.(*Literal)._string.count == count;
}

is_void_type :: (type: *Ty) -> bool {
    return type && type.kind == .VOID;
}

is_8_bit_number :: (type: *Ty) -> bool {
    return is_number_type(type) && type.size == 1;
}

converts_through_as :: (given: *Ty, wanted: *Ty, depth := 0) -> bool {
    if !given || !is_struct_or_union(given) || !given.node || depth > 8 {
        return false;
    }

    block := type_body_block(given.node);
    if !block {
        return false;
    }

    as_members: [..]*Declaration;
    as_members.allocator = temp;
    add_as_members(block.members, *as_members);

    for as_members {
        member_type := type_of_declaration(it, given.env).ty;
        if same_type(member_type, wanted) || converts_through_as(member_type, wanted, depth + 1) {
            return true;
        }
    }

    return false;
}

// #as base: Base, #as using base: Base and using #as base: Base
add_as_members :: (members: []*Node, result: *[..]*Declaration) {
    for member: members {
        if !member {
            continue;
        }

        if is_compile_time_if(member) {
            for static_if_branches(cast(*If) member) {
                if it.active {
                    add_as_members(it.nodes, result);
                }
            }

            continue;
        }

        directive := ifx member.kind == .USING then member.(*Using).expression else member;
        if directive && directive.kind == .DIRECTIVE_AS {
            decl := unwrap_declaration(directive);
            if decl {
                array_add(result, decl);
            }
        }
    }
}

same_array_count :: (left: *Ty, right: *Ty) -> bool {
    left_count, left_known := fixed_array_count(left);
    right_count, right_known := fixed_array_count(right);
    return !left_known || !right_known || left_count == right_count;
}

same_binding :: (left: Eval, right: Eval) -> bool {
    if left.is_type != right.is_type {
        return true;
    }

    if left.is_type {
        certain := is_known(left) && is_known(right) && !contains_unbound_polymorphic(left.ty) && !contains_unbound_polymorphic(right.ty);
        return !certain || same_type(left.ty, right.ty);
    }

    left_value, left_known := constant_integer(left.constant);
    right_value, right_known := constant_integer(right.constant);
    return !left_known || !right_known || left_value == right_value;
}

// Holder(int) and Holder(string)
same_struct_arguments :: (left: *Ty, right: *Ty) -> bool {
    if !left.env || !right.env {
        return true;
    }

    for parameter_declarations(polymorphic_arguments_of(left.node)) {
        left_value := find_binding(left.env, it.name);
        right_value := find_binding(right.env, it.name);
        if left_value && right_value && !same_binding(left_value.*, right_value.*) {
            return false;
        }
    }

    return true;
}

same_type :: (left: *Ty, right: *Ty) -> bool {
    if left == right {
        return true;
    }

    if !left || !right || left.kind != right.kind || left.distinct != right.distinct {
        return false;
    }

    if left.kind == {
        case .INTEGER; #through;
        case .FLOAT;
            return left.size == right.size && left.signed == right.signed;

        case .POINTER;
            return same_type(left.elem, right.elem);

        case .ARRAY;
            if left.array_kind != right.array_kind || (left.array_kind == .FIXED && !same_array_count(left, right)) {
                return false;
            }

            return same_type(left.elem, right.elem);

        case .STRUCT; #through;
        case .UNION;
            return left.node == right.node && same_struct_arguments(left, right);

        case .ENUM;
            return left.node == right.node;

        case .PROCEDURE;
            return same_signature(procedure_of_type(left), left.env, procedure_of_type(right), right.env);
    }

    return true;
}

same_signature :: (left: *Procedure, left_env: *Poly_Env, right: *Procedure, right_env: *Poly_Env) -> bool {
    if !left || !right {
        return true;
    }

    if left.returns.count != right.returns.count || left.arguments.count != right.arguments.count {
        return false;
    }

    entry, ok := enter_guarded(*context.server.scope_in_progress, cast(*Node) left, false);
    if !ok {
        return true;
    }

    defer leave_guarded(*context.server.scope_in_progress, cast(*Node) left, entry);

    for left.arguments {
        left_type := argument_type_of(it, left_env);
        right_type := argument_type_of(right.arguments[it_index], right_env);
        if !same_binding(type_value(left_type), type_value(right_type)) {
            return false;
        }
    }

    for left.returns {
        left_type := return_type_of(left.returns, it_index, left_env);
        right_type := return_type_of(right.returns, it_index, right_env);
        if !same_binding(type_value(left_type), type_value(right_type)) {
            return false;
        }
    }

    return true;
}

type_converts :: (wanted: *Ty, given: *Ty) -> bool {
    ok := argument_cost(wanted, value_of(given));
    return ok;
}

listed_type_accepts :: (listed: *Ty, given: *Ty) -> bool {
    if listed && (listed.kind == .ANY || listed.kind == .CODE) {
        return given && given.kind == listed.kind;
    }

    return type_converts(listed, given);
}

call_cost :: (proc: *Procedure, call: *Procedure_Call, partial := false) -> Match_Cost {
    cost: Match_Cost;
    params := procedure_parameters(proc);
    matches := match_parameters(params, call.arguments);

    for arg: call.arguments {
        if arg.kind == .DECLARATION {
            continue;
        }

        found := false;
        for matches {
            if it.arg_node == arg {
                found = true;
                break;
            }
        }

        if !found {
            cost.mismatches += 1;
        }
    }

    spread_varargs := false;

    for param, index: params {
        if contains_polymorphic(param.type_inst) || (param.parent && param.parent.kind == .POLYMORPHIC_CONSTANT) {
            cost.polymorphic_params += 1;

            if !contains_restriction(param.type_inst) {
                cost.unrestricted_params += 1;
            }
        }

        passed := false;
        for matches {
            if it.param_index == index {
                passed = true;
                spread_varargs ||= is_spread(it.arg);
            }
        }

        if is_varargs_param(param) {
            if !spread_varargs {
                cost.packed_varargs = 1;
            }
        } else if !passed && !param.expression && !partial {
            cost.mismatches += 1;
        }
    }

    for match: matches {
        ok, argument := match_cost(match);
        if ok {
            add_cost(*cost, argument);
        } else {
            cost.mismatches += 1;
        }
    }

    return cost;
}

match_cost :: (match: Argument_Match) -> ok: bool, Match_Cost {
    pattern := match.param.type_inst;
    arg := match.arg;
    if !pattern || !arg {
        return true, {};
    }

    // Lambdas fit only procedure typed parameters and $F
    if arg.kind == .QUICK_LAMBDA {
        if contains_polymorphic(pattern) {
            return pattern.kind == .PROCEDURE || pattern.kind == .POLYMORPHIC_CONSTANT, {};
        }

        type := parameter_type(match.param);
        return !type || type.kind == .UNKNOWN || type.kind == .PROCEDURE, {};
    }

    // .MEMBER needs an enum that has the member
    if arg.kind == .UNARY_OPERATION && arg.(*Unary_Operation).operation == .DOT {
        if contains_polymorphic(pattern) {
            return false, {};
        }

        return enum_has_member(parameter_type(match.param), arg.(*Unary_Operation).expression), {};
    }

    given := eval_expression(arg);
    if !is_known(given) || (is_overloaded_procedure(arg, given) && eval_type(pattern).kind == .PROCEDURE) {
        return true, {};
    }

    if contains_polymorphic(pattern) {
        env := New(Poly_Env,, temp);
        return pattern_matches(pattern, dereferenced_argument(pattern, given.ty), env), {};
    }

    // ..array passes the array as the varargs.
    wanted := ifx is_spread(arg) then eval_type(pattern) else parameter_type(match.param);
    if is_spread(arg) {
        given = eval_expression(arg.(*Unary_Operation).expression);
    }

    ok, cost := argument_cost(wanted, given, arg);
    return ok, cost;
}

is_overloaded_procedure :: (node: *Node, value: Eval) -> bool {
    return value.ty.kind == .PROCEDURE && node.kind == .IDENTIFIER && resolve_identifier_declarations(cast(*Identifier) node).count > 1;
}

is_spread :: (arg: *Node) -> bool {
    return arg && arg.kind == .UNARY_OPERATION && arg.(*Unary_Operation).operation == .ELLIPSIS;
}

enum_has_member :: (type: *Ty, member: *Node) -> bool {
    if !type || type.kind == .UNKNOWN {
        return true;
    }

    if type.kind != .ENUM || !member || member.kind != .IDENTIFIER {
        return false;
    }

    _, found := member_value(type_value(type), member.(*Identifier).name);
    return found;
}
