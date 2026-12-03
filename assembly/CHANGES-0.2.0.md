# lk-asm 0.2.0: LOGK v4 in assembly

Base: lk-asm 0.1.2. Spec: `LOGK-v4.md` revision 3. x86-64 Linux, GNU as, no libc.

**Decision recorded:** the spec (§0, §14) says the assembly build stays frozen on v3 and
must reject v4. You asked for the opposite, so this release implements v4 in assembly and
that spec sentence no longer applies to it.

## What works

| Area | State |
|---|---|
| Hash `h64`/`ptr48`, 6-bit alphabet, token grammar (SD-1/2/3, LIT, CA48) | done, matches the four §4 test vectors |
| Standard Dictionary rev 1 (`sd/rev1.tsv` → `config/sd_rev1.inc`) | done, see "SD rev 1" below |
| Session writer: header, REC, DEF, SYNC, running-status context, one `write()` per row | done |
| Header counters patched every 64 rows, `CLEAN` set on exit, shared `flock` held for the session | done |
| DST/tz change → `SYNC` frame (§15.4), clock stepping backwards → absolute `DT=11` | done |
| Reader: REC/DEF/SYNC/PAD, ARCHIVE flag, footer skipping, anti-bomb limits | done |
| `lk` tail, `lkc` (all output modes), `lks` read v4; v1, v2, CSV, MD unchanged; mixed folders work | done |
| `lk --version` prints SD revision and its H64 hash | done |

Enable the writer with `LK_LOGK_VERSION="4"` in `lk.conf` (only with extension `logk`).
The default stays `"2"` (legacy LOGKLERK), as §14 says writers default to the old format.

## Not implemented (and why)

* `lk compact`, archive **writing**, footer **writing**, `vault.logkx`, threaded `lks`, `lke`,
  `lk convert`: spec milestones 3b/4/5, which §13 assigns to the Rust build. The assembly
  *reads* archives (including footers) but never produces them.
* `lkc 20261203` skipping a file from its header alone (the mtime/`t_last` optimisation in §6.1).
  `lkc` decodes every file; results are identical, only slower on big folders.
* Clean-exit marking on SIGTERM/SIGINT: only a normal exit sets `CLEAN`. After a kill the file
  stays valid and fully readable; `CLEAN` is simply absent (tested with SIGKILL).

## Where the spec is silent: choices I made (please confirm)

1. **6-bit packing order:** LSB-first, last byte padded with 1-bits (same as the existing codec).
   The v4 alphabet is the §3.1 one. It is **different** from the 0.1.2 v2 table, so v2 and v4 codecs coexist.
2. **SD-3 bytes:** `1110xxxx` then two bytes big-endian (continues SD-2's order). rev 1 never emits SD-3.
3. **Context entry type:** an SD id's type comes from the table. A CA entry has no stored type, so a
   context slot requires the expansion to contain `0x1F` (split at the first one).
4. **SYNC** resets time, tz and current context, and keeps the file-wide DEF dictionary.
5. **Footer:** `footer_len` counts from `n_frames` through `"LGKI"` inclusive.
6. **Derived `bash` context (SD 1):** first word = after skipping bytes `0x09–0x0D,0x20`, up to the next one.
7. **Unresolvable pointers** render as `⟨sd:N⟩`, `⟨undef:xxxxxxxxxxxx⟩`, `⟨ambiguous:xxxxxxxxxxxx⟩`;
   in a context slot the tag becomes `?`. A reserved token byte, a type mismatch, truncation, or an
   exceeded limit stops decoding and flags corruption (rows before it are kept; `lkc` warns once).
8. **Writer collision check** compares the full 64-bit hash, not the bytes (a 48-bit pointer clash with a
   different full hash is detected; identical full hashes are treated as identical text).
9. **Writer policy:** payload interned only if its token form is ≥ 12 bytes and it already occurred in the
   session; limits: activity ≤ 4096 B, tag+context ≤ 1024 B, at most 1536 interned strings per session.

## Reader limits (anti-bomb, §7)

`MAX_EXPANSION` 4096, `MAX_DEPTH` 16, row text 16 KiB, at most 12,288 DEFs and 4 MiB of expansions per
file (beyond that: corruption flag, no crash). `lkc` and `lks` unchanged otherwise.

## SD rev 1: read this

`sd/rev1.tsv` has 776 rows (ids 0–3 contexts, 16–127 hot, 128–775 two-byte). It was **authored by me
from general knowledge of public shell commands, flags, paths and common English words**; it is not
derived from anyone's logs (privacy rule held) but it is **not** a trained 8–10k-entry table and the
"gain" ranking is by judgement, not measured on a corpus. The §13 milestone-2 gate ("at least X% smaller
on real shell history") is therefore **not measured**. Ids are append-only: improve it by adding rows and
raising `sd_rev`, never by renumbering. `tools/gen_sd.py` regenerates the include and the `--version` hash
(rev 1: `1fbe6679e9ea3db8`).

## Measured size (synthetic, repetition-heavy, 500 rows; not real history)

CSV 32,166 B · legacy v2 35,968 B · **v4 4,967 B (15.4% of CSV)**.

## Verification (all run from `tools/run_tests.sh`)

* Python reference implementation (`tools/logk4.py`, independent of the assembly) vs the assembly:
  encoder byte-exact on 497 inputs incl. 6-bit chunk boundaries; decoder on 2,556 generated/edge files
  (4 seeds); writer on 58 scenarios with an injected clock (tz change, backwards clock, 70,000 s gaps,
  4,000-row dictionary pressure, size limits); civil-date conversion on 3,010 timestamps × 5 zones
  (2020–2156, 2100 leap rule); 4,800 mutated/truncated/random files: **0 crashes, 0 mismatches**.
* End-to-end through the real binary: 300 random rows round-trip (UTF-8, quotes, repeats), `TZ=Asia/Jakarta`
  gives tz +420, SIGKILL leaves a readable non-CLEAN file and a free lock, legacy/CSV/MD unaffected,
  v2+v4+CSV in one folder, corrupt tail and unknown major version give one clear message.
* Not testable by construction: two different strings with the same `ptr48` (2⁻⁴⁸); the "ambiguous"
  rendering path is implemented but never exercised.

## Other things I noticed in 0.1.2 (left untouched)

* `session.asm`: `mov [ee_retry], 0` after an unconditional `jmp` in the v2 writer is dead code.
* `tail.asm`: the v2/CSV tail ring holds 16 rows but `LK_TAIL_LINES` is not clamped to 16 (the v4 tail clamps).
* Message strings are Indonesian; the new v4 warnings follow that.

## Files

New: `core/logk4.asm` (hash, codecs, SD, decoder), `core/logk4w.asm` (encoder, writer),
`config/sd_rev1.inc` (generated), `sd/rev1.tsv`, `tests/t_v4.asm`, `tests/t_w.asm`, `tools/*`.
Changed: `main.asm`, `config/{consts,defaults,settings_tab,ui}.inc`, `core/{state.inc,session,config,tail,repl}.asm`,
`modules/lkc.asm` (v4 dispatch + callback; `lks` picks it up through `decode_mapped_file`).
There was no Makefile in the upload; `tools/build.sh` assembles (`as` + `ld`).
Module header versions (`lkc`/`lks`/`lkloader` 0.1.0) were left as they are.
