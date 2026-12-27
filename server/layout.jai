// @TODO: Incomplete! We currently cant eval all compile-time ifs, so sometimes this can be wrong!

MAX_LAYOUT_DEPTH :: 64;

Layout :: struct {
    size: s64;
    align: s64 = 1;
    known: bool;
}

Constant_Value :: struct {
    value: s64;
    known: bool;
}

Field_Layout :: struct {
    decl: *Declaration;
    offset: s64;
    size: s64;
    align: s64;
    padding: s64;
    overlay: bool;
}

enter_layout :: () -> bool {
    if context.server.layout_depth > MAX_LAYOUT_DEPTH {
        return false;
    }

    context.server.layout_depth += 1;
    return true;
}

leave_layout :: () {
    context.server.layout_depth -= 1;
}

constant_integer :: (node: *Node, env: *Poly_Env = null) -> value: s64, known: bool {
    if !node || !enter_layout() {
        return 0, false;
    }

    defer leave_layout();

    if node.kind == {
        case .LITERAL;
            literal := cast(*Literal) node;

            // A negative literal is a u64 that doesn't fit into s64
            if literal.value_type == .INT && literal._int >= 0 {
                return literal._int, true;
            }

        case .DIRECTIVE_CHAR;
            text := node.(*Directive_Char).string_literal;
            if is_string_literal(text, 1) && text.(*Literal)._string[0] < 0x80 {
                return text.(*Literal)._string[0], true;
            }

        case .IDENTIFIER;
            value, known := named_constant_integer(node, env);
            return value, known;

        case .UNARY_OPERATION;
            unary := cast(*Unary_Operation) node;
            if unary.operation == .DOT {
                value, known := named_constant_integer(node, env);
                return value, known;
            }

            value, known := constant_integer(unary.expression, env);
            if known && unary.operation == .PLUS {
                return value, true;
            }

            if known && unary.operation == .MINUS && value != S64_MIN {
                return -value, true;
            }

        case .BINARY_OPERATION;
            binary := cast(*Binary_Operation) node;
            if binary.operation == .DOT {
                value, known := named_constant_integer(node, env);
                return value, known;
            }

            left, left_known := constant_integer(binary.left, env);
            if !left_known {
                return 0, false;
            }

            right, right_known := constant_integer(binary.right, env);
            if right_known {
                value, known := fold_integers(binary.operation, left, right);
                return value, known;
            }

        case .COMMA_SEPARATED_EXPRESSION;
            comma := cast(*Comma_Separated_Expression) node;
            if comma.members.count == 1 {
                value, known := constant_integer(comma.members[0], env);
                return value, known;
            }

        case .CAST;
            _cast := cast(*Cast) node;
            value, known := constant_integer(_cast.expression, env);
            if !known {
                return 0, false;
            }

            if _cast.auto {
                return value, true;
            }

            target := eval_type(_cast.cast_expression, env);
            if target.kind == .ENUM || (target.kind == .INTEGER && integer_fits(target, value)) {
                return value, true;
            }

        case .DIRECTIVE_RUN;
            directive := cast(*Directive_Run) node;
            if directive.returns.count == 0 {
                value, known := constant_integer(directive.expression, env);
                return value, known;
            }

        case .PROCEDURE_CALL;
            layout := size_of_call_layout(cast(*Procedure_Call) node, env);
            return layout.size, layout.known;
    }

    return 0, false;
}

size_of_call_layout :: (call: *Procedure_Call, env: *Poly_Env = null) -> Layout {
    callee := eval_expression(call.procedure, env);
    if !callee.decl || !is_builtin_declaration(callee.decl) || callee.decl.name != "size_of" || call.arguments.count != 1 {
        return {};
    }

    _, value := named_argument(call.arguments[0]);
    argument := eval_expression(value, env);
    if !argument.is_type || !certain_names(value) {
        return {};
    }

    return layout_of(argument.ty);
}

