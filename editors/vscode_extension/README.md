# Jai Language Server

Jai language support for VS Code, powered by the [Jails](https://github.com/SogoCZE/Jails) language server.

- Completion, signature help and hover info
- Go to definition, references and rename
- Error reporting from the compiler
- Syntax and semantic highlighting

See the [Jails readme](https://github.com/SogoCZE/Jails#features) for all features.

## Install
Download the extension from the [VS Code Marketplace](https://marketplace.visualstudio.com/items?itemName=ApparentlyStudio.jails). The prebuilt version supports x64 Windows, ARM64 macOS and x64 Linux (tested on Ubuntu) at the moment.

You need a Jai compiler. It is detected from your `PATH`, otherwise set `jails.jaiPath` in the settings.

The extension uses `jails.serverPath` from the settings, the Jails binary packed with it or `jails` from your `PATH`.

Projects can be configured with a [`jails.json` config file](https://github.com/SogoCZE/Jails#config-file).

## Manual build

1. Make sure this repo is your working directory (e.g. `cd Jails`).
2. Run `npm install --global @vscode/vsce` to install the Visual Studio Code Extension Manager.
3. Run `jai build.jai - -release` to build the binary.
4. Run `cd editors/vscode_extension` to enter the subdirectory `editors/vscode_extension`.
5. Run `npm install` to install npm dependencies.
6. Run `npm run compile` to generate an extension bundle.
7. Run `npm run pack:<platform>` (mac, linux, windows) to pack the bundle into a file called something like `jails-x.x.x.vsix`.
8. Run `code --install-extension jails-x.x.x.vsix` to install the extension in VS Code.

## Syntax highlighting
The TextMate syntax follows the Jails lexer (`modules/jai_parser/lexer.jai`) and the highlight categories of [tree-sitter-jai](https://github.com/SogoCZE/tree-sitter-jai).
