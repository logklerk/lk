const std = @import("std");
const codec = @import("../src/core/codec.zig");
const time = @import("../src/core/time.zig");
const config = @import("../src/core/config.zig");
const storage = @import("../src/core/storage.zig");
const reader = @import("../src/modules/reader.zig");

test "6-bit pack and unpack roundtrip with escapes and symbols" {
    const sample = "git commit -m 'fix: [logk-v4] UTF-8 ~!@#$%^&*()_+'";
    var packed_buf: [256]u8 = undefined;
    const packed_len = try codec.pack6Bit(sample, &packed_buf);

    var pos: usize = 0;
    var unpacked_buf: [256]u8 = undefined;
    const unpacked_len = try codec.unpack6Bit(packed_buf[0..packed_len], &pos, sample.len, &unpacked_buf);

    try std.testing.expectEqualStrings(sample, unpacked_buf[0..unpacked_len]);
}

test "Xorshift64 whitening symmetry" {
    var data = "LOGKLERK-V4-TEST-PAYLOAD".*;
    const orig = data;

    var enc = codec.Xorshift64.init(0x123456789ABCDEF0);
    enc.apply(&data);
    try std.testing.expect(!std.mem.eql(u8, &data, &orig));

    var dec = codec.Xorshift64.init(0x123456789ABCDEF0);
    dec.apply(&data);
    try std.testing.expectEqualStrings(&orig, &data);
}

test "logk-v4 session write, prefix dictionary promotion, date rollover, and lks/lkc query" {
    const allocator = std.testing.allocator;
    var tmp = std.testing.tmpDir(.{});
    defer tmp.cleanup();

    const tmp_path = try tmp.dir.realpathAlloc(allocator, ".");
    defer allocator.free(tmp_path);

    var cfg = config.Config.initDefault();
    cfg.setLogDir(tmp_path);

    var session = try storage.SessionWriter.openSession(&cfg);
    const log_path = try allocator.dupe(u8, session.getPath());
    defer allocator.free(log_path);

    const d1 = time.DateTime{ .year = 2026, .month = 12, .day = 3, .hour = 16, .minute = 25, .second = 0 };
    const d2 = time.DateTime{ .year = 2026, .month = 12, .day = 4, .hour = 9, .minute = 10, .second = 30 };

    try session.appendEntry(d1, "[dev] build lk-zig-v0.0.1");
    try session.appendEntry(d1, "[dev] test logk-v4 codec");
    try session.appendEntry(d1, "[dev] inspect hex dump with xxd");
    try session.appendEntry(d2, "[ops] deploy binary to /usr/local/bin");
    session.close();

    // Verify raw file has no plaintext ASCII in payload
    const raw_bytes = try std.fs.cwd().readFileAlloc(allocator, log_path, 1024 * 1024);
    defer allocator.free(raw_bytes);
    try std.testing.expectEqualStrings("LOGKLERK", raw_bytes[0..8]);
    try std.testing.expectEqual(@as(u8, 0x04), raw_bytes[8]);
    try std.testing.expect(std.mem.indexOf(u8, raw_bytes[32..], "xxd") == null);

    // Query with lks filter
    var out = std.ArrayList(u8).init(allocator);
    defer out.deinit();

    var matches: usize = 0;
    try reader.processBufferV4(allocator, raw_bytes, .{
        .pattern = "xxd",
        .format = .csv,
    }, out.writer(), &matches);

    try std.testing.expectEqual(@as(usize, 1), matches);
    try std.testing.expectEqualStrings("2026-12-03 16:25:00,\"[dev] inspect hex dump with xxd\"\n", out.items);
}
