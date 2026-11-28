# =====================================================================
#  LogKlerk (LK) Assembly CSV Version  v0.0.3        src/main.asm
#  x86-64 Linux | GNU as (Intel syntax) | no libc, raw syscalls only
#
#  Layout
#      src/common.inc        shared constants + macros
#      src/main.asm          core: config, logging, interactive mode, lkset
#      src/modules/lkc.asm   the "lkc" log reader (exports cmd_lkc)
#
#  Build (from the project root)
#      mkdir -p build
#      as --64 -g -I src src/main.asm        -o build/main.o
#      as --64 -g -I src src/modules/lkc.asm -o build/lkc.o
#      ld -z noexecstack -z relro -z now -o build/lk build/main.o build/lkc.o
#
#  INTERNAL REGISTER CONVENTION (same as System V AMD64)
#      arguments    : rdi, rsi, rdx, rcx, r8, r9
#      return value : rax
#      callee-saved : rbx, rbp, r12-r15 (a function that uses them MUST
#                     push/pop them)
#      caller-saved : rax, rcx, rdx, rsi, rdi, r8-r11 (a function may
#                     destroy them)
#      `syscall` itself destroys rax (result), rcx and r11 only.
#      Every function lists its "CLOBBER" set = caller-saved registers
#      it destroys.
#
#  Stack: no recursion, no arrays on the stack.  Every buffer lives in
#  .bss with a fixed size and every write is checked against its limit.
# =====================================================================
        .intel_syntax noprefix
        .include "common.inc"

# ---------- symbols used by src/modules/*.asm ----------
        .globl _start
        .globl write_all, strlen, streq, bcopy_z, skip_ws, fmt_time
        .globl out_flush, out_bytes, out_cstr, out_ch, print_row
        .globl pathbuf, dir_len, ext_ptr

# ---------- limits private to main.asm ----------
        .equ LINEMAX,   2047        # max bytes of one interactive input line
        .equ ACTMAX,    2047        # max bytes of the activity built from argv
        .equ ENTRYMAX,  8192        # one CSV row
        .equ PATH_RESERVE, 160      # room kept after LK_DIR for the file name
        .equ CONFMAX,   16383       # larger configs are truncated on read
        .equ NEWMAX,    17408       # rewritten config (CONFMAX + one entry)
        .equ INBUF_SZ,  4096
        .equ OUTSZ,     65536       # buffered stdout
        .equ TAILWIN,   65536       # bytes read from the end of the log by show_tail
        .equ TAX_MAX,   32          # max taxonomy entries
        .equ NOT_A_COMMAND, 199     # exit status the shell wrapper uses for "first word is not a command"
        .equ FW_MAX,    255         # longest first word handed to the shell wrapper

# =====================================================================
        .section .rodata
# Used only when lk.conf is missing/empty, and as the base text that
# "lkset" extends when no config file exists yet.
default_conf:
        .ascii "[settings]\n"
        .ascii "LK_DIR=\"$HOME/.local/share/logklerk/\"\n"
        .ascii "LK_NAME_FORMAT=\"YYYYMMDD\"\n"
        .ascii "LK_DEFAULT_FORMAT=\".csv\"\n"
        .ascii "LK_TAIL_LINES=\"3\"\n"
        .ascii "LKSET_TAIL_LINES=\"3\"\n"
        .ascii "LK_SHELL_ARGS=\"-ic\"\n"
        .ascii "[taxonomy]\n"
        .ascii "gg=\"Googling\"\n"
        .ascii "gam=\"Google AI Mode\"\n"
        .ascii "claude=\"Claude\"\n"
        .ascii "soy=\"Search on Youtube\"\n"
        .ascii "diary=\"Diary\"\n"
        .asciz "com=\"Commentary\"\n"

s_home_eq:      .asciz "HOME="
s_shell_eq:     .asciz "SHELL="
s_nocolor_eq:   .asciz "NO_COLOR="
s_homevar:      .asciz "$HOME"
s_conf_suffix:  .asciz "/.config/logklerk/lk.conf"
s_tmp_ext:      .asciz ".tmp"
s_default_dir:  .asciz "$HOME/.local/share/logklerk/"
s_def_namefmt:  .asciz "YYYYMMDD"
s_def_ext:      .asciz ".csv"
s_def_shargs:   .asciz "-ic"
s_sec_settings: .asciz "[settings]"
s_sec_taxonomy: .asciz "[taxonomy]"
s_taxhdr_nl:    .ascii "[taxonomy]\n"
        .equ s_taxhdr_nl_len, . - s_taxhdr_nl
s_nl:           .ascii "\n"

# setting names
s_k_dir:        .asciz "LK_DIR"
s_k_namefmt:    .asciz "LK_NAME_FORMAT"
s_k_defext:     .asciz "LK_DEFAULT_FORMAT"
s_k_tail:       .asciz "LK_TAIL_LINES"
s_k_lksettail:  .asciz "LKSET_TAIL_LINES"
s_k_shell:      .asciz "LK_SHELL"
s_k_shargs:     .asciz "LK_SHELL_ARGS"
s_k_cdate:      .asciz "LK_COLOR_DATE"
s_k_ctags:      .asciz "LK_COLOR_TAGS"
s_k_cctx:       .asciz "LK_COLOR_CONTEXT"
s_k_cact:       .asciz "LK_COLOR_ACTIVITY"

s_lk:           .asciz "lk"
s_lkc:          .asciz "lkc"
s_lkset:        .asciz "lkset"
s_cd:           .asciz "cd"
s_exit:         .asciz "exit"
s_quit:         .asciz "quit"
s_taxonomy:     .asciz "taxonomy"
s_commands:     .asciz "commands"
s_lktags:       .asciz "lktags"
s_none:         .asciz "none"
s_bash:         .asciz "bash"
s_empty:        .asciz ""
s_opt_h:        .asciz "-h"
s_opt_help:     .asciz "--help"
s_bin_sh:       .asciz "/bin/sh"
s_sh_name:      .asciz "sh"
s_dash_c:       .asciz "-c"

# Wrapper run by the user's shell for a typed line ($0 = first word,
# $1 = whole line).  If the first word is a plain word that the shell
# cannot resolve (command, alias, function, builtin, keyword), the line
# is just a note: exit with NOT_A_COMMAND and print nothing.  Anything
# that is not a plain word ($VAR, ~/x, (cmd), a=b ...) is shell syntax
# and is simply evaluated.
s_sh_script:
        .ascii "case \"$0\" in *[!A-Za-z0-9._/+-]*|\"\") ;; "
        .ascii "*) command -v -- \"$0\" >/dev/null 2>&1 || exit 199 ;; esac; "
        .asciz "eval \"$1\""

# Same idea for `lk <command> <args...>` (arguments keep their quoting):
# $1 is the first word, "$@" the whole command.
s_cli_script:
        .asciz "command -v -- \"$1\" >/dev/null 2>&1 || exit 199; \"$@\""

# Shells whose syntax the wrapper script understands (basename match).
s_shells:       .asciz "bash"
                .asciz "zsh"
                .asciz "sh"
                .asciz "dash"
                .asciz "ksh"
                .asciz ""

# Words that can never be taxonomy keys (list of C strings, ends with "").
s_reserved:     .asciz "lk"
                .asciz "lkc"
                .asciz "lkset"
                .asciz "cd"
                .asciz "exit"
                .asciz "quit"
                .asciz ""

s_header:       .ascii "date,tags,context,activity\n"
        .equ s_header_len, . - s_header
s_prompt:       .asciz "lk> "
s_pm1:          .asciz "lk [["
s_pm2:          .asciz "]] > "
s_pfx_new:      .asciz "[>] "
s_pfx_old:      .asciz "    "
s_loggedinto:   .asciz "[>] logged into "
s_taxblock:     .asciz "[!] [taxonomy]\n"
s_eqq:          .ascii "=\""
s_qnl:          .ascii "\"\n"
s_reset:        .asciz "\033[0m"

# ---- color names -> SGR escape sequences ----
cn_grey:        .asciz "grey"
cn_red:         .asciz "red"
cn_green:       .asciz "green"
cn_yellow:      .asciz "yellow"
cn_blue:        .asciz "blue"
cn_magenta:     .asciz "magenta"
cn_cyan:        .asciz "cyan"
cn_white:       .asciz "white"
cn_orange:      .asciz "orange"
cn_purple:      .asciz "purple"
sg_grey:        .asciz "\033[90m"
sg_red:         .asciz "\033[31m"
sg_green:       .asciz "\033[32m"
sg_yellow:      .asciz "\033[33m"
sg_blue:        .asciz "\033[34m"
sg_magenta:     .asciz "\033[35m"
sg_cyan:        .asciz "\033[36m"
sg_white:       .asciz "\033[37m"
sg_orange:      .asciz "\033[38;5;208m"
sg_purple:      .asciz "\033[38;5;135m"

# ---- LK_NAME_FORMAT tokens: 4-byte token, token length, offset inside
#      the timestamp "YYYYMMDDThhmmss", bytes to copy, padding ----
# ISO 8601 notation: YYYY year, MM month, DD day, hh hour, mm minute,
# ss second.  "HH" is still accepted as a legacy spelling of "hh".
fn_tab:
        .ascii "YYYY"
        .byte 4,0,4,0
        .ascii "MM\0\0"
        .byte 2,4,2,0
        .ascii "DD\0\0"
        .byte 2,6,2,0
        .ascii "hh\0\0"
        .byte 2,9,2,0
        .ascii "HH\0\0"
        .byte 2,9,2,0
        .ascii "mm\0\0"
        .byte 2,11,2,0
        .ascii "ss\0\0"
        .byte 2,13,2,0

m_usage:
        .ascii "LogKlerk asm v0.0.3\n"
        .ascii "  lk                       interactive mode (exit / quit / Ctrl-D to leave)\n"
        .ascii "  lk <key> <text...>       log text with the context taken from [taxonomy]\n"
        .ascii "  lk lkc [filter] [asc|desc]\n"
        .ascii "                           read the log. Default: today. filter = all | YYYY |\n"
        .ascii "                           YYYYMM | YYYYMMDD | YYYYMMDDThh | <from>-<to>\n"
        .ascii "  lk lkset taxonomy k=\"V\"  add or change a taxonomy entry in lk.conf\n"
        .ascii "  lk <command...>          run a Linux command and log it as \"bash\"\n"
        .ascii "config: ~/.config/logklerk/lk.conf   (all timestamps are UTC)\n"
        .equ m_usage_len, . - m_usage
m_nohome:   .ascii "lk: HOME is not set\n"
        .equ m_nohome_len, . - m_nohome
m_noact:    .ascii "lk: known key but no text. Usage: lk <key> <text>\n"
        .equ m_noact_len, . - m_noact
m_dirlong:  .ascii "lk: path too long\n"
        .equ m_dirlong_len, . - m_dirlong
m_dirrel:   .ascii "lk: LK_DIR must be an absolute path ($HOME or ~ prefix is allowed)\n"
        .equ m_dirrel_len, . - m_dirrel
m_open:     .ascii "lk: cannot open/create the log file (check LK_DIR, LK_NAME_FORMAT and permissions)\n"
        .equ m_open_len, . - m_open
m_big:      .ascii "lk: CSV row exceeds the buffer, not written\n"
        .equ m_big_len, . - m_big
m_write:    .ascii "lk: failed to write to the log file\n"
        .equ m_write_len, . - m_write
m_trunc:    .ascii "lk: line too long (>2047 bytes): logged truncated and NOT executed\n"
        .equ m_trunc_len, . - m_trunc
m_cd:       .ascii "lk: cd: cannot change directory\n"
        .equ m_cd_len, . - m_cd
m_fork:     .ascii "lk: fork/wait failed\n"
        .equ m_fork_len, . - m_fork
m_execfail: .ascii "lk: cannot execute the shell (check LK_SHELL)\n"
        .equ m_execfail_len, . - m_execfail
m_toomany:  .ascii "lk: too many arguments (max 64)\n"
        .equ m_toomany_len, . - m_toomany
m_lkset_usage:
        .ascii "[!] usage: lkset taxonomy key=\"Value\"  (key: letters/digits/_/-, max 32; value: max 128, no double quotes)\n"
        .equ m_lkset_usage_len, . - m_lkset_usage
m_reserved: .ascii "[!] lkset: that key is reserved (lk, lkc, lkset, cd, exit, quit)\n"
        .equ m_reserved_len, . - m_reserved
m_conf_big: .ascii "[!] lkset: lk.conf is too large\n"
        .equ m_conf_big_len, . - m_conf_big
m_conf_wr:  .ascii "[!] lkset: failed to write lk.conf\n"
        .equ m_conf_wr_len, . - m_conf_wr

# =====================================================================
        .section .data
        .balign 8
fd:         .quad -1                # fd of the open log file, -1 = none
tail_lines: .quad 3                 # LK_TAIL_LINES
lkset_tail: .quad 3                 # LKSET_TAIL_LINES
cli_flag:   .quad 0                 # 1 = invoked as `lk <args>`
exit_code:  .quad 0
color_on:   .quad 0                 # 1 = stdout is a terminal and NO_COLOR is unset

# Settings table: {name, kind (0 = string pointer, 1 = integer), address of the target}
setting_tab:
        .quad s_k_dir,       0, dir_ptr
        .quad s_k_namefmt,   0, name_fmt_ptr
        .quad s_k_defext,    0, ext_ptr
        .quad s_k_tail,      1, tail_lines
        .quad s_k_lksettail, 1, lkset_tail
        .quad s_k_shell,     0, shell_ptr
        .quad s_k_shargs,    0, shargs_ptr
        .quad s_k_cdate,     0, col_ptr
        .quad s_k_ctags,     0, col_ptr+8
        .quad s_k_cctx,      0, col_ptr+16
        .quad s_k_cact,      0, col_ptr+24
        .quad 0

color_tab:
        .quad cn_grey,    sg_grey
        .quad cn_red,     sg_red
        .quad cn_green,   sg_green
        .quad cn_yellow,  sg_yellow
        .quad cn_blue,    sg_blue
        .quad cn_magenta, sg_magenta
        .quad cn_cyan,    sg_cyan
        .quad cn_white,   sg_white
        .quad cn_orange,  sg_orange
        .quad cn_purple,  sg_purple
        .quad 0, 0
