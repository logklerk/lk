# =====================================================================
#  LogKlerk lks module  v0.0.6                       (src/modules/lks.asm)
#  Searches ALL log files (or one period) for rows that hold every filter.
#
#  Pulled into src/main.asm by the GENERATED src/modules.inc. It reuses lkc's
#  list_dir, fileptrs, file_count and filebuf, so lkc.asm must be present (the
#  `requires:` line below makes scripts/genmods.sh check that at build time).
#
# requires: lkc
#
#  Needs from main.asm / lkc.asm : out_cstr / out_bytes / out_ch / out_flush,
#      print_row, strlen, streq, skip_ws, bcopy_z, fmt_time, tsbuf, pathbuf,
#      pbuf2, dir_len, lks_cfg_limit (LK_SEARCH_LIMIT), s_noentries, m_nodir,
#      list_dir, file_count, fileptrs, filebuf, FILEMAX, PATHMAX, ERR, SYS_*
#  Provides : cmd_lks(rdi = argument cstr, esi = 0 parse direction | 1 newest | 2 oldest)
#             (the entry in the module header; main passes esi = kind - 8)
#
#  Usage    lks newest|oldest [period] [filter ...]
#           lksn  = lks newest          lkso = lks oldest
#
#  period (optional, FIRST argument):
#           1-2 digits   hour of TODAY (0-23)      lksn 15 git add
#           YYYY         a year                    lkso 2026 vi /opt
#           YYYYMM       a month                   lkso 202611 things
#           YYYYMMDD     a day                     lksn 20261128 keywords
#           YYYYMMDDhh[mm[ss]]   a day + hour...   lkso 2026041503 vi
#           (v0.0.6: timestamps are 14 digits without 'T', so no 'T' here either)
#
#  filters  every filter must occur in the row (any column, case-insensitive)
#           - unquoted words form ONE phrase:        lksn git add   -> "git add"
#           - each "quoted" or 'quoted' string is its own filter:
#                                                    lksn "vi" ".md"
#           - both can be mixed (max 16 filters, 2 KiB in total)
#
#  output   (v0.0.5) lksn prints the NEWEST row first and goes back in time
#           (descending); lkso prints the OLDEST row first and goes forward
#           (ascending). LK_SEARCH_LIMIT (default 100, 0 = no limit) caps the
#           rows shown: the first N rows of that order. Rows of lk's own
#           commands (tags "lk": lkc / lks / exit / mode switches) are never
#           matched, so a search does not find itself.
#           (v0.0.4 printed both oldest -> newest, so with fewer matches than
#           the limit lksn and lkso looked identical.)
# =====================================================================

        LK_MODULE lks, "0.0.6", cmd_lks
        .equ LKS_MAXF,    16        # filters per search
        .equ LKS_FBUFSZ,  2048      # bytes for all (lower-cased) filters

        .section .rodata
s_newest:       .asciz "newest"
s_oldest:       .asciz "oldest"
m_lks_usage:
        .ascii "[!] lks <newest|oldest> [hh|YYYY[MM[DD[hh[mm[ss]]]]]] [filter ...]   (lksn = newest, lkso = oldest)\n"
        .ascii "    filter: common words = one phrase;  \"a\" \"b\" = everything must match (maks 16)\n"
        .equ m_lks_usage_len, . - m_lks_usage
m_lks_many: .ascii "[!] lks: too much / too long filter (maks 16, 2 KiB)\n"
        .equ m_lks_many_len, . - m_lks_many
m_lks_nodir:.ascii "[!] lks: unable to read the log folder\n"
        .equ m_lks_nodir_len, . - m_lks_nodir
s_lks_pre:      .asciz "[!] lks "
s_lks_last:     .asciz ": top "
s_lks_first:    .asciz ": top "
s_lks_colon:    .asciz ": "
s_lks_of:       .asciz " of "
s_lks_match:    .asciz " matches\n"
s_lks_match1:   .asciz " match\n"

        .section .bss
        .balign 8
