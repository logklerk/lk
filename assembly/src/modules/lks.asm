# =====================================================================
#  LogKlerk lks module  v0.1.0                       (src/modules/lks.asm)
#  Searches ALL .logk / .bin / .csv log files via zero-copy mmap for rows
#  matching period + all case-insensitive filters.
#
#  requires: lkc
#
#  Provides: cmd_lks(rdi = writable argument cstr, esi = 0 parse | 1 newest | 2 oldest)
# =====================================================================
        LK_MODULE lks, "0.0.9", cmd_lks

        .equ LKS_MAXF,    16
        .equ LKS_FBUFSZ,  2048

        .section .rodata
s_newest:       .asciz "newest"
s_oldest:       .asciz "oldest"
m_lks_usage:
        .ascii "[!] lks [newest|oldest|desc|asc] [hh|YYYY[MM[DD[hh[mm[ss]]]]]] [filter ...] [-csv|-tsv|-md]   (default newest first; lksn = newest, lkso = oldest)\n"
        .ascii "    filter: unquoted words = one phrase; \"a\" \"b\" = all must match (max 16)\n"
        .equ m_lks_usage_len, . - m_lks_usage
m_lks_many:
        .ascii "[!] lks: too many / too long filters (max 16, 2 KiB)\n"
        .equ m_lks_many_len, . - m_lks_many
m_lks_nodir:
        .ascii "[!] lks: unable to read the log folder\n"
        .equ m_lks_nodir_len, . - m_lks_nodir
s_lks_pre:      .asciz "[!] lks "
s_lks_top:      .asciz ": top "
s_lks_colon:    .asciz ": "
s_lks_of:       .asciz " of "
s_lks_match:    .asciz " matches\n"
s_lks_match1:   .asciz " match\n"

        .section .bss
        .balign 8
lks_dir:        .skip 8             # 1 = newest, 2 = oldest
lks_fmt:        .skip 8             # FMT_CSV | FMT_TSV | FMT_MD
lks_nf:         .skip 8
lks_fused:      .skip 8
lks_pfxlen:     .skip 8
lks_pfx:        .skip 24
lks_seen:       .skip 8
lks_printed:    .skip 8
lks_rev:        .skip 8
lks_total:      .skip 8
lks_fptr:       .skip 8*LKS_MAXF
lks_flen:       .skip 8*LKS_MAXF
lks_fbuf:       .skip LKS_FBUFSZ
lks_num:        .skip 24

        .text

# lks_utoa(rdi=dst, rax=val) -> rdi = dst after digits
lks_utoa:
        lea     r8, [rip+lks_num+23]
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

lks_out_num:
        lea     rdi, [rip+pbuf2]
        call    lks_utoa
        lea     rsi, [rip+pbuf2]
        mov     rdx, rdi
        sub     rdx, rsi
        jmp     out_bytes

# ---------------------------------------------------------------------
# lks_contains_len(rdi=haystack_ptr, rcx=haystack_len, rsi=lower_needle, rdx=needle_len)
#   -> eax = 1 found / 0 not found. Case-insensitive ASCII on raw slice (no NUL needed).
# CLOBBER: rax, rcx, rdx, rdi, r8, r9
# ---------------------------------------------------------------------
lks_contains_len:
        test    rdx, rdx
        jz      .Lqcl_yes
        test    rdi, rdi
        jz      .Lqcl_no
        cmp     rcx, rdx
        jb      .Lqcl_no
        mov     r8, rcx
        sub     r8, rdx
        inc     r8                          # max start positions
.Lqcl_start:
        xor     ecx, ecx
.Lqcl_cmp:
        cmp     rcx, rdx
        jae     .Lqcl_yes
        mov     al, [rdi+rcx]
        cmp     al, 'A'
        jb      .Lqcl_lc
        cmp     al, 'Z'
        ja      .Lqcl_lc
        add     al, 32
.Lqcl_lc:
        cmp     al, [rsi+rcx]
        jne     .Lqcl_next
        inc     rcx
        jmp     .Lqcl_cmp
.Lqcl_next:
        inc     rdi
        dec     r8
        jnz     .Lqcl_start
.Lqcl_no:
        xor     eax, eax
        ret
.Lqcl_yes:
        mov     eax, 1
        ret

