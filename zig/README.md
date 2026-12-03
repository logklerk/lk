# LogKlerk (`lk-zig-v0.0.1`)

Zero-dependency Zig implementation of **LogKlerk (`lk`)** featuring the **`logk-v4`** binary log format, interactive terminal shell, and built-in `lkc` / `lks` query engines.

## `logk-v4` Binary Specification

1. **32-Byte Header (`LOGKLERK\x04`)**
   - `0..8`: Magic `"LOGKLERK"`
   - `8`: Version `0x04`
   - `9`: Flags (`0x01` = Xorshift64 stream whitening enabled)
   - `10..12`: Header size (`32`, `u16 LE`)
   - `12..16`: Initial `YYYYMMDD` (`u32 LE`)
   - `16..24`: Per-session random Xorshift64 seed (`u64 LE`)
   - `24..28`: Entry count (`u32 LE`)
   - `28..32`: Reserved (`0`)
2. **Whitened Record Stream**
   - `0xFF [rule_id: u8] [parent_id: u8] [suffix_len: uvarint] [6-bit packed suffix]`: Inline chained prefix-dictionary definition (IDs `1..253`).
   - `0xFE [yyyymmdd: u32 LE]`: Date-sync frame emitted on midnight rollover.
   - `0x00..0xFD [hhmmss: u24 LE] [rem_len: uvarint] [6-bit packed remainder]`: Activity record referencing prefix `rule_id` (`0` = root).

## Build & Test (NixOS / Linux)

```sh
nix-shell -p zig --run "zig build test"
nix-shell -p zig --run "zig build -Doptimize=ReleaseSmall"
```

Binary output: `zig-out/bin/lk` (with PIE, full RELRO, `BIND_NOW`, and stripped symbols).
