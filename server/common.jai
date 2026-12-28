Decl_Kind :: enum u8 {
    VARIABLE;
    CONSTANT;
    PROCEDURE;
    MACRO;
    STRUCT;
    UNION;
    ENUM;
    ENUM_MEMBER;
    FIELD;
    PARAMETER;
    TYPE_PARAMETER;
    MODULE;
    LIBRARY;
    TYPE_ALIAS;
    LOOP_VARIABLE;
}

synthetic_info :: (decl: *Declaration) -> Synthetic_Info, bool {
    file := file_of_node(decl);
    if !file {
        return {}, false;
    }

    ok, info := table_find(*file.synthetic, decl);
    return info, ok;
}

is_in_type_body :: (decl: *Declaration) -> bool {
    if is_union_tag(decl) {
        return true;
    }

    parent := decl.parent;

    while parent {
        if parent.kind == .BLOCK {
            if scope_node_is_type(parent) {
                return true;
            }

            owner := parent.parent;
            if is_compile_time_if(owner) {
                parent = owner.parent;
                continue;
            }

            return false;
        }

        if parent.kind == .USING || parent.kind == .DIRECTIVE_AS || parent.kind == .DIRECTIVE_OVERLAY || parent.kind == .TAGGED_UNION_BINDING {
            parent = parent.parent;
            continue;
        }

        return false;
    }

    return false;
}

is_parameter :: (decl: *Declaration) -> bool {
    parent := decl.parent;

    while parent {
        if parent.kind == .PROCEDURE {
            proc := cast(*Procedure) parent;

            for proc.arguments {
                if unwrap_declaration(it) == decl {
                    return true;
                }
            }

            return false;
        }

        if parent.kind == .RETURN_VALUE {
            return true;
        }

        if parent.kind == .USING || parent.kind == .POLYMORPHIC_CONSTANT {
            parent = parent.parent;
            continue;
        }

        return false;
    }

    return false;
}

decl_kind :: (decl: *Declaration, allow_type_evaluation := true) -> Decl_Kind {
    info, synthetic := synthetic_info(decl);
    if synthetic {
        if info.kind == {
            case .ENUM_MEMBER;     return .ENUM_MEMBER;
            case .LOOP_VALUE;      return .LOOP_VARIABLE;
            case .LOOP_INDEX;      return .LOOP_VARIABLE;
            case .TYPE_PARAMETER;  return .TYPE_PARAMETER;
            case .LAMBDA_ARGUMENT; return .PARAMETER;
            case .COMPOUND_ITEM;
                if scope_node_is_type(decl.parent) {
                    return .FIELD;
                }

                return ifx decl.const then Decl_Kind.CONSTANT else .VARIABLE;
        }
    }

    if is_enum_body(decl.parent) {
        return .ENUM_MEMBER;
    }

    if decl.parent && decl.parent.kind == .DIRECTIVE_ADD_CONTEXT {
        return .FIELD; // #add_context name: T; is a member of Context
    }

    if decl.expression {
        expression := decl.expression;
        if expression.kind == {
            case .PROCEDURE;
                proc := cast(*Procedure) expression;
                if proc.flags & .MACRO {
                    return .MACRO;
                }

                return .PROCEDURE;

            case .DIRECTIVE_BAKE_ARGUMENTS; return .PROCEDURE;
            case .STRUCT;                   return .STRUCT;
            case .UNION;                    return .UNION;
            case .ENUM;                     return .ENUM;
            case .DIRECTIVE_IMPORT;         return .MODULE;
            case .DIRECTIVE_LIBRARY;        return .LIBRARY;
            case .DIRECTIVE_TYPE;           return .TYPE_ALIAS;
        }
    }

    if is_parameter(decl) {
        return ifx is_type_type_node(decl.type_inst) then Decl_Kind.TYPE_PARAMETER else .PARAMETER;
    }

    // Parameters of a poly struct are like procedure parameters: struct (T: Type, N: int)
    if is_struct_parameter(decl) {
        if decl.parent.kind == .POLYMORPHIC_CONSTANT || !decl.type_inst || is_type_type_node(decl.type_inst) {
            return .TYPE_PARAMETER;
        }

        return .PARAMETER;
    }

    if is_in_type_body(decl) && !decl.const {
        return .FIELD;
    }

    if decl.const {
        if decl.expression && allow_type_evaluation {
            evaluated := type_of_declaration(decl);
            if evaluated.is_type {
                if evaluated.ty && evaluated.ty.kind == .STRUCT {
                    return .STRUCT;
                }

                if evaluated.ty && evaluated.ty.kind == .ENUM {
                    return .ENUM;
                }

                if evaluated.ty && evaluated.ty.kind == .UNION {
                    return .UNION;
                }

                return .TYPE_ALIAS;
            }

            if evaluated.ty && evaluated.ty.kind == .PROCEDURE {
                return .PROCEDURE;
            }
        }

        return .CONSTANT;
    }

    return .VARIABLE;
}

