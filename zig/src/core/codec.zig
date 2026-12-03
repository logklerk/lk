const std = @import("std");

/// logk-v4 binary specification:
/// - 32-byte header:
///   [0..8]   Magic: "LOGKLERK"
///   [8]      Version: 0x04
///   [9]      Flags: bit 0 = Xorshift64 stream whitening enabled
///   [10..12] Header size: 32 (u16 LE)
///   [12..16] Initial base date: YYYYMMDD (u32 LE)
///   [16..24] Xorshift64 whitening seed (u64 LE)
///   [24..28] Entry count (u32 LE, updated on close/flush)
///   [28..32] Reserved (0)
///
/// - Record stream (whitened byte-by-byte with Xorshift64 keystream if flag bit 0 set):
///   Record opcode / tag byte:
///   * 0xFF : Define prefix-dictionary rule
///            [0xFF] [rule_id: u8] [parent_id: u8] [suffix_len: uvarint] [packed_6bit_suffix]
///   * 0xFE : Date-sync frame (emitted when YYYYMMDD rolls over)
///            [0xFE] [yyyymmdd: u32 LE]
///   * 0x00..0xFD : Activity entry referencing prefix rule_id (0 = root/empty prefix)
///            [rule_id: u8] [hhmmss: u24 LE] [payload_char_len: uvarint] [packed_6bit_payload]
///
/// - 6-bit character table (codes 0..61 direct, code 62 = escape + raw u8, code 63 = padding/end):
///   0..25  -> 'a'..'z'
///   26..35 -> '0'..'9'
///   36     -> ' '
///   37..52 -> 'A','B','C','D','E','F','H','I','L','M','N','O','P','R','S','T'
///   53     -> 'U'
///   54..61 -> '.', ',', '-', '_', '/', ':', ''', '('
///   62     -> ESCAPE (followed by 6-bit high/low or raw byte) -> raw 8-bit escape: 6-bit code 62 followed by 8-bit raw char in bitstream

pub const MAGIC = "LOGKLERK";
pub const VERSION_V4: u8 = 0x04;
pub const VERSION_V2: u8 = 0x02;
pub const HEADER_SIZE: usize = 32;

pub const FLAG_WHITENED: u8 = 0x01;

pub const OP_DATE_SYNC: u8 = 0xFE;
pub const OP_DICT_DEF: u8 = 0xFF;
pub const MAX_DICT_RULES: usize = 254; // IDs 0..253 (0 = root empty)

const CHARSET_6BIT: [62]u8 = .{
    'a', 'b', 'c', 'd', 'e', 'f', 'g', 'h', 'i', 'j', 'k', 'l', 'm',
    'n', 'o', 'p', 'q', 'r', 's', 't', 'u', 'v', 'w', 'x', 'y', 'z',
    '0', '1', '2', '3', '4', '5', '6', '7', '8', '9', ' ',
    'A', 'B', 'C', 'D', 'E', 'F', 'H', 'I', 'L', 'M', 'N', 'O', 'P',
    'R', 'S', 'T', 'U',
    '.', ',', '-', '_', '/', ':', ''', '(',
};

const REV_TABLE: [256]u8 = blk: {
    var tbl = [_]u8{62} ** 256;
    for (CHARSET_6BIT, 0..) |ch, idx| {
        tbl[ch] = @intCast(idx);
    }
    break :blk tbl;
};

pub const Xorshift64 = struct {
    state: u64,

    pub fn init(seed: u64) Xorshift64 {
        return .{ .state = if (seed == 0) 0x9E3779B97F4A7C15 else seed };
    }

    pub fn nextU64(self: *Xorshift64) u64 {
        var x = self.state;
        x ^= x << 13;
        x ^= x >> 7;
        x ^= x << 17;
        self.state = x;
        return x;
    }

    pub fn apply(self: *Xorshift64, data: []u8) void {
        var i: usize = 0;
        while (i + 8 <= data.len) : (i += 8) {
            const ks = self.nextU64();
            const chunk = std.mem.readInt(u64, data[i..][0..8], .little);
            std.mem.writeInt(u64, data[i..][0..8], chunk ^ ks, .little);
        }
        if (i < data.len) {
            var ks = self.nextU64();
            while (i < data.len) : (i += 1) {
                data[i] ^= @truncate(ks);
                ks >>= 8;
            }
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

/// Bit-packs input bytes using the 6-bit charset with code 62 + raw 8-bit escape.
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
        // Pad remaining bits with 1s (code 63) so trailing bits are unambiguous
        const pad_mask: u32 = (@as(u32, 0xFF) << bit_count) & 0xFF;
        if (out_idx >= out.len) return error.BufferTooSmall;
        out[out_idx] = @truncate(bit_acc | pad_mask);
        out_idx += 1;
    }

    return out_idx;
}

/// Unpacks `char_count` characters from packed 6-bit stream, advancing `pos` past packed bytes.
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

/// Prefix dictionary for logk-v4 (IDs 1..253; ID 0 is root empty string)
pub const PrefixDict = struct {
    parent: [MAX_DICT_RULES]u8 = [_]u8{0} ** MAX_DICT_RULES,
    suffix_buf: [MAX_DICT_RULES][64]u8 = undefined,
    suffix_len: [MAX_DICT_RULES]u8 = [_]u8{0} ** MAX_DICT_RULES,
    freq: [MAX_DICT_RULES]u16 = [_]u16{0} ** MAX_DICT_RULES,
    next_id: u8 = 1,

    pub fn resolve(self: *const PrefixDict, rule_id: u8, out: []u8) !usize {
        if (rule_id == 0 or rule_id >= MAX_DICT_RULES) return 0;
        var chain: [32]u8 = undefined;
        var depth: usize = 0;
        var cur = rule_id;
        while (cur != 0 and cur < MAX_DICT_RULES and depth < chain.len) {
            chain[depth] = cur;
            depth += 1;
            cur = self.parent[cur];
        }
        var total: usize = 0;
        while (depth > 0) {
            depth -= 1;
            const id = chain[depth];
            const slen = self.suffix_len[id];
            if (total + slen > out.len) return error.BufferTooSmall;
            @memcpy(out[total .. total + slen], self.suffix_buf[id][0..slen]);
            total += slen;
        }
        return total;
    }

    pub fn insert(self: *PrefixDict, id: u8, parent_id: u8, suffix: []const u8) void {
        if (id == 0 or id >= MAX_DICT_RULES) return;
        const n: u8 = @intCast(@min(suffix.len, 64));
        self.parent[id] = if (parent_id < MAX_DICT_RULES) parent_id else 0;
        @memcpy(self.suffix_buf[id][0..n], suffix[0..n]);
        self.suffix_len[id] = n;
        if (id >= self.next_id and self.next_id < MAX_DICT_RULES) {
            self.next_id = id + 1;
        }
    }

    /// Finds the longest matching prefix rule in the dictionary.
    pub fn findLongestMatch(self: *const PrefixDict, text: []const u8) struct { id: u8, matched_len: usize } {
        var best_id: u8 = 0;
        var best_len: usize = 0;
        var resolved: [512]u8 = undefined;

        var id: u8 = 1;
        while (id < self.next_id) : (id += 1) {
            if (self.suffix_len[id] == 0) continue;
            const rlen = self.resolve(id, &resolved) catch continue;
            if (rlen > best_len and rlen <= text.len and std.mem.eql(u8, resolved[0..rlen], text[0..rlen])) {
                best_id = id;
                best_len = rlen;
            }
        }
        return .{ .id = best_id, .matched_len = best_len };
    }
};
