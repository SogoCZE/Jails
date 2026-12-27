handle_document_link :: (request: *Request) {
    file := request_file(request);
    if !file {
        return;
    }

    links: [..]LSP_Document_Link;
    links.allocator = temp;

    for node: file.all_nodes {
        target := directive_target_path(file, node);
        if target.count == 0 || !file_exists(target) {
            continue;
        }

        range, found := directive_path_range(file, node);
        if !found {
            continue;
        }

        link: LSP_Document_Link;
        link.range = to_lsp_range(file, range);
        link.target = path_to_uri(target);
        link.tooltip = target;
        array_add(*links, link);
    }

    lsp_respond(request.id, links);
}