decl_kind_name :: (kind: Decl_Kind) -> string {
    if kind == {
        case .VARIABLE;       return "variable";
        case .CONSTANT;       return "constant";
        case .PROCEDURE;      return "procedure";
        case .MACRO;          return "macro";
        case .STRUCT;         return "struct";
        case .UNION;          return "union";
        case .ENUM;           return "enum";
        case .ENUM_MEMBER;    return "enum member";
        case .FIELD;          return "field";
        case .PARAMETER;      return "parameter";
        case .TYPE_PARAMETER; return "type parameter";
        case .MODULE;         return "module";
        case .LIBRARY;        return "library";
        case .TYPE_ALIAS;     return "type";
        case .LOOP_VARIABLE;  return "loop variable";
    }

    return "";
}

is_local_declaration :: (decl: *Declaration) -> bool {
    kind := decl_kind(decl);
    if kind == .PARAMETER || kind == .LOOP_VARIABLE || kind == .TYPE_PARAMETER {
        return true;
    }

    return enclosing_procedure(decl) != null && !is_in_type_body(decl) && kind != .ENUM_MEMBER;
}

resolve_identifier_declarations :: (ident: *Identifier) -> []*Declaration {
    if !is_cacheable_node(ident) {
        return resolve_identifier_declarations_uncached(ident);
    }

    ok, cached := find_guarded(*context.server.ident_cache, *context.server.provisional.idents, ident);
    if ok {
        return cached;
    }

    truncations_before := context.server.truncation_count;
    result := array_copy(resolve_identifier_declarations_uncached(ident),, analysis_allocator());

    // Hover and navigation take the first one.
    if result.count > 1 {
        _, index := array_find(result, pick_declaration(result));
        result[0], result[index] = result[index], result[0];
    }

    store_guarded(
        *context.server.ident_cache,
        *context.server.provisional.idents,
        ident,
        result,
        truncations_before,
        result.count == 0
    );

    return result;
}

resolve_identifier_declarations_uncached :: (ident: *Identifier) -> []*Declaration {
    file := file_of_node(ident);
    if !file {
        return [];
    }

    ok, own := table_find(*file.ident_decl, ident);
    if ok {
        return single_declaration(own);
    }

    parent := ident.parent;

    outer := owner_of_named_value(ident);
    if outer {
        if outer.kind == {
            // Module parameters: #import "Basic"()(MEMORY_DEBUGGER = true);
            case .DIRECTIVE_IMPORT;
                module := module_of_import_node(cast(*Directive_Import) outer, file);
                return ifx module then module_scope_named(module, ident.name) else [];

            case .PROCEDURE_CALL;
                call := cast(*Procedure_Call) outer;

                // Context changes of a call: foo(x,, allocator = temp)
                if array_find(call.context_changes, parent) {
                    return lookup_member(value_of(context_type_of(ident)), ident.name).decls;
                }

                // Named argument: foo(name = value) also for poly struct: Table(K = string)
                params := call_parameters(call);
                index := parameter_index_for_argument(params, 0, ident.name);
                return ifx index >= 0 then single_declaration(params[index]) else [];

            case .RETURN;
                decl := named_return_value(ident);
                return ifx decl then single_declaration(decl) else [];

            // Struct literal field: Foo.{name = value}
            case .LITERAL;
                literal := cast(*Literal) outer;
                if literal.value_type == .STRUCT {
                    literal_type := eval_expression(literal);
                    if is_known(literal_type) {
                        return lookup_member(value_of(literal_type.ty), ident.name).decls;
                    }
                }

                return [];
        }
    }

    // .MEMBER with an inferred type
    if parent && parent.kind == .UNARY_OPERATION && parent.(*Unary_Operation).operation == .DOT {
        expected := expected_type_of(parent);
        if !is_known(expected) {
            return [];
        }

        return lookup_member(type_value(expected.ty), ident.name).decls;
    }

    in_member, base := member_base_of(ident);
    decls: []*Declaration;
    if in_member {
        decls = lookup_member(base, ident.name).decls;
    } else {
        decls = lookup_identifier(ident);
    }

    // Overloaded callee: pick best candidate
    if decls.count > 1 && is_callee(ident) {
        resolution := resolve_call(cast(*Procedure_Call) parent, base);
        if resolution.best.decl {
            return single_declaration(resolution.best.decl);
        }
    }

    return decls;
}

