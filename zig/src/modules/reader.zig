const std = @import("std");
const time = @import("time.zig");
const codec = @import("codec.zig");

pub const LogEntry = struct {
    dt: time.DateTime,
    text: []const u8,
};

pub const OutputFormat = enum {
    table,
    csv,
    tsv,
    md,
};

pub const QueryFilter = struct {
    pattern: ?[]const u8 = null,
    ignore_case: bool = true,
    from_date: ?u32 = null,
    to_date: ?u32 = null,
    format: OutputFormat = .table,
    limit: usize = 0,
};

fn containsMatch(haystack: []const u8, needle: []const u8, ignore_case: bool) bool {
    if (needle.len == 0) return true;
    if (needle.len > haystack.len) return false;
    if (!ignore_case) {
        return std.mem.indexOf(u8, haystack, needle) != null;
    }
    var i: usize = 0;
    while (i + needle.len <= haystack.len) : (i += 1) {
        if (std.ascii.eqlIgnoreCase(haystack[i .. i + needle.len], needle)) return true;
    }
    return false;
}

pub fn printHeader(writer: anytype, fmt: OutputFormat) !void {
    switch (fmt) {
        .csv => try writer.writeAll("timestamp,activity\n"),
        .tsv => try writer.writeAll("timestamp\tactivity\n"),
        .md => try writer.writeAll("| Timestamp | Activity |\n|---|---|\n"),
        .table => {},
    }
}

pub fn printEntry(writer: anytype, entry: LogEntry, fmt: OutputFormat) !void {
    var ts_buf: [19]u8 = undefined;
    const ts = entry.dt.formatIso(&ts_buf);

    switch (fmt) {
        .table => try writer.print("[{s}] {s}\n", .{ ts, entry.text }),
        .tsv => try writer.print("{s}\t{s}\n", .{ ts, entry.text }),
        .md => try writer.print("| {s} | {s} |\n", .{ ts, entry.text }),
        .csv => {
            try writer.print("{s},\"", .{ts});
            for (entry.text) |c| {
                if (c == '"') {
                    try writer.writeAll("\"\"");
                } else {
                    try writer.writeByte(c);
                }
            }
            try writer.writeAll("\"\n");
        },
    }
}

/// Decodes a `logk-v4` file buffer and streams matching entries to `writer`.
pub fn processBufferV4(allocator: std.mem.Allocator, raw_file: []const u8, filter: QueryFilter, writer: anytype, match_count: *usize) !void {
    const hdr = try codec.HeaderV4.decode(raw_file);
    if (raw_file.len <= codec.HEADER_SIZE) return;

    const payload = try allocator.dupe(u8, raw_file[codec.HEADER_SIZE..]);
    defer allocator.free(payload);

    if ((hdr.flags & codec.FLAG_WHITENED) != 0) {
        var rng = codec.Xorshift64.init(hdr.seed);
        rng.apply(payload);
    }

    var dict = codec.PrefixDict{};
    var cur_date = hdr.base_date;
    var pos: usize = 0;

    var line_buf: [4096]u8 = undefined;
    var suffix_buf: [256]u8 = undefined;

    while (pos < payload.len) {
        if (filter.limit > 0 and match_count.* >= filter.limit) break;

        const op = payload[pos];
        pos += 1;

        if (op == codec.OP_DATE_SYNC) {
            if (pos + 4 > payload.len) break;
            cur_date = std.mem.readInt(u32, payload[pos..][0..4], .little);
            pos += 4;
            continue;
        }

        if (op == codec.OP_DICT_DEF) {
            if (pos + 2 > payload.len) break;
            const rule_id = payload[pos];
            const parent_id = payload[pos + 1];
            pos += 2;
            const slen = codec.readVarint(payload, &pos) catch break;
            const unpacked = codec.unpack6Bit(payload, &pos, slen, &suffix_buf) catch break;
            dict.insert(rule_id, parent_id, suffix_buf[0..unpacked]);
            continue;
        }

        // Activity record: op == rule_id (0..253)
        if (pos + 3 > payload.len) break;
        const hms = std.mem.readInt(u24, payload[pos..][0..3], .little);
        pos += 3;

        const rem_len = codec.readVarint(payload, &pos) catch break;
        const prefix_len = dict.resolve(op, &line_buf) catch 0;
        const rem_unpacked = codec.unpack6Bit(payload, &pos, rem_len, line_buf[prefix_len..]) catch break;
        const total_len = prefix_len + rem_unpacked;

        if (filter.from_date) |fd| {
            if (cur_date < fd) continue;
        }
        if (filter.to_date) |td| {
            if (cur_date > td) continue;
        }

        const text = line_buf[0..total_len];
        if (filter.pattern) |pat| {
            if (!containsMatch(text, pat, filter.ignore_case)) continue;
        }

        const entry = LogEntry{
            .dt = time.DateTime.fromParts(cur_date, hms),
            .text = text,
        };
        try printEntry(writer, entry, filter.format);
        match_count.* += 1;
    }
}

