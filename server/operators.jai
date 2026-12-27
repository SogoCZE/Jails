Operator_Match :: struct {
    overload: *Operator_Overload;
    proc: *Procedure;
    env: *Poly_Env;
    swapped: bool; // #symmetric overload called with the operands in the other order
}

Operator_Use :: struct {
    node: *Node;
    range: Range;
}

Operator_Resolution :: struct {
    using match: Operator_Match;
    wanted: _Operator;
    used: _Operator;
    operands: []Eval;
}

operator_use_at :: (file: *Source_File, position: Position) -> Operator_Use {
    token := token_at(file, position);
    if !token || token.kind == .IDENTIFIER || token.kind == .NUMBER || token.kind == .STRING {
        return {};
    }

    Operator_Token :: struct {
        range: Range;
        text: string;
    }

    written := Operator_Token.{token_range(token), range_text(file, token_range(token))};
    node := node_at_position(file, position, *written, (node: *Node, written: *Operator_Token) -> bool {
        return node_uses_operator_token(node, written.range, written.text);
    });

    return {node, written.range};
}

node_uses_operator_token :: (node: *Node, token: Range, text: string) -> bool {
    if node.kind == {
        case .BINARY_OPERATION;
            binary := cast(*Binary_Operation) node;
            if !binary.left || !binary.right || !can_be_overloaded(binary.operation) || operator_text(binary.operation) != text {
                return false;
            }

            // The token is between the operands, a + b + c has two + nodes.
            return node_range(binary.left).end <= token.start && token.end <= node_range(binary.right).start;

        case .UNARY_OPERATION;
            unary := cast(*Unary_Operation) node;
            return unary.operation == .MINUS && text == "-" && node_range(unary).start == token.start;

        case .ARRAY_SUBSCRIPT;
            subscript := cast(*Array_Subscript) node;
            if !subscript.expression || (text != "[" && text != "]") {
                return false;
            }

            return node_range(subscript.expression).end <= token.start && range_contains_range(node_range(node), token);

        case .OPERATOR_OVERLOAD;
            return is_operator_reference(node) && range_contains_range(operator_name_range(cast(*Operator_Overload) node), token);
    }

    return false;
}

operator_text :: (op: _Operator) -> string {
    if op == {
        case .ADDITION;                   return "+";
        case .SUBTRACTION;                return "-";
        case .MULTIPLICATION;             return "*";
        case .DIVISION;                   return "/";
        case .MODULO;                     return "%";
        case .IS_EQUAL;                   return "==";
        case .IS_NOT_EQUAL;               return "!=";
        case .LESS;                       return "<";
        case .GREATER;                    return ">";
        case .LESS_EQUAL;                 return "<=";
        case .GREATER_EQUAL;              return ">=";
        case .PLUS_EQUAL;                 return "+=";
        case .MINUS_EQUAL;                return "-=";
        case .TIMES_EQUAL;                return "*=";
        case .DIV_EQUAL;                  return "/=";
        case .ARRAY_SUBSCRIPT;            return "[]";
        case .ARRAY_SUBSCRIPT_ADDRESS;    return "*[]";
        case .ARRAY_SUBSCRIPT_ASSIGNMENT; return "[]=";
        case .BITWISE_AND;                return "&";
        case .PIPE;                       return "|";
        case .BITWISE_XOR;                return "^";
        case .LEFT_SHIFT;                 return "<<";
        case .RIGHT_SHIFT;                return ">>";
        case .NEGATE;                     return "!";
        case .BITWISE_NOT;                return "~";
        case .MOD_EQUAL;                  return "%=";
        case .PIPE_EQUAL;                 return "|=";
        case .BITWISE_AND_ASSIGNMENT;     return "&=";
        case .BITWISE_XOR_ASSIGNMENT;     return "^=";
        case .LEFT_SHIFT_ASSIGNMENT;      return "<<=";
        case .RIGHT_SHIFT_ASSIGNMENT;     return ">>=";
        case .UNSIGNED_LEFT_SHIFT;        return "<<<";
        case .UNSIGNED_RIGHT_SHIFT;       return ">>>";
        case .UNSIGNED_LEFT_SHIFT_ASSIGNMENT;  return "<<<=";
        case .UNSIGNED_RIGHT_SHIFT_ASSIGNMENT; return ">>>=";
        case .LOGICAL_AND;                return "&&";
        case .LOGICAL_OR;                 return "||";
        case .ASSIGN;                     return "=";
        case .DOT;                        return ".";
        case .RANGE;                      return "..";
    }

    return tprint("%", op);
}

