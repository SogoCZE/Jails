bind_file :: (file: *Source_File) {
    for file.top_nodes {
        collect_nodes(it, *file.all_nodes);
    }

    for node: file.all_nodes {
        if node.kind == .IDENTIFIER {
            identifier := cast(*Identifier) node;
            array_add(*file.identifiers, identifier);

            if array_find(BUILD_PROCEDURES, identifier.name) {
                file.builds_programs = true;
            }
        }

        if node.kind == .DIRECTIVE_RUN {
            file.runs_code = true;
        }

        if node.kind == .DECLARATION {
            array_add(*file.declarations, cast(*Declaration) node);
        }
    }

    process_top_level(file, file.top_nodes, .EXPORT, true);

    for file.top_decls {
        file.has_main ||= it.active && it.decl.name == "main";
    }

    count := file.all_nodes.count;

    for i: 0..count-1 {
        node := file.all_nodes[i];
        if node.kind == {
            case .BLOCK;
                if is_compile_time_if(node.parent) && is_active_static_branch(cast(*If) node.parent, node) {
                    continue;
                }

                if node.parent && node.parent.kind == .ENUM {
                    bind_enum_block(file, cast(*Enum) node.parent, cast(*Block) node);
                } else {
                    bind_block(file, node, node.(*Block).members);
                }

            case .CASE;
                bind_block(file, node, node.(*Case).members);
            case .PROCEDURE;
                bind_procedure(file, cast(*Procedure) node);
            case .STRUCT; #through;
            case .UNION;
                bind_poly_arguments(file, node, polymorphic_arguments_of(node));
                bind_union_tag(file, node);
            case .FOR;
                bind_for(file, cast(*For) node);
            case .WHILE;
                bind_while(file, cast(*While) node);
            case .QUICK_LAMBDA;
                bind_quick_lambda(file, cast(*Quick_Lambda) node);
        }
    }

    for * file.imports {
        if it.scope && !it.decl && !it.is_using {
            scope := get_or_create_scope(file, it.scope);
            array_add(*scope.imports, it);
        }
    }
}

get_scope :: (file: *Source_File, node: *Node) -> *Scope_Decls {
    if !file {
        return null;
    }

    _, scope := table_find(*file.scopes, node);
    return scope;
}

#scope_file

get_or_create_scope :: (file: *Source_File, node: *Node) -> *Scope_Decls {
    existing := table_find_pointer(*file.scopes, node);
    if existing {
        return existing.*;
    }

    scope := New(Scope_Decls);
    table_add(*file.scopes, node, scope);
    return scope;
}

make_synthetic :: (file: *Source_File, name: string, source: *Node, parent: *Node, kind: Synthetic_Kind, owner: *Node, index := 0) -> *Declaration {
    decl := New(Declaration);
    decl.name = name;
    decl.parent = parent;
    if source {
        decl.location = source.location;
    }

    array_add(*file.declarations, decl);
    table_add(*file.synthetic, decl, {kind=kind, owner=owner, index=index, source=source});

    if source && source.kind == .IDENTIFIER {
        table_set(*file.ident_decl, cast(*Identifier) source, decl);
    }

    return decl;
}

add_top_declaration :: (file: *Source_File, decl: *Declaration, visibility: Visibility, _using: *Using, active: bool) {
    array_add(*file.top_decls, {decl, visibility, active});

    if decl.expression && decl.expression.kind == .DIRECTIVE_IMPORT {
        add_import(file, cast(*Directive_Import) decl.expression, decl, visibility, _using, active);
    }
}