lks_dir:        .skip 8             # 1 = newest, 2 = oldest
lks_nf:         .skip 8             # number of filters
lks_fused:      .skip 8             # bytes used in lks_fbuf
lks_pfxlen:     .skip 8             # period prefix length (0 = none)
lks_pfx:        .skip 24            # period prefix compared with the start of a row
lks_seen:       .skip 8             # matching rows counted so far
lks_printed:    .skip 8             # rows printed so far
lks_rev:        .skip 8             # 1 = print pass walks newest -> oldest
lks_total:      .skip 8             # matches found by the counting pass
lks_fptr:       .skip 8*LKS_MAXF    # filter pointers (inside lks_fbuf)
lks_flen:       .skip 8*LKS_MAXF    # filter lengths
lks_fbuf:       .skip LKS_FBUFSZ
lks_num:        .skip 24            # scratch for number formatting

        .text

# ---------------------------------------------------------------------
# lks_load(rdi=file name) -> rax = bytes read (filebuf is NUL-terminated) / -1
# CLOBBER: rax, rcx, rdx, rsi, rdi, r8-r11
# ---------------------------------------------------------------------
lks_load:
        push    rbx
        push    r12
        mov     r12, rdi
        lea     rdi, [rip+pbuf2]
        lea     rsi, [rip+pathbuf]
        mov     rcx, [rip+dir_len]
        rep movsb
        mov     rsi, r12
        lea     rdx, [rip+pbuf2+PATHMAX-1]
        call    bcopy_z
        test    rax, rax
        jz      .Lql_fail
        mov     byte ptr [rax], 0
        mov     eax, SYS_open
        lea     rdi, [rip+pbuf2]
        mov     esi, O_RDONLY|O_CLOEXEC|O_NOFOLLOW
        xor     edx, edx
        syscall
        test    rax, rax
        js      .Lql_fail
        mov     rbx, rax
        xor     r12d, r12d
.Lql_rd:
        mov     rdx, FILEMAX
        sub     rdx, r12
        jz      .Lql_done
        lea     rsi, [rip+filebuf]
        add     rsi, r12
        xor     eax, eax
        mov     rdi, rbx
        syscall
        cmp     rax, EINTR_NEG
        je      .Lql_rd
        test    rax, rax
        jle     .Lql_done
        add     r12, rax
        cmp     rax, rdx                    # short read of a regular file = EOF
        jae     .Lql_rd
        jmp     .Lql_done
.Lql_done:
        mov     eax, SYS_close
        mov     rdi, rbx
        syscall
        lea     rax, [rip+filebuf]
        mov     byte ptr [rax+r12], 0
        mov     rax, r12
        jmp     .Lql_out
.Lql_fail:
        mov     rax, -1
.Lql_out:
        pop     r12
        pop     rbx
        ret

# ---------------------------------------------------------------------
# lks_contains(rdi=haystack cstr, rsi=needle (already lower case), rdx=needle len)
#   -> eax 1 found / 0.  Case-insensitive (ASCII).  CLOBBER: rax, rcx, rdi, r8
# ---------------------------------------------------------------------
lks_contains:
.Lqn_start:
        cmp     byte ptr [rdi], 0
        je      .Lqn_no
        xor     ecx, ecx
.Lqn_cmp:
        cmp     rcx, rdx
        jae     .Lqn_yes
        mov     al, [rdi+rcx]
        test    al, al
        jz      .Lqn_no                     # haystack ended: no later start can match
        cmp     al, 'A'
        jb      .Lqn_lc
        cmp     al, 'Z'
        ja      .Lqn_lc
        add     al, 32
.Lqn_lc:
        cmp     al, [rsi+rcx]
        jne     .Lqn_adv
        inc     rcx
        jmp     .Lqn_cmp
.Lqn_adv:
        inc     rdi
        jmp     .Lqn_start
.Lqn_yes:
        mov     eax, 1
        ret
.Lqn_no:
        xor     eax, eax
        ret