fold_integers :: (operation: _Operator, left: s64, right: s64) -> value: s64, known: bool {
    if operation == {
        case .ADDITION;
            value := left + right;
            return value, (left < 0) != (right < 0) || (value < 0) == (left < 0);

        case .SUBTRACTION;
            value := left - right;
            return value, (left < 0) == (right < 0) || (value < 0) == (left < 0);

        case .MULTIPLICATION;
            if left == 0 || right == 0 {
                return 0, true;
            }

            if left == S64_MIN || right == S64_MIN {
                return 0, false;
            }

            value := left * right;
            return value, value / right == left;

        case .DIVISION;
            if right != 0 && !(left == S64_MIN && right == -1) {
                return left / right, true;
            }

        case .MODULO;
            if right != 0 && right != -1 {
                return left % right, true;
            }

        case .LEFT_SHIFT;
            if left >= 0 && right >= 0 && right < 63 && left <= (S64_MAX >> right) {
                return left << right, true;
            }

        case .RIGHT_SHIFT;
            if left >= 0 && right >= 0 && right < 64 {
                return left >> right, true;
            }

        case .BITWISE_AND; return left & right, true;
        case .PIPE;        return left | right, true;
        case .BITWISE_XOR; return left ^ right, true;
    }

    return 0, false;
}

named_constant_integer :: (node: *Node, env: *Poly_Env) -> value: s64, known: bool {
    binding := ifx node.kind == .IDENTIFIER then find_binding(env, node.(*Identifier).name) else null;
    if binding {
        if binding.is_type || !binding.constant {
            return 0, false;
        }

        value, known := constant_integer(binding.constant);
        return value, known;
    }

    decl := certain_declaration(node);
    if !decl {
        return 0, false;
    }

    value, known := declaration_integer(decl, env);
    return value, known;
}

declaration_integer :: (decl: *Declaration, env: *Poly_Env = null) -> value: s64, known: bool {
    if decl_kind(decl) == .ENUM_MEMBER {
        value, known := enum_member_value(decl);
        return value, known;
    }

    if is_struct_parameter(decl) {
        if !env {
            return 0, false;
        }

        value, known := constant_integer(decl.expression);
        return value, known;
    }

    expression := constant_expression(decl);
    decl_env := declaration_env(decl, env);
    type := type_of_declaration(decl, decl_env);
    if !expression || type.is_type || (type.ty.kind != .INTEGER && type.ty.kind != .ENUM) {
        return 0, false;
    }

    value, known := cached_constant_integer(decl, expression, decl_env);
    return value, known;
}

cached_constant_integer :: (decl: *Declaration, expression: *Node, env: *Poly_Env = null) -> value: s64, known: bool {
    key := poly_declaration(decl, env);
    found, cached := table_find(*context.server.constant_values, key);
    if found {
        return cached.value, cached.known;
    }

    table_set(*context.server.constant_values, key, {});

    value, known := constant_integer(expression, env);
    table_set(*context.server.constant_values, key, {value, known});
    return value, known;
}

constant_expression :: (decl: *Declaration) -> *Node {
    if is_parameter(decl) || is_struct_parameter(decl) || !decl.expression {
        return null;
    }

    if decl.const {
        return decl.expression;
    }

    parent := decl.parent;
    if parent && parent.kind == .POLYMORPHIC_CONSTANT {
        parent = parent.parent;
    }

    file := file_of_node(decl);
    if !parent || parent.kind != .DIRECTIVE_MODULE_PARAMETERS || !file || !file.module {
        return null;
    }

    sets :: (arguments: []*Node, name: string) -> bool {
        for arguments {
            argument_name := named_argument(it);
            if argument_name.count == 0 || argument_name == name {
                return true;
            }
        }

        return false;
    }

    for importer: context.server.all_files {
        for importer.imports {
            if it.module != file.module || !(sets(it.node.module_parameters, decl.name) || sets(it.node.program_parameters, decl.name)) {
                continue;
            }

            if compiled(it.node) != .FALSE {
                return null;
            }
        }
    }

    return decl.expression;
}

