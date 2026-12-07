# ---------------------------------------------------------------------
# Input Line Reader & Dispatcher
# ---------------------------------------------------------------------
getc:
        mov     rax, [rip+in_pos]
        cmp     rax, [rip+in_len]
        jb      .Lgc_have
        xor     eax, eax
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

read_line:
        call    lkcrypt_forget              # never keep a passphrase between prompts
        cmp     qword ptr [rip+is_tty], 0
        je      read_line_plain
        cmp     qword ptr [rip+out_tty], 0
        je      read_line_plain
        jmp     read_line_edit              # falls back to plain if raw mode fails

read_line_plain:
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
        cmp     byte ptr [rdx+rbx-1], 13
        jne     .Lrl_term
        dec     ebx
.Lrl_term:
        mov     byte ptr [rdx+rbx], 0
        mov     eax, ebx
        pop     rbx
        ret

.macro EMITL tag, ctx
        lea     rdi, [rip+\tag]
        lea     rsi, [rip+\ctx]
        mov     rdx, r14
        mov     rcx, r15
        call    emit_entry
        test    rax, rax
        jnz     .Lhl_fatal
.endm

.macro EMITB
        mov     rdi, r14
        call    set_cmdctx
        lea     rdi, [rip+s_bash]
        lea     rsi, [rip+cmdctx]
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
        mov     r14, rdi
        mov     r15, rsi
.Lhl_top:
        xor     ecx, ecx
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
        lea     r12, [r14+rcx]
        mov     r13, r15
        sub     r13, rcx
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
        mov     byte ptr [r14+rcx], 0
        xor     ebx, ebx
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
.Lhl_strip:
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
        lea     r8, [rip+kw_tab]
.Lhl_kw:
        mov     esi, [r8]
        test    esi, esi
        jz      .Lhl_c3
        mov     rdi, r14
        call    streq
        add     r8, 8
        test    eax, eax
        jz      .Lhl_kw
        mov     ebx, [r8-4]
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
        cmp     ebx, 5
        je      .Lhl_dispatch
        mov     rcx, [rip+h_toklen]
        mov     al, [rip+h_savech]
        mov     [r14+rcx], al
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
        cmp     ebx, 12
        je      .Lhl_lkl
        cmp     ebx, 11
        je      .Lhl_clear
        cmp     ebx, 13
        je      .Lhl_n13
        cmp     ebx, 14
        je      .Lhl_n14
        cmp     ebx, 15
        je      .Lhl_n15
        cmp     ebx, 16
        je      .Lhl_n16
        cmp     ebx, 17
        je      .Lhl_n17
        cmp     ebx, 8
        jae     .Lhl_lks
        jmp     .Lhl_plain
.Lhl_n13:
        lea     rdi, [rip+s_lkconvert]
        jmp     .Lhl_gen
.Lhl_n14:
        lea     rdi, [rip+s_lkmerge]
        jmp     .Lhl_gen
.Lhl_n15:
        lea     rdi, [rip+s_lke]
        jmp     .Lhl_gen
.Lhl_n17:
        lea     rdi, [rip+s_lkstat]
        jmp     .Lhl_gen
.Lhl_n16:
        lea     rdi, [rip+s_lkcrypt]
.Lhl_gen:
        call    lkl_gate
        test    rax, rax
        jz      .Lhl_done0
        mov     [rip+h_entry], rax
        EMITL   s_lk, s_commands
        mov     rdi, r12
        xor     esi, esi
        call    qword ptr [rip+h_entry]
        jmp     .Lhl_done0
.Lhl_exit:
        EMITL   s_lk, s_commands
        xor     edi, edi
        call    show_tail
        mov     eax, 1
        jmp     .Lhl_ret
.Lhl_lk:
        cmp     byte ptr [rip+mode_key], 0
        je      .Lhl_lk2
        EMITL   s_lk, s_lktags
        mov     byte ptr [rip+mode_key], 0
        jmp     .Lhl_tail0
.Lhl_lk2:
        EMITL   s_lk, s_commands
        jmp     .Lhl_tail0