can_be_overloaded :: (operation: _Operator) -> bool {
    if operation == {
        case .INVALID; #through;
        case .DOT; #through;
        case .RANGE; #through;
        case .ASSIGN; #through;
        case .LOGICAL_AND; #through;
        case .LOGICAL_OR; #through;
        case .LOGICAL_AND_ASSIGNMENT; #through;
        case .LOGICAL_OR_ASSIGNMENT;
            return false;
    }

    return true;
}

simpler_operator :: (operation: _Operator) -> _Operator {
    if operation == {
        case .PLUS_EQUAL;                      return .ADDITION;
        case .MINUS_EQUAL;                     return .SUBTRACTION;
        case .TIMES_EQUAL;                     return .MULTIPLICATION;
        case .DIV_EQUAL;                       return .DIVISION;
        case .MOD_EQUAL;                       return .MODULO;
        case .PIPE_EQUAL;                      return .PIPE;
        case .BITWISE_AND_ASSIGNMENT;          return .BITWISE_AND;
        case .BITWISE_XOR_ASSIGNMENT;          return .BITWISE_XOR;
        case .LEFT_SHIFT_ASSIGNMENT;           return .LEFT_SHIFT;
        case .RIGHT_SHIFT_ASSIGNMENT;          return .RIGHT_SHIFT;
        case .UNSIGNED_LEFT_SHIFT_ASSIGNMENT;  return .UNSIGNED_LEFT_SHIFT;
        case .UNSIGNED_RIGHT_SHIFT_ASSIGNMENT; return .UNSIGNED_RIGHT_SHIFT;
        case .IS_NOT_EQUAL;                    return .IS_EQUAL;
    }

    return .INVALID;
}

is_assigned :: (node: *Node) -> bool {
    parent := node.parent;
    if !parent || parent.kind != .BINARY_OPERATION {
        return false;
    }

    binary_op := cast(*Binary_Operation) parent;
    if binary_op.left != node || !is_assignment_operator(binary_op.operation) {
        return false;
    }

    outer := binary_op.parent;
    return !outer || (outer.kind != .PROCEDURE_CALL && outer.kind != .LITERAL);
}

is_assignment_operator :: (operation: _Operator) -> bool {
    if operation == .ASSIGN || operation == .LOGICAL_AND_ASSIGNMENT || operation == .LOGICAL_OR_ASSIGNMENT {
        return true;
    }

    return operation != .IS_NOT_EQUAL && simpler_operator(operation) != .INVALID;
}

is_arithmetic_operator :: (operation: _Operator) -> bool {
    if operation == {
        case .ADDITION; #through;
        case .SUBTRACTION; #through;
        case .MULTIPLICATION; #through;
        case .DIVISION; #through;
        case .MODULO; #through;
        case .BITWISE_AND; #through;
        case .PIPE; #through;
        case .BITWISE_XOR; #through;
        case .LEFT_SHIFT; #through;
        case .RIGHT_SHIFT; #through;
        case .UNSIGNED_LEFT_SHIFT; #through;
        case .UNSIGNED_RIGHT_SHIFT;
            return true;
    }

    return false;
}

is_shift_operator :: (operation: _Operator) -> bool {
    return operation == .LEFT_SHIFT || operation == .RIGHT_SHIFT || operation == .UNSIGNED_LEFT_SHIFT || operation == .UNSIGNED_RIGHT_SHIFT;
}

is_struct_operand :: (operand: Eval) -> bool {
    return is_known(operand) && !operand.is_type && is_struct_or_union(operand.ty);
}

resolve_operator_use :: (use: Operator_Use) -> Operator_Resolution {
    node := use.node;
    if !node {
        return {};
    }

    if node.kind == {
        case .BINARY_OPERATION;
            binary := cast(*Binary_Operation) node;
            return resolve_binary(binary, eval_expression(binary.left), eval_expression(binary.right));

        case .UNARY_OPERATION;
            unary := cast(*Unary_Operation) node;
            result: Operator_Resolution;
            result.wanted = .SUBTRACTION;

            operands := NewArray(1, Eval,, temp);
            operands[0] = eval_expression(unary.expression);
            if is_struct_operand(operands[0]) {
                try_operator(*result, node, .SUBTRACTION, operands);
            }

            return result;

        case .ARRAY_SUBSCRIPT;
            subscript := cast(*Array_Subscript) node;
            return resolve_subscript(subscript, eval_expression(subscript.expression), null);

        case .OPERATOR_OVERLOAD;
            return resolve_operator_call(cast(*Operator_Overload) node);
    }

    return {};
}

