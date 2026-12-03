const std = @import("std");
const config = @import("../core/config.zig");
const time = @import("../core/time.zig");
const codec = @import("../core/codec.zig");

pub const LogEntry = struct {
    dt: time.DateTime,
    tag: []const u8,
    tag_desc: []const u8,
    text: []const u8,
};

pub const OutputFormat = enum {
    csv_raw,
    table,
    tsv,
    md,
};

pub const QueryFilter = struct {
    pattern: ?[]const u8 = null,
    ignore_case: bool = true,
    from_date: ?u32 = null,
    to_date: ?u32 = null,
    format: OutputFormat = .csv_raw,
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

pub fn printHeader(writer: *std.Io.Writer, fmt: OutputFormat) !void {
    switch (fmt) {
        .csv_raw => {},
        .table => try writer.writeAll("timestamp,tag,description,activity\n"),
        .tsv => try writer.writeAll("timestamp\ttag\tdescription\tactivity\n"),
        .md => try writer.writeAll("| Timestamp | Tag | Description | Activity |\n|---|---|---|---|\n"),
    }
}

fn writeCsvQuoted(writer: *std.Io.Writer, s: []const u8) !void {
    try writer.writeByte('"');
    for (s) |c| {
        if (c == '"') {
            try writer.writeAll("\"\"");
        } else {
            try writer.writeByte(c);
        }
    }
    try writer.writeByte('"');
}

pub fn printEntry(writer: *std.Io.Writer, entry: LogEntry, fmt: OutputFormat) !void {
    var ts_compact_buf: [14]u8 = undefined;
    const ts_compact = entry.dt.formatCompact(&ts_compact_buf);

    var ts_iso_buf: [19]u8 = undefined;
    const ts_iso = entry.dt.formatIso(&ts_iso_buf);

    switch (fmt) {
        .csv_raw, .table => {
            try writer.print("{s},{s},", .{ ts_compact, entry.tag });
            try writeCsvQuoted(writer, entry.tag_desc);
            try writer.writeByte(',');
            try writeCsvQuoted(writer, entry.text);
            try writer.writeByte('\n');
        },
        .tsv => try writer.print("{s}\t{s}\t{s}\t{s}\n", .{ ts_iso, entry.tag, entry.tag_desc, entry.text }),
        .md => try writer.print("| {s} | {s} | {s} | {s} |\n", .{ ts_iso, entry.tag, entry.tag_desc, entry.text }),
    }
}

pub fn processBufferV4(allocator: std.mem.Allocator, raw_file: []const u8, filter: QueryFilter, writer: *std.Io.Writer, match_count: *usize) !void {
    const hdr = try codec.HeaderV4.decode(raw_file);
    if (raw_file.len <= codec.HEADER_SIZE) return;

    const payload = try allocator.dupe(u8, raw_file[codec.HEADER_SIZE..]);
    defer allocator.free(payload);

    if ((hdr.flags & codec.FLAG_WHITENED) != 0) {
        var rng = codec.Xorshift64.init(hdr.seed);
        rng.apply(payload);
    }

    var cur_date = hdr.base_date;
    var pos: usize = 0;

    var tag_buf: [128]u8 = undefined;
    var desc_buf: [256]u8 = undefined;
    var act_buf: [4096]u8 = undefined;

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

        if (op != codec.OP_ENTRY) break;
        if (pos + 3 > payload.len) break;
        const hms = std.mem.readInt(u24, payload[pos..][0..3], .little);
        pos += 3;

        const tag = codec.readPackedField(payload, &pos, &tag_buf) catch break;
        const desc = codec.readPackedField(payload, &pos, &desc_buf) catch break;
        const act = codec.readPackedField(payload, &pos, &act_buf) catch break;

        if (filter.from_date) |fd| {
            if (cur_date < fd) continue;
        }
        if (filter.to_date) |td| {
            if (cur_date > td) continue;
        }

        if (filter.pattern) |pat| {
            const m_act = containsMatch(act, pat, filter.ignore_case);
            const m_tag = containsMatch(tag, pat, filter.ignore_case);
            const m_desc = containsMatch(desc, pat, filter.ignore_case);
            if (!m_act and !m_tag and !m_desc) continue;
        }

        const entry = LogEntry{
            .dt = time.DateTime.fromParts(cur_date, hms),
            .tag = tag,
            .tag_desc = desc,
            .text = act,
        };
        try printEntry(writer, entry, filter.format);
        match_count.* += 1;
    }
}

pub fn runQuery(allocator: std.mem.Allocator, io: std.Io, cfg: *const config.Config, targets: []const []const u8, filter: QueryFilter) !usize {
    var out_buf: [8192]u8 = undefined;
    var stdout_writer = std.Io.File.stdout().writer(io, &out_buf);
    const out = &stdout_writer.interface;

    try printHeader(out, filter.format);
    var matches: usize = 0;

    if (targets.len > 0) {
        for (targets) |path| {
            try processPath(allocator, io, path, filter, out, &matches);
        }
    } else {
        const log_dir = cfg.getLogDir();
        var dir = std.Io.Dir.cwd().openDir(io, log_dir, .{ .iterate = true }) catch {
            try out.flush();
            return 0;
        };
        defer dir.close(io);

        var names: std.ArrayList([]u8) = .empty;
        defer {
            for (names.items) |n| allocator.free(n);
            names.deinit(allocator);
        }

        var it = dir.iterate();
        while (try it.next(io)) |entry| {
            if (entry.kind != .file) continue;
            if (std.mem.endsWith(u8, entry.name, ".logk")) {
                try names.append(allocator, try allocator.dupe(u8, entry.name));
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
            try processPath(allocator, io, full, filter, out, &matches);
        }
    }

    try out.flush();
    return matches;
}

fn processPath(allocator: std.mem.Allocator, io: std.Io, path: []const u8, filter: QueryFilter, writer: *std.Io.Writer, matches: *usize) !void {
    const data = std.Io.Dir.cwd().readFileAlloc(io, path, allocator, .limited(256 * 1024 * 1024)) catch return;
    defer allocator.free(data);

    if (data.len >= codec.HEADER_SIZE and std.mem.eql(u8, data[0..8], codec.MAGIC) and data[8] == codec.VERSION_V4) {
        try processBufferV4(allocator, data, filter, writer, matches);
    }
}