enum_member_value :: (decl: *Declaration) -> value: s64, known: bool {
    _enum := enum_of_member(decl);
    if !_enum || !_enum.block {
        return 0, false;
    }

    base: *Declaration;
    steps := 0;
    found := false;

    for member: _enum.block.members {
        if !member || member.kind == .NOTE || member.kind == .COMMENT {
            continue;
        }

        if member.kind != .DECLARATION {
            break;
        }

        member_decl := cast(*Declaration) member;
        steps += 1;

        if member_decl.expression {
            base = member_decl;
            steps = 0;

            if context.server.layout_depth == 0 {
                cached_constant_integer(member_decl, member_decl.expression);
            }
        }

        if member_decl == decl {
            found = true;
            break;
        }
    }

    if !found {
        return 0, false;
    }

    value := ifx _enum.is_enum_flags then 1 else 0;

    if base {
        base_value, known := cached_constant_integer(base, base.expression);
        if !known {
            return 0, false;
        }

        value = base_value;
    } else {
        steps -= 1;
    }

    if !_enum.is_enum_flags {
        return value + steps, value <= S64_MAX - steps;
    }

    for 1..steps {
        if value <= 0 || (value & (value - 1)) != 0 || value > S64_MAX / 2 {
            return 0, false;
        }

        value *= 2;
    }

    return value, true;
}

layout_of :: (type: *Ty) -> Layout {
    if !type {
        return {};
    }

    if type.kind == {
        case .VOID;
            return {0, 1, true};

        case .BOOL; #through;
        case .INTEGER; #through;
        case .FLOAT; #through;
        case .STRING; #through;
        case .TYPE; #through;
        case .ANY; #through;
        case .CODE; #through;
        case .SCOPE;
            return {type.size, min(type.size, 8), type.size > 0};

        case .POINTER; #through;
        case .PROCEDURE;
            return {8, 8, true};

        case .ARRAY;
            if type.array_kind == {
                case .VIEW;    return {16, 8, true};
                case .DYNAMIC; return {40, 8, true};
            }

            element := layout_of(type.elem);
            count, known := fixed_array_count(type);
            if !element.known || !known || count < 0 || (element.size > 0 && count > S64_MAX / element.size) {
                return {};
            }

            return {element.size * count, element.align, true};

        case .ENUM;
            if !type.node || type.node.kind != .ENUM {
                return {};
            }

            internal := type.node.(*Enum).type;
            if !internal {
                return {8, 8, true};
            }

            internal_type := eval_type(internal);
            if internal_type.kind == .INTEGER && certain_names(internal) {
                return layout_of(internal_type);
            }

        case .STRUCT; #through;
        case .UNION;
            return struct_layout(type);
    }

    return {};
}

fixed_array_count :: (type: *Ty) -> count: s64, known: bool {
    node := type.dimension_node;
    if node && node.kind == .LITERAL && node.(*Literal).value_type == .ARRAY {
        return node.(*Literal).array_literal_info.elements.count, true;
    }

    count, known := constant_integer(node, type.env);
    return count, known;
}

struct_layout :: (type: *Ty, fields: *[..]Field_Layout = null) -> Layout {
    node := type.node;
    if !node || (node.kind != .STRUCT && node.kind != .UNION) || !enter_layout() {
        return {};
    }

    defer leave_layout();

    cacheable := !fields && !type.env && is_cacheable_node(node);
    if cacheable {
        found, cached := table_find(*context.server.layout_cache, node);
        if found {
            return cached;
        }
    }

    layout := aggregate_layout(node, type.env, fields);

    if cacheable {
        table_set(*context.server.layout_cache, node, layout);
    }

    return layout;
}