// Node with `name = value` (call, struct literal, return...) where the identifier is the name.
owner_of_named_value :: (ident: *Identifier) -> *Node {
    parent := ident.parent;
    if !parent || parent.kind != .BINARY_OPERATION {
        return null;
    }

    binary_op := cast(*Binary_Operation) parent;
    return ifx binary_op.operation == .ASSIGN && binary_op.left == ident then binary_op.parent else null;
}

named_return_value :: (ident: *Identifier) -> *Declaration {
    owner := owner_of_named_value(ident);
    if !owner || owner.kind != .RETURN {
        return null;
    }

    proc := returned_procedure(cast(*Return) owner);
    if proc {
        for proc.returns {
            decl := ifx it then unwrap_declaration(it.expression) else null;
            if decl && decl.name == ident.name {
                return decl;
            }
        }
    }

    return null;
}

single_declaration :: (decl: *Declaration) -> []*Declaration {
    result := NewArray(1, *Declaration,, temp);
    result[0] = decl;
    return result;
}

Cursor :: struct {
    position: Position;
    token: *Token;
    ident: *Identifier;
    decls: []*Declaration;
    range: Range;
}

cursor_at :: (file: *Source_File, position: Position) -> Cursor {
    cursor: Cursor;
    cursor.position = position;
    cursor.token = identifier_token_at(file, position);
    if !cursor.token {
        return cursor;
    }

    cursor.range = token_range(cursor.token);

    decl := declaration_at_position(file, position);
    if decl {
        cursor.decls = single_declaration(decl);
        return cursor;
    }

    cursor.ident = identifier_at_position(file, position);
    if cursor.ident {
        cursor.decls = resolve_identifier_declarations(cursor.ident);
    }

    return cursor;
}

// Comments above declaration etc
declaration_doc_comment :: (decl: *Declaration) -> string {
    file := file_of_node(decl);
    if !file {
        return "";
    }

    return doc_comment_at(file, decl.location.l0, decl.location.c0);
}

doc_comment_at :: (file: *Source_File, line: int, column: int) -> string {
    if !starts_line(file, line, column) {
        return "";
    }

    lines: [..]string;
    lines.allocator = temp;

    index := -1;

    for * file.comments {
        if it.l0 >= line {
            break;
        }

        index = it_index;
    }

    expected_line := line - 1;
    i := index;

    while i >= 0 {
        comment := *file.comments[i];
        if comment_last_line(comment) != expected_line {
            break;
        }

        if !starts_line(file, comment.l0, comment.c0) {
            break;
        }

        array_insert_at(*lines, clean_comment_text(comment.string_value, comment.multiline), 0);
        expected_line = comment.l0 - 1;
        i -= 1;
    }

    if lines.count == 0 {
        for * file.comments {
            if it.l0 == line && it.c0 > column && !it.multiline {
                return clean_comment_text(it.string_value, false);
            }

            if it.l0 > line {
                break;
            }
        }

        return "";
    }

    return join(..lines, separator="\n",, temp);
}

clean_comment_text :: (text: string, multiline: bool) -> string {
    if !multiline {
        stripped := text;

        while stripped.count > 0 && stripped[0] == #char "/" {
            stripped = slice(stripped, 1, stripped.count - 1);
        }

        if stripped.count > 0 && stripped[0] == #char " " {
            stripped = slice(stripped, 1, stripped.count - 1);
        }

        return trim_right(stripped);
    }

    // Remove leading * from block comments
    result: [..]string;
    result.allocator = temp;

    for line: split(text, "\n",, temp) {
        trimmed := trim(line);

        while trimmed.count > 0 && trimmed[0] == #char "*" {
            trimmed = trim_left(slice(trimmed, 1, trimmed.count - 1));
        }

        array_add(*result, trimmed);
    }

    while result.count > 0 && result[0].count == 0 {
        array_ordered_remove_by_index(*result, 0);
    }

    while result.count > 0 && result[result.count-1].count == 0 {
        result.count -= 1;
    }

    return join(..result, separator="\n",, temp);
}