# ---------------------------------------------------------------------
# lks_row_match(rdi=row cstr) -> eax 1/0
#   not an "lk" meta row, period prefix equal, and every filter contained.
# CLOBBER: rax, rcx, rdx, rsi, rdi, r8, r9
# ---------------------------------------------------------------------
lks_row_match:
        push    rbx
        push    r12
        mov     r12, rdi
        mov     eax, 14                             # YYYYMMDDhhmmss,lk,  => lk's own row
        cmp     byte ptr [rdi+14], ','
        je      .Lqm_tag
        cmp     byte ptr [rdi+15], ','              # legacy v0.0.5 row: YYYYMMDDThhmmss,lk,
        jne     .Lqm_per
        mov     eax, 15
.Lqm_tag:
        cmp     byte ptr [rdi+rax+1], 'l'
        jne     .Lqm_per
        cmp     byte ptr [rdi+rax+2], 'k'
        jne     .Lqm_per
        cmp     byte ptr [rdi+rax+3], ','
        je      .Lqm_no
.Lqm_per:
        mov     rcx, [rip+lks_pfxlen]
        test    rcx, rcx
        jz      .Lqm_flt
        mov     rsi, r12
        lea     rdi, [rip+lks_pfx]
        repe cmpsb
        jne     .Lqm_no
.Lqm_flt:
        xor     ebx, ebx
.Lqm_loop:
        cmp     rbx, [rip+lks_nf]
        jae     .Lqm_yes
        mov     rdi, r12
        lea     rax, [rip+lks_fptr]
        mov     rsi, [rax+rbx*8]
        lea     rax, [rip+lks_flen]
        mov     rdx, [rax+rbx*8]
        call    lks_contains
        test    eax, eax
        jz      .Lqm_no
        inc     rbx
        jmp     .Lqm_loop
.Lqm_yes:
        mov     eax, 1
        jmp     .Lqm_out
.Lqm_no:
        xor     eax, eax
.Lqm_out:
        pop     r12
        pop     rbx
        ret

# ---------------------------------------------------------------------
# lks_scan(edi = 0 count only / 1 count + print)
# Count pass: files oldest -> newest, rows top -> bottom. Print pass: when
# lks_dir = 1 (newest) the files AND the rows inside each file are walked
# backwards, so the newest match comes out first; otherwise forwards. The
# print pass stops as soon as LK_SEARCH_LIMIT rows were printed.
# CLOBBER: everything caller-saved (rbx, rbp, r12-r15 preserved)
# ---------------------------------------------------------------------
lks_scan:
        push    rbx
        push    rbp
        push    r12
        push    r13
        push    r14
        push    r15
        mov     r15d, edi
        mov     qword ptr [rip+lks_seen], 0
        mov     qword ptr [rip+lks_printed], 0
        xor     eax, eax                    # lks_rev = print pass AND newest
        test    r15d, r15d
        jz      .Lqs_setrev
        cmp     qword ptr [rip+lks_dir], 1
        jne     .Lqs_setrev
        mov     eax, 1
.Lqs_setrev:
        mov     [rip+lks_rev], rax
        xor     r12d, r12d
        mov     r13, [rip+file_count]
.Lqs_file:
        cmp     r12, r13
        jae     .Lqs_ret
        mov     rax, r12                    # file index (reversed when walking back)
        cmp     qword ptr [rip+lks_rev], 0
        je      .Lqs_idx
        mov     rax, r13
        dec     rax
        sub     rax, r12
.Lqs_idx:
        lea     rcx, [rip+fileptrs]
        mov     rdi, [rcx+rax*8]
        inc     r12
        call    lks_load
        test    rax, rax
        jle     .Lqs_file
        lea     r14, [rip+filebuf]
        lea     rbx, [r14+rax]              # rbx = end of the data
        cmp     qword ptr [rip+lks_rev], 0
        jne     .Lqs_rln
        mov     rbx, r14                    # forward: rbx = cursor, r14 = end
        lea     r14, [rbx+rax]
.Lqs_ln:
        cmp     rbx, r14
        jae     .Lqs_file
        mov     rbp, rbx                    # start of this line
.Lqs_f:
        cmp     rbx, r14
        jae     .Lqs_e
        cmp     byte ptr [rbx], 10
        je      .Lqs_e
        inc     rbx
        jmp     .Lqs_f
.Lqs_e:
        mov     byte ptr [rbx], 0
        mov     r9, rbx
        inc     rbx
        jmp     .Lqs_row
