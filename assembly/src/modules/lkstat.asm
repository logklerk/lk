# =====================================================================
#  lkstat module  v0.1.0                                (src/modules/lkstat.asm)
#    lkstat               lifetime analytics of every log in LK_DIR
#    lkstat YYYY          one year          (monthly growth bars)
#    lkstat YYYYMM        one month         (daily growth bars + consistency)
#    lkstat YYYYMMDD      one day
#  Reads .logk (v1-v4), .bin, .csv and .md files like lkc does (.lkcrypt files are skipped: lkstat never
#  asks for a passphrase; decrypt them with lkconvert first).
#  Definitions (the log has tag / context / activity columns):
#    words          whitespace-separated tokens of the activity text
#    Manual Typed   words of every row whose tag is not "lk"   (what you typed or ran)
#    Auto-Generated words of rows tagged "lk"                  (LogKlerk's own command / mode rows)
#    Pure Words     letters only (a-z, A-Z, UTF-8 letters)     Alphanumeric  letters and digits mixed
#    Piped Phrases  tokens containing "|"                      Sym/Punct.    everything else (numbers, symbols)
#    Top Contexts   context column of rows whose tag is not lk / bash
#    Top Taxonomies tag column (gg, diary, bash, none, lk ...)
#  Needs lkc.asm (reader, file listing).  Rows outside 1970..2169 are ignored.
# =====================================================================
        LK_MODULE lkstat, "0.1.0", cmd_lkstat
        .equ LST_DAYN,   73100              # days 1970-01-01 .. ~2170
        .equ LST_TSLOTS, 8192
        .equ LST_POOL,   262144

        .section .rodata
s_lkstat:       .asciz "lkstat"
lst_usage:      .asciz "[!] lkstat [YYYY|YYYYMM|YYYYMMDD]     analytics of every log (no argument = lifetime)\n"
lst_empty:      .asciz "[!] lkstat: no entries in this scope\n"
lst_nodir:      .asciz "[!] lkstat: cannot read the log directory\n"
lst_h_a:        .asciz "\n| LK (LogKlerk) --- Analytics Engine : "
lst_h_b:        .asciz " ---\n"
lst_scope0:     .asciz "Global Lifetime"
lst_scope1:     .asciz "Yearly Scope ("
lst_scope2:     .asciz "Monthly Scope ("
lst_scope3:     .asciz "Daily Scope ("
lst_scope_e:    .asciz ")"
lst_s1:         .asciz "  [ 1. Universal Origin & Scale ]\n    System Genesis       : "
lst_s1b:        .asciz " (First recorded entry)\n    Scope Contribution   : "
lst_s1c:        .asciz " raw words ("
lst_s1d:        .asciz "% of Global Vault)\n    Scope Active Days    : "
lst_s1e:        .asciz " Global Active Days\n"
lst_mx:         .asciz "\n  [ Pure Cognitive Growth Matrix (Manual Word Volume) ]\n"
lst_s2:         .asciz "\n  [ 2. Lexical & Verbosity Analysis ]\n    Total Words Recorded : "
lst_s2b:        .asciz " words\n      \xe2\x94\x9c\xe2\x94\x80\xe2\x94\x80 Manual Typed   : "
lst_s2c:        .asciz " words ("
lst_s2d:        .asciz "% Biological)\n      \xe2\x94\x94\xe2\x94\x80\xe2\x94\x80 Auto-Generated : "
lst_s2e:        .asciz "% Cybernetic)\n    Manual Lexical Breakdown:\n      \xe2\x94\x9c\xe2\x94\x80\xe2\x94\x80 Pure Words     : "
lst_s2f:        .asciz " (a-z)\n      \xe2\x94\x9c\xe2\x94\x80\xe2\x94\x80 Alphanumeric   : "
lst_s2g:        .asciz " (a-z, 0-9)\n      \xe2\x94\x9c\xe2\x94\x80\xe2\x94\x80 Piped Phrases  : "
lst_s2h:        .asciz " (x|y|z formatting)\n      \xe2\x94\x94\xe2\x94\x80\xe2\x94\x80 Sym/Punctuation: "
lst_s2i:        .asciz "\n    Average Verbosity    : "
lst_s2j:        .asciz " manual words / log entry\n"
lst_s3:         .asciz "\n  [ 3. Conceptual Dominance (Top Metadata) ]\n    Top Contexts (context column):\n"
lst_s3b:        .asciz "    Top Taxonomies (tags):\n"
lst_br:         .asciz "      \xe2\x94\x9c\xe2\x94\x80\xe2\x94\x80 "
lst_br2:        .asciz " ("
lst_br3:        .asciz " mentions)\n"
lst_s4:         .asciz "\n  [ 4. Local Bests (Scope Extremes) ]\n    Most Verbose Day     : "
lst_s4b:        .asciz " manual words)\n    Average Activity     : "
lst_s4c:        .asciz " logs / active day\n    Largest Log File     : "
lst_s4d:        .asciz " rows)\n"
lst_s5:         .asciz "\n  [ 5. Behavioral Metrics ]\n    System Persona       : "
lst_s5b:        .asciz "\n    Peak Productivity    : "
lst_s5c:        .asciz ":xx ("
lst_s5d:        .asciz " logs recorded in scope)\n"
lst_s6:         .asciz "    Monthly Consistency  : "
lst_s6b:        .asciz " days recorded in Monthly Scope ("
lst_s6c:        .asciz ")\n    Consistency Rate     : ["
lst_s6d:        .asciz "] "
lst_foot:       .asciz "\n-------------------------------------------------------\n"
lst_p0:         .asciz "Nocturnal (Night Owl)"
lst_p1:         .asciz "Early Bird"
lst_p2:         .asciz "Morning Driver"
lst_p3:         .asciz "Daytime Operator"
lst_p4:         .asciz "Evening Grinder"
lst_lbl_a:      .asciz "    [["
lst_lbl_b:      .asciz "]] "
lst_words_w:    .asciz " words\n"
lst_paren:      .asciz " ("

        .section .bss
        .balign 16