field_layout :: (decl: *Declaration, env: *Poly_Env) -> Field_Layout, found: bool {
    root: *Node;
    current := decl.parent;

    while current {
        if current.kind == {
            case .STRUCT; #through;
            case .UNION;
                root = current;

                parent := current.parent;
                if !parent || (parent.kind != .BLOCK && parent.kind != .TAGGED_UNION_BINDING) {
                    break;
                }

            case .BLOCK; #through;
            case .IF; #through;
            case .CASE; #through;
            case .USING; #through;
            case .DIRECTIVE_AS; #through;
            case .DIRECTIVE_OVERLAY; #through;
            case .DIRECTIVE_SET_SCOPE; #through;
            case .TAGGED_UNION_BINDING;

            case;
                break;
        }

        current = current.parent;
    }

    if !root {
        return {}, false;
    }

    fields: [..]Field_Layout;
    fields.allocator = temp;

    type := type_of_type_node(root).ty;
    if env {
        type = copy_ty(type);
        type.env = env;
    }

    struct_layout(type, *fields);

    for fields {
        if it.decl == decl {
            return it, true;
        }
    }

    return {}, false;
}

#scope_file

Aggregate :: struct {
    env: *Poly_Env;
    fields: *[..]Field_Layout;
    is_union: bool;

    // Members of a tagged union are packed after the tag, every one from there
    members_start: s64;

    end: s64;
    align: s64 = 1;
    known := true;

    last_field := -1;
}

aggregate_layout :: (node: *Node, env: *Poly_Env, fields: *[..]Field_Layout) -> Layout {
    block := type_body_block(node);
    if !block {
        return {};
    }

    aggregate: Aggregate;
    aggregate.env = env;
    aggregate.fields = fields;

    if node.kind == .UNION {
        tag := unwrap_declaration(node.(*Union).tag);
        if tag {
            place_declaration(*aggregate, tag);
            aggregate.members_start = aggregate.end;
            aggregate.last_field = -1;
        } else if node.(*Union).tag {
            aggregate.known = false;
        }

        aggregate.is_union = true;
    }

    place_members(*aggregate, block.members);

    if !aggregate.known {
        return {};
    }

    // A #no_padding struct isnt rounded up to its alignment...
    size := aggregate.end;
    if node.kind != .STRUCT || !(node.(*Struct).flags & .NO_PADDING) {
        size = align_up(size, aggregate.align);
    }

    set_padding(*aggregate, size);
    return {size, aggregate.align, true};
}

place_members :: (aggregate: *Aggregate, members: []*Node) {
    for member: members {
        if !aggregate.known && !(aggregate.is_union && aggregate.fields) {
            return;
        }

        if !member {
            continue;
        }

        if member.kind == {
            case .DECLARATION; #through;
            case .USING; #through;
            case .DIRECTIVE_AS;
                decl := unwrap_declaration(member);
                if decl {
                    place_declaration(aggregate, decl);
                } else {
                    aggregate.known = false;
                }

            case .COMPOUND_DECLARATION;
                compound := cast(*Compound_Declaration) member;
                if compound.type_inst && !compound.const && !certain_type(compound.type_inst) {
                    aggregate.known = false;
                    continue;
                }

                for compound_declarations(file_of_node(member), compound, member.parent) {
                    place_declaration(aggregate, it);
                }

            case .TAGGED_UNION_BINDING;
                decl := unwrap_declaration(member.(*Tagged_Union_Binding).member);
                if decl {
                    place_declaration(aggregate, decl);
                } else {
                    aggregate.known = false;
                }

            case .STRUCT; #through;
            case .UNION;
                first := ifx aggregate.fields then aggregate.fields.count else 0;
                inner: Layout;
                if enter_layout() {
                    inner = aggregate_layout(member, aggregate.env, aggregate.fields);
                    leave_layout();
                }

                offset := place(aggregate, inner);

                if aggregate.fields {
                    if !inner.known {
                        aggregate.fields.count = first;
                    }

                    for first..aggregate.fields.count-1 {
                        aggregate.fields.*[it].offset += offset;
                    }
                }

                aggregate.last_field = -1;

            case .DIRECTIVE_OVERLAY;
                place_overlay(aggregate, cast(*Directive_Overlay) member);

            case .IF;
                aggregate.known &&= is_compile_time_if(member);
                if aggregate.known {
                    nodes, known := taken_static_branch(cast(*If) member, names=true);

                    aggregate.known = known || only_constants(cast(*If) member);
                    place_members(aggregate, nodes);
                }

            case .DIRECTIVE_SET_SCOPE;
                place_members(aggregate, member.(*Directive_Set_Scope).members);

            case .BINARY_OPERATION; #through;
            case .DIRECTIVE_ASSERT; #through;
            case .DIRECTIVE_IMPORT; #through;
            case .NOTE; #through;
            case .COMMENT;

            case;
                aggregate.known = false;
        }
    }
}

