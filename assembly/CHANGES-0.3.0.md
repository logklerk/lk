# lk-asm 0.3.0

Everything below is covered by `tools/run_tests.sh` (build, then differential tests against Python oracles).

## New commands (REPL and `lk <command>`; each is a module visible in `lkloader list`)

| command | what it does |
|---|---|
| `lkc <file>` | read one specific file (`.logk .bin .csv .md .lkcrypt`), e.g. `lkc /srv/logk/test/20261203221349.logk` |
| `lkconvert <from> <to> <file\|dir>... [-d DIR] [-f]` | `from`: logk csv md lkcrypt all; `to`: csv md tsv logk lkcrypt. One output per input, same base name, new extension, in `-d DIR` (created) or next to the input. Never overwrites without `-f`. |
| `lkmerge <file\|dir>... [-d OUT.logk]` | merge explicit files / folders into ONE LOGK v4 file (sorted by time). |
| `lkmerge -h \| -t \| -m \| -y \| -a [logk\|csv\|md\|all\|lkcrypt]` | merge by the **date column of the rows**: current hour -> `YYYYMMDDhh.logk`, today -> `YYYYMMDD.logk`, month -> `YYYYMM.logk`, year -> `YYYY.logk`, everything -> `<LK_MERGE_NAME>.logk` (default `merged.logk`). |
| `lke conf` / `lke taxonomy` | edit `lk.conf` / `taxonomy.conf` in `$VISUAL`/`$EDITOR` (fallback `vi`), then reload. `taxonomy` only if `taxonomy.conf` exists. |
| `lkcrypt enc\|dec\|stream\|selftest` | the `.lkcrypt` container (below). |

`lkmerge` options: `-d` target, `-f` replace an existing target that is not an input, `-n` keep duplicate rows, `-r` delete the merged inputs afterwards (explicit inputs and `-a` only), `-k KEYFILE` / `--pass-fd N` for encrypted inputs.

### lkmerge details worth knowing
* Output is written to `target.tmp`, fsync'ed and renamed: a failed merge changes nothing.
* The target may be one of the inputs (`lkmerge -t` after a daily-style day re-merges safely). Duplicate rows are collapsed only when the identical row (same second, tag, context, activity) comes from **different** files, so re-running a merge never grows the file; identical rows inside one file are kept. `-n` disables this.
* A target that a running session is writing (flock, or this very session's file) is refused.
* Row times are written as civil time with tz 0 so `lkc` shows exactly the original timestamps. Rows before 2020-01-01, tags/contexts over 1024 bytes and activities over 4096 bytes cannot be encoded in v4 and are counted as "skipped" (and then `-r` refuses to delete anything).
* Limit: 1,048,576 rows / 64 MiB of text per merge (the lkc arenas). Beyond that nothing is written; merge by `-h/-t/-m` instead.
* Encrypted `.lkcrypt` inputs from a directory scan are only read with the type word `lkcrypt` (so merged output never silently becomes plaintext); named files are always accepted.

## LK_CREATION_STYLE (lk.conf `[settings]`)
`session` (default, one file per run) | `hourly` `YYYYMMDDhh` | `daily` `YYYYMMDD` | `monthly` `YYYYMM` | `yearly` `YYYY` | `unified` -> `unified.logk`. Extension follows `LK_DEFAULT_EXTENSION`.
* csv / md / v2 files are appended to (header only when the file is new).
* A LOGK v4 file is appended to only when it was closed cleanly (CLEAN flag), has the same SD revision, is not an archive, is not locked by another live session, and decodes without damage. Otherwise lk uses `NAME_1.logk`, `NAME_2.logk`... (so a SIGKILLed session never gets data appended behind a possibly torn frame, and two live terminals never interleave frames). The appended session starts with a SYNC frame and an empty dictionary.

`LK_MERGE_NAME="merged"`: file stem for `lkmerge -a` (letters, digits `_ - .`, max 64; anything else falls back to `merged`).

## .lkcrypt
Same outer design as `lkcrypt-v5-2.rs`, in assembly (`core/crypto.asm`, `core/lkcrypt_core.asm`):

    salt16 | nonce12 | masked meta20 | ChaCha20 ciphertext | Poly1305 tag16          (AAD = first 48 bytes)
    meta   = "LKCRYPT\x06" | m_kib | t | p  (LE) XOR BLAKE2b_keyed(secret, "lkcrypt-v6-hdrmask"|salt|nonce, 20)
    master = Argon2id v1.3 (secret, salt, m, t, p)          defaults: passphrase 16 MiB t=3 p=1, keyfile 4 MiB t=1
    key    = BLAKE2b_keyed(master, "lkcrypt-v6-chacha20"|nonce, 32)
    body   = payload | 16..143 random jitter bytes | jitter length

There is no recognisable magic and no plaintext metadata. Differences from the Rust tool, on purpose: the version byte is 6 and the payload is the raw `.logk` bytes (a `.logk` is already compact, there is no LZMA stage), so `.lkcrypt` files of the two tools are not interchangeable.

Passphrase sources: terminal prompt with echo off (asked twice when encrypting), `-k KEYFILE` (bytes used as-is), `--pass-fd N`, or `LK_KEY` (like the Rust tool; note that environment variables are visible to the same user in /proc). A passphrase is never taken from the command line (the REPL logs command lines) and is wiped before the next prompt. `lkc`, `lks`, `lkmerge` and `lkconvert` read `.lkcrypt` files transparently.

`lkcrypt stream` writes endless frames (each encrypts the *same* 4 KiB plaintext, the worst case) for external tests: `lk lkcrypt stream -k KEY | dieharder -a -g 200`.

## Verification
* `tools/test_crypto.py`: 3,387 differential tests of the assembly BLAKE2b (all sizes around block edges, keyed/unkeyed), ChaCha20-Poly1305 (incl. tamper and all-0xFF carry cases) and Argon2id (p 1..8, several m/t, odd m rounding) against `hashlib` and `cryptography`.
* `lk lkcrypt selftest`: RFC 8439 2.8.2, RFC 7693 "abc", Argon2id vector, container round trip and wrong-passphrase check, on the machine itself.
* `tools/test_v03.py` (50 checks): independent Python decryptor reads the assembly container; tamper/wrong key refused; all convert/merge/period/dedupe/-r/live-file/lke behaviours; csv, md, tsv, logk round trips.
* `tools/test_style.py` (49 checks): all five periods x logk v4 / v2 / csv / md, append after a clean exit, SIGKILL, concurrent writers.
* `tools/test_entropy.py` on 256 MiB of `lkcrypt stream` output: ent-style entropy 7.999999 bits/byte, chi-square p = 0.53, mean 127.5000, pi error 0.015 %, serial correlation -0.00009, 256 per-MiB chi-square p-values uniform (KS p = 0.90), monobit, runs, bit positions, byte-pair chi-square (65,535 df), no repeated block.
* **dieharder was not run**: it is not installed in the build environment and there is no network. Run the command above on your machine.

## Other changes
* `lkc -md` now starts a new date heading when the day changes (it used to put every row under the first day; this broke multi-day md export).
* The legacy test scripts no longer hard-code `/home/claude/...`.
* `tools/build.sh` also builds `build/t_crypto`.
