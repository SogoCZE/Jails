// Test runner for Jails. Build with `jai build.jai - -tests`, then run from anywhere:
//
//   bin/jails_tests [features] [filter]                                     feature tests (tests/workspace)
//   bin/jails_tests fuzz <workspace> <file.jai> [-iterations N] [-seed S]  random edits and requests, checks text sync
//   bin/jails_tests stress <workspace> <files...> [-samples N] [-log F]     request timings on real code
//                                                                            (-log: verbose server log with timings)
//   bin/jails_tests coverage <workspace> <files...> [-show N]               % of identifiers that resolve
//   bin/jails_tests layout <workspace> <program.jai> [-show N] [-import_dir D]   sizes and offsets in hover against the compiler
//
// All commands accept -timeout S (whole run, default 60 s for features, 300 s for others).

run_timeout_seconds: int;

main :: () {
    // Failed assert (e.g. missing needle in a test file) must end the run, not wait for debugger.
    context.assertion_failed = (location: Source_Code_Location, message: string) -> bool {
        print("Assertion failed at %:%: %\n", location.fully_pathed_filename, location.line_number, message);
        exit(3);
        return false;
    };

    args := get_command_line_arguments();

    command := "features";
    positional: [..]string;
    options: Table(string, string);

    i := 1;

    while i < args.count {
        argument := args[i];
        if begins_with(argument, "-") && i + 1 < args.count {
            table_set(*options, slice(argument, 1, argument.count - 1), args[i + 1]);
            i += 2;
            continue;
        }

        array_add(*positional, argument);
        i += 1;
    }

    if positional.count > 0 && array_find(string.["features", "fuzz", "stress", "coverage", "layout"], positional[0]) {
        command = positional[0];
        array_ordered_remove_by_index(*positional, 0);
    }

    option_int :: (options: *Table(string, string), name: string, default: int) -> int {
        found, value := table_find(options, name);
        if !found {
            return default;
        }

        return string_to_int(value);
    }

    // Watchdog: stuck server (or test) must never block the run.
    run_timeout_seconds = option_int(*options, "timeout", ifx command == "features" then 60 else 300);
    watchdog: Thread;
    thread_init(*watchdog, (thread: *Thread) -> s64 {
        deadline := seconds_since_init() + run_timeout_seconds;

        while seconds_since_init() < deadline {
            sleep_milliseconds(200);
        }

        print("\nTIMEOUT: the run took longer than % s (-timeout).\n", run_timeout_seconds);
        exit(4);
        return 0;
    });
    thread_start(*watchdog);

    success := false;
    if command == {
        case "features";
            filter := ifx positional.count then positional[0] else "";
            success = run_feature_tests(filter);

        case "fuzz";
            if positional.count < 2 {
                print("Usage: jails_tests fuzz <workspace> <file.jai> [-iterations N] [-seed S]\n");
                exit(2);
            }

            success = run_fuzz(positional[0], positional[1], option_int(*options, "iterations", 300), cast(u64) option_int(*options, "seed", 1));

        case "stress";
            if positional.count < 2 {
                print("Usage: jails_tests stress <workspace> <files...> [-samples N]\n");
                exit(2);
            }

            _, log_file := table_find(*options, "log");
            success = run_stress(positional[0], array_view(positional, 1), option_int(*options, "samples", 60), log_file);

        case "coverage";
            if positional.count < 2 {
                print("Usage: jails_tests coverage <workspace> <files...> [-show N]\n");
                exit(2);
            }

            success = run_coverage(positional[0], array_view(positional, 1), option_int(*options, "show", 40));

        case "layout";
            if positional.count < 2 {
                print("Usage: jails_tests layout <workspace> <program.jai> [-show N] [-import_dir D]\n");
                exit(2);
            }

            _, import_dir := table_find(*options, "import_dir");
            success = run_layout(positional[0], positional[1], option_int(*options, "show", 40), import_dir);
    }

    exit(cast(s32) ifx success then 0 else 1);
}

#import "Thread";

#load "lsp_client.jai";
#load "features.jai";
#load "tools.jai";
#load "../server/glob.jai";
