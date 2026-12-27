// Results of the analysis computed lazily and dropped when any file changes
Analysis :: struct {
    analysis_pool: Pool;
    analysis_generation := 1;
    analysis_dirty := true;

    added_context_generation := 0;

    using caches: Analysis_Caches;

    caching_depth := 0;

    // Cycle guards and provisional results are on the heap they keep their memory between generations.
    decl_in_progress: Table(*Declaration, bool);
    eval_in_progress: Table(*Node, bool);
    call_in_progress: Table(*Procedure_Call, bool);
    scope_in_progress: Table(*Node, bool);
    provisional: Provisional_Results;

    // Only for one request
    poly_decl_types: Table(Poly_Declaration, Eval, hash_poly_declaration, same_poly_declaration);
    constant_values: Table(Poly_Declaration, Constant_Value, hash_poly_declaration, same_poly_declaration);

    truncation_count := 0;
    eval_depth := 0;
    lookup_depth := 0;
    layout_depth := 0;
}

// Every member must be a Table, reset_analysis_caches() sets the allocator of all members
Analysis_Caches :: struct {
    decl_type_cache: Table(*Declaration, Eval);
    named_type_cache: Table(*Node, *Ty);
    file_scopes: Table(*Source_File, *File_Scope);
    eval_cache: Table(*Node, Eval);
    call_cache: Table(*Procedure_Call, Call_Resolution);
    ident_cache: Table(*Identifier, []*Declaration);
    block_macro_calls_cache: Table(*Node, []Macro_Call);
    macro_call_sites_cache: Table(*Procedure, []*Procedure_Call);
    caller_declarations_cache: Table(*Procedure_Call, []*Declaration);
    code_insertions_cache: Table(*Node, Code_Insertion);
    used_scope_cache: Table(*Using, []Member);
    layout_cache: Table(*Node, Layout);
    compiled_picks: Table(*Declaration, Compiled_Pick);
    certain_types: Table(*Declaration, bool); // Only the certain ones, see certain_type()
}

init_analysis :: () {
    set_allocators(*context.server.analysis_pool, context.default_allocator);

    #insert #run allocator_assignments(Provisional_Results, "context.server.provisional", "context.default_allocator");
    context.server.decl_in_progress.allocator = context.default_allocator;
    context.server.eval_in_progress.allocator = context.default_allocator;
    context.server.call_in_progress.allocator = context.default_allocator;
    context.server.scope_in_progress.allocator = context.default_allocator;
    context.server.poly_decl_types.allocator = context.default_allocator;
    context.server.constant_values.allocator = context.default_allocator;
}

reset_analysis_caches :: (caches: *Analysis_Caches, allocator: Allocator) {
    caches.* = {};
    #insert #run allocator_assignments(Analysis_Caches, "caches", "allocator");
}

allocator_assignments :: ($T: Type, target: string, allocator: string) -> string {
    builder: String_Builder;

    for (cast(*Type_Info_Struct) type_info(T)).members {
        print_to_builder(*builder, "%.%.allocator = %;\n", target, it.name, allocator);
    }

    return builder_to_string(*builder);
}

ensure_analysis :: () {
    if !context.server.analysis_dirty {
        return;
    }

    context.server.analysis_dirty = false;
    start := current_time_monotonic();

    rebuild_graph();

    release(*context.server.analysis_pool);
    context.server.analysis_generation += 1;
    reset_type_caches();

    context.server.message_timing.analysis_reset = true;
    context.server.message_timing.analysis_reset_ms += milliseconds_since(start);
}

mark_analysis_dirty :: () {
    context.server.analysis_dirty = true;
}

analysis_allocator :: () -> Allocator {
    return pool_allocator(*context.server.analysis_pool);
}

result_allocator :: () -> Allocator {
    if context.server.caching_depth > 0 {
        return analysis_allocator();
    }

    return temp;
}

Guarded_Entry :: struct {
    truncations_before: int;
    cacheable: bool;
}

enter_guarded :: (in_progress: *Table($K, bool), key: K, cacheable: bool) -> Guarded_Entry, ok: bool {
    if table_contains(in_progress, key) {
        context.server.truncation_count += 1;
        return {}, false;
    }

    table_set(in_progress, key, true);
    if cacheable {
        context.server.caching_depth += 1;
    }

    return {context.server.truncation_count, cacheable}, true;
}