.Lhl_lkc:
        lea     rdi, [rip+s_lkc]
        call    lkl_gate
        test    rax, rax
        jz      .Lhl_done0
        mov     [rip+h_entry], rax
        EMITL   s_lk, s_commands
        mov     rdi, r12
        xor     esi, esi
        call    qword ptr [rip+h_entry]
        jmp     .Lhl_tail0
.Lhl_lkl:
        lea     rdi, [rip+s_lkloader]
        call    lkl_gate
        test    rax, rax
        jz      .Lhl_done0
        mov     [rip+h_entry], rax
        EMITL   s_lk, s_commands
        mov     rdi, r12
        xor     esi, esi
        call    qword ptr [rip+h_entry]
        jmp     .Lhl_done0
.Lhl_clear:
        test    r13, r13
        jnz     .Lhl_plain
        EMITL   s_lk, s_commands
        call    do_clear
        jmp     .Lhl_done0
.Lhl_lkset:
        EMITL   s_lkset, s_taxonomy
        mov     rdi, r12
        call    cmd_lkset
        jmp     .Lhl_done0
.Lhl_lks:
        lea     rdi, [rip+s_lks]
        call    lkl_gate
        test    rax, rax
        jz      .Lhl_done0
        mov     [rip+h_entry], rax
        EMITL   s_lk, s_commands
        mov     rdi, r12
        lea     esi, [rbx-8]
        call    qword ptr [rip+h_entry]
        jmp     .Lhl_tail0
.Lhl_tax:
        test    r13, r13
        jnz     .Lhl_oneshot
        cmp     qword ptr [rip+cli_flag], 0
        je      .Lhl_sw
        ERR     m_noact, m_noact_len
        mov     qword ptr [rip+exit_code], 2
        jmp     .Lhl_done0
.Lhl_sw:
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
.Lhl_oneshot:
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
        call    autoclear
        jmp     .Lhl_tail0
.Lhl_cd:
        EMITB
        cmp     qword ptr [rip+line_trunc], 0
        jne     .Lhl_skiprun
        mov     rdi, r12
        call    do_cd
        jmp     .Lhl_tail0
.Lhl_mode:
        lea     rdi, [rip+mode_key]
        call    tax_lookup
        test    rax, rax
        jnz     .Lhl_mode2
        mov     byte ptr [rip+mode_key], 0
        jmp     .Lhl_plain
.Lhl_mode2:
        mov     [rip+h_ctx], rax
        xor     ebx, ebx
        cmp     qword ptr [rip+line_trunc], 0
        jne     .Lhl_mlog
        mov     rdi, r14
        call    probe_run
        mov     ebx, eax
.Lhl_mlog:
        lea     rdi, [rip+mode_key]
        mov     rsi, [rip+h_ctx]
        mov     rdx, r14
        mov     rcx, r15
        call    emit_entry
        test    rax, rax
        jnz     .Lhl_fatal_reap
        call    probe_finish
        cmp     ebx, 2
        jne     .Lhl_achk
        mov     rdi, r14
        call    run_shell_line
        jmp     .Lhl_tail0
.Lhl_plain:
        cmp     qword ptr [rip+cli_flag], 0
        jne     .Lhl_cliplain
        cmp     qword ptr [rip+line_trunc], 0
        jne     .Lhl_trunclog
        mov     rdi, r14
        call    probe_run
        mov     ebx, eax
        mov     rdi, r14
        call    set_cmdctx
        lea     rdi, [rip+s_bash]
        lea     rsi, [rip+cmdctx]
        test    ebx, ebx
        jnz     .Lhl_pl_log
        lea     rdi, [rip+s_none]
        lea     rsi, [rip+s_empty]
.Lhl_pl_log:
        mov     rdx, r14
        mov     rcx, r15
        call    emit_entry
        test    rax, rax
        jnz     .Lhl_fatal_reap
        call    probe_finish
        cmp     ebx, 2
        jne     .Lhl_achk
        mov     rdi, r14
        call    run_shell_line
        jmp     .Lhl_tail0
.Lhl_achk:
        test    ebx, ebx
        jnz     .Lhl_tail0
        call    autoclear
        jmp     .Lhl_tail0
.Lhl_trunclog:
        EMITB
.Lhl_skiprun:
        ERR     m_trunc, m_trunc_len
        jmp     .Lhl_tail0
