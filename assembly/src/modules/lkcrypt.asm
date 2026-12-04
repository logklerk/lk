# =====================================================================
#  lkcrypt module  v0.1.0                              (src/modules/lkcrypt.asm)
#  .lkcrypt = ChaCha20-Poly1305 + Argon2id container for .logk files.
#    lkcrypt enc  <file.logk|dir>... [-o OUT] [-k KEYFILE | --pass-fd N] [-m KiB] [-t N] [-p N] [-f] [--rm]
#    lkcrypt dec  <file.lkcrypt|dir>... [-o OUT] [-k KEYFILE | --pass-fd N] [-f] [--rm]
#    lkcrypt stream [-k ..] [-m ..]       endless ciphertext on stdout: | dieharder -a -g 200
#    lkcrypt selftest
# =====================================================================
        LK_MODULE lkcrypt, "0.1.0", cmd_lkcrypt
        .include "core/kat.inc"
        .section .rodata
s_lkcrypt:      .asciz "lkcrypt"
lkcr_t_enc:     .asciz "enc"
lkcr_t_dec:     .asciz "dec"
lkcr_t_stream:  .asciz "stream"
lkcr_t_self:    .asciz "selftest"
lkcr_o:         .asciz "-o"
lkcr_k:         .asciz "-k"
lkcr_pfd:       .asciz "--pass-fd"
lkcr_m:         .asciz "-m"
lkcr_t:         .asciz "-t"
lkcr_p:         .asciz "-p"
lkcr_f:         .asciz "-f"
lkcr_rm:        .asciz "--rm"
lkcr_usage:     .ascii "[!] lkcrypt enc|dec <file|dir>... [-o OUT] [-k KEYFILE | --pass-fd N] [-m KiB] [-t N] [-p N] [-f] [--rm]\n"
                .ascii "[!] lkcrypt stream [-k KEYFILE] [-m KiB]   (ciphertext stream for: | dieharder -a -g 200)\n"
                .asciz "[!] lkcrypt selftest\n"
lkcr_ok_enc:    .asciz "[+] encrypted "
lkcr_ok_dec:    .asciz "[+] decrypted "
lkcr_arrow:     .asciz " -> "
lkcr_bytes:     .asciz " bytes)\n"
lkcr_open:      .asciz " ("
lkcr_exists:    .asciz "[!] exists (use -f to overwrite): "
lkcr_nopass:    .asciz "[!] lkcrypt: no passphrase (needs a terminal, -k FILE, --pass-fd N or LK_KEY); or the two entries differed\n"
lkcr_fail_seal: .asciz "[!] lkcrypt: encryption failed (out of memory?)\n"
lkcr_fail_wr:   .asciz "[!] lkcrypt: cannot write: "
lkcr_pass:      .asciz "[ok]   "
lkcr_failt:     .asciz "[FAIL] "
lkcr_nofiles:   .asciz "[!] lkcrypt: nothing to do (give a file or a directory)\n"
lkcr_st1:       .asciz "BLAKE2b-512(\"abc\")\n"
lkcr_st2:       .asciz "ChaCha20-Poly1305 RFC 8439 2.8.2 (seal + open + tamper)\n"
lkcr_st3:       .asciz "Argon2id m=64 t=2 p=1\n"
lkcr_st4:       .asciz ".lkcrypt container round trip (seal, open, wrong passphrase)\n"
lkcr_selfpw:    .ascii "selftest-passphrase"
lkcr_selfwrong: .ascii "selftest-passphrasf"
lkcr_selfdata:  .asciz "LOGK container round-trip payload 0123456789"
        .section .bss
        .balign 8
lkcr_sub:       .skip 8
lkcr_out:       .skip 8
lkcr_force:     .skip 8
lkcr_rmsrc:     .skip 8
lkcr_obuf:      .skip PATHMAX+64
lkcr_sbuf:      .skip 512
lkcr_tmp1:      .skip 256
        .text

