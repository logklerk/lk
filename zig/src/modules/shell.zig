const std = @import("std");
const config = @import("config.zig");
const time = @import("time.zig");
const storage = @import("storage.zig");
const reader = @import("reader.zig");

const HISTORY_MAX = 64;

pub fn runInteractive(allocator: std.mem.Allocator, cfg: *const config.Config) !void {
    var session = try storage.SessionWriter.openSession(cfg);
    defer session.close();

    const stdin = std.io.getStdIn();
    const stdout = std.io.getStdOut().writer();

    var history: [HISTORY_MAX][config.MAX_LINE]u8 = undefined;
    var history_lens: [HISTORY_MAX]usize = [_]usize{0} ** HISTORY_MAX;
    var history_count: usize = 0;

    const is_tty = std.posix.isatty(stdin.handle);
    var orig_termios: std.posix.termios = undefined;
    if (is_tty) {
        orig_termios = try std.posix.tcgetattr(stdin.handle);
        var raw = orig_termios;
        raw.lflag.ICANON = false;
        raw.lflag.ECHO = false;
        raw.cc[@intFromEnum(std.posix.V.MIN)] = 1;
        raw.cc[@intFromEnum(std.posix.V.TIME)] = 0;
        try std.posix.tcsetattr(stdin.handle, .FLUSH, raw);
    }
    defer if (is_tty) {
        std.posix.tcsetattr(stdin.handle, .FLUSH, orig_termios) catch {};
    };

    var line_buf: [config.MAX_LINE]u8 = undefined;

    while (true) {
        if (is_tty) {
            try stdout.writeAll(cfg.getPrompt());
        }

        const maybe_len = if (is_tty)
            try readLineTty(stdin, stdout, cfg.getPrompt(), &line_buf, &history, &history_lens, history_count)
        else
            try readLinePipe(stdin, &line_buf);

        const len = maybe_len orelse break;
        const trimmed = std.mem.trim(u8, line_buf[0..len], " \t\r\n");
        if (trimmed.len == 0) continue;

        if (std.mem.eql(u8, trimmed, "exit") or std.mem.eql(u8, trimmed, "quit") or std.mem.eql(u8, trimmed, ":q")) {
            break;
        }

        // Save in ring history
        const slot = history_count % HISTORY_MAX;
        @memcpy(history[slot][0..trimmed.len], trimmed);
        history_lens[slot] = trimmed.len;
        history_count += 1;

        // Built-in `lkc` / `lks` dispatch inside interactive session
        if (std.mem.eql(u8, trimmed, "lkc") or std.mem.startsWith(u8, trimmed, "lkc ")) {
            session.flushHeader() catch {};
            try dispatchSubcommand(allocator, cfg, trimmed);
            continue;
        }
        if (std.mem.eql(u8, trimmed, "lks") or std.mem.startsWith(u8, trimmed, "lks ")) {
            session.flushHeader() catch {};
            try dispatchSubcommand(allocator, cfg, trimmed);
            continue;
        }

        // Check configured alias expansion
        const expanded = cfg.lookupAlias(trimmed) orelse trimmed;

        const dt = time.now(cfg.tz_offset);
        try session.appendEntry(dt, expanded);
        session.flushHeader() catch {};
    }
}

fn dispatchSubcommand(allocator: std.mem.Allocator, cfg: *const config.Config, cmdline: []const u8) !void {
    var args = std.ArrayList([]const u8).init(allocator);
    defer args.deinit();

    var it = std.mem.tokenizeScalar(u8, cmdline, ' ');
    while (it.next()) |tok| {
        try args.append(tok);
    }
    if (args.items.len == 0) return;

    var filter = reader.QueryFilter{};
    var targets = std.ArrayList([]const u8).init(allocator);
    defer targets.deinit();

    const is_search = std.mem.eql(u8, args.items[0], "lks");
    var idx: usize = 1;
    while (idx < args.items.len) : (idx += 1) {
        const a = args.items[idx];
        if (std.mem.eql(u8, a, "-csv")) {
            filter.format = .csv;
        } else if (std.mem.eql(u8, a, "-tsv")) {
            filter.format = .tsv;
        } else if (std.mem.eql(u8, a, "-md")) {
            filter.format = .md;
        } else if (is_search and filter.pattern == null and !std.mem.startsWith(u8, a, "-")) {
            filter.pattern = a;
        } else if (!std.mem.startsWith(u8, a, "-")) {
            try targets.append(a);
        }
    }

    _ = try reader.runQuery(allocator, cfg, targets.items, filter);
}

fn readLinePipe(stdin: std.fs.File, buf: *[config.MAX_LINE]u8) !?usize {
    var pos: usize = 0;
    var byte: [1]u8 = undefined;
    while (true) {
        const n = try stdin.read(&byte);
        if (n == 0) {
            return if (pos > 0) pos else null;
        }
        if (byte[0] == '\n') return pos;
        if (pos < config.MAX_LINE - 1) {
            buf[pos] = byte[0];
            pos += 1;
        }
    }
}

