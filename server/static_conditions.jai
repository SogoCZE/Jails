Static_Condition :: enum u8 {
    UNKNOWN;
    TRUE;
    FALSE;
}

// Only simple conditions like OS == .WINDOWS, CPU != .X64 && !FOO
// Still dont know if I like this... We will maybe remove this in the future...
evaluate_static_condition :: (node: *Node, names := false) -> Static_Condition {
    if !node {
        return .UNKNOWN;
    }

    if node.kind == {
        case .LITERAL;
            literal := cast(*Literal) node;
            if literal.value_type == .BOOL {
                return ifx literal._bool then .TRUE else .FALSE;
            }

            if literal.value_type == .INT {
                return ifx literal._int != 0 then .TRUE else .FALSE;
            }

        case .UNARY_OPERATION;
            unary := cast(*Unary_Operation) node;
            if unary.operation == .NEGATE {
                return negated(evaluate_static_condition(unary.expression, names));
            }

        case .COMMA_SEPARATED_EXPRESSION;
            comma := cast(*Comma_Separated_Expression) node;
            if comma.members.count == 1 {
                return evaluate_static_condition(comma.members[0], names);
            }

        case .BINARY_OPERATION;
            binary := cast(*Binary_Operation) node;
            if binary.operation == {
                case .LOGICAL_AND;
                    left := evaluate_static_condition(binary.left, names);
                    right := evaluate_static_condition(binary.right, names);
                    if left == .FALSE || right == .FALSE {
                        return .FALSE;
                    }

                    if left == .TRUE && right == .TRUE {
                        return .TRUE;
                    }

                    return .UNKNOWN;

                case .LOGICAL_OR;
                    left := evaluate_static_condition(binary.left, names);
                    right := evaluate_static_condition(binary.right, names);
                    if left == .TRUE || right == .TRUE {
                        return .TRUE;
                    }

                    if left == .FALSE && right == .FALSE {
                        return .FALSE;
                    }

                    return .UNKNOWN;

                case .IS_EQUAL; #through;
                case .IS_NOT_EQUAL;
                    equal := static_equals(binary.left, binary.right);
                    if equal != .UNKNOWN {
                        return ifx binary.operation == .IS_EQUAL then equal else negated(equal);
                    }
            }
    }

    return ifx names then constant_condition(node) else .UNKNOWN;
}

negated :: (condition: Static_Condition) -> Static_Condition {
    if condition == .UNKNOWN {
        return .UNKNOWN;
    }

    return ifx condition == .TRUE then .FALSE else .TRUE;
}

is_active_static_branch :: (_if: *If, branch: *Node) -> bool {
    if _if.if_kind == .SWITCH {
        return true;
    }

    for static_if_branches(_if) {
        if it.node == branch {
            return it.active;
        }
    }

    return true;
}

Static_Branch :: struct {
    node: *Node;
    nodes: []*Node;
    active: bool;
}

static_if_branches :: (_if: *If) -> [..]Static_Branch {
    result: [..]Static_Branch;
    result.allocator = temp;

    if _if.if_kind == .SWITCH {
        for static_switch_cases(_if) {
            array_add(*result, {it.case_node, it.case_node.members, it.active});
        }

        return result;
    }

    condition := evaluate_static_condition(_if.condition);

    if _if._then {
        array_add(*result, {_if._then, branch_nodes(_if._then), condition != .FALSE});
    }

    if _if._else {
        array_add(*result, {_if._else, branch_nodes(_if._else), condition != .TRUE});
    }

    return result;
}

taken_static_branch :: (_if: *If, names := false) -> nodes: []*Node, known: bool {
    if _if.if_kind == .SWITCH {
        cases := static_switch_cases(_if, names);
        default_case: *Case;
        sure := true;

        for cases {
            if it.status == .TRUE {
                return it.case_node.members, true;
            }

            if !it.case_node.expression {
                default_case = it.case_node;
            } else if it.status == .UNKNOWN {
                sure = false;
            }
        }

        if !sure {
            return [], false;
        }

        return ifx default_case then default_case.members else [], true;
    }

    condition := evaluate_static_condition(_if.condition, names);
    if condition == .UNKNOWN {
        return [], false;
    }

    branch := ifx condition == .TRUE then _if._then else _if._else;
    if !branch {
        return [], true;
    }

    return branch_nodes(branch), true;
}

