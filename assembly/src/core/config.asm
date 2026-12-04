# ---------------------------------------------------------------------
# Config Loading, Parsing & Extension Normalization
# ---------------------------------------------------------------------
parse_config:
        lea     rdi, [rip+confbuf]
        xor     esi, esi
        call    parse_buf
        mov     rax, [rip+tax_count]
        mov     [rip+tax_lk_count], rax
        lea     rdi, [rip+taxbuf]
        mov     esi, 2
        call    parse_buf
        ret

parse_buf:
        push    rbx
        push    r12
        push    r13
        push    r14
        mov     rbx, rdi
        mov     r12d, esi
.Lpc_line:
        cmp     byte ptr [rbx], 0
        je      .Lpc_done
        mov     r13, rbx
.Lpc_fe:
        mov     al, [r13]
        test    al, al
        jz      .Lpc_fe_done
        cmp     al, 10
        je      .Lpc_fe_done
        inc     r13
        jmp     .Lpc_fe
.Lpc_fe_done:
        mov     r14, r13
        cmp     byte ptr [r13], 0
        je      .Lpc_noadv
        mov     byte ptr [r13], 0
        inc     r14
.Lpc_noadv:
.Lpc_trim_r:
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
.Lpc_trim_l:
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
.Lpc_feq:
        mov     al, [rsi]
        test    al, al
        jz      .Lpc_next
        cmp     al, '='
        je      .Lpc_haveeq
        inc     rsi
        jmp     .Lpc_feq
.Lpc_haveeq:
        mov     rdi, rsi
        mov     byte ptr [rsi], 0
        inc     rsi
.Lpc_kt:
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
.Lpc_vl:
        mov     al, [rsi]
        cmp     al, ' '
        je      .Lpc_vlz
        cmp     al, 9
        jne     .Lpc_vq
.Lpc_vlz:
        inc     rsi
        jmp     .Lpc_vl
.Lpc_vq:
        cmp     byte ptr [rsi], '"'
        jne     .Lpc_vdone
        inc     rsi
        cmp     r13, rsi
        jbe     .Lpc_vdone
        cmp     byte ptr [r13-1], '"'
        jne     .Lpc_vdone
        mov     byte ptr [r13-1], 0
.Lpc_vdone:
        cmp     byte ptr [rbx], 0
        je      .Lpc_next
        cmp     r12, 1
        je      .Lpc_setting
        cmp     r12, 2
        je      .Lpc_tax
        cmp     r12, 3
        je      .Lpc_lkl
        jmp     .Lpc_next
.Lpc_lkl:
        mov     rax, [rip+lkl_count]
        cmp     rax, LKL_MAX
        jae     .Lpc_next
        lea     r8, [rip+lkl_keys]
        mov     [r8+rax*8], rbx
        lea     r8, [rip+lkl_vals]
        mov     [r8+rax*8], rsi
        inc     rax
        mov     [rip+lkl_count], rax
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
        mov     r9, rsi
        lea     r10, [rip+setting_tab]
.Lpc_sl:
        mov     rsi, [r10]
        test    rsi, rsi
        jz      .Lpc_next
        mov     rdi, rbx
        call    streq
        test    eax, eax
        jnz     .Lpc_sset
        add     r10, 24
        jmp     .Lpc_sl
.Lpc_sset:
        mov     rdx, [r10+16]
        mov     rax, [r10+8]
        test    rax, rax
        jnz     .Lpc_snz
        mov     [rdx], r9
        jmp     .Lpc_next
.Lpc_snz:
        cmp     rax, 2
        jne     .Lpc_sint
        mov     r10, rdx
        mov     rdi, r9
        call    parse_bool
        test    eax, eax
        js      .Lpc_next
        mov     [r10], rax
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
        mov     rdi, rbx
        lea     rsi, [rip+s_sec_lkl]
        call    streq
        mov     r12d, 3
        test    eax, eax
        jnz     .Lpc_next
        xor     r12d, r12d
.Lpc_next:
        mov     rbx, r14
        jmp     .Lpc_line
.Lpc_done:
        pop     r14
        pop     r13
        pop     r12
        pop     rbx
        ret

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

normalize_ext:
        test    rdi, rdi
        jz      .Lne_bad
        cmp     byte ptr [rdi], '.'
        jne     .Lne_nodot
        inc     rdi
.Lne_nodot:
        mov     rsi, rdi
        call    strlen
        test    rax, rax
        jz      .Lne_bad
        cmp     rax, 15
        ja      .Lne_bad
        xor     ecx, ecx
.Lne_chk:
        mov     dl, [rsi+rcx]
        test    dl, dl
        jz      .Lne_copy
        cmp     dl, '/'
        je      .Lne_bad
        cmp     dl, ' '
        je      .Lne_bad
        cmp     dl, 9
        je      .Lne_bad
        cmp     dl, '.'
        je      .Lne_bad
        inc     ecx
        jmp     .Lne_chk
.Lne_copy:
        lea     rdi, [rip+ext_buf]
        mov     byte ptr [rdi], '.'
        inc     rdi
        mov     rcx, rax
        inc     rcx
        rep movsb
        lea     rax, [rip+ext_buf]
        mov     [rip+ext_ptr], rax
        mov     eax, 1
        ret
.Lne_bad:
        xor     eax, eax
        ret

validate_settings:
        mov     rdi, [rip+name_fmt_ptr]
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
        mov     rdi, [rip+raw_ext_ptr]
        call    normalize_ext
        test    eax, eax
        jnz     .Lv_chk_csv
        mov     rdi, [rip+fmt_ext_ptr]
        call    normalize_ext
        test    eax, eax
        jnz     .Lv_chk_csv
        lea     rax, [rip+s_def_ext]
        mov     [rip+ext_ptr], rax