# default colors: date, tags, context, activity (0 = no color)
col_defaults:
        .quad cn_orange, cn_yellow, cn_purple, cn_grey

# =====================================================================
        .section .bss
        .balign 16
argc:       .skip 8
argv_ptr:   .skip 8
envp_ptr:   .skip 8
home_ptr:   .skip 8
env_shell_ptr: .skip 8              # value of $SHELL (0 if unset)
dir_ptr:    .skip 8                 # raw LK_DIR value (points into confbuf)
dir_len:    .skip 8                 # length of the expanded LK_DIR (ends with '/')
name_fmt_ptr: .skip 8
ext_ptr:    .skip 8
shell_ptr:  .skip 8                 # raw LK_SHELL value
shargs_ptr: .skip 8                 # raw LK_SHELL_ARGS value
shell_final:.skip 8                 # validated shell path actually executed
shargs_final:.skip 8                # validated shell flags actually used
col_ptr:    .skip 32
color_sgr:  .skip 32
tax_count:  .skip 8
tty_in:     .skip 8                 # 1 = stdin is a terminal
in_pos:     .skip 8
in_len:     .skip 8
out_pos:    .skip 8
wstatus:    .skip 8
last_status:.skip 8
line_trunc: .skip 8                 # 1 = the last input line was truncated
ts_use_hold:.skip 8                 # 1 = emit_entry must use ts_hold as its timestamp
exec_path:  .skip 8                 # program run by spawn_wait
h_toklen:   .skip 8
h_savech:   .skip 8
h_ctx:      .skip 8
pr_fend:    .skip 8
chbuf:      .skip 8
ks_elen:    .skip 8
ks_rawlen:  .skip 8
ks_repls:   .skip 8
ks_reple:   .skip 8
ks_inspos:  .skip 8
ks_keyfound:.skip 8
ks_taxfound:.skip 8
tax_keys:   .skip 8*TAX_MAX         # pointers to keys   (inside confbuf)
tax_vals:   .skip 8*TAX_MAX         # pointers to values (inside confbuf)
tl_s:       .skip 8*32              # show_tail: start offsets of collected rows
tl_e:       .skip 8*32              # show_tail: end offsets
exec_argv:  .skip 8*72
mode_key:   .skip 64                # key of the active taxonomy mode ("" = none)
curname:    .skip 128               # file name of the open log file
tsbuf:      .skip 32                # "YYYYMMDDThhmmss" of the entry being written
ts_hold:    .skip 32                # start time of a command, used after it finishes
fw_buf:     .skip FW_MAX+1          # first word of the typed line
termios:    .skip 64
linebuf:    .skip LINEMAX+1
actbuf:     .skip ACTMAX+1
inbuf:      .skip INBUF_SZ
entrybuf:   .skip ENTRYMAX
pathbuf:    .skip PATHMAX           # LK_DIR + current file name
pbuf2:      .skip PATHMAX           # scratch (cd)
confpath:   .skip PATHMAX
tmppath:    .skip PATHMAX
confbuf:    .skip CONFMAX+1         # parsed in place
rawbuf:     .skip CONFMAX+2         # untouched copy used by lkset
newbuf:     .skip NEWMAX+16
outbuf:     .skip OUTSZ
tailbuf:    .skip TAILWIN

# =====================================================================
        .text

# ---------------------------------------------------------------------
# write_all(edi=fd, rsi=buf, rdx=len) -> rax = 0 ok, -1 failure
# Handles short writes and EINTR; a write() that returns 0 counts as an
# error, so the loop can never spin forever.
# CLOBBER: rax, rcx, rdx, rsi, rdi, r11
# ---------------------------------------------------------------------
write_all:
        push    rbx
        push    r12
        push    r13
        mov     ebx, edi
        mov     r12, rsi
        mov     r13, rdx
.Lwa_loop:
        test    r13, r13
        jz      .Lwa_ok
        mov     eax, SYS_write
        mov     edi, ebx
        mov     rsi, r12
        mov     rdx, r13
        syscall
        cmp     rax, EINTR_NEG
        je      .Lwa_loop
        test    rax, rax
        jle     .Lwa_err
        add     r12, rax
        sub     r13, rax
        jmp     .Lwa_loop
.Lwa_ok:
        xor     eax, eax
        jmp     .Lwa_out
.Lwa_err:
        mov     rax, -1
.Lwa_out:
        pop     r13
        pop     r12
        pop     rbx
        ret

# strlen(rdi=cstr) -> rax.  Only for trusted NUL-terminated strings.  CLOBBER: rax
strlen:
        xor     eax, eax
.Lsl_l:
        cmp     byte ptr [rdi+rax], 0
        je      .Lsl_d
        inc     rax
        jmp     .Lsl_l
.Lsl_d:
        ret

# ---------------------------------------------------------------------
# bcopy_z(rdi=dst, rsi=src, rdx=limit) -> rax = new dst, 0 on overflow
# Copies up to the NUL (the NUL is not copied) and never writes at an
# address >= limit.   CLOBBER: rax, rcx, rdi, rsi
# ---------------------------------------------------------------------
bcopy_z:
.Lbz_l:
        mov     cl, [rsi]
        test    cl, cl
        jz      .Lbz_d
        cmp     rdi, rdx
        jae     .Lbz_ovf
        mov     [rdi], cl
        inc     rdi
        inc     rsi
        jmp     .Lbz_l
.Lbz_d:
        mov     rax, rdi
        ret
.Lbz_ovf:
        xor     eax, eax
        ret

# bcopy_n(rdi=dst, rsi=src, rcx=n) -> rax = new dst, 0 if it would pass the end of newbuf
# CLOBBER: rax, rcx, rdi, rsi
bcopy_n:
        lea     rax, [rip+newbuf+NEWMAX]
        sub     rax, rdi
        cmp     rcx, rax
        ja      .Lbn_ovf
        rep movsb
        mov     rax, rdi
        ret
.Lbn_ovf:
        xor     eax, eax
        ret

# getenv(rdi="NAME=", rsi=envp) -> rax = pointer to the value, 0 if absent
# The comparison stops at the NUL of the NAME literal, so it never reads
# past the end of an environment string.   CLOBBER: rax, rcx, rsi, r8
getenv:
.Lge_next:
        mov     r8, [rsi]
        test    r8, r8
        jz      .Lge_none
        add     rsi, 8
        xor     ecx, ecx
.Lge_cmp:
        mov     al, [rdi+rcx]
        test    al, al
        jz      .Lge_found
        cmp     al, [r8+rcx]
        jne     .Lge_next
        inc     rcx
        jmp     .Lge_cmp
.Lge_found:
        lea     rax, [r8+rcx]
        ret
.Lge_none:
        xor     eax, eax
        ret

# streq(rdi, rsi) -> eax = 1 equal / 0 different.  CLOBBER: rax, rcx  (rdi, rsi untouched)
streq:
        xor     ecx, ecx
.Lse_l:
        mov     al, [rdi+rcx]
        cmp     al, [rsi+rcx]
        jne     .Lse_no
        test    al, al
        jz      .Lse_yes
        inc     rcx
        jmp     .Lse_l
.Lse_yes:
        mov     eax, 1
        ret
.Lse_no:
        xor     eax, eax
        ret

# starts_with(rdi=str, rsi=prefix) -> eax = 1/0, rcx = prefix length.  CLOBBER: rax, rcx
starts_with:
        xor     ecx, ecx
.Lsw_l:
        mov     al, [rsi+rcx]
        test    al, al
        jz      .Lsw_yes
        cmp     al, [rdi+rcx]
        jne     .Lsw_no
        inc     rcx
        jmp     .Lsw_l
.Lsw_yes:
        mov     eax, 1
        ret
.Lsw_no:
        xor     eax, eax
        ret

# skip_ws(rdi) -> rdi advanced past spaces/tabs.  CLOBBER: rdi, al
skip_ws:
.Lsk_l:
        mov     al, [rdi]
        cmp     al, ' '
        je      .Lsk_n
        cmp     al, 9
        jne     .Lsk_d
.Lsk_n:
        inc     rdi
        jmp     .Lsk_l
.Lsk_d:
        ret

# tax_lookup(rdi=key cstr) -> rax = context cstr, 0 if the key is unknown
# CLOBBER: rax, rcx, rsi, r8
tax_lookup:
        push    rbx
        xor     ebx, ebx
.Ltl_loop:
        cmp     rbx, [rip+tax_count]
        jae     .Ltl_none
        lea     r8, [rip+tax_keys]
        mov     rsi, [r8+rbx*8]
        call    streq
        test    eax, eax
        jnz     .Ltl_hit
        inc     rbx
        jmp     .Ltl_loop
.Ltl_hit:
        lea     r8, [rip+tax_vals]
        mov     rax, [r8+rbx*8]
        pop     rbx
        ret
.Ltl_none:
        xor     eax, eax
        pop     rbx
        ret

# parse_int(rdi=cstr) -> rax (signed), at most 10 digits so it cannot overflow
# CLOBBER: rax, rcx, rdx, rdi, r8
parse_int:
        xor     eax, eax
        xor     ecx, ecx
        xor     edx, edx
        cmp     byte ptr [rdi], '-'
        jne     .Lpi_plus
        inc     ecx
        inc     rdi
        jmp     .Lpi_d
.Lpi_plus:
        cmp     byte ptr [rdi], '+'
        jne     .Lpi_d
        inc     rdi
.Lpi_d:
        movzx   r8d, byte ptr [rdi]
        sub     r8d, '0'
        cmp     r8d, 9
        ja      .Lpi_end
        cmp     edx, 10
        jae     .Lpi_end
        imul    rax, rax, 10
        add     rax, r8
        inc     edx
        inc     rdi
        jmp     .Lpi_d
.Lpi_end:
        test    ecx, ecx
        jz      .Lpi_ret
        neg     rax
.Lpi_ret:
        ret

# write_dec(rdi=dst, rax=value, ecx=digits) -> rdi = dst+digits (zero padded)
# A value with too many digits is truncated, never written past the field.
# CLOBBER: rax, rcx, rdx, r8, r10
write_dec:
        add     rdi, rcx
        mov     r8, rdi
        mov     r10d, 10
.Lwd_l:
        xor     edx, edx
        div     r10
        add     dl, '0'
        dec     r8
        mov     [r8], dl
        dec     rcx
        jnz     .Lwd_l
        ret

# ---------------------------------------------------------------------
# fmt_time(rdi=dst[>=15 bytes]) -> writes "YYYYMMDDThhmmss" (ISO 8601
# basic format, UTC, no fraction), rdi = dst+15.
# civil_from_days algorithm by Howard Hinnant.
# CLOBBER: rax, rcx, rdx, rsi, r8-r11
# ---------------------------------------------------------------------
fmt_time:
        push    rbx
        push    r12
        push    r13
        push    r15
        sub     rsp, 16                     # struct timespec {sec, nsec}
        mov     r12, rdi
        mov     eax, SYS_clock_gettime
        xor     edi, edi                    # CLOCK_REALTIME
        mov     rsi, rsp
        syscall
        test    rax, rax
        jz      .Lft_have
        mov     qword ptr [rsp], 0          # clock failed: use the epoch, do not crash
.Lft_have:
        mov     rbx, [rsp]                  # epoch seconds (UTC)
        mov     rax, rbx
        xor     edx, edx
        mov     rcx, 86400
        div     rcx                         # rax = days, rdx = seconds of the day
        mov     r15, rdx
        add     rax, 719468                 # z
        xor     edx, edx
        mov     rcx, 146097
        div     rcx
        mov     r8, rax                     # era
        mov     r9, rdx                     # doe
        mov     rax, r9
        xor     edx, edx
        mov     rcx, 1460
        div     rcx
        mov     r10, rax                    # doe/1460
        mov     rax, r9
        xor     edx, edx
        mov     rcx, 36524
        div     rcx
        mov     r11, rax                    # doe/36524
        mov     rax, r9
        xor     edx, edx
        mov     rcx, 146096
        div     rcx                         # doe/146096
        mov     rcx, r9
        sub     rcx, r10
        add     rcx, r11
        sub     rcx, rax
        mov     rax, rcx
        xor     edx, edx
        mov     rcx, 365
        div     rcx
        mov     r10, rax                    # yoe
        imul    r8, r8, 400
        add     r8, r10                     # y
        mov     rax, r10
        shr     rax, 2                      # yoe/4
        mov     rcx, r10
        imul    rcx, rcx, 365
        add     rcx, rax
        mov     rax, r10
        xor     edx, edx
        mov     r11, 100
        div     r11                         # yoe/100
        sub     rcx, rax
        mov     rax, r9
        sub     rax, rcx                    # doy
        mov     r9, rax
        lea     rax, [rax+rax*4+2]          # 5*doy+2
        xor     edx, edx
        mov     rcx, 153
        div     rcx                         # mp
        mov     r10, rax
        imul    rax, rax, 153
        add     rax, 2
        xor     edx, edx
        mov     rcx, 5
        div     rcx
        sub     r9, rax
        inc     r9                          # d
        cmp     r10, 10
        jb      .Lft_lt
        sub     r10, 9
        jmp     .Lft_m
.Lft_lt:
        add     r10, 3                      # m
.Lft_m:
        cmp     r10, 2
        ja      .Lft_noadj
        inc     r8                          # January/February belong to the next civil year
.Lft_noadj:
        mov     rbx, r8                     # y
        mov     r13, r10                    # m
        mov     [rsp], r9                   # d (the timespec slot is free now)
        mov     rdi, r12
        mov     rax, rbx
        mov     ecx, 4
        call    write_dec                   # YYYY
        mov     rax, r13
        mov     ecx, 2
        call    write_dec                   # MM
        mov     rax, [rsp]
        mov     ecx, 2
        call    write_dec                   # DD
        mov     byte ptr [rdi], 'T'
        inc     rdi
        mov     rax, r15
        xor     edx, edx
        mov     rcx, 3600
        div     rcx
        mov     r15, rdx                    # seconds left after the hours
        mov     ecx, 2
        call    write_dec                   # hh
        mov     rax, r15
        xor     edx, edx
        mov     rcx, 60
        div     rcx
        mov     r15, rdx                    # seconds
        mov     ecx, 2
        call    write_dec                   # mm
        mov     rax, r15
        mov     ecx, 2
        call    write_dec                   # ss
        add     rsp, 16
        pop     r15
        pop     r13
        pop     r12
        pop     rbx
        ret