.Lhl_cliplain:
        EMITB
        call    run_cli
        mov     rax, [rip+last_status]
        mov     [rip+exit_code], rax
.Lhl_tail0:
        xor     edi, edi
        call    show_tail
.Lhl_done0:
        xor     eax, eax
        jmp     .Lhl_ret
.Lhl_fatal_reap:
        call    probe_finish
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

set_cmdctx:
        mov     rcx, [rip+h_toklen]
        lea     rdx, [rdi+rcx]
        mov     rsi, rdi
        mov     r8, rdi
.Lcx_f:
        cmp     r8, rdx
        jae     .Lcx_c
        cmp     byte ptr [r8], '/'
        jne     .Lcx_n
        lea     rsi, [r8+1]
.Lcx_n:
        inc     r8
        jmp     .Lcx_f
.Lcx_c:
        cmp     rsi, rdx
        jb      .Lcx_have
        mov     rsi, rdi
.Lcx_have:
        lea     rdi, [rip+cmdctx]
        xor     ecx, ecx
.Lcx_l:
        cmp     rsi, rdx
        jae     .Lcx_d
        cmp     ecx, 63
        jae     .Lcx_d
        mov     al, [rsi]
        mov     [rdi+rcx], al
        inc     rsi
        inc     ecx
        jmp     .Lcx_l
.Lcx_d:
        mov     byte ptr [rdi+rcx], 0
        ret

do_clear:
        cmp     qword ptr [rip+out_tty], 0
        je      .Ldc_ret
        call    out_flush
        mov     edx, s_clr_len
        cmp     qword ptr [rip+cfg_clrscroll], 0
        jne     .Ldc_w
        sub     edx, 4
.Ldc_w:
        mov     edi, 1
        lea     rsi, [rip+s_clr]
        call    write_all
        cmp     qword ptr [rip+cfg_keepban], 0
        je      .Ldc_ret
        call    print_banner
.Ldc_ret:
        ret

autoclear:
        cmp     qword ptr [rip+cli_flag], 0
        jne     .Lac_ret
        cmp     qword ptr [rip+cfg_autoclear], 0
        je      .Lac_ret
        jmp     do_clear
.Lac_ret:
        ret

ban_out:
        cmp     qword ptr [rip+color_on], 0
        je      out_bytes
        jmp     out_colored

print_banner:
        push    rbx
        mov     rdi, [rip+banner_ptr]
        test    rdi, rdi
        jz      .Lbn_on
        call    parse_bool
        test    eax, eax
        jz      .Lbn_ret                    # LK_BANNER=false
.Lbn_on:
        lea     rdi, [rip+tsbuf]
        call    fmt_time
        lea     rbx, [rip+banner_tab]
.Lbn_lp:
        mov     esi, [rbx]
        test    esi, esi
        jz      .Lbn_done
        mov     edx, [rbx+4]
        cmp     edx, -1
        jne     .Lbn_len
        mov     rdi, rsi
        call    strlen
        mov     rdx, rax
        mov     esi, [rbx]
.Lbn_len:
        movsxd  rdx, edx
        mov     ecx, [rbx+8]
        call    ban_out
        add     rbx, 12
        jmp     .Lbn_lp
.Lbn_done:
        call    out_flush
.Lbn_ret:
        pop     rbx
        ret

# ---------------------------------------------------------------------
# Terminal probing, prompt, usage and process entry
# ---------------------------------------------------------------------
detect_tty:
        mov     eax, SYS_ioctl
        mov     edi, 1
        mov     esi, 0x5401                 # TCGETS
        lea     rdx, [rip+termios]
        syscall
        xor     ecx, ecx
        test    rax, rax
        sete    cl
        mov     [rip+out_tty], rcx
        mov     eax, SYS_ioctl
        xor     edi, edi
        mov     esi, 0x5401
        lea     rdx, [rip+termios]
        syscall
        xor     ecx, ecx
        test    rax, rax
        sete    cl
        mov     [rip+is_tty], rcx
        # colour only on a tty and when NO_COLOR is unset/empty
        mov     qword ptr [rip+color_on], 0
        cmp     qword ptr [rip+out_tty], 0
        je      .Ldt_ret
        lea     rdi, [rip+s_nocolor_eq]
        mov     rsi, [rip+envp_ptr]
        call    getenv
        test    rax, rax
        jz      .Ldt_on
        cmp     byte ptr [rax], 0
        jne     .Ldt_ret