.Lv_chk_csv:
        # only .logk | .csv | .md are valid log formats; anything else -> .logk
        mov     rdi, [rip+ext_ptr]
        lea     rsi, [rip+s_def_ext]
        call    streq
        test    eax, eax
        jnz     .Lv_m0
        mov     rdi, [rip+ext_ptr]
        lea     rsi, [rip+s_csv_ext]
        call    streq
        test    eax, eax
        jnz     .Lv_m1
        mov     rdi, [rip+ext_ptr]
        lea     rsi, [rip+s_md_ext]
        call    streq
        test    eax, eax
        jnz     .Lv_m2
        lea     rax, [rip+s_def_ext]
        mov     [rip+ext_ptr], rax
.Lv_m0:
        xor     eax, eax
        jmp     .Lv_mset
.Lv_m1:
        mov     eax, 1
        jmp     .Lv_mset
.Lv_m2:
        mov     eax, 2
.Lv_mset:
        test    rax, rax
        jnz     .Lv_mset2
        cmp     qword ptr [rip+cfg_logkver], 4     # LK_LOGK_VERSION="4" selects LOGK v4
        jne     .Lv_mset2
        mov     eax, 3
.Lv_mset2:
        mov     [rip+wr_mode], rax

        mov     rax, [rip+tail_lines]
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
        mov     rax, [rip+lks_cfg_limit]
        test    rax, rax
        jns     .Lv_l1
        mov     eax, 100
.Lv_l1:
        cmp     rax, 100000
        jbe     .Lv_l2
        mov     eax, 100000
.Lv_l2:
        mov     [rip+lks_cfg_limit], rax
        xor     r9d, r9d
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
        call    lookup_color
.Lv_cs:
        lea     rcx, [rip+color_sgr]
        mov     [rcx+r9*8], rax
        inc     r9
        jmp     .Lv_c
.Lv_done:
        jmp     validate_style

read_conf_raw:
        push    rbx
        push    r12
        push    r13
        mov     r13, rdi
        mov     rdi, rsi
        mov     eax, SYS_open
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
        jz      .Lrc_close
        mov     rsi, r13
        add     rsi, r12
        xor     eax, eax
        mov     rdi, rbx
        syscall
        cmp     rax, EINTR_NEG
        je      .Lrc_rd
        test    rax, rax
        jle     .Lrc_close
        add     r12, rax
        cmp     rax, rdx
        jae     .Lrc_rd
        jmp     .Lrc_close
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

load_config:
        lea     rdi, [rip+confbuf]
        lea     rsi, [rip+confpath]
        call    read_conf_raw
        test    rax, rax
        jg      .Lld_out
        lea     rdi, [rip+confbuf]
        lea     rsi, [rip+default_conf]
        lea     rdx, [rip+confbuf+CONFMAX]
        call    bcopy_z
        mov     byte ptr [rax], 0
.Lld_out:
        lea     rdi, [rip+taxbuf]
        lea     rsi, [rip+taxpath]
        call    read_conf_raw
        test    rax, rax
        jg      .Lld_ret
        mov     byte ptr [rip+taxbuf], 0
.Lld_ret:
        ret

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
        lea     rdi, [rip+taxpath]
        mov     rsi, [rip+home_ptr]
        lea     rdx, [rip+taxpath+PATHMAX-16]
        call    bcopy_z
        test    rax, rax
        jz      .Lbc_err
        mov     rdi, rax
        lea     rsi, [rip+s_tax_suffix]
        lea     rdx, [rip+taxpath+PATHMAX-16]
        call    bcopy_z
        test    rax, rax
        jz      .Lbc_err
        mov     byte ptr [rax], 0
        ret
.Lbc_err:
        DIE     m_dirlong, m_dirlong_len, 1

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
        mov     r12, rbx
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
        mov     rbx, r12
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
        je      .Lbd_err
        cmp     byte ptr [rcx], '/'
        jne     .Lbd_rel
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

mkdir_p:
        mov     r10, rdi
        mov     r9, rsi
        mov     r8d, 1
.Lmk_l:
        cmp     r8, r9
        jae     .Lmk_d
        cmp     byte ptr [r10+r8], '/'
        jne     .Lmk_n
        mov     byte ptr [r10+r8], 0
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

init_settings:
        mov     qword ptr [rip+lkl_count], 0
        mov     qword ptr [rip+lkl_xloaded], 0
        mov     qword ptr [rip+lkl_eused], 0
        mov     qword ptr [rip+cfg_autoclear], 0
        mov     qword ptr [rip+cfg_keepban], 0
        mov     qword ptr [rip+cfg_clrscroll], 1
        mov     qword ptr [rip+cfg_dimhist], 0
        mov     qword ptr [rip+cfg_lknum], 1
        mov     qword ptr [rip+cfg_style_ptr], 0
        mov     qword ptr [rip+cfg_merge_ptr], 0
        mov     qword ptr [rip+tax_count], 0
        mov     qword ptr [rip+tax_lk_count], 0
        mov     qword ptr [rip+banner_ptr], 0
        mov     qword ptr [rip+lks_cfg_limit], 100
        mov     qword ptr [rip+dir_ptr], 0
        mov     qword ptr [rip+name_fmt_ptr], 0
        mov     qword ptr [rip+raw_ext_ptr], 0
        mov     qword ptr [rip+fmt_ext_ptr], 0
        mov     qword ptr [rip+ext_ptr], 0
        mov     qword ptr [rip+wr_mode], 0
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
        ret

init_config:
        call    init_settings
        call    build_dir
        lea     rdi, [rip+pathbuf]
        mov     rsi, [rip+dir_len]
        call    mkdir_p
        ret


