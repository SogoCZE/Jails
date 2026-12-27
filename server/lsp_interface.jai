LSP_Message_Header :: struct {
    id: Raw_JSON_Value;
    method: string;
    result: Raw_JSON_Value;
    error: Raw_JSON_Value;
}

LSP_Params_Message :: struct (Params: Type) {
    params: Params;
}

LSP_Response :: struct (Result: Type) {
    jsonrpc := "2.0";
    id: Raw_JSON_Value;
    result: Result;
}

LSP_Error_Response :: struct {
    jsonrpc := "2.0";
    id: Raw_JSON_Value;
    error: LSP_Response_Error;
}

LSP_Response_Error :: struct {
    code: s32;
    message: string;
}

LSP_Notification :: struct (Params: Type) {
    jsonrpc := "2.0";
    method: string;
    params: Params;
}

LSP_Server_Request :: struct (Params: Type) {
    jsonrpc := "2.0";
    id: string;
    method: string;
    params: Params;
}

LSP_Server_Request_Without_Params :: struct {
    jsonrpc := "2.0";
    id: string;
    method: string;
}

LSP_Error_Codes :: enum s32 {
    PARSE_ERROR            :: -32700;
    INVALID_REQUEST        :: -32600;
    METHOD_NOT_FOUND       :: -32601;
    INVALID_PARAMS         :: -32602;
    INTERNAL_ERROR         :: -32603;
    SERVER_NOT_INITIALIZED :: -32002;
    REQUEST_FAILED         :: -32803;
    CONTENT_MODIFIED       :: -32801;
    REQUEST_CANCELLED      :: -32800;
}

LSP_Position :: struct {
    line: s64;
    character: s64;
}

LSP_Range :: struct {
    start: LSP_Position;
    end: LSP_Position;
}

LSP_Location :: struct {
    uri: string;
    range: LSP_Range;
}

LSP_Text_Document_Identifier :: struct {
    uri: string;
}

LSP_Versioned_Text_Document_Identifier :: struct {
    uri: string;
    version: s64;
}

LSP_Text_Document_Item :: struct {
    uri: string;
    languageId: string;
    version: s64;
    text: string;
}

LSP_Text_Document_Params :: struct {
    textDocument: LSP_Text_Document_Identifier;
}

LSP_Cancel_Params :: struct {
    id: Raw_JSON_Value;
}

LSP_Text_Document_Position_Params :: struct {
    textDocument: LSP_Text_Document_Identifier;
    position: LSP_Position;
}

LSP_Text_Document_Range_Params :: struct {
    textDocument: LSP_Text_Document_Identifier;
    range: LSP_Range;
}

LSP_Text_Edit :: struct {
    range: LSP_Range;
    newText: string;
}

LSP_Workspace_Edit :: struct {
    changes: Table(string, [..]LSP_Text_Edit); // Key is URI.
}

LSP_MARKUP_MARKDOWN :: "markdown";

LSP_Markup_Content :: struct {
    kind: string;
    value: string;
}

LSP_Command :: struct {
    title: string;
    command: string;
    arguments: [..]Raw_JSON_Value; @json_optional
}

LSP_Initialize_Params :: struct {
    processId: *s64;
    rootUri: string;
    rootPath: string;
    workspaceFolders: [..]LSP_Workspace_Folder;
    capabilities: LSP_Client_Capabilities;
    initializationOptions: Raw_JSON_Value;
    clientInfo: LSP_Client_Info;
}

LSP_Workspace_Folder :: struct {
    uri: string;
    name: string;
}

LSP_Client_Info :: struct {
    name: string;
    version: string;
}

LSP_Client_Capabilities :: struct {
    general: struct {
        positionEncodings: [..]string;
    };

    textDocument: struct {
        completion: struct {
            completionItem: struct {
                snippetSupport: bool;
                labelDetailsSupport: bool;
                insertReplaceSupport: bool;
            };
        };

        documentSymbol: struct {
            hierarchicalDocumentSymbolSupport: bool;
        };

        publishDiagnostics: struct {
            relatedInformation: bool;
        };
    };

    workspace: struct {
        didChangeWatchedFiles: struct {
            dynamicRegistration: bool;
        };

        semanticTokens: struct {
            refreshSupport: bool;
        };
    };

    window: struct {
        workDoneProgress: bool;
    };
}

