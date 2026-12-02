# LogKlerk (LK)

> *"Just Open Terminal, Type, Enter, Forget Brutal"*

**LogKlerk** is a lightning-fast, highly structured terminal journaling system. It acts as your chronological brain dump: every line you type is timestamped and filed into a plain Markdown vault, organized by year, month and day. No database, no GUI, no lock-in.

## 📸 Screenshots & Examples
### Full Desktop Setup View
![LogKlerk Other Example](assets/other-example.jpg)

### Minimalistic Setup View
![LogKlerk Terminal Screenshot](assets/20261128T091701-ss.png)

### Example Comparison
| Minimalistic Setup View | Full Desktop Setup View |
| :---: | :---: |
| ![LogKlerk Terminal Screenshot](assets/20261128T091701-ss.png) | ![LogKlerk Other Example](assets/other-example.jpg) |

## Multiple Programming Language
LogKlerk comes in three flavors:

| | **Rust version** (main) | **Shell version** (alternative) | **Assembly version** (experimental) |
|---|---|---|---|
| Status | `experimental` · `v0.0.4` | `experimental` · `v0.0.6` | `stable` · `v0.1.1` · LOGK v3 binary format |
| Form | Single binary, `std` only, no crates; `cargo install logklerk` | POSIX `sh` functions, sourced into your shell | Standalone x86-64 Linux binary, no libc, pure syscalls |
| Best for | Speed, interactive mode, analytics, everyday use | Minimal systems, strict POSIX shells, zero compilation | Ultra-small logs, zero dependencies, compact binary logging |
| Jump to | [Rust version](#-rust-version-main) | [Shell version](#-shell-version-alternative) | [Assembly version](#-assembly-version-v011) |

---

## ✨ Key Features

- **Chronological logging**: everything is stamped `HH:MM:SS` and inserted into the right hour block automatically.
- **Hybrid interactive mode**: a mini shell + journal. Type a note and it is logged; type a real command (`ls`, `git status`, `cd ...`) and it runs *and* is logged.
- **Everything is a log**: every `lk` command (`lkc`, `lkcd`, `lksum`, ...) and every input typed in interactive mode is recorded with a timestamp.
- **Dynamic taxonomy**: create your own quick-logging tags (`todo`, `ideas`, ...) on the fly.
- **Summaries & plans**: add hourly, daily, monthly and yearly summaries that build a table of contents over time.
- **Search & analytics** *(Rust)*: ranking, stats, charts, word frequency, lexical diversity, snapshots and more.
- **Plain vault**: Markdown (`YYYY/YYYY-MM/YYYY-MM-DD.md`) in Rust/Shell, or one log file per session in Assembly (compact `.logk` binary by default, with RFC 4180 CSV and Markdown as options). Rust/Shell open with any editor; Assembly logs are read with `lkc` / `lks`.
- **Concurrency safe**: simultaneous terminals don't corrupt your logs.

---

# 🦀 Rust Version (Main)

A port of the original shell modules into one binary with **no external dependencies** (standard library only). Targets Linux, macOS and BSD (it uses `localtime_r` from libc; Windows is not supported).

## 🚀 Installation

**1. Install**

The easiest way is from [crates.io](https://crates.io/crates/logklerk) with Cargo:

```bash
cargo install logklerk
```

This builds and installs both the `lk` binary and the `logklerk` fallback binary (useful if `lk` collides with another installed tool) into `~/.cargo/bin/`. Update later with `cargo install logklerk --force`.

Or build from source:

```bash
git clone https://github.com/regawaras/lk.git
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

# 🐚 Shell Version (Alternative)

The original **100% POSIX-compliant** implementation, written in pure `sh`. Choose it when you can't (or don't want to) compile anything, or you're on a minimal system such as Alpine, NixOS or a strict `dash` environment.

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
curl -o ~/.config/logklerk/lk.sh https://raw.githubusercontent.com/regawaras/lk/main/lk.sh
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

> The shell version uses its own flag-style commands (`lk -set`, `lk -add`), which differ from the Rust version's `lksum` / `lkset`. Don't mix the two command sets.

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

# ⚙️ Assembly Version (v0.1.1)

A standalone **x86-64 Linux** implementation written in GNU Assembler (`as`, Intel syntax) with **no `libc`** and pure Linux system calls (`clock_gettime`, `open`, `read`, `write`, `mmap`, `mkdir`, `ioctl`, `fork`, `execve`, `wait4`, `pipe2`, `exit`, ...). v0.1.0 introduces the **LOGK v3 binary format**: each session is written to its own compact `.logk` file, read back with `lkc` / `lks`. CSV and Markdown session files remain available as options. v0.1.1 adds a **Readline-style line editor** to interactive mode (cursor movement, editing keys and session history), still with zero dependencies.

## Features

- **Interactive line editor** *(new in v0.1.1)*: Bash/Readline-style editing and history in interactive mode, using raw `termios` via `ioctl` (no libc, no dependencies). Active only when stdin and stdout are terminals; piped or scripted input keeps the plain reader. See [Line editor](#line-editor).
- **LOGK v3 binary format** *(new in v0.1.0)*: a short record shrinks from about 48 bytes (v2) to about 14, with a 1-byte tag id, a 3-byte `HHMMSS`, varint lengths and 6-bit packed text. No seed, guards, padding or whitening. Details in [LOGK v3 format](#logk-v3-format).
- **One log file per session** *(new in v0.1.0)*: every run of `lk` writes `<LK_DIR>/YYYYMMDDhhmmss.<ext>`. Files are created with `O_EXCL`; if the name exists (two runs in the same second) `_1`, `_2`, ... is tried, so an old log is never overwritten or appended to by another session.
- **Three session formats** *(new in v0.1.0)*: `LK_DEFAULT_EXTENSION` is `logk` (default), `csv` or `md`. Any other value falls back to `logk`.
- **Old logs stay readable**: `lkc` / `lks` read `.logk` (v1, v2 and v3), `.bin`, `.csv` and `.md` files in `LK_DIR`, and can print any of them as CSV, TSV or Markdown (`-csv`, `-tsv`, `-md`).
- **Zero dependencies**: no `libc`, no runtime, fixed `.bss` buffers with explicit bounds checks, and no recursion or stack arrays.
- **Modular source & `lkloader` manager**: `make` generates `src/modules.inc` from `src/modules/*.asm`. `lkloader` is the core module manager that lists, refreshes and toggles compiled-in modules (`lkc`, `lks`) at runtime via `lk.conf`.
- **Reorganised source tree** *(new in v0.1.0)*: `src/core/` (logic), `src/config/` (constants, defaults, theme, UI text) and `src/modules/` (plug-ins).
- **Distraction-free terminal**: configurable auto-clearing (`LK_AUTOCLEAR`), keeping the banner visible (`LK_KEEP_BANNER`), scrollback clearing (`LK_CLEAR_SCROLLBACK`), dimmed history (`LK_DIM_HISTORY`), and a built-in `clear` command.
- **`lkc` line numbers**: printed by default, controlled by `LK_LKC_LINENUM`.
- **`lks` search**: search every log file, or just one period, for rows that contain all of your filters (`lksn git add`, `lkso 2026 vi /opt`, `lksn "vi" ".md"`).
- **14-digit local timestamps**: `YYYYMMDDhhmmss` (no `T` delimiter, fits an `int64`/`uint64`). The time zone comes from `$TZ` or `/etc/localtime` (the TZif file is parsed natively, DST included) and falls back to UTC if no zone file is readable.
- **Startup banner**: ASCII art plus info lines when you open interactive mode on a terminal. Switch it with `LK_BANNER`.
- **Hybrid interactive mode**: the first word of a line is *optional* as a command. If it is a Linux command, a builtin, or an alias/function from `~/.bashrc` or `~/.profile`, the line runs **and** is logged; otherwise it is only logged as a plain note, with no "command not found" noise. This works in basic mode **and** in taxonomy (context) mode.
- **Own tag for shell commands**: commands are logged as `bash,"git","git add x"` (tag `bash`, context = command name).
- **Colored output** (on a TTY): orange date, yellow tags, purple context, light-grey activity. Respects `NO_COLOR`.
- **Race-free & concurrency safe**: `O_CREAT|O_EXCL` (mode `0600`), symlinks rejected with `O_NOFOLLOW`, and every entry is written with a single `O_APPEND` `write()`.
- **Configurable taxonomy**: up to 256 `[taxonomy]` entries, from `lk.conf` and/or an optional `taxonomy.conf`, editable from inside LogKlerk with `lkset`.
- **Small start-up footprint**: compact ELF layout (`-z noseparate-code`, `-mx86-used-note=no`, `--build-id=none`) and hot `.bss` grouping.

## 🚀 Build & Installation

**1. Assemble and link**

From `lk/assembly` (using `Makefile`):

```bash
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
├── Makefile
├── scripts/
│   └── genmods.sh          # generates src/modules.inc from src/modules/*.asm
└── src/
    ├── main.asm            # include order only
    ├── modules.inc         # generated by `make`
    ├── config/             # rarely edited
    │   ├── consts.inc      # syscalls, flags, buffer sizes, record/header layouts
    │   ├── defaults.inc    # default lk.conf, env/config names, setting keys
    │   ├── settings_tab.inc# lk.conf key -> variable map
    │   ├── theme.inc       # colour names, ANSI codes, default colours
    │   └── ui.inc          # banner, prompts, help text, messages
    ├── core/               # logic
    │   ├── util codec timefmt output session config tail exec lkset lineedit repl .asm
    │   └── format.inc strings.inc state.inc macros.inc
    ├── assets/
    │   └── banner.txt      # startup banner, embedded at build time
    └── modules/
        ├── lkloader.asm    # module manager (core: cannot be disabled)
        ├── lkc.asm         # lkc log reader (all supported formats)
        └── lks.asm         # lks log search (needs lkc.asm)
```

> `banner.txt` must exist, but it may be empty. Rebuild after editing it.

**2. Put the binary on your `PATH`**

```bash
install -m 755 lk ~/.local/bin/lk
```

**3. Runtime requirements**

`bash` at `/bin/bash` is used to resolve commands and aliases. If it is missing, LogKlerk falls back to `/bin/sh` (no alias support).

## ⚙️ Configuration

Configuration is read from `~/.config/logklerk/lk.conf` (falling back to built-in defaults if missing or empty). Defaults:

```ini
[settings]
LK_DIR="$HOME/.local/share/logklerk/"
LK_NAME_FORMAT="YYYYMMDDhhmmss"
LK_DEFAULT_EXTENSION="logk"
LK_TAIL_LINES="3"
LKSET_TAIL_LINES="3"
LK_BANNER="true"
LK_SEARCH_LIMIT="100"
LK_AUTOCLEAR="false"
LK_KEEP_BANNER="false"
LK_CLEAR_SCROLLBACK="true"
LK_DIM_HISTORY="false"
LK_LKC_LINENUM="true"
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
| `LK_NAME_FORMAT` | Session file name pattern, computed once when the session file is created (see below) | `YYYYMMDDhhmmss` |
| `LK_DEFAULT_EXTENSION` | Session format: `logk` (binary), `csv` or `md`; anything else becomes `logk`. The old key `LK_DEFAULT_FORMAT` is still read | `logk` |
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
| `LK_COLOR_CONTEXT` | Color of the context column | `purple` |
| `LK_COLOR_ACTIVITY` | Color of the activity column | `grey` |
| `LK_LOADER_<MOD>` | Enable or disable a compiled-in module (`true` / `false`) | `true` |

**Colors:** `grey`, `red`, `green`, `yellow`, `blue`, `magenta`, `cyan`, `white`, `orange`, `purple`.

**`LK_NAME_FORMAT` tokens:** `YYYY`, `MM`, `DD`, `hh` (or `HH`), `mm`, `ss`. Anything else is literal and `/` becomes `_`. The default `YYYYMMDDhhmmss` names a session by the moment it started, so every run of `lk` gets its own file. A coarser pattern such as `YYYYMMDD` still creates one new file per run; the collision suffix (`_1`, `_2`, ...) keeps names unique.

**Time zone:** taken from `$TZ` (for example `TZ=Asia/Jakarta`) or `/etc/localtime`.

### Taxonomy in a separate file (`taxonomy.conf`)

You can keep your taxonomy in its own file, `~/.config/logklerk/taxonomy.conf`, with `[taxonomy]` on the first line:

```ini
[taxonomy]
yt="YouTube"
read="Reading"
```

Both files are read together, so keys from `lk.conf` and `taxonomy.conf` are all available. If the same key is in both, the one in `lk.conf` wins, because `lkset` only edits `lk.conf`. The file is optional.

### Startup banner

In interactive mode on a terminal, LogKlerk prints `banner.txt` (embedded into the binary at build time) and info lines such as:

```text
| LogKlerk (LK) Assembly Binary (.logk) v0.1.1 |
```

Turn it off with `LK_BANNER="false"` in `[settings]`. It is never printed for one-shot (`lk <text>`) or piped use.

## 📖 Usage

```bash
lk --version                      # Version + active modules
lk                                # Interactive mode (exit, quit, or Ctrl-D to quit)
lk <key> <text...>                # Log with context from [taxonomy]
lk lkc [all|filter] [asc|desc] [-csv|-tsv|-md]   # Read logs (default: today, local time)
lk lks <newest|oldest> [period] [filter...] [-csv|-tsv|-md]   # Search logs (short: lk lksn / lk lkso)
lk lkset taxonomy key="Value"     # Add or change a taxonomy entry in lk.conf
lk lkloader list|refresh|<mod>    # Manage compiled-in modules
lk <command...>                   # Run a Linux command and log it as "bash"
```

### Interactive Mode

| You type | What happens | Logged as |
| --- | --- | --- |
| Plain text (`buy milk tomorrow`) | Logged only, nothing runs | `none,"","buy milk tomorrow"` |
| A command or alias (`ls -la`, `hello`) | Runs in `bash` **and** is logged | `bash,"ls","ls -la"` |
| `cd ~/proj` | Built-in `cd`, changes the working directory | `bash,"cd","cd ~/proj"` |
| `clear` | Clears the screen (+ banner if `LK_KEEP_BANNER="true"`) | `lk,"commands","clear"` |
| `gg` (a taxonomy key alone) | Enters that context; the prompt becomes `lk [[Googling]] >` | `lk,"lktags","gg"` |
| `gg what is linux` | Logs one line under that key, without switching mode | `gg,"Googling","what is linux"` |
| Text or a command while in a taxonomy mode (`ls`, `vi`, `git status`, ...) | A real command runs **and** is logged under the active key; other text is only logged | `gg,"Googling","..."` |
| `lk` while in a taxonomy mode | Leaves the mode | `lk,"lktags","lk"` |
| `lkc ...`, `lks ...`, `lkset taxonomy ...`, `lkloader ...` | Runs the built-in reader / search / taxonomy / module manager | `lk,"commands","lkc ..."` |
| `exit` / `quit` / Ctrl-D | Leaves interactive mode | `lk,"commands","exit"` |

Reserved words that cannot be used as taxonomy keys: `lk`, `lkc`, `lks`, `lksn`, `lkso`, `lkset`, `lkloader`, `clear`, `cd`, `exit`, `quit`.

> **Heads up:** in a taxonomy mode a line is run whenever its first word is a command. A note such as `cat videos are funny` would execute `cat`. Start the line with a word that is not a command, or leave the mode with `lk`.

> **Aliases** from `~/.bashrc` are loaded through `bash -i`, which is only used when stdin is a TTY. In piped (non-TTY) use, commands and `~/.profile` still work but `~/.bashrc` aliases do not. One-shot CLI mode (`lk ls -la`) passes the arguments straight to `sh` and does not expand aliases.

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
- Repainting is single-row: a line longer than the terminal width is not repainted across rows.
- If raw mode cannot be enabled, or input is piped, LogKlerk falls back to the plain line reader.

### Managing Modules with `lkloader`

```bash
lkloader list             # Show all compiled-in modules, versions, and enabled state
lkloader refresh          # Reload lk.conf (+ other *.conf) and show the list
lkloader lkc false        # Disable lkc (writes LK_LOADER_LKC="false" to lk.conf)
lkloader lkc true         # Enable lkc
lkloader lkc check        # Print true / false
```

`lkloader` itself is a core module and cannot be disabled.

### Reading with `lkc`

`lkc` reads every `.logk`, `.csv`, `.md` and `.bin` file in `LK_DIR` and lists the rows of one period, file by file.

```bash
lkc                      # Today's rows (local time)
lkc all                  # Every row of every file
lkc 2026                 # A year             (YYYY)
lkc 202611               # A month            (YYYYMM)
lkc 20261128             # A day              (YYYYMMDD)
lkc 2026112814           # An hour            (up to YYYYMMDDhhmmss)
lkc 20261101-20261128    # An inclusive range (from-to)
lkc 20261128 desc        # Newest file first (default: asc)
lkc all -tsv             # Output as TSV (-csv is the default, -md for a Markdown outline)
```

`all` cannot be combined with a date filter. Filters are prefix matches against the timestamp.

### Searching with `lks`

`lks` searches **all** log files (or only one period) for rows that contain every filter you give. A filter can match any column (date, tags, context or activity) and is case-insensitive.

```text
lks newest|oldest [period] [filter ...] [-csv|-tsv|-md]
lksn  = lks newest
lkso  = lks oldest
```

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

**Output:** matching rows are printed from older to newer, so the **newest row is right above your input line**. A summary line comes first:

```text
[!] lks newest: last 3 of 12 matches
```

`LK_SEARCH_LIMIT` (default `100`, `0` = no limit) caps the number of rows: `newest` keeps the **last** N matches, `oldest` keeps the **first** N.

**Good to know:**

- Rows written by LogKlerk's own commands (tag `lk`: `lkc`, `lks`, `exit`, mode switches) are skipped, so a search never finds itself.
- From the shell (`lk lksn ...`) the shell removes your quotes. Write `lk lksn '"vi"' '".md"'`, or run the search inside the `lk` prompt.
- Unquoted filters are read as one phrase, so `lksn vi .md` searches for `vi .md`, not for the two words separately.

### Data Layout & Format

Each session is one file in `LK_DIR`, named from `LK_NAME_FORMAT` + the session extension:

```text
~/.local/share/logklerk/
├── 20261128162600.logk
├── 20261128170512.logk
└── 20261128170512_1.logk     # second run in the same second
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

### LOGK v3 format

A `.logk` file starts with a 64-byte header, followed by append-only records. Every entry is one `write()`.

**Header** (`LOGKLERK\x03\x00`):

| Offset | Field |
| --- | --- |
| `+0` | `"LOGKLERK"` |
| `+8` | version `3, 0` |
| `+12` | META_DATE (packed year/month/day) |
| `+16` | `BASE_TS`: `u32 YYYYMMDD` of the session start |
| `+40` | data offset (`64`) |
| `+56` | codec `3` |

**Records:**

| Record | Bytes |
| --- | --- |
| normal | `tag_id u8 (0..253)` · `HHMMSS u24 LE` (decimal, `0..235959`) · `varint ctx_len` · `varint act_len` · context 6-bit bytes · activity 6-bit bytes |
| date-sync | `0xFE` · `u32 LE YYYYMMDD` (written again whenever the local date changes, so date filters can skip whole days) |
| tag-def | `0xFF` · `id u8` · `varint len` · tag 6-bit bytes (defines or re-defines a dictionary id; ids are reused round-robin after 254 tags) |

**6-bit text**: 62 symbols `" etaoinshrdlcumwfgypbvkjxqz" "ETAOINSHRDLCUMFPB" "012345678" ".,-_/:'()"`; code `62` = escape followed by one raw byte; code `63` is never emitted (the all-ones padding of the last byte, where the decoder stops). There are no end tokens, because lengths are stored. Upper-case `G J K Q V W X Y Z` and the digit `9` go through the escape (14 bits each).

> A damaged record ends decoding of that file (earlier rows are kept): v3 has no sync frames or guards.

v1 and v2 `.logk` files (and `.bin`, `.csv`, `.md`) remain readable by `lkc` and `lks`; new sessions are always written in the format selected by `LK_DEFAULT_EXTENSION`.

### Upgrading from v0.1.0

v0.1.1 only adds the [line editor](#line-editor). Rebuild with `make`; log format, `lk.conf` and modules are unchanged and no config changes are needed.

### Upgrading from v0.0.6

v0.1.0 also includes the changes of the former v0.0.7 to v0.0.9.

- Rebuild with `make` (the source moved to `src/core`, `src/config`, `src/modules`).
- Default format is now binary `.logk` (v3), written **one file per session**. To keep CSV: `LK_DEFAULT_EXTENSION="csv"` (the old `LK_DEFAULT_FORMAT` is still accepted).
- `LK_NAME_FORMAT` now defaults to `YYYYMMDDhhmmss`. Old `YYYYMMDD.csv` files stay in `LK_DIR` and are still read by `lkc` / `lks`.
- No config changes are required; unknown or missing keys fall back to their defaults.

---

# 🔄 Migrating Between Versions

The Rust and Shell versions both write plain Markdown files in the same `YYYY/YYYY-MM/YYYY-MM-DD.md` layout, so the Rust version is designed to read an existing shell vault.

1. **Back up first**: copy your vault directory somewhere safe.
2. Point the Rust version at your existing data in `lk.conf`:

   ```bash
   lkconf LK_DIR="$HOME/.local/share/logklerk"
   ```

3. Open a few days with `lkc <date>` and confirm they look right before relying on it.

Config files, tags and commands are **not** shared across versions: re-create your aliases with `lkset` / `lkfiles` in the Rust version, or in `lk.conf` for the Assembly version.

---

## 📄 License

This project is licensed under the MIT License. Feel free to fork, modify and improve!

