# Jails
Jails is a language server (LSP) for the Jai programming language, written in Jai.

It builds on the handwritten Jai parser in `modules/jai_parser` and adds its own semantic layer (typer-like) for understanding the language (scopes, modules, name
resolution and type inference). The Jai compiler is used for error reporting and to learn the structure of the
project.

## Features
- Go To Definition
- Go To Type Definition
- Go To Implementation (all overloads of a procedure)
- References and document highlight
- Rename
- Update of `#load` / `#import` paths when files are renamed or moved
- Completion
  - ranked by the expected type
  - struct literal fields, named arguments, enum members and lambdas
  - "fake" methods (`value.` offers procedures that take the value as the first argument)
  - modules and files in `#import` / `#load`, directives, notes, keywords and snippets
- Signature help for procedure calls and struct literals
- Hover info
  - types, documentation, overloads and `context` members
  - size, alignment and offsets, values of integer constants
  - preview of `#insert` (experimental) and the `for_expansion` used by a `for`
- Error reporting from the compiler
- Automatic detection of programs and build programs
- Semantic Tokens
- Document symbols (outline) and workspace symbols
- Call hierarchy and type hierarchy (via `using`)
- Folding, expand selection and links of `#load` / `#import`
- Editor commands: `jails.runDiagnostics` and `jails.reloadWorkspace`
- Extensions for VS Code, Zed and Sublime Text