fn redrawLine(stdout: anytype, prompt: []const u8, buf: []const u8, cursor: usize) !void {
    try stdout.print("\r\x1b[2K{s}{s}", .{ prompt, buf });
    if (cursor < buf.len) {
        try stdout.print("\x1b[{d}D", .{buf.len - cursor});
    }
}

fn readLineTty(
    stdin: std.fs.File,
    stdout: anytype,
    prompt: []const u8,
    buf: *[config.MAX_LINE]u8,
    history: *const [HISTORY_MAX][config.MAX_LINE]u8,
    history_lens: *const [HISTORY_MAX]usize,
    history_count: usize,
) !?usize {
    var len: usize = 0;
    var cursor: usize = 0;
    var hist_pos: usize = history_count;
    var b: [1]u8 = undefined;

    while (true) {
        const n = try stdin.read(&b);
        if (n == 0) return null;
        const c = b[0];

        switch (c) {
            4 => { // Ctrl-D
                if (len == 0) {
                    try stdout.writeAll("\n");
                    return null;
                }
            },
            3 => { // Ctrl-C
                try stdout.writeAll("^C\n");
                return 0;
            },
            '\r', '\n' => {
                try stdout.writeAll("\n");
                return len;
            },
            1 => { // Ctrl-A (Home)
                cursor = 0;
                try redrawLine(stdout, prompt, buf[0..len], cursor);
            },
            5 => { // Ctrl-E (End)
                cursor = len;
                try redrawLine(stdout, prompt, buf[0..len], cursor);
            },
            21 => { // Ctrl-U (Kill line before cursor)
                if (cursor > 0) {
                    std.mem.copyForwards(u8, buf[0 .. len - cursor], buf[cursor..len]);
                    len -= cursor;
                    cursor = 0;
                    try redrawLine(stdout, prompt, buf[0..len], cursor);
                }
            },
            127, 8 => { // Backspace
                if (cursor > 0) {
                    std.mem.copyForwards(u8, buf[cursor - 1 .. len - 1], buf[cursor..len]);
                    len -= 1;
                    cursor -= 1;
                    try redrawLine(stdout, prompt, buf[0..len], cursor);
                }
            },
            27 => { // Escape sequence
                var seq: [2]u8 = undefined;
                if ((try stdin.read(seq[0..1])) == 0) continue;
                if (seq[0] == '[') {
                    if ((try stdin.read(seq[1..2])) == 0) continue;
                    switch (seq[1]) {
                        'A' => { // Up arrow
                            const min_hist = if (history_count > HISTORY_MAX) history_count - HISTORY_MAX else 0;
                            if (hist_pos > min_hist) {
                                hist_pos -= 1;
                                const slot = hist_pos % HISTORY_MAX;
                                len = history_lens[slot];
                                @memcpy(buf[0..len], history[slot][0..len]);
                                cursor = len;
                                try redrawLine(stdout, prompt, buf[0..len], cursor);
                            }
                        },
                        'B' => { // Down arrow
                            if (hist_pos < history_count) {
                                hist_pos += 1;
                                if (hist_pos == history_count) {
                                    len = 0;
                                    cursor = 0;
                                } else {
                                    const slot = hist_pos % HISTORY_MAX;
                                    len = history_lens[slot];
                                    @memcpy(buf[0..len], history[slot][0..len]);
                                    cursor = len;
                                }
                                try redrawLine(stdout, prompt, buf[0..len], cursor);
                            }
                        },
                        'C' => { // Right arrow
                            if (cursor < len) {
                                cursor += 1;
                                try stdout.writeAll("\x1b[C");
                            }
                        },
                        'D' => { // Left arrow
                            if (cursor > 0) {
                                cursor -= 1;
                                try stdout.writeAll("\x1b[D");
                            }
                        },
                        '3' => { // Delete key: ESC [ 3 ~
                            var tilde: [1]u8 = undefined;
                            _ = try stdin.read(&tilde);
                            if (tilde[0] == '~' and cursor < len) {
                                std.mem.copyForwards(u8, buf[cursor .. len - 1], buf[cursor + 1 .. len]);
                                len -= 1;
                                try redrawLine(stdout, prompt, buf[0..len], cursor);
                            }
                        },
                        else => {},
                    }
                }
            },
            else => {
                if (c >= 32 and c < 127 and len < config.MAX_LINE - 1) {
                    if (cursor < len) {
                        std.mem.copyBackwards(u8, buf[cursor + 1 .. len + 1], buf[cursor..len]);
                    }
                    buf[cursor] = c;
                    len += 1;
                    cursor += 1;
                    try redrawLine(stdout, prompt, buf[0..len], cursor);
                }
            },
        }
    }
}
