const std = @import("std");

pub const MAX_PATH = 256;
pub const MAX_LINE = 2048;
pub const DEFAULT_TZ_OFFSET: i64 = 7 * 3600; // Asia/Jakarta (UTC+7)

pub const Config = struct {
    log_dir: [MAX_PATH]u8 = undefined,
    log_dir_len: usize = 0,
    source_path: [MAX_PATH]u8 = undefined,
    source_path_len: usize = 0,
    tz_offset: i64 = DEFAULT_TZ_OFFSET,
    default_context: [64]u8 = undefined,
    default_context_len: usize = 0,
    tag_count: usize = 0,
    tag_keys: [128][32]u8 = undefined,
    tag_key_lens: [128]usize = @splat(0),
    tag_descs: [128][128]u8 = undefined,
    tag_desc_lens: [128]usize = @splat(0),

    pub fn initDefault() Config {
        var cfg = Config{};
        cfg.setLogDir("/srv/logk");
        cfg.setSourcePath("default");
        cfg.setDefaultContext("hyd");
        return cfg;
    }

    pub fn setLogDir(self: *Config, dir: []const u8) void {
        const n = @min(dir.len, MAX_PATH - 1);
        @memcpy(self.log_dir[0..n], dir[0..n]);
        self.log_dir[n] = 0;
        self.log_dir_len = n;
    }

    pub fn getLogDir(self: *const Config) []const u8 {
        return self.log_dir[0..self.log_dir_len];
    }

    pub fn setSourcePath(self: *Config, p: []const u8) void {
        const n = @min(p.len, MAX_PATH - 1);
        @memcpy(self.source_path[0..n], p[0..n]);
        self.source_path_len = n;
    }

    pub fn getSourcePath(self: *const Config) []const u8 {
        return self.source_path[0..self.source_path_len];
    }

    pub fn setDefaultContext(self: *Config, ctx: []const u8) void {
        const n = @min(ctx.len, 63);
        @memcpy(self.default_context[0..n], ctx[0..n]);
        self.default_context_len = n;
    }

    pub fn getDefaultContext(self: *const Config) []const u8 {
        return self.default_context[0..self.default_context_len];
    }

    pub fn lookupTag(self: *const Config, key: []const u8) ?[]const u8 {
        var i: usize = 0;
        while (i < self.tag_count) : (i += 1) {
            if (std.mem.eql(u8, self.tag_keys[i][0..self.tag_key_lens[i]], key)) {
                return self.tag_descs[i][0..self.tag_desc_lens[i]];
            }
        }
        return null;
    }

    fn addTag(self: *Config, k: []const u8, v: []const u8) void {
        if (k.len == 0 or k.len >= 32 or v.len == 0 or v.len >= 128) return;
        var i: usize = 0;
        while (i < self.tag_count) : (i += 1) {
            if (std.mem.eql(u8, self.tag_keys[i][0..self.tag_key_lens[i]], k)) {
                @memcpy(self.tag_descs[i][0..v.len], v);
                self.tag_desc_lens[i] = v.len;
                return;
            }
        }
        if (self.tag_count < 128) {
            const idx = self.tag_count;
            @memcpy(self.tag_keys[idx][0..k.len], k);
            self.tag_key_lens[idx] = k.len;
            @memcpy(self.tag_descs[idx][0..v.len], v);
            self.tag_desc_lens[idx] = v.len;
            self.tag_count += 1;
        }
    }

    pub fn loadFile(self: *Config, io: std.Io, path: []const u8) bool {
        const file = std.Io.Dir.cwd().openFile(io, path, .{}) catch return false;
        defer file.close(io);

        var buf: [32768]u8 = undefined;
        var reader = file.reader(io, &.{});
        const n = reader.interface.readSliceShort(&buf) catch return false;
        const content = buf[0..n];

        var lines = std.mem.splitScalar(u8, content, '\n');
        while (lines.next()) |raw_line| {
            const line = std.mem.trim(u8, raw_line, " \t\r");
            if (line.len == 0 or line[0] == '#') continue;

            var entry = line;
            if (std.mem.startsWith(u8, entry, "alias ")) {
                entry = std.mem.trimStart(u8, entry[6..], " \t");
            }

            if (std.mem.indexOfScalar(u8, entry, '=')) |eq| {
                const key = std.mem.trim(u8, entry[0..eq], " \t");
                var val = std.mem.trim(u8, entry[eq + 1 ..], " \t");
                if (val.len >= 2 and ((val[0] == '"' and val[val.len - 1] == '"') or (val[0] == '\'' and val[val.len - 1] == '\''))) {
                    val = val[1 .. val.len - 1];
                }

                if (std.mem.eql(u8, key, "LOG_DIR")) {
                    if (val.len > 0) self.setLogDir(val);
                } else if (std.mem.eql(u8, key, "TZ_OFFSET")) {
                    self.tz_offset = std.fmt.parseInt(i64, val, 10) catch self.tz_offset;
                } else if (std.mem.eql(u8, key, "DEFAULT_CONTEXT") or std.mem.eql(u8, key, "CONTEXT")) {
                    if (val.len > 0) self.setDefaultContext(val);
                } else {
                    self.addTag(key, val);
                }
            }
        }
        self.setSourcePath(path);
        return true;
    }

    pub fn loadDefaultPaths(self: *Config, io: std.Io, env_map: *const std.process.Environ.Map) void {
        _ = self.loadFile(io, "/etc/logklerk/lk.conf");
        if (env_map.get("HOME")) |home| {
            var path_buf: [MAX_PATH]u8 = undefined;
            if (std.fmt.bufPrint(&path_buf, "{s}/.config/logklerk/lk.conf", .{home})) |p1| {
                _ = self.loadFile(io, p1);
            } else |_| {}
            if (std.fmt.bufPrint(&path_buf, "{s}/.lk.conf", .{home})) |p2| {
                _ = self.loadFile(io, p2);
            } else |_| {}
        }
    }
};