branch_nodes :: (node: *Node) -> []*Node {
    if node.kind == .BLOCK {
        return node.(*Block).members;
    }

    single := NewArray(1, *Node,, temp);
    single[0] = node;
    return single;
}

Static_Case :: struct {
    case_node: *Case;
    active: bool;
    status: Static_Condition;
}

static_switch_cases :: (_if: *If, names := false) -> [..]Static_Case {
    result: [..]Static_Case;
    result.allocator = temp;
    if !_if._then || _if._then.kind != .BLOCK {
        return result;
    }

    subject: *Node;
    condition := _if.condition;
    if condition && condition.kind == .BINARY_OPERATION {
        subject = condition.(*Binary_Operation).left;
    }

    any_true := false;

    for member: _if._then.(*Block).members {
        if !member || member.kind != .CASE {
            continue;
        }

        case_node := cast(*Case) member;
        status := Static_Condition.UNKNOWN;
        if case_node.expression && subject {
            status = ifx names then constant_equals(subject, case_node.expression) else static_equals(subject, case_node.expression);
        }

        if status == .TRUE {
            any_true = true;
        }

        array_add(*result, {case_node, true, status});
    }

    for * result {
        is_default := it.case_node.expression == null;
        if any_true {
            it.active = it.status == .TRUE;
        } else if is_default {
            it.active = true;
        } else {
            it.active = it.status != .FALSE;
        }
    }

    return result;
}

static_equals :: (left: *Node, right: *Node) -> Static_Condition {
    name, value := static_compare_operands(left, right);
    if name.count == 0 {
        return .UNKNOWN;
    }

    current: string;

    if name == "OS" {
        current = context.server.target_os;
    } else if name == "CPU" {
        current = context.server.target_cpu;
    } else {
        return .UNKNOWN;
    }

    return ifx current == value then .TRUE else .FALSE;
}

to_condition :: (value: bool) -> Static_Condition {
    return ifx value then .TRUE else .FALSE;
}

constant_condition :: (node: *Node) -> Static_Condition {
    if node.kind == .BINARY_OPERATION && node.(*Binary_Operation).operation != .DOT {
        binary := cast(*Binary_Operation) node;

        if binary.operation == .IS_EQUAL || binary.operation == .IS_NOT_EQUAL {
            equal := constant_equals(binary.left, binary.right);
            return ifx binary.operation == .IS_EQUAL then equal else negated(equal);
        }

        left, left_known := constant_integer(binary.left);
        right, right_known := constant_integer(binary.right);
        if !left_known || !right_known {
            return .UNKNOWN;
        }

        if binary.operation == {
            case .LESS;          return to_condition(left < right);
            case .GREATER;       return to_condition(left > right);
            case .LESS_EQUAL;    return to_condition(left <= right);
            case .GREATER_EQUAL; return to_condition(left >= right);
        }

        return .UNKNOWN;
    }

    decl := certain_declaration(node);
    expression := ifx decl then constant_expression(decl) else null;
    if !expression || !enter_layout() {
        return .UNKNOWN;
    }

    defer leave_layout();

    type := type_of_declaration(decl);
    if !type.is_type && type.ty.kind == .BOOL {
        return evaluate_static_condition(expression, names=true);
    }

    value, known := declaration_integer(decl);
    return ifx known then to_condition(value != 0) else .UNKNOWN;
}

constant_equals :: (left: *Node, right: *Node) -> Static_Condition {
    // TARGET :: OS; #if TARGET == .WINDOWS
    equal := static_equals(aliased(left), aliased(right));
    if equal != .UNKNOWN {
        return equal;
    }

    left_value, left_known := constant_integer(left);
    right_value, right_known := constant_integer(right);
    if left_known && right_known {
        return to_condition(left_value == right_value);
    }

    left_type := constant_type(left);
    right_type := constant_type(right);
    if left_type && right_type {
        return to_condition(same_type(left_type, right_type));
    }

    return .UNKNOWN;
}

