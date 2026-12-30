# Jai (Jails) for Zed
Zed extension for Jai with tree-sitter highlighting ([tree-sitter-jai](https://github.com/SogoCZE/tree-sitter-jai)) and the [Jails](../../readme.md) language server. It also adds outline and vim text objects.

## Install
1. Build the language server (`jai build.jai - -release` in the repository root) and put `bin/` on your `PATH` or point Zed to it (see below).
2. In Zed run `zed: extensions`, choose **Install Dev Extension** and select this `zed_extension` folder. Zed needs Rust (`rustup`) to compile the extension.
3. If you have the older `jai` extension installed, uninstall it. Both register the `Jai` language.

## Settings
```json
{
  "lsp": {
    "jails": {
      "binary": {
        "path": "/path/to/Jails/bin/jails",
        "arguments": ["-log_file", "/tmp/jails.log"]
      },
      "initialization_options": {
        "jai_path": "/path/to/jai"
      }
    }
  }
}
```

`initialization_options` and `settings` accept the same keys as `jails.json` (see the [main readme](../../readme.md#config-file)). A `jails.json` in the project root works as well.

## Outline
Buffer symbols, the outline panel and breadcrumbs are made by tree-sitter (`languages/jai/outline.scm`). It does not see the members inside of an `#if`. To get them from the language server instead:

```json
{
  "languages": {
    "Jai": {
      "document_symbols": "on"
    }
  }
}
```

## Folding
Zed folds by indentation by default. To also fold `#scope_file`, `#scope_module` and `#scope_export` sections, imports and comments, turn on folding from the language server:

```json
{
  "languages": {
    "Jai": {
      "document_folding_ranges": "on"
    }
  }
}
```

An extension can't turn these settings on by itself.

## Grammar
`extension.toml` pins `tree-sitter-jai` to a commit. When the grammar changes, push it and update `rev`. To try a local grammar use `repository = "file:///absolute/path/to/tree-sitter-jai"` with a commit of that repo.