leave_guarded :: (in_progress: *Table($K, bool), key: K, entry: Guarded_Entry) {
    if entry.cacheable {
        context.server.caching_depth -= 1;
    }

    table_remove(in_progress, key);

    server := context.server;
    if server.decl_in_progress.count + server.eval_in_progress.count + server.call_in_progress.count + server.scope_in_progress.count == 0 {
        forget_provisional_results();
    }
}

store_guarded :: (cache: *$T/Table, provisional: *[..]T.Key_Type, key: T.Key_Type, value: T.Value_Type, truncations_before: int, unresolved: bool) {
    table_set(cache, key, value);

    if unresolved && context.server.truncation_count != truncations_before {
        array_add(provisional, key);
    }
}

find_guarded :: (cache: *$T/Table, provisional: *[..]T.Key_Type, key: T.Key_Type) -> found: bool, value: T.Value_Type {
    found, value := table_find(cache, key);

    if found && provisional.count > 0 && array_find(provisional.*, key) {
        context.server.truncation_count += 1;
    }

    return found, value;
}

File_Scope :: struct {
    generation: int;
    decls: Table(string, [..]*Declaration);
    imports: [..]*Import_Info;
    usings: [..]*Using;
    lookup_cache: Table(string, []*Declaration);
    lookup_all_cache: Table(string, []*Declaration);

    operators: [..]*Operator_Overload;
    operators_ready: bool;
}

get_file_scope :: (file: *Source_File) -> *File_Scope {
    ok, scope := table_find(*context.server.file_scopes, file);
    if ok && scope.generation == context.server.analysis_generation {
        return scope;
    }

    push_allocator(analysis_allocator());
    scope = New(File_Scope);
    scope.generation = context.server.analysis_generation;
    scope.lookup_cache.allocator = analysis_allocator();
    scope.lookup_all_cache.allocator = analysis_allocator();

    for *top_decl: file.top_decls {
        if !top_decl.active || top_decl.visibility != .FILE {
            continue;
        }

        add_to_decl_table(*scope.decls, top_decl.decl);
    }

    for *import_info: file.imports {
        if import_info.active && !import_info.scope && import_info.visibility == .FILE && import_info.module && import_info.decl && import_info.is_using {
            array_add(*scope.imports, import_info);
        }
    }

    for *using_info: file.usings {
        if using_info.visibility == .FILE {
            array_add(*scope.usings, using_info.node);
        }
    }

    table_set(*context.server.file_scopes, file, scope);
    return scope;
}

add_to_decl_table :: (table: *Table(string, [..]*Declaration), decl: *Declaration) {
    if decl.name.count == 0 {
        return;
    }

    array_add(find_or_add(table, decl.name), decl);
}

ensure_module_scope :: (module: *Module) {
    if module.scope_generation == context.server.analysis_generation {
        return;
    }

    module.scope_generation = context.server.analysis_generation;

    push_allocator(analysis_allocator());
    module.scope_data = {};

    for file: module.files {
        for *top_decl: file.top_decls {
            if !top_decl.active || top_decl.visibility == .FILE {
                continue;
            }

            add_to_decl_table(*module.scope, top_decl.decl);

            if top_decl.visibility == .EXPORT {
                add_to_decl_table(*module.exports, top_decl.decl);
            }
        }

        for top_operator: file.top_operators {
            if !top_operator.active || top_operator.visibility == .FILE {
                continue;
            }

            array_add(*module.operators, top_operator.overload);

            if top_operator.visibility == .EXPORT {
                array_add(*module.export_operators, top_operator.overload);
            }
        }

        for *import_info: file.imports {
            // Local imports are in the scope of their block.
            if !import_info.active || !import_info.module || import_info.scope {
                continue;
            }

            // Named imports under #scope_file are in the file scope.
            if import_info.decl && import_info.visibility == .FILE {
                continue;
            }

            if import_info.decl && !import_info.is_using {
                continue;
            }

            array_add(*module.imports, import_info);

            if is_export_import(import_info, module) {
                array_add(*module.export_imports, import_info);
            }
        }

        for *using_info: file.usings {
            if using_info.visibility != .FILE {
                array_add(*module.usings, using_info.node);
            }
        }
    }
}