constant_type :: (node: *Node) -> *Ty {
    evaluated := eval_expression(node);
    if evaluated.is_type {
        return ifx is_comparable_type(evaluated.ty) && certain_names(node) then evaluated.ty else null;
    }

    if !evaluated.ty || evaluated.ty.kind != .TYPE || !enter_layout() {
        return null;
    }

    defer leave_layout();

    decl := certain_declaration(node);
    expression := ifx decl then constant_expression(decl) else null;
    return ifx expression then constant_type(expression) else null;
}

// Types where same_type() is exact
is_comparable_type :: (type: *Ty) -> bool {
    while type && (type.kind == .POINTER || (type.kind == .ARRAY && type.array_kind != .FIXED)) {
        type = type.elem;
    }

    if !type {
        return false;
    }

    if type.kind == {
        case .VOID; #through;
        case .BOOL; #through;
        case .INTEGER; #through;
        case .FLOAT; #through;
        case .STRING; #through;
        case .TYPE; #through;
        case .ANY;
            return true;

        case .STRUCT; #through;
        case .UNION; #through;
        case .ENUM;
            return !type.env;
    }

    return false;
}

aliased :: (node: *Node) -> *Node {
    for 1..8 {
        if !node || node.kind != .IDENTIFIER {
            break;
        }

        decl := certain_declaration(node);
        expression := ifx decl then constant_expression(decl) else null;
        if !expression || expression.kind != .IDENTIFIER {
            break;
        }

        node = expression;
    }

    return node;
}

compiled :: (node: *Node) -> Static_Condition {
    if !enter_layout() {
        return .UNKNOWN;
    }

    defer leave_layout();

    child := node;
    case_node: *Case;
    current := node.parent;

    while current {
        if current.kind == .CASE {
            case_node = cast(*Case) current;
        }

        if is_compile_time_if(current) {
            status := branch_status(cast(*If) current, child, case_node);
            if status != .TRUE {
                return status;
            }
        }

        child = current;
        current = current.parent;
    }

    file := file_of_node(node);
    if !file || !file.module {
        return .TRUE;
    }

    for loader: file.module.files {
        for loader.loads {
            if it.path == file.path {
                return ifx it.active then compiled(it.node) else .FALSE;
            }
        }
    }

    return module_compiled(file.module);
}

module_compiled :: (module: *Module) -> Static_Condition {
    if module.kind != .MODULE && module.kind != .FILE_IMPORT {
        return .TRUE;
    }

    if module.compiled_generation == context.server.analysis_generation {
        return module.compiled_status;
    }

    if module.compiled_in_progress {
        return .UNKNOWN;
    }

    module.compiled_in_progress = true;
    defer module.compiled_in_progress = false;

    result := Static_Condition.TRUE;
    imported := false;

    for importer: context.server.all_files {
        for importer.imports {
            if it.module != module {
                continue;
            }

            status := ifx it.active then compiled(it.node) else .FALSE;
            if status == .TRUE {
                result = .TRUE;
                break importer;
            }

            if !imported || status == .UNKNOWN {
                result = status;
            }

            imported = true;
        }
    }

    if result != .UNKNOWN {
        module.compiled_generation = context.server.analysis_generation;
        module.compiled_status = result;
    }

    return result;
}

branch_status :: (_if: *If, child: *Node, case_node: *Case) -> Static_Condition {
    if child == _if.condition {
        return .TRUE;
    }

    if _if.if_kind == .SWITCH {
        cases := static_switch_cases(_if, names=true);
        own := Static_Condition.UNKNOWN;
        others_false := true;

        for cases {
            if it.case_node == case_node {
                own = it.status;
            } else if it.status == .TRUE {
                return .FALSE;
            } else if it.status == .UNKNOWN && it.case_node.expression {
                others_false = false;
            }
        }

        // The default case is taken when no other is
        if case_node && !case_node.expression && others_false {
            return .TRUE;
        }

        return own;
    }

    condition := evaluate_static_condition(_if.condition, names=true);
    return ifx child == _if._else then negated(condition) else condition;
}