process_top_level :: (file: *Source_File, nodes: []*Node, visibility: Visibility, active: bool) {
    for node: nodes {
        if !node {
            continue;
        }

        if node.kind == {
            case .DIRECTIVE_SET_SCOPE;
                scope := cast(*Directive_Set_Scope) node;
                scope_visibility: Visibility;

                if scope.scope_kind == {
                    case .EXPORT; scope_visibility = .EXPORT;
                    case .MODULE; scope_visibility = .MODULE;
                    case .FILE;   scope_visibility = .FILE;
                }

                array_add(*file.scope_directives, scope);
                process_top_level(file, scope.members, scope_visibility, active);

            case .DECLARATION;
                add_top_declaration(file, cast(*Declaration) node, visibility, null, active);

            case .COMPOUND_DECLARATION;
                for compound_declarations(file, cast(*Compound_Declaration) node, null) {
                    array_add(*file.top_decls, {it, visibility, active});
                }

            case .OPERATOR_OVERLOAD;
                if is_operator_declaration(node) {
                    array_add(*file.top_operators, {cast(*Operator_Overload) node, visibility, active});
                }

            case .DIRECTIVE_IMPORT;
                add_import(file, cast(*Directive_Import) node, null, visibility, null, active);

            case .DIRECTIVE_LOAD;
                _load := cast(*Directive_Load) node;
                path := load_target_path(file, _load);
                if path.count > 0 {
                    array_add(*file.loads, {node=_load, path=copy_string(path), active=active});
                }

            case .USING;
                _using := cast(*Using) node;
                if _using.expression && _using.expression.kind == .DECLARATION {
                    add_top_declaration(file, cast(*Declaration) _using.expression, visibility, _using, active);
                } else if _using.expression && _using.expression.kind == .DIRECTIVE_IMPORT {
                    add_import(file, cast(*Directive_Import) _using.expression, null, visibility, _using, active);
                } else {
                    array_add(*file.usings, {_using, visibility});
                }

            case .IF;
                if is_compile_time_if(node) {
                    for static_if_branches(cast(*If) node) {
                        process_top_level(file, it.nodes, visibility, active && it.active);
                    }
                }

            case .DIRECTIVE_MODULE_PARAMETERS;
                params := cast(*Directive_Module_Parameters) node;

                for parameter_declarations(params.module_parameters) {
                    array_add(*file.top_decls, {it, .MODULE, active});
                }

                for parameter_declarations(params.program_parameters) {
                    array_add(*file.top_decls, {it, .MODULE, active});
                }

                // Types of the parameters, importers don't see them.
                process_top_level(file, .[params.body], .MODULE, active);

            case .DIRECTIVE_ADD_CONTEXT;
                add_context_node := cast(*Directive_Add_Context) node;
                decl := unwrap_declaration(add_context_node.expression);
                if decl {
                    array_add(*file.add_contexts, {decl, visibility, active});
                }

            case .DIRECTIVE_PROGRAM_EXPORT;
                program_export := cast(*Directive_Program_Export) node;
                if program_export.expression && program_export.expression.kind == .DECLARATION {
                    array_add(*file.top_decls, {cast(*Declaration) program_export.expression, visibility, active});
                }

            case .BLOCK;
                process_top_level(file, node.(*Block).members, visibility, active);
        }
    }
}

add_import :: (file: *Source_File, node: *Directive_Import, decl: *Declaration, visibility: Visibility, _using: *Using, active: bool, scope: *Node = null) {
    info: Import_Info;
    info.node = node;
    info.decl = decl;
    info.visibility = visibility;
    info.is_using = _using != null;
    info.using_node = _using;
    info.active = active;
    info.scope = scope;
    array_add(*file.imports, info);
}

add_local_import :: (file: *Source_File, node: *Node, decl: *Declaration, _using: *Using, scope: *Node) {
    if !enclosing_procedure(scope) {
        return;
    }

    add_import(file, cast(*Directive_Import) node, decl, .FILE, _using, true, scope);
}

add_block_declaration :: (file: *Source_File, scope: *Scope_Decls, decl: *Declaration, _using: *Using, parent: *Node) {
    array_add(*scope.decls, decl);

    if decl.expression && decl.expression.kind == .DIRECTIVE_IMPORT {
        add_local_import(file, decl.expression, decl, _using, parent);
    }
}

// Declaration under #as, using or both
add_wrapped_declaration :: (scope: *Scope_Decls, node: *Node) {
    decl := unwrap_declaration(node);
    if decl {
        array_add(*scope.decls, decl);
    }

    if using_of_node(node) {
        array_add(*scope.usings, node);
    }
}

