# LogKlerk (`logklerk` / `lk`)

[![Crates.io](https://img.shields.io/crates/v/logklerk.svg)](https://crates.io/crates/logklerk)
[![License: MIT](https://img.shields.io/badge/License-MIT-orange.svg)](https://opensource.org/licenses/MIT)

> *"Just Open Terminal, Type, Enter, Forget Brutal"*

**LogKlerk** is a zero-dependency, single-binary terminal journaling, timestamp logger, and personal analytics engine written in pure Rust (`std` + `libc` FFI). Every entry is stored in plain, future-proof Markdown files organized chronologically (`YYYY/YYYY-MM/YYYY-MM-DD.md`).

---

## Installation

Install directly from [crates.io](https://crates.io/crates/logklerk):

```bash
cargo install logklerk
```

This installs **two equivalent binaries** into `~/.cargo/bin/`:
- `lk` — primary short command for fast daily logging
- `logklerk` — full-name fallback binary (`default-run = "logklerk"`) if `lk` collides with another tool on your system

---

## What's New in `v0.0.4`

- **Dual Binary Entrypoints (`lk` & `logklerk`)**: Ships both `lk` and `logklerk` binaries (`default-run = "logklerk"` in `Cargo.toml`) as identical entrypoints so `logklerk` works seamlessly as a drop-in fallback when `lk` is already claimed by another installed program.
- **Bash/Readline-Style Line Editor in LKI**: Replaced basic canonical line reading with a zero-dependency `termios` raw-mode line editor supporting:
  - `Up` / `Down` arrows — recall and cycle through session command history
  - `Left` / `Right` arrows — move cursor per Unicode character
  - `Ctrl+Left` / `Ctrl+Right` (and `Alt+B` / `Alt+F`) — jump backward/forward by word
  - `Ctrl+A` / `Home` & `Ctrl+E` / `End` — jump to start or end of the input line
  - `Ctrl+U` / `Ctrl+K` / `Ctrl+W` — kill to start of line, kill to end of line, or delete previous word
  - `Ctrl+L` — clear screen and redraw the LKI banner
- **Custom Shell RC Alias & Function Execution**: Interactive Mode (`lki`) now probes and executes user-defined aliases and functions from `.bashrc`, `.zshrc`, `.dashrc`, and `config.fish` natively while keeping `PWD` synchronized.

---

## Quick Start

```bash
# Enter Interactive Mode (Hybrid Shell + Journaling TUI)
lk
# or via the fallback binary:
logklerk

# Instant one-line timestamped log
lk "Refactored the line editor to use raw termios"

# Log with a built-in taxonomy tag
lk @todo "Publish v0.0.4 to crates.io"
lk @ideas "Add weekly digest export"

# Read today's chronological log
lkc

# Summarize an hour block, day, month, or year
lksum 14 "Implemented raw-mode cursor navigation"
lksum 20260422 "Shipped LogKlerk v0.0.4"
```

### Shell Integration (`cd` Persistence)

Add the following to your `~/.bashrc` or `~/.zshrc` so `cd` commands executed inside LKI persist in your parent shell after exiting:

```bash
eval "$(logklerk --init)"
```

For **Fish** (`~/.config/fish/config.fish`):

```fish
logklerk --init fish | source
```

---

## Built-in Commands & Modules

| Category | Commands | Description |
| :--- | :--- | :--- |
| **Core & TUI** | `lk`, `logklerk`, `lki`, `lk -e`, `lk -c`, `lk -v` | Instant logging, Interactive Mode, edit today's log, view config |
| **Taxonomy & Notes** | `lkset`, `lkfiles`, `lknote`, `lk tags`, `lk -install` | Custom `[[Tag]]` aliases, exclusive folders, quick Markdown notes |
| **Summaries & Plans** | `lksum`, `lkplan` | Hourly, daily, monthly, and yearly summaries & `![PLAN]!` blocks |
| **Readers** | `lkc`, `lkcd`, `lkch`, `lkcm`, `lkcy` | Chronological log & timeline readers |
| **Search & Analytics** | `lks`, `lksort`, `lkstat`, `lkrank`, `lkchart` | Full-vault search, dashboard sorting, quantum metrics, frequency ranker |
| **Deep Telemetry** | `lkword`, `lkwords`, `lkdiversity`, `lkyaml`, `lkweight`, `lkdistraction` | Lexical diversity (RTTR/TTR), YAML telemetry, karmic scoring |
| **Chronometrics** | `lkvoid`, `lkhour`, `lkminute`, `lksecond` | Temporal silence (void) & second/minute/hour retention analysis |
| **Maintenance** | `lkv`, `lkconf`, `lkspace`, `lksnap` | `$EDITOR` launcher, config editor, YAML frontmatter injector, hard-link backups |

---

## Configuration & Vault Location

- **Default Vault Directory**: `~/lk/` (`YYYY/YYYY-MM/YYYY-MM-DD.md`)
- **Configuration File**: `~/.config/lk/experimental/v0.0.4/lk.conf`
- **Custom Taxonomy File**: `~/.config/lk/experimental/v0.0.4/modules/context.sh`

---

## License

MIT License — see [LICENSE](https://github.com/regawaras/lk/blob/main/LICENSE) for details.