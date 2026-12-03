const std = @import("std");
const config = @import("../core/config.zig");
const time = @import("../core/time.zig");
const storage = @import("../core/storage.zig");
const reader = @import("reader.zig");

const HISTORY_MAX = 64;

const BANNER =
    \\  _                _    _           _
    \\ | |    ___   __ _| | _| | ___ _ __| | __
    \\ | |   / _ \ / _` | |/ / |/ _ \ '__| |/ /
    \\ | |__| (_) | (_| |   <| |  __/ |  |   <
    \\ |_____\___/ \__, |_|\_\_|\___|_|  |_|\_\
    \\             |___/
    \\| LogKlerk (LK) Zig Binary (.logk) v0.0.1 (logk-v4) |
    \\| 'Just Open Terminal, Type, Enter, Forget' |
    \\
;

fn writeStdout(io: std.Io, data: []const u8) !void {
    try std.Io.File.stdout().writeStreamingAll(io, data);
}

fn readStdinByte(io: std.Io) !?u8 {
    var byte: [1]u8 = undefined;
    var bufs = [_][]u8{&byte};
    const n = try std.Io.File.stdin().readStreaming(io, &bufs);
    if (n == 0) return null;
    return byte[0];
}

fn printBanner(io: std.Io, cfg: *const config.Config) !void {
    const dt = time.now(io, cfg.tz_offset);
    var line_buf: [512]u8 = undefined;
    try writeStdout(io, BANNER);
    const info = std.fmt.bufPrint(&line_buf, "| TIME: {d:0>6} | Source: {s} |\n", .{
        dt.hhmmss(),
        cfg.getSourcePath(),
    }) catch return;
    try writeStdout(io, info);
}

fn formatPrompt(buf: *[128]u8, ctx: []const u8) []const u8 {
    return std.fmt.bufPrint(buf, "lk [[{s}]] > ", .{ctx}) catch "lk [[hyd]] > ";
}

pub fn runInteractive(allocator: std.mem.Allocator, io: std.Io, cfg: *const config.Config) !void {
    var session: ?storage.SessionWriter = null;
    defer if (session) |*s| s.close();

    const stdin_file = std.Io.File.stdin();
    const stdin_fd = stdin_file.handle;

    var history: [HISTORY_MAX][config.MAX_LINE]u8 = undefined;
    var history_lens: [HISTORY_MAX]usize = @splat(0);
    var history_count: usize = 0;

    var ctx_buf: [64]u8 = undefined;
    var ctx_len: usize = 0;
    const init_ctx = cfg.getDefaultContext();
    @memcpy(ctx_buf[0..init_ctx.len], init_ctx);
    ctx_len = init_ctx.len;

    const is_tty = try stdin_file.isTty(io);
    var orig_termios: std.posix.termios = undefined;
    if (is_tty) {
        try printBanner(io, cfg);
        orig_termios = try std.posix.tcgetattr(stdin_fd);
        var raw = orig_termios;
        raw.lflag.ICANON = false;
        raw.lflag.ECHO = false;
        raw.cc[@intFromEnum(std.posix.V.MIN)] = 1;
        raw.cc[@intFromEnum(std.posix.V.TIME)] = 0;
        try std.posix.tcsetattr(stdin_fd, .FLUSH, raw);
    }
    defer if (is_tty) {
        std.posix.tcsetattr(stdin_fd, .FLUSH, orig_termios) catch {};
    };

    var line_buf: [config.MAX_LINE]u8 = undefined;
    var prompt_buf: [128]u8 = undefined;

    while (true) {
        const prompt = formatPrompt(&prompt_buf, ctx_buf[0..ctx_len]);
        if (is_tty) {
            try writeStdout(io, prompt);
        }

        const maybe_len = if (is_tty)
            try readLineTty(io, prompt, &line_buf, &history, &history_lens, history_count)
        else
            try readLinePipe(io, &line_buf);

        const len = maybe_len orelse break;
        const trimmed = std.mem.trim(u8, line_buf[0..len], " \t\r\n");
        if (trimmed.len == 0) continue;

        if (std.mem.eql(u8, trimmed, "exit") or std.mem.eql(u8, trimmed, "quit") or std.mem.eql(u8, trimmed, ":q")) {
            break;
        }

        if (std.mem.eql(u8, trimmed, "clear")) {
            if (is_tty) {
                try writeStdout(io, "\x1b[2J\x1b[H");
                try printBanner(io, cfg);
            }
            continue;
        }

        const slot = history_count % HISTORY_MAX;
        @memcpy(history[slot][0..trimmed.len], trimmed);
        history_lens[slot] = trimmed.len;
        history_count += 1;

        if (std.mem.eql(u8, trimmed, "lkc") or std.mem.startsWith(u8, trimmed, "lkc ")) {
            try dispatchSubcommand(allocator, io, cfg, trimmed);
            continue;
        }
        if (std.mem.eql(u8, trimmed, "lks") or std.mem.startsWith(u8, trimmed, "lks ")) {
            try dispatchSubcommand(allocator, io, cfg, trimmed);
            continue;
        }

        // Lazy-open session file on first log entry
        if (session == null) {
            session = try storage.SessionWriter.openSession(io, cfg);
            if (is_tty) {
                var msg_buf: [320]u8 = undefined;
                const msg = std.fmt.bufPrint(&msg_buf, "[>] logged into {s}\n", .{session.?.getPath()}) catch "";
                try writeStdout(io, msg);
            }
        }

        // Resolve `<tag> <activity>` against lk.conf tags, fallback to `lk` / `"lktags"`
        var tag: []const u8 = "lk";
        var tag_desc: []const u8 = "lktags";
        var activity: []const u8 = trimmed;

        if (std.mem.indexOfScalar(u8, trimmed, ' ')) |sp| {
            const first_tok = trimmed[0..sp];
            const rest = std.mem.trimStart(u8, trimmed[sp + 1 ..], " \t");
            if (rest.len > 0) {
                if (cfg.lookupTag(first_tok)) |desc| {
                    tag = first_tok;
                    tag_desc = desc;
                    activity = rest;
                }
            }
        }

        const dt = time.now(io, cfg.tz_offset);
        try session.?.appendStructured(dt, tag, tag_desc, activity);

        // Update dynamic context bracket `lk [[<ctx>]] >`
        const next_ctx = if (!std.mem.eql(u8, tag, "lk")) tag else activity;
        const c_n = @min(next_ctx.len, 32);
        @memcpy(ctx_buf[0..c_n], next_ctx[0..c_n]);
        ctx_len = c_n;

        if (is_tty) {
            var ts_buf: [14]u8 = undefined;
            const ts_compact = dt.formatCompact(&ts_buf);
            var echo_buf: [2560]u8 = undefined;
            const echo = std.fmt.bufPrint(&echo_buf, "[>] {s},{s},\"{s}\",\"{s}\"\n", .{
                ts_compact,
                tag,
                tag_desc,
                activity,
            }) catch "";
            try writeStdout(io, echo);
        }
    }
}

fn dispatchSubcommand(allocator: std.mem.Allocator, io: std.Io, cfg: *const config.Config, cmdline: []const u8) !void {
    var args: std.ArrayList([]const u8) = .empty;
    defer args.deinit(allocator);

    var it = std.mem.tokenizeScalar(u8, cmdline, ' ');
    while (it.next()) |tok| {
        try args.append(allocator, tok);
    }
    if (args.items.len == 0) return;

    var filter = reader.QueryFilter{};
    var targets: std.ArrayList([]const u8) = .empty;
    defer targets.deinit(allocator);

    const is_search = std.mem.eql(u8, args.items[0], "lks");
    var idx: usize = 1;
    while (idx < args.items.len) : (idx += 1) {
        const a = args.items[idx];
        if (std.mem.eql(u8, a, "-csv")) {
            filter.format = .table;
        } else if (std.mem.eql(u8, a, "-tsv")) {
            filter.format = .tsv;
        } else if (std.mem.eql(u8, a, "-md")) {
            filter.format = .md;
        } else if (is_search and filter.pattern == null and !std.mem.startsWith(u8, a, "-")) {
            filter.pattern = a;
        } else if (!std.mem.startsWith(u8, a, "-")) {
            try targets.append(allocator, a);
        }
    }

    _ = try reader.runQuery(allocator, io, cfg, targets.items, filter);
}

fn readLinePipe(io: std.Io, buf: *[config.MAX_LINE]u8) !?usize {
    var pos: usize = 0;
    while (true) {
        const ch = (try readStdinByte(io)) orelse {
            return if (pos > 0) pos else null;
        };
        if (ch == '\n') return pos;
        if (pos < config.MAX_LINE - 1) {
            buf[pos] = ch;
            pos += 1;
        }
    }
}

fn redrawLine(io: std.Io, prompt: []const u8, buf: []const u8, cursor: usize) !void {
    try writeStdout(io, "\r\x1b[2K");
    try writeStdout(io, prompt);
    try writeStdout(io, buf);
    if (cursor < buf.len) {
        var esc_buf: [32]u8 = undefined;
        const esc = std.fmt.bufPrint(&esc_buf, "\x1b[{d}D", .{buf.len - cursor}) catch return;
        try writeStdout(io, esc);
    }
}

fn readLineTty(
    io: std.Io,
    prompt: []const u8,
    buf: *[config.MAX_LINE]u8,
    history: *const [HISTORY_MAX][config.MAX_LINE]u8,
    history_lens: *const [HISTORY_MAX]usize,
    history_count: usize,
) !?usize {
    var len: usize = 0;
    var cursor: usize = 0;
    var hist_pos: usize = history_count;

    while (true) {
        const c = (try readStdinByte(io)) orelse return null;

        switch (c) {
            4 => {
                if (len == 0) {
                    try writeStdout(io, "\n");
                    return null;
                }
            },
            3 => {
                try writeStdout(io, "^C\n");
                return 0;
            },
            '\r', '\n' => {
                try writeStdout(io, "\n");
                return len;
            },
            1 => {
                cursor = 0;
                try redrawLine(io, prompt, buf[0..len], cursor);
            },
            5 => {
                cursor = len;
                try redrawLine(io, prompt, buf[0..len], cursor);
            },
            21 => {
                if (cursor > 0) {
                    std.mem.copyForwards(u8, buf[0 .. len - cursor], buf[cursor..len]);
                    len -= cursor;
                    cursor = 0;
                    try redrawLine(io, prompt, buf[0..len], cursor);
                }
            },
            127, 8 => {
                if (cursor > 0) {
                    std.mem.copyForwards(u8, buf[cursor - 1 .. len - 1], buf[cursor..len]);
                    len -= 1;
                    cursor -= 1;
                    try redrawLine(io, prompt, buf[0..len], cursor);
                }
            },
            27 => {
                const s0 = (try readStdinByte(io)) orelse continue;
                if (s0 == '[') {
                    const s1 = (try readStdinByte(io)) orelse continue;
                    switch (s1) {
                        'A' => {
                            const min_hist = if (history_count > HISTORY_MAX) history_count - HISTORY_MAX else 0;
                            if (hist_pos > min_hist) {
                                hist_pos -= 1;
                                const slot = hist_pos % HISTORY_MAX;
                                len = history_lens[slot];
                                @memcpy(buf[0..len], history[slot][0..len]);
                                cursor = len;
                                try redrawLine(io, prompt, buf[0..len], cursor);
                            }
                        },
                        'B' => {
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
                                try redrawLine(io, prompt, buf[0..len], cursor);
                            }
                        },
                        'C' => {
                            if (cursor < len) {
                                cursor += 1;
                                try writeStdout(io, "\x1b[C");
                            }
                        },
                        'D' => {
                            if (cursor > 0) {
                                cursor -= 1;
                                try writeStdout(io, "\x1b[D");
                            }
                        },
                        '3' => {
                            const tilde = (try readStdinByte(io)) orelse continue;
                            if (tilde == '~' and cursor < len) {
                                std.mem.copyForwards(u8, buf[cursor .. len - 1], buf[cursor + 1 .. len]);
                                len -= 1;
                                try redrawLine(io, prompt, buf[0..len], cursor);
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
                    try redrawLine(io, prompt, buf[0..len], cursor);
                }
            },
        }
    }
}
