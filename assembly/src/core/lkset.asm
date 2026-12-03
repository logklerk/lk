# ---------------------------------------------------------------------
# Config Atomic Editing (lkset & lkloader)
# ---------------------------------------------------------------------
is_sec_hdr:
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
.Lth_tail:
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

write_conf_atomic:
        push    rbx
        push    r12
        push    r13
        mov     r13, rdi
        cmp     r13, CONFMAX
        ja      .Lwc_big
        lea     rdi, [rip+confpath]
        call    strlen
        lea     rdi, [rip+confpath]
        mov     rsi, rax
        call    mkdir_p
        mov     eax, SYS_unlink
        lea     rdi, [rip+tmppath]
        syscall
        mov     eax, SYS_open
        lea     rdi, [rip+tmppath]
        mov     esi, O_WRONLY|O_CREAT|O_EXCL|O_CLOEXEC|O_NOFOLLOW
        mov     edx, 0600
        syscall
        test    rax, rax
        js      .Lwc_fail
        mov     r12, rax
        mov     rdi, r12
        lea     rsi, [rip+newbuf]
        mov     rdx, r13
        call    write_all
        mov     rbx, rax
        mov     eax, SYS_close
        mov     rdi, r12
        syscall
        test    rbx, rbx
        jnz     .Lwc_unl
        mov     eax, SYS_rename
        lea     rdi, [rip+tmppath]
        lea     rsi, [rip+confpath]
        syscall
        test    rax, rax
        js      .Lwc_unl
        xor     eax, eax
        jmp     .Lwc_out
.Lwc_unl:
        mov     eax, SYS_unlink
        lea     rdi, [rip+tmppath]
        syscall
.Lwc_fail:
        mov     eax, 2
        jmp     .Lwc_out
.Lwc_big:
        mov     eax, 1
.Lwc_out:
        pop     r13
        pop     r12
        pop     rbx
        ret

conf_put:
        push    rbx
        push    r12
        push    r13
        push    r14
        mov     [rip+ks_hdr], rdi
        mov     r12, rsi
        lea     rdi, [rip+rawbuf]
        lea     rsi, [rip+confpath]
        call    read_conf_raw
        test    rax, rax
        jg      .Lcp_have
        lea     rdi, [rip+rawbuf]
        lea     rsi, [rip+default_conf]
        lea     rdx, [rip+rawbuf+CONFMAX]
        call    bcopy_z
        mov     byte ptr [rax], 0
        lea     rcx, [rip+rawbuf]
        sub     rax, rcx
.Lcp_have:
        mov     [rip+ks_rawlen], rax
        lea     r13, [rip+rawbuf]
        add     r13, rax
        lea     rbx, [rip+rawbuf]
        xor     r14d, r14d
        mov     qword ptr [rip+ks_keyfound], 0
        mov     qword ptr [rip+ks_taxfound], 0
        mov     qword ptr [rip+ks_inspos], 0
.Lcp_sc:
        cmp     rbx, r13
        jae     .Lcp_sc_done
        mov     r8, rbx
        mov     rsi, rbx
.Lcp_se:
        cmp     rsi, r13
        jae     .Lcp_see
        cmp     byte ptr [rsi], 10
        je      .Lcp_see
        inc     rsi
        jmp     .Lcp_se
.Lcp_see:
        mov     r9, rsi
        lea     r10, [rsi+1]
        cmp     rsi, r13
        jb      .Lcp_sn
        mov     r10, rsi
.Lcp_sn:
        mov     rbx, r10
        mov     rsi, r8
.Lcp_ts:
        cmp     rsi, r9
        jae     .Lcp_sc
        mov     al, [rsi]
        cmp     al, ' '
        je      .Lcp_tsn
        cmp     al, 9
        je      .Lcp_tsn
        cmp     al, 13
        jne     .Lcp_have2
.Lcp_tsn:
        inc     rsi
        jmp     .Lcp_ts
.Lcp_have2:
        cmp     al, '['
        jne     .Lcp_body
        mov     rdi, rsi
        mov     rsi, r9
        mov     rdx, [rip+ks_hdr]
        call    is_sec_hdr
        xor     r14d, r14d
        test    eax, eax
        jz      .Lcp_sc
        mov     r14d, 1
        mov     qword ptr [rip+ks_taxfound], 1
        mov     [rip+ks_inspos], rbx
        jmp     .Lcp_sc
.Lcp_body:
        test    r14d, r14d
        jz      .Lcp_sc
        mov     [rip+ks_inspos], rbx
        cmp     qword ptr [rip+ks_keyfound], 0
        jne     .Lcp_sc
        cmp     al, '#'
        je      .Lcp_sc
        cmp     al, ';'
        je      .Lcp_sc
        mov     rdi, rsi
        mov     rsi, r9
        mov     rdx, r12
        call    line_key_match
        test    eax, eax
        jz      .Lcp_sc
        mov     [rip+ks_repls], r8
        mov     [rip+ks_reple], rbx
        mov     qword ptr [rip+ks_keyfound], 1
        jmp     .Lcp_sc
