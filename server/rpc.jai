MAX_MESSAGE_BODY_SIZE :: 512 * 1024 * 1024;
MAX_HEADER_LINE_SIZE  :: 8 * 1024;

Stdin_Reader :: struct {
    buffer: [64 * 1024]u8;
    start: int;
    end: int;
    eof: bool;
}

stdin_reader: Stdin_Reader;

stdout_lock: Mutex;

Incoming_Message :: struct {
    body: string; // Heap the receiver frees it
    received: Apollo_Time;
    closed: bool;
}

Incoming_Queue :: struct {
    thread: Thread;
    lock: Mutex;
    available: Semaphore;
    messages: [..]Incoming_Message;
}

incoming: Incoming_Queue;

rpc_init :: () {
    init(*stdout_lock);
    init(*incoming.lock);
    init(*incoming.available);
}

start_reader_thread :: () {
    thread_init(*incoming.thread, reader_thread_proc);
    thread_start(*incoming.thread);
}

rpc_take_messages :: (messages: *[..]Incoming_Message, wait: bool) {
    while true {
        lock(*incoming.lock);
        count := incoming.messages.count;

        for incoming.messages {
            array_add(messages, it);
        }

        incoming.messages.count = 0;
        unlock(*incoming.lock);

        if count > 0 || !wait {
            return;
        }

        wait_for(*incoming.available);
    }
}

rpc_post_notification :: (method: string) {
    message: Incoming_Message;
    message.body = sprint("{\"jsonrpc\":\"2.0\",\"method\":\"%\"}", method);
    message.received = current_time_monotonic();
    add_incoming_message(message);
}

// Returns (body, ok, closed). Body is allocated with context.allocator.
rpc_read_message :: () -> string, bool, bool {
    content_length := -1;
    header_count := 0;

    while true {
        line, ok := read_line();
        if !ok {
            return "", false, true;
        }

        line = trim_right(line, "\r\n");
        if line.count == 0 {
            if header_count == 0 {
                continue;
            }

            break;
        }

        header_count += 1;

        colon := find_index_from_left(line, #char ":");
        if colon < 0 {
            continue;
        }

        name  := trim(slice(line, 0, colon));
        value := trim(slice(line, colon + 1, line.count - colon - 1));

        if equal_nocase(name, "Content-Length") {
            parsed, parsed_ok := string_to_int(value);
            if parsed_ok && parsed >= 0 {
                content_length = parsed;
            }
        }
    }

    if content_length < 0 {
        log_error("Message without Content-Length header.");
        return "", false, false;
    }

    if content_length > MAX_MESSAGE_BODY_SIZE {
        log_error("Message body of % bytes is too large.", content_length);
        return "", false, true;
    }

    body := alloc_string(content_length);
    if !read_exact(body.data, content_length) {
        free(body);
        return "", false, true;
    }

    return body, true, false;
}

rpc_write :: (body: string) {
    lock(*stdout_lock);
    defer unlock(*stdout_lock);

    header := tprint("Content-Length: %\r\n\r\n", body.count);
    write_all(header);
    write_all(body);
}

#scope_file

reader_thread_proc :: (thread: *Thread) -> s64 {
    context.logger = lsp_logger;

    while true {
        body, ok, closed := rpc_read_message();

        if ok || closed {
            message: Incoming_Message;
            message.body = body;
            message.received = current_time_monotonic();
            message.closed = closed;
            add_incoming_message(message);
        }

        reset_temporary_storage();

        if closed {
            break;
        }
    }

    return 0;
}

add_incoming_message :: (message: Incoming_Message) {
    lock(*incoming.lock);
    array_add(*incoming.messages, message);
    unlock(*incoming.lock);
    signal(*incoming.available);
}

fill_buffer :: () -> bool {
    using stdin_reader;

    if eof {
        return false;
    }

    start = 0;
    end = 0;

    while true {
        #if OS == .WINDOWS {
            read_count: u32;
            handle := GetStdHandle(STD_INPUT_HANDLE);
            ok := ReadFile(handle, buffer.data + end, cast(u32) (buffer.count - end), *read_count, null);
            if !ok || read_count == 0 {
                eof = true;
                return false;
            }

            end += read_count;
            return true;
        } else {
            count := read(STDIN_FILENO, buffer.data + end, cast(u64) (buffer.count - end));
            if count < 0 {
                error_code := errno();
                if error_code == EINTR {
                    continue;
                }

                if error_code == EAGAIN {
                    sleep_milliseconds(1);
                    continue;
                }

                eof = true;
                return false;
            }

            if count == 0 {
                eof = true;
                return false;
            }

            end += count;
            return true;
        }
    }

    return false;
}

read_line :: () -> string, bool {
    using stdin_reader;

    builder: String_Builder;
    builder.allocator = temp;
    total := 0;

    while true {
        if start == end {
            if !fill_buffer() {
                return "", false;
            }
        }

        for i: start..end-1 {
            if buffer[i] == #char "\n" {
                chunk := to_string(buffer.data + start, i - start + 1);
                append(*builder, chunk);
                start = i + 1;
                return builder_to_string(*builder,, temp), true;
            }
        }

        chunk := to_string(buffer.data + start, end - start);
        total += chunk.count;

        if total > MAX_HEADER_LINE_SIZE {
            log_error("Header line too long.");
        } else {
            append(*builder, chunk);
        }

        start = end;
    }

    return "", false;
}

read_exact :: (destination: *u8, count: int) -> bool {
    using stdin_reader;

    written := 0;

    while written < count {
        if start == end {
            if !fill_buffer() {
                return false;
            }
        }

        available := end - start;
        to_copy := min(available, count - written);
        memcpy(destination + written, buffer.data + start, to_copy);
        start += to_copy;
        written += to_copy;
    }

    return true;
}

write_all :: (text: string) {
    #if OS == .WINDOWS {
        handle := GetStdHandle(STD_OUTPUT_HANDLE);
        written_total := 0;

        while written_total < text.count {
            written: u32;
            ok := WriteFile(handle, text.data + written_total, cast(u32) (text.count - written_total), *written, null);
            if !ok {
                break;
            }

            written_total += written;
        }
    } else {
        written_total := 0;

        while written_total < text.count {
            written := write(STDOUT_FILENO, text.data + written_total, cast(u64) (text.count - written_total));
            if written < 0 {
                if errno() == EINTR {
                    continue;
                }

                if errno() == EAGAIN {
                    sleep_milliseconds(1);
                    continue;
                }

                break;
            }

            written_total += written;
        }
    }
}
