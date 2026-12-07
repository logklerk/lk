# Mutable state.
        .section .data
        .balign 8
fd:         .quad -1
tail_lines: .quad 3
lkset_tail: .quad 3
lks_cfg_limit: .quad 100
cli_flag:   .quad 0
out_fd:     .quad 1
exit_code:  .quad 0
color_on:   .quad 0

# =====================================================================
        .section .bss
        .macro BSS name, size, al=16
        .balign \al
\name:  .skip ((\size)+15)&-16
        .endm

        .balign 16                          # --- group 1: hot startup vars ---
argc:       .skip 8
argv_ptr:   .skip 8
envp_ptr:   .skip 8
home_ptr:   .skip 8
dir_ptr:    .skip 8
dir_len:    .skip 8
name_fmt_ptr: .skip 8
raw_ext_ptr:.skip 8
fmt_ext_ptr:.skip 8
ext_ptr:    .skip 8
wr_mode:.skip 8
banner_ptr: .skip 8
tax_lk_count:.skip 8
tax_count:  .skip 8
in_pos:     .skip 8
in_len:     .skip 8
out_pos:    .skip 8
wstatus:    .skip 8
last_status:.skip 8
line_trunc: .skip 8
h_toklen:   .skip 8
h_savech:   .skip 8
h_ctx:      .skip 8
h_entry:    .skip 8
pr_fend:    .skip 8
pr_dim:     .skip 8
out_tty:    .skip 8
cfg_autoclear: .skip 8
cfg_keepban:   .skip 8
cfg_clrscroll: .skip 8
cfg_dimhist:   .skip 8
cfg_logkver:   .skip 8
cfg_lknum:     .skip 8
cfg_style_ptr: .skip 8
cfg_merge_ptr: .skip 8
cfg_style:     .skip 8        # 0 session 1 hourly 2 daily 3 monthly 4 yearly 5 unified
eff_fmt_ptr:   .skip 8        # name format actually used for session files
merge_name_ptr:.skip 8
eo_exist:      .skip 8
lkl_count:  .skip 8
lkl_xloaded:.skip 8
lkl_eused:  .skip 8
tz_loaded:  .skip 8
tz_ok:      .skip 8
tz_timecnt: .skip 8
tz_typecnt: .skip 8
tz_tsz:     .skip 8
tz_times:   .skip 8
tz_idx:     .skip 8
tz_tt:      .skip 8
probe_pid:  .skip 8
probe_res:  .skip 8
probe_mode: .skip 8
pipefds:    .skip 8
is_tty:     .skip 8
chbuf:      .skip 8
ks_elen:    .skip 8
ks_rawlen:  .skip 8
ks_repls:   .skip 8
ks_reple:   .skip 8
ks_inspos:  .skip 8
ks_keyfound:.skip 8
ks_taxfound:.skip 8
ks_hdr:     .skip 8
ee_retry:   .skip 8        # reseed attempts in emit_entry
name_seq:   .skip 8        # collision counter for the session file name
sess_mode:  .skip 8        # writer mode of the open session file: 0 logk 1 csv 2 md
md_last_date:.skip 8       # last YYYYMMDD written to the .md session
md_last_hh: .skip 8        # last hour (2 ASCII digits) written, 0 = none
le_len:     .skip 8        # line editor: bytes in linebuf
le_cur:     .skip 8        # line editor: cursor byte offset
le_nav:     .skip 8        # line editor: history position (0 = live line)
le_row:     .skip 8        # line editor: screen row (0 = first row of the input) the cursor is on
le_w:       .skip 8        # line editor: terminal width in columns
hist_cnt:   .skip 8        # line editor: total lines ever stored
        BSS col_ptr,    32
        BSS color_sgr,  32
        BSS ext_buf,    24
        BSS tsbuf,      32
        BSS pr_tsbuf,   24
        BSS termios,    64
        BSS le_tio0,    64          # saved (cooked) termios
        BSS le_tio1,    64          # raw termios
        BSS le_tmp,     16
        BSS pstamp,     16          # time shown in the prompt
        BSS le_ws,      8           # struct winsize
        BSS mode_key,   64
        BSS cmdctx,     64
        BSS curname,    128
        BSS logk_hdr,   64
        BSS tail_rec,   64
        BSS main_stat,  144
        BSS lkl_keys,   8*LKL_MAX
        BSS lkl_vals,   8*LKL_MAX
        BSS lkl_keybuf, 64
        BSS tl_s,       8*32
        BSS tl_e,       8*32
        BSS tax_keys,   8*TAX_MAX
        BSS tax_vals,   8*TAX_MAX
        BSS lkl_store,  LKL_STORE

        BSS confpath,   PATHMAX             # --- group 2: startup buffers ---
        BSS tmppath,    PATHMAX
        BSS taxpath,    PATHMAX
        BSS pathbuf,    PATHMAX
        BSS confbuf,    CONFMAX+1
        BSS taxbuf,     CONFMAX+2
        BSS inbuf,      INBUF_SZ
        BSS linebuf,    LINEMAX+1
        BSS actbuf,     ACTMAX+1
        BSS entrybuf,   ENTRYMAX
        BSS pbuf2,      PATHMAX

        BSS exec_argv,  8*72                # --- group 3: large lazy buffers ---
        BSS rawbuf,     CONFMAX+2
        BSS newbuf,     NEWMAX+16
        BSS tzbuf,      TZMAX+16
        BSS tailbuf,    TAILWIN
        BSS fileptrs,   8*MAXFILES
        BSS le_stash,   LINEMAX+1
        BSS hist_buf,   HIST_MAX*(LINEMAX+1)
        BSS dirbuf,     DIRSZ, 64
        BSS outbuf,     OUTSZ, 64