**Every feature can be turned off, see [Features](#features-1)**

## Known limits
- Currently, the server does not understand code inserted via `#insert`, resolved via `#run` or modified by a metaprogram. The goal is to support those features in the future via a custom Jails metaprogram.  
- Jails does not format code, but the plan is to integrate [jai-format](https://github.com/OrangeLightning219/jai-format) in the future.

## Usage

### Requirements
- Jails finds your programs by itself, see [Programs and build programs](#programs-and-build-programs). When that is
  not enough for your project, create a [`jails.json` config file](#config-file).
- You need a **Jai compiler**. Jails reads the modules shipped with it (`Basic`, ...), reports its errors and runs your
  build programs with it to learn what they build.
  Jails takes the first `jai` (or `jai-macos` / `jai-linux`) from your `PATH`; symlinks are resolved. Otherwise, set `jai_path`
  in `jails.json` / initialization options or pass `-jai_path` on the command line. `jai_path` can be any of these:
  - the compiler binary: `~/jai/bin/jai-macos`
  - the `bin` directory: `~/jai/bin`
  - the root of the installation: `~/jai`

Command line options: 
- `-jai_path <binary or dir>`
- `-jai_exe_name <name>`
- `-log_file <path>`
- `-verbose` 
- `-version`

### Programs and build programs
Jails compiles your code with the Jai compiler to get its errors and to learn which files belong to which program.
This is what it compiles:

- **Build programs** (metaprograms) - files that run code at compile time and call `compiler_create_workspace` or
  `add_build_file`, anywhere in the project. Jails runs them when it starts and they tell it which files they build and
  which import paths they set. For that, they import a copy of the `Compiler` module where `add_build_file` and
  `set_build_options` report what they got, so it works for paths made at compile time, multiple workspaces and build
  programs that build other build programs.
- **Programs with `main`** that no build program builds are compiled on their own when you open or save one of their
  files.
- Files that a build program adds to the same workspace are one program, so they see each other without a `#load`.

Nothing is written by these runs; the output of every workspace is turned off. A build program still runs its own code
(`#run`, `run_command`, files it writes) like when you build the project; use `exclude` for the ones Jails should leave alone.

If your build needs the output of an earlier step (it builds a tool and then runs it), set `"diagnostics_output": true`.
Then a build program outputs whatever it is set to, and you can turn off what you don't need on your own with
`JAILS_DIAGNOSTICS_BUILD`:
```jai
#if #exists(JAILS_DIAGNOSTICS_BUILD) options.output_type = .NO_OUTPUT;
```

If you happen to have more than one layer of metaprograms triggering, you can do the following:

```jai
default_metaprogram_command_line := get_build_options(1).compile_time_command_line;
found, index := array_find(default_metaprogram_command_line, "jails_diagnostics");
if found  child_options.output_type = .NO_OUTPUT;
```

### Cloning
This repo uses git submodules. Clone it using `git clone --recurse-submodules`.

### Building
```sh
jai build.jai                  # debug build -> bin/jails
jai build.jai - -release       # optimized build
jai build.jai - -very-debug    # debug build with VERY_DEBUG optimization
jai build.jai - -tests         # also builds the test runner -> bin/jails_tests
jai build.jai - -vscode        # builds and opens VS Code with vscode_extension installed
```

### Editors
- **VS Code** - [Marketplace](https://marketplace.visualstudio.com/items?itemName=ApparentlyStudio.jails) (x64 Windows, ARM64 macOS and x64 Linux) or [build it yourself](editors/vscode_extension/README.md#manual-build)
- **Zed** - [editors/zed_extension](editors/zed_extension/README.md)
- **Sublime Text** - [editors/sublime_extension](editors/sublime_extension/README.md)
- **Neovim** - [editors/neovim.md](editors/neovim.md)
- **Helix** - [editors/helix.md](editors/helix.md)
- **JetBrains** - [editors/jetbrains.md](editors/jetbrains.md)

Any other LSP client works too: start `jails` over stdio for `.jai` files.

### Config file
You can create a config file `jails.json` inside your project root. All keys are optional. They can also be passed as
LSP `initializationOptions` or through `workspace/didChangeConfiguration`.
Creating, changing or deleting `jails.json` takes effect immediately; no restart is needed.

```json
{
    "roots": ["src/main.jai", "build.jai"],
    "build_root": "build.jai",
    "exclude": ["examples", "third_party/**/tests"],
    "local_modules": ["modules", "third_party"],
    "loads": {"src/main.jai": [".build/generated.jai"]},
    "intermediate_path": ".build",
    "jai_path": "/path/to/jai",

    "compiler_diagnostics": true,
    "compiler_diagnostics_on_open": true,
    "diagnostics_output": false,
    "compiler_arguments": [],
    "diagnostics_timeout_ms": 60000,

    "auto_insert_parentheses": true,
    "auto_insert_assignment": true,

    "workspace_symbol_scope": "workspace",

    "target_os": "WINDOWS",
    "target_cpu": "X64",

    "hover": true,
    "hover_inserted_code": true,
    "hover_for_expansion": true,
    "hover_layout": true,
    "completion": true,
    "fake_methods": true,
    "snippets": true,
    "signature_help": true,
    "definition": true,
    "type_definition": true,
    "implementation": true,
    "references": true,
    "document_highlight": true,
    "rename": true,
    "update_imports_on_rename": true,
    "document_symbols": true,
    "workspace_symbols": true,
    "semantic_tokens": true,
    "folding_ranges": true,
    "selection_ranges": true,
    "document_links": true,
    "call_hierarchy": true,
    "type_hierarchy": true
}
```

- `roots` - entry files of your programs, for when Jails does not find them (see
  [Programs and build programs](#programs-and-build-programs)). They are compiled by the build program of the project;
  without one, each of them is compiled on its own.
- `build_root` - the build metaprogram of the project, for when Jails does not find it (see
  [Programs and build programs](#programs-and-build-programs)). Currently, this custom configuration only works with one program being built by one metaprogram (the automatic way supports multiple programs in the editor workspace).
- `exclude` - paths that are not part of the project (examples, vendored code, generated files): they are not
  searched for programs, they are not compiled and their symbols are not in the workspace symbols. The syntax is a subset of `.gitignore`.
- `diagnostics_output` - build programs write their output when they are compiled for diagnostics (off by default).
- `local_modules` - extra module directories (the `modules` folders of the project root and next to the roots are always searched).
- `loads` - files that belong to a program without a `#load` in the code, when Jails does not find them on its own
  (files added with `add_build_file` are found when the build program runs). The key is the file that would `#load`
  them; paths are relative to the project root. The files are reloaded when they change on disk.
- `intermediate_path` - the path where the compiler stores intermediate files while running Jails diagnostics. Usually you can leave this empty, and it defaults to the compiler default `.build`.
- `auto_insert_parentheses` - whether to insert parentheses after procedure autocompletion.
- `auto_insert_assignment` - whether to insert ` = ` after autocompletion of a struct literal field or a named argument.
- `workspace_symbol_scope` - `"workspace"` searches symbols only in the files of the project, `"all"` also searches in the modules it imports (like the ones shipped with the compiler). Members are found with the name of their struct or enum in front (`Person.name`).
- `target_os` / `target_cpu` - used to evaluate `#if OS == ...` (defaults to the host).

#### Features
Every feature can be turned off by setting its key to `false` (all are on by default). The change takes effect
immediately. Requests for a disabled feature are answered with nothing to show.

- `hover` - hover info.
- `hover_inserted_code` - hover of `#insert` shows the code generated by the last successful compiler run.
- `hover_for_expansion` - hover of `for` over a struct shows the `for_expansion` macro that expands it.
- `hover_layout` - hover shows the size and alignment of a type, the offset of a struct member, the result of `size_of` and the value of an integer constant. Only what the server can compute for sure is shown.
- `completion` - all completions.
- `fake_methods` - `value.` completion also offers procedures that take the value as the first argument, completed as `proc(value)`, `proc(*value)` for a pointer parameter, and `proc(ptr)` for a struct parameter when the value is a pointer to that struct.
- `snippets` - snippet completions.
- `signature_help` - parameters of the called procedure.
- `definition` - go to definition and declaration.
- `type_definition` / `implementation` - go to type definition / implementation.
- `references` / `document_highlight` - find references / highlight the symbol under the cursor.
- `rename` - renaming of symbols.
- `update_imports_on_rename` - renaming or moving files updates `#load` and `#import` paths.
- `document_symbols` / `workspace_symbols` - outline of the file / symbol search in the workspace.
- `semantic_tokens` - semantic highlighting. Turning it on when it was off at startup requires a restart of the server.
- `folding_ranges` / `selection_ranges` / `document_links` - code folding / expand selection / links of `#load` and `#import`.
- `call_hierarchy` / `type_hierarchy` - incoming and outgoing calls / supertypes and subtypes.

## Run (dev)
Compile the server with `jai build.jai`, or compile it and run VS Code with the extension from this repo with
`jai build.jai - -vscode`.

## Tests

The tests are a Jai program (`tests/`) that drives `bin/jails` over stdio like an editor does:

```sh
jai build.jai - -tests # builds bin/jails and bin/jails_tests
bin/jails_tests [filter] # end-to-end feature tests (tests/workspace)
bin/jails_tests fuzz <workspace> <file.jai> -iterations 1000 -seed 1
bin/jails_tests stress <workspace> <files...> -samples 60 # add -log <file> for the servers timing log
bin/jails_tests coverage <workspace> <files...> # % of identifiers that resolve
```

### Dependencies
- [jai_parser](https://github.com/SogoCZE/jai_parser)
- [yyjson](https://github.com/SogoCZE/jai_yyjson)
- Jai compiler included modules

## AI use
Agentic AI was used in this project for testing, documentation, research and some of the code.
