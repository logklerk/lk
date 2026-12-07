# LogKlerk [lk] Assembly LOGK-v4 Binary v0.3.2

Release tag: `assembly-v0.3.2` · builds on v0.3.1 · no format changes (LOGK v4, SD rev 1 and `.lkcrypt` v6 are unchanged)

v0.3.2 adds the **`lkstat`** analytics module, makes the terminal UI easier to read, and makes `lkmerge` about
**10x faster**.

## New

### `lkstat`: analytics engine

```text
lkstat               lifetime of every log in LK_DIR
lkstat 2026          one year   (growth bars per month)
lkstat 202611        one month  (growth bars per day + consistency rate)
lkstat 20261111      one day
```

Five sections, laid out like the reference output: **1. Universal Origin & Scale** (genesis, scope share of the
vault, active days), a **Pure Cognitive Growth Matrix** (manual words per year / month / day as `#` bars),
**2. Lexical & Verbosity** (manual vs auto words, pure / alphanumeric / piped / symbol breakdown, average
verbosity), **3. Conceptual Dominance** (top contexts and top taxonomies), **4. Local Bests** (most verbose day,
average activity, largest log file), **5. Behavioral Metrics** (peak hour, persona, and for a month the
consistency rate).

- Plugs into the rest like any module: `LK_MODULE`, `lkloader lkstat false|true`, reserved command word,
  works inside the `lk` prompt and from the shell (`lk lkstat 2026`).
- Reads `.logk` (v1-v4), `.bin`, `.csv` and `.md` through the same decoders as `lkc`. `.lkcrypt` files are skipped
  (no passphrase prompt).
- Definitions are documented in the README. In short: a word is a whitespace-separated token of the activity;
  *Manual Typed* = rows whose tag is not `lk`; *Auto-Generated* = rows tagged `lk`; top contexts ignore `lk` and
  `bash` rows; top taxonomies are the tag column.
- Verified against an independent Python implementation of the same definitions on a 6,000-row, 46-file vault:
  words, manual / auto, all four lexical classes, average verbosity, active days, percentages, top tags and
  contexts, most verbose day, peak hour and largest file match for lifetime, year, month and day scopes.

## Improved

### UX / UI

- **Newest first by default.** `lkc` now lists newest first (`asc` gives the old oldest-first order). `lks` with no
  direction word searches newest first (`lks git add` = `lksn git add`); `desc` / `asc` are accepted too, and
  `lksn` / `lkso` are unchanged.
- **Time moved from the banner to the prompt.**
  `| TIME: 130409 | Source: /root/.config/logklerk/lk.conf |` is now `| Source: /root/.config/logklerk/lk.conf |`,
  and the prompt shows when the line is being written:
  `lk [[com]] >` → `lk [[com]] 20261205130709 >` (`lk 20261205130709 >` outside a taxonomy mode). The stamp is
  taken once per prompt, so repainting while you type does not change it. The wrap calculation of the line editor
  accounts for the longer prompt.
- **Separator line** between the history and the line being typed:

  ```text
  [>] 20261205130709,lk,"commands","lkc"
  -------------------------------------------
  lk [[com]] 20261205130709 >
  ```

  It is dim on a colour terminal, never wider than the terminal, and a bare Enter only redraws the prompt (no
  extra rule).

### Speed

- **`lkmerge` (and `lkconvert ... logk`, `lke` on binary logs) is about 10x faster.** Profiling showed 96% of the
  time inside the v4 writer's Standard Dictionary matcher, which compared every one of its 776 text entries at
  every byte of every string. It now uses a first-byte index built once (same longest-match, lowest-id rule), so
  the output is **byte-for-byte identical** to v0.3.1. 25,000 rows: 1.08 s → 0.105 s; 220,000 rows across 9 files:
  8.5 s → 0.9 s.
- **De-duplication is linear time.** The v0.3.1 pass compared every row with the kept rows of the same second
  (quadratic for large same-second runs: 20,000 rows in one second took 2.6 s). It now uses a hash table of kept
  rows and still compares the full row (second, tag, context, activity) on a hash hit: same results, 0.1 s for the
  same input.

## Fixed

- `lkconvert` no longer inherits the newest-first / oldest-first order of a previous `lkc` or `lks` in the same
  session: converted files are always written oldest first.

## Upgrading from v0.3.1

1. Rebuild (`sh tools/build.sh` or `make`). New file `src/modules/lkstat.asm`: regenerate `src/modules.inc` with
   `scripts/genmods.sh` (the zip already contains an updated `modules.inc`).
2. Nothing to migrate. Existing logs, `lk.conf` and `.lkcrypt` files keep working, and written files are identical
   to v0.3.1.
3. `lkc` order changed (add `asc` for the old order). The prompt now carries a time stamp.
4. `lkstat` is a reserved word: rename a taxonomy key with that name.

## Verification

- `lkstat`: compared with a Python reference (see above); bad arguments (`20x5`, `1969`) print usage, an empty
  scope prints `no entries in this scope`, `lkloader lkstat false` disables it.
- Speed: `lkmerge` output compared byte for byte with the v0.3.1 build on the same input; 0 `undef` rows in a
  220,000-row merge; `lkconvert` dedupe (6 → 4 rows), `lke` on a live file and the `⟨undef:…⟩` regression still pass.
- Terminal: pty-driven checks of the new prompt, wrapped editing with the longer prompt (exact-margin cases),
  bare Enter, separator on a 30-column terminal, banner without `TIME:`.
- `lk lkcrypt selftest` passes.

## Suggested git workflow

```text
git commit -m "asm: lkc/lks newest first by default (asc/desc), lkconvert always writes oldest first"
git commit -m "asm: prompt shows YYYYMMDDhhmmss, drop TIME from banner, add separator rule"
git commit -m "asm: index SD text entries by first byte (lkmerge ~10x faster, identical output)"
git commit -m "asm: linear-time hash dedupe in mrg_dedupe"
git commit -m "asm: add lkstat analytics module (global/year/month/day scopes)"
git commit -m "asm: bump to v0.3.2, update README, add CHANGES-0.3.2"
git tag -a assembly-v0.3.2 -m "LogKlerk Assembly v0.3.2: lkstat analytics, newest-first lkc/lks, time in prompt, faster lkmerge"
```
