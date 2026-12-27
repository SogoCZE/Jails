# Jai for Sublime Text
Sublime Text package for Jai with syntax highlighting derived from [tree-sitter-jai](https://github.com/SogoCZE/tree-sitter-jai). Needs Sublime Text 4 (build 4075 or newer).

## Install
Link (or copy) this folder into the Sublime Text `Packages` directory under the name `Jai`.

```sh
# macOS
ln -s "$PWD/editors/sublime_extension" "$HOME/Library/Application Support/Sublime Text/Packages/Jai"

# Linux
ln -s "$PWD/editors/sublime_extension" "$HOME/.config/sublime-text/Packages/Jai"
```

```bat
:: Windows
mklink /D "%APPDATA%\Sublime Text\Packages\Jai" "%CD%\editors\sublime_extension"
```

## Language server
Install the [LSP](https://packagecontrol.io/packages/LSP) package and add Jails to its language servers (`Preferences: LSP Server Configurations` in the command palette).

```json
{
    "Jails": {
        "enabled": true,
        "command": ["/path/to/Jails/bin/jails"],
        "selector": "source.jai",
        "initialization_options": {
            "jai_path": "/path/to/jai"
        }
    }
}
```

`initialization_options` accept the same keys as `jails.json` (see the [main readme](../../readme.md#config-file)). Semantic tokens from the server are used when you set `"semantic_highlighting": true` in `LSP.sublime-settings`.
