append_children :: (node: *Node, children: *[..]*Node) {
    add :: (child: *Node) #expand {
        if child {
            array_add(children, child);
        }
    }

    add_all :: (nodes: []*$T) #expand {
        for nodes {
            if it {
                array_add(children, it);
            }
        }
    }

    if node.kind == {
        case .TYPE_INSTANTIATION;
            add(node.(*Type_Instantiation).expression);
        case .DECLARATION;
            decl := cast(*Declaration) node;
            add(decl.type_inst);
            add(decl.expression);
            add_all(decl.notes);
        case .COMPOUND_DECLARATION;
            compound := cast(*Compound_Declaration) node;
            add_all(compound.members);
            add(compound.type_inst);
        case .COMPOUND_DECLARATION_ITEM;
            add(node.(*Compound_Declaration_Item).expression);
        case .BLOCK;
            add_all(node.(*Block).members);
        case .STRUCT;
            _struct := cast(*Struct) node;
            add_all(_struct.polymorphic_arguments);
            add(_struct.modify_block);
            add(_struct.block);
            add_all(_struct.notes);
        case .UNION;
            _union := cast(*Union) node;
            add_all(_union.polymorphic_arguments);
            add(_union.tag);
            add(_union.block);
            add_all(_union.notes);
        case .TAGGED_UNION_BINDING;
            binding := cast(*Tagged_Union_Binding) node;
            add(binding.tag);
            add(binding.member);
        case .ENUM;
            _enum := cast(*Enum) node;
            add(_enum.type);
            add(_enum.block);
            add_all(_enum.notes);
        case .PUSH_CONTEXT;
            _push_context := cast(*Push_Context) node;
            add(_push_context.defer_pop_scope);
            add(_push_context.pushed);
            add(_push_context.block);
        case .PROCEDURE;
            proc := cast(*Procedure) node;
            add_all(proc.arguments);
            add_all(proc.returns);
            add(proc.modify_block);
            add(proc.body);
            add_all(proc.notes);
            add(proc.foreign_library);
            add(proc.elsewhere_library);
        case .OPERATOR_OVERLOAD;
            add(node.(*Operator_Overload).procedure);
        case .PROCEDURE_CALL;
            proc_call := cast(*Procedure_Call) node;
            add(proc_call.procedure);
            add_all(proc_call.arguments);
            add_all(proc_call.context_changes);
        case .QUICK_LAMBDA;
            lambda := cast(*Quick_Lambda) node;
            add_all(lambda.arguments);
            add(lambda._return);
        case .RETURN_VALUE;
            add(node.(*Return_Value).expression);
        case .ARRAY_TYPE;
            array_type := cast(*Array_Type) node;
            add(array_type.dimension);
            add(array_type.element_type);
        case .ARRAY_SUBSCRIPT;
            array_subscript := cast(*Array_Subscript) node;
            add(array_subscript.expression);
            add(array_subscript.subscript);
        case .LITERAL;
            literal := cast(*Literal) node;
            if literal.value_type == .STRUCT {
                add(literal.struct_literal_info.type);
                add_all(literal.struct_literal_info.body);
            } else if literal.value_type == .ARRAY {
                add(literal.array_literal_info.element_type);
                add_all(literal.array_literal_info.elements);
            }
        case .BINARY_OPERATION;
            binary_op := cast(*Binary_Operation) node;
            add(binary_op.left);
            add(binary_op.right);
        case .UNARY_OPERATION;
            add(node.(*Unary_Operation).expression);
        case .POLYMORPHIC_CONSTANT;
            polymorphic := cast(*Polymorphic_Constant) node;
            add(polymorphic.expression);
            add(polymorphic.restriction);
        case .RETURN;
            add_all(node.(*Return).returns);
        case .CONTINUE;
            add(node.(*Continue).expression);
        case .BREAK;
            add(node.(*Break).expression);
        case .REMOVE;
            add(node.(*Remove).expression);
        case .DEFER;
            _defer := cast(*Defer) node;
            add(_defer.scope);
            add(_defer.expression);
        case .USING;
            _using := cast(*Using) node;
            add_all(_using.filters);
            add(_using.filter_expression);
            add(_using.expression);
        case .CAST;
            _cast := cast(*Cast) node;
            if _cast.postfix {
                add(_cast.expression);
                add(_cast.cast_expression);
            } else {
                add(_cast.cast_expression);
                add(_cast.expression);
            }
        case .COMMA_SEPARATED_EXPRESSION;
            add_all(node.(*Comma_Separated_Expression).members);
        case .IF;
            _if := cast(*If) node;
            add(_if.condition);
            add(_if._then);
            add(_if._else);
        case .CASE;
            _case := cast(*Case) node;
            add(_case.expression);
            add_all(_case.members);
        case .FOR;
            _for := cast(*For) node;
            add(_for.expansion);
            add(_for.by_pointer_condition);
            add(_for.reversed_condition);
            add(_for.value);
            add(_for.index);
            add(_for.iterator);
            add(_for.body);
        case .WHILE;
            _while := cast(*While) node;
            add(_while.expression);
            add(_while.body);
        case .INLINE_ASSEMBLY;
            add(node.(*Inline_Assembly).expression);
        case .DIRECTIVE_IMPORT;
            _import := cast(*Directive_Import) node;
            add_all(_import.module_parameters);
            add_all(_import.program_parameters);
        case .DIRECTIVE_RUN;
            run := cast(*Directive_Run) node;
            add_all(run.returns);
            add(run.expression);
        case .DIRECTIVE_CHAR;
            add(node.(*Directive_Char).string_literal);
        case .DIRECTIVE_AS;
            add(node.(*Directive_As).expression);
        case .DIRECTIVE_PLACE;
            add(node.(*Directive_Place).expression);
        case .DIRECTIVE_OVERLAY;
            overlay := cast(*Directive_Overlay) node;
            add(overlay.field);
            add(overlay.expression);
        case .DIRECTIVE_TYPE;
            add(node.(*Directive_Type).expression);
        case .DIRECTIVE_CODE;
            add(node.(*Directive_Code).expression);
        case .DIRECTIVE_ADD_CONTEXT;
            add(node.(*Directive_Add_Context).expression);
        case .DIRECTIVE_ASSERT;
            add(node.(*Directive_Assert).condition);
        case .DIRECTIVE_BYTES;
            add(node.(*Directive_Bytes).expression);
        case .DIRECTIVE_NO_RESET;
            add(node.(*Directive_No_Reset).expression);
        case .DIRECTIVE_INSERT;
            insert := cast(*Directive_Insert) node;
            add(insert.scope);
            add(insert.for_expansion_break);
            add(insert.for_expansion_continue);
            add(insert.for_expansion_remove);
            add(insert.expression);
        case .DIRECTIVE_LOCATION;
            add(node.(*Directive_Location).expression);
        case .DIRECTIVE_MODULE_PARAMETERS;
            parameters := cast(*Directive_Module_Parameters) node;
            add_all(parameters.module_parameters);
            add_all(parameters.program_parameters);
            add(parameters.body);
        case .DIRECTIVE_PLACEHOLDER;
            add(node.(*Directive_Placeholder).expression);
        case .DIRECTIVE_PROCEDURE_OF_CALL;
            add(node.(*Directive_Procedure_Of_Call).expression);
        case .DIRECTIVE_PROCEDURE_NAME;
            add(node.(*Directive_Procedure_Name).expression);
        case .DIRECTIVE_PROGRAM_EXPORT;
            add(node.(*Directive_Program_Export).expression);
        case .DIRECTIVE_THIS;
            add_all(node.(*Directive_This).arguments);
        case .DIRECTIVE_POKE_NAME;
            add(node.(*Directive_Poke_Name).operator_overload);
        case .DIRECTIVE_BAKE_ARGUMENTS;
            add(node.(*Directive_Bake_Arguments).expression);
        case .DIRECTIVE_BAKE_CONSTANTS;
            add(node.(*Directive_Bake_Constants).expression);
        case .DIRECTIVE_DYNAMIC_SPECIALIZE;
            add(node.(*Directive_Dynamic_Specialize).expression);
        case .DIRECTIVE_SET_SCOPE;
            add_all(node.(*Directive_Set_Scope).members);
        case .DIRECTIVE_GET_SCOPE;
            add(node.(*Directive_Get_Scope).argument);
        case .DIRECTIVE_BIND_SCOPE;
            bind_scope := cast(*Directive_Bind_Scope) node;
            add(bind_scope.scope);
            add_all(bind_scope.idents);
        case .DIRECTIVE_DISCARD;
            add(node.(*Directive_Discard).expression);
        case .DIRECTIVE_EXISTS;
            exists := cast(*Directive_Exists) node;
            add(exists.expression);
            add(exists.wait_for);
    }
}

