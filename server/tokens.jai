// Code at the cursor is usually unfinished and doesnt parse so completion and signature help read the tokens there instead of the AST.

// A list or a statement longer than this is not where the cursor is, we stop scanning.
MAX_SCANNED_TOKENS :: 5000;

token_start :: (token: *Token) -> Position {
    return {token.l0, token.c0};
}

token_end :: (token: *Token) -> Position {
    return {token.l1, token.c1};
}

token_range :: (token: *Token) -> Range {
    return {token_start(token), token_end(token)};
}

token_index_at :: (file: *Source_File, position: Position) -> int {
    tokens := file.tokens;
    low := 0;
    high := tokens.count - 1;
    result := -1;

    while low <= high {
        middle := (low + high) / 2;
        if token_start(*tokens[middle]) <= position {
            result = middle;
            low = middle + 1;
        } else {
            high = middle - 1;
        }
    }

    return result;
}

token_before :: (file: *Source_File, position: Position) -> int {
    index := token_index_at(file, position);

    while index >= 0 && !(token_start(*file.tokens[index]) < position) {
        index -= 1;
    }

    return index;
}

token_at :: (file: *Source_File, position: Position) -> *Token {
    index := token_index_at(file, position);
    if index < 0 || !range_contains(token_range(*file.tokens[index]), position) {
        return null;
    }

    return *file.tokens[index];
}

identifier_token_at :: (file: *Source_File, position: Position) -> *Token {
    index := token_index_at(file, position);
    if index < 0 {
        return null;
    }

    token := *file.tokens[index];
    if token.kind == .IDENTIFIER && range_contains(token_range(token), position) {
        return token;
    }

    if index > 0 {
        previous := *file.tokens[index - 1];
        if previous.kind == .IDENTIFIER && token_end(previous) == position {
            return previous;
        }
    }

    return null;
}

tokens_text :: (file: *Source_File, first: int, last: int) -> string {
    return range_text(file, {token_start(*file.tokens[first]), token_end(*file.tokens[last])});
}

touches_next :: (file: *Source_File, index: int) -> bool {
    return index >= 0 && index + 1 < file.tokens.count && token_end(*file.tokens[index]) == token_start(*file.tokens[index + 1]);
}

token_kind :: (file: *Source_File, index: int) -> Token.Kind {
    if index < 0 || index >= file.tokens.count {
        return .UNKNOWN;
    }

    return file.tokens[index].kind;
}

is_brace_token :: (token: *Token) -> bool {
    return token.kind == #char "{" || token.kind == .BEGIN_STRUCT_LITERAL;
}

is_bracket_kind :: (kind: Token.Kind) -> bool {
    return kind == #char "[" || kind == .BEGIN_ARRAY_LITERAL;
}

is_keyword_kind :: (kind: Token.Kind) -> bool {
    return kind >= .KEYWORD_STRUCT && kind <= .KEYWORD_AUTO_CAST;
}

is_word_token :: (token: *Token) -> bool {
    return token.kind == .IDENTIFIER || is_keyword_kind(token.kind);
}

ends_value :: (token: *Token) -> bool {
    kind := token.kind;
    return kind == .IDENTIFIER || kind == .NUMBER || kind == .STRING || kind == #char ")" || kind == #char "]" || kind == .KEYWORD_TRUE || kind == .KEYWORD_FALSE;
}

in_string_token :: (file: *Source_File, index: int, position: Position) -> bool {
    if token_kind(file, index) != .STRING {
        return false;
    }

    token := *file.tokens[index];
    if !(token_start(token) < position) {
        return false;
    }

    if position < token_end(token) {
        return true;
    }

    text := range_text(file, token_range(token));
    closed := text.count == token.string_value.count + 2 && text[text.count - 1] == #char "\"";
    return position == token_end(token) && !closed;
}

matching_opening :: (file: *Source_File, close: int) -> int {
    depth := 0;

    for < i: max(0, close - MAX_SCANNED_TOKENS)..close {
        token := *file.tokens[i];
        if is_closing_token(token) {
            depth += 1;
        } else if is_opening_token(token) {
            depth -= 1;
            if depth == 0 {
                return i;
            }
        }
    }

    return -1;
}

enclosing_bracket :: (file: *Source_File, index: int) -> open: int, commas: [..]int {
    commas: [..]int;
    commas.allocator = temp;
    depth := 0;

    for < i: max(0, index - MAX_SCANNED_TOKENS)..index {
        token := *file.tokens[i];
        if is_closing_token(token) {
            depth += 1;
        } else if is_opening_token(token) {
            if depth == 0 {
                return i, commas;
            }

            depth -= 1;
        } else if depth == 0 && (token.kind == #char "," || token.kind == .DOUBLE_COMMA) {
            array_add(*commas, i);
        } else if depth == 0 && token.kind == #char ";" {
            return -1, commas;
        }
    }

    return -1, commas;
}