# ---------------------------------------------------------------------
# Buffered stdout (OUTSZ bytes).  All screen output goes through here
# and is flushed explicitly.
# ---------------------------------------------------------------------
# out_flush()   CLOBBER: rax, rcx, rdx, rsi, rdi, r11
out_flush:
        mov     rdx, [rip+out_pos]
        test    rdx, rdx
        jz      .Lof_d
        mov     qword ptr [rip+out_pos], 0
        mov     edi, 1
        lea     rsi, [rip+outbuf]
        call    write_all
.Lof_d:
        ret

# out_bytes(rsi=src, rdx=len)   CLOBBER: rax, rcx, rdx, rsi, rdi, r11
out_bytes:
        push    rbx
        push    r12
        mov     rbx, rsi
        mov     r12, rdx
.Lob_l:
        test    r12, r12
        jz      .Lob_d
        mov     rax, [rip+out_pos]
        mov     rcx, OUTSZ
        sub     rcx, rax
        jnz     .Lob_room
        call    out_flush
        jmp     .Lob_l
.Lob_room:
        cmp     rcx, r12
        jbe     .Lob_n
        mov     rcx, r12
.Lob_n:
        lea     rdi, [rip+outbuf]
        add     rdi, rax
        mov     rsi, rbx
        add     rax, rcx
        mov     [rip+out_pos], rax
        sub     r12, rcx
        add     rbx, rcx
        rep movsb
        jmp     .Lob_l
.Lob_d:
        pop     r12
        pop     rbx
        ret

# out_cstr(rdi=cstr)   CLOBBER: same as out_bytes
out_cstr:
        mov     rsi, rdi
        call    strlen
        mov     rdx, rax
        jmp     out_bytes

# out_ch(dil=char)
out_ch:
        mov     [rip+chbuf], dil
        lea     rsi, [rip+chbuf]
        mov     edx, 1
        jmp     out_bytes

# out_colored(rsi=ptr, rdx=len, ecx=column index 0..3)
# An empty field is printed without any color code.
out_colored:
        push    rbx
        push    r12
        push    r13
        mov     rbx, rsi
        mov     r12, rdx
        lea     rax, [rip+color_sgr]
        mov     r13, [rax+rcx*8]
        test    r12, r12
        jnz     .Loc_nz
        xor     r13d, r13d
.Loc_nz:
        test    r13, r13
        jz      .Loc_plain
        mov     rdi, r13
        call    out_cstr
.Loc_plain:
        mov     rsi, rbx
        mov     rdx, r12
        call    out_bytes
        test    r13, r13
        jz      .Loc_done
        lea     rdi, [rip+s_reset]
        call    out_cstr
.Loc_done:
        pop     r13
        pop     r12
        pop     rbx
        ret

# ---------------------------------------------------------------------
# print_row(rsi=row, rdx=len): print one CSV row followed by '\n'.
# With colors on, the first three columns (date, tags, context) and the
# remainder (activity) get their own color.  A comma inside a quoted
# field does not split the column.
# ---------------------------------------------------------------------
print_row:
        push    rbx
        push    r12
        push    r13
        push    r14
        push    r15
        mov     rbx, rsi
        mov     r12, rdx
        cmp     qword ptr [rip+color_on], 0
        je      .Lpr_plain
        mov     r14, rbx                    # start of the current field
        xor     r13d, r13d                  # field index
        lea     r15, [rbx+r12]              # end of the row
.Lpr_seg:
        cmp     r13, 3
        jae     .Lpr_last
        mov     rsi, r14
        xor     edx, edx                    # 1 = inside quotes
.Lpr_scan:
        cmp     rsi, r15
        jae     .Lpr_fend
        mov     al, [rsi]
        cmp     al, '"'
        jne     .Lpr_nq
        xor     edx, 1
        jmp     .Lpr_nx
.Lpr_nq:
        cmp     al, ','
        jne     .Lpr_nx
        test    edx, edx
        jz      .Lpr_fend
.Lpr_nx:
        inc     rsi
        jmp     .Lpr_scan
.Lpr_fend:
        mov     [rip+pr_fend], rsi
        mov     rdx, rsi
        mov     rsi, r14
        sub     rdx, rsi
        mov     ecx, r13d
        call    out_colored
        mov     rsi, [rip+pr_fend]
        cmp     rsi, r15
        jae     .Lpr_nl
        mov     edi, ','
        call    out_ch
        mov     r14, [rip+pr_fend]
        inc     r14
        inc     r13
        jmp     .Lpr_seg
.Lpr_last:
        mov     rsi, r14
        mov     rdx, r15
        sub     rdx, rsi
        mov     ecx, 3
        call    out_colored
        jmp     .Lpr_nl
.Lpr_plain:
        mov     rsi, rbx
        mov     rdx, r12
        call    out_bytes
.Lpr_nl:
        mov     edi, 10
        call    out_ch
        pop     r15
        pop     r14
        pop     r13
        pop     r12
        pop     rbx
        ret

# ---------------------------------------------------------------------
# csv_field(rdi=dst, rsi=src, rdx=limit, rcx=len) -> rax = new dst / 0
#   RFC 4180 field.  Quoted only when it contains a comma or a quote.
# csv_field_q(...)  same arguments, but the field is ALWAYS quoted
#   ("string format").
# Inside a field " becomes "" and CR/LF become a space, so one entry is
# always one line.  Safety margin: before each source byte there must be
# at least 3 free bytes (2 bytes worst case + the closing quote).
# CLOBBER: rax, rcx, rdi, rsi, r8-r11
# ---------------------------------------------------------------------
csv_field:
        lea     r9, [rsi+rcx]               # end of the source
        mov     r8, rsi
        xor     r11d, r11d                  # r11d = 1 -> field must be quoted
.Lcf_scan:
        cmp     r8, r9
        jae     .Lcf_go
        mov     r10b, [r8]
        inc     r8
        cmp     r10b, ','
        je      .Lcf_q
        cmp     r10b, '"'
        jne     .Lcf_scan
.Lcf_q:
        mov     r11d, 1
.Lcf_go:
        test    r11d, r11d
        jz      .Lcf_copy
        lea     rax, [rdi+1]
        cmp     rax, rdx
        jae     .Lcf_ovf
        mov     byte ptr [rdi], '"'
        inc     rdi
.Lcf_copy:
        cmp     rsi, r9
        jae     .Lcf_end
        lea     rax, [rdi+3]
        cmp     rax, rdx
        ja      .Lcf_ovf
        mov     r10b, [rsi]
        inc     rsi
        cmp     r10b, 10
        je      .Lcf_sp
        cmp     r10b, 13
        je      .Lcf_sp
        cmp     r10b, '"'
        jne     .Lcf_put
        mov     byte ptr [rdi], '"'
        inc     rdi
        jmp     .Lcf_put
.Lcf_sp:
        mov     r10b, ' '
.Lcf_put:
        mov     [rdi], r10b
        inc     rdi
        jmp     .Lcf_copy
.Lcf_end:
        test    r11d, r11d
        jz      .Lcf_done
        cmp     rdi, rdx
        jae     .Lcf_ovf
        mov     byte ptr [rdi], '"'
        inc     rdi
.Lcf_done:
        mov     rax, rdi
        ret
.Lcf_ovf:
        xor     eax, eax
        ret

csv_field_q:
        lea     r9, [rsi+rcx]
        mov     r11d, 1                     # skip the scan: always quote
        jmp     .Lcf_go

# ---------------------------------------------------------------------
# format_name(rdi=dst) -> rax = pointer to the final NUL / 0 on overflow
# Expands LK_NAME_FORMAT from tsbuf (UTC) and appends LK_DEFAULT_FORMAT.
# Tokens: YYYY MM DD hh mm ss (ISO 8601 notation; HH = legacy hour).
# An "MM" directly after an hour token is read as minutes, so the old
# spelling "HHMMss" keeps working.  '/' becomes '_'; every other
# character is copied literally.
# ---------------------------------------------------------------------
format_name:
        push    rbx
        push    r12
        lea     rdx, [rip+pathbuf+PATHMAX-1]    # write limit
        mov     rsi, [rip+name_fmt_ptr]
        xor     r12d, r12d                  # 1 = previous token was an hour
.Lfn_loop:
        mov     al, [rsi]
        test    al, al
        jz      .Lfn_ext
        lea     r8, [rip+fn_tab]
        xor     r9d, r9d                    # table index
.Lfn_try:
        cmp     r9d, 7
        jae     .Lfn_lit
        xor     ecx, ecx
        movzx   r10d, byte ptr [r8+4]       # token length
.Lfn_cmp:
        cmp     ecx, r10d
        jae     .Lfn_match
        mov     al, [r8+rcx]
        cmp     al, [rsi+rcx]
        jne     .Lfn_next
        inc     ecx
        jmp     .Lfn_cmp
.Lfn_next:
        add     r8, 8
        inc     r9d
        jmp     .Lfn_try
.Lfn_match:
        movzx   r10d, byte ptr [r8+5]       # offset inside tsbuf
        movzx   r11d, byte ptr [r8+6]       # bytes to copy
        cmp     r9d, 1                      # MM ...
        jne     .Lfn_nomm
        test    r12d, r12d                  # ... right after an hour => minutes
        jz      .Lfn_nomm
        mov     r10d, 11
.Lfn_nomm:
        xor     r12d, r12d
        cmp     r9d, 3                      # hh
        je      .Lfn_hour
        cmp     r9d, 4                      # HH (legacy)
        jne     .Lfn_adv
.Lfn_hour:
        mov     r12d, 1
.Lfn_adv:
        movzx   ecx, byte ptr [r8+4]
        add     rsi, rcx
        lea     rbx, [rip+tsbuf]
        add     rbx, r10
.Lfn_cp:
        test    r11d, r11d
        jz      .Lfn_loop
        cmp     rdi, rdx
        jae     .Lfn_ovf
        mov     al, [rbx]
        mov     [rdi], al
        inc     rdi
        inc     rbx
        dec     r11d
        jmp     .Lfn_cp
.Lfn_lit:
        xor     r12d, r12d
        mov     al, [rsi]
        inc     rsi
        cmp     al, '/'
        jne     .Lfn_lit2
        mov     al, '_'
.Lfn_lit2:
        cmp     rdi, rdx
        jae     .Lfn_ovf
        mov     [rdi], al
        inc     rdi
        jmp     .Lfn_loop
.Lfn_ext:
        mov     rsi, [rip+ext_ptr]
.Lfn_e:
        mov     al, [rsi]
        test    al, al
        jz      .Lfn_done
        cmp     rdi, rdx
        jae     .Lfn_ovf
        mov     [rdi], al
        inc     rdi
        inc     rsi
        jmp     .Lfn_e
.Lfn_done:
        cmp     rdi, rdx
        jae     .Lfn_ovf
        mov     byte ptr [rdi], 0
        mov     rax, rdi
        pop     r12
        pop     rbx
        ret
.Lfn_ovf:
        xor     eax, eax
        pop     r12
        pop     rbx
        ret

# ---------------------------------------------------------------------
# ensure_open() -> rax = 0 ok / -1
# The file name is computed for EVERY entry from LK_NAME_FORMAT.  When it
# changes (for example at midnight UTC) the old fd is closed and the new
# file is opened.  open(O_CREAT|O_EXCL) tells us who created the file, so
# only the creator writes the header (race free, no stat()).
# CLOBBER: rax, rcx, rdx, rsi, rdi, r8-r11
# ---------------------------------------------------------------------
ensure_open:
        lea     rdi, [rip+pathbuf]
        add     rdi, [rip+dir_len]
        call    format_name
        test    rax, rax
        jz      .Leo_fail
        cmp     qword ptr [rip+fd], 0
        jl      .Leo_open
        lea     rdi, [rip+pathbuf]
        add     rdi, [rip+dir_len]
        lea     rsi, [rip+curname]
        call    streq
        test    eax, eax
        jnz     .Leo_ok                     # same file as before: keep the fd
        mov     eax, SYS_close
        mov     rdi, [rip+fd]
        syscall
        mov     qword ptr [rip+fd], -1
.Leo_open:
        mov     eax, SYS_open
        lea     rdi, [rip+pathbuf]
        mov     esi, O_WRONLY|O_CREAT|O_EXCL|O_APPEND|O_CLOEXEC|O_NOFOLLOW
        mov     edx, 0600                   # logs may hold sensitive commands
        syscall
        cmp     rax, EEXIST_NEG
        je      .Leo_exists
        test    rax, rax
        js      .Leo_fail
        mov     [rip+fd], rax
        mov     edi, eax
        lea     rsi, [rip+s_header]
        mov     edx, s_header_len
        call    write_all
        test    rax, rax
        jnz     .Leo_fail
        jmp     .Leo_setname
.Leo_exists:
        mov     eax, SYS_open
        lea     rdi, [rip+pathbuf]
        mov     esi, O_WRONLY|O_APPEND|O_CLOEXEC|O_NOFOLLOW     # NOFOLLOW refuses a planted symlink
        xor     edx, edx
        syscall
        test    rax, rax
        js      .Leo_fail
        mov     [rip+fd], rax
.Leo_setname:
        lea     rdi, [rip+curname]
        lea     rsi, [rip+pathbuf]
        add     rsi, [rip+dir_len]
        lea     rdx, [rip+curname+127]
        call    bcopy_z
        test    rax, rax
        jz      .Leo_fail
        mov     byte ptr [rax], 0
.Leo_ok:
        xor     eax, eax
        ret
.Leo_fail:
        mov     rax, -1
        ret