resolve_binary :: (binary: *Binary_Operation, left: Eval, right: Eval) -> Operator_Resolution {
    result: Operator_Resolution;
    result.wanted = binary.operation;
    if !can_be_overloaded(binary.operation) || (!is_struct_operand(left) && !is_struct_operand(right)) {
        return result;
    }

    operands := NewArray(2, Eval,, temp);
    operands[0] = left;
    operands[1] = right;

    try_operator(*result, binary, binary.operation, operands);
    try_operator(*result, binary, simpler_operator(binary.operation), operands);
    return result;
}

resolve_subscript :: (subscript: *Array_Subscript, base: Eval, env: *Poly_Env, reading := false) -> Operator_Resolution {
    result: Operator_Resolution;
    if !is_struct_operand(base) {
        return result;
    }

    operands := NewArray(2, Eval,, temp);
    operands[0] = base;
    operands[1] = eval_expression(subscript.subscript, env);

    node: *Node = subscript;
    parent := node.parent;
    assigned := !reading && is_assigned(node);
    address := !reading && is_unary_pointer(parent);

    if assigned {
        with_value := NewArray(3, Eval,, temp);
        with_value[0] = operands[0];
        with_value[1] = operands[1];
        with_value[2] = eval_expression(parent.(*Binary_Operation).right, env);

        result.wanted = .ARRAY_SUBSCRIPT_ASSIGNMENT;
        try_operator(*result, node, .ARRAY_SUBSCRIPT_ASSIGNMENT, with_value);
    } else if address {
        result.wanted = .ARRAY_SUBSCRIPT_ADDRESS;
    } else {
        result.wanted = .ARRAY_SUBSCRIPT;
        try_operator(*result, node, .ARRAY_SUBSCRIPT, operands);
    }

    try_operator(*result, node, .ARRAY_SUBSCRIPT_ADDRESS, operands);
    return result;
}

try_operator :: (result: *Operator_Resolution, from: *Node, operation: _Operator, operands: []Eval) {
    if result.overload || operation == .INVALID {
        return;
    }

    match := match_operator(from, operation, operands);
    if match.overload {
        result.match = match;
        result.used = operation;
        result.operands = operands;
    }
}

overload_result :: (resolution: Operator_Resolution) -> Eval {
    if !resolution.proc {
        return unknown_eval();
    }

    type := return_type_of(resolution.proc.returns, 0, resolution.env);
    if resolution.used == .ARRAY_SUBSCRIPT_ADDRESS && type && type.kind == .POINTER {
        type = type.elem;
    }

    return value_of(type);
}

match_operator :: (from: *Node, operation: _Operator, operands: []Eval) -> Operator_Match {
    best: Operator_Match;
    best_cost: Match_Cost;

    for overload: visible_operators(from, operation) {
        proc := operator_procedure(overload);
        if !proc || !arity_fits(procedure_parameters(proc), operands.count) {
            continue;
        }

        env, ok, cost := operands_cost(proc, operands);
        swapped := false;

        if (proc.flags & .SYMMETRIC) && operands.count == 2 {
            reversed: [2]Eval;
            reversed[0] = operands[1];
            reversed[1] = operands[0];

            reversed_env, reversed_ok, reversed_cost := operands_cost(proc, reversed);
            if reversed_ok && (!ok || compare_cost(reversed_cost, cost) < 0) {
                env, ok, cost = reversed_env, true, reversed_cost;
                swapped = true;
            }
        }

        if ok && (!best.proc || compare_cost(cost, best_cost) < 0) {
            best = {overload, proc, env, swapped};
            best_cost = cost;
        }
    }

    if !best.proc {
        return best;
    }

    kept := New(Poly_Env,, result_allocator());
    kept.* = best.env.*;
    best.env = kept;

    for operand, index: operands {
        param := unwrap_declaration(best.proc.arguments[ifx best.swapped then operands.count - 1 - index else index]);
        if param && is_known(operand) {
            bind_argument(kept, param, value_of(passed_type(param.type_inst, operand.ty)));
        }
    }

    return best;
}