LSP_Initialize_Result :: struct {
    capabilities: LSP_Server_Capabilities;
    serverInfo: struct {
        name: string;
        version: string;
    };
}

LSP_Server_Capabilities :: struct {
    positionEncoding: string;

    textDocumentSync: struct {
        openClose := true;
        change: s32 = 2; // Incremental
        save: struct {
            includeText := false;
        };
    };

    completionProvider: struct {
        triggerCharacters: []string;
        resolveProvider := true;
        completionItem: struct {
            labelDetailsSupport := true;
        };
    };

    hoverProvider := true;

    signatureHelpProvider: struct {
        triggerCharacters: []string;
        retriggerCharacters: []string;
    };

    definitionProvider := true;
    declarationProvider := true;
    typeDefinitionProvider := true;
    implementationProvider := true;
    referencesProvider := true;
    documentHighlightProvider := true;

    renameProvider: struct {
        prepareProvider := true;
    };

    documentSymbolProvider: struct {
        label := "Jai";
    };

    workspaceSymbolProvider := true;
    semanticTokensProvider: *LSP_Semantic_Tokens_Options; @json_optional
    foldingRangeProvider := true;
    selectionRangeProvider := true;

    documentLinkProvider: struct {
        resolveProvider := false;
    };

    callHierarchyProvider := true;
    typeHierarchyProvider := true;

    executeCommandProvider: struct {
        commands: []string;
    };

    workspace: struct {
        workspaceFolders: struct {
            supported := true;
            changeNotifications := false;
        };

        fileOperations: struct {
            willRename: LSP_File_Operation_Registration_Options;
            didRename: LSP_File_Operation_Registration_Options;
        };
    };
}

LSP_File_Operation_Registration_Options :: struct {
    filters: []LSP_File_Operation_Filter;
}

LSP_File_Operation_Filter :: struct {
    pattern: struct {
        glob: string;
        matches: string; @json_optional
    };
}

LSP_Semantic_Tokens_Options :: struct {
    legend: LSP_Semantic_Tokens_Legend;
    range := true;
    full := true;
}

LSP_Semantic_Tokens_Legend :: struct {
    tokenTypes: []string;
    tokenModifiers: []string;
}

LSP_Registration_Params :: struct {
    registrations: []LSP_Registration;
}

LSP_Registration :: struct {
    id: string;
    method: string;
    registerOptions: struct {
        watchers: []LSP_File_System_Watcher;
    };
}

LSP_File_System_Watcher :: struct {
    globPattern: string;
}

LSP_Message_Type :: enum s32 {
    ERROR   :: 1;
    WARNING :: 2;
    INFO    :: 3;
    LOG     :: 4;
}

LSP_Log_Message_Params :: struct {
    type: LSP_Message_Type;
    message: string;
}

LSP_Work_Done_Progress_Create_Params :: struct {
    token: string;
}

LSP_Progress_Params :: struct {
    token: string;
    value: struct {
        kind: string;
        title: string; @json_optional
        message: string; @json_optional
    };
}

LSP_Did_Open_Params :: struct {
    textDocument: LSP_Text_Document_Item;
}

LSP_Did_Change_Params :: struct {
    textDocument: LSP_Versioned_Text_Document_Identifier;
    contentChanges: [..]LSP_Content_Change;
}

LSP_Content_Change :: struct {
    range: *LSP_Range; // Null when whole document changed
    text: string;
}

LSP_Did_Change_Watched_Files_Params :: struct {
    changes: [..]LSP_File_Event;
}

LSP_File_Change_Type :: enum s32 {
    CREATED :: 1;
    CHANGED :: 2;
    DELETED :: 3;
}

LSP_File_Event :: struct {
    uri: string;
    type: LSP_File_Change_Type;
}