MAX_WALK_NODES :: 20_000_000;

collect_nodes :: (root: *Node, nodes: *[..]*Node) {
    walk_tree(root, nodes, (node: *Node, nodes: *[..]*Node) -> bool {
        array_add(nodes, node);
        return true;
    });
}

walk_tree :: (root: *Node, data: *$T, visitor: (node: *Node, data: *T) -> bool) {
    if !root {
        return;
    }

    stack: [..]*Node;
    stack.allocator = temp;
    children: [..]*Node;
    children.allocator = temp;

    array_add(*stack, root);
    visited := 0;

    while stack.count > 0 {
        node := pop(*stack);
        visited += 1;

        if visited > MAX_WALK_NODES {
            break;
        }

        if !visitor(node, data) {
            continue;
        }

        children.count = 0;
        append_children(node, *children);

        for < children {
            if it == node {
                continue;
            }

            array_add(*stack, it);
        }
    }
}

find_nodes :: (root: *Node, $Result: Type, data: *$T, accept: (node: *Node, data: *T) -> bool, limit := -1) -> [..]Result {
    Search :: struct {
        data: *T;
        accept: (node: *Node, data: *T) -> bool;
        limit: int;
        found: [..]Result;
    }

    search: Search;
    search.data = data;
    search.accept = accept;
    search.limit = limit;
    search.found.allocator = temp;

    walk_tree(root, *search, (node: *Node, search: *Search) -> bool {
        if search.limit >= 0 && search.found.count >= search.limit {
            return false;
        }

        if search.accept(node, search.data) {
            array_add(*search.found, cast(Result) node);
        }

        return true;
    });

    return search.found;
}