lst_kind:       .skip 8
lst_Y:          .skip 8
lst_M:          .skip 8
lst_D:          .skip 8
lst_begin:
lst_g_rows:     .skip 8
lst_g_words:    .skip 8
lst_g_manual:   .skip 8
lst_g_first:    .skip 8
lst_g_last:     .skip 8
lst_g_active:   .skip 8
lst_s_rows:     .skip 8
lst_s_words:    .skip 8
lst_s_manual:   .skip 8
lst_s_auto:     .skip 8
lst_s_mrows:    .skip 8
lst_s_pure:     .skip 8
lst_s_alnum:    .skip 8
lst_s_piped:    .skip 8
lst_s_sym:      .skip 8
lst_s_active:   .skip 8
lst_t_pure:     .skip 8
lst_t_alnum:    .skip 8
lst_t_piped:    .skip 8
lst_t_sym:      .skip 8
lst_t_tot:      .skip 8
lst_t_man:      .skip 8
lst_t_idx:      .skip 8
lst_t_y:        .skip 8
lst_t_m:        .skip 8
lst_t_d:        .skip 8
lst_t_h:        .skip 8
lst_t_key:      .skip 8
lst_f_rows:     .skip 8
lst_best_rows:  .skip 8
lst_best_name:  .skip 8
lst_lo:         .skip 8
lst_hi:         .skip 8
lst_vday:       .skip 8
lst_vwords:     .skip 8
lst_td_tags:    .skip 32
lst_td_ctx:     .skip 32
lst_hist:       .skip 8*24
lst_s_month:    .skip 8*16
lst_s_monthp:   .skip 8*16
lst_s_dayc:     .skip 8*40
lst_s_dayp:     .skip 8*40
lst_g_year:     .skip 8*200
lst_day_rows:   .skip 4*LST_DAYN
lst_day_man:    .skip 4*LST_DAYN
lst_day_date:   .skip 4*LST_DAYN
lst_ent_tags:   .skip 16*LST_TSLOTS
lst_ent_ctx:    .skip 16*LST_TSLOTS
lst_pool_tags:  .skip LST_POOL
lst_pool_ctx:   .skip LST_POOL
lst_end:
lst_dbuf:       .skip 16
        .text

# ---------------------------------------------------------------------
# lst_dfc(edi=year, esi=month, edx=day) -> rax = days since 1970-01-01 (proleptic Gregorian)
# ---------------------------------------------------------------------
lst_dfc:
        push    rbx
        mov     r8d, edi
        cmp     esi, 2
        ja      .Ldf1
        dec     r8d
.Ldf1:
        mov     r9d, edx
        mov     eax, r8d
        xor     edx, edx
        mov     ecx, 400
        div     ecx                         # eax = era, edx = year of era
        mov     r10d, eax
        mov     r11d, edx
        lea     eax, [rsi-3]
        cmp     esi, 2
        ja      .Ldf2
        lea     eax, [rsi+9]
.Ldf2:
        imul    eax, eax, 153
        add     eax, 2
        xor     edx, edx
        mov     ecx, 5
        div     ecx
        lea     rbx, [rax+r9-1]             # day of year (march based)
        mov     eax, r11d
        imul    eax, eax, 365
        mov     ecx, r11d
        shr     ecx, 2
        add     eax, ecx
        push    rax
        mov     eax, r11d
        xor     edx, edx
        mov     ecx, 100
        div     ecx
        mov     ecx, eax
        pop     rax
        sub     eax, ecx
        add     eax, ebx
        mov     eax, eax
        mov     ecx, r10d
        imul    rcx, rcx, 146097
        add     rax, rcx
        sub     rax, 719468
        pop     rbx
        ret

# lst_put_pad(rdi=dest, eax=value, ecx=width) -> rdi = dest + width (zero padded decimal)
lst_put_pad:
        add     rdi, rcx
        mov     r8, rdi
        mov     r9d, 10
.Lpp1:
        xor     edx, edx
        div     r9d
        add     dl, '0'
        dec     r8
        mov     [r8], dl
        dec     ecx
        jnz     .Lpp1
        ret

# lst_say_date(edi=YYYYMMDD) -> prints YYYY-MM-DD
lst_say_date:
        mov     eax, edi
        xor     edx, edx
        mov     ecx, 10000
        div     ecx
        mov     r10d, edx                   # MMDD
        lea     rdi, [rip+lst_dbuf]
        mov     ecx, 4
        call    lst_put_pad
        mov     byte ptr [rdi], '-'
        inc     rdi
        mov     eax, r10d
        xor     edx, edx
        mov     ecx, 100
        div     ecx
        mov     r10d, edx
        mov     ecx, 2
        call    lst_put_pad
        mov     byte ptr [rdi], '-'
        inc     rdi
        mov     eax, r10d
        mov     ecx, 2
        call    lst_put_pad
        mov     byte ptr [rdi], 0
        lea     rdi, [rip+lst_dbuf]
        jmp     out_cstr

# lst_pct(rax=part, rdx=whole) -> rax = part*100/whole (0 when whole is 0)
lst_pct:
        test    rdx, rdx
        jz      .Lpc0
        imul    rax, rax, 100
        mov     rcx, rdx
        xor     edx, edx
        div     rcx
        ret
.Lpc0:
        xor     eax, eax
        ret

# lst_class(): classify the finished token (r9d flags: 1 letter, 2 digit, 4 other, 8 pipe)
lst_class:
        test    r9d, 8
        jnz     .Lcl_pipe
        test    r9d, 4
        jnz     .Lcl_sym
        test    r9d, 1
        jz      .Lcl_sym
        test    r9d, 2
        jnz     .Lcl_aln
        inc     qword ptr [rip+lst_t_pure]
        ret
.Lcl_aln:
        inc     qword ptr [rip+lst_t_alnum]
        ret
.Lcl_pipe:
        inc     qword ptr [rip+lst_t_piped]
        ret
.Lcl_sym:
        inc     qword ptr [rip+lst_t_sym]
        ret

# lst_words(rsi=text, rcx=len) -> rax = word count; fills lst_t_pure / alnum / piped / sym
lst_words:
        mov     qword ptr [rip+lst_t_pure], 0
        mov     qword ptr [rip+lst_t_alnum], 0
        mov     qword ptr [rip+lst_t_piped], 0
        mov     qword ptr [rip+lst_t_sym], 0
        xor     r8d, r8d                    # words
        xor     r9d, r9d                    # flags of the open token
        xor     r10d, r10d                  # inside a token
        test    rsi, rsi
        jz      .Llw_end
.Llw:
        test    rcx, rcx
        jz      .Llw_end
        movzx   eax, byte ptr [rsi]
        inc     rsi
        dec     rcx
        cmp     al, 0x20
        jbe     .Llw_sep
        mov     r10d, 1
        cmp     al, '|'
        je      .Llw_pipe
        cmp     al, '0'
        jb      .Llw_oth
        cmp     al, '9'
        jbe     .Llw_dig
        mov     edx, eax
        or      dl, 0x20
        cmp     dl, 'a'
        jb      .Llw_hi
        cmp     dl, 'z'
        jbe     .Llw_alp