collapse_whitespace :: (text: string) -> string {
    result := talloc_string(text.count);
    count := 0;
    last_space := false;

    for char: text {
        is_space := char == #char " " || char == #char "\t" || char == #char "\n" || char == #char "\r";
        if is_space && last_space {
            continue;
        }

        result[count] = ifx is_space then #char " " else char;
        count += 1;
        last_space = is_space;
    }

    result.count = count;
    return trim(result);
}

declaration_type_text :: (decl: *Declaration, env: *Poly_Env = null) -> string {
    bound := bound_type(decl.type_inst, env);
    if bound {
        return type_to_string(bound);
    }

    written := written_type_text(decl);
    if written.count > 0 {
        return written;
    }

    evaluated := type_of_declaration(decl);
    return ifx is_known(evaluated) then eval_to_string(evaluated) else "";
}

written_type_text :: (decl: *Declaration) -> string {
    if !decl.type_inst {
        return "";
    }

    return collapse_whitespace(node_text(file_of_node(decl), decl.type_inst));
}

value_type_text :: (decl: *Declaration, env: *Poly_Env = null) -> string {
    evaluated := type_of_declaration(decl, env);
    return ifx is_known(evaluated) && !evaluated.is_type then eval_to_string(evaluated) else "";
}

// s64 :: s64; in builtins file is a type of the language itself so we show only its name
is_builtin_type_declaration :: (decl: *Declaration) -> bool {
    if !decl.const || !decl.expression || decl.expression.kind != .IDENTIFIER {
        return false;
    }

    if decl.expression.(*Identifier).name != decl.name {
        return false;
    }

    return is_builtin_declaration(decl);
}

// String and Any have members, __String and __Any in builtins file show them..
builtin_type_structure :: (decl: *Declaration) -> *Declaration {
    if !decl || !is_builtin_type_declaration(decl) {
        return null;
    }

    return builtin_type_structure_of(primitive_type(decl.name));
}

builtin_type_structure_of :: (type: *Ty) -> *Declaration {
    return builtin_declaration_named(builtin_container_name(type));
}

builtin_container_name :: (type: *Ty) -> string {
    if !type {
        return "";
    }

    if type.kind == {
        case .STRING; return "__String";
        case .ANY;    return "__Any";

        case .ARRAY;
            if type.array_kind == .DYNAMIC {
                return "__Resizable_Array";
            }

            return ifx type.array_kind == .FIXED then "__Fixed_Array" else "__Array_View";
    }

    return "";
}

builtin_declaration_named :: (name: string) -> *Declaration {
    if !context.server.builtin_module {
        return null;
    }

    decls := module_scope_named(context.server.builtin_module, name);
    if decls.count == 0 {
        return null;
    }

    return decls[0];
}