# lkcr_say_pair(rdi=head, rsi=a, rdx=b, rcx=c)
lkcr_ack:
        push    rbx
        push    r12
        push    r13
        mov     rbx, rsi
        mov     r12, rdx
        mov     r13, rcx
        call    out_cstr
        mov     rdi, rbx
        call    out_cstr
        lea     rdi, [rip+lkcr_arrow]
        call    out_cstr
        mov     rdi, r12
        call    out_cstr
        lea     rdi, [rip+lkcr_open]
        call    out_cstr
        mov     rax, r13
        call    lkio_say_u
        lea     rdi, [rip+lkcr_bytes]
        call    out_cstr
        pop     r13
        pop     r12
        pop     rbx
        ret

cmd_lkcrypt:
        push    rbx
        push    rbp
        push    r12
        push    r13
        push    r14
        push    r15
        mov     r12, rdi
        mov     qword ptr [rip+lkio_np], 0
        mov     qword ptr [rip+lkio_pool_used], 0
        mov     qword ptr [rip+lkcr_sub], 0
        mov     qword ptr [rip+lkcr_out], 0
        mov     qword ptr [rip+lkcr_force], 0
        mov     qword ptr [rip+lkcr_rmsrc], 0
        mov     qword ptr [rip+cc_opt_m], 0
        mov     qword ptr [rip+cc_opt_t], 0
        mov     qword ptr [rip+cc_opt_p], 0
        mov     qword ptr [rip+pass_file], 0
        mov     qword ptr [rip+pass_fd], -1
        mov     qword ptr [rip+pass_isfile], 0
        mov     qword ptr [rip+cc_err], 0
.Lcl_tok:
        mov     rdi, r12
        call    lkio_next
        mov     r12, rdx
        test    rax, rax
        jz      .Lcl_run
        mov     rbx, rax
        cmp     qword ptr [rip+lkcr_sub], 0
        jne     .Lcl_opt
        lea     rsi, [rip+lkcr_t_enc]
        mov     rdi, rbx
        call    streq
        mov     ecx, 1
        test    eax, eax
        jnz     .Lcl_setsub
        lea     rsi, [rip+lkcr_t_dec]
        mov     rdi, rbx
        call    streq
        mov     ecx, 2
        test    eax, eax
        jnz     .Lcl_setsub
        lea     rsi, [rip+lkcr_t_stream]
        mov     rdi, rbx
        call    streq
        mov     ecx, 3
        test    eax, eax
        jnz     .Lcl_setsub
        lea     rsi, [rip+lkcr_t_self]
        mov     rdi, rbx
        call    streq
        mov     ecx, 4
        test    eax, eax
        jnz     .Lcl_setsub
        jmp     .Lcl_usage
.Lcl_setsub:
        mov     [rip+lkcr_sub], rcx
        jmp     .Lcl_tok
.Lcl_opt:
        cmp     byte ptr [rbx], '-'
        jne     .Lcl_pos
        cmp     byte ptr [rbx+1], 0
        je      .Lcl_pos
        lea     rsi, [rip+lkcr_f]
        mov     rdi, rbx
        call    streq
        test    eax, eax
        jz      .Lcl_o1
        mov     qword ptr [rip+lkcr_force], 1
        jmp     .Lcl_tok
.Lcl_o1:
        lea     rsi, [rip+lkcr_rm]
        mov     rdi, rbx
        call    streq
        test    eax, eax
        jz      .Lcl_o2
        mov     qword ptr [rip+lkcr_rmsrc], 1
        jmp     .Lcl_tok
.Lcl_o2:
        # options with one value
        mov     rdi, r12
        call    lkio_next
        mov     r12, rdx
        test    rax, rax
        jz      .Lcl_usage
        mov     rbp, rax
        lea     rsi, [rip+lkcr_o]
        mov     rdi, rbx
        call    streq
        test    eax, eax
        jz      .Lcl_o3
        mov     [rip+lkcr_out], rbp
        jmp     .Lcl_tok
.Lcl_o3:
        lea     rsi, [rip+lkcr_k]
        mov     rdi, rbx
        call    streq
        test    eax, eax
        jz      .Lcl_o4
        mov     [rip+pass_file], rbp
        jmp     .Lcl_tok