.Llw_hi:
        cmp     al, 0x80
        jae     .Llw_alp
.Llw_oth:
        or      r9d, 4
        jmp     .Llw
.Llw_dig:
        or      r9d, 2
        jmp     .Llw
.Llw_alp:
        or      r9d, 1
        jmp     .Llw
.Llw_pipe:
        or      r9d, 8
        jmp     .Llw
.Llw_sep:
        test    r10d, r10d
        jz      .Llw
        call    lst_class
        inc     r8
        xor     r9d, r9d
        xor     r10d, r10d
        jmp     .Llw
.Llw_end:
        test    r10d, r10d
        jz      .Llw_ret
        call    lst_class
        inc     r8
.Llw_ret:
        mov     rax, r8
        ret

# lst_count(rdi=descriptor, rsi=string, edx=len): bump the mention counter of a string
#   descriptor: +0 entries, +8 pool, +16 pool used, +24 distinct strings (max 6000)
lst_count:
        test    edx, edx
        jz      .Lct_r0
        push    rbx
        push    r12
        push    r13
        push    r14
        push    r15
        mov     r12, rdi
        mov     r13, rsi
        mov     r14d, edx
        mov     rax, 0xcbf29ce484222325
        mov     r8, 0x100000001b3
        xor     ecx, ecx
.Lct_h:
        movzx   edx, byte ptr [r13+rcx]
        xor     rax, rdx
        imul    rax, r8
        inc     ecx
        cmp     ecx, r14d
        jb      .Lct_h
        mov     rbx, rax
        and     rbx, LST_TSLOTS-1
        mov     r15, [r12]
.Lct_probe:
        mov     rax, rbx
        shl     rax, 4
        lea     rdi, [r15+rax]
        mov     ecx, [rdi+8]
        test    ecx, ecx
        jz      .Lct_new
        cmp     ecx, r14d
        jne     .Lct_next
        mov     eax, [rdi+4]
        add     rax, [r12+8]
        xor     ecx, ecx
.Lct_cmp:
        cmp     ecx, r14d
        jae     .Lct_hit
        mov     dl, [rax+rcx]
        cmp     dl, [r13+rcx]
        jne     .Lct_next
        inc     ecx
        jmp     .Lct_cmp
.Lct_hit:
        inc     dword ptr [rdi]
        jmp     .Lct_ret
.Lct_next:
        inc     rbx
        and     rbx, LST_TSLOTS-1
        jmp     .Lct_probe
.Lct_new:
        cmp     qword ptr [r12+24], 6000
        jae     .Lct_ret
        mov     rax, [r12+16]
        lea     rcx, [rax+r14]
        cmp     rcx, LST_POOL
        ja      .Lct_ret
        mov     [r12+16], rcx
        mov     rdx, [r12+8]
        add     rdx, rax                    # destination in the pool
        mov     [rdi+4], eax
        mov     [rdi+8], r14d
        mov     dword ptr [rdi], 1
        inc     qword ptr [r12+24]
        xor     ecx, ecx
.Lct_cp:
        mov     al, [r13+rcx]
        mov     [rdx+rcx], al
        inc     ecx
        cmp     ecx, r14d
        jb      .Lct_cp
.Lct_ret:
        pop     r15
        pop     r14
        pop     r13
        pop     r12
        pop     rbx
.Lct_r0:
        ret

# lst_top3(rdi=descriptor): print the three most mentioned strings
lst_top3:
        push    rbx
        push    r12
        push    r13
        push    r14
        push    r15
        sub     rsp, 32
        mov     r12, rdi
        mov     qword ptr [rsp], -1
        mov     qword ptr [rsp+8], -1
        mov     qword ptr [rsp+16], -1
        xor     r13d, r13d                  # round
.Ltp_round:
        cmp     r13d, 3
        jae     .Ltp_done
        mov     r14, -1                     # best slot
        xor     r15d, r15d                  # best count
        xor     ebx, ebx
        mov     rsi, [r12]
.Ltp_scan:
        cmp     ebx, LST_TSLOTS
        jae     .Ltp_best
        mov     rax, rbx
        shl     rax, 4
        mov     ecx, [rsi+rax+8]
        test    ecx, ecx
        jz      .Ltp_nx
        mov     ecx, [rsi+rax]
        cmp     rcx, r15
        jbe     .Ltp_nx
        cmp     rbx, [rsp]
        je      .Ltp_nx
        cmp     rbx, [rsp+8]
        je      .Ltp_nx
        cmp     rbx, [rsp+16]
        je      .Ltp_nx
        mov     r15, rcx
        mov     r14, rbx
.Ltp_nx:
        inc     ebx
        jmp     .Ltp_scan
.Ltp_best:
        cmp     r14, -1
        je      .Ltp_done
        mov     [rsp+r13*8], r14
        lea     rdi, [rip+lst_br]
        call    out_cstr
        mov     rsi, [r12]
        mov     rax, r14
        shl     rax, 4
        add     rsi, rax
        mov     edx, [rsi+8]
        mov     eax, [rsi+4]
        add     rax, [r12+8]
        mov     rsi, rax
        call    out_bytes
        lea     rdi, [rip+lst_br2]
        call    out_cstr
        mov     rax, r15
        call    lkio_say_u
        lea     rdi, [rip+lst_br3]
        call    out_cstr
        inc     r13d
        jmp     .Ltp_round
.Ltp_done:
        add     rsp, 32
        pop     r15
        pop     r14
        pop     r13
        pop     r12
        pop     rbx
        ret

# lst_bar(rax=value, rdx=max): prints 1..30 '#' (nothing for 0)
lst_bar:
        push    rbx
        mov     rbx, rax
        test    rax, rax
        jz      .Lbar_r
        test    rdx, rdx
        jz      .Lbar_r
        imul    rax, rax, 30
        mov     rcx, rdx
        xor     edx, edx
        div     rcx
        test    rax, rax
        jnz     .Lbar_n
        mov     eax, 1
.Lbar_n:
        mov     ebx, eax
.Lbar_l:
        mov     edi, '#'
        call    out_ch
        dec     ebx
        jnz     .Lbar_l
        mov     edi, ' '
        call    out_ch