declaration_signature :: (decl: *Declaration, include_value := true, env: *Poly_Env = null, wrap := false) -> string {
    file := file_of_node(decl);
    kind := decl_kind(decl);
    name := decl.name;

    if is_builtin_type_declaration(decl) {
        return name;
    }

    if kind == {
        case .PROCEDURE; #through;
        case .MACRO;
            proc := procedure_of_declaration(decl);
            if proc {
                prefix := tprint("% :: ", name);
                return with_directives(tprint("%1%2", prefix, procedure_signature_text(proc, env, prefix.count, wrap)), proc);
            }

        case .STRUCT; #through;
        case .UNION;
            prefix := tprint("% :: %", name, ifx kind == .UNION then "union" else "struct");
            poly_args := polymorphic_arguments_of(decl.expression);
            if poly_args.count > 0 {
                prefix = signature_text(file, poly_args, null, env, tprint("% ", prefix), wrap=wrap);
            }

            // union kind: Kind
            tag := ifx decl.expression && decl.expression.kind == .UNION then decl.expression.(*Union).tag else null;
            if tag {
                return tprint("% %", prefix, collapse_whitespace(node_text(file, tag)));
            }

            return prefix;

        case .ENUM;
            expression := decl.expression;
            if expression && expression.kind == .ENUM {
                _enum := cast(*Enum) expression;
                keyword := ifx _enum.is_enum_flags then "enum_flags" else "enum";
                if _enum.type {
                    return tprint("% :: % %", name, keyword, node_text(file, _enum.type));
                }

                return tprint("% :: %", name, keyword);
            }

            return tprint("% :: enum", name);

        case .MODULE;
            expression := decl.expression;
            if expression && expression.kind == .DIRECTIVE_IMPORT {
                return tprint("% :: #import \"%\"", name, expression.(*Directive_Import).module);
            }

        case .LIBRARY;
            expression := decl.expression;
            if expression && expression.kind == .DIRECTIVE_LIBRARY {
                return tprint("% :: #library \"%\"", name, expression.(*Directive_Library).name);
            }

        case .ENUM_MEMBER;
            owner := parent_declaration(enum_of_member(decl));
            prefix := ifx owner && owner.name.count > 0 then tprint("%.", owner.name) else "";
            if decl.expression {
                return tprint("%1%2 :: %3", prefix, name, collapse_whitespace(node_text(file, decl.expression)));
            }

            value := enum_member_value_text(decl);
            if value.count > 0 {
                return tprint("%1%2 :: %3", prefix, name, value);
            }

            return tprint("%1%2", prefix, name);

        case .TYPE_PARAMETER;
            // Poly struct parameters are written without $
            dollar := ifx decl.parent && (decl.parent.kind == .STRUCT || decl.parent.kind == .UNION) then "" else "$";
            evaluated := type_of_declaration(decl, env);
            if evaluated.is_type && evaluated.ty && evaluated.ty.kind != .POLYMORPHIC {
                return tprint("%1%2 = %3", dollar, name, type_to_string(evaluated.ty));
            }

            // $T/Vector2 or $T/interface
            info, synthetic := synthetic_info(decl);
            restricted := ifx synthetic then restricted_type_parameter(info) else null;
            if restricted {
                return collapse_whitespace(node_text(file, restricted));
            }

            return tprint("%1%2: Type", dollar, name);
    }

    // We print type alias like like "int :: s64" not like "int : s64 : s64" because it would look kinda weird...
    if decl.const && !decl.type_inst && decl.expression && type_of_declaration(decl).is_type {
        return tprint("% :: %", name, collapse_whitespace(node_text(file, decl.expression)));
    }

    type_text := declaration_type_text(decl, env);

    value_text: string;

    if include_value && decl.expression && (decl.const || kind == .FIELD || kind == .PARAMETER) {
        value_text = declaration_value_text(decl, 80);
    }

    if decl.type_inst {
        if value_text.count > 0 {
            if decl.const {
                return tprint("% : % : %", name, type_text, value_text);
            }

            return tprint("%: % = %", name, type_text, value_text);
        }

        return tprint("%: %", name, type_text);
    }

    if decl.const {
        if value_text.count > 0 {
            if type_text.count > 0 && type_text != "?" && !value_shows_type(decl.expression) {
                return tprint("% : % : %", name, type_text, value_text);
            }

            return tprint("% :: %", name, value_text);
        }

        return tprint("% :: %", name, type_text);
    }

    if type_text.count > 0 {
        return tprint("%: %", name, type_text);
    }

    return name;
}

is_literal_node :: (node: *Node) -> bool {
    return node && node.kind == .LITERAL && node.(*Literal).value_type != .STRUCT && node.(*Literal).value_type != .ARRAY;
}

value_shows_type :: (node: *Node) -> bool {
    return node && node.kind == .LITERAL && node.(*Literal).value_type == .STRUCT && node.(*Literal).struct_literal_info.type != null;
}

declaration_value_text :: (decl: *Declaration, max_length: int) -> string {
    if !decl.expression {
        return "";
    }

    text := collapse_whitespace(node_text(file_of_node(decl), decl.expression));
    if text.count > max_length {
        text = tprint("%...", slice(text, 0, max_length - 3));
    }

    return text;
}