LSP_Did_Change_Configuration_Params :: struct {
    settings: Raw_JSON_Value;
}

LSP_Execute_Command_Params :: struct {
    command: string;
    arguments: [..]Raw_JSON_Value;
}

LSP_Rename_Files_Params :: struct {
    files: [..]LSP_File_Rename;
}

LSP_File_Rename :: struct {
    oldUri: string;
    newUri: string;
}

LSP_Diagnostic_Severity :: enum s32 {
    ERROR       :: 1;
    WARNING     :: 2;
    INFORMATION :: 3;
    HINT        :: 4;
}

LSP_Diagnostic :: struct {
    range: LSP_Range;
    severity: LSP_Diagnostic_Severity; @json_optional
    code: Raw_JSON_Value; @json_optional
    source: string; @json_optional
    message: string;
    relatedInformation: [..]LSP_Diagnostic_Related_Information; @json_optional
    data: Raw_JSON_Value; @json_optional
}

LSP_Diagnostic_Related_Information :: struct {
    location: LSP_Location;
    message: string;
}

LSP_Publish_Diagnostics_Params :: struct {
    uri: string;
    diagnostics: []LSP_Diagnostic;
}

LSP_Completion_Item_Kind :: enum s32 {
    TEXT           :: 1;
    METHOD         :: 2;
    FUNCTION       :: 3;
    CONSTRUCTOR    :: 4;
    FIELD          :: 5;
    VARIABLE       :: 6;
    CLASS          :: 7;
    INTERFACE      :: 8;
    MODULE         :: 9;
    PROPERTY       :: 10;
    UNIT           :: 11;
    VALUE          :: 12;
    ENUM           :: 13;
    KEYWORD        :: 14;
    SNIPPET        :: 15;
    COLOR          :: 16;
    FILE           :: 17;
    REFERENCE      :: 18;
    FOLDER         :: 19;
    ENUM_MEMBER    :: 20;
    CONSTANT       :: 21;
    STRUCT         :: 22;
    EVENT          :: 23;
    OPERATOR       :: 24;
    TYPE_PARAMETER :: 25;
}

LSP_Insert_Text_Format :: enum s32 {
    PLAIN_TEXT :: 1;
    SNIPPET    :: 2;
}

LSP_Completion_Item_Tag :: enum s32 {
    DEPRECATED :: 1;
}

LSP_Completion_List :: struct {
    isIncomplete: bool;
    items: []LSP_Completion_Item;
}

LSP_Completion_Item :: struct {
    label: string;
    labelDetails: *LSP_Completion_Item_Label_Details; @json_optional
    kind: LSP_Completion_Item_Kind; @json_optional
    tags: [..]LSP_Completion_Item_Tag; @json_optional
    detail: string; @json_optional
    documentation: *LSP_Markup_Content; @json_optional
    sortText: string; @json_optional
    filterText: string; @json_optional
    insertText: string; @json_optional
    insertTextFormat: LSP_Insert_Text_Format; @json_optional
    textEdit: *LSP_Completion_Text_Edit; @json_optional
    additionalTextEdits: []LSP_Text_Edit; @json_optional
    command: *LSP_Command; @json_optional
    data: *LSP_Completion_Item_Data; @json_optional
}

LSP_Completion_Item_Label_Details :: struct {
    detail: string; @json_optional
    description: string; @json_optional
}

LSP_Completion_Text_Edit :: struct {
    newText: string;
    range: *LSP_Range; @json_optional
    insert: *LSP_Range; @json_optional
    replace: *LSP_Range; @json_optional
}

LSP_Completion_Item_Data :: struct {
    path: string;
    line: s64;
    column: s64;
    name: string;
    signature: string; @json_optional
    overloads: s64; @json_optional
}

LSP_Hover :: struct {
    contents: LSP_Markup_Content;
    range: *LSP_Range; @json_optional
}

LSP_Signature_Help :: struct {
    signatures: []LSP_Signature_Information;
    activeSignature: s64;
    activeParameter: s64;
}