.Lbar_r:
        pop     rbx
        ret

# ---------------------------------------------------------------------
# lst_row(rdi=*MEM_REC): add one row to the global and the scope statistics
# ---------------------------------------------------------------------
lst_row:
        push    rbx
        push    rbp
        push    r12
        push    r13
        push    r14
        push    r15
        mov     r12, rdi
        mov     rax, [r12+MR_TS_KEY]
        mov     [rip+lst_t_key], rax
        mov     rcx, rax
        shr     rcx, 40
        cmp     ecx, 1970
        jb      .Lrow_ret
        cmp     ecx, 2169
        ja      .Lrow_ret
        mov     [rip+lst_t_y], rcx
        mov     rcx, rax
        shr     rcx, 32
        movzx   ecx, cl
        cmp     ecx, 1
        jb      .Lrow_ret
        cmp     ecx, 12
        ja      .Lrow_ret
        mov     [rip+lst_t_m], rcx
        mov     rcx, rax
        shr     rcx, 24
        movzx   ecx, cl
        cmp     ecx, 1
        jb      .Lrow_ret
        cmp     ecx, 31
        ja      .Lrow_ret
        mov     [rip+lst_t_d], rcx
        mov     rcx, rax
        shr     rcx, 16
        movzx   ecx, cl
        cmp     ecx, 23
        ja      .Lrow_ret
        mov     [rip+lst_t_h], rcx
        mov     edi, [rip+lst_t_y]
        mov     esi, [rip+lst_t_m]
        mov     edx, [rip+lst_t_d]
        call    lst_dfc
        cmp     rax, 0
        jl      .Lrow_ret
        cmp     rax, LST_DAYN
        jae     .Lrow_ret
        mov     [rip+lst_t_idx], rax
        mov     rsi, [r12+MR_ACT_PTR]
        mov     ecx, [r12+MR_ACT_LEN]
        call    lst_words
        mov     [rip+lst_t_tot], rax
        # manual unless the tag is "lk"
        mov     qword ptr [rip+lst_t_man], 1
        cmp     dword ptr [r12+MR_TAG_LEN], 2
        jne     .Lrow_g
        mov     rsi, [r12+MR_TAG_PTR]
        cmp     word ptr [rsi], 0x6B6C      # "lk"
        jne     .Lrow_g
        mov     qword ptr [rip+lst_t_man], 0
.Lrow_g:
        mov     rbx, [rip+lst_t_tot]
        inc     qword ptr [rip+lst_g_rows]
        add     [rip+lst_g_words], rbx
        mov     rax, [rip+lst_t_key]
        mov     rcx, [rip+lst_g_first]
        test    rcx, rcx
        jz      .Lrow_f1
        cmp     rax, rcx
        jae     .Lrow_f2
.Lrow_f1:
        mov     [rip+lst_g_first], rax
.Lrow_f2:
        cmp     rax, [rip+lst_g_last]
        jbe     .Lrow_f3
        mov     [rip+lst_g_last], rax
.Lrow_f3:
        mov     rcx, [rip+lst_t_idx]
        lea     rax, [rip+lst_day_rows]
        inc     dword ptr [rax+rcx*4]
        mov     eax, [rip+lst_t_y]
        imul    eax, eax, 10000
        mov     edx, [rip+lst_t_m]
        imul    edx, edx, 100
        add     eax, edx
        add     eax, [rip+lst_t_d]
        lea     rdx, [rip+lst_day_date]
        mov     [rdx+rcx*4], eax
        cmp     qword ptr [rip+lst_t_man], 0
        je      .Lrow_scope
        add     [rip+lst_g_manual], rbx
        lea     rax, [rip+lst_day_man]
        add     [rax+rcx*4], ebx
        mov     rax, [rip+lst_t_y]
        sub     rax, 1970
        lea     rdx, [rip+lst_g_year]
        add     [rdx+rax*8], rbx
.Lrow_scope:
        # in the requested scope?
        mov     rax, [rip+lst_kind]
        test    rax, rax
        jz      .Lrow_in
        mov     rcx, [rip+lst_t_y]
        cmp     rcx, [rip+lst_Y]
        jne     .Lrow_ret
        cmp     rax, 1
        je      .Lrow_in
        mov     rcx, [rip+lst_t_m]
        cmp     rcx, [rip+lst_M]
        jne     .Lrow_ret
        cmp     rax, 2
        je      .Lrow_in
        mov     rcx, [rip+lst_t_d]
        cmp     rcx, [rip+lst_D]
        jne     .Lrow_ret
.Lrow_in:
        inc     qword ptr [rip+lst_s_rows]
        inc     qword ptr [rip+lst_f_rows]
        add     [rip+lst_s_words], rbx
        mov     rcx, [rip+lst_t_h]
        lea     rax, [rip+lst_hist]
        inc     qword ptr [rax+rcx*8]
        mov     rcx, [rip+lst_t_m]
        lea     rax, [rip+lst_s_monthp]
        inc     qword ptr [rax+rcx*8]
        mov     rcx, [rip+lst_t_d]
        lea     rax, [rip+lst_s_dayp]
        inc     qword ptr [rax+rcx*8]
        cmp     qword ptr [rip+lst_t_man], 0
        je      .Lrow_auto
        add     [rip+lst_s_manual], rbx
        inc     qword ptr [rip+lst_s_mrows]
        mov     rax, [rip+lst_t_pure]
        add     [rip+lst_s_pure], rax
        mov     rax, [rip+lst_t_alnum]
        add     [rip+lst_s_alnum], rax
        mov     rax, [rip+lst_t_piped]
        add     [rip+lst_s_piped], rax
        mov     rax, [rip+lst_t_sym]
        add     [rip+lst_s_sym], rax
        mov     rcx, [rip+lst_t_m]
        lea     rax, [rip+lst_s_month]
        add     [rax+rcx*8], rbx
        mov     rcx, [rip+lst_t_d]
        lea     rax, [rip+lst_s_dayc]
        add     [rax+rcx*8], rbx
        jmp     .Lrow_meta
.Lrow_auto:
        add     [rip+lst_s_auto], rbx
.Lrow_meta:
        lea     rdi, [rip+lst_td_tags]
        mov     rsi, [r12+MR_TAG_PTR]
        mov     edx, [r12+MR_TAG_LEN]
        call    lst_count
        # context: only rows that are neither "lk" nor "bash"
        cmp     qword ptr [rip+lst_t_man], 0
        je      .Lrow_ret
        cmp     dword ptr [r12+MR_TAG_LEN], 4
        jne     .Lrow_ctx
        mov     rsi, [r12+MR_TAG_PTR]
        cmp     dword ptr [rsi], 0x68736162 # "bash"
        je      .Lrow_ret
