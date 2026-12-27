// Completion ranked by the expected type.

Expected_Mode :: enum {
    FAST;
    SLOW;
}

Expected_Box :: struct {
    opened: bool;
    label: string;
    size: int;
    tags: [] string;
}

Expected_Color :: struct {
    r, g, b, a: u8;
}

EXPECTED_RED : Expected_Color : .{255, 0, 0, 255};
EXPECTED_BLUE :: Expected_Color.{0, 0, 255, 255};
EXPECTED_LIMIT :: 10;

expected_paint :: (color := Expected_Color.{}, width := 1.0, $children: Code = null) #expand {}

expected_is_ready :: () -> bool { return true; }
expected_count :: () -> int { return 1; }
expected_ratio :: () -> float { return 0.5; }
expected_name :: () -> string { return ""; }
expected_takes :: (flag: bool, mode: Expected_Mode) {}

expected_types :: (box: *Expected_Box) -> bool {
    done := false;
    total := 0;
    title := "x";
    mode := Expected_Mode.FAST;
    return done;
}

expected_has_prefix :: (text: string, prefix: string) -> bool { return true; }
expected_length_of :: (text: string) -> int { return text.count; }

expected_any :: (value: Any) -> Any { return value; }

// Type positions offer only types.
Expected_Id :: u32;
Expected_Callback :: #type (id: Expected_Id) -> bool;

// Lambdas written for procedure types.
Expected_Visitor :: #type (name: string, age: s64) -> int;

Expected_Hooks :: struct {
    visitor: Expected_Visitor;
}

expected_visit :: (visitor: Expected_Visitor) {}
expected_each :: (ids: [] Expected_Id, accepts: (Expected_Id, string) -> bool) {}