.Ldt_on:
        mov     qword ptr [rip+color_on], 1
.Ldt_ret:
        ret

# The prompt shows the time it was drawn: lk YYYYMMDDhhmmss >   /   lk [[key]] YYYYMMDDhhmmss >
# (the stamp is taken once per prompt by prompt_stamp, so repaints while typing do not change it)
prompt_stamp:
        lea     rdi, [rip+pstamp]
        call    fmt_time
        mov     byte ptr [rip+pstamp+14], 0
        ret

# a dim rule between the history above and the line being typed
print_sep:
        cmp     qword ptr [rip+out_tty], 0
        je      .Lps_ret
        cmp     qword ptr [rip+color_on], 0
        je      .Lps_pl
        lea     rdi, [rip+s_dim]
        call    out_cstr
.Lps_pl:
        push    rbx
        call    le_getw                     # the rule never wraps on a narrow terminal
        mov     rbx, [rip+le_w]
        cmp     rbx, 43
        jbe     .Lpsep_n
        mov     ebx, 43
.Lpsep_n:
        mov     edi, '-'
        call    out_ch
        dec     ebx
        jnz     .Lpsep_n
        mov     edi, 10
        call    out_ch
        pop     rbx
        cmp     qword ptr [rip+color_on], 0
        je      .Lps_ret
        lea     rdi, [rip+s_reset]
        call    out_cstr
.Lps_ret:
        ret

print_prompt:
        cmp     qword ptr [rip+out_tty], 0
        je      .Lpp_ret
        cmp     byte ptr [rip+mode_key], 0
        jne     .Lpp_mode
        lea     rdi, [rip+s_prompt]
        call    out_cstr
        jmp     .Lpp_ts
.Lpp_mode:
        lea     rdi, [rip+s_pm1]
        call    out_cstr
        lea     rdi, [rip+mode_key]
        call    out_cstr
        lea     rdi, [rip+s_pm2]
        call    out_cstr
.Lpp_ts:
        lea     rdi, [rip+pstamp]
        call    out_cstr
        lea     rdi, [rip+s_pm3]
        call    out_cstr
        call    out_flush
.Lpp_ret:
        ret

print_usage:
        call    out_flush
        mov     edi, 1
        lea     rsi, [rip+m_usage]
        mov     edx, m_usage_len
        jmp     write_all

print_version:
        lea     rsi, [rip+s_verline]
        mov     edx, s_verline_len
        call    out_bytes
        call    lkl_print_enabled
        lea     rsi, [rip+s_verlogk]
        mov     edx, s_verlogk_len
        call    out_bytes
        mov     rax, [rip+sd_hash]          # SD rev1 integrity hash (H64 of the text column)
        lea     rdi, [rip+tsbuf]
        mov     ecx, 60
.Lpv_hx:
        mov     rdx, rax
        shr     rdx, cl
        and     edx, 15
        lea     r8, [rip+v4_hexd]
        mov     dl, [r8+rdx]
        mov     [rdi], dl
        inc     rdi
        sub     ecx, 4
        jns     .Lpv_hx
        mov     byte ptr [rdi], 10
        lea     rsi, [rip+tsbuf]
        mov     edx, 17
        call    out_bytes
        jmp     out_flush

# cli_join(): argv[1..] -> linebuf joined by spaces; rax = length (-1 if too long)
cli_join:
        mov     r8, [rip+argv_ptr]
        mov     r9d, 1
        lea     rdi, [rip+linebuf]
        lea     r10, [rip+linebuf+LINEMAX]
.Lcj_arg:
        cmp     r9, [rip+argc]
        jae     .Lcj_end
        cmp     r9d, 1
        je      .Lcj_nosp
        cmp     rdi, r10
        jae     .Lcj_long
        mov     byte ptr [rdi], ' '
        inc     rdi
.Lcj_nosp:
        mov     rsi, [r8+r9*8]
.Lcj_cp:
        mov     al, [rsi]
        test    al, al
        jz      .Lcj_next
        cmp     rdi, r10
        jae     .Lcj_long
        mov     [rdi], al
        inc     rdi
        inc     rsi
        jmp     .Lcj_cp