is_export_import :: (import_info: *Import_Info, module: *Module) -> bool {
    return import_info.active && import_info.module && !import_info.scope && import_info.is_using && import_info.visibility == .EXPORT && module.kind != .PROGRAM;
}

module_exports_named :: (module: *Module, name: string) -> []*Declaration {
    ensure_module_scope(module);
    ok, decls := table_find(*module.exports, name);
    if module.export_imports.count == 0 || (ok && !all_procedures(decls)) {
        return decls;
    }

    result: [..]*Declaration;
    result.allocator = temp;
    path := module_path(module);

    add_exports_named(module, name, *result, *path);

    return result;
}

// Procedures of the reexported modules are overloads of the modules own procedures anything else hides them.
add_exports_named :: (module: *Module, name: string, result: *[..]*Declaration, path: *[..]*Module, procedures_only := false) {
    ensure_module_scope(module);
    found, decls := table_find(*module.exports, name);
    if found {
        for decls {
            if !procedures_only || declaration_is_procedure(it) {
                array_add_if_unique(result, it);
            }
        }

        if !procedures_only && !all_procedures(decls) {
            return;
        }

        procedures_only = true;
    }

    for module.export_imports {
        add_imported_named(it, name, result, path, procedures_only);
    }
}

module_path :: (module: *Module) -> [..]*Module {
    path: [..]*Module;
    path.allocator = temp;
    array_add(*path, module);
    return path;
}

add_imported_named :: (import_info: *Import_Info, name: string, result: *[..]*Declaration, path: *[..]*Module, procedures_only := false) {
    target := import_info.module;
    if !target || array_find(path.*, target) || !using_filter_allows(import_info.using_node, name) {
        return;
    }

    array_add(path, target);
    defer path.count -= 1;

    add_exports_named(target, name, result, path, procedures_only);
}

Exported_Decl :: struct {
    decl: *Declaration;
    exporter: *Module;
}

module_exports :: (module: *Module) -> [..]Exported_Decl {
    result: [..]Exported_Decl;
    result.allocator = temp;
    path := module_path(module);

    add_module_exports(module, *result, *path);

    // A module reexported by two of the imports is there twice.
    if module.export_imports.count > 0 {
        remove_duplicate_exports(*result);
    }

    return result;
}

remove_duplicate_exports :: (exports: *[..]Exported_Decl) {
    seen: Table(*Declaration, bool);
    seen.allocator = temp;
    kept := 0;

    for exports.* {
        if !add_to_seen(*seen, it.decl) {
            continue;
        }

        exports.*[kept] = it;
        kept += 1;
    }

    exports.count = kept;
}

add_module_exports :: (module: *Module, result: *[..]Exported_Decl, path: *[..]*Module) {
    ensure_module_scope(module);

    for decls: module.exports {
        for decls {
            array_add(result, {it, module});
        }
    }

    for module.export_imports {
        add_imported_exports(it, result, path);
    }
}

add_imported_exports :: (import_info: *Import_Info, result: *[..]Exported_Decl, path: *[..]*Module) {
    target := import_info.module;
    if !target || array_find(path.*, target) {
        return;
    }

    start := result.count;

    array_add(path, target);
    add_module_exports(target, result, path);
    path.count -= 1;

    if !using_filters_names(import_info.using_node) {
        return;
    }

    kept := start;

    for index: start..result.count-1 {
        entry := result.*[index];

        if using_filter_allows(import_info.using_node, entry.decl.name) {
            result.*[kept] = entry;
            kept += 1;
        }
    }

    result.count = kept;
}

exported_module_closure :: (module: *Module) -> [..]*Module {
    result: [..]*Module;
    result.allocator = temp;
    array_add(*result, module);

    index := 0;

    while index < result.count {
        current := result[index];
        index += 1;

        ensure_module_scope(current);

        for current.export_imports {
            if it.module && !array_find(result, it.module) {
                array_add(*result, it.module);
            }
        }
    }

    return result;
}

module_scope_named :: (module: *Module, name: string) -> []*Declaration {
    ensure_module_scope(module);
    _, decls := table_find(*module.scope, name);
    return decls;
}