operator_procedure :: (overload: *Operator_Overload) -> *Procedure {
    target := overload.procedure;
    if !target {
        return null;
    }

    if target.kind == .PROCEDURE {
        return cast(*Procedure) target;
    }

    // operator + :: add;
    if target.kind == .IDENTIFIER {
        _, proc := procedure_of_identifier(cast(*Identifier) target);
        return proc;
    }

    return null;
}

operands_cost :: (proc: *Procedure, operands: []Eval) -> *Poly_Env, ok: bool, Match_Cost {
    env := New(Poly_Env,, temp);
    total: Match_Cost;
    known := false;

    for operand, index: operands {
        param := unwrap_declaration(proc.arguments[index]);
        if !param || !param.type_inst {
            return env, false, total;
        }

        if !is_known(operand) {
            continue;
        }

        known = true;
        ok, cost := operand_cost(param.type_inst, operand, env);
        if !ok {
            return env, false, total;
        }

        add_cost(*total, cost);
    }

    return env, known, total;
}

operand_cost :: (pattern: *Node, operand: Eval, env: *Poly_Env) -> ok: bool, Match_Cost {
    passed, address_taken := passed_type(pattern, operand.ty);

    if contains_polymorphic(pattern) {
        ok := pattern_matches(pattern, operand.ty, env) || (address_taken && pattern_matches(pattern, passed, env));
        return ok, {polymorphic_params = 1};
    }

    expected := eval_type(pattern, env);
    ok, cost := argument_cost(expected, operand);
    if !ok && address_taken {
        ok, cost = argument_cost(expected, value_of(passed));
    }

    return ok, cost;
}

visible_operators :: (from: *Node, operation: _Operator) -> [..]*Operator_Overload {
    result := scope_operators(from, operation);
    follow_operator_aliases(*result);
    return result;
}

scope_operators :: (from: *Node, operation: _Operator) -> [..]*Operator_Overload {
    result: [..]*Operator_Overload;
    result.allocator = temp;

    file := file_of_node(from);
    node := from;

    while node {
        for block_members(node) {
            if is_operator_declaration(it) && it.(*Operator_Overload).operation == operation {
                array_add_if_unique(*result, cast(*Operator_Overload) it);
            }
        }

        scope := get_scope(file, node);
        if scope {
            for import_info: scope.imports {
                if import_info.module {
                    add_exported_operators(*result, import_info.module, operation);
                }
            }
        }

        node = node.parent;
    }

    if file {
        for global_operators(file) {
            if it.operation == operation {
                array_add_if_unique(*result, it);
            }
        }
    }

    return result;
}

add_exported_operators :: (result: *[..]*Operator_Overload, module: *Module, operation: _Operator) {
    for exported: exported_module_closure(module) {
        for exported.export_operators {
            if it.operation == operation {
                array_add_if_unique(result, it);
            }
        }
    }
}

global_operators :: (file: *Source_File) -> []*Operator_Overload {
    scope := get_file_scope(file);
    if scope.operators_ready {
        return scope.operators;
    }

    scope.operators_ready = true;
    scope.operators.allocator = analysis_allocator();

    add_all :: (scope: *File_Scope, overloads: []*Operator_Overload) {
        for overloads {
            array_add_if_unique(*scope.operators, it);
        }
    }

    add_exported :: (scope: *File_Scope, module: *Module) {
        for exported_module_closure(module) {
            add_all(scope, it.export_operators);
        }
    }

    for file.top_operators {
        if it.active && it.visibility == .FILE {
            array_add_if_unique(*scope.operators, it.overload);
        }
    }

    module := file.module;
    if module {
        ensure_module_scope(module);
        add_all(scope, module.operators);
    }

    for imported_modules(file) {
        add_exported(scope, it);
    }

    for always_visible_modules(module) {
        add_exported(scope, it);
    }

    return scope.operators;
}

is_operator_declaration :: (node: *Node) -> bool {
    return node && node.kind == .OPERATOR_OVERLOAD && node.(*Operator_Overload).is_declaration;
}

is_operator_reference :: (node: *Node) -> bool {
    return node && node.kind == .OPERATOR_OVERLOAD && !node.(*Operator_Overload).is_declaration;
}

referenced_operators :: (reference: *Operator_Overload) -> [..]*Operator_Overload {
    result := named_operators(reference);
    follow_operator_aliases(*result);
    return result;
}