.Lqs_rln:                                   # backwards: rbx = end of the line, r14 = start of data
        cmp     rbx, r14
        jbe     .Lqs_file
        mov     byte ptr [rbx], 0
        mov     r9, rbx
        mov     rbp, rbx
.Lqs_rb:
        cmp     rbp, r14
        jbe     .Lqs_rbd
        cmp     byte ptr [rbp-1], 10
        je      .Lqs_rbd
        dec     rbp
        jmp     .Lqs_rb
.Lqs_rbd:
        mov     rbx, r14                    # next line ends at the '\n' before this one
        cmp     rbp, r14
        jbe     .Lqs_row
        lea     rbx, [rbp-1]
.Lqs_row:
        cmp     r9, rbp
        jbe     .Lqs_next                   # empty line
        cmp     byte ptr [r9-1], 13
        jne     .Lqs_cr
        mov     byte ptr [r9-1], 0
.Lqs_cr:
        movzx   eax, byte ptr [rbp]         # rows start with a digit (skips the header)
        sub     eax, '0'
        cmp     eax, 9
        ja      .Lqs_next
        mov     rdi, rbp
        call    lks_row_match
        test    eax, eax
        jz      .Lqs_next
        inc     qword ptr [rip+lks_seen]
        test    r15d, r15d
        jz      .Lqs_next
        mov     rdi, rbp
        call    strlen
        mov     rdx, rax
        mov     rsi, rbp
        call    print_row
        inc     qword ptr [rip+lks_printed]
        mov     rcx, [rip+lks_cfg_limit]
        test    rcx, rcx
        jz      .Lqs_next
        cmp     [rip+lks_printed], rcx
        jae     .Lqs_ret                    # limit reached: stop scanning
.Lqs_next:
        cmp     qword ptr [rip+lks_rev], 0
        jne     .Lqs_rln
        jmp     .Lqs_ln
.Lqs_ret:
        pop     r15
        pop     r14
        pop     r13
        pop     r12
        pop     rbp
        pop     rbx
        ret

# lks_utoa(rdi=dst, rax=value) -> rdi = dst after the digits (no padding, no NUL)
# CLOBBER: rax, rcx, rdx, rsi, rdi, r8
lks_utoa:
        lea     r8, [rip+lks_num+23]        # fill backwards
        mov     ecx, 10
.Lqu_l:
        xor     edx, edx
        div     rcx
        add     dl, '0'
        dec     r8
        mov     [r8], dl
        test    rax, rax
        jnz     .Lqu_l
        lea     rsi, [rip+lks_num+23]
        sub     rsi, r8
.Lqu_c:
        test    rsi, rsi
        jz      .Lqu_d
        mov     dl, [r8]
        mov     [rdi], dl
        inc     rdi
        inc     r8
        dec     rsi
        jmp     .Lqu_c
.Lqu_d:
        ret

# lks_out_num(rax=value): append the decimal number to the stdout buffer
lks_out_num:
        lea     rdi, [rip+pbuf2]
        call    lks_utoa
        lea     rsi, [rip+pbuf2]
        mov     rdx, rdi
        sub     rdx, rsi
        jmp     out_bytes

# ---------------------------------------------------------------------
# lks_add_filter(rsi=start, rdx=end (exclusive)) -> rax 0 ok / 1 too many (empty = ok)
# Stores a lower-cased NUL-terminated copy in lks_fbuf.
# CLOBBER: rax, rcx, rdx, rsi, rdi, r8
# ---------------------------------------------------------------------
lks_add_filter:
        sub     rdx, rsi
        jbe     .Lqf_ok                     # empty filter: ignore
        mov     rax, [rip+lks_nf]
        cmp     rax, LKS_MAXF
        jae     .Lqf_bad
        mov     rcx, [rip+lks_fused]
        lea     r8, [rcx+rdx+1]
        cmp     r8, LKS_FBUFSZ
        ja      .Lqf_bad
        lea     rdi, [rip+lks_fbuf]
        add     rdi, rcx
        lea     rcx, [rip+lks_fptr]
        mov     [rcx+rax*8], rdi
        lea     rcx, [rip+lks_flen]
        mov     [rcx+rax*8], rdx
        inc     rax
        mov     [rip+lks_nf], rax
        mov     [rip+lks_fused], r8
        mov     rcx, rdx