certain_declaration :: (node: *Node) -> *Declaration {
    ident := naming_identifier(node);
    if !ident {
        return null;
    }

    decls := resolve_identifier_declarations(ident);
    return ifx certain_pick(decls) then pick_declaration(decls) else null;
}

naming_identifier :: (node: *Node) -> *Identifier {
    if node.kind == .BINARY_OPERATION && node.(*Binary_Operation).operation == .DOT {
        node = node.(*Binary_Operation).right;
    } else if node.kind == .UNARY_OPERATION && node.(*Unary_Operation).operation == .DOT {
        node = node.(*Unary_Operation).expression;
    }

    return ifx node && node.kind == .IDENTIFIER then cast(*Identifier) node else null;
}

certain_pick :: (decls: []*Declaration) -> bool {
    if decls.count == 0 {
        return false;
    }

    picked := pick_declaration(decls);
    overloads := declaration_is_procedure(picked);

    for decls {
        status := compiled(it);
        if status == .UNKNOWN {
            return false;
        }

        if it == picked || overloads {
            if status != .TRUE {
                return false;
            }
        } else if status == .TRUE && !declaration_is_procedure(it) {
            return false;
        }
    }

    return true;
}

certain_names :: (node: *Node) -> bool {
    if !node {
        return true;
    }

    if !enter_layout() {
        return false;
    }

    defer leave_layout();

    for ident: nodes_of_kind(node, *Identifier, .IDENTIFIER) {
        decls := resolve_identifier_declarations(ident);
        if decls.count == 0 {
            continue;
        }

        if !certain_pick(decls) {
            return false;
        }

        decl := pick_declaration(decls);
        if is_builtin_declaration(decl) || synthetic_info(decl).kind != .NONE || is_parameter(decl) || is_struct_parameter(decl) {
            continue;
        }

        if declaration_is_procedure(decl) {
            if is_callee(ident) || (is_member_name(ident) && is_callee(ident.parent)) {
                return false;
            }

            continue;
        }

        if decl.expression && decl.expression.kind == .DIRECTIVE_IMPORT {
            continue;
        }

        if !certain_type(decl) {
            return false;
        }
    }

    return true;
}

certain_type :: (decl: *Declaration) -> bool {
    if decl.type_inst {
        return certain_names(decl.type_inst);
    }

    expression := decl.expression;
    if expression && (expression.kind == .STRUCT || expression.kind == .UNION || expression.kind == .ENUM) {
        return true;
    }

    if table_contains(*context.server.certain_types, decl) {
        return true;
    }

    certain := certain_names(expression);
    if certain && is_cacheable_node(decl) {
        table_set(*context.server.certain_types, decl, true);
    }

    return certain;
}

#scope_file

static_compare_operands :: (left: *Node, right: *Node) -> name: string, value: string {
    get_name :: (node: *Node) -> string {
        if node && node.kind == .IDENTIFIER {
            return node.(*Identifier).name;
        }

        return "";
    }

    get_value :: (node: *Node) -> string {
        if node && node.kind == .UNARY_OPERATION {
            unary := cast(*Unary_Operation) node;
            if unary.operation == .DOT && unary.expression && unary.expression.kind == .IDENTIFIER {
                return unary.expression.(*Identifier).name;
            }
        }

        if node && node.kind == .BINARY_OPERATION {
            // Operating_System_Tag.WINDOWS
            binary := cast(*Binary_Operation) node;
            if binary.operation == .DOT && binary.right && binary.right.kind == .IDENTIFIER {
                return binary.right.(*Identifier).name;
            }
        }

        return "";
    }

    name := get_name(left);
    value := get_value(right);
    if name.count > 0 && value.count > 0 {
        return name, value;
    }

    name = get_name(right);
    value = get_value(left);
    if name.count > 0 && value.count > 0 {
        return name, value;
    }

    return "", "";
}