# ---------------------------------------------------------------------
# emit_entry(rdi=tags cstr, rsi=context cstr, rdx=activity ptr, rcx=activity len)
#   -> rax = 0 ok / -1 (the error message has been printed already)
#
# Row layout:   date,tags,"context","activity"
# The row is built in entrybuf and written with ONE write() on an
# O_APPEND fd, so concurrent shells cannot interleave inside a row.
# If ts_use_hold is set, the start time saved in ts_hold is used instead
# of the current time (see handle_line, commands run in a taxonomy mode).
# ---------------------------------------------------------------------
emit_entry:
        push    rbx
        push    r12
        push    r13
        push    r14
        push    r15
        mov     r12, rdi
        mov     r13, rsi
        mov     r14, rdx
        mov     r15, rcx
        cmp     qword ptr [rip+ts_use_hold], 0
        je      .Lee_fresh
        mov     qword ptr [rip+ts_use_hold], 0
        lea     rsi, [rip+ts_hold]
        lea     rdi, [rip+tsbuf]
        mov     ecx, 15
        rep movsb
        jmp     .Lee_tsdone
.Lee_fresh:
        lea     rdi, [rip+tsbuf]
        call    fmt_time
.Lee_tsdone:
        call    ensure_open
        test    rax, rax
        jnz     .Lee_eopen
        lea     rdi, [rip+entrybuf]
        lea     rsi, [rip+tsbuf]
        mov     ecx, 15
        rep movsb                           # date
        mov     byte ptr [rdi], ','
        inc     rdi
        mov     rbx, rdi
        mov     rdi, r12                    # --- tags (quoted only if needed)
        call    strlen
        mov     rcx, rax
        mov     rdi, rbx
        mov     rsi, r12
        lea     rdx, [rip+entrybuf+ENTRYMAX-2]  # keep 2 bytes for ',' / '\n'
        call    csv_field
        test    rax, rax
        jz      .Lee_ebig
        mov     rdi, rax
        mov     byte ptr [rdi], ','
        inc     rdi
        mov     rbx, rdi
        mov     rdi, r13                    # --- context (always quoted)
        call    strlen
        mov     rcx, rax
        mov     rdi, rbx
        mov     rsi, r13
        lea     rdx, [rip+entrybuf+ENTRYMAX-2]
        call    csv_field_q
        test    rax, rax
        jz      .Lee_ebig
        mov     rdi, rax
        mov     byte ptr [rdi], ','
        inc     rdi
        mov     rsi, r14                    # --- activity (always quoted)
        mov     rcx, r15
        lea     rdx, [rip+entrybuf+ENTRYMAX-2]
        call    csv_field_q
        test    rax, rax
        jz      .Lee_ebig
        mov     byte ptr [rax], 10
        inc     rax
        lea     rsi, [rip+entrybuf]
        mov     rdx, rax
        sub     rdx, rsi
        mov     rdi, [rip+fd]
        call    write_all
        test    rax, rax
        jnz     .Lee_ewrite
        xor     eax, eax
        jmp     .Lee_out
.Lee_eopen:
        ERR     m_open, m_open_len
        jmp     .Lee_fail
.Lee_ebig:
        ERR     m_big, m_big_len
        jmp     .Lee_fail
.Lee_ewrite:
        ERR     m_write, m_write_len
.Lee_fail:
        mov     rax, -1
.Lee_out:
        pop     r15
        pop     r14
        pop     r13
        pop     r12
        pop     rbx
        ret

# ---------------------------------------------------------------------
# parse_config(): parses confbuf (NUL terminated) IN PLACE.  Keys and
# values are pointers into confbuf, nothing is copied, so there is no
# copy that could overflow.  Supports [section], key="value", comments
# starting with # or ;, surrounding blanks and CRLF line ends.
# ---------------------------------------------------------------------
parse_config:
        push    rbx
        push    r12
        push    r13
        push    r14
        lea     rbx, [rip+confbuf]
        xor     r12d, r12d                  # section: 0 none, 1 settings, 2 taxonomy
.Lpc_line:
        cmp     byte ptr [rbx], 0
        je      .Lpc_done
        mov     r13, rbx
.Lpc_fe:                                    # find the end of the line
        mov     al, [r13]
        test    al, al
        jz      .Lpc_fe_done
        cmp     al, 10
        je      .Lpc_fe_done
        inc     r13
        jmp     .Lpc_fe
.Lpc_fe_done:
        mov     r14, r13                    # r14 = start of the next line
        cmp     byte ptr [r13], 0
        je      .Lpc_noadv
        mov     byte ptr [r13], 0
        inc     r14
.Lpc_noadv:
.Lpc_trim_r:                                # trim trailing blanks / CR
        cmp     r13, rbx
        jbe     .Lpc_trim_l
        mov     al, [r13-1]
        cmp     al, ' '
        je      .Lpc_tr
        cmp     al, 9
        je      .Lpc_tr
        cmp     al, 13
        jne     .Lpc_trim_l
.Lpc_tr:
        dec     r13
        mov     byte ptr [r13], 0
        jmp     .Lpc_trim_r
.Lpc_trim_l:                                # trim leading blanks
        mov     al, [rbx]
        cmp     al, ' '
        je      .Lpc_tl
        cmp     al, 9
        jne     .Lpc_class
.Lpc_tl:
        inc     rbx
        jmp     .Lpc_trim_l
.Lpc_class:
        mov     al, [rbx]
        test    al, al
        jz      .Lpc_next
        cmp     al, '#'
        je      .Lpc_next
        cmp     al, ';'
        je      .Lpc_next
        cmp     al, '['
        je      .Lpc_section
        mov     rsi, rbx
.Lpc_feq:                                   # find '='
        mov     al, [rsi]
        test    al, al
        jz      .Lpc_next                   # no '=' : ignore the line
        cmp     al, '='
        je      .Lpc_haveeq
        inc     rsi
        jmp     .Lpc_feq
.Lpc_haveeq:
        mov     rdi, rsi
        mov     byte ptr [rsi], 0           # terminate the key
        inc     rsi                         # rsi = start of the value
.Lpc_kt:                                    # trim blanks before '='
        cmp     rdi, rbx
        jbe     .Lpc_kdone
        mov     al, [rdi-1]
        cmp     al, ' '
        je      .Lpc_ktz
        cmp     al, 9
        jne     .Lpc_kdone
.Lpc_ktz:
        dec     rdi
        mov     byte ptr [rdi], 0
        jmp     .Lpc_kt
.Lpc_kdone:
.Lpc_vl:                                    # skip blanks after '='
        mov     al, [rsi]
        cmp     al, ' '
        je      .Lpc_vlz
        cmp     al, 9
        jne     .Lpc_vq
.Lpc_vlz:
        inc     rsi
        jmp     .Lpc_vl
.Lpc_vq:                                    # strip surrounding double quotes
        cmp     byte ptr [rsi], '"'
        jne     .Lpc_vdone
        inc     rsi
        cmp     r13, rsi
        jbe     .Lpc_vdone
        cmp     byte ptr [r13-1], '"'
        jne     .Lpc_vdone
        mov     byte ptr [r13-1], 0
.Lpc_vdone:
        cmp     byte ptr [rbx], 0           # empty key: ignore
        je      .Lpc_next
        cmp     r12, 1
        je      .Lpc_setting
        cmp     r12, 2
        je      .Lpc_tax
        jmp     .Lpc_next
.Lpc_tax:
        mov     rax, [rip+tax_count]
        cmp     rax, TAX_MAX
        jae     .Lpc_next
        lea     r8, [rip+tax_keys]
        mov     [r8+rax*8], rbx
        lea     r8, [rip+tax_vals]
        mov     [r8+rax*8], rsi
        inc     rax
        mov     [rip+tax_count], rax
        jmp     .Lpc_next
.Lpc_setting:
        mov     r9, rsi                     # value
        lea     r10, [rip+setting_tab]
.Lpc_sl:
        mov     rsi, [r10]
        test    rsi, rsi
        jz      .Lpc_next                   # unknown setting: ignore
        mov     rdi, rbx
        call    streq
        test    eax, eax
        jnz     .Lpc_sset
        add     r10, 24
        jmp     .Lpc_sl
.Lpc_sset:
        mov     rdx, [r10+16]               # target address
        cmp     qword ptr [r10+8], 0
        jne     .Lpc_sint
        mov     [rdx], r9                   # string setting: store the pointer
        jmp     .Lpc_next
.Lpc_sint:
        mov     r10, rdx
        mov     rdi, r9
        call    parse_int
        mov     [r10], rax
        jmp     .Lpc_next
.Lpc_section:
        mov     rdi, rbx
        lea     rsi, [rip+s_sec_settings]
        call    streq
        test    eax, eax
        jz      .Lpc_s2
        mov     r12d, 1
        jmp     .Lpc_next
.Lpc_s2:
        mov     rdi, rbx
        lea     rsi, [rip+s_sec_taxonomy]
        call    streq
        mov     r12d, 2
        test    eax, eax
        jnz     .Lpc_next
        xor     r12d, r12d                  # unknown section: ignore its keys
.Lpc_next:
        mov     rbx, r14
        jmp     .Lpc_line
.Lpc_done:
        pop     r14
        pop     r13
        pop     r12
        pop     rbx
        ret

# lookup_color(rdi=name) -> rax = SGR string / 0.  CLOBBER: rax, rcx, rsi, r8
lookup_color:
        lea     r8, [rip+color_tab]
.Llc_l:
        mov     rsi, [r8]
        test    rsi, rsi
        jz      .Llc_none
        call    streq
        test    eax, eax
        jnz     .Llc_hit
        add     r8, 16
        jmp     .Llc_l
.Llc_hit:
        mov     rax, [r8+8]
        ret
.Llc_none:
        xor     eax, eax
        ret

# shell_ok(rdi=path) -> eax = 1 if the basename is a shell the wrapper
# script understands (bash, zsh, sh, dash, ksh) and the path is absolute.
# rdi is preserved.   CLOBBER: rax, rcx, rdx, rsi, r8, r9
shell_ok:
        mov     r9, rdi
        cmp     byte ptr [rdi], '/'
        jne     .Lso2_no
        mov     r8, rdi                     # start of the last path component
        mov     rsi, rdi
.Lso2_l:
        mov     al, [rsi]
        test    al, al
        jz      .Lso2_d
        cmp     al, '/'
        jne     .Lso2_n
        lea     r8, [rsi+1]
.Lso2_n:
        inc     rsi
        jmp     .Lso2_l
.Lso2_d:
        cmp     byte ptr [r8], 0
        je      .Lso2_no
        lea     rdx, [rip+s_shells]
.Lso2_c:
        cmp     byte ptr [rdx], 0
        je      .Lso2_no
        mov     rdi, r8
        mov     rsi, rdx
        call    streq
        test    eax, eax
        jnz     .Lso2_yes
.Lso2_a:
        cmp     byte ptr [rdx], 0
        je      .Lso2_a2
        inc     rdx
        jmp     .Lso2_a
.Lso2_a2:
        inc     rdx
        jmp     .Lso2_c
.Lso2_yes:
        mov     rdi, r9
        mov     eax, 1
        ret
.Lso2_no:
        mov     rdi, r9
        xor     eax, eax
        ret

# ---------------------------------------------------------------------
# validate_settings(): fill in defaults for missing/invalid settings.
# ---------------------------------------------------------------------
validate_settings:
        mov     rdi, [rip+name_fmt_ptr]     # --- LK_NAME_FORMAT: 1..64 bytes
        test    rdi, rdi
        jz      .Lv_def1
        call    strlen
        test    rax, rax
        jz      .Lv_def1
        cmp     rax, 64
        jbe     .Lv_ext
.Lv_def1:
        lea     rax, [rip+s_def_namefmt]
        mov     [rip+name_fmt_ptr], rax
.Lv_ext:
        mov     rdi, [rip+ext_ptr]          # --- LK_DEFAULT_FORMAT: ".x" .. 16 bytes, no '/'
        test    rdi, rdi
        jz      .Lv_def2
        cmp     byte ptr [rdi], '.'
        jne     .Lv_def2
        call    strlen
        cmp     rax, 2
        jb      .Lv_def2
        cmp     rax, 16
        ja      .Lv_def2
        xor     ecx, ecx
.Lv_slash:
        mov     al, [rdi+rcx]
        test    al, al
        jz      .Lv_tail
        cmp     al, '/'
        je      .Lv_def2
        inc     rcx
        jmp     .Lv_slash
.Lv_def2:
        lea     rax, [rip+s_def_ext]
        mov     [rip+ext_ptr], rax
.Lv_tail:
        mov     rax, [rip+tail_lines]       # --- tail lengths: clamp
        test    rax, rax
        jns     .Lv_t1
        xor     eax, eax
.Lv_t1:
        cmp     rax, 16
        jbe     .Lv_t2
        mov     eax, 16
.Lv_t2:
        mov     [rip+tail_lines], rax
        mov     rax, [rip+lkset_tail]
        test    rax, rax
        jns     .Lv_t3
        xor     eax, eax
.Lv_t3:
        cmp     rax, 32
        jbe     .Lv_t4
        mov     eax, 32
.Lv_t4:
        mov     [rip+lkset_tail], rax
        mov     rdi, [rip+shell_ptr]        # --- shell: LK_SHELL, else $SHELL, else /bin/sh
        test    rdi, rdi
        jnz     .Lv_sh1
        mov     rdi, [rip+env_shell_ptr]
        test    rdi, rdi
        jz      .Lv_shdef
.Lv_sh1:
        call    shell_ok
        test    eax, eax
        jnz     .Lv_shset
.Lv_shdef:
        lea     rdi, [rip+s_bin_sh]
.Lv_shset:
        mov     [rip+shell_final], rdi
        mov     rdi, [rip+shargs_ptr]       # --- shell flags: "-" + 1..15 letters/digits
        test    rdi, rdi
        jz      .Lv_fdef
        cmp     byte ptr [rdi], '-'
        jne     .Lv_fdef
        call    strlen
        cmp     rax, 2
        jb      .Lv_fdef
        cmp     rax, 16
        ja      .Lv_fdef
        lea     rsi, [rdi+1]
