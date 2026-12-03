const std = @import("std");
const config = @import("core/config.zig");
const time = @import("core/time.zig");
const storage = @import("core/storage.zig");
const reader = @import("modules/reader.zig");
const shell = @import("modules/shell.zig");

const VERSION = "lk-zig-v0.0.1 (logk-v4)";

fn printUsage(io: std.Io) !void {
    var out_buf: [1024]u8 = undefined;
    var stdout_writer = std.Io.File.stdout().writer(io, &out_buf);
    const out = &stdout_writer.interface;
    try out.writeAll(
        \\LogKlerk (lk) - Zig v0.0.1 (logk-v4 binary storage)
        \\
        \\Usage:
        \\  lk                          Start interactive logging shell
        \\  lk -m "<entry>"             Append single activity entry non-interactively
        \\  lk lkc [flags] [files...]   Concatenate and decode .logk / .csv logs
        \\  lk lks <query> [flags]      Search activity entries across logs
        \\  lk --version                Show version and storage format
        \\
        \\Query Flags (lkc / lks):
        \\  -csv | -tsv | -md           Output format (default: table)
        \\  --from YYYYMMDD             Filter entries on or after date
        \\  --to YYYYMMDD               Filter entries on or before date
        \\  --case                      Case-sensitive search (lks)
        \\  -n <limit>                  Limit number of matching rows
        \\
    );
    try out.flush();
}

pub fn main(init: std.process.Init) !void {
    const allocator = init.gpa;
    const io = init.io;

    var cfg = config.Config.initDefault();
    cfg.loadDefaultPaths(io, init.environ_map);

    const args = try init.minimal.args.toSlice(allocator);
    defer allocator.free(args);

    const prog_name = std.fs.path.basename(args[0]);
    if (std.mem.eql(u8, prog_name, "lkc")) {
        try runCliQuery(allocator, io, &cfg, args[1..], false);
        return;
    }
    if (std.mem.eql(u8, prog_name, "lks")) {
        try runCliQuery(allocator, io, &cfg, args[1..], true);
        return;
    }

    if (args.len <= 1) {
        try shell.runInteractive(allocator, io, &cfg);
        return;
    }

    const sub = args[1];
    if (std.mem.eql(u8, sub, "-h") or std.mem.eql(u8, sub, "--help")) {
        try printUsage(io);
    } else if (std.mem.eql(u8, sub, "-v") or std.mem.eql(u8, sub, "--version")) {
        var out_buf: [128]u8 = undefined;
        var stdout_writer = std.Io.File.stdout().writer(io, &out_buf);
        try stdout_writer.interface.print("{s}\n", .{VERSION});
        try stdout_writer.interface.flush();
    } else if (std.mem.eql(u8, sub, "-m") and args.len >= 3) {
        var session = try storage.SessionWriter.openSession(io, &cfg);
        defer session.close();
        try session.appendStructured(time.now(io, cfg.tz_offset), "lk", "lktags", args[2]);
    } else if (std.mem.eql(u8, sub, "lkc")) {
        try runCliQuery(allocator, io, &cfg, args[2..], false);
    } else if (std.mem.eql(u8, sub, "lks")) {
        try runCliQuery(allocator, io, &cfg, args[2..], true);
    } else {
        try printUsage(io);
    }
}

fn runCliQuery(allocator: std.mem.Allocator, io: std.Io, cfg: *const config.Config, args: []const []const u8, is_search: bool) !void {
    var filter = reader.QueryFilter{};
    var targets: std.ArrayList([]const u8) = .empty;
    defer targets.deinit(allocator);

    var i: usize = 0;
    while (i < args.len) : (i += 1) {
        const a = args[i];
        if (std.mem.eql(u8, a, "-csv")) {
            filter.format = .table;
        } else if (std.mem.eql(u8, a, "-tsv")) {
            filter.format = .tsv;
        } else if (std.mem.eql(u8, a, "-md")) {
            filter.format = .md;
        } else if (std.mem.eql(u8, a, "--case")) {
            filter.ignore_case = false;
        } else if (std.mem.eql(u8, a, "--from") and i + 1 < args.len) {
            i += 1;
            filter.from_date = std.fmt.parseInt(u32, args[i], 10) catch null;
        } else if (std.mem.eql(u8, a, "--to") and i + 1 < args.len) {
            i += 1;
            filter.to_date = std.fmt.parseInt(u32, args[i], 10) catch null;
        } else if (std.mem.eql(u8, a, "-n") and i + 1 < args.len) {
            i += 1;
            filter.limit = std.fmt.parseInt(usize, args[i], 10) catch 0;
        } else if (is_search and filter.pattern == null and !std.mem.startsWith(u8, a, "-")) {
            filter.pattern = a;
        } else if (!std.mem.startsWith(u8, a, "-")) {
            try targets.append(allocator, a);
        }
    }

    _ = try reader.runQuery(allocator, io, cfg, targets.items, filter);
}
