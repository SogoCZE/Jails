// Nothing loads or imports this file, so it is a program of its own. Its `#add_context` member is not in the
// Context of main.jai and main.jai's member is not here.
#import "Basic";

#add_context other_program_value: int;

other_program_main :: () {
    value := context.other_program_value;
    print("%\n", value);
}