# ---------------------------------------------------------------------
# lks_entry_match(rdi=*MEM_REC) -> eax = 1 match / 0 no
# ---------------------------------------------------------------------
lks_entry_match:
        push    rbx
        push    r12
        mov     r12, rdi

        # 1. Exclude tag == "lk"
        cmp     dword ptr [r12+MR_TAG_LEN], 2
        jne     .Lem_ts
        mov     rax, [r12+MR_TAG_PTR]
        test    rax, rax
        jz      .Lem_ts
        cmp     word ptr [rax], 0x6b6c      # "lk"
        je      .Lem_no

.Lem_ts:
        mov     rax, [r12+MR_TS_KEY]
        lea     rdi, [rip+row_tsbuf]
        call    key_to_ts14

        mov     rcx, [rip+lks_pfxlen]
        test    rcx, rcx
        jz      .Lem_flt_init
        lea     rsi, [rip+row_tsbuf]
        lea     rdi, [rip+lks_pfx]
        repe cmpsb
        jne     .Lem_no

.Lem_flt_init:
        xor     ebx, ebx
.Lem_flt_lp:
        cmp     rbx, [rip+lks_nf]
        jae     .Lem_yes
        lea     rax, [rip+lks_fptr]
        mov     rsi, [rax+rbx*8]
        lea     rax, [rip+lks_flen]
        mov     rdx, [rax+rbx*8]

        # Check timestamp (14B)
        lea     rdi, [rip+row_tsbuf]
        mov     ecx, 14
        call    lks_contains_len
        test    eax, eax
        jnz     .Lem_fnxt

        # Check tag
        mov     rdi, [r12+MR_TAG_PTR]
        mov     ecx, [r12+MR_TAG_LEN]
        lea     rax, [rip+lks_fptr]
        mov     rsi, [rax+rbx*8]
        lea     rax, [rip+lks_flen]
        mov     rdx, [rax+rbx*8]
        call    lks_contains_len
        test    eax, eax
        jnz     .Lem_fnxt

        # Check context
        mov     rdi, [r12+MR_CTX_PTR]
        mov     ecx, [r12+MR_CTX_LEN]
        lea     rax, [rip+lks_fptr]
        mov     rsi, [rax+rbx*8]
        lea     rax, [rip+lks_flen]
        mov     rdx, [rax+rbx*8]
        call    lks_contains_len
        test    eax, eax
        jnz     .Lem_fnxt

        # Check activity
        mov     rdi, [r12+MR_ACT_PTR]
        mov     ecx, [r12+MR_ACT_LEN]
        lea     rax, [rip+lks_fptr]
        mov     rsi, [rax+rbx*8]
        lea     rax, [rip+lks_flen]
        mov     rdx, [rax+rbx*8]
        call    lks_contains_len
        test    eax, eax
        jz      .Lem_no

.Lem_fnxt:
        inc     rbx
        jmp     .Lem_flt_lp

.Lem_yes:
        mov     eax, 1
        pop     r12
        pop     rbx
        ret
.Lem_no:
        xor     eax, eax
        pop     r12
        pop     rbx
        ret

# lks_print_matched_rec(rdi=*MEM_REC)
lks_print_matched_rec:
        mov     rax, [rip+lks_fmt]
        cmp     rax, FMT_TSV
        je      .Lpmr_tsv
        cmp     rax, FMT_MD
        je      .Lpmr_md
        jmp     print_rec_csv
.Lpmr_tsv:
        jmp     print_rec_tsv
.Lpmr_md:
        mov     esi, 1                      # include YYYY-MM-DD HH:MM:SS
        jmp     print_rec_md_line

# ---------------------------------------------------------------------
# lks_load_file(rdi=filename) -> rax=map_ptr (0 on error), rdx=map_len
# ---------------------------------------------------------------------
lks_load_file:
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
        jz      .Lllf_err
        mov     byte ptr [rax], 0
        lea     rdi, [rip+pbuf2]
        call    lk_map_any
        test    rax, rax
        jz      .Lllf_err
        push    rax
        push    rdx
        mov     rdi, rax
        mov     rsi, rdx
        call    decode_mapped_file
        test    eax, eax
        jnz     .Lllf_unmap_err
        pop     rdx
        pop     rax
        pop     r12
        ret
.Lllf_unmap_err:
        pop     rsi
        pop     rdi
        call    unmap_file
