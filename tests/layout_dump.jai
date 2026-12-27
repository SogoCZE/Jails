// Prints the layout of every struct the compiler typechecks in a program, `bin/jails_tests layout` compares it
// with what the server shows:
//
//   jai tests/layout_dump.jai [-import_dir <modules>] - <file.jai>
//
// S <file> <line> <column> <size> <polymorph> <name>     a struct, the position of its name
// M <line> <column> <offset> <size> <name>               a member of the struct above (line 0 when not found)

#import "Basic";
#import "Compiler";
#import "Hash_Table";

#run {
    set_build_options_dc({do_output=false});

    args := get_build_options().compile_time_command_line;
    if args.count != 1 {
        print("Usage: jai layout_dump.jai - <file.jai>\n");
        return;
    }

    w := compiler_create_workspace("Layout dump");
    options := get_build_options(w);
    options.output_type = .NO_OUTPUT;
    options.import_path = get_build_options().import_path;
    set_build_options(options, w);

    compiler_begin_intercept(w);
    add_build_file(args[0], w);

    structs: [..]*Code_Struct;
    names: Table(*Code_Node, *Code_Declaration);
    by_type: Table(*Type_Info, *Code_Struct);

    remember_names :: (names: *Table(*Code_Node, *Code_Declaration), root: *Code_Node, nodes: []*Code_Node) {
        remember :: (names: *Table(*Code_Node, *Code_Declaration), node: *Code_Node) {
            if node.kind != .DECLARATION {
                return;
            }

            decl := cast(*Code_Declaration) node;
            if decl.expression && decl.expression.kind == .STRUCT {
                table_set(names, decl.expression, decl);
            }
        }

        remember(names, root);

        for nodes {
            remember(names, it);
        }
    }

    while true {
        message := compiler_wait_for_message();
        if message.kind == .COMPLETE {
            break;
        }

        if message.kind != .TYPECHECKED {
            continue;
        }

        typechecked := cast(*Message_Typechecked) message;

        for typechecked.declarations {
            remember_names(*names, it.expression, it.subexpressions);
        }

        for typechecked.procedure_bodies {
            remember_names(*names, it.expression, it.subexpressions);
        }

        for typechecked.structs {
            remember_names(*names, it.expression, it.subexpressions);
            array_add(*structs, it.expression);

            if it.expression.defined_type {
                table_set(*by_type, it.expression.defined_type, it.expression);
            }
        }
    }

    compiler_end_intercept(w);

    for structs {
        info := it.defined_type;
        if !info || info.runtime_size < 0 {
            continue;
        }

        named: *Code_Node = it;
        if info.polymorph_source_struct {
            _, source := table_find(*by_type, info.polymorph_source_struct);
            named = source;
        }

        found, decl := table_find(*names, named);
        if !found || !decl.enclosing_load {
            continue;
        }

        print("S\t%\t%\t%\t%\t%\t%\n", decl.enclosing_load.fully_pathed_filename, decl.l0, decl.c0, info.runtime_size, ifx info.polymorph_source_struct then 1 else 0, decl.name);
        print_members(*by_type, it, 0);
    }
}

print_members :: (by_type: *Table(*Type_Info, *Code_Struct), code: *Code_Struct, base: s64) {
    for member: code.defined_type.members {
        if member.flags & .CONSTANT {
            continue;
        }

        if member.name.count == 0 {
            found, inner := table_find(by_type, member.type);
            if found {
                print_members(by_type, inner, base + member.offset_in_bytes);
            }

            continue;
        }

        line := 0;
        column := 0;

        if code.block {
            for entry: code.block.members {
                if entry.name == member.name {
                    line = entry.l0;
                    column = entry.c0;
                    break;
                }
            }
        }

        print("M\t%\t%\t%\t%\t%\n", line, column, base + member.offset_in_bytes, member.type.runtime_size, member.name);
    }
}
