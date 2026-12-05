# LogKlerk Assembly v0.3.1

Release tag: `assembly-v0.3.1` · builds on v0.3.0 · no format changes (LOGK v4, SD rev 1 and `.lkcrypt` v6 are unchanged)

v0.3.1 is a fix-and-polish release. `lke` can now edit any log file, the line editor no longer multiplies long
wrapped input, the context column is green, duplicate rows are really removed, and the `⟨undef:…⟩` bug is gone.

## Highlights

- **`lke <file>`** edits **any** log file, including `unified.logk` (e.g. `lke /srv/logk/LOGK-v4.3/unified.logk`).
- **Long input no longer multiplies.** The line editor repaints across wrapped terminal rows.
- **Context is green** by default; `lkc` / `lks` `-tsv` and `-md` now use the same four column colours as `-csv`.
- **Exact duplicates are dropped** by `lkmerge`, `lkconvert` (and before `lkcrypt` conversions), inside one file or across files.
- **`⟨undef:…⟩` rows fixed.** Converted / merged / period files no longer contain unresolvable dictionary pointers.

## New

### `lke <file>`: edit any log file

```text
lke conf | taxonomy | <file>
```

- `<file>` can be an absolute path, `~/...`, a path relative to the current directory, or a bare name inside
  `LK_DIR` (the `.logk` extension may be left out): `lke /srv/logk/LOGK-v4.3/unified.logk`, `lke unified`.
- **Binary logs** (`.logk` v1-v4, `.bin`): decoded to a temporary CSV (`date,tags,context,activity`, mode `0600`,
  next to the file), opened in `$VISUAL` / `$EDITOR` (fallback `vi`), then re-encoded as **LOGK v4**. Rows are
  sorted by time and rows identical down to the second (same tag, context, activity) are collapsed.
- The previous file is kept as `<file>.lke.bak`. If the editor leaves the text unchanged, the file is not touched.
  If the edited text has no usable rows, or writing fails, the original is kept or restored.
- **Live session file:** with `LK_CREATION_STYLE="unified"` your own session holds `unified.logk` open. `lke`
  finishes and releases it, rewrites it, and the session re-opens it on the next logged row, so nothing
  logged afterwards is lost. A file held by **another** running `lk` is refused.
- Editing a v1/v2 `.logk` converts it to v4 (the summary says "saved ... as LOGK v4").
- Text files (`.csv`, `.md`, `.tsv`, anything non-binary) open directly in the editor. `.lkcrypt` files are
  refused: decrypt first with `lkcrypt dec`.

### `lkconvert -n`

Keeps duplicate rows (the new default is to collapse them, like `lkmerge`).

## Changed

- **Default context colour: purple → green** (`LK_COLOR_CONTEXT`). A value you already set in `lk.conf` still wins.
- **`lkc` / `lks` `-tsv` and `-md` are coloured** on a terminal (date orange, tags yellow, context green,
  activity grey), like `-csv`. Output that is piped, redirected or written by `lkconvert`, or any run with
  `NO_COLOR` set, stays plain.
- **Duplicate rule is stricter and simpler.** A row is a duplicate when an earlier row has the same second, tag,
  context and activity (byte for byte), **wherever it comes from**: another file or the same file. Rows that
  differ in even one second, or at the end of a very long line, are different rows.
  - `lkmerge`: previously identical rows inside one file were all kept and same-second runs longer than 512 rows
    were never checked. Both are fixed. `-n` still keeps everything.
  - `lkconvert`: previously never de-duplicated. Now `logk`, `csv`, `md` and `tsv` output are sorted by time and
    de-duplicated; converting to `lkcrypt` de-duplicates first when needed. The summary line reports
    `(N rows, M duplicate rows dropped)`.
  - Plain `lkcrypt enc` still encrypts the file byte for byte (decrypting returns exactly what you put in).
- `lkmerge` refusing the live file now explains how to avoid it (`LK_MERGE_NAME` other than `unified`, or `-d`).
- Version strings: `lk --version` and the banner report `v0.3.1`; `lke` module `0.2.0`, `lkconvert` / `lkmerge`
  modules `0.1.1`.

