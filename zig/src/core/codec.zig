const std = @import("std");

/// logk-v4 binary specification:
/// - 32-byte header:
///   [0..8]   Magic: "LOGKLERK"
///   [8]      Version: 0x04
///   [9]      Flags: bit 0 = byte-exact Xorshift64 stream whitening enabled
///   [10..12] Header size: 32 (u16 LE)
///   [12..16] Initial base date: YYYYMMDD (u32 LE)
///   [16..24] Xorshift64 whitening seed (u64 LE)
///   [24..28] Entry count (u32 LE)
///   [28..32] Reserved (0)
///
/// - Record stream (whitened byte-by-byte via Xorshift64 keystream):
///   * 0xFE : Date-sync frame: [0xFE] [yyyymmdd: u32 LE]
///   * 0x01 : Structured entry frame:
///            [0x01] [hhmmss: u24 LE]
///            [tag_len: uvarint] [6-bit packed tag]
///            [desc_len: uvarint] [6-bit packed desc]
///            [act_len: uvarint] [6-bit packed activity]

pub const MAGIC = "LOGKLERK";
pub const VERSION_V4: u8 = 0x04;
pub const HEADER_SIZE: usize = 32;

pub const FLAG_WHITENED: u8 = 0x01;
pub const OP_ENTRY: u8 = 0x01;
pub const OP_DATE_SYNC: u8 = 0xFE;

const CHARSET_6BIT: [62]u8 = .{
    'a', 'b', 'c', 'd', 'e', 'f', 'g', 'h', 'i', 'j', 'k', 'l', 'm',
    'n', 'o', 'p', 'q', 'r', 's', 't', 'u', 'v', 'w', 'x', 'y', 'z',
    '0', '1', '2', '3', '4', '5', '6', '7', '8', '9', ' ',
    'A', 'B', 'C', 'D', 'E', 'F', 'H', 'I', 'L', 'M', 'N', 'O', 'P',
    'R', 'S', 'T', 'U',
    '.', ',', '-', '_', '/', ':', '\'', '(',
};

const REV_TABLE: [256]u8 = blk: {
    var tbl: [256]u8 = @splat(62);
    for (CHARSET_6BIT, 0..) |ch, idx| {
        tbl[ch] = @intCast(idx);
    }
    break :blk tbl;
};

/// Byte-exact Xorshift64 keystream generator (chunk-size invariant)
pub const Xorshift64 = struct {
    state: u64,
    buf: u64 = 0,
    avail: u4 = 0,

    pub fn init(seed: u64) Xorshift64 {
        return .{ .state = if (seed == 0) 0x9E3779B97F4A7C15 else seed };
    }

    pub fn nextByte(self: *Xorshift64) u8 {
        if (self.avail == 0) {
            var x = self.state;
            x ^= x << 13;
            x ^= x >> 7;
            x ^= x << 17;
            self.state = x;
            self.buf = x;
            self.avail = 8;
        }
        const b: u8 = @truncate(self.buf);
        self.buf >>= 8;
        self.avail -= 1;
        return b;
    }

    pub fn apply(self: *Xorshift64, data: []u8) void {
        for (data) |*b| {
            b.* ^= self.nextByte();
        }
    }
};

pub const HeaderV4 = struct {
    flags: u8,
    base_date: u32,
    seed: u64,
    entry_count: u32,

    pub fn encode(self: HeaderV4, out: *[HEADER_SIZE]u8) void {
        @memset(out, 0);
        @memcpy(out[0..8], MAGIC);
        out[8] = VERSION_V4;
        out[9] = self.flags;
        std.mem.writeInt(u16, out[10..12], HEADER_SIZE, .little);
        std.mem.writeInt(u32, out[12..16], self.base_date, .little);
        std.mem.writeInt(u64, out[16..24], self.seed, .little);
        std.mem.writeInt(u32, out[24..28], self.entry_count, .little);
    }

    pub fn decode(raw: []const u8) !HeaderV4 {
        if (raw.len < HEADER_SIZE) return error.TruncatedHeader;
        if (!std.mem.eql(u8, raw[0..8], MAGIC)) return error.InvalidMagic;
        if (raw[8] != VERSION_V4) return error.UnsupportedVersion;
        return .{
            .flags = raw[9],
            .base_date = std.mem.readInt(u32, raw[12..16], .little),
            .seed = std.mem.readInt(u64, raw[16..24], .little),
            .entry_count = std.mem.readInt(u32, raw[24..28], .little),
        };
    }
};