.Lcl_o4:
        lea     rsi, [rip+lkcr_pfd]
        mov     rdi, rbx
        call    streq
        test    eax, eax
        jz      .Lcl_o5
        mov     rdi, rbp
        call    parse_int
        mov     [rip+pass_fd], rax
        jmp     .Lcl_tok
.Lcl_o5:
        lea     rsi, [rip+lkcr_m]
        mov     rdi, rbx
        call    streq
        test    eax, eax
        jz      .Lcl_o6
        mov     rdi, rbp
        call    parse_int
        mov     [rip+cc_opt_m], rax
        jmp     .Lcl_tok
.Lcl_o6:
        lea     rsi, [rip+lkcr_t]
        mov     rdi, rbx
        call    streq
        test    eax, eax
        jz      .Lcl_o7
        mov     rdi, rbp
        call    parse_int
        mov     [rip+cc_opt_t], rax
        jmp     .Lcl_tok
.Lcl_o7:
        lea     rsi, [rip+lkcr_p]
        mov     rdi, rbx
        call    streq
        test    eax, eax
        jz      .Lcl_usage
        mov     rdi, rbp
        call    parse_int
        mov     [rip+cc_opt_p], rax
        jmp     .Lcl_tok
.Lcl_pos:
        mov     rdi, rbx
        call    lkio_is_dir
        test    eax, eax
        jz      .Lcl_addf
        mov     esi, EXT_LOGK
        cmp     qword ptr [rip+lkcr_sub], 2
        jne     .Lcl_scan
        mov     esi, EXT_LKCRYPT
.Lcl_scan:
        mov     rdi, rbx
        call    lkio_scan
        jmp     .Lcl_tok
.Lcl_addf:
        mov     rdi, rbx
        call    lkio_add_path
        jmp     .Lcl_tok
.Lcl_run:
        mov     rax, [rip+lkcr_sub]
        cmp     rax, 4
        je      .Lcl_selftest
        cmp     rax, 3
        je      .Lcl_stream
        test    rax, rax
        jz      .Lcl_usage
        cmp     qword ptr [rip+lkio_np], 0
        je      .Lcl_nofiles
        xor     r13d, r13d
.Lcl_loop:
        cmp     r13, [rip+lkio_np]
        jae     .Lcl_done
        lea     rax, [rip+lkio_paths]
        mov     rdi, [rax+r13*8]
        cmp     qword ptr [rip+lkcr_sub], 1
        jne     .Lcl_d
        call    lkcr_enc_one
        jmp     .Lcl_n
.Lcl_d:
        call    lkcr_dec_one
.Lcl_n:
        test    eax, eax
        js      .Lcl_done                   # fatal (no passphrase)
        inc     r13
        jmp     .Lcl_loop
.Lcl_nofiles:
        lea     rdi, [rip+lkcr_nofiles]
        call    out_cstr
        jmp     .Lcl_done
.Lcl_stream:
        xor     esi, esi
        call    lkcrypt_getpass
        test    eax, eax
        jnz     .Lcl_nopass
        call    out_flush
        call    lkcrypt_stream
        jmp     .Lcl_done
.Lcl_selftest:
        call    lkcr_selftest
        jmp     .Lcl_done
.Lcl_nopass:
        lea     rdi, [rip+lkcr_nopass]
        call    out_cstr
        jmp     .Lcl_done
.Lcl_usage:
        lea     rdi, [rip+lkcr_usage]
        call    out_cstr
.Lcl_done:
        call    lkcrypt_forget
        call    out_flush
        xor     eax, eax
        pop     r15
        pop     r14
        pop     r13
        pop     r12
        pop     rbp
        pop     rbx
        ret

# lkcr_target(rdi=src, rsi=old ext, rdx=new ext) -> rax = output path (cstr) in lkcr_obuf
lkcr_target:
        cmp     qword ptr [rip+lkcr_out], 0
        je      .Lct_d
        cmp     qword ptr [rip+lkio_np], 1
        jne     .Lct_d
        mov     rsi, [rip+lkcr_out]
        lea     rdi, [rip+lkcr_obuf]
        lea     rdx, [rip+lkcr_obuf+PATHMAX-8]
        call    bcz
        lea     rax, [rip+lkcr_obuf]
        ret