.Lrow_ctx:
        lea     rdi, [rip+lst_td_ctx]
        mov     rsi, [r12+MR_CTX_PTR]
        mov     edx, [r12+MR_CTX_LEN]
        call    lst_count
.Lrow_ret:
        pop     r15
        pop     r14
        pop     r13
        pop     r12
        pop     rbp
        pop     rbx
        ret

# lst_load(rdi=file name in LK_DIR) -> rax = map ptr (0 = skipped), rdx = map len; rows decoded into the arenas
lst_load:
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
        jz      .Lld_err
        mov     byte ptr [rax], 0
        lea     rdi, [rip+pbuf2]
        call    lk_map_any
        test    rax, rax
        jz      .Lld_err
        push    rax
        push    rdx
        mov     rdi, rax
        mov     rsi, rdx
        call    decode_mapped_file
        test    eax, eax
        jnz     .Lld_bad
        pop     rdx
        pop     rax
        pop     r12
        ret
.Lld_bad:
        pop     rsi
        pop     rdi
        call    unmap_file
.Lld_err:
        xor     eax, eax
        xor     edx, edx
        pop     r12
        ret

# ---------------------------------------------------------------------
# cmd_lkstat(rdi=argument cstr, esi=unused)
# ---------------------------------------------------------------------
cmd_lkstat:
        push    rbx
        push    rbp
        push    r12
        push    r13
        push    r14
        push    r15
        sub     rsp, 24
        call    skip_ws
        mov     rbx, rdi
        # ---- parse the scope: nothing | all | YYYY | YYYYMM | YYYYMMDD ----
        xor     r12d, r12d                  # kind
        xor     r13d, r13d                  # digits
        cmp     byte ptr [rbx], 0
        je      .Lkst_scoped
        lea     rsi, [rip+lst_w_all]
        mov     rdi, rbx
        call    streq
        test    eax, eax
        jnz     .Lkst_scoped
        xor     r14d, r14d                  # value
.Lkst_dg:
        movzx   eax, byte ptr [rbx+r13]
        test    al, al
        jz      .Lkst_dgd
        cmp     al, ' '
        je      .Lkst_dgd
        sub     eax, '0'
        cmp     eax, 9
        ja      .Lkst_bad
        imul    r14, r14, 10
        add     r14, rax
        inc     r13d
        cmp     r13d, 9
        jb      .Lkst_dg
        jmp     .Lkst_bad
.Lkst_dgd:
        cmp     r13d, 4
        je      .Lkst_y
        cmp     r13d, 6
        je      .Lkst_m
        cmp     r13d, 8
        je      .Lkst_d
        jmp     .Lkst_bad
.Lkst_y:
        mov     r12d, 1
        mov     [rip+lst_Y], r14
        mov     qword ptr [rip+lst_M], 0
        mov     qword ptr [rip+lst_D], 0
        jmp     .Lkst_chk
.Lkst_m:
        mov     r12d, 2
        mov     rax, r14
        xor     edx, edx
        mov     ecx, 100
        div     rcx
        mov     [rip+lst_M], rdx
        mov     [rip+lst_Y], rax
        mov     qword ptr [rip+lst_D], 0
        jmp     .Lkst_chk
.Lkst_d:
        mov     r12d, 3
        mov     rax, r14
        xor     edx, edx
        mov     ecx, 100
        div     rcx
        mov     [rip+lst_D], rdx
        xor     edx, edx
        div     rcx
        mov     [rip+lst_M], rdx
        mov     [rip+lst_Y], rax
.Lkst_chk:
        cmp     qword ptr [rip+lst_Y], 1970
        jb      .Lkst_bad
        cmp     qword ptr [rip+lst_Y], 2169
        ja      .Lkst_bad
        cmp     r12d, 1
        je      .Lkst_scoped
        cmp     qword ptr [rip+lst_M], 1
        jb      .Lkst_bad
        cmp     qword ptr [rip+lst_M], 12
        ja      .Lkst_bad
        cmp     r12d, 2
        je      .Lkst_scoped
        cmp     qword ptr [rip+lst_D], 1
        jb      .Lkst_bad
        cmp     qword ptr [rip+lst_D], 31
        ja      .Lkst_bad
.Lkst_scoped:
        # ---- clear all statistics, then point the string tables at their storage ----
        lea     rdi, [rip+lst_begin]
        lea     rcx, [rip+lst_end]
        sub     rcx, rdi
        shr     rcx, 3
        xor     eax, eax
        rep stosq
        mov     [rip+lst_kind], r12
        lea     rax, [rip+lst_ent_tags]
        mov     [rip+lst_td_tags], rax
        lea     rax, [rip+lst_pool_tags]
        mov     [rip+lst_td_tags+8], rax
        lea     rax, [rip+lst_ent_ctx]
        mov     [rip+lst_td_ctx], rax
        lea     rax, [rip+lst_pool_ctx]
        mov     [rip+lst_td_ctx+8], rax
        call    ensure_arenas
        test    rax, rax
        jnz     .Lkst_nodir
        call    list_dir
        test    rax, rax
        jnz     .Lkst_nodir
        xor     ebx, ebx
.Lkst_file:
        cmp     rbx, [rip+file_count]
        jae     .Lkst_report
        lea     rcx, [rip+fileptrs]
        mov     rdi, [rcx+rbx*8]
        mov     r13, rdi                    # name (kept for "largest file")
        inc     rbx
        mov     qword ptr [rip+lst_f_rows], 0
        call    lst_load
        test    rax, rax
        jz      .Lkst_file
        mov     r14, rax                    # map
        mov     r15, rdx                    # map len
        xor     ebp, ebp
.Lkst_rows:
        cmp     rbp, [rip+rec_count]
        jae     .Lkst_rdone
        mov     rdi, rbp
        shl     rdi, 6
        add     rdi, [rip+rec_arena_ptr]
        call    lst_row
        inc     rbp
        jmp     .Lkst_rows
.Lkst_rdone:
        mov     rax, [rip+lst_f_rows]
        cmp     rax, [rip+lst_best_rows]
        jbe     .Lkst_unmap
        mov     [rip+lst_best_rows], rax
        mov     [rip+lst_best_name], r13