LSP_Signature_Information :: struct {
    label: string;
    documentation: *LSP_Markup_Content; @json_optional
    parameters: []LSP_Parameter_Information;
    activeParameter: s64;
}

LSP_Parameter_Information :: struct {
    label: [2]s64;
}

LSP_Reference_Params :: struct {
    textDocument: LSP_Text_Document_Identifier;
    position: LSP_Position;
    reference_context: struct {
        includeDeclaration := true;
    }; @json(context)
}

LSP_Document_Highlight_Kind :: enum s32 {
    TEXT  :: 1;
    READ  :: 2;
    WRITE :: 3;
}

LSP_Document_Highlight :: struct {
    range: LSP_Range;
    kind: LSP_Document_Highlight_Kind;
}

LSP_Prepare_Rename_Result :: struct {
    range: LSP_Range;
    placeholder: string;
}

LSP_Rename_Params :: struct {
    textDocument: LSP_Text_Document_Identifier;
    position: LSP_Position;
    newName: string;
}

LSP_Symbol_Kind :: enum s32 {
    FILE           :: 1;
    MODULE         :: 2;
    NAMESPACE      :: 3;
    PACKAGE        :: 4;
    CLASS          :: 5;
    METHOD         :: 6;
    PROPERTY       :: 7;
    FIELD          :: 8;
    CONSTRUCTOR    :: 9;
    ENUM           :: 10;
    INTERFACE      :: 11;
    FUNCTION       :: 12;
    VARIABLE       :: 13;
    CONSTANT       :: 14;
    STRING         :: 15;
    NUMBER         :: 16;
    BOOLEAN        :: 17;
    ARRAY          :: 18;
    OBJECT         :: 19;
    KEY            :: 20;
    NULL           :: 21;
    ENUM_MEMBER    :: 22;
    STRUCT         :: 23;
    EVENT          :: 24;
    OPERATOR       :: 25;
    TYPE_PARAMETER :: 26;
}

LSP_Symbol_Tag :: enum s32 {
    DEPRECATED :: 1;
}

LSP_Document_Symbol :: struct {
    name: string;
    detail: string; @json_optional
    kind: LSP_Symbol_Kind;
    tags: [..]LSP_Symbol_Tag; @json_optional
    range: LSP_Range;
    selectionRange: LSP_Range;
    children: [..]LSP_Document_Symbol; @json_optional
}

LSP_Symbol_Information :: struct {
    name: string;
    kind: LSP_Symbol_Kind;
    tags: [..]LSP_Symbol_Tag; @json_optional
    location: LSP_Location;
    containerName: string; @json_optional
}

LSP_Workspace_Symbol_Params :: struct {
    query: string;
}

LSP_Semantic_Tokens :: struct {
    data: []u32;
}

LSP_Folding_Range :: struct {
    startLine: s64;
    endLine: s64;
    kind: string; @json_optional
}

LSP_Selection_Range_Params :: struct {
    textDocument: LSP_Text_Document_Identifier;
    positions: [..]LSP_Position;
}

LSP_Selection_Range :: struct {
    range: LSP_Range;
    parent: *LSP_Selection_Range; @json_optional
}

LSP_Document_Link :: struct {
    range: LSP_Range;
    target: string;
    tooltip: string; @json_optional
}

LSP_Declaration_Data :: struct {
    path: string;
    line: s64;
    character: s64;
}

LSP_Hierarchy_Item :: struct {
    name: string;
    kind: LSP_Symbol_Kind;
    tags: [..]LSP_Symbol_Tag; @json_optional
    detail: string; @json_optional
    uri: string;
    range: LSP_Range;
    selectionRange: LSP_Range;
    data: *LSP_Declaration_Data; @json_optional
}

LSP_Hierarchy_Item_Params :: struct {
    item: LSP_Hierarchy_Item;
}

LSP_Call_Hierarchy_Incoming_Call :: struct {
    from: LSP_Hierarchy_Item;
    fromRanges: []LSP_Range;
}

LSP_Call_Hierarchy_Outgoing_Call :: struct {
    to: LSP_Hierarchy_Item;
    fromRanges: []LSP_Range;
}