.Lqf_c:
        mov     al, [rsi]
        cmp     al, 'A'
        jb      .Lqf_p
        cmp     al, 'Z'
        ja      .Lqf_p
        add     al, 32
.Lqf_p:
        mov     [rdi], al
        inc     rsi
        inc     rdi
        dec     rcx
        jnz     .Lqf_c
        mov     byte ptr [rdi], 0
.Lqf_ok:
        xor     eax, eax
        ret
.Lqf_bad:
        mov     eax, 1
        ret

# ---------------------------------------------------------------------
# lks_period(rsi=token, rdx=token length) -> eax 1 = it is a period (lks_pfx set) / 0 = a keyword
# Accepts: 1-2 digits <= 23 (hour today), 4 digits YYYY, 6 YYYYMM, 8 YYYYMMDD,
#          10 YYYYMMDDhh, 12 YYYYMMDDhhmm, 14 YYYYMMDDhhmmss.  Year must be
#          1970-2999, month 01-12, so numbers like 8080 stay ordinary keywords.
# CLOBBER: rax, rcx, rdx, rsi, rdi, r8-r11
# ---------------------------------------------------------------------
lks_period:
        mov     r9, rsi
        mov     r10, rdx
        test    rdx, rdx
        jz      .Lqp_no
        cmp     rdx, 14
        ja      .Lqp_no
        xor     ecx, ecx                    # all characters are digits
.Lqp_ch:
        cmp     rcx, r10
        jae     .Lqp_len
        movzx   eax, byte ptr [r9+rcx]
        sub     eax, '0'
        cmp     eax, 9
        ja      .Lqp_no
        inc     rcx
        jmp     .Lqp_ch
.Lqp_len:
        cmp     r10, 2
        jbe     .Lqp_hour
        cmp     r10, 4
        je      .Lqp_date
        cmp     r10, 6
        je      .Lqp_date
        cmp     r10, 8
        je      .Lqp_date
        cmp     r10, 10
        je      .Lqp_date
        cmp     r10, 12
        je      .Lqp_date
        cmp     r10, 14
        jne     .Lqp_no                     # 3,5,7,9,11,13 digits: an ordinary keyword
.Lqp_date:
        movzx   eax, byte ptr [r9]          # year = 1970..2999
        sub     eax, '0'
        imul    eax, eax, 10
        movzx   ecx, byte ptr [r9+1]
        sub     ecx, '0'
        add     eax, ecx
        imul    eax, eax, 10
        movzx   ecx, byte ptr [r9+2]
        sub     ecx, '0'
        add     eax, ecx
        imul    eax, eax, 10
        movzx   ecx, byte ptr [r9+3]
        sub     ecx, '0'
        add     eax, ecx
        cmp     eax, 1970
        jb      .Lqp_no
        cmp     eax, 2999
        ja      .Lqp_no
        cmp     r10, 6
        jb      .Lqp_set
        movzx   eax, byte ptr [r9+4]        # month = 01..12
        sub     eax, '0'
        imul    eax, eax, 10
        movzx   ecx, byte ptr [r9+5]
        sub     ecx, '0'
        add     eax, ecx
        cmp     eax, 1
        jb      .Lqp_no
        cmp     eax, 12
        ja      .Lqp_no
.Lqp_set:
        mov     [rip+lks_pfxlen], r10
        lea     rdi, [rip+lks_pfx]
        mov     rsi, r9
        mov     rcx, r10
        rep movsb
        mov     byte ptr [rdi], 0
        mov     eax, 1
        ret
.Lqp_hour:                                  # 1-2 digits => hour of today
        movzx   eax, byte ptr [r9]
        sub     eax, '0'
        cmp     r10, 2
        jne     .Lqp_h1
        imul    eax, eax, 10
        movzx   ecx, byte ptr [r9+1]
        sub     ecx, '0'
        add     eax, ecx