.Lllf_err:
        xor     eax, eax
        xor     edx, edx
        pop     r12
        ret

# ---------------------------------------------------------------------
# lks_scan(edi = 0 count pass | 1 print pass)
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
        xor     eax, eax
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
        mov     rax, r12
        cmp     qword ptr [rip+lks_rev], 0
        je      .Lqs_idx
        mov     rax, r13
        dec     rax
        sub     rax, r12
.Lqs_idx:
        lea     rcx, [rip+fileptrs]
        mov     rdi, [rcx+rax*8]
        inc     r12
        call    lks_load_file
        test    rax, rax
        jz      .Lqs_file
        push    rax                         # map_ptr
        push    rdx                         # map_len

        mov     r14, [rip+rec_count]
        test    r14, r14
        jz      .Lqs_unmap
        xor     ebx, ebx
.Lqs_ent:
        cmp     rbx, r14
        jae     .Lqs_unmap
        mov     rax, rbx
        cmp     qword ptr [rip+lks_rev], 0
        je      .Lqs_eidx
        mov     rax, r14
        dec     rax
        sub     rax, rbx
.Lqs_eidx:
        shl     rax, 6
        mov     rbp, [rip+rec_arena_ptr]
        add     rbp, rax
        mov     rdi, rbp
        call    lks_entry_match
        test    eax, eax
        jz      .Lqs_enxt

        inc     qword ptr [rip+lks_seen]
        test    r15d, r15d
        jz      .Lqs_enxt
        mov     rdi, rbp
        call    lks_print_matched_rec
        inc     qword ptr [rip+lks_printed]
        mov     rcx, [rip+lks_cfg_limit]
        test    rcx, rcx
        jz      .Lqs_enxt
        cmp     [rip+lks_printed], rcx
        jae     .Lqs_stop_unmap

.Lqs_enxt:
        inc     rbx
        jmp     .Lqs_ent

.Lqs_stop_unmap:
        pop     rsi
        pop     rdi
        call    unmap_file
        jmp     .Lqs_ret

.Lqs_unmap:
        pop     rsi
        pop     rdi
        call    unmap_file
        jmp     .Lqs_file

.Lqs_ret:
        pop     r15
        pop     r14
        pop     r13
        pop     r12
        pop     rbp
        pop     rbx
        ret

# ---------------------------------------------------------------------
# Filter & Period Parsing
# ---------------------------------------------------------------------
lks_add_filter:
        sub     rdx, rsi
        jbe     .Lqf_ok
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

lks_period:
        mov     r9, rsi
        mov     r10, rdx
        test    rdx, rdx
        jz      .Lqp_no
        cmp     rdx, 14
        ja      .Lqp_no
        xor     ecx, ecx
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
        jne     .Lqp_no
.Lqp_date:
        movzx   eax, byte ptr [r9]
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
        movzx   eax, byte ptr [r9+4]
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
.Lqp_hour:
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
        mov     ebx, eax
        lea     rdi, [rip+tsbuf]
        call    fmt_time
        lea     rdi, [rip+lks_pfx]
        lea     rsi, [rip+tsbuf]
        mov     ecx, 8
        rep movsb
        mov     eax, ebx
        call    write_2d_digits
        mov     byte ptr [rdi], 0
        mov     qword ptr [rip+lks_pfxlen], 10
        pop     rbx
        mov     eax, 1
        ret
.Lqp_no:
        xor     eax, eax
        ret

# ---------------------------------------------------------------------
# cmd_lks(rdi=writable argument cstr, esi=0 parse | 1 newest | 2 oldest)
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
        mov     qword ptr [rip+lks_fmt], FMT_CSV

        mov     rdi, rbx
        call    skip_ws
        mov     rbx, rdi
        test    r13d, r13d
        jnz     .Lqc_dirset
        mov     r12, rbx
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
        mov     r14, rbx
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
        mov     rdi, r12
        lea     rsi, [rip+s_desc]
        call    streq
        mov     r13d, 1
        test    eax, eax
        jnz     .Lqc_dwok
        mov     rdi, r12
        lea     rsi, [rip+s_asc]
        call    streq
        mov     r13d, 2
        test    eax, eax
        jnz     .Lqc_dwok
        mov     [r14], r15b
        mov     r13d, 1                     # no direction word: newest first (descending)
        mov     rbx, r12                    # the word is a period or a filter
        jmp     .Lqc_dirset