pub fn writeVarint(buf: []u8, value: usize) !usize {
    var v = value;
    var idx: usize = 0;
    while (true) {
        if (idx >= buf.len) return error.BufferTooSmall;
        const byte: u8 = @truncate(v & 0x7F);
        v >>= 7;
        if (v == 0) {
            buf[idx] = byte;
            return idx + 1;
        } else {
            buf[idx] = byte | 0x80;
            idx += 1;
        }
    }
}

pub fn readVarint(buf: []const u8, pos: *usize) !usize {
    var result: usize = 0;
    var shift: u6 = 0;
    while (pos.* < buf.len) {
        const b = buf[pos.*];
        pos.* += 1;
        result |= @as(usize, b & 0x7F) << shift;
        if ((b & 0x80) == 0) return result;
        if (shift >= 28) return error.VarintOverflow;
        shift += 7;
    }
    return error.UnexpectedEof;
}

pub fn pack6Bit(input: []const u8, out: []u8) !usize {
    var bit_acc: u32 = 0;
    var bit_count: u5 = 0;
    var out_idx: usize = 0;

    for (input) |ch| {
        const code = REV_TABLE[ch];
        bit_acc |= @as(u32, code) << bit_count;
        bit_count += 6;
        while (bit_count >= 8) {
            if (out_idx >= out.len) return error.BufferTooSmall;
            out[out_idx] = @truncate(bit_acc);
            out_idx += 1;
            bit_acc >>= 8;
            bit_count -= 8;
        }
        if (code == 62) {
            bit_acc |= @as(u32, ch) << bit_count;
            bit_count += 8;
            while (bit_count >= 8) {
                if (out_idx >= out.len) return error.BufferTooSmall;
                out[out_idx] = @truncate(bit_acc);
                out_idx += 1;
                bit_acc >>= 8;
                bit_count -= 8;
            }
        }
    }

    if (bit_count > 0) {
        const pad_mask: u32 = (@as(u32, 0xFF) << bit_count) & 0xFF;
        if (out_idx >= out.len) return error.BufferTooSmall;
        out[out_idx] = @truncate(bit_acc | pad_mask);
        out_idx += 1;
    }

    return out_idx;
}

pub fn unpack6Bit(buf: []const u8, pos: *usize, char_count: usize, out: []u8) !usize {
    var bit_acc: u32 = 0;
    var bit_count: u5 = 0;
    var written: usize = 0;

    while (written < char_count) {
        while (bit_count < 6) {
            if (pos.* >= buf.len) return error.UnexpectedEof;
            bit_acc |= @as(u32, buf[pos.*]) << bit_count;
            pos.* += 1;
            bit_count += 8;
        }
        const code: u8 = @truncate(bit_acc & 0x3F);
        bit_acc >>= 6;
        bit_count -= 6;

        if (code == 63) break;
        if (written >= out.len) return error.BufferTooSmall;

        if (code == 62) {
            while (bit_count < 8) {
                if (pos.* >= buf.len) return error.UnexpectedEof;
                bit_acc |= @as(u32, buf[pos.*]) << bit_count;
                pos.* += 1;
                bit_count += 8;
            }
            out[written] = @truncate(bit_acc & 0xFF);
            bit_acc >>= 8;
            bit_count -= 8;
        } else {
            out[written] = CHARSET_6BIT[code];
        }
        written += 1;
    }

    return written;
}

pub fn writePackedField(buf: []u8, text: []const u8) !usize {
    var pos: usize = 0;
    pos += try writeVarint(buf[pos..], text.len);
    pos += try pack6Bit(text, buf[pos..]);
    return pos;
}

pub fn readPackedField(buf: []const u8, pos: *usize, out: []u8) ![]const u8 {
    const char_len = try readVarint(buf, pos);
    const written = try unpack6Bit(buf, pos, char_len, out);
    return out[0..written];
}