.Lqp_h1:
        cmp     eax, 23
        ja      .Lqp_no
        push    rbx
        mov     ebx, eax                    # the hour (fmt_time clobbers r8-r11)
        lea     rdi, [rip+tsbuf]
        call    fmt_time                    # today's local date
        lea     rdi, [rip+lks_pfx]
        lea     rsi, [rip+tsbuf]
        mov     ecx, 8
        rep movsb                           # YYYYMMDD
        mov     eax, ebx
        xor     edx, edx
        mov     ecx, 10
        div     ecx                         # eax = tens, edx = units
        add     al, '0'
        add     dl, '0'
        mov     [rdi], al                   # YYYYMMDD + hh  (10 digits)
        mov     [rdi+1], dl
        mov     byte ptr [rdi+2], 0
        mov     qword ptr [rip+lks_pfxlen], 10
        pop     rbx
        mov     eax, 1
        ret
.Lqp_no:
        xor     eax, eax
        ret

# ---------------------------------------------------------------------
# cmd_lks(rdi=argument cstr, esi=0 parse direction | 1 newest | 2 oldest)
# ---------------------------------------------------------------------
cmd_lks:
        push    rbx
        push    r12
        push    r13
        push    r14
        push    r15
        mov     rbx, rdi
        mov     r13d, esi
        mov     qword ptr [rip+lks_nf], 0
        mov     qword ptr [rip+lks_fused], 0
        mov     qword ptr [rip+lks_pfxlen], 0
        mov     rdi, rbx
        call    skip_ws
        mov     rbx, rdi
        test    r13d, r13d
        jnz     .Lqc_dirset
        mov     r12, rbx                    # --- direction word: newest | oldest
.Lqc_dw:
        mov     al, [rbx]
        test    al, al
        jz      .Lqc_dwe
        cmp     al, ' '
        je      .Lqc_dwe
        cmp     al, 9
        je      .Lqc_dwe
        inc     rbx
        jmp     .Lqc_dw
.Lqc_dwe:
        mov     r14, rbx                    # end of the word
        mov     r15b, [rbx]
        mov     byte ptr [rbx], 0
        mov     rdi, r12
        lea     rsi, [rip+s_newest]
        call    streq
        mov     r13d, 1
        test    eax, eax
        jnz     .Lqc_dwok
        mov     rdi, r12
        lea     rsi, [rip+s_oldest]
        call    streq
        mov     r13d, 2
        test    eax, eax
        jnz     .Lqc_dwok
        mov     [r14], r15b
        jmp     .Lqc_usage
.Lqc_dwok:
        mov     [r14], r15b
        mov     rdi, rbx
        call    skip_ws
        mov     rbx, rdi
.Lqc_dirset:
        mov     [rip+lks_dir], r13
        # --- optional period: the first word, when it looks like one
        cmp     byte ptr [rbx], '"'
        je      .Lqc_flt
        cmp     byte ptr [rbx], 0x27
        je      .Lqc_flt
        mov     r12, rbx
.Lqc_pw:
        mov     al, [r12]
        test    al, al
        jz      .Lqc_pwe
        cmp     al, ' '
        je      .Lqc_pwe
        cmp     al, 9
        je      .Lqc_pwe
        inc     r12
        jmp     .Lqc_pw
.Lqc_pwe:
        mov     rsi, rbx
        mov     rdx, r12
        sub     rdx, rbx
        call    lks_period
        test    eax, eax
        jz      .Lqc_flt
        mov     rdi, r12
        call    skip_ws
        mov     rbx, rdi
        # --- filters: "quoted" / 'quoted' strings, and runs of unquoted words
.Lqc_flt:
        mov     rdi, rbx
        call    skip_ws
        mov     rbx, rdi
        mov     al, [rbx]
        test    al, al
        jz      .Lqc_run
        cmp     al, '"'
        je      .Lqc_quote
        cmp     al, 0x27
        je      .Lqc_quote
        mov     r12, rbx                    # unquoted run: ends before whitespace + quote, or at the end
        mov     r14, rbx                    # r14 = end after the last non-blank character
