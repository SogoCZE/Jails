import { ExtensionContext, commands, window, workspace } from "vscode";

import * as path from "path";
import * as fs from "fs";

import {
    DidChangeConfigurationNotification,
    LanguageClient,
    LanguageClientOptions,
    ServerOptions
} from "vscode-languageclient/node";

let client: LanguageClient | undefined;

function findServer(context: ExtensionContext): string | undefined {
    const configured = workspace.getConfiguration("jails").get<string>("serverPath");
    if (configured && configured.length > 0) {
        return configured;
    }

    const extension = process.platform === "win32" ? ".exe" : "";
    const candidates = [
        path.join(context.extensionPath, "out", `jails-${process.platform}-${process.arch}${extension}`),
        path.join(context.extensionPath, "out", `jails${extension}`),
    ];

    for (const dir of (process.env.PATH ?? "").split(path.delimiter)) {
        if (dir.length > 0) {
            candidates.push(path.join(dir, `jails${extension}`));
        }
    }

    return candidates.find(candidate => fs.existsSync(candidate));
}

function explicitSettings(context: ExtensionContext): Record<string, unknown> {
    const config = workspace.getConfiguration("jails");
    const properties = context.extension.packageJSON.contributes.configuration.properties as Record<string, unknown>;
    const settings: Record<string, unknown> = {};

    for (const key of Object.keys(properties)) {
        const name = key.substring("jails.".length);
        const inspected = config.inspect(name);
        const value = inspected?.workspaceFolderValue ?? inspected?.workspaceValue ?? inspected?.globalValue;

        if (value !== undefined && value !== "") {
            settings[name] = value;
        }
    }

    return settings;
}

export function activate(context: ExtensionContext) {
    const server = findServer(context);
    if (!server) {
        window.showErrorMessage(`Jails on ${process.platform}-${process.arch} is not yet supported. But you can build Jails yourself https://github.com/SogoCZE/Jails/blob/main/editors/vscode_extension/README.md#manual-build and set \`jails.serverPath\`.`);
        return;
    }

    const args: string[] = [];
    const logFile = workspace.getConfiguration("jails").get<string>("logFile");
    if (logFile) {
        args.push("-log_file", logFile);
    }

    const serverOptions: ServerOptions = {
        command: server,
        args,
    };

    const clientOptions: LanguageClientOptions = {
        documentSelector: [{ scheme: "file", language: "jai" }],
        initializationOptions: { ...explicitSettings(context), vscodeCommands: true },
        synchronize: { configurationSection: "jails" },
        middleware: {
            workspace: {
                didChangeConfiguration: async () => {
                    await client?.sendNotification(DidChangeConfigurationNotification.type, { settings: { jails: explicitSettings(context) } });
                },
            },
        },
    };

    client = new LanguageClient(
        "jails", "Jai Language Server", serverOptions, clientOptions
    );

    context.subscriptions.push(
        commands.registerCommand("jails.start", () => client?.start()),
        commands.registerCommand("jails.stop", async () => await client?.stop()),
        commands.registerCommand("jails.restart", async () => await client?.restart()),
    );

    client.start();
}

export function deactivate() {
    if (!client) {
        return;
    }

    return client.stop();
}