nodes_of_kind :: (root: *Node, $Result: Type, kind: Node.Kind, limit := -1) -> [..]Result {
    return find_nodes(root, Result, *kind, (node: *Node, kind: *Node.Kind) -> bool {
        return node.kind == kind.*;
    }, limit);
}

find_node :: (root: *Node, $Result: Type, data: *$T, accept: (node: *Node, data: *T) -> bool) -> Result {
    found := find_nodes(root, Result, data, accept, limit=1);
    return ifx found.count > 0 then found[0] else null;
}

type_body_block :: (node: *Node) -> *Block {
    if !node {
        return null;
    }

    if node.kind == {
        case .STRUCT; return node.(*Struct).block;
        case .UNION;  return node.(*Union).block;
        case .ENUM;   return node.(*Enum).block;
    }

    return null;
}

type_body_scope :: (node: *Node) -> *Scope_Decls {
    block := type_body_block(node);
    return get_scope(file_of_node(block), block);
}

decl_name_range :: (decl: *Declaration) -> Range {
    info, synthetic := synthetic_info(decl);
    if synthetic && info.source {
        return identifier_or_node_range(info.source);
    }

    return named_range(decl, decl.name);
}

identifier_or_node_range :: (node: *Node) -> Range {
    if node.kind == .IDENTIFIER {
        return identifier_range(cast(*Identifier) node);
    }

    return node_range(node);
}

identifier_range :: (ident: *Identifier) -> Range {
    return named_range(ident, ident.name);
}

// The name can be longer in the source "my\  _name" is my_name
named_range :: (node: *Node, name: string) -> Range {
    start := node_range(node).start;
    file := file_of_node(node);
    token := ifx file then token_at(file, start) else null;

    if token && token_start(token) == start && token.string_value == name {
        return token_range(token);
    }

    return {start, {start.line, start.character + name.count}};
}

// Unwrap #as, using and polymorphic constant wrappers...
// Declaration that the node is the value of: Name :: <node>
parent_declaration :: (node: *Node) -> *Declaration {
    if !node || !node.parent || node.parent.kind != .DECLARATION {
        return null;
    }

    return cast(*Declaration) node.parent;
}

unwrap_declaration :: (node: *Node) -> *Declaration {
    current := node;

    while current {
        if current.kind == {
            case .DECLARATION;         return cast(*Declaration) current;
            case .DIRECTIVE_AS;         current = current.(*Directive_As).expression;
            case .USING;                current = current.(*Using).expression;
            case .POLYMORPHIC_CONSTANT; current = current.(*Polymorphic_Constant).expression;
            case;                       return null;
        }
    }

    return null;
}