.Lv_fchk:
        movzx   eax, byte ptr [rsi]
        test    eax, eax
        jz      .Lv_fset
        cmp     al, '0'
        jb      .Lv_fdef
        cmp     al, '9'
        jbe     .Lv_fnext
        cmp     al, 'A'
        jb      .Lv_fdef
        cmp     al, 'Z'
        jbe     .Lv_fnext
        cmp     al, 'a'
        jb      .Lv_fdef
        cmp     al, 'z'
        ja      .Lv_fdef
.Lv_fnext:
        inc     rsi
        jmp     .Lv_fchk
.Lv_fdef:
        lea     rdi, [rip+s_def_shargs]
.Lv_fset:
        mov     [rip+shargs_final], rdi
        xor     r9d, r9d                    # --- colors: name -> SGR sequence
.Lv_c:
        cmp     r9, 4
        jae     .Lv_done
        lea     rax, [rip+col_ptr]
        mov     rdi, [rax+r9*8]
        test    rdi, rdi
        jnz     .Lv_c2
        lea     rax, [rip+col_defaults]
        mov     rdi, [rax+r9*8]
.Lv_c2:
        xor     eax, eax
        test    rdi, rdi
        jz      .Lv_cs
        call    lookup_color                # unknown name => 0 => no color
.Lv_cs:
        lea     rcx, [rip+color_sgr]
        mov     [rcx+r9*8], rax
        inc     r9
        jmp     .Lv_c
.Lv_done:
        ret

# ---------------------------------------------------------------------
# read_conf_raw(rdi=dst[CONFMAX+1]) -> rax = length (NUL terminated) / -1
# ---------------------------------------------------------------------
read_conf_raw:
        push    rbx
        push    r12
        push    r13
        mov     r13, rdi
        mov     eax, SYS_open
        lea     rdi, [rip+confpath]
        mov     esi, O_RDONLY|O_CLOEXEC
        xor     edx, edx
        syscall
        test    rax, rax
        js      .Lrc_fail
        mov     rbx, rax
        xor     r12d, r12d
.Lrc_rd:
        mov     rdx, CONFMAX
        sub     rdx, r12
        jz      .Lrc_close                  # buffer full: truncate
        mov     rsi, r13
        add     rsi, r12
        xor     eax, eax                    # SYS_read
        mov     rdi, rbx
        syscall
        cmp     rax, EINTR_NEG
        je      .Lrc_rd
        test    rax, rax
        jle     .Lrc_close
        add     r12, rax
        jmp     .Lrc_rd
.Lrc_close:
        mov     eax, SYS_close
        mov     rdi, rbx
        syscall
        mov     byte ptr [r13+r12], 0
        mov     rax, r12
        jmp     .Lrc_out
.Lrc_fail:
        mov     rax, -1
.Lrc_out:
        pop     r13
        pop     r12
        pop     rbx
        ret

# load_config(): read lk.conf into confbuf; missing or empty => default_conf
load_config:
        lea     rdi, [rip+confbuf]
        call    read_conf_raw
        test    rax, rax
        jg      .Lld_out
        lea     rdi, [rip+confbuf]
        lea     rsi, [rip+default_conf]
        lea     rdx, [rip+confbuf+CONFMAX]
        call    bcopy_z
        mov     byte ptr [rax], 0
.Lld_out:
        ret

# build_conf_path(): confpath = $HOME/.config/logklerk/lk.conf ; tmppath = confpath + ".tmp"
build_conf_path:
        lea     rdi, [rip+confpath]
        mov     rsi, [rip+home_ptr]
        lea     rdx, [rip+confpath+PATHMAX-16]
        call    bcopy_z
        test    rax, rax
        jz      .Lbc_err
        mov     rdi, rax
        lea     rsi, [rip+s_conf_suffix]
        lea     rdx, [rip+confpath+PATHMAX-16]
        call    bcopy_z
        test    rax, rax
        jz      .Lbc_err
        mov     byte ptr [rax], 0
        lea     rdi, [rip+tmppath]
        lea     rsi, [rip+confpath]
        lea     rdx, [rip+tmppath+PATHMAX-8]
        call    bcopy_z
        test    rax, rax
        jz      .Lbc_err
        mov     rdi, rax
        lea     rsi, [rip+s_tmp_ext]
        lea     rdx, [rip+tmppath+PATHMAX-1]
        call    bcopy_z
        mov     byte ptr [rax], 0
        ret
.Lbc_err:
        DIE     m_dirlong, m_dirlong_len, 1

# ---------------------------------------------------------------------
# build_dir(): expand LK_DIR ("$HOME" or "~" prefix) into pathbuf, make
# sure it is absolute and ends with '/', and store its length in dir_len.
# ---------------------------------------------------------------------
build_dir:
        push    rbx
        push    r12
        mov     rbx, [rip+dir_ptr]
        test    rbx, rbx
        jz      .Lbd_usedef
        cmp     byte ptr [rbx], 0
        jne     .Lbd_have
.Lbd_usedef:
        lea     rbx, [rip+s_default_dir]
.Lbd_have:
        mov     r12, rbx                    # keep the original pointer
        mov     rdi, rbx
        lea     rsi, [rip+s_homevar]
        call    starts_with
        test    eax, eax
        jz      .Lbd_tilde
        add     rbx, rcx
        jmp     .Lbd_chkrest
.Lbd_tilde:
        cmp     byte ptr [rbx], '~'
        jne     .Lbd_literal
        inc     rbx
.Lbd_chkrest:
        mov     al, [rbx]
        test    al, al
        jz      .Lbd_home
        cmp     al, '/'
        je      .Lbd_home
        mov     rbx, r12                    # e.g. "$HOMEX": treat as a literal path
        jmp     .Lbd_literal
.Lbd_home:
        mov     rsi, [rip+home_ptr]
        lea     rdi, [rip+pathbuf]
        lea     rdx, [rip+pathbuf+PATHMAX-PATH_RESERVE]
        call    bcopy_z
        test    rax, rax
        jz      .Lbd_err
        mov     rdi, rax
        mov     rsi, rbx
        lea     rdx, [rip+pathbuf+PATHMAX-PATH_RESERVE]
        call    bcopy_z
        jmp     .Lbd_tail
.Lbd_literal:
        lea     rdi, [rip+pathbuf]
        mov     rsi, rbx
        lea     rdx, [rip+pathbuf+PATHMAX-PATH_RESERVE]
        call    bcopy_z
.Lbd_tail:
        test    rax, rax
        jz      .Lbd_err
        mov     rdi, rax
        lea     rcx, [rip+pathbuf]
        cmp     rdi, rcx
        je      .Lbd_err                    # empty LK_DIR
        cmp     byte ptr [rcx], '/'
        jne     .Lbd_rel                    # relative paths would move with `cd`
        cmp     byte ptr [rdi-1], '/'
        je      .Lbd_term
        mov     byte ptr [rdi], '/'
        inc     rdi
.Lbd_term:
        mov     byte ptr [rdi], 0
        sub     rdi, rcx
        mov     [rip+dir_len], rdi
        pop     r12
        pop     rbx
        ret
.Lbd_err:
        DIE     m_dirlong, m_dirlong_len, 1
.Lbd_rel:
        DIE     m_dirrel, m_dirrel_len, 1

# mkdir_p(rdi=buf, rsi=len): mkdir -p (mode 0700) for every '/' at index 1..len-1.
# Errors are ignored here; a real failure shows up clearly at open().
# CLOBBER: rax, rcx, rdx, rsi, rdi, r8-r11
mkdir_p:
        mov     r10, rdi
        mov     r9, rsi
        mov     r8d, 1
.Lmk_l:
        cmp     r8, r9
        jae     .Lmk_d
        cmp     byte ptr [r10+r8], '/'
        jne     .Lmk_n
        mov     byte ptr [r10+r8], 0        # temporarily cut the path here
        mov     eax, SYS_mkdir
        mov     rdi, r10
        mov     esi, 0700
        syscall
        mov     byte ptr [r10+r8], '/'
.Lmk_n:
        inc     r8
        jmp     .Lmk_l
.Lmk_d:
        ret

# init_config(): (re)load the whole configuration.  Safe to call again
# for the reload that follows "lkset".
init_config:
        mov     qword ptr [rip+tax_count], 0
        mov     qword ptr [rip+dir_ptr], 0
        mov     qword ptr [rip+name_fmt_ptr], 0
        mov     qword ptr [rip+ext_ptr], 0
        mov     qword ptr [rip+shell_ptr], 0
        mov     qword ptr [rip+shargs_ptr], 0
        lea     rax, [rip+col_ptr]
        mov     qword ptr [rax], 0
        mov     qword ptr [rax+8], 0
        mov     qword ptr [rax+16], 0
        mov     qword ptr [rax+24], 0
        mov     qword ptr [rip+tail_lines], 3
        mov     qword ptr [rip+lkset_tail], 3
        call    load_config
        call    parse_config
        call    validate_settings
        call    build_dir
        lea     rdi, [rip+pathbuf]
        mov     rsi, [rip+dir_len]
        call    mkdir_p
        ret

# ---------------------------------------------------------------------
# show_tail(edi=1 => print "logged into <file>" first)
# Prints the last LK_TAIL_LINES rows of the active log file (reads a
# window of TAILWIN bytes from the end).  The newest row gets "[>] ".
# ---------------------------------------------------------------------
show_tail:
        push    rbx
        push    r12
        push    r13
        push    r14
        push    r15
        mov     r15d, edi
        cmp     qword ptr [rip+tail_lines], 0
        je      .Lst_ret
        cmp     byte ptr [rip+curname], 0
        je      .Lst_ret
        lea     rdi, [rip+pathbuf]          # rebuild dir + file name
        add     rdi, [rip+dir_len]
        lea     rsi, [rip+curname]
        lea     rdx, [rip+pathbuf+PATHMAX-1]
        call    bcopy_z
        test    rax, rax
        jz      .Lst_ret
        mov     byte ptr [rax], 0
        test    r15d, r15d
        jz      .Lst_open
        lea     rdi, [rip+s_loggedinto]
        call    out_cstr
        lea     rdi, [rip+pathbuf]
        call    out_cstr
        mov     edi, 10
        call    out_ch
.Lst_open:
        mov     eax, SYS_open
        lea     rdi, [rip+pathbuf]
        mov     esi, O_RDONLY|O_CLOEXEC|O_NOFOLLOW
        xor     edx, edx
        syscall
        test    rax, rax
        js      .Lst_flush
        mov     rbx, rax
        mov     eax, SYS_lseek              # file size = lseek(fd, 0, SEEK_END)
        mov     rdi, rbx
        xor     esi, esi
        mov     edx, 2
        syscall
        test    rax, rax
        js      .Lst_closeflush
        mov     r12, rax
        xor     r13d, r13d                  # start offset of the window
        cmp     r12, TAILWIN
        jbe     .Lst_seek
        mov     r13, r12
        sub     r13, TAILWIN
.Lst_seek:
        mov     eax, SYS_lseek
        mov     rdi, rbx
        mov     rsi, r13
        xor     edx, edx                    # SEEK_SET
        syscall
        xor     r14d, r14d                  # bytes read
.Lst_rd:
        mov     rdx, TAILWIN
        sub     rdx, r14
        jz      .Lst_rdd
        lea     rsi, [rip+tailbuf]
        add     rsi, r14
        xor     eax, eax
        mov     rdi, rbx
        syscall
        cmp     rax, EINTR_NEG
        je      .Lst_rd
        test    rax, rax
        jle     .Lst_rdd
        add     r14, rax
        jmp     .Lst_rd
.Lst_rdd:
        mov     eax, SYS_close
        mov     rdi, rbx
        syscall
        xor     r10d, r10d                  # p0 = start of the first complete row
        lea     rsi, [rip+tailbuf]
        test    r13, r13
        jz      .Lst_p0ok
        xor     ecx, ecx                    # window starts mid-file: skip the partial first row
.Lst_fnl:
        cmp     rcx, r14
        jae     .Lst_flush
        cmp     byte ptr [rsi+rcx], 10
        je      .Lst_fnl2
        inc     rcx
        jmp     .Lst_fnl
.Lst_fnl2:
        lea     r10, [rcx+1]
.Lst_p0ok:
        mov     r8, r14                     # end of the data
        cmp     r8, r10
        jbe     .Lst_flush
        cmp     byte ptr [rsi+r8-1], 10
        jne     .Lst_col0
        dec     r8
.Lst_col0:
        xor     r11d, r11d                  # rows collected
.Lst_cl:                                    # collect rows backwards
        cmp     r11, [rip+tail_lines]
        jae     .Lst_print
        cmp     r8, r10
        jbe     .Lst_print
        mov     r9, r8
.Lst_sb:
        cmp     r9, r10
        jbe     .Lst_sbd
        cmp     byte ptr [rsi+r9-1], 10
        je      .Lst_sbd
        dec     r9
        jmp     .Lst_sb
.Lst_sbd:
        cmp     r9, r8
        jae     .Lst_skipe                  # empty line
        lea     rax, [rip+tl_s]
        mov     [rax+r11*8], r9
        lea     rax, [rip+tl_e]
        mov     [rax+r11*8], r8
        inc     r11
.Lst_skipe:
        cmp     r9, r10
        jbe     .Lst_print
        lea     r8, [r9-1]
        jmp     .Lst_cl
.Lst_print:                                 # print oldest first
        mov     r12, r11
.Lst_pl:
        test    r12, r12
        jz      .Lst_flush
        dec     r12
        lea     rax, [rip+tl_s]
        mov     rsi, [rax+r12*8]
        lea     rax, [rip+tl_e]
        mov     rdx, [rax+r12*8]
        sub     rdx, rsi
        lea     rcx, [rip+tailbuf]
        add     rsi, rcx
        movzx   eax, byte ptr [rsi]         # a data row starts with a digit (skips the header)
        sub     eax, '0'
        cmp     eax, 9
        ja      .Lst_pl
        mov     rbx, rsi
        mov     r13, rdx
        test    r12, r12
        jnz     .Lst_old
        lea     rdi, [rip+s_pfx_new]
        jmp     .Lst_pp
.Lst_old:
        lea     rdi, [rip+s_pfx_old]