is_local_decl_visible :: (decl: *Declaration, scope_node: *Node, position: Position, only_constants: bool, ignore_order := false) -> bool {
    if decl.const {
        return true;
    }

    if only_constants {
        return false;
    }

    if ignore_order {
        return true;
    }

    if scope_node.kind == {
        case .BLOCK; #through;
        case .CASE;
            // In struct/union body the order dont matter.
            if body_owner(scope_node) {
                return true;
            }

            start := node_range(decl).start;
            return start <= position;
    }

    return true;
}

for_scope_applies :: (scope_node: *Node, child: *Node, position: Position) -> bool {
    if scope_node.kind != .FOR {
        return true;
    }

    _for := scope_node.(*For);
    body := _for.body;
    if !body {
        return false;
    }

    if child == body {
        return true;
    }

    if child && (child == _for.iterator || child == _for.value || child == _for.index || child == _for.expansion) {
        return false;
    }

    return range_contains(node_range(body), position);
}

is_procedure_boundary :: (node: *Node) -> bool {
    return node.kind == .PROCEDURE || node.kind == .STRUCT || node.kind == .UNION || node.kind == .ENUM;
}

Scope_Walk :: struct {
    file: *Source_File;
    position: Position;
    node: *Node;
    scope: *Scope_Decls;
    only_constants: bool;
    ignore_order: bool;

    child: *Node;
    next: *Node;
}

scope_walk :: (from: *Node, file: *Source_File, position: Position) -> Scope_Walk {
    walk: Scope_Walk;
    walk.file = file;
    walk.position = position;
    walk.next = from;
    return walk;
}

next_scope :: (walk: *Scope_Walk) -> bool {
    if walk.node {
        if is_procedure_boundary(walk.node) {
            node := walk.node;
            is_local_macro := node.kind == .PROCEDURE && (node.(*Procedure).flags & .MACRO) && enclosing_procedure(node.parent) != null;
            if is_local_macro {
                walk.ignore_order = true;
            } else {
                walk.only_constants = true;
            }
        }

        walk.child = walk.node;
    }

    walk.node = walk.next;
    if !walk.node {
        return false;
    }

    walk.next = walk.node.parent;
    walk.scope = get_scope(walk.file, walk.node);
    if walk.scope && !for_scope_applies(walk.node, walk.child, walk.position) {
        walk.scope = null;
    }

    return true;
}

decl_visible :: (walk: *Scope_Walk, decl: *Declaration) -> bool {
    return is_local_decl_visible(decl, walk.node, walk.position, walk.only_constants, walk.ignore_order);
}

using_visible :: (walk: *Scope_Walk, using_node: *Node) -> bool {
    is_type_scope := scope_node_is_type(walk.node);
    if walk.only_constants && !is_type_scope {
        return false;
    }

    if (walk.node.kind == .BLOCK || walk.node.kind == .CASE) && !is_type_scope {
        return node_range(using_node).start <= walk.position;
    }

    return true;
}

sees_macro_declarations :: (walk: *Scope_Walk) -> bool {
    return !walk.only_constants && (walk.node.kind == .BLOCK || walk.node.kind == .CASE) && !scope_node_is_type(walk.node);
}

MAX_LOOKUP_DEPTH :: 32;

lookup_identifier :: (ident: *Identifier) -> []*Declaration {
    file := file_of_node(ident);
    if !file {
        return [];
    }

    ok, decl := table_find(*file.ident_decl, ident);
    if ok {
        return single_declaration(decl);
    }

    return lookup_name(ident.name, ident, node_range(ident).start, file);
}