is_range :: (node: *Node) -> bool {
    return node && node.kind == .BINARY_OPERATION && node.(*Binary_Operation).operation == .RANGE;
}

is_compile_time_if :: (node: *Node) -> bool {
    return node && node.kind == .IF && node.(*If).compile_time;
}

enclosing_procedure :: (node: *Node) -> *Procedure {
    current := node;

    while current {
        if current.kind == .PROCEDURE {
            return cast(*Procedure) current;
        }

        current = current.parent;
    }

    return null;
}

is_ancestor :: (ancestor: *Node, node: *Node) -> bool {
    current := node;

    while current {
        if current == ancestor {
            return true;
        }

        current = current.parent;
    }

    return false;
}

node_at_position :: (file: *Source_File, position: Position, data: *$T, accept: (node: *Node, data: *T) -> bool) -> *Node {
    best: *Node;
    best_range: Range;

    for node: file.all_nodes {
        range := node_range(node);
        if (range.start == range.end && range.start == Position.{}) || !range_contains(range, position) {
            continue;
        }

        if (best && !range_contains_range(best_range, range)) || !accept(node, data) {
            continue;
        }

        best = node;
        best_range = range;
    }

    return best;
}

using_of_node :: (node: *Node) -> *Using {
    if node && node.kind == .DIRECTIVE_AS {
        node = node.(*Directive_As).expression;
    }

    return ifx node && node.kind == .USING then cast(*Using) node else null;
}

is_union_tag :: (decl: *Declaration) -> bool {
    parent := decl.parent;
    return parent && parent.kind == .UNION && parent.(*Union).tag == decl;
}

rightmost_member :: (node: *Node) -> *Node {
    current := node;

    while current && current.kind == .BINARY_OPERATION {
        binary_op := cast(*Binary_Operation) current;
        if binary_op.operation != .DOT {
            return null;
        }

        current = binary_op.right;
    }

    return current;
}

is_member_name :: (node: *Node) -> bool {
    parent := node.parent;
    return parent && parent.kind == .BINARY_OPERATION && parent.(*Binary_Operation).operation == .DOT && parent.(*Binary_Operation).right == node;
}

is_callee :: (node: *Node) -> bool {
    parent := node.parent;
    return parent && parent.kind == .PROCEDURE_CALL && parent.(*Procedure_Call).procedure == node;
}

is_unary_pointer :: (node: *Node) -> bool {
    return node && node.kind == .UNARY_OPERATION && node.(*Unary_Operation).operation == .POINTER;
}

node_starting_at :: (nodes: []*$T, position: Position, kind := Node.Kind.UNINITIALIZATED) -> *T {
    for nodes {
        if (kind == .UNINITIALIZATED || it.kind == kind) && it.location.l0 == position.line && it.location.c0 == position.character {
            return it;
        }
    }

    return null;
}

block_members :: (node: *Node) -> []*Node {
    if node.kind == .BLOCK {
        return node.(*Block).members;
    }

    if node.kind == .CASE {
        return node.(*Case).members;
    }

    return [];
}

for_at_keyword :: (file: *Source_File, position: Position) -> *For {
    token := token_at(file, position);
    if !token || token.kind != .KEYWORD_FOR {
        return null;
    }

    return cast(*For) node_starting_at(file.all_nodes, {token.l0, token.c0}, .FOR);
}

scope_node_at_position :: (file: *Source_File, position: Position) -> *Node {
    return node_at_position(file, position, file, (node: *Node, file: *Source_File) -> bool {
        return table_contains(*file.scopes, node);
    });
}

identifier_at_position :: (file: *Source_File, position: Position) -> *Identifier {
    token := identifier_token_at(file, position);
    if !token {
        return null;
    }

    return node_starting_at(file.identifiers, {token.l0, token.c0});
}

declaration_at_position :: (file: *Source_File, position: Position) -> *Declaration {
    token := identifier_token_at(file, position);
    if !token {
        return null;
    }

    for decl: file.declarations {
        name_range := decl_name_range(decl);
        if name_range.start.line == token.l0 && name_range.start.character == token.c0 && decl.name == token.string_value {
            info := synthetic_info(decl);
            if info.implicit {
                continue;
            }

            return decl;
        }
    }

    return null;
}

zero_array :: (array: *[..]$T) {
    memset(array, 0, size_of([..]T));
}