.Lst_pp:
        call    out_cstr
        mov     rsi, rbx
        mov     rdx, r13
        call    print_row
        jmp     .Lst_pl
.Lst_closeflush:
        mov     eax, SYS_close
        mov     rdi, rbx
        syscall
.Lst_flush:
        call    out_flush
.Lst_ret:
        pop     r15
        pop     r14
        pop     r13
        pop     r12
        pop     rbx
        ret

# ---------------------------------------------------------------------
# spawn_wait(): fork + execve(exec_path, exec_argv, envp) + wait4.
# The result lands in last_status (exit code, or 128+signal).  stdout is
# flushed first so output stays in order.
# ---------------------------------------------------------------------
spawn_wait:
        call    out_flush
        mov     eax, SYS_fork
        syscall
        test    rax, rax
        js      .Lsw2_err
        jz      .Lsw2_child
        mov     rdi, rax                    # pid
.Lsw2_w:
        mov     eax, SYS_wait4
        lea     rsi, [rip+wstatus]
        xor     edx, edx
        xor     r10d, r10d
        syscall
        cmp     rax, EINTR_NEG
        je      .Lsw2_w                     # rdi (pid) survives the syscall
        test    rax, rax
        js      .Lsw2_err
        mov     eax, [rip+wstatus]
        mov     ecx, eax
        and     ecx, 0x7f
        jz      .Lsw2_exit
        add     ecx, 128                    # killed by a signal
        mov     [rip+last_status], rcx
        ret
.Lsw2_exit:
        shr     eax, 8
        and     eax, 0xff
        mov     [rip+last_status], rax
        ret
.Lsw2_child:
        mov     rdi, [rip+exec_path]
        lea     rsi, [rip+exec_argv]
        mov     rdx, [rip+envp_ptr]
        mov     eax, SYS_execve
        syscall
        ERR     m_execfail, m_execfail_len  # execve only returns on failure
        mov     edi, 127
        mov     eax, SYS_exit
        syscall
.Lsw2_err:
        ERR     m_fork, m_fork_len
        mov     qword ptr [rip+last_status], 1
        ret

# ---------------------------------------------------------------------
# run_shell_line(rdi=line cstr): run a typed line in the user's shell.
#     <shell> <flags> <wrapper script> <first word> <line>
# <flags> is LK_SHELL_ARGS ("-ic" by default = interactive, so the
# aliases and functions from ~/.bashrc / ~/.zshrc exist; use "-lic" to
# also read the login files such as ~/.profile).  When stdin is not a
# terminal plain "-c" is used instead: no rc files, no job-control noise.
# The first word comes from h_toklen (set by handle_line).
# The result is in last_status; NOT_A_COMMAND means "just a note".
# ---------------------------------------------------------------------
run_shell_line:
        push    rbx
        mov     rbx, rdi
        lea     rdi, [rip+fw_buf]
        mov     rcx, [rip+h_toklen]
        cmp     rcx, FW_MAX
        ja      .Lrs_empty                  # too long: let the script treat it as shell syntax
        mov     rsi, rbx
        rep movsb
.Lrs_empty:
        mov     byte ptr [rdi], 0
        mov     rax, [rip+shell_final]
        mov     [rip+exec_path], rax
        lea     rdx, [rip+exec_argv]
        mov     [rdx], rax                  # argv[0] = the shell
        mov     rax, [rip+shargs_final]
        cmp     qword ptr [rip+tty_in], 0
        jne     .Lrs_flags
        lea     rax, [rip+s_dash_c]
.Lrs_flags:
        mov     [rdx+8], rax
        lea     rax, [rip+s_sh_script]
        mov     [rdx+16], rax
        lea     rax, [rip+fw_buf]
        mov     [rdx+24], rax
        mov     [rdx+32], rbx
        mov     qword ptr [rdx+40], 0
        call    spawn_wait
        pop     rbx
        ret

# run_cli(): /bin/sh -c '<cli script>' lk <argv[1..]>  (arguments keep their quoting)
run_cli:
        mov     rcx, [rip+argc]
        cmp     rcx, 65
        ja      .Lrc2_many
        lea     rax, [rip+s_bin_sh]
        mov     [rip+exec_path], rax
        lea     rdx, [rip+exec_argv]
        lea     rax, [rip+s_sh_name]
        mov     [rdx], rax
        lea     rax, [rip+s_dash_c]
        mov     [rdx+8], rax
        lea     rax, [rip+s_cli_script]
        mov     [rdx+16], rax
        lea     rax, [rip+s_lk]
        mov     [rdx+24], rax
        mov     r8, [rip+argv_ptr]
        mov     r9d, 1
.Lrc2_l:
        cmp     r9, rcx
        jae     .Lrc2_end
        mov     rax, [r8+r9*8]
        mov     [rdx+r9*8+24], rax          # exec_argv[3+i] = argv[i]
        inc     r9
        jmp     .Lrc2_l
.Lrc2_end:
        mov     qword ptr [rdx+r9*8+24], 0
        jmp     spawn_wait
.Lrc2_many:
        ERR     m_toomany, m_toomany_len
        mov     qword ptr [rip+last_status], 2
        ret

# do_cd(rdi=argument cstr): builtin cd.  Empty or "~" => $HOME, "~/x" => $HOME/x
do_cd:
        push    rbx
        mov     rbx, rdi
        cmp     byte ptr [rbx], 0
        je      .Lcd_home
        cmp     byte ptr [rbx], '~'
        jne     .Lcd_lit
        cmp     byte ptr [rbx+1], 0
        je      .Lcd_home
        cmp     byte ptr [rbx+1], '/'
        jne     .Lcd_lit
        lea     rdi, [rip+pbuf2]
        mov     rsi, [rip+home_ptr]
        lea     rdx, [rip+pbuf2+PATHMAX-1]
        call    bcopy_z
        test    rax, rax
        jz      .Lcd_err
        mov     rdi, rax
        lea     rsi, [rbx+1]
        lea     rdx, [rip+pbuf2+PATHMAX-1]
        call    bcopy_z
        test    rax, rax
        jz      .Lcd_err
        mov     byte ptr [rax], 0
        lea     rdi, [rip+pbuf2]
        jmp     .Lcd_go
.Lcd_home:
        mov     rdi, [rip+home_ptr]
        jmp     .Lcd_go
.Lcd_lit:
        mov     rdi, rbx
.Lcd_go:
        mov     eax, SYS_chdir
        syscall
        test    rax, rax
        jns     .Lcd_ok
.Lcd_err:
        ERR     m_cd, m_cd_len
.Lcd_ok:
        pop     rbx
        ret

# ---------------------------------------------------------------------
# is_tax_hdr(rdi=start of the trimmed line, rsi=end of the line)
#   -> eax = 1 if the line is "[taxonomy]".   CLOBBER: rax, rdx, rdi
# ---------------------------------------------------------------------
is_tax_hdr:
        lea     rdx, [rip+s_sec_taxonomy]
.Lth_l:
        mov     al, [rdx]
        test    al, al
        jz      .Lth_tail
        cmp     rdi, rsi
        jae     .Lth_no
        cmp     al, [rdi]
        jne     .Lth_no
        inc     rdi
        inc     rdx
        jmp     .Lth_l
.Lth_tail:                                  # only blanks may follow the "]"
        cmp     rdi, rsi
        jae     .Lth_yes
        mov     al, [rdi]
        cmp     al, ' '
        je      .Lth_t
        cmp     al, 9
        je      .Lth_t
        cmp     al, 13
        jne     .Lth_no
.Lth_t:
        inc     rdi
        jmp     .Lth_tail
.Lth_yes:
        mov     eax, 1
        ret
.Lth_no:
        xor     eax, eax
        ret

# line_key_match(rdi=line start, rsi=line end, rdx=key cstr)
#   -> eax = 1 if the line starts with  key [blanks] '='.   CLOBBER: rax, rdx, rdi
line_key_match:
.Lkm_l:
        mov     al, [rdx]
        test    al, al
        jz      .Lkm_after
        cmp     rdi, rsi
        jae     .Lkm_no
        cmp     al, [rdi]
        jne     .Lkm_no
        inc     rdi
        inc     rdx
        jmp     .Lkm_l
.Lkm_after:
        cmp     rdi, rsi
        jae     .Lkm_no
        mov     al, [rdi]
        cmp     al, '='
        je      .Lkm_yes
        cmp     al, ' '
        je      .Lkm_w
        cmp     al, 9
        jne     .Lkm_no
.Lkm_w:
        inc     rdi
        jmp     .Lkm_after
.Lkm_yes:
        mov     eax, 1
        ret
.Lkm_no:
        xor     eax, eax
        ret

# keychar_ok(dil) -> eax = 1 for [A-Za-z0-9_-].   CLOBBER: eax
keychar_ok:
        movzx   eax, dil
        cmp     al, '-'
        je      .Lkc2_yes
        cmp     al, '_'
        je      .Lkc2_yes
        cmp     al, '0'
        jb      .Lkc2_no
        cmp     al, '9'
        jbe     .Lkc2_yes
        cmp     al, 'A'
        jb      .Lkc2_no
        cmp     al, 'Z'
        jbe     .Lkc2_yes
        cmp     al, 'a'
        jb      .Lkc2_no
        cmp     al, 'z'
        jbe     .Lkc2_yes
.Lkc2_no:
        xor     eax, eax
        ret
.Lkc2_yes:
        mov     eax, 1
        ret

# ---------------------------------------------------------------------
# cmd_lkset(rdi=arguments cstr, writable): "taxonomy key=\"Value\""
# Rewrites lk.conf (temporary file + atomic rename) and then RELOADS the
# configuration.  A key that already exists is replaced in place, a new
# key is appended to the end of the [taxonomy] section.
# ---------------------------------------------------------------------
cmd_lkset:
        push    rbx
        push    r12
        push    r13
        push    r14
        push    r15
        call    skip_ws
        mov     rbx, rdi
        lea     rsi, [rip+s_taxonomy]
        call    starts_with
        test    eax, eax
        jz      .Lls_usage
        add     rbx, rcx
        mov     al, [rbx]
        cmp     al, ' '
        je      .Lls_a
        cmp     al, 9
        jne     .Lls_usage
.Lls_a:
        mov     rdi, rbx
        call    skip_ws
        mov     rbx, rdi
        mov     r12, rbx                    # start of the key
.Lls_k:
        mov     al, [rbx]
        test    al, al
        jz      .Lls_usage
        cmp     al, '='
        je      .Lls_keq
        movzx   edi, al
        call    keychar_ok
        test    eax, eax
        jz      .Lls_usage
        inc     rbx
        jmp     .Lls_k
.Lls_keq:
        mov     r13, rbx
        sub     r13, r12                    # key length
        jz      .Lls_usage
        cmp     r13, 32
        ja      .Lls_usage
        mov     byte ptr [rbx], 0           # terminate the key
        inc     rbx
        mov     rdi, rbx
        call    skip_ws
        mov     rbx, rdi
        cmp     byte ptr [rbx], '"'
        jne     .Lls_v1
        inc     rbx
.Lls_v1:
        mov     r14, rbx                    # start of the value
        mov     rdi, rbx
        call    strlen
        lea     r15, [rbx+rax]              # end of the value
.Lls_vt:                                    # trim trailing blanks, then one closing quote
        cmp     r15, r14
        jbe     .Lls_vd
        mov     al, [r15-1]
        cmp     al, ' '
        je      .Lls_vtz
        cmp     al, 9
        jne     .Lls_vq
.Lls_vtz:
        dec     r15
        jmp     .Lls_vt
.Lls_vq:
        cmp     byte ptr [r15-1], '"'
        jne     .Lls_vd
        dec     r15
.Lls_vd:
        mov     byte ptr [r15], 0
        mov     rax, r15
        sub     rax, r14
        jz      .Lls_usage
        cmp     rax, 128
        ja      .Lls_usage
        mov     rsi, r14                    # no control characters / double quotes in the value
.Lls_vc:
        mov     al, [rsi]
        test    al, al
        jz      .Lls_vok
        cmp     al, 0x20
        jb      .Lls_usage
        cmp     al, '"'
        je      .Lls_usage
        inc     rsi
        jmp     .Lls_vc
.Lls_vok:
        lea     rsi, [rip+s_reserved]       # reserved words
.Lls_rs:
        cmp     byte ptr [rsi], 0
        je      .Lls_build
        mov     rdi, r12
        call    streq
        test    eax, eax
        jnz     .Lls_resv
.Lls_rs2:
        cmp     byte ptr [rsi], 0
        je      .Lls_rs3
        inc     rsi
        jmp     .Lls_rs2
.Lls_rs3:
        inc     rsi
        jmp     .Lls_rs
.Lls_build:
        # new entry text   key="value"\n   goes into entrybuf
        lea     rdi, [rip+entrybuf]
        mov     rsi, r12
        lea     rdx, [rip+entrybuf+ENTRYMAX-8]
        call    bcopy_z
        mov     rdi, rax
        mov     word ptr [rdi], 0x223d      # ="
        add     rdi, 2
        mov     rsi, r14
        lea     rdx, [rip+entrybuf+ENTRYMAX-8]
        call    bcopy_z
        mov     rdi, rax
        mov     byte ptr [rdi], '"'
        mov     byte ptr [rdi+1], 10
        add     rdi, 2
        lea     rax, [rip+entrybuf]
        sub     rdi, rax
        mov     [rip+ks_elen], rdi
        # read the raw config (or the default text when there is none)
        lea     rdi, [rip+rawbuf]
        call    read_conf_raw
        test    rax, rax
        jg      .Lls_have
        lea     rdi, [rip+rawbuf]
        lea     rsi, [rip+default_conf]
        lea     rdx, [rip+rawbuf+CONFMAX]
        call    bcopy_z
        mov     byte ptr [rax], 0
        lea     rcx, [rip+rawbuf]
        sub     rax, rcx
.Lls_have:
        mov     [rip+ks_rawlen], rax
        lea     r13, [rip+rawbuf]
        add     r13, rax                    # end of the raw text
        lea     rbx, [rip+rawbuf]
        xor     r14d, r14d                  # 1 = inside [taxonomy]
        mov     qword ptr [rip+ks_keyfound], 0
        mov     qword ptr [rip+ks_taxfound], 0
        mov     qword ptr [rip+ks_inspos], 0
