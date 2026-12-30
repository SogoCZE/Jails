handle_folding_range :: (request: *Request) {
    file := request_file(request);
    if !file {
        return;
    }

    folds: [..]LSP_Folding_Range;
    folds.allocator = temp;

    stack: [..]*Token;
    stack.allocator = temp;

    for * token: file.tokens {
        if is_opening_token(token) {
            array_add(*stack, token);
        } else if is_closing_token(token) {
            if stack.count == 0 {
                continue;
            }

            open := pop(*stack);
            end_line := token.l0 - 1;
            // We keep "} else {" lines visible
            if end_line > open.l0 {
                array_add(*folds, {open.l0, end_line, ""});
            }
        } else if token.kind == .STRING && token.l1 > token.l0 + 1 {
            array_add(*folds, {token.l0, token.l1 - 1, ""});
        }
    }

    for file.scope_directives {
        if it.location.l1 > it.location.l0 {
            array_add(*folds, {it.location.l0, it.location.l1, "region"});
        }
    }

    i := 0;
    comments := file.comments;

    while i < comments.count {
        comment := *comments[i];
        if comment.multiline {
            if comment.l1 > comment.l0 {
                array_add(*folds, {comment.l0, comment.l1, "comment"});
            }

            i += 1;
            continue;
        }

        // Group line comments that are alone on their lines...
        j := i;

        while j + 1 < comments.count {
            next_comment := *comments[j + 1];
            if next_comment.multiline || next_comment.l0 != comments[j].l0 + 1 {
                break;
            }

            if !starts_line(file, next_comment.l0, next_comment.c0) {
                break;
            }

            j += 1;
        }

        if j > i {
            array_add(*folds, {comment.l0, comments[j].l0, "comment"});
        }

        i = j + 1;
    }

    // Imports and loads next to each other (with empty lines between) fold together.
    import_lines: Table(int, bool);
    import_lines.allocator = temp;

    for file.imports {
        table_set(*import_lines, it.node.location.l0, true);
    }

    for file.loads {
        table_set(*import_lines, it.node.location.l0, true);
    }

    first_import := -1;
    last_import := -1;

    for line: 0..line_count(file) {
        is_last := line == line_count(file);

        if !is_last && table_contains(*import_lines, line) {
            if first_import < 0 {
                first_import = line;
            }

            last_import = line;
        } else if is_last || trim(line_text(file, line)).count > 0 {
            if first_import >= 0 && last_import > first_import {
                array_add(*folds, {first_import, last_import, "imports"});
            }

            first_import = -1;
        }
    }

    lsp_respond(request.id, folds);
}

handle_selection_range :: (request: *Request) {
    file := request_file(request);
    if !file {
        return;
    }

    params, ok := request_params(request, LSP_Selection_Range_Params);
    if !ok {
        lsp_respond_null(request.id);
        return;
    }

    selection_ranges: [..]LSP_Selection_Range;
    selection_ranges.allocator = temp;

    for lsp_position: params.positions {
        position := read_position(file, lsp_position);
        ranges := selection_ranges_at(file, position);
        array_add(*selection_ranges, make_selection_range(file, ranges));
    }

    lsp_respond(request.id, selection_ranges);
}

selection_ranges_at :: (file: *Source_File, position: Position) -> [..]Range {
    ranges: [..]Range;
    ranges.allocator = temp;

    token := identifier_token_at(file, position);
    if token {
        array_add(*ranges, token_range(token));
    }

    for node: file.all_nodes {
        range := node_range(node);
        if range.start == range.end {
            continue;
        }

        if !range_contains(range, position) {
            continue;
        }

        array_add(*ranges, range);
    }

    last_line := max(0, line_count(file) - 1);
    array_add(*ranges, {{0, 0}, {last_line, line_text(file, last_line).count}});

    compare :: (left: Range, right: Range) -> s64 {
        left_lines := left.end.line - left.start.line;
        right_lines := right.end.line - right.start.line;
        if left_lines != right_lines {
            return left_lines - right_lines;
        }

        return (left.end.character - left.start.character) - (right.end.character - right.start.character);
    }

    quick_sort(ranges, compare);

    result: [..]Range;
    result.allocator = temp;

    for ranges {
        if result.count > 0 {
            last_range := result[result.count - 1];
            if last_range.start == it.start && last_range.end == it.end {
                continue;
            }

            if !range_contains_range(it, last_range) {
                continue;
            }
        }

        array_add(*result, it);
    }

    return result;
}

make_selection_range :: (file: *Source_File, ranges: []Range) -> LSP_Selection_Range {
    parent: *LSP_Selection_Range;

    for < index: 1..ranges.count-1 {
        selection_range := New(LSP_Selection_Range,, temp);
        selection_range.range = to_lsp_range(file, ranges[index]);
        selection_range.parent = parent;
        parent = selection_range;
    }

    result: LSP_Selection_Range;
    result.range = to_lsp_range(file, ranges[0]);
    result.parent = parent;
    return result;
}
