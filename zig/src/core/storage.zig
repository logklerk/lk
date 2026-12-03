const std = @import("std");
const config = @import("config.zig");
const time = @import("time.zig");
const codec = @import("codec.zig");

pub const SessionWriter = struct {
    file: std.fs.File,
    path_buf: [config.MAX_PATH]u8 = undefined,
    path_len: usize = 0,
    header: codec.HeaderV4,
    current_date: u32,
    rng: codec.Xorshift64,
    dict: codec.PrefixDict = .{},
    last_prefix_cand: [64]u8 = undefined,
    last_prefix_len: usize = 0,

    pub fn openSession(cfg: *const config.Config) !SessionWriter {
        const dt = time.now(cfg.tz_offset);
        const ymd = dt.yyyymmdd();
        const dir = cfg.getLogDir();

        std.fs.cwd().makePath(dir) catch {};

        var path_buf: [config.MAX_PATH]u8 = undefined;
        var path_len: usize = 0;
        var seq: usize = 0;
        var file: ?std.fs.File = null;

        while (seq < 10000) : (seq += 1) {
            const candidate = if (seq == 0)
                try std.fmt.bufPrint(&path_buf, "{s}/{d:0>8}.logk", .{ dir, ymd })
            else
                try std.fmt.bufPrint(&path_buf, "{s}/{d:0>8}_{d}.logk", .{ dir, ymd, seq });

            if (std.fs.cwd().createFile(candidate, .{ .exclusive = true, .read = true })) |f| {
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
        std.crypto.random.bytes(&seed_bytes);
        const seed = std.mem.readInt(u64, &seed_bytes, .little);

        const hdr = codec.HeaderV4{
            .flags = codec.FLAG_WHITENED,
            .base_date = ymd,
            .seed = seed,
            .entry_count = 0,
        };

        var raw_hdr: [codec.HEADER_SIZE]u8 = undefined;
        hdr.encode(&raw_hdr);
        try f.writeAll(&raw_hdr);

        var writer = SessionWriter{
            .file = f,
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
        try self.file.writeAll(bytes);
    }

    /// Extract a reusable prefix token (e.g., "[tag] " or first word + space)
    fn extractPrefixCandidate(text: []const u8) []const u8 {
        if (text.len < 4) return "";
        if (text[0] == '[') {
            if (std.mem.indexOfScalar(u8, text, ']')) |close_idx| {
                const end = @min(text.len, close_idx + 2);
                if (end <= 64) return text[0..end];
            }
        }
        if (std.mem.indexOfScalar(u8, text, ' ')) |sp| {
            const end = sp + 1;
            if (end >= 3 and end <= 32 and end < text.len) {
                return text[0..end];
            }
        }
        return "";
    }

    fn maybeEmitDictRule(self: *SessionWriter, text: []const u8) !void {
        if (self.dict.next_id >= codec.MAX_DICT_RULES) return;
        const cand = extractPrefixCandidate(text);
        if (cand.len == 0) return;

        // Only promote a prefix once seen twice in a row (avoids one-off dictionary bloat)
        if (self.last_prefix_len == cand.len and std.mem.eql(u8, self.last_prefix_cand[0..self.last_prefix_len], cand)) {
            const existing = self.dict.findLongestMatch(cand);
            if (existing.matched_len < cand.len) {
                const new_id = self.dict.next_id;
                const parent_id = existing.id;
                const suffix = cand[existing.matched_len..];

                self.dict.insert(new_id, parent_id, suffix);

                var rec: [160]u8 = undefined;
                rec[0] = codec.OP_DICT_DEF;
                rec[1] = new_id;
                rec[2] = parent_id;
                var pos: usize = 3;
                pos += try codec.writeVarint(rec[pos..], suffix.len);
                pos += try codec.pack6Bit(suffix, rec[pos..]);
                try self.writeWhitened(rec[0..pos]);
            }
            self.last_prefix_len = 0;
        } else {
            @memcpy(self.last_prefix_cand[0..cand.len], cand);
            self.last_prefix_len = cand.len;
        }
    }

    pub fn appendEntry(self: *SessionWriter, dt: time.DateTime, raw_text: []const u8) !void {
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

        try self.maybeEmitDictRule(text);

        const match = self.dict.findLongestMatch(text);
        const remainder = text[match.matched_len..];

        var rec: [4096]u8 = undefined;
        rec[0] = match.id;
        const hms: u24 = dt.hhmmss();
        std.mem.writeInt(u24, rec[1..4], hms, .little);

        var pos: usize = 4;
        pos += try codec.writeVarint(rec[pos..], remainder.len);
        pos += try codec.pack6Bit(remainder, rec[pos..]);

        try self.writeWhitened(rec[0..pos]);
        self.header.entry_count += 1;
    }

    pub fn flushHeader(self: *SessionWriter) !void {
        var raw_hdr: [codec.HEADER_SIZE]u8 = undefined;
        self.header.encode(&raw_hdr);
        try self.file.pwriteAll(&raw_hdr, 0);
    }

    pub fn close(self: *SessionWriter) void {
        self.flushHeader() catch {};
        self.file.close();
    }
};