.Lls_sc:                                    # --- scan the file line by line
        cmp     rbx, r13
        jae     .Lls_sc_done
        mov     r8, rbx                     # line start
        mov     rsi, rbx
.Lls_se:
        cmp     rsi, r13
        jae     .Lls_see
        cmp     byte ptr [rsi], 10
        je      .Lls_see
        inc     rsi
        jmp     .Lls_se
.Lls_see:
        mov     r9, rsi                     # line end
        lea     r10, [rsi+1]
        cmp     rsi, r13
        jb      .Lls_sn
        mov     r10, rsi
.Lls_sn:
        mov     rbx, r10                    # next line
        mov     rsi, r8
.Lls_ts:                                    # skip leading blanks
        cmp     rsi, r9
        jae     .Lls_sc                     # blank line
        mov     al, [rsi]
        cmp     al, ' '
        je      .Lls_tsn
        cmp     al, 9
        je      .Lls_tsn
        cmp     al, 13
        jne     .Lls_have2
.Lls_tsn:
        inc     rsi
        jmp     .Lls_ts
.Lls_have2:
        cmp     al, '['
        jne     .Lls_body
        mov     rdi, rsi
        mov     rsi, r9
        call    is_tax_hdr
        xor     r14d, r14d
        test    eax, eax
        jz      .Lls_sc
        mov     r14d, 1
        mov     qword ptr [rip+ks_taxfound], 1
        mov     [rip+ks_inspos], rbx        # insertion point: just after the header
        jmp     .Lls_sc
.Lls_body:
        test    r14d, r14d
        jz      .Lls_sc
        mov     [rip+ks_inspos], rbx        # ... or after the last non-blank row of the section
        cmp     qword ptr [rip+ks_keyfound], 0
        jne     .Lls_sc
        cmp     al, '#'
        je      .Lls_sc
        cmp     al, ';'
        je      .Lls_sc
        mov     rdi, rsi
        mov     rsi, r9
        mov     rdx, r12
        call    line_key_match
        test    eax, eax
        jz      .Lls_sc
        mov     [rip+ks_repls], r8          # the line to replace
        mov     [rip+ks_reple], rbx
        mov     qword ptr [rip+ks_keyfound], 1
        jmp     .Lls_sc
.Lls_sc_done:                               # --- compose the new text in newbuf
        lea     rdi, [rip+newbuf]
        cmp     qword ptr [rip+ks_keyfound], 0
        jne     .Lls_caseA
        cmp     qword ptr [rip+ks_taxfound], 0
        jne     .Lls_caseB
        # case C: no [taxonomy] section yet -> append a new one
        lea     rsi, [rip+rawbuf]
        mov     rcx, [rip+ks_rawlen]
        call    bcopy_n
        test    rax, rax
        jz      .Lls_big
        mov     rdi, rax
        cmp     qword ptr [rip+ks_rawlen], 0
        je      .Lls_c2
        cmp     byte ptr [rdi-1], 10
        je      .Lls_c2
        lea     rsi, [rip+s_nl]
        mov     ecx, 1
        call    bcopy_n
        test    rax, rax
        jz      .Lls_big
        mov     rdi, rax
.Lls_c2:
        lea     rsi, [rip+s_taxhdr_nl]
        mov     ecx, s_taxhdr_nl_len
        call    bcopy_n
        test    rax, rax
        jz      .Lls_big
        mov     rdi, rax
        lea     rsi, [rip+entrybuf]
        mov     rcx, [rip+ks_elen]
        call    bcopy_n
        test    rax, rax
        jz      .Lls_big
        mov     rdi, rax
        jmp     .Lls_write
.Lls_caseA:                                 # replace the existing line
        lea     rsi, [rip+rawbuf]
        mov     rcx, [rip+ks_repls]
        sub     rcx, rsi
        call    bcopy_n
        test    rax, rax
        jz      .Lls_big
        mov     rdi, rax
        lea     rsi, [rip+entrybuf]
        mov     rcx, [rip+ks_elen]
        call    bcopy_n
        test    rax, rax
        jz      .Lls_big
        mov     rdi, rax
        mov     rsi, [rip+ks_reple]
        lea     rcx, [rip+rawbuf]
        add     rcx, [rip+ks_rawlen]
        sub     rcx, rsi
        call    bcopy_n
        test    rax, rax
        jz      .Lls_big
        mov     rdi, rax
        jmp     .Lls_write
.Lls_caseB:                                 # insert at the end of the section
        lea     rsi, [rip+rawbuf]
        mov     rcx, [rip+ks_inspos]
        sub     rcx, rsi
        call    bcopy_n
        test    rax, rax
        jz      .Lls_big
        mov     rdi, rax
        mov     rax, [rip+ks_inspos]
        cmp     byte ptr [rax-1], 10
        je      .Lls_b2
        lea     rsi, [rip+s_nl]             # the section ended without a newline
        mov     ecx, 1
        call    bcopy_n
        test    rax, rax
        jz      .Lls_big
        mov     rdi, rax
.Lls_b2:
        lea     rsi, [rip+entrybuf]
        mov     rcx, [rip+ks_elen]
        call    bcopy_n
        test    rax, rax
        jz      .Lls_big
        mov     rdi, rax
        mov     rsi, [rip+ks_inspos]
        lea     rcx, [rip+rawbuf]
        add     rcx, [rip+ks_rawlen]
        sub     rcx, rsi
        call    bcopy_n
        test    rax, rax
        jz      .Lls_big
        mov     rdi, rax
.Lls_write:
        lea     rax, [rip+newbuf]
        sub     rdi, rax
        mov     r13, rdi                    # length of the new config
        cmp     r13, CONFMAX                # also protects a truncated read from losing data
        ja      .Lls_big
        lea     rdi, [rip+confpath]
        call    strlen
        lea     rdi, [rip+confpath]
        mov     rsi, rax
        call    mkdir_p
        mov     eax, SYS_unlink             # drop a stale/planted .tmp first
        lea     rdi, [rip+tmppath]
        syscall
        mov     eax, SYS_open
        lea     rdi, [rip+tmppath]
        mov     esi, O_WRONLY|O_CREAT|O_EXCL|O_CLOEXEC|O_NOFOLLOW
        mov     edx, 0600
        syscall
        test    rax, rax
        js      .Lls_wfail
        mov     r12, rax
        mov     rdi, r12
        lea     rsi, [rip+newbuf]
        mov     rdx, r13
        call    write_all
        mov     r14, rax
        mov     eax, SYS_close
        mov     rdi, r12
        syscall
        test    r14, r14
        jnz     .Lls_wfail_unl
        mov     eax, SYS_rename             # atomic replace
        lea     rdi, [rip+tmppath]
        lea     rsi, [rip+confpath]
        syscall
        test    rax, rax
        js      .Lls_wfail_unl
        call    init_config                 # RELOAD the configuration
        lea     rdi, [rip+s_taxblock]
        call    out_cstr
        mov     r12, [rip+tax_count]
        mov     rbx, r12
        sub     rbx, [rip+lkset_tail]       # show the last LKSET_TAIL_LINES entries
        jns     .Lls_pb
        xor     ebx, ebx
.Lls_pb:
        cmp     rbx, r12
        jae     .Lls_pdone
        lea     rax, [rip+tax_keys]
        mov     rdi, [rax+rbx*8]
        call    out_cstr
        lea     rsi, [rip+s_eqq]
        mov     edx, 2
        call    out_bytes
        lea     rax, [rip+tax_vals]
        mov     rdi, [rax+rbx*8]
        call    out_cstr
        lea     rsi, [rip+s_qnl]
        mov     edx, 2
        call    out_bytes
        inc     rbx
        jmp     .Lls_pb
.Lls_pdone:
        call    out_flush
        jmp     .Lls_ret
.Lls_wfail_unl:
        mov     eax, SYS_unlink
        lea     rdi, [rip+tmppath]
        syscall
.Lls_wfail:
        ERR     m_conf_wr, m_conf_wr_len
        jmp     .Lls_ret
.Lls_big:
        ERR     m_conf_big, m_conf_big_len
        jmp     .Lls_ret
.Lls_resv:
        ERR     m_reserved, m_reserved_len
        jmp     .Lls_ret
.Lls_usage:
        ERR     m_lkset_usage, m_lkset_usage_len
.Lls_ret:
        pop     r15
        pop     r14
        pop     r13
        pop     r12
        pop     rbx
        ret

# ---------------------------------------------------------------------
# getc() -> eax = byte (0..255) or -1 (EOF).  Buffered read(0).
# ---------------------------------------------------------------------
getc:
        mov     rax, [rip+in_pos]
        cmp     rax, [rip+in_len]
        jb      .Lgc_have
        xor     eax, eax                    # SYS_read
        xor     edi, edi
        lea     rsi, [rip+inbuf]
        mov     edx, INBUF_SZ
        syscall
        cmp     rax, EINTR_NEG
        je      getc
        test    rax, rax
        jle     .Lgc_eof
        mov     [rip+in_len], rax
        xor     eax, eax
.Lgc_have:
        lea     rdx, [rip+inbuf]
        movzx   edx, byte ptr [rdx+rax]
        inc     rax
        mov     [rip+in_pos], rax
        mov     eax, edx
        ret
.Lgc_eof:
        mov     qword ptr [rip+in_len], 0
        mov     qword ptr [rip+in_pos], 0
        mov     eax, -1
        ret

# read_line() -> rax = length (linebuf is NUL terminated) / -1 on EOF.
# A line longer than LINEMAX is cut: the excess is dropped, line_trunc is
# set, and nothing is ever written outside linebuf.
read_line:
        push    rbx
        xor     ebx, ebx
        mov     qword ptr [rip+line_trunc], 0
.Lrl_c:
        call    getc
        cmp     eax, -1
        je      .Lrl_eof
        cmp     eax, 10
        je      .Lrl_done
        cmp     ebx, LINEMAX
        jae     .Lrl_drop
        lea     rdx, [rip+linebuf]
        mov     [rdx+rbx], al
        inc     ebx
        jmp     .Lrl_c
.Lrl_drop:
        mov     qword ptr [rip+line_trunc], 1
        jmp     .Lrl_c
.Lrl_eof:
        test    ebx, ebx
        jnz     .Lrl_done
        mov     rax, -1
        pop     rbx
        ret
.Lrl_done:
        lea     rdx, [rip+linebuf]
        test    ebx, ebx
        jz      .Lrl_term
        cmp     byte ptr [rdx+rbx-1], 13    # CRLF input
        jne     .Lrl_term
        dec     ebx
.Lrl_term:
        mov     byte ptr [rdx+rbx], 0
        mov     eax, ebx
        pop     rbx
        ret

# ---------------------------------------------------------------------
# handle_line(rdi=line, NUL terminated and trimmed; rsi=length > 0)
#   -> eax = 1 when the interactive loop must stop.
# Also used by the CLI mode (cli_flag = 1).
#
# The first word decides what happens (kind):
#   1 exit/quit          2 "lk" alone          3 lkc          4 lkset
#   6 cd (builtin)       5 taxonomy key        7 text inside a taxonomy mode
#   0 anything else
# Kinds 0 and 7 hand the line to the user's shell.  The first word is
# OPTIONAL as a command: when the shell cannot resolve it, the line is
# only a note, nothing is printed and nothing is run.
#   kind 0: logged as  none,"bash",...   (before running it)
#   kind 7: a real command is logged as none,"bash",... ; a note is logged
#           under the taxonomy.  The decision is only known after the shell
#           ran, so the START time is saved first and used for the row.
# Rows describing lk itself use tags "lk": lk,"lktags",... lk,"commands",...
# ---------------------------------------------------------------------
.macro EMITL tag, ctx
        lea     rdi, [rip+\tag]
        lea     rsi, [rip+\ctx]
        mov     rdx, r14
        mov     rcx, r15
        call    emit_entry
        test    rax, rax
        jnz     .Lhl_fatal
.endm

handle_line:
        push    rbx
        push    r12
        push    r13
        push    r14
        push    r15
        mov     r14, rdi                    # line
        mov     r15, rsi                    # line length
.Lhl_top:
        xor     ecx, ecx                    # length of the first word
.Lhl_t1:
        cmp     rcx, r15
        jae     .Lhl_t2
        mov     al, [r14+rcx]
        cmp     al, ' '
        je      .Lhl_t2
        cmp     al, 9
        je      .Lhl_t2
        inc     rcx
        jmp     .Lhl_t1
.Lhl_t2:
        mov     [rip+h_toklen], rcx
        lea     r12, [r14+rcx]              # r12 = rest of the line (after the blanks)
        mov     r13, r15
        sub     r13, rcx                    # r13 = its length
.Lhl_t3:
        test    r13, r13
        jz      .Lhl_t4
        mov     al, [r12]
        cmp     al, ' '
        je      .Lhl_t3s
        cmp     al, 9
        jne     .Lhl_t4
.Lhl_t3s:
        inc     r12
        dec     r13
        jmp     .Lhl_t3
.Lhl_t4:
        mov     rcx, [rip+h_toklen]
        mov     al, [r14+rcx]
        mov     [rip+h_savech], al
        mov     byte ptr [r14+rcx], 0       # the first word is a C string for now
        xor     ebx, ebx                    # kind
        cmp     qword ptr [rip+cli_flag], 0
        jne     .Lhl_nolk
        mov     rdi, r14
        lea     rsi, [rip+s_lk]
        call    streq
        test    eax, eax
        jz      .Lhl_nolk
        test    r13, r13
        jnz     .Lhl_strip
        mov     ebx, 2
        jmp     .Lhl_cls_done
.Lhl_strip:                                 # "lk gg x" => handle "gg x" (a loop, no recursion)
        mov     r14, r12
        mov     r15, r13
        jmp     .Lhl_top
