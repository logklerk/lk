const std = @import("std");
const config = @import("core/config.zig");
const time = @import("core/time.zig");
const storage = @import("core/storage.zig");
const reader = @import("modules/reader.zig");
const shell = @import("modules/shell.zig");

const VERSION = "lk-zig-v0.0.1 (logk-v4)";

fn printUsage() !void {
    const stdout = std.io.getStdOut().writer();
    try stdout.writeAll(
        \LogKlerk (lk) - Zig v0.0.1 (logk-v4 binary storage)
        \
        \Usage:
        \  lk                          Start interactive logging shell
        \  lk -m "<entry>"             Append single activity entry non-interactively
        \  lk lkc [flags] [files...]   Concatenate and decode .logk / .csv logs
        \  lk lks <query> [flags]      Search activity entries across logs
        \  lk --version                Show version and storage format
        \
        \Query Flags (lkc / lks):
        \  -csv | -tsv | -md           Output format (default: table)
        \  --from YYYYMMDD             Filter entries on or after date
        \  --to YYYYMMDD               Filter entries on or before date
        \  --case                      Case-sensitive search (lks)
        \  -n <limit>                  Limit number of matching rows
        \
    );
}

pub fn main() !void {
    var gpa = std.heap.GeneralPurposeAllocator(.{}){};
    defer _ = gpa.deinit();
    const allocator = gpa.allocator();

    var cfg = config.Config.initDefault();
    cfg.loadDefaultPaths();

    const args = try std.process.argsAlloc(allocator);
    defer std.process.argsFree(allocator, args);

    // Invoked via symlink `lkc` or `lks` or subcommand
    const prog_name = std.fs.path.basename(args[0]);
    if (std.mem.eql(u8, prog_name, "lkc")) {
        try runCliQuery(allocator, &cfg, args[1..], false);
        return;
    }
    if (std.mem.eql(u8, prog_name, "lks")) {
        try runCliQuery(allocator, &cfg, args[1..], true);
        return;
    }

    if (args.len <= 1) {
        try shell.runInteractive(allocator, &cfg);
        return;
    }

    const sub = args[1];
    if (std.mem.eql(u8, sub, "-h") or std.mem.eql(u8, sub, "--help")) {
        try printUsage();
    } else if (std.mem.eql(u8, sub, "-v") or std.mem.eql(u8, sub, "--version")) {
        try std.io.getStdOut().writer().print("{s}\n", .{VERSION});
    } else if (std.mem.eql(u8, sub, "-m") and args.len >= 3) {
        var session = try storage.SessionWriter.openSession(&cfg);
        defer session.close();
        try session.appendEntry(time.now(cfg.tz_offset), args[2]);
    } else if (std.mem.eql(u8, sub, "lkc")) {
        try runCliQuery(allocator, &cfg, args[2..], false);
    } else if (std.mem.eql(u8, sub, "lks")) {
        try runCliQuery(allocator, &cfg, args[2..], true);
    } else {
        try printUsage();
    }
}

fn runCliQuery(allocator: std.mem.Allocator, cfg: *const config.Config, args: []const []const u8, is_search: bool) !void {
    var filter = reader.QueryFilter{};
    var targets = std.ArrayList([]const u8).init(allocator);
    defer targets.deinit();

    var i: usize = 0;
    while (i < args.len) : (i += 1) {
        const a = args[i];
        if (std.mem.eql(u8, a, "-csv")) {
            filter.format = .csv;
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
            try targets.append(a);
        }
    }

    _ = try reader.runQuery(allocator, cfg, targets.items, filter);
}