.Lkst_unmap:
        mov     rdi, r14
        mov     rsi, r15
        call    unmap_file
        jmp     .Lkst_file
.Lkst_bad:
        lea     rdi, [rip+lst_usage]
        call    out_cstr
        jmp     .Lkst_out
.Lkst_nodir:
        lea     rdi, [rip+lst_nodir]
        call    out_cstr
        jmp     .Lkst_out
.Lkst_report:
        cmp     qword ptr [rip+lst_s_rows], 0
        jne     .Lkst_have
        lea     rdi, [rip+lst_empty]
        call    out_cstr
        jmp     .Lkst_out
.Lkst_have:
        call    lst_report
.Lkst_out:
        call    out_flush
        add     rsp, 24
        pop     r15
        pop     r14
        pop     r13
        pop     r12
        pop     rbp
        pop     rbx
        xor     eax, eax
        ret

# ---------------------------------------------------------------------
# lst_report(): day table summary, then print every section
# ---------------------------------------------------------------------
lst_report:
        push    rbx
        push    rbp
        push    r12
        push    r13
        push    r14
        push    r15
        sub     rsp, 16
        # ---- scope day range [lo, hi] ----
        mov     rax, [rip+lst_kind]
        test    rax, rax
        jnz     .Lrp_r1
        mov     qword ptr [rip+lst_lo], 0
        mov     qword ptr [rip+lst_hi], LST_DAYN-1
        jmp     .Lrp_rd
.Lrp_r1:
        mov     edi, [rip+lst_Y]
        mov     esi, 1
        cmp     rax, 1
        je      .Lrp_ry
        mov     esi, [rip+lst_M]
        cmp     rax, 2
        je      .Lrp_rm
        mov     edx, [rip+lst_D]
        call    lst_dfc
        mov     [rip+lst_lo], rax
        mov     [rip+lst_hi], rax
        jmp     .Lrp_rd
.Lrp_ry:
        mov     edx, 1
        call    lst_dfc
        mov     [rip+lst_lo], rax
        mov     edi, [rip+lst_Y]
        inc     edi
        mov     esi, 1
        mov     edx, 1
        call    lst_dfc
        dec     rax
        mov     [rip+lst_hi], rax
        jmp     .Lrp_rd
.Lrp_rm:
        mov     edx, 1
        call    lst_dfc
        mov     [rip+lst_lo], rax
        mov     edi, [rip+lst_Y]
        mov     esi, [rip+lst_M]
        inc     esi
        cmp     esi, 13
        jb      .Lrp_rm2
        mov     esi, 1
        inc     edi
.Lrp_rm2:
        mov     edx, 1
        call    lst_dfc
        dec     rax
        mov     [rip+lst_hi], rax
.Lrp_rd:
        # ---- active days, most verbose day ----
        xor     ebx, ebx
        lea     r8, [rip+lst_day_rows]
        lea     r9, [rip+lst_day_man]
.Lrp_d:
        cmp     ebx, LST_DAYN
        jae     .Lrp_dd
        mov     eax, [r8+rbx*4]
        test    eax, eax
        jz      .Lrp_dn
        inc     qword ptr [rip+lst_g_active]
        cmp     rbx, [rip+lst_lo]
        jb      .Lrp_dn
        cmp     rbx, [rip+lst_hi]
        ja      .Lrp_dn
        inc     qword ptr [rip+lst_s_active]
        mov     eax, [r9+rbx*4]
        cmp     rax, [rip+lst_vwords]
        jbe     .Lrp_dn
        mov     [rip+lst_vwords], rax
        mov     [rip+lst_vday], rbx
.Lrp_dn:
        inc     ebx
        jmp     .Lrp_d
.Lrp_dd:
        # ---- title ----
        lea     rdi, [rip+lst_h_a]
        call    out_cstr
        mov     rax, [rip+lst_kind]
        lea     rdi, [rip+lst_scope0]
        test    rax, rax
        jz      .Lrp_t1
        lea     rdi, [rip+lst_scope1]
        cmp     rax, 1
        je      .Lrp_t1
        lea     rdi, [rip+lst_scope2]
        cmp     rax, 2
        je      .Lrp_t1
        lea     rdi, [rip+lst_scope3]
.Lrp_t1:
        call    out_cstr
        cmp     qword ptr [rip+lst_kind], 0
        je      .Lrp_t2
        mov     rax, [rip+lst_Y]
        lea     rdi, [rip+lst_dbuf]
        mov     ecx, 4
        call    lst_put_pad
        cmp     qword ptr [rip+lst_kind], 1
        je      .Lrp_tz
        mov     byte ptr [rdi], '-'
        inc     rdi
        mov     eax, [rip+lst_M]
        mov     ecx, 2
        call    lst_put_pad
        cmp     qword ptr [rip+lst_kind], 2
        je      .Lrp_tz
        mov     byte ptr [rdi], '-'
        inc     rdi
        mov     eax, [rip+lst_D]
        mov     ecx, 2
        call    lst_put_pad
.Lrp_tz:
        mov     byte ptr [rdi], 0
        lea     rdi, [rip+lst_dbuf]
        call    out_cstr
        lea     rdi, [rip+lst_scope_e]
        call    out_cstr
.Lrp_t2:
        lea     rdi, [rip+lst_h_b]
        call    out_cstr
        # ---- 1. origin & scale ----
        lea     rdi, [rip+lst_s1]
        call    out_cstr
        mov     rax, [rip+lst_g_first]
        mov     rcx, rax
        shr     rcx, 40
        imul    ecx, ecx, 10000
        mov     rdx, rax
        shr     rdx, 32
        movzx   edx, dl
        imul    edx, edx, 100
        add     ecx, edx
        shr     rax, 24
        movzx   eax, al
        add     ecx, eax
        mov     edi, ecx
        call    lst_say_date
        lea     rdi, [rip+lst_s1b]
        call    out_cstr
        mov     rax, [rip+lst_s_words]
        call    lkio_say_u
        lea     rdi, [rip+lst_s1c]
        call    out_cstr
        mov     rax, [rip+lst_s_words]
        mov     rdx, [rip+lst_g_words]
        call    lst_pct
        call    lkio_say_u
        lea     rdi, [rip+lst_s1d]
        call    out_cstr
        mov     rax, [rip+lst_s_active]
        call    lkio_say_u
        mov     edi, ' '
        call    out_ch
        mov     edi, '/'
        call    out_ch
        mov     edi, ' '
        call    out_ch
        mov     rax, [rip+lst_g_active]
        call    lkio_say_u
        lea     rdi, [rip+lst_s1e]
        call    out_cstr
        # ---- growth matrix ----
        cmp     qword ptr [rip+lst_kind], 3
        jae     .Lrp_s2
        lea     rdi, [rip+lst_mx]
        call    out_cstr
        call    lst_matrix