.Lct_d:
        mov     rcx, rdx
        mov     rdx, rsi
        mov     rsi, rdi
        lea     rdi, [rip+lkcr_obuf]
        call    lkio_swap_ext
        lea     rax, [rip+lkcr_obuf]
        ret

# lkcr_enc_one(rdi=path) -> eax 0 / 1 skipped / -1 fatal
lkcr_enc_one:
        push    rbx
        push    r12
        push    r13
        push    r14
        mov     rbx, rdi
        lea     rsi, [rip+s_x_logk]
        lea     rdx, [rip+s_x_lkcrypt]
        call    lkcr_target
        mov     r12, rax
        cmp     qword ptr [rip+lkcr_force], 0
        jne     .Lee_go
        mov     rdi, r12
        call    lkio_exists
        test    eax, eax
        jz      .Lee_go
        lea     rdi, [rip+lkcr_exists]
        call    out_cstr
        mov     rdi, r12
        call    out_cstr
        lea     rdi, [rip+lkio_m_nl]
        call    out_cstr
        mov     eax, 1
        jmp     .Lee_x
.Lee_go:
        xor     esi, esi
        inc     esi
        call    lkcrypt_getpass
        test    eax, eax
        jz      .Lee_pw
        lea     rdi, [rip+lkcr_nopass]
        call    out_cstr
        mov     eax, -1
        jmp     .Lee_x
.Lee_pw:
        mov     rdi, rbx
        call    map_file_priv
        test    rax, rax
        jnz     .Lee_m
        lea     rdi, [rip+lkio_m_cant]
        mov     rsi, rbx
        lea     rdx, [rip+lkio_m_nl]
        call    lkio_err3
        mov     eax, 1
        jmp     .Lee_x
.Lee_m:
        mov     r13, rax
        mov     r14, rdx
        mov     rdi, rax
        mov     rsi, rdx
        call    lkcrypt_seal
        push    rax
        push    rdx
        test    rax, rax
        jz      .Lee_sf
        mov     rdi, r12
        mov     rsi, rax
        call    wr_atomic
        mov     r8d, eax
        pop     rdx
        pop     rax
        push    r8
        push    rdx
        mov     rdi, rax
        mov     rsi, [rip+cc_maplen]
        mov     eax, SYS_munmap
        syscall
        pop     rdx
        pop     r8
        mov     rdi, r13
        mov     rsi, r14
        push    rdx
        push    r8
        call    unmap_file
        pop     r8
        pop     rdx
        test    r8d, r8d
        jnz     .Lee_wf
        cmp     qword ptr [rip+lkcr_rmsrc], 0
        je      .Lee_msg
        mov     eax, SYS_unlink
        mov     rdi, rbx
        syscall
.Lee_msg:
        lea     rdi, [rip+lkcr_ok_enc]
        mov     rsi, rbx
        mov     rcx, rdx
        mov     rdx, r12
        call    lkcr_ack
        xor     eax, eax
        jmp     .Lee_x
.Lee_sf:
        pop     rdx
        pop     rax
        mov     rdi, r13
        mov     rsi, r14
        call    unmap_file
        lea     rdi, [rip+lkcr_fail_seal]
        call    out_cstr
        mov     eax, 1
        jmp     .Lee_x
.Lee_wf:
        lea     rdi, [rip+lkcr_fail_wr]
        mov     rsi, r12
        lea     rdx, [rip+lkio_m_nl]
        call    lkio_err3
        mov     eax, 1
.Lee_x:
        pop     r14
        pop     r13
        pop     r12
        pop     rbx
        ret

# lkcr_dec_one(rdi=path) -> eax 0 / 1 skipped / -1 fatal
lkcr_dec_one:
        push    rbx
        push    r12
        push    r13
        push    r14
        mov     rbx, rdi
        lea     rsi, [rip+s_x_lkcrypt]
        lea     rdx, [rip+s_x_logk]
        call    lkcr_target
        mov     r12, rax
        cmp     qword ptr [rip+lkcr_force], 0
        jne     .Lde_go
        mov     rdi, r12
        call    lkio_exists
        test    eax, eax
        jz      .Lde_go
        lea     rdi, [rip+lkcr_exists]
        call    out_cstr
        mov     rdi, r12
        call    out_cstr
        lea     rdi, [rip+lkio_m_nl]
        call    out_cstr
        mov     eax, 1
        jmp     .Lde_x
