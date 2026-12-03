const std = @import("std");
const config = @import("config.zig");
const time = @import("time.zig");
const codec = @import("codec.zig");

pub const SessionWriter = struct {
    io: std.Io,
    file: std.Io.File,
    offset: u64 = 0,
    path_buf: [config.MAX_PATH]u8 = undefined,
    path_len: usize = 0,
    header: codec.HeaderV4,
    current_date: u32,
    rng: codec.Xorshift64,

    pub fn openSession(io: std.Io, cfg: *const config.Config) !SessionWriter {
        const dt = time.now(io, cfg.tz_offset);
        const ymd = dt.yyyymmdd();
        const dir = cfg.getLogDir();

        std.Io.Dir.cwd().createDirPath(io, dir) catch {};

        var ts_buf: [14]u8 = undefined;
        const ts_compact = dt.formatCompact(&ts_buf);

        var path_buf: [config.MAX_PATH]u8 = undefined;
        var path_len: usize = 0;
        var seq: usize = 0;
        var file: ?std.Io.File = null;

        while (seq < 10000) : (seq += 1) {
            const candidate = if (seq == 0)
                try std.fmt.bufPrint(&path_buf, "{s}/{s}.logk", .{ dir, ts_compact })
            else
                try std.fmt.bufPrint(&path_buf, "{s}/{s}_{d}.logk", .{ dir, ts_compact, seq });

            if (std.Io.Dir.cwd().createFile(io, candidate, .{ .exclusive = true, .read = true })) |f| {
                file = f;
                path_len = candidate.len;
                break;
            } else |err| switch (err) {
                error.PathAlreadyExists => continue,
                else => return err,
            }
        }

        const f = file orelse return error.SessionCollisionExhausted;

        var seed_bytes: [8]u8 = undefined;
        io.random(&seed_bytes);
        const seed = std.mem.readInt(u64, &seed_bytes, .little);

        const hdr = codec.HeaderV4{
            .flags = codec.FLAG_WHITENED,
            .base_date = ymd,
            .seed = seed,
            .entry_count = 0,
        };

        var raw_hdr: [codec.HEADER_SIZE]u8 = undefined;
        hdr.encode(&raw_hdr);
        try f.writePositionalAll(io, &raw_hdr, 0);

        var writer = SessionWriter{
            .io = io,
            .file = f,
            .offset = codec.HEADER_SIZE,
            .path_len = path_len,
            .header = hdr,
            .current_date = ymd,
            .rng = codec.Xorshift64.init(seed),
        };
        @memcpy(writer.path_buf[0..path_len], path_buf[0..path_len]);
        return writer;
    }

    pub fn getPath(self: *const SessionWriter) []const u8 {
        return self.path_buf[0..self.path_len];
    }

    fn writeWhitened(self: *SessionWriter, bytes: []u8) !void {
        if ((self.header.flags & codec.FLAG_WHITENED) != 0) {
            self.rng.apply(bytes);
        }
        try self.file.writePositionalAll(self.io, bytes, self.offset);
        self.offset += bytes.len;
    }

    pub fn appendStructured(self: *SessionWriter, dt: time.DateTime, tag: []const u8, tag_desc: []const u8, raw_text: []const u8) !void {
        const text = if (raw_text.len > config.MAX_LINE - 1) raw_text[0 .. config.MAX_LINE - 1] else raw_text;
        if (text.len == 0) return;

        const ymd = dt.yyyymmdd();
        if (ymd != self.current_date) {
            var sync_rec: [5]u8 = undefined;
            sync_rec[0] = codec.OP_DATE_SYNC;
            std.mem.writeInt(u32, sync_rec[1..5], ymd, .little);
            try self.writeWhitened(&sync_rec);
            self.current_date = ymd;
        }

        var rec: [4608]u8 = undefined;
        rec[0] = codec.OP_ENTRY;
        const hms: u24 = dt.hhmmss();
        std.mem.writeInt(u24, rec[1..4], hms, .little);

        var pos: usize = 4;
        pos += try codec.writePackedField(rec[pos..], tag);
        pos += try codec.writePackedField(rec[pos..], tag_desc);
        pos += try codec.writePackedField(rec[pos..], text);

        try self.writeWhitened(rec[0..pos]);
        self.header.entry_count += 1;
        try self.flushHeader();
    }

    pub fn flushHeader(self: *SessionWriter) !void {
        var raw_hdr: [codec.HEADER_SIZE]u8 = undefined;
        self.header.encode(&raw_hdr);
        try self.file.writePositionalAll(self.io, &raw_hdr, 0);
    }

    pub fn close(self: *SessionWriter) void {
        self.flushHeader() catch {};
        self.file.close(self.io);
    }
};