collect_block_members :: (file: *Source_File, scope: *Scope_Decls, members: []*Node, parent: *Node) {
    for member: members {
        if !member {
            continue;
        }

        if member.kind == {
            case .DECLARATION;
                add_block_declaration(file, scope, cast(*Declaration) member, null, parent);

            case .COMPOUND_DECLARATION;
                for compound_declarations(file, cast(*Compound_Declaration) member, parent) {
                    array_add(*scope.decls, it);
                }

            case .USING;
                _using := cast(*Using) member;
                if _using.expression && _using.expression.kind == .DECLARATION {
                    add_block_declaration(file, scope, cast(*Declaration) _using.expression, _using, parent);
                } else if _using.expression && _using.expression.kind == .DIRECTIVE_IMPORT {
                    add_local_import(file, _using.expression, null, _using, parent);
                }

                array_add(*scope.usings, member);

            case .DIRECTIVE_IMPORT;
                add_local_import(file, member, null, null, parent);

            case .DIRECTIVE_AS;
                add_wrapped_declaration(scope, member);

            case .DIRECTIVE_OVERLAY;
                add_wrapped_declaration(scope, member.(*Directive_Overlay).expression);

            case .IF;
                if is_compile_time_if(member) {
                    for static_if_branches(cast(*If) member) {
                        if it.active {
                            collect_block_members(file, scope, it.nodes, parent);
                        }
                    }
                }

            case .UNION; #through;
            case .STRUCT;
                // Anonymous struct/union (in a struct or a procedure), its members are accessible directly
                block := type_body_block(member);
                if block {
                    collect_block_members(file, scope, block.members, parent);
                }

            case .DIRECTIVE_SET_SCOPE;
                collect_block_members(file, scope, member.(*Directive_Set_Scope).members, parent);

            case .TAGGED_UNION_BINDING;
                binding := cast(*Tagged_Union_Binding) member;
                decl := unwrap_declaration(binding.member);
                if decl {
                    array_add(*scope.decls, decl);
                }
        }
    }
}

bind_block :: (file: *Source_File, node: *Node, members: []*Node) {
    scope := get_or_create_scope(file, node);
    collect_block_members(file, scope, members, node);
}

bind_enum_block :: (file: *Source_File, _enum: *Enum, block: *Block) {
    bind_enum_members(file, _enum, get_or_create_scope(file, block), block.members, block);
}

bind_enum_members :: (file: *Source_File, _enum: *Enum, scope: *Scope_Decls, members: []*Node, parent: *Node) {
    for member, index: members {
        if !member {
            continue;
        }

        if member.kind == {
            case .IDENTIFIER;
                ident := cast(*Identifier) member;
                decl := make_synthetic(file, ident.name, ident, parent, .ENUM_MEMBER, _enum);
                decl.const = true;
                members[index] = decl;
                array_add(*scope.decls, decl);

            case .DECLARATION;
                decl := cast(*Declaration) member;
                decl.const = true;
                array_add(*scope.decls, decl);

            case .IF;
                if is_compile_time_if(member) {
                    for static_if_branches(cast(*If) member) {
                        bind_enum_members(file, _enum, scope, it.nodes, ifx it.node.kind == .BLOCK then it.node else parent);
                    }
                }
        }
    }
}

collect_type_parameters :: (file: *Source_File, scope: *Scope_Decls, root: *Node, owner: *Node) {
    Data :: struct {
        file: *Source_File;
        scope: *Scope_Decls;
        owner: *Node;
    }

    data := Data.{file, scope, owner};

    walk_tree(root, *data, (node: *Node, data: *Data) -> bool {
        if node.kind == .PROCEDURE {
            return false;
        }

        ident := polymorphic_identifier(node);
        if ident {
            for data.scope.decls {
                if it.name == ident.name {
                    return true;
                }
            }

            decl := make_synthetic(data.file, ident.name, ident, data.owner, .TYPE_PARAMETER, data.owner);
            decl.const = true;
            array_add(*data.scope.decls, decl);
        }

        return true;
    });
}

bind_procedure :: (file: *Source_File, proc: *Procedure) {
    scope := get_or_create_scope(file, proc);

    for argument: proc.arguments {
        if !argument {
            continue;
        }

        if argument.kind == .USING {
            array_add(*scope.usings, argument);
        }

        bind_parameter(file, scope, argument, proc, argument.kind == .POLYMORPHIC_CONSTANT);
    }
}

bind_parameter :: (file: *Source_File, scope: *Scope_Decls, argument: *Node, owner: *Node, const: bool) {
    decl := unwrap_declaration(argument);
    if !decl {
        return;
    }

    array_add(*scope.decls, decl);

    if const {
        decl.const = true;
    }

    if decl.type_inst {
        collect_type_parameters(file, scope, decl.type_inst, owner);
    }
}