lookup_name :: (name: string, from: *Node, position: Position, file: *Source_File, stop_at_first := true) -> []*Declaration {
    result: [..]*Declaration;
    result.allocator = temp;

    if context.server.lookup_depth > MAX_LOOKUP_DEPTH {
        context.server.truncation_count += 1;
        return result;
    }

    context.server.lookup_depth += 1;
    defer context.server.lookup_depth -= 1;

    walk := scope_walk(from, file, position);

    procedures_only := false;

    while next_scope(*walk) {
        code := inserted_code(walk.node, walk.child);
        if code && !procedures_only {
            hidden := add_inserted_declarations(code, name, *result);
            if result.count > 0 || hidden {
                return result;
            }
        }

        scope := walk.scope;
        if !scope {
            continue;
        }

        for decl: scope.decls {
            if decl.name == name && decl_visible(*walk, decl) && (!procedures_only || declaration_is_procedure(decl)) {
                array_add(*result, decl);
            }
        }

        for scope.imports {
            path := module_path(file.module);
            add_imported_named(it, name, *result, *path, procedures_only);
        }

        if result.count > 0 {
            if !all_procedures(result) {
                return result;
            }

            procedures_only = true;
        }

        if procedures_only {
            continue;
        }

        for using_node: scope.usings {
            if using_visible(*walk, using_node) {
                array_add(*result, ..members_named_from_using(using_node, name));
            }
        }

        if result.count > 0 {
            return result;
        }

        if sees_macro_declarations(*walk) {
            array_add(*result, ..macro_declarations(walk.node, name, position));

            if result.count > 0 {
                return result;
            }
        }
    }

    if file {
        local_count := result.count;
        lookup_global(name, file, *result, stop_at_first);

        if procedures_only {
            kept := local_count;
            for index: local_count..result.count-1 {
                if declaration_is_procedure(result[index]) {
                    result[kept] = result[index];
                    kept += 1;
                }
            }

            result.count = kept;
        }
    }

    return result;
}

Macro_Call :: struct {
    position: Position;
    call: *Procedure_Call;
    macro: *Procedure;
}

block_macro_calls :: (block: *Node) -> []Macro_Call {
    ok, cached := table_find(*context.server.block_macro_calls_cache, block);
    if ok {
        return cached;
    }

    table_set(*context.server.block_macro_calls_cache, block, []);

    calls: [..]Macro_Call;
    calls.allocator = analysis_allocator();

    for member: block_members(block) {
        if !member || member.kind != .PROCEDURE_CALL {
            continue;
        }

        call := cast(*Procedure_Call) member;
        if !call.procedure || call.procedure.kind != .IDENTIFIER {
            continue;
        }

        ident := cast(*Identifier) call.procedure;
        decls := lookup_identifier(ident);

        for decl: decls {
            proc := procedure_of_declaration(decl);
            if proc && (proc.flags & .MACRO) && proc.body {
                array_add(*calls, {node_range(call).start, call, proc});
                break;
            }
        }
    }

    table_set(*context.server.block_macro_calls_cache, block, calls);
    return calls;
}

macro_declarations :: (block: *Node, name: string, position: Position) -> []*Declaration {
    result: [..]*Declaration;
    result.allocator = temp;

    for call: block_macro_calls(block) {
        if !(call.position <= position) {
            continue;
        }

        for caller_declarations(call.call, call.macro) {
            if name.count == 0 || it.name == name {
                array_add(*result, it);
            }
        }
    }

    return result;
}

scope_node_is_type :: (node: *Node) -> bool {
    owner := body_owner(node);
    return owner && owner.kind != .ENUM;
}

is_enum_body :: (node: *Node) -> bool {
    owner := body_owner(node);
    return owner && owner.kind == .ENUM;
}

body_owner :: (node: *Node) -> *Node {
    if !node || node.kind != .BLOCK || !node.parent {
        return null;
    }

    owner := node.parent;
    if owner.kind == .ENUM {
        return owner;
    }

    if (owner.kind == .STRUCT || owner.kind == .UNION) && !is_local_anonymous_type(owner) {
        return owner;
    }

    return null;
}

is_local_anonymous_type :: (node: *Node) -> bool {
    parent := node.parent;

    while parent && parent.kind == .BLOCK && is_compile_time_if(parent.parent) {
        parent = parent.parent.parent;
    }

    return parent && parent.kind == .BLOCK && !scope_node_is_type(parent);
}

lookup_global :: (name: string, file: *Source_File, result: *[..]*Declaration, stop_at_first: bool) {
    file_scope := get_file_scope(file);
    cache := ifx stop_at_first then *file_scope.lookup_cache else *file_scope.lookup_all_cache;
    ok, cached := table_find(cache, name);
    if ok {
        for cached {
            array_add_if_unique(result, it);
        }

        return;
    }

    found: [..]*Declaration;
    found.allocator = temp;
    truncations_before := context.server.truncation_count;
    lookup_global_uncached(name, file, *found, stop_at_first);

    for found {
        array_add_if_unique(result, it);
    }

    if found.count > 0 || context.server.truncation_count == truncations_before {
        table_set(cache, copy_string(name,, analysis_allocator()), array_copy(found,, analysis_allocator()));
    }
}