enum_of_member :: (decl: *Declaration) -> *Enum {
    info, synthetic := synthetic_info(decl);
    if synthetic && info.kind == .ENUM_MEMBER {
        return cast(*Enum) info.owner;
    }

    parent := decl.parent;

    while parent {
        if parent.kind == .ENUM {
            return cast(*Enum) parent;
        }

        if parent.kind != .BLOCK && parent.kind != .IF {
            return null;
        }

        parent = parent.parent;
    }

    return null;
}

enum_member_value_text :: (decl: *Declaration) -> string {
    value, known := enum_member_value(decl);
    if !known {
        return "";
    }

    _enum := enum_of_member(decl);
    if _enum.is_enum_flags {
        return tprint("0x%", formatInt(value, base=16));
    }

    return tprint("%", value);
}

completion_kind :: (kind: Decl_Kind) -> LSP_Completion_Item_Kind {
    if kind == {
        case .VARIABLE;       return .VARIABLE;
        case .CONSTANT;       return .CONSTANT;
        case .PROCEDURE;      return .FUNCTION;
        case .MACRO;          return .FUNCTION;
        case .STRUCT;         return .STRUCT;
        case .UNION;          return .STRUCT;
        case .ENUM;           return .ENUM;
        case .ENUM_MEMBER;    return .ENUM_MEMBER;
        case .FIELD;          return .FIELD;
        case .PARAMETER;      return .VARIABLE;
        case .TYPE_PARAMETER; return .TYPE_PARAMETER;
        case .MODULE;         return .MODULE;
        case .LIBRARY;        return .MODULE;
        case .TYPE_ALIAS;     return .CLASS;
        case .LOOP_VARIABLE;  return .VARIABLE;
    }

    return .TEXT;
}

symbol_kind :: (kind: Decl_Kind) -> LSP_Symbol_Kind {
    if kind == {
        case .VARIABLE;       return .VARIABLE;
        case .CONSTANT;       return .CONSTANT;
        case .PROCEDURE;      return .FUNCTION;
        case .MACRO;          return .FUNCTION;
        case .STRUCT;         return .STRUCT;
        case .UNION;          return .STRUCT;
        case .ENUM;           return .ENUM;
        case .ENUM_MEMBER;    return .ENUM_MEMBER;
        case .FIELD;          return .FIELD;
        case .PARAMETER;      return .VARIABLE;
        case .TYPE_PARAMETER; return .TYPE_PARAMETER;
        case .MODULE;         return .MODULE;
        case .LIBRARY;        return .PACKAGE;
        case .TYPE_ALIAS;     return .CLASS;
        case .LOOP_VARIABLE;  return .VARIABLE;
    }

    return .VARIABLE;
}

request_file :: (request: *Request) -> *Source_File {
    ensure_analysis();

    params := request_params(request, LSP_Text_Document_Params);
    file := document_from_uri(params.textDocument.uri);
    if !file {
        lsp_respond_null(request.id);
        return null;
    }

    if context.server.analysis_dirty {
        ensure_analysis();
    }

    return file;
}

request_file_position :: (request: *Request) -> *Source_File, Position {
    file := request_file(request);
    if !file {
        return null, {};
    }

    return file, get_request_position(request, file);
}

get_request_position :: (request: *Request, file: *Source_File) -> Position {
    params := request_params(request, LSP_Text_Document_Position_Params);
    return read_position(file, params.position);
}

markup_content :: (value: string) -> *LSP_Markup_Content {
    content := New(LSP_Markup_Content,, temp);
    content.kind = LSP_MARKUP_MARKDOWN;
    content.value = value;
    return content;
}

markdown_code_block :: (builder: *String_Builder, code: string) {
    append(builder, "```jai\n");
    append(builder, code);
    append(builder, "\n```");
}

decl_full_range :: (decl: *Declaration) -> Range {
    range := node_range(decl);
    name_range := decl_name_range(decl);
    if range.end < name_range.end || (range.start == range.end) {
        return name_range;
    }

    if name_range.start < range.start {
        range.start = name_range.start;
    }

    return range;
}

named_parameter_owner :: (decl: *Declaration) -> *Node {
    _, synthetic := synthetic_info(decl);
    if synthetic {
        return null;
    }

    parent := decl.parent;

    while parent && (parent.kind == .USING || parent.kind == .POLYMORPHIC_CONSTANT) {
        parent = parent.parent;
    }

    if !parent {
        return null;
    }

    if parent.kind == .PROCEDURE && is_parameter(decl) {
        return parent;
    }

    if parent.kind == .STRUCT || parent.kind == .UNION {
        return parent;
    }

    return null;
}