.Lqc_dwok:
        mov     [r14], r15b
        mov     rdi, rbx
        call    skip_ws
        mov     rbx, rdi
.Lqc_dirset:
        mov     [rip+lks_dir], r13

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

        mov     r12, rbx
.Lqc_fw:
        mov     al, [r12]
        test    al, al
        jz      .Lqc_fwe
        cmp     al, ' '
        je      .Lqc_fwe
        cmp     al, 9
        je      .Lqc_fwe
        inc     r12
        jmp     .Lqc_fw
.Lqc_fwe:
        mov     r15b, [r12]
        mov     byte ptr [r12], 0
        mov     rdi, rbx
        lea     rsi, [rip+s_flag_csv]
        call    streq
        test    eax, eax
        jz      .Lqc_chk_tsv
        mov     [r12], r15b
        mov     qword ptr [rip+lks_fmt], FMT_CSV
        mov     rbx, r12
        jmp     .Lqc_flt
.Lqc_chk_tsv:
        mov     rdi, rbx
        lea     rsi, [rip+s_flag_tsv]
        call    streq
        test    eax, eax
        jz      .Lqc_chk_md
        mov     [r12], r15b
        mov     qword ptr [rip+lks_fmt], FMT_TSV
        mov     rbx, r12
        jmp     .Lqc_flt
.Lqc_chk_md:
        mov     rdi, rbx
        lea     rsi, [rip+s_flag_md]
        call    streq
        test    eax, eax
        jz      .Lqc_not_flag
        mov     [r12], r15b
        mov     qword ptr [rip+lks_fmt], FMT_MD
        mov     rbx, r12
        jmp     .Lqc_flt

.Lqc_not_flag:
        mov     [r12], r15b
        mov     r12, rbx
        mov     r14, rbx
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
        cmp     al, '-'
        jne     .Lqc_ucont
        cmp     dword ptr [rdi], 0x7673632d # "-csv"
        je      .Lqc_uend
        cmp     dword ptr [rdi], 0x7673742d # "-tsv"
        je      .Lqc_uend
        cmp     word ptr [rdi], 0x6d2d      # "-m"
        jne     .Lqc_ucont
        cmp     byte ptr [rdi+2], 'd'
        je      .Lqc_uend
.Lqc_ucont:
        mov     rbx, rdi
        jmp     .Lqc_u
.Lqc_uend:
        mov     rsi, r12
        mov     rdx, r14
        call    lks_add_filter
        test    eax, eax
        jnz     .Lqc_many
        jmp     .Lqc_flt

.Lqc_quote:
        mov     r15b, al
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
        inc     rbx
.Lqc_qadd:
        mov     rsi, r12
        mov     rdx, r14
        call    lks_add_filter
        test    eax, eax
        jnz     .Lqc_many
        jmp     .Lqc_flt

.Lqc_run:
        call    ensure_arenas
        test    rax, rax
        jnz     .Lqc_nomem
        call    list_dir
        test    rax, rax
        jnz     .Lqc_nodir
        xor     edi, edi
        call    lks_scan
        mov     rax, [rip+lks_seen]
        mov     [rip+lks_total], rax
        test    rax, rax
        jnz     .Lqc_some
        lea     rdi, [rip+s_noentries]
        call    out_cstr
        jmp     .Lqc_flush

.Lqc_some:
        mov     r12, [rip+lks_cfg_limit]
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
        lea     rdi, [rip+s_lks_top]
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
        mov     edi, 1
        call    lks_scan

.Lqc_flush:
        call    out_flush
        jmp     .Lqc_ret
.Lqc_nomem:
        ERR     m_nomem, m_nomem_len
        mov     qword ptr [rip+exit_code], 1
        jmp     .Lqc_ret
.Lqc_nodir:
        ERR     m_lks_nodir, m_lks_nodir_len
        jmp     .Lqc_ret
.Lqc_many:
        ERR     m_lks_many, m_lks_many_len
        jmp     .Lqc_ret
.Lqc_usage:
        ERR     m_lks_usage, m_lks_usage_len
        mov     qword ptr [rip+exit_code], 2
.Lqc_ret:
        pop     r15
        pop     r14
        pop     r13
        pop     r12
        pop     rbx
        ret