.Lrp_s2:
        # ---- 2. lexical ----
        lea     rdi, [rip+lst_s2]
        call    out_cstr
        mov     rax, [rip+lst_s_words]
        call    lkio_say_u
        lea     rdi, [rip+lst_s2b]
        call    out_cstr
        mov     rax, [rip+lst_s_manual]
        call    lkio_say_u
        lea     rdi, [rip+lst_s2c]
        call    out_cstr
        mov     rax, [rip+lst_s_manual]
        mov     rdx, [rip+lst_s_words]
        call    lst_pct
        call    lkio_say_u
        lea     rdi, [rip+lst_s2d]
        call    out_cstr
        mov     rax, [rip+lst_s_auto]
        call    lkio_say_u
        lea     rdi, [rip+lst_s2c]
        call    out_cstr
        mov     rax, [rip+lst_s_auto]
        mov     rdx, [rip+lst_s_words]
        call    lst_pct
        call    lkio_say_u
        lea     rdi, [rip+lst_s2e]
        call    out_cstr
        mov     rax, [rip+lst_s_pure]
        call    lkio_say_u
        lea     rdi, [rip+lst_s2f]
        call    out_cstr
        mov     rax, [rip+lst_s_alnum]
        call    lkio_say_u
        lea     rdi, [rip+lst_s2g]
        call    out_cstr
        mov     rax, [rip+lst_s_piped]
        call    lkio_say_u
        lea     rdi, [rip+lst_s2h]
        call    out_cstr
        mov     rax, [rip+lst_s_sym]
        call    lkio_say_u
        lea     rdi, [rip+lst_s2i]
        call    out_cstr
        mov     rax, [rip+lst_s_manual]
        mov     rcx, [rip+lst_s_mrows]
        test    rcx, rcx
        jz      .Lrp_v0
        xor     edx, edx
        div     rcx
        jmp     .Lrp_v1
.Lrp_v0:
        xor     eax, eax
.Lrp_v1:
        call    lkio_say_u
        lea     rdi, [rip+lst_s2j]
        call    out_cstr
        # ---- 3. dominance ----
        lea     rdi, [rip+lst_s3]
        call    out_cstr
        lea     rdi, [rip+lst_td_ctx]
        call    lst_top3
        lea     rdi, [rip+lst_s3b]
        call    out_cstr
        lea     rdi, [rip+lst_td_tags]
        call    lst_top3
        # ---- 4. local bests ----
        lea     rdi, [rip+lst_s4]
        call    out_cstr
        mov     rax, [rip+lst_vday]
        lea     rcx, [rip+lst_day_date]
        mov     edi, [rcx+rax*4]
        call    lst_say_date
        lea     rdi, [rip+lst_paren]
        call    out_cstr
        mov     rax, [rip+lst_vwords]
        call    lkio_say_u
        lea     rdi, [rip+lst_s4b]
        call    out_cstr
        mov     rax, [rip+lst_s_rows]
        mov     rcx, [rip+lst_s_active]
        test    rcx, rcx
        jz      .Lrp_a0
        xor     edx, edx
        div     rcx
        jmp     .Lrp_a1
.Lrp_a0:
        xor     eax, eax
.Lrp_a1:
        call    lkio_say_u
        lea     rdi, [rip+lst_s4c]
        call    out_cstr
        mov     rdi, [rip+lst_best_name]
        test    rdi, rdi
        jz      .Lrp_nf
        call    out_cstr
        lea     rdi, [rip+lst_paren]
        call    out_cstr
        mov     rax, [rip+lst_best_rows]
        call    lkio_say_u
        lea     rdi, [rip+lst_s4d]
        call    out_cstr
        jmp     .Lrp_s5
.Lrp_nf:
        mov     edi, '-'
        call    out_ch
        mov     edi, 10
        call    out_ch
.Lrp_s5:
        # ---- 5. behaviour ----
        xor     ebx, ebx                    # peak hour
        xor     r12d, r12d                  # peak count
        xor     ecx, ecx
        lea     r8, [rip+lst_hist]
.Lrp_h:
        cmp     ecx, 24
        jae     .Lrp_hd
        mov     rax, [r8+rcx*8]
        cmp     rax, r12
        jbe     .Lrp_hn
        mov     r12, rax
        mov     ebx, ecx
.Lrp_hn:
        inc     ecx
        jmp     .Lrp_h
.Lrp_hd:
        lea     rdi, [rip+lst_s5]
        call    out_cstr
        lea     rdi, [rip+lst_p0]           # 22-04 night owl, 05-08 early, 09-11 morning, 12-17 day, 18-21 evening
        cmp     ebx, 4
        jbe     .Lrp_pp
        lea     rdi, [rip+lst_p1]
        cmp     ebx, 8
        jbe     .Lrp_pp
        lea     rdi, [rip+lst_p2]
        cmp     ebx, 11
        jbe     .Lrp_pp
        lea     rdi, [rip+lst_p3]
        cmp     ebx, 17
        jbe     .Lrp_pp
        lea     rdi, [rip+lst_p4]
        cmp     ebx, 21
        jbe     .Lrp_pp
        lea     rdi, [rip+lst_p0]
.Lrp_pp:
        call    out_cstr
        lea     rdi, [rip+lst_s5b]
        call    out_cstr
        mov     eax, ebx
        lea     rdi, [rip+lst_dbuf]
        mov     ecx, 2
        call    lst_put_pad
        mov     byte ptr [rdi], 0
        lea     rdi, [rip+lst_dbuf]
        call    out_cstr
        lea     rdi, [rip+lst_s5c]
        call    out_cstr
        mov     rax, r12
        call    lkio_say_u
        lea     rdi, [rip+lst_s5d]
        call    out_cstr
        # ---- monthly consistency ----
        cmp     qword ptr [rip+lst_kind], 2
        jne     .Lrp_foot
        lea     rdi, [rip+lst_s6]
        call    out_cstr
        mov     rax, [rip+lst_s_active]
        call    lkio_say_u
        mov     edi, '/'
        call    out_ch
        mov     rax, [rip+lst_hi]
        sub     rax, [rip+lst_lo]
        inc     rax
        mov     r12, rax                    # days in the month
        call    lkio_say_u
        lea     rdi, [rip+lst_s6b]
        call    out_cstr
        mov     rax, [rip+lst_Y]
        lea     rdi, [rip+lst_dbuf]
        mov     ecx, 4
        call    lst_put_pad
        mov     byte ptr [rdi], '-'
        inc     rdi
        mov     eax, [rip+lst_M]
        mov     ecx, 2
        call    lst_put_pad
        mov     byte ptr [rdi], 0
        lea     rdi, [rip+lst_dbuf]
        call    out_cstr
        lea     rdi, [rip+lst_s6c]
        call    out_cstr
        mov     rax, [rip+lst_s_active]
        mov     rdx, r12
        call    lst_pct
        mov     r13, rax                    # percent
        imul    rax, rax, 20
        xor     edx, edx
        mov     ecx, 100
        div     rcx
        mov     rbx, rax                    # filled cells
        xor     r14d, r14d