.Lhl_nolk:
        cmp     qword ptr [rip+cli_flag], 0
        jne     .Lhl_cmds
        test    r13, r13
        jnz     .Lhl_cmds
        mov     rdi, r14
        lea     rsi, [rip+s_exit]
        call    streq
        test    eax, eax
        jnz     .Lhl_k1
        mov     rdi, r14
        lea     rsi, [rip+s_quit]
        call    streq
        test    eax, eax
        jz      .Lhl_cmds
.Lhl_k1:
        mov     ebx, 1
        jmp     .Lhl_cls_done
.Lhl_cmds:
        mov     rdi, r14
        lea     rsi, [rip+s_lkc]
        call    streq
        test    eax, eax
        jz      .Lhl_c2
        mov     ebx, 3
        jmp     .Lhl_cls_done
.Lhl_c2:
        mov     rdi, r14
        lea     rsi, [rip+s_lkset]
        call    streq
        test    eax, eax
        jz      .Lhl_c3
        mov     ebx, 4
        jmp     .Lhl_cls_done
.Lhl_c3:
        cmp     qword ptr [rip+cli_flag], 0
        jne     .Lhl_c4
        mov     rdi, r14
        lea     rsi, [rip+s_cd]
        call    streq
        test    eax, eax
        jz      .Lhl_c4
        mov     ebx, 6
        jmp     .Lhl_cls_done
.Lhl_c4:
        mov     rdi, r14
        call    tax_lookup
        test    rax, rax
        jz      .Lhl_c5
        mov     [rip+h_ctx], rax
        mov     ebx, 5
        jmp     .Lhl_cls_done
.Lhl_c5:
        cmp     qword ptr [rip+cli_flag], 0
        jne     .Lhl_cls_done
        cmp     byte ptr [rip+mode_key], 0
        je      .Lhl_cls_done
        mov     ebx, 7
.Lhl_cls_done:
        cmp     ebx, 5                      # kind 5 still needs the first word as a C string
        je      .Lhl_dispatch
        mov     rcx, [rip+h_toklen]
        mov     al, [rip+h_savech]
        mov     [r14+rcx], al               # restore the blank
.Lhl_dispatch:
        cmp     ebx, 1
        je      .Lhl_exit
        cmp     ebx, 2
        je      .Lhl_lk
        cmp     ebx, 3
        je      .Lhl_lkc
        cmp     ebx, 4
        je      .Lhl_lkset
        cmp     ebx, 5
        je      .Lhl_tax
        cmp     ebx, 6
        je      .Lhl_cd
        cmp     ebx, 7
        je      .Lhl_mode
        jmp     .Lhl_plain
.Lhl_exit:
        EMITL   s_lk, s_commands
        xor     edi, edi
        call    show_tail
        mov     eax, 1
        jmp     .Lhl_ret
.Lhl_lk:                                    # "lk" alone: leave the taxonomy mode
        cmp     byte ptr [rip+mode_key], 0
        je      .Lhl_lk2
        EMITL   s_lk, s_lktags
        mov     byte ptr [rip+mode_key], 0
        jmp     .Lhl_tail0
.Lhl_lk2:
        EMITL   s_lk, s_commands
        jmp     .Lhl_tail0
.Lhl_lkc:
        EMITL   s_lk, s_commands
        mov     rdi, r12
        call    cmd_lkc                     # implemented in src/modules/lkc.asm
        jmp     .Lhl_tail0
.Lhl_lkset:
        EMITL   s_lkset, s_taxonomy
        mov     rdi, r12
        call    cmd_lkset
        jmp     .Lhl_done0
.Lhl_tax:
        test    r13, r13
        jnz     .Lhl_oneshot
        cmp     qword ptr [rip+cli_flag], 0
        je      .Lhl_sw
        ERR     m_noact, m_noact_len        # "lk gg" without text
        mov     qword ptr [rip+exit_code], 2
        jmp     .Lhl_done0
.Lhl_sw:                                    # enter the taxonomy mode
        EMITL   s_lk, s_lktags
        lea     rdi, [rip+mode_key]
        mov     rsi, r14
        lea     rdx, [rip+mode_key+63]
        call    bcopy_z
        test    rax, rax
        jnz     .Lhl_sw2
        lea     rax, [rip+mode_key+63]
.Lhl_sw2:
        mov     byte ptr [rax], 0
        mov     edi, 1
        call    show_tail
        jmp     .Lhl_done0
.Lhl_oneshot:                               # "gg what is linux"
        mov     rdi, r14
        mov     rsi, [rip+h_ctx]
        mov     rdx, r12
        mov     rcx, r13
        call    emit_entry
        test    rax, rax
        jnz     .Lhl_fatal
        mov     rcx, [rip+h_toklen]
        mov     al, [rip+h_savech]
        mov     [r14+rcx], al
        jmp     .Lhl_tail0
.Lhl_cd:
        EMITL   s_none, s_bash
        cmp     qword ptr [rip+line_trunc], 0
        jne     .Lhl_skiprun
        mov     rdi, r12
        call    do_cd
        jmp     .Lhl_tail0
.Lhl_mode:                                  # text (or a command) inside a taxonomy mode
        lea     rdi, [rip+mode_key]
        call    tax_lookup
        test    rax, rax
        jnz     .Lhl_mode2
        mov     byte ptr [rip+mode_key], 0  # the key vanished from the config
        jmp     .Lhl_plain
.Lhl_mode2:
        mov     [rip+h_ctx], rax
        cmp     qword ptr [rip+line_trunc], 0
        jne     .Lhl_mtext                  # truncated: never executed, logged as text
        lea     rdi, [rip+ts_hold]
        call    fmt_time                    # remember the START time
        mov     rdi, r14
        call    run_shell_line
        mov     qword ptr [rip+ts_use_hold], 1
        cmp     qword ptr [rip+last_status], NOT_A_COMMAND
        je      .Lhl_mtext
        EMITL   s_none, s_bash              # it was a real command
        jmp     .Lhl_tail0
.Lhl_mtext:                                 # a note: log it under the taxonomy
        lea     rdi, [rip+mode_key]
        mov     rsi, [rip+h_ctx]
        mov     rdx, r14
        mov     rcx, r15
        call    emit_entry
        test    rax, rax
        jnz     .Lhl_fatal
        jmp     .Lhl_tail0
.Lhl_plain:
        EMITL   s_none, s_bash
        cmp     qword ptr [rip+cli_flag], 0
        jne     .Lhl_runcli
        cmp     qword ptr [rip+line_trunc], 0
        jne     .Lhl_skiprun
        mov     rdi, r14
        call    run_shell_line              # NOT_A_COMMAND is ignored: it was just a note
        jmp     .Lhl_tail0
.Lhl_skiprun:
        ERR     m_trunc, m_trunc_len
        jmp     .Lhl_tail0
.Lhl_runcli:
        call    run_cli
        mov     rax, [rip+last_status]
        cmp     rax, NOT_A_COMMAND          # "lk some words": a note, not a failure
        jne     .Lhl_setcode
        xor     eax, eax
.Lhl_setcode:
        mov     [rip+exit_code], rax
.Lhl_tail0:
        xor     edi, edi
        call    show_tail
.Lhl_done0:
        xor     eax, eax
        jmp     .Lhl_ret
.Lhl_fatal:
        mov     qword ptr [rip+exit_code], 1
        mov     eax, 1
.Lhl_ret:
        pop     r15
        pop     r14
        pop     r13
        pop     r12
        pop     rbx
        ret

# out_prompt(): "lk> " or "lk [[Context]] > "
out_prompt:
        push    rbx
        cmp     byte ptr [rip+mode_key], 0
        jne     .Lop_m
.Lop_n:
        lea     rdi, [rip+s_prompt]
        call    out_cstr
        jmp     .Lop_r
.Lop_m:
        lea     rdi, [rip+mode_key]
        call    tax_lookup
        test    rax, rax
        jnz     .Lop_m2
        mov     byte ptr [rip+mode_key], 0
        jmp     .Lop_n
.Lop_m2:
        mov     rbx, rax
        lea     rdi, [rip+s_pm1]
        call    out_cstr
        mov     rdi, rbx
        call    out_cstr
        lea     rdi, [rip+s_pm2]
        call    out_cstr
.Lop_r:
        pop     rbx
        ret

# ---------------------------------------------------------------------
# interactive(): read stdin line by line -> handle_line.
# The prompt is only printed when stdin is a terminal.
# ---------------------------------------------------------------------
interactive:
        push    rbx
        push    r12
        push    r13
        push    r14
        mov     eax, SYS_ioctl              # TCGETS on stdin: success = a terminal
        xor     edi, edi
        mov     esi, 0x5401
        lea     rdx, [rip+termios]
        syscall
        xor     r12d, r12d
        test    rax, rax
        jnz     .Lia_loop
        mov     r12d, 1
        mov     qword ptr [rip+tty_in], 1
.Lia_loop:
        test    r12d, r12d
        jz      .Lia_read
        call    out_prompt
        call    out_flush
.Lia_read:
        call    read_line
        test    rax, rax
        js      .Lia_end
        mov     r13, rax                    # length
        lea     r14, [rip+linebuf]          # start (after trimming the left side)
.Lia_tl:
        test    r13, r13
        jz      .Lia_loop
        mov     al, [r14]
        cmp     al, ' '
        je      .Lia_tl_s
        cmp     al, 9
        jne     .Lia_tr
.Lia_tl_s:
        inc     r14
        dec     r13
        jmp     .Lia_tl
.Lia_tr:
        mov     al, [r14+r13-1]
        cmp     al, ' '
        je      .Lia_tr_s
        cmp     al, 9
        jne     .Lia_go
.Lia_tr_s:
        dec     r13
        jmp     .Lia_tr
.Lia_go:
        mov     byte ptr [r14+r13], 0
        mov     rdi, r14
        mov     rsi, r13
        call    handle_line
        test    eax, eax
        jz      .Lia_loop
.Lia_end:
        call    out_flush
        pop     r14
        pop     r13
        pop     r12
        pop     rbx
        ret

# join_args() -> rax = length; actbuf = argv[1..] joined with spaces
# (cut at ACTMAX) and NUL terminated.
join_args:
        push    r13
        lea     rdi, [rip+actbuf]
        mov     r13d, 1
.Lja_arg:
        cmp     r13, [rip+argc]
        jae     .Lja_done
        lea     rax, [rip+actbuf]
        cmp     rdi, rax
        je      .Lja_nosp
        lea     rax, [rip+actbuf+ACTMAX]
        cmp     rdi, rax
        jae     .Lja_trunc
        mov     byte ptr [rdi], ' '
        inc     rdi
.Lja_nosp:
        mov     rax, [rip+argv_ptr]
        mov     rsi, [rax+r13*8]
        lea     rdx, [rip+actbuf+ACTMAX]
        call    bcopy_z
        test    rax, rax
        jz      .Lja_trunc
        mov     rdi, rax
        inc     r13
        jmp     .Lja_arg
.Lja_trunc:
        lea     rdi, [rip+actbuf+ACTMAX]    # too long: cut
.Lja_done:
        mov     byte ptr [rdi], 0
        lea     rax, [rip+actbuf]
        sub     rdi, rax
        mov     rax, rdi
        pop     r13
        ret

# =====================================================================
_start:
        cld                                 # DF = 0 is required by `rep movsb`
        mov     rax, [rsp]                  # argc
        mov     [rip+argc], rax
        lea     rcx, [rsp+8]
        mov     [rip+argv_ptr], rcx
        lea     rcx, [rsp+rax*8+16]         # envp = argv + (argc+1)*8
        mov     [rip+envp_ptr], rcx

        lea     rdi, [rip+s_home_eq]
        mov     rsi, [rip+envp_ptr]
        call    getenv
        test    rax, rax
        jnz     .Lst_home
        DIE     m_nohome, m_nohome_len, 1
.Lst_home:
        mov     [rip+home_ptr], rax
        lea     rdi, [rip+s_shell_eq]
        mov     rsi, [rip+envp_ptr]
        call    getenv
        mov     [rip+env_shell_ptr], rax    # 0 if $SHELL is unset

        cmp     qword ptr [rip+argc], 2
        jb      .Lst_cfg
        mov     rax, [rip+argv_ptr]
        mov     rdi, [rax+8]
        lea     rsi, [rip+s_opt_h]
        call    streq
        test    eax, eax
        jnz     .Lst_help
        mov     rax, [rip+argv_ptr]
        mov     rdi, [rax+8]
        lea     rsi, [rip+s_opt_help]
        call    streq
        test    eax, eax
        jz      .Lst_cfg
.Lst_help:
        mov     edi, 1
        lea     rsi, [rip+m_usage]
        mov     edx, m_usage_len
        call    write_all
        xor     edi, edi
        jmp     .Lst_exit

.Lst_cfg:
        mov     eax, SYS_ioctl              # stdout is a terminal => colors
        mov     edi, 1
        mov     esi, 0x5401
        lea     rdx, [rip+termios]
        syscall
        test    rax, rax
        jnz     .Lst_nc
        mov     qword ptr [rip+color_on], 1
        lea     rdi, [rip+s_nocolor_eq]     # NO_COLOR set and non-empty => no colors
        mov     rsi, [rip+envp_ptr]
        call    getenv
        test    rax, rax
        jz      .Lst_nc
        cmp     byte ptr [rax], 0
        je      .Lst_nc
        mov     qword ptr [rip+color_on], 0
.Lst_nc:
        call    build_conf_path
        call    init_config
        cmp     qword ptr [rip+argc], 1
        ja      .Lst_cli
        call    interactive
        jmp     .Lst_fin
.Lst_cli:
        call    join_args
        test    rax, rax
        jnz     .Lst_cli2
        mov     edi, 2
        lea     rsi, [rip+m_usage]
        mov     edx, m_usage_len
        call    write_all
        mov     qword ptr [rip+exit_code], 2
        jmp     .Lst_fin
.Lst_cli2:
        mov     qword ptr [rip+cli_flag], 1
        mov     rsi, rax
        lea     rdi, [rip+actbuf]
        call    handle_line
.Lst_fin:
        call    out_flush
        mov     rdi, [rip+exit_code]
.Lst_exit:
        mov     eax, SYS_exit
        syscall

        .section .note.GNU-stack,"",@progbits
