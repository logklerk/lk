const std = @import("std");

pub const MAX_PATH = 256;
pub const MAX_LINE = 2048;
pub const DEFAULT_TZ_OFFSET: i64 = 7 * 3600; // Asia/Jakarta (UTC+7)

pub const Config = struct {
    log_dir: [MAX_PATH]u8 = undefined,
    log_dir_len: usize = 0,
    tz_offset: i64 = DEFAULT_TZ_OFFSET,
    prompt_symbol: [32]u8 = undefined,
    prompt_symbol_len: usize = 0,
    alias_count: usize = 0,
    alias_names: [64][32]u8 = undefined,
    alias_name_lens: [64]usize = [_]usize{0} ** 64,
    alias_cmds: [64][128]u8 = undefined,
    alias_cmd_lens: [64]usize = [_]usize{0} ** 64,

    pub fn initDefault() Config {
        var cfg = Config{};
        cfg.setLogDir("/srv/logk");
        cfg.setPrompt("lk> ");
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

    pub fn setPrompt(self: *Config, sym: []const u8) void {
        const n = @min(sym.len, 31);
        @memcpy(self.prompt_symbol[0..n], sym[0..n]);
        self.prompt_symbol_len = n;
    }

    pub fn getPrompt(self: *const Config) []const u8 {
        return self.prompt_symbol[0..self.prompt_symbol_len];
    }

    pub fn lookupAlias(self: *const Config, name: []const u8) ?[]const u8 {
        var i: usize = 0;
        while (i < self.alias_count) : (i += 1) {
            if (std.mem.eql(u8, self.alias_names[i][0..self.alias_name_lens[i]], name)) {
                return self.alias_cmds[i][0..self.alias_cmd_lens[i]];
            }
        }
        return null;
    }

    pub fn loadFile(self: *Config, path: []const u8) void {
        const file = std.fs.cwd().openFile(path, .{}) catch return;
        defer file.close();

        var buf: [16384]u8 = undefined;
        const n = file.readAll(&buf) catch return;
        const content = buf[0..n];

        var lines = std.mem.splitScalar(u8, content, '
');
        while (lines.next()) |raw_line| {
            const line = std.mem.trim(u8, raw_line, " 	");
            if (line.len == 0 or line[0] == '#') continue;

            if (std.mem.startsWith(u8, line, "alias ")) {
                const rest = std.mem.trimLeft(u8, line[6..], " 	");
                if (std.mem.indexOfScalar(u8, rest, '=')) |eq| {
                    const k = std.mem.trim(u8, rest[0..eq], " 	");
                    var v = std.mem.trim(u8, rest[eq + 1 ..], " 	");
                    if (v.len >= 2 and ((v[0] == '"' and v[v.len - 1] == '"') or (v[0] == ''' and v[v.len - 1] == '''))) {
                        v = v[1 .. v.len - 1];
                    }
                    if (k.len > 0 and k.len < 32 and v.len > 0 and v.len < 128 and self.alias_count < 64) {
                        const idx = self.alias_count;
                        @memcpy(self.alias_names[idx][0..k.len], k);
                        self.alias_name_lens[idx] = k.len;
                        @memcpy(self.alias_cmds[idx][0..v.len], v);
                        self.alias_cmd_lens[idx] = v.len;
                        self.alias_count += 1;
                    }
                }
                continue;
            }

            if (std.mem.indexOfScalar(u8, line, '=')) |eq| {
                const key = std.mem.trim(u8, line[0..eq], " 	");
                var val = std.mem.trim(u8, line[eq + 1 ..], " 	");
                if (val.len >= 2 and ((val[0] == '"' and val[val.len - 1] == '"') or (val[0] == ''' and val[val.len - 1] == '''))) {
                    val = val[1 .. val.len - 1];
                }

                if (std.mem.eql(u8, key, "LOG_DIR")) {
                    if (val.len > 0) self.setLogDir(val);
                } else if (std.mem.eql(u8, key, "TZ_OFFSET")) {
                    self.tz_offset = std.fmt.parseInt(i64, val, 10) catch self.tz_offset;
                } else if (std.mem.eql(u8, key, "PROMPT_SYMBOL")) {
                    if (val.len > 0) self.setPrompt(val);
                }
            }
        }
    }

    pub fn loadDefaultPaths(self: *Config) void {
        self.loadFile("/etc/lk/lk.conf");
        if (std.posix.getenv("HOME")) |home| {
            var path_buf: [MAX_PATH]u8 = undefined;
            const p1 = std.fmt.bufPrint(&path_buf, "{s}/.config/lk/lk.conf", .{home}) catch return;
            self.loadFile(p1);
            const p2 = std.fmt.bufPrint(&path_buf, "{s}/.lk.conf", .{home}) catch return;
            self.loadFile(p2);
        }
    }
};
