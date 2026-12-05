# Changes (on top of v0.3.1)

1. lke <file>: edits ANY log file (e.g. /srv/logk/LOGK-v4.3/unified.logk, a bare name in LK_DIR, .logk optional).
   Binary .logk/LKBIN -> temp CSV -> $VISUAL/$EDITOR -> re-encoded as LOGK v4 (sorted, exact duplicates collapsed),
   previous file kept as <file>.lke.bak.  The live unified session file is released and re-opened automatically;
   a file held by another lk session is refused.  csv/md/tsv/other text files open directly.
2. Line editor: multi-row repaint (terminal width via TIOCGWINSZ, row tracking, ESC[J).  Fixes text multiplying
   once the input wraps past the terminal width.
3. Context column default colour: purple -> green (theme.inc).  lkc/lks -tsv and -md now use the same four column
   colours as -csv (date/tags/context/activity), only on a tty and when NO_COLOR is unset.
4. Duplicates: mrg_dedupe now drops any row identical down to the second + tag + context + activity, within one
   file or across files (no 512-row run limit).  Applied by lkmerge (unless -n), and now also by lkconvert
   (logk, csv, md, tsv, and de-duplicated before lkcrypt); lkconvert gained -n to keep duplicates.
5. <undef:...> bug: the v4 writer dictionary (v4w_tab) was never cleared when a new file started, so lkconvert /
   lkmerge / a new period file run from a session that had already logged a custom context emitted pointers
   whose definition was missing from the new file.  v4w_reset() now clears it for every new file / reopen.