bind_poly_arguments :: (file: *Source_File, node: *Node, arguments: []*Node) {
    if arguments.count == 0 {
        return;
    }

    scope := get_or_create_scope(file, node);

    for argument: arguments {
        bind_parameter(file, scope, argument, node, true);
    }
}

// The tag of a tagged union is its first member
// @TODO: Is this ok? ...
bind_union_tag :: (file: *Source_File, node: *Node) {
    if node.kind != .UNION || !node.(*Union).block {
        return;
    }

    tag := unwrap_declaration(node.(*Union).tag);
    if tag {
        scope := get_or_create_scope(file, node.(*Union).block);
        array_insert_at(*scope.decls, tag, 0);
    }
}

bind_for :: (file: *Source_File, _for: *For) {
    scope := get_or_create_scope(file, _for);

    bind_loop_variable :: (file: *Source_File, scope: *Scope_Decls, _for: *For, named: *Node, default_name: string, kind: Synthetic_Kind) {
        name := default_name;
        source: *Node = _for.iterator;
        if named && named.kind == .IDENTIFIER {
            name = named.(*Identifier).name;
            source = named;
        }

        decl := make_synthetic(file, name, source, _for, kind, _for);
        mark_implicit_loop_variable(file, decl, source, named);
        array_add(*scope.decls, decl);
    }

    bind_loop_variable(file, scope, _for, _for.value, "it", .LOOP_VALUE);

    // A range (for 0..n) has no it_index
    if !is_range(_for.iterator) || _for.index {
        bind_loop_variable(file, scope, _for, _for.index, "it_index", .LOOP_INDEX);
    }
}

// while loop := condition { break loop; }
bind_while :: (file: *Source_File, _while: *While) {
    if !_while.expression || _while.expression.kind != .DECLARATION {
        return;
    }

    scope := get_or_create_scope(file, _while);
    array_add(*scope.decls, cast(*Declaration) _while.expression);
}

mark_implicit_loop_variable :: (file: *Source_File, decl: *Declaration, source: *Node, named: *Node) {
    if source == named {
        return;
    }

    table_remove(*file.ident_decl, cast(*Identifier) source);
    info := table_find_pointer(*file.synthetic, decl);
    if info {
        info.implicit = true;
    }
}

bind_quick_lambda :: (file: *Source_File, lambda: *Quick_Lambda) {
    scope := get_or_create_scope(file, lambda);

    index := 0;

    for argument: lambda.arguments {
        if !argument {
            continue;
        }

        if argument.kind == .IDENTIFIER {
            ident := cast(*Identifier) argument;
            decl := make_synthetic(file, ident.name, ident, lambda, .LAMBDA_ARGUMENT, lambda, index);
            array_add(*scope.decls, decl);
            index += 1;
        } else if argument.kind == .COMMA_SEPARATED_EXPRESSION {
            for member: argument.(*Comma_Separated_Expression).members {
                if member && member.kind == .IDENTIFIER {
                    ident := cast(*Identifier) member;
                    decl := make_synthetic(file, ident.name, ident, lambda, .LAMBDA_ARGUMENT, lambda, index);
                    array_add(*scope.decls, decl);
                }

                index += 1;
            }
        } else {
            decl := unwrap_declaration(argument);
            if decl {
                array_add(*scope.decls, decl);
            }
        }
    }
}

#scope_export

compound_declarations :: (file: *Source_File, compound: *Compound_Declaration, parent: *Node) -> []*Declaration {
    found, cached := table_find(*file.compound_cache, compound);
    if found {
        return cached;
    }

    result: [..]*Declaration;
    defer table_add(*file.compound_cache, compound, result);

    index := 0;

    for member: compound.members {
        defer index += 1;

        if member.kind != .COMPOUND_DECLARATION_ITEM {
            continue;
        }

        item := cast(*Compound_Declaration_Item) member;
        if item.item_kind != .DECLARATION || !item.expression || item.expression.kind != .IDENTIFIER {
            continue;
        }

        ident := cast(*Identifier) item.expression;
        decl := make_synthetic(file, ident.name, ident, parent, .COMPOUND_ITEM, compound, index);
        decl.const = compound.const;
        array_add(*result, decl);
    }

    return result;
}