named_operators :: (reference: *Operator_Overload) -> [..]*Operator_Overload {
    in_member, base := member_base_of(reference);
    if !in_member {
        return scope_operators(reference, reference.operation);
    }

    result: [..]*Operator_Overload;
    result.allocator = temp;

    if is_known(base) && base.ty.kind == .MODULE && base.ty.module {
        add_exported_operators(*result, base.ty.module, reference.operation);
    }

    return result;
}

operator_alias_target :: (overload: *Operator_Overload) -> *Operator_Overload {
    target := rightmost_member(overload.procedure);
    return ifx is_operator_reference(target) then cast(*Operator_Overload) target else null;
}

follow_operator_aliases :: (operators: *[..]*Operator_Overload) {
    index := 0;

    while index < operators.count {
        target := operator_alias_target(operators.*[index]);
        if target {
            for named_operators(target) {
                array_add_if_unique(operators, it);
            }
        }

        index += 1;
    }
}

add_operator_callees :: (result: *[..]Callee, reference: *Operator_Overload) {
    for referenced_operators(reference) {
        if operator_procedure(it) {
            array_add(result, {overload = it});
        }
    }
}

operator_callees :: (reference: *Operator_Overload) -> [..]Callee {
    result: [..]Callee;
    result.allocator = temp;
    add_operator_callees(*result, reference);
    return result;
}

operator_reference_value :: (reference: *Operator_Overload) -> Eval {
    callees := operator_callees(reference);
    if callees.count == 0 {
        return unknown_eval();
    }

    return eval_expression(callee_procedure(callees[0]));
}

resolve_operator_call :: (reference: *Operator_Overload) -> Operator_Resolution {
    result: Operator_Resolution;
    result.wanted = reference.operation;

    if !is_callee(reference) {
        return result;
    }

    call := cast(*Procedure_Call) reference.parent;
    resolution := resolve_call(call);
    overload := resolution.best.overload;
    if !overload || !resolution.fits {
        return result;
    }

    operands: [..]Eval;
    operands.allocator = temp;

    for match_arguments(resolution.best_proc, call) {
        array_add(*operands, eval_expression(it.arg));
    }

    result.match = {overload, resolution.best_proc, resolution.env, false};
    result.used = overload.operation;
    result.operands = operands;
    return result;
}


operator_name_range :: (overload: *Operator_Overload) -> Range {
    start := node_range(overload).start;
    result := Range.{start, {start.line, start.character + "operator".count}};

    file := file_of_node(overload);
    if !file {
        return result;
    }

    keyword := token_index_at(file, start);
    if token_kind(file, keyword) != .KEYWORD_OPERATOR {
        return result;
    }

    name_end := operator_name_end(file, keyword);
    if name_end < file.tokens.count {
        result.end = token_end(*file.tokens[name_end]);
    }

    return result;
}

operator_name :: (overload: *Operator_Overload) -> string {
    return tprint("operator %", operator_text(overload.operation));
}

operator_doc_comment :: (overload: *Operator_Overload) -> string {
    file := file_of_node(overload);
    return ifx file then doc_comment_at(file, overload.location.l0, overload.location.c0) else "";
}

operator_signature :: (match: Operator_Match) -> string {
    return tprint("% :: %", operator_name(match.overload), procedure_signature_text(match.proc, match.env));
}

operator_use_text :: (resolution: Operator_Resolution) -> string {
    operands := resolution.operands;
    used := operator_text(resolution.used);

    if operands.count == 1 {
        return tprint("%1%2", used, eval_to_string(operands[0]));
    }

    if resolution.used == .ARRAY_SUBSCRIPT || resolution.used == .ARRAY_SUBSCRIPT_ADDRESS {
        return tprint("%1%2[%3]", ifx resolution.used == .ARRAY_SUBSCRIPT_ADDRESS then "*" else "", eval_to_string(operands[0]), eval_to_string(operands[1]));
    }

    if resolution.used == .ARRAY_SUBSCRIPT_ASSIGNMENT && operands.count == 3 {
        return tprint("%[%] = %", eval_to_string(operands[0]), eval_to_string(operands[1]), eval_to_string(operands[2]));
    }

    if operands.count == 2 {
        return tprint("% % %", eval_to_string(operands[0]), used, eval_to_string(operands[1]));
    }

    return used;
}