used_only_in_its_file :: (decl: *Declaration) -> bool {
    if !is_local_declaration(decl) {
        return false;
    }

    owner := named_parameter_owner(decl);
    if owner && !enclosing_procedure(owner.parent) {
        return false;
    }

    return !is_bound_by_macro(decl) && !is_seen_through_scope(decl);
}

parsed_files :: (with_builtin := true) -> [..]*Source_File {
    result: [..]*Source_File;
    result.allocator = temp;

    for context.server.all_files {
        if it.parsed && (with_builtin || !it.is_builtin) {
            array_add(*result, it);
        }
    }

    return result;
}

// False when the key was already there.
add_to_seen :: (seen: *Table($K, bool), key: K) -> bool {
    if table_contains(seen, key) {
        return false;
    }

    table_add(seen, key, true);
    return true;
}

copy_strings :: (source: []string) -> [..]string {
    result: [..]string;

    for source {
        array_add(*result, copy_string(it));
    }

    return result;
}

free_strings :: (list: *[..]string) {
    for list.* {
        free(it);
    }

    array_reset(list);
}

zero_array :: (array: *[..]$T) {
    memset(array, 0, size_of([..]T));
}

milliseconds_between :: (start: Apollo_Time, end: Apollo_Time) -> float64 {
    return to_float64_seconds(end - start) * 1000.0;
}

milliseconds_since :: (start: Apollo_Time) -> float64 {
    return milliseconds_between(start, current_time_monotonic());
}

files_that_can_see :: (decl: *Declaration) -> [..]*Source_File {
    result: [..]*Source_File;
    result.allocator = temp;
    file := file_of_node(decl);
    if !file {
        return result;
    }

    if used_only_in_its_file(decl) {
        array_add(*result, file);
        return result;
    }

    ensure_workspace_parsed();

    return parsed_files();
}

files_that_can_name :: (decl: *Declaration) -> [..]*Source_File {
    result: [..]*Source_File;
    result.allocator = temp;

    file := file_of_node(decl);
    if !file {
        return result;
    }

    visibility := Visibility.FILE;

    for file.top_decls {
        if it.decl == decl {
            visibility = it.visibility;
            break;
        }
    }

    module := file.module;
    if visibility == .FILE || !module {
        array_add(*result, file);
        return result;
    }

    if array_find(always_visible_modules(null), module) {
        return parsed_files();
    }

    // A file can be in more modules.
    seen: Table(*Source_File, bool);
    seen.allocator = temp;

    add_files :: (result: *[..]*Source_File, seen: *Table(*Source_File, bool), files: []*Source_File) {
        for files {
            if add_to_seen(seen, it) {
                array_add(result, it);
            }
        }
    }

    exporters := modules_of_file(file);

    for exporters {
        add_files(*result, *seen, it.files);
    }

    if visibility != .EXPORT {
        return result;
    }

    modules: [..]*Module;
    modules.allocator = temp;

    for context.server.all_modules {
        if !array_find(exporters, it) && is_in_graph(it) {
            array_add(*modules, it);
        }
    }

    grown := true;

    while grown {
        grown = false;

        for modules {
            if !array_find(exporters, it) && imports_any(it, exporters, true) {
                array_add(*exporters, it);
                grown = true;
            }
        }
    }

    for modules {
        if imports_any(it, exporters, false) {
            add_files(*result, *seen, it.files);
        }
    }

    return result;
}

imports_any :: (importer: *Module, modules: []*Module, passed_on_only: bool) -> bool {
    for file: importer.files {
        for * file.imports {
            if !it.active || !it.module || (passed_on_only && !is_export_import(it, importer)) {
                continue;
            }

            if array_find(modules, it.module) {
                return true;
            }
        }
    }

    return false;
}

word_prefix_at :: (file: *Source_File, position: Position) -> string, Range {
    line := line_text(file, position.line);
    end := min(position.character, line.count);

    start := end;

    while start > 0 && is_identifier_byte(line[start - 1]) {
        start -= 1;
    }

    return slice(line, start, end - start), {{position.line, start}, {position.line, end}};
}