## Fixed

- **Text multiplying in the line editor.** Repainting was single-row (`\r` + prompt + buffer), so once the input
  wrapped past the terminal width every repaint (insert in the middle, backspace, arrows, history, `Ctrl+L`)
  printed another copy. The editor now reads the terminal width (`TIOCGWINSZ`), tracks the cursor row, climbs to
  the first row, repaints, clears to the end of the screen (`ESC[J`) and places the cursor. Handled: exact-margin
  lengths (deferred-wrap state), Enter with the cursor mid-line, resizes between repaints, UTF-8 characters split
  across reads. Known limit: wide CJK / emoji glyphs count as one column.
- **`,?,"⟨undef:675be0d22fc1⟩"` rows.** The v4 writer's dictionary table was never cleared when a new file was
  started. If the session had already logged a custom context (for example `gg`), a later `lkconvert`, `lkmerge`
  or newly opened period file could emit bare content-addressed pointers whose `DEF` was not in the new file, and
  the reader printed `⟨undef:…⟩`. The table is now cleared for every new file and every append session.
  Reproduced before the fix (6 undef rows per converted file) and verified at 0 after.
- Duplicates surviving `lkconvert`, `lkmerge` and `lkcrypt` conversions (see above).

## Upgrading from v0.3.0

1. Rebuild (`sh tools/build.sh` or `make`). There are no new files; changed files are `core/lineedit.asm`,
   `core/lkio.asm`, `core/logk4w.asm`, `core/style.asm`, `core/output.asm`, `core/state.inc`, `config/theme.inc`,
   `config/ui.inc`, `modules/lke.asm`, `modules/lkc.asm`, `modules/lkconvert.asm`, `modules/lkmerge.asm`.
2. Nothing to migrate. Existing logs, `lk.conf` and `.lkcrypt` files keep working.
3. Logs already written with `⟨undef:…⟩` rows cannot be recovered from the stray pointer: the original text was
   never stored. Rows converted from the **source** (csv / md / the original session files) with v0.3.1 come out
   correct; use `lke` to fix individual rows by hand.
4. If you want the old purple context, set `LK_COLOR_CONTEXT="purple"` in `lk.conf`.

## Verification

- Line editor: 4-row wrapped input with insert / backspace / Home / End / arrows, exact-margin cases (35, 36, 37, 76,
  77 columns of text at width 40), Enter at an exact margin, driven through a pty with a screen emulator.
- Colours: ANSI sequences checked on a pty for `-csv`, `-tsv`, `-md` and `lks -md`; piped output has no escapes.
- Dedupe: 6 input rows (2 exact duplicates, 1 one-second difference, 1 long row differing at the last character)
  → 4 rows for logk / csv / md / tsv / lkcrypt targets; two identical files merged → 4 rows; `-n` keeps all 12.
- `undef`: custom context logged in the REPL, then `lkconvert` → 0 `undef` rows (was 6 per file); unified file
  appended across many one-shot sessions → 0.
- `lke`: scripted editor on a live `unified.logk` (rename, delete, add, duplicate), no-change editor, name without
  path, direct text file, missing file, encrypted file, rows logged after the edit.
- `lk lkcrypt selftest` passes.

## Suggested git workflow

```text
git commit -m "asm: fix line editor repaint across wrapped rows"
git commit -m "asm: reset v4 writer dictionary per file (fixes <undef:...> rows)"
git commit -m "asm: drop rows identical to the second in lkmerge/lkconvert, add lkconvert -n"
git commit -m "asm: lke edits any log file (binary logk via temp csv, live unified.logk safe)"
git commit -m "asm: green context colour; colour -tsv and -md output"
git commit -m "asm: bump to v0.3.1, update README and changelog"
git tag -a assembly-v0.3.1 -m "LogKlerk Assembly v0.3.1: lke for any log file, wrapped-line editor fix, undef fix, exact-row dedupe, green context"
```