/// Also decodes plain `.csv` files for unified `lkc` / `lks` querying
pub fn processBufferCsv(raw_file: []const u8, filter: QueryFilter, writer: anytype, match_count: *usize) !void {
    var lines = std.mem.splitScalar(u8, raw_file, '\n');
    var first = true;
    while (lines.next()) |raw_line| {
        if (filter.limit > 0 and match_count.* >= filter.limit) break;
        const line = std.mem.trimRight(u8, raw_line, "\r");
        if (line.len == 0) continue;
        if (first) {
            first = false;
            if (std.mem.startsWith(u8, line, "timestamp,") or std.mem.startsWith(u8, line, "date,")) continue;
        }

        const comma = std.mem.indexOfScalar(u8, line, ',') orelse continue;
        const ts_str = line[0..comma];
        var act = line[comma + 1 ..];
        if (act.len >= 2 and act[0] == '"' and act[act.len - 1] == '"') {
            act = act[1 .. act.len - 1];
        }

        if (filter.pattern) |pat| {
            if (!containsMatch(act, pat, filter.ignore_case)) continue;
        }

        // Parse YYYY-MM-DD HH:MM:SS or YYYYMMDDHHMMSS
        var ymd: u32 = 0;
        var hms: u24 = 0;
        if (ts_str.len >= 19 and ts_str[4] == '-') {
            const y = std.fmt.parseInt(u32, ts_str[0..4], 10) catch 0;
            const m = std.fmt.parseInt(u32, ts_str[5..7], 10) catch 0;
            const d = std.fmt.parseInt(u32, ts_str[8..10], 10) catch 0;
            const hh = std.fmt.parseInt(u24, ts_str[11..13], 10) catch 0;
            const mm = std.fmt.parseInt(u24, ts_str[14..16], 10) catch 0;
            const ss = std.fmt.parseInt(u24, ts_str[17..19], 10) catch 0;
            ymd = y * 10000 + m * 100 + d;
            hms = hh * 10000 + mm * 100 + ss;
        } else if (ts_str.len >= 14) {
            ymd = std.fmt.parseInt(u32, ts_str[0..8], 10) catch 0;
            hms = std.fmt.parseInt(u24, ts_str[8..14], 10) catch 0;
        }

        if (filter.from_date) |fd| {
            if (ymd != 0 and ymd < fd) continue;
        }
        if (filter.to_date) |td| {
            if (ymd != 0 and ymd > td) continue;
        }

        const entry = LogEntry{
            .dt = time.DateTime.fromParts(ymd, hms),
            .text = act,
        };
        try printEntry(writer, entry, filter.format);
        match_count.* += 1;
    }
}

pub fn runQuery(allocator: std.mem.Allocator, cfg: *const config.Config, targets: []const []const u8, filter: QueryFilter) !usize {
    const stdout = std.io.getStdOut().writer();
    var bw = std.io.bufferedWriter(stdout);
    const out = bw.writer();

    try printHeader(out, filter.format);
    var matches: usize = 0;

    if (targets.len > 0) {
        for (targets) |path| {
            try processPath(allocator, path, filter, out, &matches);
        }
    } else {
        const log_dir = cfg.getLogDir();
        var dir = std.fs.cwd().openDir(log_dir, .{ .iterate = true }) catch {
            try bw.flush();
            return 0;
        };
        defer dir.close();

        var names = std.ArrayList([]u8).init(allocator);
        defer {
            for (names.items) |n| allocator.free(n);
            names.deinit();
        }

        var it = dir.iterate();
        while (try it.next()) |entry| {
            if (entry.kind != .file) continue;
            if (std.mem.endsWith(u8, entry.name, ".logk")) {
                try names.append(try allocator.dupe(u8, entry.name));
            }
        }

        std.mem.sort([]u8, names.items, {}, struct {
            fn lessThan(_: void, a: []u8, b: []u8) bool {
                return std.mem.order(u8, a, b) == .lt;
            }
        }.lessThan);

        var path_buf: [512]u8 = undefined;
        for (names.items) |name| {
            const full = try std.fmt.bufPrint(&path_buf, "{s}/{s}", .{ log_dir, name });
            try processPath(allocator, full, filter, out, &matches);
        }
    }

    try bw.flush();
    return matches;
}

fn processPath(allocator: std.mem.Allocator, path: []const u8, filter: QueryFilter, writer: anytype, matches: *usize) !void {
    const file = std.fs.cwd().openFile(path, .{}) catch return;
    defer file.close();

    const data = file.readToEndAlloc(allocator, 256 * 1024 * 1024) catch return;
    defer allocator.free(data);

    if (data.len >= codec.HEADER_SIZE and std.mem.eql(u8, data[0..8], codec.MAGIC) and data[8] == codec.VERSION_V4) {
        try processBufferV4(allocator, data, filter, writer, matches);
    } else if (std.mem.endsWith(u8, path, ".csv")) {
        try processBufferCsv(data, filter, writer, matches);
    }
}