.Lde_go:
        xor     esi, esi
        call    lkcrypt_getpass
        test    eax, eax
        jz      .Lde_pw
        lea     rdi, [rip+lkcr_nopass]
        call    out_cstr
        mov     eax, -1
        jmp     .Lde_x
.Lde_pw:
        mov     rdi, rbx
        call    lk_map_any
        test    rax, rax
        jz      .Lde_skip
        mov     r13, rax
        mov     r14, rdx
        mov     rdi, r12
        mov     rsi, rax
        call    wr_atomic
        mov     r8d, eax
        mov     rdi, r13
        mov     rsi, r14
        push    r8
        call    unmap_file
        pop     r8
        test    r8d, r8d
        jnz     .Lde_wf
        cmp     qword ptr [rip+lkcr_rmsrc], 0
        je      .Lde_msg
        mov     eax, SYS_unlink
        mov     rdi, rbx
        syscall
.Lde_msg:
        lea     rdi, [rip+lkcr_ok_dec]
        mov     rsi, rbx
        mov     rdx, r12
        mov     rcx, r14
        call    lkcr_ack
        xor     eax, eax
        jmp     .Lde_x
.Lde_wf:
        lea     rdi, [rip+lkcr_fail_wr]
        mov     rsi, r12
        lea     rdx, [rip+lkio_m_nl]
        call    lkio_err3
.Lde_skip:
        mov     eax, 1
.Lde_x:
        pop     r14
        pop     r13
        pop     r12
        pop     rbx
        ret

# lkcr_check(rdi=title, eax=ok)
lkcr_check:
        push    rbx
        mov     rbx, rdi
        lea     rdi, [rip+lkcr_pass]
        test    eax, eax
        jnz     .Lck_o
        lea     rdi, [rip+lkcr_failt]
.Lck_o:
        call    out_cstr
        mov     rdi, rbx
        call    out_cstr
        pop     rbx
        ret

