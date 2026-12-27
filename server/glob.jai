glob_match :: (path: string, pattern: string) -> bool {
    if pattern.count == 0 {
        return path.count == 0;
    }

    _, segment, pattern_rest := split_from_left(pattern, #char "/");

    if segment == "**" {
        path_rest := path;

        while true {
            if glob_match(path_rest, pattern_rest) {
                return true;
            }

            if path_rest.count == 0 {
                return false;
            }

            _, _, path_rest = split_from_left(path_rest, #char "/");
        }
    }

    if path.count == 0 {
        return false;
    }

    _, name, path_rest := split_from_left(path, #char "/");

    return glob_match_segment(name, segment) && glob_match(path_rest, pattern_rest);
}

glob_match_segment :: (name: string, pattern: string) -> bool {
    name_index := 0;
    pattern_index := 0;

    star_pattern_index := -1;
    star_name_index := 0;

    while name_index < name.count {
        matched := false;

        if pattern_index < pattern.count {
            char := pattern[pattern_index];

            if char == #char "*" {
                star_pattern_index = pattern_index;
                star_name_index = name_index;
                pattern_index += 1;
                continue;
            }

            length := 1;

            if char == #char "?" {
                matched = true;
            } else if char == #char "[" {
                matched, length = glob_match_set(slice(pattern, pattern_index, pattern.count - pattern_index), name[name_index]);
            } else {
                matched = char == name[name_index];
            }

            if matched {
                pattern_index += length;
                name_index += 1;
                continue;
            }
        }

        if star_pattern_index < 0 {
            return false;
        }

        star_name_index += 1;
        name_index = star_name_index;
        pattern_index = star_pattern_index + 1;
    }

    while pattern_index < pattern.count && pattern[pattern_index] == #char "*" {
        pattern_index += 1;
    }

    return pattern_index == pattern.count;
}

glob_match_set :: (pattern: string, char: u8) -> matched: bool, length: int {
    index := 1;

    negated := index < pattern.count && (pattern[index] == #char "!" || pattern[index] == #char "^");
    if negated {
        index += 1;
    }

    first := index;
    found := false;

    while index < pattern.count {
        low := pattern[index];
        if low == #char "]" && index > first {
            return found != negated, index + 1;
        }

        high := low;
        if index + 2 < pattern.count && pattern[index + 1] == #char "-" && pattern[index + 2] != #char "]" {
            high = pattern[index + 2];
            index += 2;
        }

        if char >= low && char <= high {
            found = true;
        }

        index += 1;
    }

    return char == #char "[", 1;
}
