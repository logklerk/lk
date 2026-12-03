const std = @import("std");

pub const DateTime = struct {
    year: i32,
    month: u8,
    day: u8,
    hour: u8,
    minute: u8,
    second: u8,

    /// Compact packed YYYYMMDD uint32 (e.g., 20261203)
    pub fn yyyymmdd(self: DateTime) u32 {
        const y: u32 = @intCast(@max(0, self.year));
        return y * 10000 + @as(u32, self.month) * 100 + @as(u32, self.day);
    }

    /// Compact 24-bit HHMMSS (e.g., 162509)
    pub fn hhmmss(self: DateTime) u24 {
        return @as(u24, self.hour) * 10000 + @as(u24, self.minute) * 100 + @as(u24, self.second);
    }

    pub fn fromParts(ymd: u32, hms: u24) DateTime {
        return .{
            .year = @intCast(ymd / 10000),
            .month = @intCast((ymd / 100) % 100),
            .day = @intCast(ymd % 100),
            .hour = @intCast(hms / 10000),
            .minute = @intCast((hms / 100) % 100),
            .second = @intCast(hms % 100),
        };
    }

    pub fn formatIso(self: DateTime, buf: *[19]u8) []const u8 {
        return std.fmt.bufPrint(buf, "{d:0>4}-{d:0>2}-{d:0>2} {d:0>2}:{d:0>2}:{d:0>2}", .{
            @as(u32, @intCast(@max(0, self.year))),
            self.month,
            self.day,
            self.hour,
            self.minute,
            self.second,
        }) catch buf[0..19];
    }

    pub fn formatCompact(self: DateTime, buf: *[14]u8) []const u8 {
        return std.fmt.bufPrint(buf, "{d:0>4}{d:0>2}{d:0>2}{d:0>2}{d:0>2}{d:0>2}", .{
            @as(u32, @intCast(@max(0, self.year))),
            self.month,
            self.day,
            self.hour,
            self.minute,
            self.second,
        }) catch buf[0..14];
    }
};

/// Howard Hinnant civil_from_days algorithm (no libc tzdata dependency)
pub fn fromUnixSeconds(unix_sec: i64, tz_offset: i64) DateTime {
    const adjusted = unix_sec + tz_offset;
    const days = @divFloor(adjusted, 86400);
    const rem: u32 = @intCast(@mod(adjusted, 86400));

    const hour: u8 = @intCast(rem / 3600);
    const minute: u8 = @intCast((rem % 3600) / 60);
    const second: u8 = @intCast(rem % 60);

    const z = days + 719468;
    const era = @divFloor(if (z >= 0) z else z - 146096, 146097);
    const doe: u64 = @intCast(z - era * 146097);
    const yoe: u64 = (doe - doe / 1460 + doe / 36524 - doe / 146096) / 365;
    const y: i64 = @as(i64, @intCast(yoe)) + era * 400;
    const doy: u64 = doe - (365 * yoe + yoe / 4 - yoe / 100);
    const mp: u64 = (5 * doy + 2) / 153;
    const d: u8 = @intCast(doy - (153 * mp + 2) / 5 + 1);
    const m: u8 = @intCast(if (mp < 10) mp + 3 else mp - 9);
    const year: i32 = @intCast(y + @as(i64, if (m <= 2) 1 else 0));

    return .{
        .year = year,
        .month = m,
        .day = d,
        .hour = hour,
        .minute = minute,
        .second = second,
    };
}

pub fn now(tz_offset: i64) DateTime {
    const ts = std.time.timestamp();
    return fromUnixSeconds(ts, tz_offset);
}