.Lqc_u:
        mov     al, [rbx]
        test    al, al
        jz      .Lqc_uend
        cmp     al, ' '
        je      .Lqc_uws
        cmp     al, 9
        je      .Lqc_uws
        inc     rbx
        mov     r14, rbx
        jmp     .Lqc_u
.Lqc_uws:
        mov     rdi, rbx
        call    skip_ws
        mov     al, [rdi]
        cmp     al, '"'
        je      .Lqc_uend
        cmp     al, 0x27
        je      .Lqc_uend
        test    al, al
        jz      .Lqc_uend
        mov     rbx, rdi                    # blanks inside the phrase stay part of it
        jmp     .Lqc_u
.Lqc_uend:
        mov     rsi, r12
        mov     rdx, r14
        call    lks_add_filter
        test    eax, eax
        jnz     .Lqc_many
        jmp     .Lqc_flt
.Lqc_quote:
        mov     r15b, al                    # the quote character
        inc     rbx
        mov     r12, rbx
.Lqc_q:
        mov     al, [rbx]
        test    al, al
        jz      .Lqc_qend
        cmp     al, r15b
        je      .Lqc_qend
        inc     rbx
        jmp     .Lqc_q
.Lqc_qend:
        mov     r14, rbx
        cmp     byte ptr [rbx], 0
        je      .Lqc_qadd
        inc     rbx                         # step over the closing quote
.Lqc_qadd:
        mov     rsi, r12
        mov     rdx, r14
        call    lks_add_filter
        test    eax, eax
        jnz     .Lqc_many
        jmp     .Lqc_flt
        # --- run the search
.Lqc_run:
        call    list_dir
        test    rax, rax
        jnz     .Lqc_nodir
        xor     edi, edi                    # pass 1: count the matches
        call    lks_scan
        mov     rax, [rip+lks_seen]
        mov     [rip+lks_total], rax
        test    rax, rax
        jnz     .Lqc_some
        lea     rdi, [rip+s_noentries]
        call    out_cstr
        jmp     .Lqc_flush
.Lqc_some:
        mov     r12, [rip+lks_cfg_limit]    # both directions show the first `limit` rows of their order
.Lqc_sum:                                   # summary line:  [!] lks newest: top 100 of 340 matches
        lea     rdi, [rip+s_lks_pre]
        call    out_cstr
        lea     rdi, [rip+s_newest]
        cmp     qword ptr [rip+lks_dir], 1
        je      .Lqc_s1
        lea     rdi, [rip+s_oldest]
.Lqc_s1:
        call    out_cstr
        mov     rax, [rip+lks_total]
        test    r12, r12
        jz      .Lqc_sall
        cmp     rax, r12
        jbe     .Lqc_sall
        lea     rdi, [rip+s_lks_last]       # capped
        cmp     qword ptr [rip+lks_dir], 1
        je      .Lqc_s2
        lea     rdi, [rip+s_lks_first]
.Lqc_s2:
        call    out_cstr
        mov     rax, r12
        call    lks_out_num
        lea     rdi, [rip+s_lks_of]
        call    out_cstr
        mov     rax, [rip+lks_total]
        call    lks_out_num
        jmp     .Lqc_sm
.Lqc_sall:
        lea     rdi, [rip+s_lks_colon]
        call    out_cstr
        mov     rax, [rip+lks_total]
        call    lks_out_num
.Lqc_sm:
        lea     rdi, [rip+s_lks_match]
        cmp     qword ptr [rip+lks_total], 1
        jne     .Lqc_sm2
        lea     rdi, [rip+s_lks_match1]
.Lqc_sm2:
        call    out_cstr
        mov     edi, 1                      # pass 2: print
        call    lks_scan
.Lqc_flush:
        call    out_flush
        jmp     .Lqc_ret
.Lqc_nodir:
        ERR     m_lks_nodir, m_lks_nodir_len
        jmp     .Lqc_ret
.Lqc_many:
        ERR     m_lks_many, m_lks_many_len
        jmp     .Lqc_ret
.Lqc_usage:
        ERR     m_lks_usage, m_lks_usage_len
.Lqc_ret:
        pop     r15
        pop     r14
        pop     r13
        pop     r12
        pop     rbx
        ret
