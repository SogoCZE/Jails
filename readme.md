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
- Automatic detection of programs and metaprograms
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
- Jails finds your programs by itself, see [Programs and metaprograms](#programs-and-metaprograms). When that is
  not enough for your project, create a [`jails.json` config file](#config-file).
- You need a **Jai compiler**. Jails reads the modules shipped with it (`Basic`, ...), reports its errors and runs your
  metaprograms with it to learn what they build.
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

### Programs and metaprograms
Jails compiles your code with the Jai compiler to get its errors and to learn which files belong to which program.
This is what it compiles:

- **Metaprograms** (build programs) - files that run code at compile time and call `compiler_create_workspace` or
  `add_build_file`, anywhere in the project. Jails runs them when it starts and they tell it which files they build and
  which import paths they set. For that, they import a copy of the `Compiler` module where `add_build_file` and
  `set_build_options` report what they got, so it works for paths made at compile time, multiple workspaces and
  metaprograms that build other metaprograms.
- **Programs with `main`** that no metaprogram builds are compiled on their own when you open or save one of their
  files.
- Files that a metaprogram adds to the same workspace are one program, so they see each other without a `#load`.

When a metaprogram fails before Jails learns what it builds, its programs are compiled on their own and can show errors they
don't have in the real build (like a module that is not found). Fix the metaprogram or
[choose what is compiled](#choosing-what-is-compiled), for example when it needs arguments. After the first run that works,
Jails remembers what it builds.

Nothing is written by these runs; the output of every workspace is turned off. A metaprogram still runs its own code
(`#run`, `run_command`, files it writes) like when you build the project; use `exclude` for the ones Jails should leave alone.

If your build needs the output of an earlier step (it builds a tool and then runs it), set `"diagnostics_output": true`.
Then a metaprogram outputs whatever it is set to, and you can turn off what you don't need on your own with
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

### Choosing what is compiled
Jails finds the programs of the project on its own: metaprograms and files with `main` procedure. When it does not find the right
ones, list them in `jails.json`. Every program is a file you would give to `jai` compiler:

```json
{
    "programs": [
        {"path": "first.jai", "arguments": ["-debug"]},
        {"path": "tools/editor.jai", "import_dirs": ["vendor/editor"]}
    ],
    "detect_programs": false
}
```

- `path` - a metaprogram or a file with `main` procedure. This is the only required key.
- `arguments` - what the metaprogram gets in `compile_time_command_line`. The same file can be there more times with
  different arguments (`client` and `server`). It runs every time Jails needs the errors, so don't use arguments that start or
  deploy something.
- `import_dirs` - directories with modules that only this program uses, like `jai -import_dir`. For a metaprogram, they are
  only for the metaprogram itself, not for what it builds. After them, Jails searches the same directories as `jai`: the `modules`
  folder next to the program and the modules of the compiler. The first one with the module wins, so you can replace a module of
  the compiler. When `src/main.jai` uses `modules` of the project root and no metaprogram builds it, add `"modules"` here.
- `workspaces` - what the metaprogram builds: `files` are the calls of `add_build_file` and `import_dirs` are what it adds to
  `import_path`. Jails learns both from the metaprogram, so you only need this when it fails before it sets them or when a file
  is added in a way Jails does not see, like a `#load` made by `#insert` or `add_build_string`:

```json
{
    "path": "build.jai",
    "workspaces": [
        {"files": ["src/client.jai", ".build/generated.jai"], "import_dirs": ["client/libs"]},
        {"files": ["src/server.jai"], "import_dirs": ["server/libs"]}
    ]
}
```

All of them are compiled when Jails starts, but a program that a metaprogram builds is compiled only by that metaprogram.

With `"detect_programs": false` nothing else is compiled. Without it, Jails still finds the other programs and `programs` only
add to them, so you can use them just to give arguments to a metaprogram.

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
You can create a config file `jails.json` inside your project root. Comments and trailing commas are allowed. The keys can
also be passed as LSP `initializationOptions` or through `workspace/didChangeConfiguration`.
Creating, changing or deleting `jails.json` takes effect immediately; no restart is needed.

These are the defaults. All keys are optional, so write only the ones you want to change:

```json
{
    "programs": [],
    "detect_programs": true,
    "exclude": [],
    "intermediate_path": "",
    "jai_path": "",

    "compiler_diagnostics": true,
    "compiler_diagnostics_on_open": true,
    "diagnostics_output": false,
    "compiler_arguments": [],
    "diagnostics_timeout_ms": 60000,

    "auto_insert_parentheses": true,
    "auto_insert_assignment": true,

    "workspace_symbol_scope": "all",

    "target_os": "",
    "target_cpu": "",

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

- `programs` - what to compile, like you would with `jai <path> - <arguments>` (see
  [Choosing what is compiled](#choosing-what-is-compiled)).
- `detect_programs` - set it to `false` to compile only `programs` (on by default).
- `exclude` - paths that are not part of the project, like `["examples", "third_party/**/tests"]`: they are not
  searched for programs, they are not compiled and their symbols are not in the workspace symbols. The syntax is a subset of `.gitignore`.
- `compiler_arguments` - passed to every run of the compiler. Use `import_dirs` instead of `-import_dir` here, only the
  compiler would know about it.
- `compiler_diagnostics` - set it to `false` to hide the errors of the compiler. Programs are not compiled then, but metaprograms
  still run when Jails starts and when you change them, because they tell it which files and modules belong together. Use
  `exclude` for the ones that should not run.
- `compiler_diagnostics_on_open` - set it to `false` to see the errors only after you save a file.
- `diagnostics_output` - metaprograms write their output when they are compiled for diagnostics (off by default).
- `intermediate_path` - the path where the compiler stores intermediate files while running Jails diagnostics. Usually you can leave this empty, and it defaults to the compiler default `.build`.
- `auto_insert_parentheses` - whether to insert parentheses after procedure autocompletion.
- `auto_insert_assignment` - whether to insert ` = ` after autocompletion of a struct literal field or a named argument.
- `workspace_symbol_scope` - `"workspace"` searches symbols only in the files of the project, `"all"` also searches in the modules it imports (like the ones shipped with the compiler). Members are found with the name of their struct or enum in front (`Person.name`).
- `target_os` / `target_cpu` - used to evaluate `#if OS == ...`, like `"WINDOWS"` / `"X64"` (defaults to the host).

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
