# LogKlerk (LK)

> *"Just Open Terminal, LK, Type, Enter, Forget"*

**LogKlerk** is a lightning-fast, highly structured terminal journaling system. It acts as your chronological brain dump: every line you type is timestamped and filed automatically into a structured vault: ultra-compact `.logk` binary sessions in the main Assembly edition (with built-in merging, conversion, editing and encryption), or plain Markdown organized by year, month and day in the Rust and Shell editions. No database, no GUI, no lock-in.

## 📸 Screenshots & Examples
### Full Desktop Setup View
![LogKlerk Other Example](assets/other-example.jpg)

### Minimalistic Setup View
![LogKlerk Terminal Screenshot](assets/20261128T091701-ss.png)

### Example Comparison
| Minimalistic Setup View | Full Desktop Setup View |
| :---: | :---: |
| ![LogKlerk Terminal Screenshot](assets/20261128T091701-ss.png) | ![LogKlerk Other Example](assets/other-example.jpg) |

## Multiple Programming Languages
LogKlerk comes in three flavors:

| | **Assembly version** (main) | **Rust version** (alternative) | **Shell version** (legacy) |
|---|---|---|---|
| Status | `latest` · `v0.3.2` · LOGK v4 binary format · `.lkcrypt` encryption | `stable` · `v0.0.4` | `legacy` · `v0.0.6` |
| Form | Standalone x86-64 Linux binary, GNU `as`, no `libc`, pure syscalls | Single binary, `std` only, no crates; `cargo install logklerk` | POSIX `sh` functions, sourced into your shell |
| Best for | Ultra-small logs, zero dependencies, fast compact binary logging, merge/convert/edit/encrypt/analyze without extra tools | Cross-platform (Linux/macOS/BSD), plain Markdown vault, analytics | Minimal systems, strict POSIX shells, zero compilation |
| Jump to | [Assembly version](#️-assembly-version-main--v032) | [Rust version](#-rust-version-alternative--stable) | [Shell version](#-shell-version-legacy) |

---

## ✨ Key Features

- **Chronological logging**: everything is stamped with local time and filed automatically.
- **Hybrid interactive mode**: a mini shell + journal. Type a note and it is logged; type a real command (`ls`, `git status`, `cd ...`) and it runs *and* is logged.
- **Everything is a log**: every `lk` command (`lkc`, `lks`, `lkmerge`, `lksum`, ...) and every input typed in interactive mode is recorded with a timestamp.
- **Dynamic taxonomy**: create your own quick-logging tags (`gg`, `diary`, `todo`, `ideas`, ...) on the fly.
- **Compact binary or plain text**: one log file per session (or per hour/day/month/year, your choice) in Assembly, as compact `.logk` binary by default, with RFC 4180 CSV and Markdown as options; or plain Markdown (`YYYY/YYYY-MM/YYYY-MM-DD.md`) in Rust and Shell.
- **Search & analytics**: fast filtering across sessions with `lks` in Assembly, plus ranking, stats, charts, word frequency, lexical diversity and snapshots in Rust.
- **Merge, convert, edit, encrypt, analyze** *(Assembly)*: `lkmerge`, `lkconvert`, `lke`, `lkcrypt` and `lkstat` work on your logs without leaving the binary. `lke` edits **any** log file, identical rows are collapsed automatically, and `lkstat` gives you lifetime / yearly / monthly / daily analytics.
- **Concurrency safe**: simultaneous terminals don't corrupt your logs (`O_EXCL`, `O_NOFOLLOW`, `flock`, single-`write()` rows).

---

# ⚙️ Assembly Version (Main · v0.3.2)

The flagship **x86-64 Linux** implementation written in GNU Assembler (`as`, Intel syntax) with **no `libc`** and pure Linux system calls (`clock_gettime`, `open`, `read`, `write`, `mmap`, `getrandom`, `getdents64`, `rename`, `fsync`, `mkdir`, `ioctl`, `flock`, `fork`, `execve`, `wait4`, `pipe2`, `exit`, ...).

**v0.3.2** adds a new analytics module, a calmer terminal UI and a much faster v4 writer on top of v0.3.1. There are **no format changes**. What is new:

- **`lkstat`**: lifetime / yearly / monthly / daily analytics (words, manual vs auto, growth bars, top contexts and tags, busiest day, peak hour, persona). See [Analytics with `lkstat`](#analytics-with-lkstat).
- **Newest first by default**: `lkc` now lists newest first (`asc` for the old order) and `lks` searches newest first even without `newest` / `oldest`.
- **Prompt shows the time**: `lk [[com]] 20261205130709 >`. The `TIME:` part of the banner is gone (the banner keeps `| Source: ...`).
- **Separator line** between the history above and the line you are typing.
- **Faster `lkmerge` / `lkconvert ... logk` / `lke`**: about 10x faster writing, and de-duplication is now linear time (220,000 rows: 8.5 s to 0.9 s).

**v0.3.1** (previous release) is a fix-and-polish release on top of v0.3.0 (LOGK v4, Standard Dictionary rev 1, `SYNC` frames, anti-bomb reader, Readline-style line editor, `lkloader`, plus `lkc <file>`, `lkconvert`, `lkmerge`, `lke`, `lkcrypt` and `LK_CREATION_STYLE`). It brought:

- **`lke <file>`**: edit **any** log file, e.g. `lke /srv/logk/LOGK-v4.3/unified.logk`, not just `lk.conf` and `taxonomy.conf`. See [Editing with `lke`](#editing-with-lke).
- **Line editor repaints wrapped lines correctly**: input longer than the terminal width no longer multiplies itself.
- **Green context column** (was purple), and `lkc` / `lks` `-tsv` and `-md` output use the same four column colours as `-csv`.
- **Exact duplicates are dropped** by `lkmerge` and `lkconvert` (and before `lkcrypt` conversions): same second, tag, context and activity, inside one file or across files. `-n` keeps them.
- **`⟨undef:…⟩` rows fixed**: the v4 writer no longer carries dictionary state from one file into the next.

See `CHANGES-0.3.2.md` and `CHANGES-0.3.1.md` for the full release notes.

## Features

- **LOGK v4 binary format**: compact binary with a 776-entry built-in Standard Dictionary (`sd/rev1.tsv`), 6-bit packed text, content-addressed `DEF`/`CA48` interning, running-status context, `SYNC` frames for timezone/DST changes or backwards clock steps, and `CLEAN` shutdown markers. Enable writing with `LK_LOGK_VERSION="4"` in `lk.conf` (default remains `"2"` for legacy compatibility).
- **Hardened v4 reader & archive inspection**: `lk` tail, `lkc` (all output modes) and `lks` natively decode v4 files, including `ARCHIVE` flags and footers, with strict anti-bomb limits (`MAX_EXPANSION` 4096, `MAX_DEPTH` 16, 16 KiB row cap, 12,288 DEFs / 4 MiB expansion cap per file) and graceful handling of truncated/corrupt tails.
- **Flexible file creation**: `LK_CREATION_STYLE` decides whether a run creates its own file (`session`, default) or shares one file per hour, day, month, year or forever (`unified`). See [File creation styles](#file-creation-styles).
- **Read any single file**: `lkc /path/to/file.logk` (also `.csv`, `.md`, `.bin`, `.lkcrypt`).
- **Convert**: `lkconvert logk csv /srv/logk/20261203192734.logk -d /srv/export`. See [Converting with `lkconvert`](#converting-with-lkconvert).
- **Merge**: `lkmerge /srv/logk/merge/`, `lkmerge -t logk`, `lkmerge -a logk`. See [Merging with `lkmerge`](#merging-with-lkmerge).
- **Analytics**: `lkstat`, `lkstat 2026`, `lkstat 202611`, `lkstat 20261111`. See [Analytics with `lkstat`](#analytics-with-lkstat).
- **Edit any log or config in place**: `lke conf`, `lke taxonomy`, or `lke <file>` for `.logk`, `.csv`, `.md`, `.tsv`. See [Editing with `lke`](#editing-with-lke).
- **No duplicate rows**: rows identical down to the second (same tag, context and activity) are collapsed by `lkmerge`, `lkconvert` and `lke`.
- **Encrypted logs**: `.lkcrypt` files, readable transparently by `lkc`, `lks`, `lkmerge` and `lkconvert`. See [Encryption with `lkcrypt`](#encryption-with-lkcrypt).
- **Interactive line editor**: Bash/Readline-style editing and 64-entry session history in interactive mode, using raw `termios` via `ioctl` (no `libc`, no dependencies). Lines longer than the terminal width are repainted across rows. Active only when stdin and stdout are terminals; piped or scripted input keeps the plain reader. See [Line editor](#line-editor).
- **Three session formats**: `LK_DEFAULT_EXTENSION` is `logk` (default), `csv` or `md`. Any other value falls back to `logk`.
- **Old logs stay readable**: `lkc` / `lks` read `.logk` (v1, v2, v3 and v4), `.bin`, `.csv`, `.md` and `.lkcrypt` files side-by-side in `LK_DIR`, and can print any of them as CSV, TSV or Markdown (`-csv`, `-tsv`, `-md`).
- **Zero dependencies**: no `libc`, no runtime, fixed `.bss` buffers with explicit bounds checks, and no recursion or stack arrays.
- **Modular source & `lkloader` manager**: `lkloader` is the core module manager that lists, refreshes and toggles compiled-in modules (`lkc`, `lks`, `lkconvert`, `lkmerge`, `lke`, `lkcrypt`, `lkstat`) at runtime via `lk.conf`.
- **Distraction-free terminal**: configurable auto-clearing (`LK_AUTOCLEAR`), keeping the banner visible (`LK_KEEP_BANNER`), scrollback clearing (`LK_CLEAR_SCROLLBACK`), dimmed history (`LK_DIM_HISTORY`), and a built-in `clear` command.
- **`lkc` line numbers**: printed by default, controlled by `LK_LKC_LINENUM`.
- **`lks` search**: search every log file, or just one period, for rows that contain all of your filters (`lksn git add`, `lkso 2026 vi /opt`, `lksn "vi" ".md"`).
- **14-digit local timestamps**: `YYYYMMDDhhmmss` (no `T` delimiter, fits an `int64`/`uint64`). The time zone comes from `$TZ` or `/etc/localtime` (the TZif file is parsed natively, DST included) and falls back to UTC if no zone file is readable.
- **Startup banner**: ASCII art plus info lines (including SD revision and H64 hash in `lk --version`) when you open interactive mode on a terminal. Switch it with `LK_BANNER`.
- **Hybrid interactive mode**: the first word of a line is *optional* as a command. If it is a Linux command, a builtin, or an alias/function from `~/.bashrc` or `~/.profile`, the line runs **and** is logged; otherwise it is only logged as a plain note, with no "command not found" noise. This works in basic mode **and** in taxonomy (context) mode.
- **Own tag for shell commands**: commands are logged as `bash,"git","git add x"` (tag `bash`, context = command name).
- **Colored output** (on a TTY): orange date, yellow tags, **green** context, light-grey activity, in `-csv`, `-tsv` and `-md` alike. Respects `NO_COLOR`.
- **Race-free & concurrency safe**: `O_CREAT|O_EXCL` (mode `0600`) for new session files, symlinks rejected with `O_NOFOLLOW`, shared `flock` held per session, and every entry written with a single `write()`.
- **Configurable taxonomy**: up to 256 `[taxonomy]` entries, from `lk.conf` and/or an optional `taxonomy.conf`, editable from inside LogKlerk with `lkset` or `lke`.
- **Small start-up footprint**: compact ELF layout (`-z noseparate-code`, `-mx86-used-note=no`, `--build-id=none`) and hot `.bss` grouping.

## 🚀 Build & Installation

**1. Assemble and link**

From `lk/assembly` (using `tools/build.sh` or `Makefile`):

```bash
sh tools/build.sh
# or, if a Makefile is present:
make
```

Or manually:

```bash
sh scripts/genmods.sh src/modules > src/modules.inc
as --64 -mx86-used-note=no -g -I src src/main.asm -o lk.o
ld -z noexecstack -z relro -z now -z noseparate-code --build-id=none -o lk lk.o
```

The source layout:

```text
lk/assembly/
├── tools/
│   ├── build.sh            # assembles (`as`) and links (`ld`) the binary and the test harnesses
│   ├── gen_sd.py           # regenerates config/sd_rev1.inc & SD H64 hash from sd/rev1.tsv
│   ├── logk4.py            # Python reference implementation for LOGK v4
│   ├── run_tests.sh        # full verification suite (build + every test below)
│   ├── test_crypto.py      # BLAKE2b / ChaCha20-Poly1305 / Argon2id vs hashlib + cryptography
│   ├── test_v03.py         # lkcrypt, lkc <file>, lkconvert, lkmerge, lke
│   ├── test_style.py       # LK_CREATION_STYLE (every period x every format)
│   └── test_entropy.py     # ent-style entropy / chi-square / bit tests on lkcrypt stream output
├── sd/
│   └── rev1.tsv            # LOGK v4 Standard Dictionary rev 1 (776 entries)
├── scripts/
│   └── genmods.sh          # generates src/modules.inc from src/modules/*.asm
└── src/
    ├── main.asm            # include order only
    ├── modules.inc         # generated at build time
    ├── config/             # rarely edited
    │   ├── consts.inc      # syscalls, flags, buffer sizes, record/header layouts
    │   ├── defaults.inc    # default lk.conf, env/config names, setting keys
    │   ├── sd_rev1.inc     # generated Standard Dictionary rev 1 lookup tables
    │   ├── settings_tab.inc# lk.conf key -> variable map
    │   ├── theme.inc       # colour names, ANSI codes, default colours
    │   └── ui.inc          # banner, prompts, help text, messages
    ├── core/               # logic
    │   ├── util codec logk4 logk4w timefmt output session config tail exec lkset lineedit repl .asm
    │   ├── style.asm       # LK_CREATION_STYLE / LK_MERGE_NAME, safe re-opening of period files
    │   ├── lkio.asm        # shared plumbing: tokenizer, folder scan, sort, dedupe, v4 merge writer
    │   ├── crypto.asm      # BLAKE2b, ChaCha20-Poly1305, Argon2id, getrandom
    │   ├── lkcrypt_core.asm# .lkcrypt container, passphrase handling, stream mode
    │   ├── b2b_tab.inc kat.inc   # generated BLAKE2b tables / known-answer test vectors
    │   └── format.inc strings.inc state.inc macros.inc
    ├── assets/
    │   └── banner.txt      # startup banner, embedded at build time
    ├── CHANGES-0.3.1.md    # release notes of v0.3.1
    ├── CHANGES-0.3.2.md    # release notes of this version
    └── modules/
        ├── lkloader.asm    # module manager (core: cannot be disabled)
        ├── lkc.asm         # lkc log reader (all supported formats)
        ├── lks.asm         # lks log search (needs lkc.asm)
        ├── lkconvert.asm   # lkconvert (needs lkc.asm)
        ├── lkmerge.asm     # lkmerge   (needs lkc.asm)
        ├── lke.asm         # lke editor: config files and any log file
        ├── lkcrypt.asm     # lkcrypt command
        └── lkstat.asm      # lkstat analytics (needs lkc.asm)                                        (v0.3.2)
```

> `banner.txt` must exist, but it may be empty. Rebuild after editing it.

**2. Put the binary on your `PATH`**

```bash
install -m 755 lk ~/.local/bin/lk
```

**3. Runtime requirements**

`bash` at `/bin/bash` is used to resolve commands and aliases. If it is missing, LogKlerk falls back to `/bin/sh` (no alias support). `lke` needs an editor: it uses `$VISUAL`, then `$EDITOR`, then `vi`. Encryption needs a Linux kernel with `getrandom(2)` (any 3.17+; `/dev/urandom` is the fallback).

**4. Check your build**

```bash
lk --version             # should report v0.3.2
lk lkcrypt selftest      # RFC 8439 / RFC 7693 / Argon2id known-answer tests + container round trip
sh tools/run_tests.sh    # full suite (needs python3 with numpy, scipy and cryptography for the crypto/entropy tests)
```

## ⚙️ Configuration

Configuration is read from `~/.config/logklerk/lk.conf` (falling back to built-in defaults if missing or empty). Defaults:

```ini
[settings]
LK_DIR="$HOME/.local/share/logklerk/"
LK_NAME_FORMAT="YYYYMMDDhhmmss"
LK_DEFAULT_EXTENSION="logk"
LK_LOGK_VERSION="2"
LK_TAIL_LINES="3"
LKSET_TAIL_LINES="3"
LK_BANNER="true"
LK_SEARCH_LIMIT="100"
LK_AUTOCLEAR="false"
LK_KEEP_BANNER="false"
LK_CLEAR_SCROLLBACK="true"
LK_DIM_HISTORY="false"
LK_LKC_LINENUM="true"
LK_CREATION_STYLE="session"
LK_MERGE_NAME="merged"
[taxonomy]
gg="Googling"
gam="Google AI Mode"
claude="Claude"
soy="Search on Youtube"
diary="Diary"
com="Commentary"
[lkloader]
LK_LOADER_LKC="true"
LK_LOADER_LKS="true"
```

| Key | Meaning | Default |
| --- | --- | --- |
| `LK_DIR` | Log directory (`$HOME` or a leading `~` is expanded; a trailing `/` is added; created with `mkdir -p`, mode `0700`) | `$HOME/.local/share/logklerk/` |
| `LK_NAME_FORMAT` | Session file name pattern, computed once when the session file is created (see below). Used by `LK_CREATION_STYLE="session"` | `YYYYMMDDhhmmss` |
| `LK_CREATION_STYLE` | How log files are created: `session`, `hourly`, `daily`, `monthly`, `yearly` or `unified`. Anything else becomes `session`. See [File creation styles](#file-creation-styles) | `session` |
| `LK_MERGE_NAME` | File name (without extension) used by `lkmerge -a`. Letters, digits, `_`, `-`, `.` only, max 64 characters, must not start with `.`; anything else falls back to `merged`. Do not set it to `unified` while `LK_CREATION_STYLE="unified"` (that file is always live, so `lkmerge -a` would refuse it) | `merged` |
| `LK_DEFAULT_EXTENSION` | Session format: `logk` (binary), `csv` or `md`; anything else becomes `logk`. The old key `LK_DEFAULT_FORMAT` is still read | `logk` |
| `LK_LOGK_VERSION` | Binary format version used when `LK_DEFAULT_EXTENSION="logk"`: `"4"` for LOGK v4, `"2"` for legacy LOGK v2 | `2` |
| `LK_TAIL_LINES` | Lines shown after logging (0-16) | `3` |
| `LKSET_TAIL_LINES` | Taxonomy lines shown after `lkset` (0-32) | `3` |
| `LK_BANNER` | Show the startup banner in interactive mode (`"true"` / `"false"`; also `0`, `no`, `off` = off) | `true` |
| `LK_SEARCH_LIMIT` | Maximum rows `lks` prints (0-100000, `0` = no limit) | `100` |
| `LK_AUTOCLEAR` | Clear the screen automatically in interactive mode | `false` |
| `LK_KEEP_BANNER` | Keep the startup banner visible after `clear` / `LK_AUTOCLEAR` | `false` |
| `LK_CLEAR_SCROLLBACK` | Also clear terminal scrollback on `clear` | `true` |
| `LK_DIM_HISTORY` | Print older rows in faint/dimmed style | `false` |
| `LK_LKC_LINENUM` | Show line numbers in `lkc` output | `true` |
| `LK_COLOR_DATE` | Color of the date column | `orange` |
| `LK_COLOR_TAGS` | Color of the tags column | `yellow` |
| `LK_COLOR_CONTEXT` | Color of the context column (*v0.3.1: default changed from `purple` to `green`; a value you set yourself still wins*) | `green` |
| `LK_COLOR_ACTIVITY` | Color of the activity column | `grey` |
| `LK_LOADER_<MOD>` | Enable or disable a compiled-in module (`true` / `false`) | `true` |

**Colors:** `grey`, `red`, `green`, `yellow`, `blue`, `magenta`, `cyan`, `white`, `orange`, `purple`. The four column colours apply to `-csv`, `-tsv` and `-md` output of `lkc` and `lks` on a terminal.

**`LK_NAME_FORMAT` tokens:** `YYYY`, `MM`, `DD`, `hh` (or `HH`), `mm`, `ss`. Anything else is literal and `/` becomes `_`. The default `YYYYMMDDhhmmss` names a session by the moment it started, so every run of `lk` gets its own file. With `LK_CREATION_STYLE="session"`, a coarser pattern such as `YYYYMMDD` still creates one new file per run; the collision suffix (`_1`, `_2`, ...) keeps names unique.

**Time zone:** taken from `$TZ` (for example `TZ=Asia/Jakarta`) or `/etc/localtime`.

### File creation styles

`LK_CREATION_STYLE` controls **which file** a run writes to. Everything else (`LK_DEFAULT_EXTENSION`, `LK_LOGK_VERSION`) still decides the format.

| Style | File name | New file when |
| --- | --- | --- |
| `session` *(default)* | `LK_NAME_FORMAT`, e.g. `20261203192734.logk` | every run of `lk` |
| `hourly` | `YYYYMMDDhh.logk` | the hour changes |
| `daily` | `YYYYMMDD.logk` | the day changes |
| `monthly` | `YYYYMM.logk` | the month changes |
| `yearly` | `YYYY.logk` | the year changes |
| `unified` | `unified.logk` | never: one file forever |

How non-`session` styles behave (all of them re-use the file of the current period if it exists):

- **`csv`, `md` and v2 `logk`**: new rows are appended. The header is written only when the file is new. Several terminals can share the file safely (each row is one `write()`).
- **LOGK v4**: the file is appended to **only when it is safe**: it was closed cleanly (`CLEAN` flag), was written with the same Standard Dictionary revision, is not an archive, decodes without any damage, and **no other running session holds it**. Otherwise `lk` uses `YYYYMMDD_1.logk`, `YYYYMMDD_2.logk`, ... so a killed session never gets new data written behind a possibly torn frame, and two live terminals never interleave frames. Each appended session starts with a `SYNC` frame and its own, freshly emptied dictionary, so no state from the earlier session is needed.
- You can merge the `_N` leftovers later with `lkmerge`.
- To edit a period file (including `unified.logk`) use [`lke <file>`](#editing-with-lke): your own session releases it and re-opens it automatically.

### Taxonomy in a separate file (`taxonomy.conf`)

You can keep your taxonomy in its own file, `~/.config/logklerk/taxonomy.conf`, with `[taxonomy]` on the first line:

```ini
[taxonomy]
yt="YouTube"
read="Reading"
```

Both files are read together, so keys from `lk.conf` and `taxonomy.conf` are all available. If the same key is in both, the one in `lk.conf` wins, because `lkset` only edits `lk.conf`. The file is optional. Edit either file with `lke` (see below).

### Startup banner

In interactive mode on a terminal, LogKlerk prints `banner.txt` (embedded into the binary at build time) and info lines such as:

```text
| LogKlerk (LK) Assembly Binary (.logk) v0.3.2 |
| 'Just Open Terminal, Type, Enter, Forget' |
| Source: /home/you/.config/logklerk/lk.conf |
```

Run `lk --version` to check the version, active modules, and the embedded Standard Dictionary revision and H64 hash (`rev 1: 1fbe6679e9ea3db8`). Turn the startup banner off with `LK_BANNER="false"` in `[settings]`. It is never printed for one-shot (`lk <text>`) or piped use.

## 📖 Usage

```bash
lk --version                      # Version, active modules, and SD rev + H64 hash
lk                                # Interactive mode (exit, quit, or Ctrl-D to quit)
lk <key> <text...>                # Log with context from [taxonomy]
lk lkc [all|filter|<file>] [asc|desc] [-csv|-tsv|-md]   # Read logs (default: today, newest first)
lk lks [newest|oldest|desc|asc] [period] [filter...] [-csv|-tsv|-md]   # Search logs (default newest first; short: lk lksn / lk lkso)
lk lkstat [YYYY|YYYYMM|YYYYMMDD]  # Analytics of every log (no argument = lifetime)
lk lkconvert <from> <to> <file|dir>... [-d DIR] [-n]     # Convert logs between formats
lk lkmerge <file|dir>... [-d OUT.logk]                   # Merge files into one .logk
lk lkmerge -h|-t|-m|-y|-a [logk|csv|md|all]              # Merge by period
lk lke <conf|taxonomy|FILE>       # Edit lk.conf / taxonomy.conf / any log file
lk lkcrypt <enc|dec|stream|selftest> ...                 # .lkcrypt encryption
lk lkset taxonomy key="Value"     # Add or change a taxonomy entry in lk.conf
lk lkloader list|refresh|<mod>    # Manage compiled-in modules
lk <command...>                   # Run a Linux command and log it as "bash"
```

### Interactive Mode

The prompt shows the time it was drawn, `lk 20261205130709 >` (or `lk [[gg]] 20261205130709 >` inside a taxonomy mode), so you can see when you wrote a line without looking at the banner. A dim rule is drawn above it, separating the history above from the line you are typing now:

```text
20261205125057,lk,"commands","lkmerge -a"
[>] 20261205130709,lk,"commands","lkc"
-------------------------------------------
lk [[com]] 20261205130709 >
```

The rule is never wider than the terminal, and a bare Enter only draws a new prompt line (no extra rule).

| You type | What happens | Logged as |
| --- | --- | --- |
| Plain text (`buy milk tomorrow`) | Logged only, nothing runs | `none,"","buy milk tomorrow"` |
| A command or alias (`ls -la`, `hello`) | Runs in `bash` **and** is logged | `bash,"ls","ls -la"` |
| `cd ~/proj` | Built-in `cd`, changes the working directory | `bash,"cd","cd ~/proj"` |
| `clear` | Clears the screen (+ banner if `LK_KEEP_BANNER="true"`) | `lk,"commands","clear"` |
| `gg` (a taxonomy key alone) | Enters that context; the prompt becomes `lk [[gg]] 20261205130709 >` | `lk,"lktags","gg"` |
| `gg what is linux` | Logs one line under that key, without switching mode | `gg,"Googling","what is linux"` |
| Text or a command while in a taxonomy mode (`ls`, `vi`, `git status`, ...) | A real command runs **and** is logged under the active key; other text is only logged | `gg,"Googling","..."` |
| `lk` while in a taxonomy mode | Leaves the mode | `lk,"lktags","lk"` |
| `lkc ...`, `lks ...`, `lkconvert ...`, `lkmerge ...`, `lke ...`, `lkcrypt ...`, `lkstat ...`, `lkset taxonomy ...`, `lkloader ...` | Runs the built-in command | `lk,"commands","lkc ..."` |
| `exit` / `quit` / Ctrl-D | Leaves interactive mode | `lk,"commands","exit"` |

Reserved words that cannot be used as taxonomy keys: `lk`, `lkc`, `lks`, `lksn`, `lkso`, `lkset`, `lkloader`, `lkconvert`, `lkmerge`, `lke`, `lkcrypt`, `lkstat`, `clear`, `cd`, `exit`, `quit`.

> **Heads up:** in a taxonomy mode a line is run whenever its first word is a command. A note such as `cat videos are funny` would execute `cat`. Start the line with a word that is not a command, or leave the mode with `lk`.

> **Aliases** from `~/.bashrc` are loaded through `bash -i`, which is only used when stdin is a TTY. In piped (non-TTY) use, commands and `~/.profile` still work but `~/.bashrc` aliases do not. One-shot CLI mode (`lk ls -la`) passes the arguments straight to `sh` and does not expand aliases.

> **Passwords:** every line typed at the `lk` prompt is logged, including command arguments. `lkcrypt` therefore never accepts a passphrase as an argument; it asks on the terminal (echo off) or reads a key file.

### Line editor

In interactive mode on a terminal, the prompt supports Bash/Readline-style editing:

| Key | Action |
| --- | --- |
| `↑` / `↓` (`Ctrl+P` / `Ctrl+N`) | Previous / next command from session history |
| `←` / `→` (`Ctrl+B` / `Ctrl+F`) | Move cursor by one Unicode character |
| `Ctrl+←` / `Ctrl+→`, `Alt+B` / `Alt+F` | Jump backward / forward by one word |
| `Home` / `Ctrl+A` | Start of line |
| `End` / `Ctrl+E` | End of line |
| `Backspace` / `Delete` | Delete character before / at cursor |
| `Ctrl+U` | Delete from cursor to start (or clear the line) |
| `Ctrl+K` | Delete from cursor to end of line |
| `Ctrl+W` / `Alt+Backspace` | Delete previous word |
| `Ctrl+L` | Clear screen and redraw the header (banner if `LK_KEEP_BANNER`) |
| `Ctrl+C` | Cancel the current input |
| `Ctrl+D` | Exit when the line is empty (otherwise deletes at cursor) |

Notes:

- History holds the last 64 lines of the **current session**; blank lines and immediate repeats are not stored.
- Raw terminal mode is active only while you type; it is restored before any command runs, so child programs behave normally.
- Because the terminal's signal handling is off while typing, `Ctrl+C` cancels the input instead of killing `lk`, and `Ctrl+Z` is ignored. Use `exit`, `quit` or `Ctrl+D` to leave.
- **Prompt (v0.3.2):** the time stamp in the prompt is taken once per prompt, so repaints while you type do not change it. The prompt width (`lk ` + 14 digits + ` > `, or `lk [[key]] ` + 14 digits + ` > `) is part of the wrap calculation.
- **Wrapped lines (v0.3.1):** repainting is multi-row. The editor reads the terminal width, remembers which row the cursor is on, climbs back to the first row of the input, rewrites prompt + text, clears the rest of the screen and puts the cursor back. A line longer than the terminal width can be edited anywhere (insert, delete, history, `Ctrl+L`) without leaving stale copies, and resizing the window is picked up at the next repaint. Every Unicode code point counts as one column, so wide CJK / emoji glyphs may misalign.
- If raw mode cannot be enabled, or input is piped, LogKlerk falls back to the plain line reader.

### Managing Modules with `lkloader`

```bash
lkloader list             # Show all compiled-in modules, versions, and enabled state
lkloader refresh          # Reload lk.conf (+ other *.conf) and show the list
lkloader lkc false        # Disable lkc (writes LK_LOADER_LKC="false" to lk.conf)
lkloader lkc true         # Enable lkc
lkloader lkc check        # Print true / false
```

`lkloader` itself is a core module and cannot be disabled. The `lkconvert`, `lkmerge`, `lke`, `lkcrypt` and `lkstat` modules are toggled the same way (`LK_LOADER_LKMERGE="false"`, ...). `lkconvert` and `lkmerge` reuse the `lkc` reader code, so `lkc.asm` must be compiled in.

### Reading with `lkc`

`lkc` reads every `.logk`, `.csv`, `.md`, `.bin` and `.lkcrypt` file in `LK_DIR` and lists the rows of one period, file by file.

```bash
lkc                      # Today's rows (local time)
lkc all                  # Every row of every file
lkc 2026                 # A year             (YYYY)
lkc 202611               # A month            (YYYYMM)
lkc 20261128             # A day              (YYYYMMDD)
lkc 2026112814           # An hour            (up to YYYYMMDDhhmmss)
lkc 20261101-20261128    # An inclusive range (from-to)
lkc 20261128 asc         # Oldest first (default: desc, newest first)
lkc all -tsv             # Output as TSV (-csv is the default, -md for a Markdown outline)
lkc /srv/logk/test/20261203221349.logk   # one specific file
lkc ~/old/notes.md -tsv                  # any supported file, any output mode
```

The default order is **newest first** (since v0.3.2); add `asc` for oldest first. `all` cannot be combined with a date filter. Filters are prefix matches against the timestamp. An argument that contains a `/` or ends in `.logk`, `.csv`, `.md`, `.bin` or `.lkcrypt` is read as a file path instead of a period. For a `.lkcrypt` file the passphrase is asked on the terminal (or taken from `LK_KEY`).

On a terminal all three output modes (`-csv`, `-tsv`, `-md`) are coloured per column (date orange, tags yellow, context green, activity grey). Redirected or piped output is always plain.

### Searching with `lks`

`lks` searches **all** log files (or only one period) for rows that contain every filter you give. A filter can match any column (date, tags, context or activity) and is case-insensitive.

```text
lks [newest|oldest|desc|asc] [period] [filter ...] [-csv|-tsv|-md]
lksn  = lks newest   (desc)
lkso  = lks oldest   (asc)
```

Without a direction word `lks` searches newest first (`lks git add` = `lksn git add`).

**Period** (optional, always the first argument after `newest`/`oldest`):

| You type | Searches |
| --- | --- |
| `15` or `1` (one or two digits, 0-23) | That hour of **today** (`lksn 1 git add` = today, 01:xx) |
| `2026` (4 digits) | The whole year |
| `202611` (6 digits) | That month |
| `20261128` (8 digits) | That day |
| `2026041503` | That day and hour (`202604150312` / `20260415031205` narrow it to minutes/seconds) |
| nothing | Every file |

A number is only treated as a period when it is a plausible date (year 1970-2999, month 01-12, hour 0-23), so something like `lksn 8080` searches for the text `8080`.

**Filters:**

- Unquoted words form **one phrase**: `lksn git add` finds rows containing `git add`.
- Every `"quoted"` or `'quoted'` string is a **separate filter**, and all filters must match: `lksn "vi" ".md"`.
- You can mix them and use up to 16 filters: `lkso 2026 "vi" /opt`.

**Examples:**

```bash
lksn git add                 # newest rows containing "git add", all files
lkso 2026 vi /opt            # oldest-first search for "vi /opt" in 2026
lkso 202611 things           # November 2026, oldest first
lksn 20261128 keywords       # one day, newest
lksn 15 git add              # today at 15:xx
lksn "vi" ".md"              # rows that contain both "vi" and ".md"
lks newest "git" "commit"    # long form of lksn
```

**Output:** `newest` (the default) prints the newest match first; `oldest` prints the oldest match first. A summary line comes first:

```text
[!] lks newest: last 3 of 12 matches
```

`LK_SEARCH_LIMIT` (default `100`, `0` = no limit) caps the number of rows: `newest` keeps the **last** N matches, `oldest` keeps the **first** N.

**Good to know:**

- Rows written by LogKlerk's own commands (tag `lk`: `lkc`, `lks`, `exit`, mode switches) are skipped, so a search never finds itself.
- From the shell (`lk lksn ...`) the shell removes your quotes. Write `lk lksn '"vi"' '".md"'`, or run the search inside the `lk` prompt.
- Unquoted filters are read as one phrase, so `lksn vi .md` searches for `vi .md`, not for the two words separately.
- `.lkcrypt` files in `LK_DIR` are searched too; the passphrase is asked once per command.

### Analytics with `lkstat`

*(new in v0.3.2)*

```text
lkstat               # lifetime of every log in LK_DIR
lkstat 2026          # one year (growth bars per month)
lkstat 202611        # one month (growth bars per day, plus a consistency rate)
lkstat 20261111      # one day
```

`lkstat` reads `.logk` (v1-v4), `.bin`, `.csv` and `.md` files in `LK_DIR` like `lkc` does. `.lkcrypt` files are skipped (it never asks for a passphrase): decrypt them first with `lkconvert lkcrypt logk`. Output on a terminal and in pipes is the same plain text.

```text
| LK (LogKlerk) --- Analytics Engine : Monthly Scope (2025-07) ---
  [ 1. Universal Origin & Scale ]
    System Genesis       : 2023-03-01 (First recorded entry)
    Scope Contribution   : 673 raw words (2% of Global Vault)
    Scope Active Days    : 31 / 1383 Global Active Days

  [ Pure Cognitive Growth Matrix (Manual Word Volume) ]
    [[2025-07-01]] # 3 words
    [[2025-07-02]] ############################## 61 words
    ...
  [ 2. Lexical & Verbosity Analysis ]  ...  [ 3. Conceptual Dominance ]  ...
  [ 4. Local Bests ]  ...  [ 5. Behavioral Metrics ]  ...
    Monthly Consistency  : 31/31 days recorded in Monthly Scope (2025-07)
    Consistency Rate     : [####################] 100%
```

Sections and how they are computed:

| Section | Meaning |
| --- | --- |
| 1. Universal Origin & Scale | First recorded entry of the whole vault; the scope's words as a share of the whole vault; days with at least one row in the scope versus in the whole vault |
| Growth matrix | Manual words per year (lifetime), per month (year scope) or per day (month scope). Bars are scaled to the biggest item (up to 30 `#`). Not shown for a single day |
| 2. Lexical & Verbosity | A *word* is a whitespace-separated token of the activity text. **Manual Typed** = rows whose tag is not `lk` (what you typed or ran); **Auto-Generated** = rows tagged `lk` (LogKlerk's own command and mode rows). Manual words are split into *Pure Words* (letters only, UTF-8 letters count), *Alphanumeric* (letters and digits), *Piped Phrases* (contain `|`) and *Sym/Punctuation* (everything else, e.g. numbers and symbols). *Average Verbosity* = manual words per manual row |
| 3. Conceptual Dominance | Top 3 **contexts** (context column, rows that are not `lk` / `bash`) and top 3 **taxonomies** (tag column: `gg`, `diary`, `bash`, `none`, `lk`, ...) with their number of mentions (rows). Up to 6,000 distinct values each are tracked |
| 4. Local Bests | Day with the most manual words, average rows per active day, and the log file with the most rows in the scope |
| 5. Behavioral Metrics | Peak hour (most rows) and the persona it implies: 22:00-04:59 *Nocturnal (Night Owl)*, 05-08 *Early Bird*, 09-11 *Morning Driver*, 12-17 *Daytime Operator*, 18-21 *Evening Grinder*. Month scope adds *Monthly Consistency* (days with rows / days in the month) and a 20-cell *Consistency Rate* bar |

Rows dated outside 1970-2169 are ignored. A scope without rows prints `[!] lkstat: no entries in this scope`. Disable the module with `lkloader lkstat false`.

### Converting with `lkconvert`

```text
lkconvert <from> <to> <file|dir>... [-d DIR] [-f] [-n] [-k KEYFILE | --pass-fd N]
```

| Argument | Values |
| --- | --- |
| `from` | `logk` (`.logk` and `.bin`), `csv`, `md`, `lkcrypt`, or `all`. It selects which files are taken when you give a **folder**; files you name explicitly are always converted, whatever their extension |
| `to` | `csv`, `md`, `tsv`, `logk` (a LOGK v4 file), `lkcrypt` (encrypted `.logk`) |
| `-d DIR` | Write the results into `DIR` (created if missing). Without it, each output is written next to its input |
| `-f` | Overwrite existing outputs. Without it an existing output is skipped with a message |
| `-n` | *(v0.3.1)* Keep duplicate rows. By default rows identical down to the second (same tag, context and activity) are collapsed into one |

Each input produces one output with the same base name and the new extension. Outputs are written to `name.ext.tmp` and renamed when complete, so a failed conversion never leaves a half-written file.

```bash
lkconvert logk csv /srv/logk/20261203192734.logk                  # -> /srv/logk/20261203192734.csv
lkconvert logk csv /srv/logk -d /srv/export                       # every .logk/.bin in the folder
lkconvert logk md  /srv/logk/20261203192734.logk -d ~/notes       # Markdown outline
lkconvert csv logk ~/old/export.csv -d /srv/logk                  # import a CSV as a LOGK v4 file
lkconvert logk lkcrypt /srv/logk -d /srv/vault -k ~/.lk.key       # encrypt a whole folder
lkconvert lkcrypt csv /srv/vault/20261203.lkcrypt -d /tmp         # decrypt + convert in one step
lkconvert csv logk dirty.csv -d /srv/logk -n                      # convert and keep every duplicate
```

Notes:

- CSV, TSV and Markdown output is exactly what `lkc -csv` / `-tsv` / `-md` prints (without line numbers or colours), so it round-trips through `lkc` and back into `lkconvert`. Multi-day files get a new `- # [[date]]` heading in Markdown whenever the day changes.
- **Duplicates (v0.3.1):** text and `logk` outputs are sorted by time and de-duplicated. The summary says how many rows were dropped: `[+] a.csv -> a.logk (4 rows, 2 duplicate rows dropped)`. A row that differs in even one second, or in one character of a long activity, is kept. Converting to `lkcrypt` de-duplicates first when the source contains duplicates (the encrypted file then holds a LOGK v4 copy); a source without duplicates is encrypted byte for byte as before.
- A source with no readable rows is not converted (you get a message instead of an empty file).
- `to logk` rewrites the rows as one LOGK v4 file, sorted by time; see the `lkmerge` notes below for what v4 can and cannot hold.

### Merging with `lkmerge`

`lkmerge` combines many logs into **one LOGK v4 file**, sorted by time, in either of two ways.

**Explicit inputs** (files and/or folders, mixed freely):

```bash
lkmerge /srv/logk/merge/                                   # every .logk in the folder -> LK_DIR/merged.logk
lkmerge /srv/logk/20261203192734.logk /srv/logk/20261203195850.logk -d /srv/logk/20261203.logk
lkmerge ~/a.csv ~/b.md /srv/logk/c.logk -d /srv/all.logk   # mixed formats are fine
lkmerge /srv/logk/merge/ csv -d /srv/csvs.logk             # type word: which files a folder contributes
```

**By period**, taken from the **date column of the rows** (not from file names), scanning `LK_DIR`:

| Command | Keeps rows of | Default target (in `LK_DIR`) |
| --- | --- | --- |
| `lkmerge -h logk` | the current hour | `YYYYMMDDhh.logk` |
| `lkmerge -t logk` | today | `YYYYMMDD.logk` |
| `lkmerge -m logk` | the current month | `YYYYMM.logk` |
| `lkmerge -y logk` | the current year | `YYYY.logk` |
| `lkmerge -a logk` | everything | `<LK_MERGE_NAME>.logk` (default `merged.logk`) |

The optional **type word** after the flags chooses which files are read from a folder: `logk` (default; also `.bin`), `csv`, `md`, `all` (logk + csv + md + bin) or `lkcrypt`. `-d TARGET.logk` overrides the target of any mode.

| Option | Meaning |
| --- | --- |
| `-d TARGET` | Output file |
| `-f` | Replace an existing target that is **not** one of the inputs (without it lkmerge refuses) |
| `-n` | Keep duplicate rows (see below) |
| `-r` | Delete the merged input files afterwards (explicit inputs and `-a` only; never the target, never a file a running session uses, and nothing is deleted if any row had to be skipped) |
| `-k KEYFILE`, `--pass-fd N` | Passphrase source for encrypted inputs |

How it behaves:

- **Safe writes**: the merged file is written as `TARGET.tmp`, fsync'ed and renamed over the target. If anything fails, nothing changes. A target that a running session is writing (including this very session's file) is refused, so `lkmerge -t` with `daily` style will not clobber the file you are logging to; pick another with `-d`. The same applies to `lkmerge -a` when `LK_MERGE_NAME` equals the name of your live file, for example `unified` with `LK_CREATION_STYLE="unified"`: set a different `LK_MERGE_NAME`, or use `-d`.
- **Re-running is safe**: the target may also be one of the inputs (`lkmerge -t` finds `YYYYMMDD.logk` in the folder and folds it in).
- **Duplicates (v0.3.1):** a row is dropped when an earlier row has the same second, tag, context and activity (byte for byte), **whichever file it comes from, including the same file**. Merging again never grows the file, and a file that already contains duplicates is cleaned the next time it is merged. Rows that differ by one second, or by the last character of a long activity, are different rows. Previously, identical rows inside one file were all kept and same-second runs over 512 rows were not checked at all. `-n` turns de-duplication off.
- **Speed (v0.3.2)**: the v4 writer no longer scans the whole Standard Dictionary for every byte, and de-duplication is a linear-time hash pass. 220,000 rows merge in under a second (about 10x faster than v0.3.1); the output file is byte-for-byte the same.
- **Time is preserved**: rows are stored as civil time with zone offset 0, so `lkc` shows exactly the timestamps you saw originally.
- **v4 limits**: rows dated before 2020-01-01, tag+context over 1024 bytes or activity over 4096 bytes cannot be stored in v4 and are counted as "skipped" in the summary. At most about 1,048,576 rows / 64 MiB of text can be merged in one run; beyond that nothing is written. Split big merges with `-y`, `-m`, `-t` or `-h`.
- **Encrypted inputs**: `.lkcrypt` files found by scanning a *folder* are only read when you use the type word `lkcrypt` (so merged output never quietly becomes plaintext). Files you name explicitly are always read.

Summary line:

```text
[+] lkmerge: 2 files, 4 rows -> /srv/logk/20261203.logk  (duplicates dropped: 0, unusable rows skipped: 0)
```

### Editing with `lke`

```bash
lke conf                                    # edit ~/.config/logklerk/lk.conf, then reload it
lke taxonomy                                # edit ~/.config/logklerk/taxonomy.conf (only if it exists), then reload
lke /srv/logk/LOGK-v4.3/unified.logk        # edit any log file (v0.3.1)
lke unified                                 # same, by name inside LK_DIR (.logk may be left out)
lke ~/old/notes.md                          # text files open directly
```

The editor is `$VISUAL`, then `$EDITOR`, then `vi`.

**Config files.** After you quit the editor, the configuration (and taxonomy) is reloaded immediately, so new taxonomy keys, colours and module switches apply to the running session. A changed `LK_CREATION_STYLE` or `LK_DIR` takes effect for the **next** log file; the file already open keeps being written. If you have no `taxonomy.conf`, `lke taxonomy` tells you so and points to `lke conf` (the `[taxonomy]` section in `lk.conf`).

**Log files (v0.3.1).** `lke <file>` accepts an absolute path, `~/...`, a path relative to the current directory, or a name inside `LK_DIR`. What happens depends on the file:

| File | What `lke` does |
| --- | --- |
| Binary `.logk` (v1-v4), `.bin` | Decodes it to a temporary CSV (`date,tags,context,activity`, mode `0600`, next to the file), opens that in the editor, then re-encodes the result as **LOGK v4** |
| `.csv`, `.md`, `.tsv`, any other text file | Opens it directly in the editor |
| `.lkcrypt` | Refused: decrypt it first with `lkcrypt dec`, edit the result, encrypt again |

While editing a binary log you can change the text of a row, change its timestamp, delete rows, or add rows as new CSV lines (`20261201120000,gg,"Googling","my note"`). When the editor exits:

- If the text did not change, the file is left alone (`[=] lke: no changes`).
- Otherwise rows are sorted by time, rows identical down to the second (same tag, context, activity) are collapsed, and the file is rewritten. The previous version is kept as `<file>.lke.bak` (one backup, replaced on every edit).
- If the edited text has no usable rows, or the write fails, the original file is kept or put back.
- Lines that do not start with a 14-digit timestamp are ignored, so keep the header and the CSV quoting intact.
- Editing a v1/v2 `.logk` turns it into a v4 file (the summary says "saved N rows as LOGK v4").

```text
[+] lke: saved 3 rows as LOGK v4, duplicates dropped: 1
    backup: /srv/logk/LOGK-v4.3/unified.logk.lke.bak
```

**Editing your own live file.** With `LK_CREATION_STYLE="unified"` (or any style where today's file is the one you are writing), `lke` finishes and releases the session's handle, rewrites the file, and the session re-opens it on the next logged row, so everything you type afterwards still lands in the edited file. A file held by **another** running `lk` is refused (`file is in use by another running lk session`); close that session first.

### Encryption with `lkcrypt`

`.lkcrypt` is an encrypted container for `.logk` files. It is implemented in assembly (`core/crypto.asm`, `core/lkcrypt_core.asm`) with **ChaCha20-Poly1305** (RFC 8439) for authenticated encryption and **Argon2id** (RFC 9106, v1.3) for password hashing, plus **BLAKE2b** for key separation and header masking, and `getrandom(2)` for all randomness. No libc, no external crypto library.

```text
lkcrypt enc  <file.logk|dir>... [-o OUT] [-k KEYFILE | --pass-fd N] [-m KiB] [-t N] [-p N] [-f] [--rm]
lkcrypt dec  <file.lkcrypt|dir>... [-o OUT] [-k KEYFILE | --pass-fd N] [-f] [--rm]
lkcrypt stream [-k KEYFILE] [-m KiB]       # endless ciphertext on stdout, for randomness testing
lkcrypt selftest                           # known-answer tests + container round trip
```

```bash
lkcrypt enc /srv/logk/20261203.logk            # asks for the passphrase twice -> 20261203.lkcrypt
lkcrypt enc /srv/logk -k ~/.lk.key --rm        # every .logk in the folder, delete plaintext afterwards
lkcrypt dec /srv/logk/20261203.lkcrypt -o /tmp/day.logk
lkc /srv/logk/20261203.lkcrypt                 # read it directly, no decrypted copy on disk
lks newest "nginx"                             # searches .lkcrypt files in LK_DIR too
```

| Option | Meaning |
| --- | --- |
| `-o OUT` | Output path (single input only). Default: `x.logk` -> `x.lkcrypt` and back |
| `-k KEYFILE` | Use the bytes of a file as the secret (as-is, max 1024 bytes). Default Argon2id cost becomes lighter (4 MiB, t=1) because a key file is high-entropy |
| `--pass-fd N` | Read the passphrase from file descriptor N (scripts, password managers) |
| `-m KiB`, `-t N`, `-p N` | Argon2id memory (default 16384 KiB), passes (default 3) and lanes (default 1). Stored in the (masked) header, so `dec` needs no flags |
| `-f` | Overwrite an existing output |
| `--rm` | Remove the source after a successful write |

**Passphrase sources**, in this order: `-k KEYFILE`, `--pass-fd N`, the `LK_KEY` environment variable (same name as in the Rust tool; note that environment variables are readable by the same user via `/proc`), then an interactive prompt on `/dev/tty` with **echo off** (asked twice when encrypting). A passphrase is never read from the command line, is kept only for the duration of one command and is wiped from memory before the next prompt.

**Container layout** (version byte 6):

```text
salt16 | nonce12 | masked meta20 | ChaCha20 ciphertext | Poly1305 tag16          (AAD = the first 48 bytes)

meta   = "LKCRYPT\x06" | m_kib | t | p  (little-endian)  XOR  BLAKE2b_keyed(secret, "lkcrypt-v6-hdrmask" | salt | nonce, 20)
master = Argon2id(secret, salt, m, t, p)
key    = BLAKE2b_keyed(master, "lkcrypt-v6-chacha20" | nonce, 32)
body   = logk bytes | 16..143 random jitter bytes | jitter length
```

- There is **no magic number and no plaintext metadata**: the whole file looks like random bytes, and even the Argon2 parameters are masked.
- Salt and nonce are fresh from `getrandom` for every file, the header is authenticated (AAD), the tag is compared in constant time, and nothing is released if authentication fails (wrong passphrase, flipped bit and truncation all give the same refusal).
- The random jitter hides the exact log size.
- Secrets longer than 64 bytes are hashed to 32 bytes for the header mask (a BLAKE2b key limit); the full secret still goes into Argon2id.
- Argon2id's memory is wiped before it is released.
- `lkcrypt enc` encrypts the file's bytes exactly as they are (decrypting returns the identical file). Duplicate rows are only collapsed when you go through `lkconvert <from> lkcrypt`; clean a file first with `lkmerge` or `lke` if you want `lkcrypt enc` to carry a de-duplicated log.

> **Not interchangeable with the Rust `lkcrypt-v5-2` tool.** The outer design and security parameters are the same, but the version byte is 6 and the payload is the raw `.logk` bytes (a `.logk` is already compact, so there is no LZMA stage). Files from the two tools cannot open each other.

> **Back up your passphrase.** There is no recovery: without the passphrase (or key file) an `.lkcrypt` file cannot be opened.

**Verification** (all run by `sh tools/run_tests.sh`):

- `tools/test_crypto.py`: 3,387 differential tests of the assembly BLAKE2b (every size around block boundaries, keyed and unkeyed), ChaCha20-Poly1305 (including tamper detection and all-`0xFF` carry cases) and Argon2id (1-8 lanes, many memory/pass settings, odd memory rounding) against Python's `hashlib` and `cryptography` packages. All pass.
- `lk lkcrypt selftest`: RFC 8439 §2.8.2, BLAKE2b-512 of `"abc"`, an Argon2id vector, and a container seal/open/wrong-passphrase round trip, on your own machine.
- An independent Python decryptor, written only from the format above, opens the files `lkcrypt enc` produces.
- `tools/test_entropy.py`: statistics on **256 MiB** of `lkcrypt stream` output, where every frame encrypts the *same* 4 KiB plaintext (the worst case for a cipher): entropy 7.999999 bits/byte, chi-square p = 0.53, mean 127.5000, Monte-Carlo pi error 0.015 %, serial correlation -0.00009, 256 per-MiB chi-square p-values uniform (KS p = 0.90), monobit and runs tests, all 8 bit positions unbiased, byte-pair chi-square (65,535 d.f.) p = 0.92, and no repeated 32-byte block.

**Running dieharder and ent yourself.** The test environment this release was built in had neither `dieharder` nor `ent` installed, so `tools/test_entropy.py` reimplements `ent`'s statistics (entropy, chi-square, mean, pi, serial correlation) and adds the checks above; **the dieharder battery itself has not been run by the author**. To run it:

```bash
lk lkcrypt stream -k ~/.lk.key | dieharder -a -g 200       # full battery on the raw stream
lk lkcrypt stream -k ~/.lk.key | head -c 1G | ent          # entropy, chi-square, pi, serial correlation
```

Reading the results: a single "WEAK" from dieharder is normal statistical noise (re-run that test); consistent `FAILED` is not. For `ent`, a chi-square p-value between about 0.01 and 0.99 is expected for random data.

### Data Layout & Format

Each log file lives in `LK_DIR`. With the default `session` style it is named from `LK_NAME_FORMAT` + the session extension:

```text
~/.local/share/logklerk/
├── 20261128162600.logk
├── 20261128170512.logk
└── 20261128170512_1.logk     # second run in the same second
```

With `LK_CREATION_STYLE="daily"` the same vault looks like this instead:

```text
~/.local/share/logklerk/
├── 20261128.logk             # every clean run of that day appends here
├── 20261128_1.logk           # a run that could not share it (file still in use, or not closed cleanly)
└── 20261129.logk
```

`lkc` and `lks` decode every row to the same four columns, `YYYYMMDDhhmmss,tags,"context","activity"`:

```csv
date,tags,context,activity
20261128162600,gg,"Googling","x86-64 linux syscall clock_gettime"
20261128162615,bash,"ls","ls -la"
20261128162620,bash,"git","git add main.asm"
20261128162630,none,"","a plain note, no command"
20261128162700,lk,"lktags","gg"
20261128162712,gg,"Googling","tzif file format"
20261128162800,lk,"commands","lksn git add"
```

| Column | Meaning |
| --- | --- |
| `date` | Local time, 14-digit format `YYYYMMDDhhmmss` |
| `tags` | The taxonomy key (`gg`, `diary`, ...), `bash` (a shell command), `none` (a plain note), or `lk` (LogKlerk's own commands and mode switches) |
| `context` | Quoted string: the taxonomy context name, the command name for `bash` rows (`git`, `ls`, ...), `lktags` / `commands` for `lk` entries, empty for plain notes |
| `activity` | Quoted string: exactly what you typed |

When `LK_DEFAULT_EXTENSION="csv"` the session file is plain CSV in that shape (`context` and `activity` always quoted, internal `"` doubled, CR/LF replaced by spaces). With `"md"` it is a Markdown outline (`- HH:MM:SS - [[tag]] >> context :: activity`).

**Two rows are "the same row"** (for `lkmerge`, `lkconvert` and `lke`) only when all of these are equal: the timestamp down to the second, the tag, the context and the whole activity text. If the second differs, they are different rows.

### LOGK v4 & v3 Binary Formats

#### LOGK v4 (`LK_LOGK_VERSION="4"`)

LOGK v4 is a high-density binary format designed for session logging and long-term archival:

- **Header & lifecycle**: starts with a v4 header carrying session metadata and counters patched every 64 rows. Holds a shared `flock` for the session and sets the `CLEAN` flag on normal exit (if killed with `SIGKILL`/`SIGTERM`, the file remains valid and readable without `CLEAN`). Period-style creation, `lkmerge` and `lke` rely on `CLEAN` and on the lock to decide whether a file may be appended to or replaced.
- **Frame types**:
  - `REC`: encodes delta time (`DT`, with absolute `DT=11` fallback if the system clock steps backwards), running-status context (omitted when unchanged from the previous row), and tokenized payload.
  - `DEF`: interns repeated strings (≥ 12 bytes in token form, up to 1,536 per session, activity ≤ 4096 B, tag+context ≤ 1024 B) keyed by 64-bit `h64` / 48-bit `ptr48` hashes. **The writer's dictionary is emptied whenever a new file or append session starts (v0.3.1)**, so a `CA48` pointer is only ever written after its `DEF` in the same file. A pointer whose `DEF` is missing is shown by the reader as `⟨undef:xxxxxxxxxxxx⟩`; files written by v0.3.0 could contain such rows when `lkconvert`, `lkmerge` or a new period file ran in a session that had already logged a custom context.
  - `SYNC`: emitted when the local timezone offset or DST rules change, resetting time/tz/running context while preserving the file-wide `DEF` dictionary. Also the first frame of every session that appends to an existing v4 file.
  - `PAD` & archive footers: skipped cleanly by the reader (`ARCHIVE` flag supported).
- **Token grammar & Standard Dictionary rev 1**: tokens reference built-in entries via `SD-1` / `SD-2` / `SD-3` (`sd/rev1.tsv`, 776 entries covering common shell commands, flags, paths, contexts, and words; rev 1 hash `1fbe6679e9ea3db8`), `LIT` (6-bit packed text, LSB-first), or `CA48` (48-bit pointer to a session `DEF`). In synthetic repetition-heavy benchmarks (500 rows), v4 compresses 32,166 B of CSV down to **4,967 B (15.4%)**.
- **Scope note**: the Assembly build writes live session files, merged files (`lkmerge`), converted files (`lkconvert ... logk`) and edited files (`lke`) as ordinary v4 sessions, and *reads* v4 archives and footers. Offline archive building (`lk compact`, footer writing, `vault.logkx`) is still reserved for the Rust toolchain.

#### LOGK v3 (from v0.1.0)

A v3 `.logk` file starts with a 64-byte header (`LOGKLERK\x03\x00`), followed by append-only records (`tag_id u8`, `HHMMSS u24 LE`, `varint ctx_len`, `varint act_len`, and 6-bit packed text), `0xFE` date-sync records, and `0xFF` round-robin tag definitions.

All `.logk` versions (v1, v2, v3, v4), `.bin`, `.csv`, `.md` and `.lkcrypt` remain readable by `lkc` and `lks` in the same `LK_DIR`.

### Upgrading to v0.3.2

- Rebuild using `sh tools/build.sh` (or `make`). **New file:** `src/modules/lkstat.asm`. Regenerate `src/modules.inc` with `scripts/genmods.sh` so the module is picked up. Changed files: `core/repl.asm`, `core/lineedit.asm`, `core/lkio.asm`, `core/logk4w.asm`, `core/state.inc`, `core/strings.inc`, `config/ui.inc`, `modules.inc`, `modules/lkc.asm`, `modules/lks.asm`, `modules/lkconvert.asm`, `modules/lkmerge.asm` (and `lkstat.asm`).
- **Nothing to migrate.** Formats, `lk.conf` and `.lkcrypt` files are unchanged, and files written by v0.3.2 are byte-identical to what v0.3.1 would write.
- **Order:** `lkc` now lists newest first. If a script relied on the old order, add `asc`. `lks` is unchanged for `lksn` / `lkso`; plain `lks <filter>` (no direction) now works and searches newest first.
- **Prompt:** the prompt is now `lk 20261205130709 >` (a time stamp instead of `lk>`). Scripts that read the prompt from a pseudo-terminal should expect the new shape. The banner no longer prints `TIME:`.
- `lkstat` is reserved: if you have a taxonomy key called `lkstat`, rename it.

### Upgrading to v0.3.1

- Rebuild using `sh tools/build.sh` (or `make`). No new source files; the changes are in `core/lineedit.asm`, `core/lkio.asm`, `core/logk4w.asm`, `core/style.asm`, `core/output.asm`, `core/state.inc`, `config/theme.inc`, `config/ui.inc`, `modules/lke.asm`, `modules/lkc.asm`, `modules/lkconvert.asm` and `modules/lkmerge.asm`.
- **Nothing to migrate.** Formats are unchanged; existing logs, `lk.conf` and `.lkcrypt` files keep working.
- **Colour:** the context column is green now. If you prefer the old look, set `LK_COLOR_CONTEXT="purple"` under `[settings]`.
- **Duplicates:** `lkmerge` and `lkconvert` now collapse rows that are identical down to the second. If you relied on keeping identical rows inside one file, pass `-n`.
- **`⟨undef:…⟩` rows already in your files** cannot be repaired automatically, because the original text was never stored. Re-create the file from its source (the original session files, CSV or Markdown) with v0.3.1, or fix single rows with `lke`.
- `unified.logk` + `lkmerge -a`: keep `LK_MERGE_NAME` different from `unified`, because `unified.logk` is always the live file of the running session. To clean up `unified.logk` itself, use `lke unified`.

### Upgrading to v0.3.0

- Rebuild using `sh tools/build.sh` (or `make`). If your `src/modules.inc` is generated by `scripts/genmods.sh`, regenerate it so the four v0.3.0 modules are picked up.
- New files in `src/core/`: `style.asm`, `lkio.asm`, `crypto.asm`, `lkcrypt_core.asm` (+ generated `b2b_tab.inc`, `kat.inc`). New modules in `src/modules/`: `lkconvert.asm`, `lkmerge.asm`, `lke.asm`, `lkcrypt.asm`.
- **Nothing changes unless you ask for it**: the defaults (`LK_CREATION_STYLE="session"`, `LK_MERGE_NAME="merged"`) behave exactly like v0.2.0, and existing logs need no migration. The new keys are optional; add them under `[settings]` in `~/.config/logklerk/lk.conf` if you want them.
- `lkc -md` now starts a new `- # [[date]]` heading when the day changes (previously every row was filed under the first day's heading, which broke multi-day Markdown export).
- If you used `lkc` to read an *old* log file by copying it into `LK_DIR`, you can now read it in place with `lkc /path/to/file`.
- To write new `.logk` sessions in **LOGK v4**, add `LK_LOGK_VERSION="4"`. Leaving it unset keeps `"2"` as the default writer format while still reading v1-v4 files seamlessly. Note that `lkmerge`, `lkconvert ... logk` and `lke` (on binary logs) always write v4, whatever `LK_LOGK_VERSION` says.

---

# 🦀 Rust Version (Alternative · Stable)

A cross-platform port into one binary with **no external dependencies** (standard library only). Targets Linux, macOS and BSD (uses `localtime_r` from libc; Windows is not supported). Ideal if you prefer plain daily Markdown files (`YYYY/YYYY-MM/YYYY-MM-DD.md`) and built-in statistical analytics.

## 🚀 Installation

**1. Install**

From [crates.io](https://crates.io/crates/logklerk) with Cargo:

```bash
cargo install logklerk
```

This builds and installs both the `lk` binary and the `logklerk` fallback binary (useful if `lk` collides with another installed tool) into `~/.cargo/bin/`. Update later with `cargo install logklerk --force`.

Or build from source:

```bash
git clone https://github.com/logklerk/lk.git
cd lk/rust
cargo build --release
```

The Rust source lives in `lk/rust/`:

```text
lk/rust/
├── Cargo.toml
└── src/
    ├── main.rs            # LogKlerk core (v0.0.4)
    └── default_tags.rs    # built-in tags, loaded via `mod default_tags;`
```

The binaries are built as `target/release/lk` and `target/release/logklerk` (configured in `Cargo.toml`).

**2. Put the binary on your `PATH`**

If you used `cargo install logklerk`, make sure `~/.cargo/bin` is on your `PATH` (rustup normally does this) and skip the copy step. If you built from source, copy the binary:

```bash
install -m 755 target/release/lk ~/.local/bin/lk
```

**3. Create the command shortcuts** (optional, recommended)

```bash
lk -install ~/.local/bin
```

This creates symlinks (`lkc`, `lkcd`, `lks`, `lksum`, `todo`, `ideas`, ...) that all point to the one binary, so you can type `lkc` instead of `lk lkc`. Make sure the directory is on your `PATH`.

**4. Enable `cd` persistence** (optional, recommended)

A program can't change its parent shell's directory, so LogKlerk ships a tiny wrapper. Add this to `~/.bashrc` or `~/.zshrc`:

```bash
eval "$(lk --init)"
```

For fish:

```fish
lk --init fish | source
```

With the wrapper installed, if you `cd` somewhere inside interactive mode, your shell lands in that same directory when you exit. Without it, LogKlerk prints a short hint on exit if the directory changed.

## ⚙️ Configuration

On first run, LogKlerk creates its config at:

```text
~/.config/lk/experimental/v0.0.4/lk.conf
```

> Config folders are versioned. When upgrading, copy your settings from the previous version's folder.

Default `lk.conf`:

```bash
LK_DIR="$HOME/lk"
LK_TAIL_LINES="10"
LK_DEFAULT_FORMAT=".md"
LK_COLOR_HOURLY_SUMMARY="yellow"
```

| Key | Meaning | Default |
| --- | --- | --- |
| `LK_DIR` | Where your vault lives (can also be set as an environment variable) | `~/lk` |
| `LK_TAIL_LINES` | Lines of context shown after logging | `10` |
| `LK_COMMAND_TAIL_LINES` | Same, after a shell command in interactive mode | `3` |
| `LKSET_TAIL_LINES` | Context lines shown after `lkset` / `lkconf` | `5` |
| `LK_DEFAULT_FORMAT` | Log file extension | `.md` |
| `LK_SNAP_DIR` | Where `lksnap` stores snapshots | `~/snapshots/lk` |
| `LK_COLOR_HOURLY_SUMMARY` | Color of the `(Hourly Summary)` placeholder | `yellow` |

Change any value from inside LogKlerk:

```bash
lkconf LK_TAIL_LINES="5"
lkconf LK_COLOR_HOURLY_SUMMARY="#FF8800"
```

**Color formats** for `LK_COLOR_HOURLY_SUMMARY`: a name (`yellow`, `amber`, `gold`, `orange`, `red`, `green`, `lime`, `cyan`, `blue`, `purple`, `magenta`, `pink`, `white`, `grey`), hex (`#RRGGBB`), decimal `R,G,B` (e.g. `255,221,0`), or a 0-255 terminal color index.

Run `lk -c` to view your current configuration. Edit the banner with `lkv banner`.

## 📖 Core Usage

LogKlerk's core loop is **Write (`lk`)**, **Read (`lkc`)** and **Search (`lks`)**.

### 1. Writing

```bash
# Quick one-liner
lk "Successfully migrated my server to NixOS"

# Log with a version tag
lk -v "Tested the new release"

# Log with a taxonomy alias
lk @todo "Fix the Nginx reverse proxy routing"
todo "Fix the Nginx reverse proxy routing"      # same thing, via symlink

# Open interactive mode
lk
```

### 2. Interactive Mode

Run `lk` (or `lki`) with no arguments:

```text
Log to ~/lk/2026/2026-04/2026-04-12.md
>> 
```

| You type | What happens |
| --- | --- |
| Plain text | Logged with a timestamp |
| `todo` | Switches the active category to `todo` (following lines are logged as todos) |
| `todo Fix nginx` | Logs that single line as a todo |
| `ls`, `git status`, `cd ~/proj` | Runs in your shell **and** is logged |
| `lkc`, `lkcd`, `lksum ...` | Runs the LK module **and** is logged |
| `clear` | Redraws the header (logged) |
| `-q` / `exit` / `quit` | Leaves interactive mode (logged) |

Every non-empty input is written to the log, including exits and category switches. Only a bare Enter is ignored.

### 3. Reading

```bash
lkc                 # Everything logged today
lkc 20260412        # A specific date (also 2026-04-12)
lkc 14              # Today's 14:00 block
lkc 08-12           # Today between 08:00 and 12:00
lkc -m              # Daily summaries for the current month
lkc -y              # Daily summaries for the current year
lkc -a              # Every daily summary, ever
lkch                # Current hour block
lkcd [YYYYMMDD]     # Daily + hourly summary recap
lkcm [YYYYMM]       # All daily summaries in a month
lkcy [YYYY]         # Historical timeline (min|mid|max|fit|full)
```

### 4. Searching

```bash
lks "Nginx"            # Search the whole vault
lks -t "Nginx"         # Today only
lks -08 "server"       # Any day, but only entries from the 08:xx hour
lks 2026-04 "Linux"    # A specific month
```

### 5. Summaries & Plans

```bash
lksum 2026 "Year of the terminal"           # Yearly
lksum 202604 "Backend month"                # Monthly
lksum 20260422 "Focused on optimization"    # Daily
lksum 14 "Deep work: database refactor"     # Hour 14 today
lksum 08-10 "Morning block"                 # Batch of hours

lkplan 20260423 "Ship v0.0.4"               # Same targets, tagged ![PLAN]!
```

## 🏷️ Dynamic Tags (Taxonomy)

```bash
lkset wbl="[[Web]]"            # New alias: wbl -> [[Web]] >>
lkfiles ideas="[[Ideas]]"      # Exclusive alias: logs into its own folder
lknote groceries="groceries.md"  # Alias pointing to a static note
lk tags                        # List every registered alias
```

Use them directly or from interactive mode:

```bash
wbl "Read the htmx docs"
# - 15:30:00 - [[Web]] >> Read the htmx docs
```

## 🧰 Full Command Reference

Type `lkh` (or `lk -h`) for the built-in manual. Overview:

| Group | Commands |
| --- | --- |
| **Core** | `lk`, `lki`, `lk -v`, `lk @alias`, `lk -e`, `lk -pwd`, `lk -c`, `lk --init` |
| **Taxonomy** | `lkset`, `lkfiles`, `lknote`, `lk tags`, `lk -install` |
| **Summaries** | `lksum`, `lkplan` |
| **Reader** | `lkc`, `lkcd`, `lkch`, `lkcm`, `lkcy` |
| **Search & analytics** | `lks`, `lksort`, `lkstat`, `lkrank`, `lkchart`, `lkword`, `lkwords`, `lkdiversity`, `lkyaml`, `lkweight`, `lkdistraction`, `lkvoid`, `lkhour`, `lkminute`, `lksecond` |
| **Maintenance** | `lkv`, `lkconf`, `lkspace`, `lksnap` |

## 🏗️ Data Structure

```text
~/lk/
└── 2026/
    └── 2026-04/
        └── 2026-04-12.md
```

Example daily file:

```markdown
- # [[2026-04-12]] - Focused on backend optimization
    created: [[2026-04-12]] - 08:05:12
- ## 08:00 - (Hourly Summary)
  - 08:15:30 - [[TODO]] >> Fix the Nginx reverse proxy routing
  - 08:40:02 - [[zsh]] >> git status
  - 08:41:10 - [[lk]] >> lkc
- ## 15:00 - (Hourly Summary)
  - 15:30:00 - [[Writing on Vim]] >> Drafting the README.md
```

Entries are inserted in chronological order into their hour block. Commands run inside interactive mode are tagged with your shell (e.g. `[[zsh]] >>`), and LK's own commands with `[[lk]] >>`.

---

# 🐚 Shell Version (Legacy)

The original **100% POSIX-compliant** implementation, written in pure `sh`. Kept as a legacy edition for minimal systems (such as Alpine, NixOS, or strict `dash` environments) where compilation is unavailable or undesirable.

## Features

- **POSIX core**: runs on `dash`, `bash`, `zsh`, Alpine Linux, NixOS and macOS.
- **Hybrid interactive mode**: detects `bash` to enable GNU Readline (arrow-key navigation) and falls back to plain `read` on strict POSIX shells.
- **XDG Base Directory standard**: data in `~/.local/share/logklerk`, config in `~/.config/logklerk`.
- **Concurrency safe**: file-descriptor locking (`flock -x 9`).
- **Location manager**: move your data directory to a synced folder (Dropbox, Nextcloud, ...) with one command.

## Installation

LogKlerk (shell) is a collection of functions and aliases, so it must be **sourced** into your shell, not executed.

**1. Download the script**

```bash
mkdir -p ~/.config/logklerk
curl -o ~/.config/logklerk/lk.sh https://raw.githubusercontent.com/logklerk/lk/main/lk.sh
```

**2. Source it from your shell profile**

Bash / Zsh (`~/.bashrc` or `~/.zshrc`):

```bash
echo '. "$HOME/.config/logklerk/lk.sh"' >> ~/.bashrc
source ~/.bashrc
```

Strict POSIX / Dash (`~/.profile` and `~/.shinit`):

```bash
echo 'export ENV="$HOME/.shinit"' >> ~/.profile
echo '. "$HOME/.config/logklerk/lk.sh"' >> ~/.shinit
```

## Usage

> The shell version uses its own flag-style commands (`lk -set`, `lk -add`), which differ from the Assembly and Rust command sets. Don't mix the command sets.

**Writing**

```bash
lk "Successfully migrated my server to NixOS"
lk                                   # interactive mode

todo "Fix the Nginx reverse proxy routing"
ideas "Build an automated backup script using rsync"
sog "How to configure dash as default shell"
problems "Kernel panic after updating NVIDIA drivers"
```

**Reading**

```bash
lkc                 # All notes for today
lkcs                # Today's main summaries (daily & hourly)
lkc 2026-04-12      # A specific date
lkc -m              # Daily summaries for the current month
lkc 08-12           # Today between 08:00 and 12:00
```

**Searching**

```bash
lks "Nginx"            # Global search
lks -t "Nginx"         # Today only
lks -08 "server"       # Only at 08:xx
lks 2026-04 "Linux"    # A specific month
```

**Custom tags** (stored in `~/.config/logklerk/lk_tags`)

```bash
lk -add wrv "Writing on Vim"
wrv "Drafting the README.md documentation"
# - 15:30:00 - [[Writing on Vim]] >> Drafting the README.md documentation
```

**Location manager**

```bash
lk -set -dir ~/Dropbox/LogKlerk     # custom path
lk -set -dir -default               # XDG default (~/.local/share/logklerk)
lk -set -dir -home                  # ~/LogKlerk
```

**Summaries**

```bash
lk -set -today "Focused on backend optimization"
lk -set 2026-04-10 "Vacation day"
lk -set 08-10 "Deep Work: Database Refactoring"
```

**Manual editing** (uses `$EDITOR`, defaults to `vim`)

```bash
lkv                 # today's file
lkv 2026-04-10      # a specific date
```

**Data layout**

```text
~/.local/share/logklerk/2026/2026-04/2026-04-12.md
```

```markdown
- [[2026-04-12]] - Focused on backend optimization
    created: [[2026-04-12]] - 10:00:00
- 08:00 - Deep Work: Database Refactoring
- 15:00 - Open Source Contributions

- 08:00 - (Hourly Summary)
  - 08:15:30 - [[TODO]] >> Fix the Nginx reverse proxy routing
- 15:00 - (Hourly Summary)
  - 15:30:00 - [[Writing on Vim]] >> Drafting the README.md
```

---

# 🔄 Migrating Between Versions

The Rust and Shell versions both write plain Markdown files in the same `YYYY/YYYY-MM/YYYY-MM-DD.md` layout, so the Rust version is designed to read an existing shell vault.

1. **Back up first**: copy your vault directory somewhere safe.
2. Point the Rust version at your existing data in `lk.conf`:

   ```bash
   lkconf LK_DIR="$HOME/.local/share/logklerk"
   ```

3. Open a few days with `lkc <date>` and confirm they look right before relying on it.

Within the Assembly version, upgrading across `.logk` format revisions (`v1` → `v2` → `v3` → `v4`) requires no migration: `lkc` and `lks` automatically detect and decode all versions in the same `LK_DIR`. To move a Markdown or CSV vault *into* the Assembly format, use `lkconvert md logk <folder> -d <LK_DIR>` or `lkconvert csv logk ...`, and `lkconvert logk md|csv ...` to go the other way. Duplicate rows are collapsed on the way in; add `-n` to keep them.

Config files, tags and commands are **not** shared across the Assembly, Rust, and Shell implementations: re-create your aliases in `lk.conf` (or `taxonomy.conf`) for Assembly, or with `lkset` / `lkfiles` in Rust. Likewise, `.lkcrypt` files made by the Assembly build and by the Rust `lkcrypt` tool are **not** interchangeable (see [Encryption with `lkcrypt`](#encryption-with-lkcrypt)).

---

## 📄 License

This project is licensed under the MIT License. Feel free to fork, modify and improve!