.Lcj_next:
        inc     r9
        jmp     .Lcj_arg
.Lcj_end:
        mov     byte ptr [rdi], 0
        lea     rax, [rip+linebuf]
        sub     rdi, rax
        mov     rax, rdi
        ret
.Lcj_long:
        mov     rax, -1
        ret

_start:
        mov     rcx, [rsp]
        mov     [rip+argc], rcx
        lea     rax, [rsp+8]
        mov     [rip+argv_ptr], rax
        lea     rax, [rsp+rcx*8+16]
        mov     [rip+envp_ptr], rax
        lea     rdi, [rip+s_home_eq]
        mov     rsi, rax
        call    getenv
        test    rax, rax
        jz      .Lst_nohome
        cmp     byte ptr [rax], 0
        je      .Lst_nohome
        mov     [rip+home_ptr], rax
        call    detect_tty
        call    build_conf_path
        call    init_config

        cmp     qword ptr [rip+argc], 1
        ja      .Lst_cli
        # ---- interactive session ----
        cmp     qword ptr [rip+out_tty], 0
        je      .Lst_loop
        call    print_banner
.Lst_loop:
        call    print_sep
.Lst_loop2:
        call    prompt_stamp
        call    print_prompt
        call    read_line
        test    rax, rax
        js      .Lst_eof
        mov     r12, rax                    # raw length
        lea     rdi, [rip+linebuf]
        call    skip_ws
        mov     rsi, rdi
        lea     rcx, [rip+linebuf]
        mov     rdx, r12
        sub     rdx, rdi
        add     rdx, rcx                    # len = raw_len - leading blanks
        # trim trailing blanks
.Lst_trim:
        test    rdx, rdx
        jz      .Lst_loop2                  # bare Enter: new prompt line, no extra rule
        movzx   eax, byte ptr [rsi+rdx-1]
        cmp     al, ' '
        je      .Lst_tr1
        cmp     al, 9
        jne     .Lst_run
.Lst_tr1:
        dec     rdx
        jmp     .Lst_trim
.Lst_run:
        mov     byte ptr [rsi+rdx], 0
        mov     rdi, rsi
        mov     rsi, rdx
        call    handle_line
        test    eax, eax
        jz      .Lst_loop
        jmp     .Lst_exit
.Lst_eof:
        cmp     qword ptr [rip+out_tty], 0
        je      .Lst_exit
        mov     edi, 10
        call    out_ch
        jmp     .Lst_exit

        # ---- one-shot CLI: lk <key> <text...> | lk <command...> ----
.Lst_cli:
        mov     r8, [rip+argv_ptr]
        mov     rdi, [r8+8]
        lea     rsi, [rip+s_opt_h]
        call    streq
        test    eax, eax
        jnz     .Lst_help
        mov     r8, [rip+argv_ptr]
        mov     rdi, [r8+8]
        lea     rsi, [rip+s_opt_help]
        call    streq
        test    eax, eax
        jnz     .Lst_help
        mov     r8, [rip+argv_ptr]
        mov     rdi, [r8+8]
        lea     rsi, [rip+s_opt_version]
        call    streq
        test    eax, eax
        jnz     .Lst_ver
        mov     qword ptr [rip+cli_flag], 1
        call    cli_join
        test    rax, rax
        js      .Lst_toolong
        mov     rsi, rax
        lea     rdi, [rip+linebuf]
        call    handle_line
        jmp     .Lst_exit
.Lst_toolong:
        ERR     m_trunc, m_trunc_len
        mov     qword ptr [rip+exit_code], 2
        jmp     .Lst_exit
.Lst_help:
        call    print_usage
        jmp     .Lst_exit
.Lst_ver:
        call    print_version
.Lst_exit:
        call    out_flush
        call    v4_finish                   # LOGK v4: set CLEAN + final counters
        cmp     qword ptr [rip+fd], 0
        jl      .Lst_bye
        mov     eax, SYS_close
        mov     rdi, [rip+fd]
        syscall
.Lst_bye:
        mov     rdi, [rip+exit_code]
        mov     eax, SYS_exit
        syscall
.Lst_nohome:
        DIE     m_nohome, m_nohome_len, 1

