use std::fs;

use zed_extension_api::{
    self as zed,
    lsp::{Symbol, SymbolKind},
    serde_json,
    settings::LspSettings,
    CodeLabel, CodeLabelSpan, LanguageServerId, Result, Worktree,
};

const SERVER_NAME: &str = "jails";

struct JailsExtension {
    cached_binary_path: Option<String>,
}

impl JailsExtension {
    fn server_command(&mut self, worktree: &Worktree) -> Result<zed::Command> {
        let binary = LspSettings::for_worktree(SERVER_NAME, worktree)
            .ok()
            .and_then(|settings| settings.binary);

        let args = binary
            .as_ref()
            .and_then(|binary| binary.arguments.clone())
            .unwrap_or_default();

        let mut env = worktree.shell_env();
        if let Some(extra) = binary.as_ref().and_then(|binary| binary.env.clone()) {
            env.extend(extra);
        }

        if let Some(path) = binary.and_then(|binary| binary.path) {
            return Ok(zed::Command {
                command: path,
                args,
                env,
            });
        }

        if let Some(path) = worktree.which(SERVER_NAME) {
            self.cached_binary_path = Some(path.clone());
            return Ok(zed::Command {
                command: path,
                args,
                env,
            });
        }

        if let Some(path) = &self.cached_binary_path {
            if fs::metadata(path).map_or(false, |stat| stat.is_file()) {
                return Ok(zed::Command {
                    command: path.clone(),
                    args,
                    env,
                });
            }
        }

        Err(
            "Unable to find the `jails` language server. Build it with `jai build.jai - -release`, put its `bin` \
             directory on your PATH or set `lsp.jails.binary.path` in your Zed settings."
                .to_string(),
        )
    }
}

impl zed::Extension for JailsExtension {
    fn new() -> Self {
        Self {
            cached_binary_path: None,
        }
    }

    fn language_server_command(
        &mut self,
        _language_server_id: &LanguageServerId,
        worktree: &Worktree,
    ) -> Result<zed::Command> {
        self.server_command(worktree)
    }

    fn language_server_initialization_options(
        &mut self,
        _language_server_id: &LanguageServerId,
        worktree: &Worktree,
    ) -> Result<Option<serde_json::Value>> {
        Ok(LspSettings::for_worktree(SERVER_NAME, worktree)
            .ok()
            .and_then(|settings| settings.initialization_options))
    }

    fn language_server_workspace_configuration(
        &mut self,
        _language_server_id: &LanguageServerId,
        worktree: &Worktree,
    ) -> Result<Option<serde_json::Value>> {
        let settings = LspSettings::for_worktree(SERVER_NAME, worktree)
            .ok()
            .and_then(|settings| settings.settings)
            .unwrap_or_else(|| serde_json::json!({}));
        Ok(Some(serde_json::json!({ "jails": settings })))
    }

    fn label_for_symbol(
        &self,
        _language_server_id: &LanguageServerId,
        symbol: Symbol,
    ) -> Option<CodeLabel> {
        symbol_label(&symbol.name, symbol.kind)
    }
}

fn symbol_label(name: &str, kind: SymbolKind) -> Option<CodeLabel> {
    let (container, member) = match name.rsplit_once('.') {
        Some((container, member)) => (Some(container), member),
        None => (None, name),
    };

    let mut spans = Vec::new();
    if let Some(container) = container {
        spans.push(CodeLabelSpan::literal(container, Some("type".to_string())));
        spans.push(CodeLabelSpan::literal(".", None));
    }

    let highlight = match kind {
        SymbolKind::Field | SymbolKind::Property => Some("property"),
        SymbolKind::EnumMember => Some("constant"),
        SymbolKind::TypeParameter => Some("type"),
        _ => None,
    };

    let mut code = String::new();

    if let Some(highlight) = highlight {
        spans.push(CodeLabelSpan::literal(member, Some(highlight.to_string())));
    } else {
        let (shown, hidden) = match kind {
            SymbolKind::Function
            | SymbolKind::Method
            | SymbolKind::Constructor
            | SymbolKind::Operator => (" :: ()", " {}"),
            SymbolKind::Struct => (" :: struct", " {}"),
            SymbolKind::Enum => (" :: enum", " {}"),
            SymbolKind::Class | SymbolKind::Interface => (" :: #type", " int;"),
            SymbolKind::Module | SymbolKind::Namespace => (" :: #import", " \"\";"),
            SymbolKind::Package => (" :: #library", " \"\";"),
            SymbolKind::Constant => ("", " :: 0;"),
            SymbolKind::Variable => ("", " := 0;"),
            _ => return None,
        };

        code = format!("{member}{shown}{hidden}");
        spans.push(CodeLabelSpan::code_range(0..member.len() + shown.len()));
    }

    Some(CodeLabel {
        code,
        spans,
        filter_range: (0..name.len()).into(),
    })
}

zed::register_extension!(JailsExtension);