closing_bracket_after :: (file: *Source_File, index: int) -> close: int, commas: int {
    depth := 0;
    commas := 0;

    for i: max(0, index)..min(file.tokens.count - 1, index + MAX_SCANNED_TOKENS) {
        token := *file.tokens[i];
        if is_opening_token(token) {
            depth += 1;
        } else if is_closing_token(token) {
            if depth == 0 {
                return i, commas;
            }

            depth -= 1;
        } else if depth == 0 && token.kind == #char "," {
            commas += 1;
        } else if depth == 0 && token.kind == #char ";" {
            return -1, commas;
        }
    }

    return -1, commas;
}

operator_name_end :: (file: *Source_File, keyword: int) -> int {
    end := keyword + 1;

    address := token_kind(file, end) == #char "*" && token_kind(file, end + 1) == #char "[";
    if address {
        end += 1;
    }

    if token_kind(file, end) != #char "[" || token_kind(file, end + 1) != #char "]" {
        return end;
    }

    end += 1;

    if !address && token_kind(file, end + 1) == #char "=" {
        end += 1;
    }

    return end;
}

operator_keyword_before :: (file: *Source_File, name_end: int) -> int {
    MAX_NAME_TOKENS :: 3;

    for count: 1..MAX_NAME_TOKENS {
        keyword := name_end - count;
        if token_kind(file, keyword) == .KEYWORD_OPERATOR && operator_name_end(file, keyword) == name_end {
            return keyword;
        }
    }

    return -1;
}

ends_chain :: (file: *Source_File, index: int) -> bool {
    kind := token_kind(file, index);
    if kind == .IDENTIFIER || kind == #char ")" || kind == #char "]" {
        return true;
    }

    if operator_keyword_before(file, index) >= 0 {
        return true;
    }

    return kind == #char "*" && token_kind(file, index - 1) == #char "." && ends_chain(file, index - 2);
}

chain_start :: (file: *Source_File, end: int) -> int {
    if !ends_chain(file, end) {
        return end + 1;
    }

    i := end;

    while true {
        kind := token_kind(file, i);
        keyword := operator_keyword_before(file, i);

        if keyword >= 0 {
            i = keyword;
        } else if kind == #char ")" || kind == #char "]" {
            open := matching_opening(file, i);
            if open < 0 {
                return end + 1;
            }

            before := token_kind(file, open - 1);
            if before == .IDENTIFIER || before == #char ")" || before == #char "]" || operator_keyword_before(file, open - 1) >= 0 {
                i = open - 1;
                continue;
            }

            // Cast value.(Type)
            if before == #char "." && ends_chain(file, open - 2) {
                i = open - 2;
                continue;
            }

            return open;
        }

        // Name or `*` of `.*`, the chain goes on before its `.`.
        if token_kind(file, i - 1) == #char "." && ends_chain(file, i - 2) {
            i -= 2;
            continue;
        }

        return i;
    }

    return end + 1;
}

parse_chain_ending_at :: (file: *Source_File, end: int, position: Position) -> *Node, start: int {
    start := chain_start(file, end);
    if start > end {
        return null, start;
    }

    return parse_expression_at(file, tokens_text(file, start, end), token_start(*file.tokens[start]), position), start;
}

is_range_dots :: (file: *Source_File, index: int) -> bool {
    return token_kind(file, index) == .DOUBLE_DOT && index > 0 && ends_value(*file.tokens[index - 1]);
}

item_designator :: (file: *Source_File, first: int, cursor: Position) -> name: string, equals: int {
    in_item :: (index: int) -> bool #expand {
        if index >= file.tokens.count {
            return false;
        }

        token := *file.tokens[index];
        return token_start(token) < cursor || token.l0 == cursor.line;
    }

    if token_kind(file, first) != .IDENTIFIER || !in_item(first) {
        return "", -1;
    }

    i := first + 1;

    while in_item(i) {
        kind := file.tokens[i].kind;
        if kind == #char "=" {
            return file.tokens[first].string_value, i;
        }

        if kind == #char "." && token_kind(file, i + 1) == .IDENTIFIER {
            i += 2;
        } else if kind == #char "[" {
            close := closing_bracket_after(file, i + 1);
            if close < 0 {
                break;
            }

            i = close + 1;
        } else {
            break;
        }
    }

    return "", -1;
}

declared_type_colon :: (file: *Source_File, equals: int) -> int {
    depth := 0;

    for < i: max(0, equals - MAX_SCANNED_TOKENS)..equals - 1 {
        token := *file.tokens[i];
        kind := token.kind;

        if kind == #char "}" && depth == 0 {
            return -1;
        }

        if is_closing_token(token) {
            depth += 1;
        } else if is_opening_token(token) {
            if depth == 0 {
                return -1;
            }

            depth -= 1;
        } else if depth == 0 {
            if kind == #char ":" {
                return i;
            }

            if kind == #char ";" || kind == #char "," || kind == #char "=" || kind == .CONSTANT_DECLARATION || kind == .DECLARATION_AND_ASSIGN || is_keyword_kind(kind) {
                return -1;
            }
        }
    }

    return -1;
}