place_declaration :: (aggregate: *Aggregate, decl: *Declaration) {
    if decl.const {
        return;
    }

    layout: Layout;
    if certain_type(decl) {
        layout = layout_of(type_of_declaration(decl, aggregate.env).ty);
    }

    if decl.alignment > 0 {
        layout.align = decl.alignment;
    }

    offset := place(aggregate, layout);
    if !layout.known || !aggregate.fields {
        return;
    }

    array_add(aggregate.fields, {decl=decl, offset=offset, size=layout.size, align=layout.align, padding=-1});
    aggregate.last_field = aggregate.fields.count - 1;
}

only_constants :: (_if: *If) -> bool {
    for branch: static_if_branches(_if) {
        for branch.nodes {
            if !it || it.kind == .NOTE || it.kind == .COMMENT || it.kind == .DIRECTIVE_ASSERT {
                continue;
            }

            constant := it.kind == .DECLARATION && it.(*Declaration).const;
            if !constant && !(is_compile_time_if(it) && only_constants(cast(*If) it)) {
                return false;
            }
        }
    }

    return true;
}

place :: (aggregate: *Aggregate, layout: Layout) -> offset: s64 {
    if !layout.known {
        aggregate.known = false;
        return 0;
    }

    start := ifx aggregate.is_union then aggregate.members_start else aggregate.end;
    offset := align_up(start, layout.align);
    set_padding(aggregate, offset);

    aggregate.end = max(aggregate.end, offset + layout.size);
    aggregate.align = max(aggregate.align, layout.align);
    return offset;
}

set_padding :: (aggregate: *Aggregate, next_offset: s64) {
    if aggregate.is_union || aggregate.last_field < 0 {
        return;
    }

    field := *aggregate.fields.*[aggregate.last_field];
    field.padding = next_offset - (field.offset + field.size);
    aggregate.last_field = -1;
}

// #overlay (x) xy: Vector2; lies over x it takes no space of its own...
place_overlay :: (aggregate: *Aggregate, overlay: *Directive_Overlay) {
    decl := unwrap_declaration(overlay.expression);
    target := overlay.field;
    if target && target.kind == .COMMA_SEPARATED_EXPRESSION && target.(*Comma_Separated_Expression).members.count == 1 {
        target = target.(*Comma_Separated_Expression).members[0];
    }

    if !aggregate.fields || !decl || !target || target.kind != .IDENTIFIER {
        return;
    }

    layout := layout_of(type_of_declaration(decl, aggregate.env).ty);
    if !layout.known || !certain_type(decl) {
        return;
    }

    for aggregate.fields.* {
        if it.decl.name == target.(*Identifier).name {
            array_add(aggregate.fields, {decl=decl, offset=it.offset, size=layout.size, align=layout.align, padding=-1, overlay=true});
            return;
        }
    }
}

align_up :: (value: s64, align: s64) -> s64 {
    return (value + align - 1) / align * align;
}

S64_MAX :: 0x7fff_ffff_ffff_ffff;
S64_MIN :: -S64_MAX - 1;