.Lrp_cb:
        cmp     r14d, 20
        jae     .Lrp_cbd
        mov     edi, '#'
        cmp     r14, rbx
        jb      .Lrp_cc
        mov     edi, '-'
.Lrp_cc:
        call    out_ch
        inc     r14d
        jmp     .Lrp_cb
.Lrp_cbd:
        lea     rdi, [rip+lst_s6d]
        call    out_cstr
        mov     rax, r13
        call    lkio_say_u
        mov     edi, '%'
        call    out_ch
        mov     edi, 10
        call    out_ch
.Lrp_foot:
        lea     rdi, [rip+lst_foot]
        call    out_cstr
        add     rsp, 16
        pop     r15
        pop     r14
        pop     r13
        pop     r12
        pop     rbp
        pop     rbx
        ret

# ---------------------------------------------------------------------
# lst_matrix(): growth bars of manual words per year (lifetime), month (year) or day (month)
# ---------------------------------------------------------------------
lst_matrix:
        push    rbx
        push    rbp
        push    r12
        push    r13
        push    r14
        push    r15
        mov     rax, [rip+lst_kind]
        test    rax, rax
        jnz     .Lmx_sc
        # lifetime: years first..last, value g_year[y-1970]
        mov     rax, [rip+lst_g_first]
        shr     rax, 40
        mov     r14, rax                    # first year
        mov     rax, [rip+lst_g_last]
        shr     rax, 40
        mov     r15, rax                    # last year
        lea     r8, [rip+lst_g_year]
        jmp     .Lmx_prep
.Lmx_sc:
        cmp     rax, 1
        jne     .Lmx_day
        mov     r14d, 1                     # months 1 .. last month with rows
        mov     r15d, 12
        lea     r9, [rip+lst_s_monthp]
.Lmx_lm:
        cmp     qword ptr [r9+r15*8], 0
        jne     .Lmx_lmd
        dec     r15d
        jnz     .Lmx_lm
.Lmx_lmd:
        lea     r8, [rip+lst_s_month]
        jmp     .Lmx_prep
.Lmx_day:
        mov     r14d, 1
        mov     r15d, 31
        lea     r9, [rip+lst_s_dayp]
.Lmx_ld:
        cmp     qword ptr [r9+r15*8], 0
        jne     .Lmx_ldd
        dec     r15d
        jnz     .Lmx_ld
.Lmx_ldd:
        lea     r8, [rip+lst_s_dayc]
.Lmx_prep:
        # r8 = value table, r14..r15 = label range ; the table index is label (year tables: label-1970)
        xor     r12d, r12d                  # max value
        mov     rbx, r14
.Lmx_max:
        cmp     rbx, r15
        ja      .Lmx_go
        mov     rax, rbx
        cmp     qword ptr [rip+lst_kind], 0
        jne     .Lmx_m1
        sub     rax, 1970
.Lmx_m1:
        mov     rax, [r8+rax*8]
        cmp     rax, r12
        jbe     .Lmx_m2
        mov     r12, rax
.Lmx_m2:
        inc     rbx
        jmp     .Lmx_max
.Lmx_go:
        mov     rbx, r14
.Lmx_row:
        cmp     rbx, r15
        ja      .Lmx_ret
        lea     rdi, [rip+lst_lbl_a]
        call    out_cstr
        # label
        cmp     qword ptr [rip+lst_kind], 0
        jne     .Lmx_l1
        mov     eax, ebx
        lea     rdi, [rip+lst_dbuf]
        mov     ecx, 4
        call    lst_put_pad
        jmp     .Lmx_lend
.Lmx_l1:
        mov     rax, [rip+lst_Y]
        lea     rdi, [rip+lst_dbuf]
        mov     ecx, 4
        call    lst_put_pad
        mov     byte ptr [rdi], '-'
        inc     rdi
        cmp     qword ptr [rip+lst_kind], 1
        jne     .Lmx_l2
        mov     eax, ebx
        mov     ecx, 2
        call    lst_put_pad
        jmp     .Lmx_lend
.Lmx_l2:
        mov     eax, [rip+lst_M]
        mov     ecx, 2
        call    lst_put_pad
        mov     byte ptr [rdi], '-'
        inc     rdi
        mov     eax, ebx
        mov     ecx, 2
        call    lst_put_pad
.Lmx_lend:
        mov     byte ptr [rdi], 0
        lea     rdi, [rip+lst_dbuf]
        call    out_cstr
        lea     rdi, [rip+lst_lbl_b]
        call    out_cstr
        mov     rax, rbx
        cmp     qword ptr [rip+lst_kind], 0
        jne     .Lmx_v1
        sub     rax, 1970
.Lmx_v1:
        lea     r8, [rip+lst_g_year]
        cmp     qword ptr [rip+lst_kind], 0
        je      .Lmx_v2
        lea     r8, [rip+lst_s_month]
        cmp     qword ptr [rip+lst_kind], 1
        je      .Lmx_v2
        lea     r8, [rip+lst_s_dayc]
.Lmx_v2:
        mov     r13, [r8+rax*8]
        mov     rax, r13
        mov     rdx, r12
        call    lst_bar
        mov     rax, r13
        call    lkio_say_u
        lea     rdi, [rip+lst_words_w]
        call    out_cstr
        inc     rbx
        jmp     .Lmx_row
.Lmx_ret:
        pop     r15
        pop     r14
        pop     r13
        pop     r12
        pop     rbp
        pop     rbx
        ret
        .section .rodata
lst_w_all:      .asciz "all"
        .text