.Lcp_sc_done:
        lea     rdi, [rip+newbuf]
        cmp     qword ptr [rip+ks_keyfound], 0
        jne     .Lcp_caseA
        cmp     qword ptr [rip+ks_taxfound], 0
        jne     .Lcp_caseB
        lea     rsi, [rip+rawbuf]
        mov     rcx, [rip+ks_rawlen]
        call    bcopy_n
        test    rax, rax
        jz      .Lcp_big
        mov     rdi, rax
        cmp     qword ptr [rip+ks_rawlen], 0
        je      .Lcp_c2
        cmp     byte ptr [rdi-1], 10
        je      .Lcp_c2
        lea     rsi, [rip+s_nl]
        mov     ecx, 1
        call    bcopy_n
        test    rax, rax
        jz      .Lcp_big
        mov     rdi, rax
.Lcp_c2:
        mov     r13, rdi
        mov     rdi, [rip+ks_hdr]
        call    strlen
        mov     rcx, rax
        mov     rsi, [rip+ks_hdr]
        mov     rdi, r13
        call    bcopy_n
        test    rax, rax
        jz      .Lcp_big
        mov     rdi, rax
        lea     rsi, [rip+s_nl]
        mov     ecx, 1
        call    bcopy_n
        test    rax, rax
        jz      .Lcp_big
        mov     rdi, rax
        lea     rsi, [rip+entrybuf]
        mov     rcx, [rip+ks_elen]
        call    bcopy_n
        test    rax, rax
        jz      .Lcp_big
        mov     rdi, rax
        jmp     .Lcp_write
.Lcp_caseA:
        lea     rsi, [rip+rawbuf]
        mov     rcx, [rip+ks_repls]
        sub     rcx, rsi
        call    bcopy_n
        test    rax, rax
        jz      .Lcp_big
        mov     rdi, rax
        lea     rsi, [rip+entrybuf]
        mov     rcx, [rip+ks_elen]
        call    bcopy_n
        test    rax, rax
        jz      .Lcp_big
        mov     rdi, rax
        mov     rsi, [rip+ks_reple]
        lea     rcx, [rip+rawbuf]
        add     rcx, [rip+ks_rawlen]
        sub     rcx, rsi
        call    bcopy_n
        test    rax, rax
        jz      .Lcp_big
        mov     rdi, rax
        jmp     .Lcp_write
.Lcp_caseB:
        lea     rsi, [rip+rawbuf]
        mov     rcx, [rip+ks_inspos]
        sub     rcx, rsi
        call    bcopy_n
        test    rax, rax
        jz      .Lcp_big
        mov     rdi, rax
        mov     rax, [rip+ks_inspos]
        cmp     byte ptr [rax-1], 10
        je      .Lcp_b2
        lea     rsi, [rip+s_nl]
        mov     ecx, 1
        call    bcopy_n
        test    rax, rax
        jz      .Lcp_big
        mov     rdi, rax
.Lcp_b2:
        lea     rsi, [rip+entrybuf]
        mov     rcx, [rip+ks_elen]
        call    bcopy_n
        test    rax, rax
        jz      .Lcp_big
        mov     rdi, rax
        mov     rsi, [rip+ks_inspos]
        lea     rcx, [rip+rawbuf]
        add     rcx, [rip+ks_rawlen]
        sub     rcx, rsi
        call    bcopy_n
        test    rax, rax
        jz      .Lcp_big
        mov     rdi, rax
.Lcp_write:
        lea     rax, [rip+newbuf]
        sub     rdi, rax
        call    write_conf_atomic
        jmp     .Lcp_ret
.Lcp_big:
        mov     eax, 1
.Lcp_ret:
        pop     r14
        pop     r13
        pop     r12
        pop     rbx
        ret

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
        mov     r12, rbx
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
        sub     r13, r12
        jz      .Lls_usage
        cmp     r13, 32
        ja      .Lls_usage
        mov     byte ptr [rbx], 0
        inc     rbx
        mov     rdi, rbx
        call    skip_ws
        mov     rbx, rdi
        cmp     byte ptr [rbx], '"'
        jne     .Lls_v1
        inc     rbx
.Lls_v1:
        mov     r14, rbx
        mov     rdi, rbx
        call    strlen
        lea     r15, [rbx+rax]
.Lls_vt:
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
        mov     rsi, r14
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
        lea     rsi, [rip+s_reserved]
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
        lea     rdi, [rip+entrybuf]
        mov     rsi, r12
        lea     rdx, [rip+entrybuf+ENTRYMAX-8]
        call    bcopy_z
        mov     rdi, rax
        mov     word ptr [rdi], 0x223d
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
        lea     rdi, [rip+s_sec_taxonomy]
        mov     rsi, r12
        call    conf_put
        cmp     eax, 1
        je      .Lls_big
        test    eax, eax
        jnz     .Lls_wfail
        call    init_config
        lea     rdi, [rip+s_taxblock]
        call    out_cstr
        mov     r12, [rip+tax_lk_count]
        mov     rbx, r12
        sub     rbx, [rip+lkset_tail]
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