lookup_global_uncached :: (name: string, file: *Source_File, result: *[..]*Declaration, stop_at_first: bool) {
    module := file.module;

    add_all :: (result: *[..]*Declaration, decls: []*Declaration) {
        for decls {
            array_add_if_unique(result, it);
        }
    }

    file_scope := get_file_scope(file);
    ok, file_decls := table_find(*file_scope.decls, name);
    if ok {
        add_all(result, file_decls);
    }

    // A #scope_file declaration hides the one of the module
    if result.count > 0 && stop_at_first && !all_procedures(result.*) {
        return;
    }

    if module {
        add_all(result, module_scope_named(module, name));
    }

    if result.count > 0 && stop_at_first && !all_procedures(result.*) {
        return;
    }

    for visible_imports(file) {
        path := module_path(module);
        add_imported_named(it, name, result, *path);
    }

    if result.count > 0 && stop_at_first && !all_procedures(result.*) {
        return;
    }

    for using_node: global_usings(file) {
        add_all(result, members_named_from_using(using_node, name));
    }

    if result.count > 0 && stop_at_first {
        return;
    }

    for always_visible_modules(module) {
        add_all(result, module_exports_named(it, name));

        if result.count > 0 && stop_at_first {
            return;
        }
    }
}

visible_imports :: (file: *Source_File) -> [..]*Import_Info {
    result: [..]*Import_Info;
    result.allocator = temp;

    add :: (result: *[..]*Import_Info, import_info: *Import_Info) {
        if !import_info.module {
            return;
        }

        if !using_filters_names(import_info.using_node) {
            for result.* {
                if it.module == import_info.module && !using_filters_names(it.using_node) {
                    return;
                }
            }
        }

        array_add(result, import_info);
    }

    for get_file_scope(file).imports {
        add(*result, it);
    }

    module := file.module;
    if module {
        ensure_module_scope(module);

        for module.imports {
            add(*result, it);
        }
    }

    return result;
}

imported_modules :: (file: *Source_File) -> [..]*Module {
    result: [..]*Module;
    result.allocator = temp;

    for visible_imports(file) {
        array_add_if_unique(*result, it.module);
    }

    return result;
}

global_usings :: (file: *Source_File) -> [..]*Using {
    result: [..]*Using;
    result.allocator = temp;
    array_add(*result, ..get_file_scope(file).usings);

    module := file.module;
    if module {
        ensure_module_scope(module);
        array_add(*result, ..module.usings);
    }

    return result;
}

// Preload, Runtime_Support and builtins are visible everywhere but only their exported declarations...
always_visible_modules :: (from: *Module) -> [..]*Module {
    result: [..]*Module;
    result.allocator = temp;

    add :: (result: *[..]*Module, module: *Module, from: *Module) {
        if module && module != from {
            array_add(result, module);
        }
    }

    add(*result, context.server.preload_module, from);
    add(*result, context.server.runtime_support_module, from);
    add(*result, context.server.builtin_module, from);
    return result;
}

all_procedures :: (decls: []*Declaration) -> bool {
    for decls {
        if !declaration_is_procedure(it) {
            return false;
        }
    }

    return true;
}

declaration_is_procedure :: (decl: *Declaration) -> bool {
    if !decl.expression {
        return false;
    }

    expression := decl.expression;
    if expression.kind == .PROCEDURE {
        return true;
    }

    if expression.kind == .DIRECTIVE_BAKE_ARGUMENTS {
        return true;
    }

    return false;
}

members_named_from_using :: (node: *Node, name: string) -> []*Declaration {
    the_using, base := using_target(node);
    if !base.ty || !using_filter_allows(the_using, name) {
        return [];
    }

    if !base.scope {
        return lookup_member(base, name).decls;
    }

    result: [..]*Declaration;
    result.allocator = temp;

    for used_scope_members(the_using, base.scope) {
        if it.decl.name == name {
            array_add(*result, it.decl);
        }
    }

    return result;
}

using_target :: (node: *Node) -> *Using, Eval {
    the_using := using_of_node(node);
    if !the_using {
        return null, {};
    }

    return the_using, eval_using_target(the_using);
}

using_filters_names :: (_using: *Using) -> bool {
    return _using && (_using.filter_type == .ONLY || _using.filter_type == .EXCEPT);
}

