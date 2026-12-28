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