lkcr_selftest:
        push    rbx
        push    r12
        push    r13
        # 1. BLAKE2b
        lea     rdi, [rip+lkcr_sbuf]
        mov     esi, 64
        lea     rdx, [rip+kat_abc]
        mov     ecx, 3
        xor     r8d, r8d
        xor     r9d, r9d
        call    blake2b
        lea     rdi, [rip+lkcr_sbuf]
        lea     rsi, [rip+kat_b2]
        mov     ecx, 64
        call    cr_ct_eq
        lea     rdi, [rip+lkcr_st1]
        call    lkcr_check
        # 2. AEAD seal + open + tamper
        lea     rdi, [rip+lkcr_sbuf]
        lea     rsi, [rip+kat_pt]
        mov     ecx, KAT_PTLEN
        rep movsb
        lea     rdi, [rip+kat_key]
        lea     rsi, [rip+kat_nonce]
        lea     rdx, [rip+kat_aad]
        mov     ecx, KAT_AADLEN
        lea     r8, [rip+lkcr_sbuf]
        mov     r9d, KAT_PTLEN
        call    aead_seal
        lea     rdi, [rip+lkcr_sbuf]
        lea     rsi, [rip+kat_ct]
        mov     ecx, KAT_PTLEN
        call    cr_ct_eq
        mov     r12d, eax
        lea     rdi, [rip+aead_tag]
        lea     rsi, [rip+kat_ct+KAT_PTLEN]
        mov     ecx, 16
        call    cr_ct_eq
        and     r12d, eax
        lea     rdi, [rip+lkcr_tmp1]
        lea     rsi, [rip+aead_tag]
        mov     ecx, 16
        rep movsb
        lea     rdi, [rip+kat_key]
        lea     rsi, [rip+kat_nonce]
        lea     rdx, [rip+kat_aad]
        mov     ecx, KAT_AADLEN
        lea     r8, [rip+lkcr_sbuf]
        mov     r9d, KAT_PTLEN
        lea     r10, [rip+lkcr_tmp1]
        call    aead_open
        and     r12d, eax
        lea     rdi, [rip+lkcr_sbuf]
        lea     rsi, [rip+kat_pt]
        mov     ecx, KAT_PTLEN
        call    cr_ct_eq
        and     r12d, eax
        xor     byte ptr [rip+lkcr_tmp1], 1
        lea     rdi, [rip+kat_key]
        lea     rsi, [rip+kat_nonce]
        lea     rdx, [rip+kat_aad]
        mov     ecx, KAT_AADLEN
        lea     r8, [rip+lkcr_sbuf]
        mov     r9d, KAT_PTLEN
        lea     r10, [rip+lkcr_tmp1]
        call    aead_open
        test    eax, eax
        setz    al
        movzx   eax, al
        and     eax, r12d
        lea     rdi, [rip+lkcr_st2]
        call    lkcr_check
        # 3. Argon2id
        lea     rdi, [rip+lkcr_sbuf]
        lea     rsi, [rip+kat_pw]
        mov     edx, 8
        lea     rcx, [rip+kat_salt]
        mov     r8d, 16
        mov     dword ptr [rip+lkcr_tmp1], 64
        mov     dword ptr [rip+lkcr_tmp1+4], 2
        mov     dword ptr [rip+lkcr_tmp1+8], 1
        lea     r9, [rip+lkcr_tmp1]
        call    argon2id
        lea     rdi, [rip+lkcr_sbuf]
        lea     rsi, [rip+kat_a2]
        mov     ecx, 32
        call    cr_ct_eq
        lea     rdi, [rip+lkcr_st3]
        call    lkcr_check
        # 4. container round trip (tiny Argon2 parameters)
        call    lkcrypt_forget
        lea     rdi, [rip+pass_buf]
        lea     rsi, [rip+lkcr_selfpw]
        mov     ecx, 19
        rep movsb
        mov     qword ptr [rip+pass_len], 19
        mov     qword ptr [rip+pass_have], 1
        call    cc_prepkey
        mov     qword ptr [rip+cc_opt_m], 64
        mov     qword ptr [rip+cc_opt_t], 1
        mov     qword ptr [rip+cc_opt_p], 1
        lea     rdi, [rip+lkcr_selfdata]
        mov     esi, 46
        call    lkcrypt_seal
        test    rax, rax
        jz      .Lst_bad
        mov     r12, rax
        mov     r13, rdx
        # open in place on a private copy
        mov     rdi, r12
        mov     rsi, r13
        call    lkcrypt_open
        xor     ebx, ebx
        test    rax, rax
        jz      .Lst_w
        cmp     rdx, 46
        jne     .Lst_w
        mov     rdi, rax
        lea     rsi, [rip+lkcr_selfdata]
        mov     ecx, 46
        call    cr_ct_eq
        mov     ebx, eax
.Lst_w:
        # wrong passphrase must fail
        lea     rdi, [rip+lkcr_selfdata]
        mov     esi, 46
        call    lkcrypt_seal
        test    rax, rax
        jz      .Lst_bad
        mov     r12, rax
        mov     r13, rdx
        lea     rdi, [rip+pass_buf]
        lea     rsi, [rip+lkcr_selfwrong]
        mov     ecx, 19
        rep movsb
        call    cc_prepkey
        mov     rdi, r12
        mov     rsi, r13
        call    lkcrypt_open
        test    rax, rax
        setz    al
        movzx   eax, al
        and     eax, ebx
        jmp     .Lst_r
.Lst_bad:
        xor     eax, eax
.Lst_r:
        lea     rdi, [rip+lkcr_st4]
        call    lkcr_check
        call    lkcrypt_forget
        pop     r13
        pop     r12
        pop     rbx
        ret
        .section .rodata
kat_abc:        .ascii "abc"
kat_pw:         .ascii "password"
kat_salt:       .ascii "somesaltsomesalt"
        .text