// @TODO: ,map and a computed list we dont evaluate yet, they let everything through...
using_filter_allows :: (_using: *Using, name: string) -> bool {
    if !using_filters_names(_using) || _using.filter_expression {
        return true;
    }

    listed := false;

    for _using.filters {
        if is_identifier_named(it, name) || (is_string_literal(it) && it.(*Literal)._string == name) {
            listed = true;
            break;
        }
    }

    return ifx _using.filter_type == .ONLY then listed else !listed;
}

is_identifier_named :: (node: *Node, name: string) -> bool {
    return node && node.kind == .IDENTIFIER && node.(*Identifier).name == name;
}

eval_using_target :: (_using: *Using) -> Eval {
    if !_using.expression {
        return {};
    }

    decl := unwrap_declaration(_using.expression);
    if decl {
        return type_of_declaration(decl);
    }

    return eval_expression(_using.expression);
}

Visible_Decl :: struct {
    decl: *Declaration;
    local: bool;
    from_module: *Module;
}

collect_visible_declarations :: (from: *Node, position: Position, file: *Source_File, out: *[..]Visible_Decl, include_globals := true, scope_depth := 0) {
    seen: Table(string, bool);
    seen.allocator = temp;

    add :: (out: *[..]Visible_Decl, seen: *Table(string, bool), decl: *Declaration, local: bool, module: *Module, allow_overloads := false) {
        if decl.name.count == 0 {
            return;
        }

        if !add_to_seen(seen, decl.name) && !allow_overloads {
            return;
        }

        array_add(out, {decl, local, module});
    }

    add_exports :: (out: *[..]Visible_Decl, seen: *Table(string, bool), exports: []Exported_Decl) {
        for exports {
            add(out, seen, it.decl, false, it.exporter, true);
        }
    }

    add_imported :: (out: *[..]Visible_Decl, seen: *Table(string, bool), import_info: *Import_Info, module: *Module) {
        exports: [..]Exported_Decl;
        exports.allocator = temp;
        path := module_path(module);

        add_imported_exports(import_info, *exports, *path);
        add_exports(out, seen, exports);
    }

    walk := scope_walk(from, file, position);

    while next_scope(*walk) {
        code := inserted_code(walk.node, walk.child);
        if code {
            insertion := code_insertions(code);

            for insertion.names {
                add(out, *seen, it.decl, true, null);
            }

            for insertion.elsewhere {
                elsewhere: [..]Member;
                elsewhere.allocator = temp;
                collect_scope_members(it, *elsewhere, scope_depth);

                for elsewhere {
                    add(out, *seen, it.decl, true, null);
                }
            }

            if insertion.hidden {
                break;
            }
        }

        scope := walk.scope;
        if !scope {
            continue;
        }

        for decl: scope.decls {
            if decl_visible(*walk, decl) {
                add(out, *seen, decl, true, null);
            }
        }

        for using_node: scope.usings {
            if using_visible(*walk, using_node) {
                for all_members_from_using(using_node) {
                    add(out, *seen, it.decl, true, null);
                }
            }
        }

        for scope.imports {
            add_imported(out, *seen, it, file.module);
        }

        if sees_macro_declarations(*walk) {
            for macro_declarations(walk.node, "", position) {
                add(out, *seen, it, true, null);
            }
        }
    }

    if !include_globals {
        return;
    }

    module := file.module;
    file_scope := get_file_scope(file);

    for decls: file_scope.decls {
        for decls {
            add(out, *seen, it, false, module, true);
        }
    }

    if module {
        ensure_module_scope(module);

        for decls: module.scope {
            for decls {
                add(out, *seen, it, false, module, true);
            }
        }
    }

    for visible_imports(file) {
        add_imported(out, *seen, it, module);
    }

    for using_node: global_usings(file) {
        for all_members_from_using(using_node) {
            add(out, *seen, it.decl, false, null);
        }
    }

    for always_visible_modules(module) {
        add_exports(out, *seen, module_exports(it));
    }
}

all_members_from_using :: (node: *Node) -> []Member {
    the_using, base := using_target(node);
    if !base.ty {
        return [];
    }

    result: [..]Member;
    result.allocator = temp;

    members := ifx base.scope then used_scope_members(the_using, base.scope) else members_of(base);

    for members {
        if using_filter_allows(the_using, it.decl.name) {
            array_add(*result, it);
        }
    }

    return result;
}
