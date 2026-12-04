# =====================================================================
#  .lkcrypt container (lk-asm 0.3.0), "LKCRYPT\x06"
#  Same outer framing/security design as lkcrypt-v5-2.rs, payload = the raw
#  .logk file bytes (the .logk is already compact, so no LZMA stage):
#    [0..16]  salt (getrandom)   [16..28] nonce (getrandom)
#    [28..48] masked meta = ("LKCRYPT\x06" || m_kib || t || p, LE) XOR
#             BLAKE2b_keyed(secret, "lkcrypt-v6-hdrmask" || salt || nonce, 20)
#    [48..-16] ChaCha20 ciphertext of  plain || jitter(16..143 random) || jitter_len
#    [-16..]  Poly1305 tag, AAD = the 48 header bytes
#  master = Argon2id(secret, salt, m,t,p)          (secrets > 64 B: key = BLAKE2b-256)
#  key    = BLAKE2b_keyed(master, "lkcrypt-v6-chacha20" || nonce, 32)
# =====================================================================
        .equ CC_HDR,      48
        .equ CC_PASSMAX,  1024
        .section .rodata
cc_magic:       .ascii "LKCRYPT\x06"
cc_t_mask:      .ascii "lkcrypt-v6-hdrmask"
cc_t_key:       .ascii "lkcrypt-v6-chacha20"
cc_t_strm:      .ascii "lkcrypt-v6-stream-frame"
cc_s_tty:       .asciz "/dev/tty"
cc_s_prompt:    .asciz "lkcrypt passphrase: "
cc_s_confirm:   .asciz "lkcrypt confirm passphrase: "
cc_s_lkkey:     .asciz "LK_KEY="
cc_s_tmp:       .asciz ".tmp"
        .section .data
        .balign 8
pass_fd:        .quad -1
        .section .bss
        .balign 64
pass_buf:       .skip CC_PASSMAX+64
pass_buf2:      .skip CC_PASSMAX+64
cc_hk:          .skip 64
cc_in:          .skip 256
cc_hdr:         .skip 64
cc_master:      .skip 64
cc_key:         .skip 64
cc_mask:        .skip 64
cc_tio:         .skip 64
        .balign 8
pass_len:       .skip 8
pass_have:      .skip 8
pass_isfile:    .skip 8
pass_file:      .skip 8                     # keyfile path (cstr) or 0
cc_keyptr:      .skip 8
cc_keylen:      .skip 8
cc_par:         .skip 16                    # u32 m, t, p
cc_opt_m:       .skip 8                     # 0 = default
cc_opt_t:       .skip 8
cc_opt_p:       .skip 8
cc_err:         .skip 8
        .text

# lkcrypt_forget(): wipe every secret held by the process
lkcrypt_forget:
        lea     rdi, [rip+pass_buf]
        mov     ecx, CC_PASSMAX+64
        call    cr_wipe
        lea     rdi, [rip+pass_buf2]
        mov     ecx, CC_PASSMAX+64
        call    cr_wipe
        lea     rdi, [rip+cc_hk]
        mov     ecx, 64
        call    cr_wipe
        lea     rdi, [rip+cc_master]
        mov     ecx, 64
        call    cr_wipe
        lea     rdi, [rip+cc_key]
        mov     ecx, 64
        call    cr_wipe
        mov     qword ptr [rip+pass_have], 0
        mov     qword ptr [rip+pass_len], 0
        ret

# cc_prepkey(): key used for the header mask (BLAKE2b limits keys to 64 bytes)
cc_prepkey:
        mov     rax, [rip+pass_len]
        cmp     rax, 64
        ja      .Lcpk_h
        lea     rcx, [rip+pass_buf]
        mov     [rip+cc_keyptr], rcx
        mov     [rip+cc_keylen], rax
        ret
.Lcpk_h:
        lea     rdi, [rip+cc_hk]
        mov     esi, 32
        lea     rdx, [rip+pass_buf]
        mov     rcx, rax
        xor     r8d, r8d
        xor     r9d, r9d
        call    blake2b
        lea     rcx, [rip+cc_hk]
        mov     [rip+cc_keyptr], rcx
        mov     qword ptr [rip+cc_keylen], 32
        ret

# cc_readfd(edi=fd, rsi=buf) -> rax = bytes read (<= CC_PASSMAX) / -1
cc_readfd:
        push    rbx
        push    r12
        mov     ebx, edi
        mov     r12, rsi
        xor     ecx, ecx
        push    rcx
.Lcrf_l:
        mov     rax, [rsp]
        cmp     rax, CC_PASSMAX
        jae     .Lcrf_d
        xor     eax, eax
        mov     edi, ebx
        mov     rsi, r12
        add     rsi, [rsp]
        mov     edx, CC_PASSMAX
        sub     rdx, [rsp]
        syscall
        cmp     rax, EINTR_NEG
        je      .Lcrf_l
        test     rax, rax
        js      .Lcrf_e
        jz      .Lcrf_d
        add     [rsp], rax
        jmp     .Lcrf_l
.Lcrf_e:
        mov     qword ptr [rsp], -1
.Lcrf_d:
        pop     rax
        pop     r12
        pop     rbx
        ret

# cc_strip(rdi=buf, rax=len) -> rax: drop trailing CR/LF
cc_strip:
.Lcs_l:
        test    rax, rax
        jz      .Lcs_d
        movzx   ecx, byte ptr [rdi+rax-1]
        cmp     cl, 10
        je      .Lcs_s
        cmp     cl, 13
        jne     .Lcs_d
.Lcs_s:
        dec     rax
        jmp     .Lcs_l
.Lcs_d:
        ret

# cc_tty_read(rdi=prompt, rsi=buf) -> rax = length / -1 (echo is switched off)
cc_tty_read:
        push    rbx
        push    r12
        push    r13
        push    r14
        mov     r12, rdi
        mov     r13, rsi
        mov     eax, SYS_open
        lea     rdi, [rip+cc_s_tty]
        mov     esi, 2|O_CLOEXEC            # O_RDWR
        xor     edx, edx
        syscall
        test    rax, rax
        js      .Lctr_err
        mov     ebx, eax
        mov     eax, SYS_ioctl
        mov     edi, ebx
        mov     esi, 0x5401                 # TCGETS
        lea     rdx, [rip+cc_tio]
        syscall
        test    rax, rax
        js      .Lctr_errc
        mov     r14d, [rip+cc_tio+12]       # saved c_lflag
        mov     eax, r14d
        and     eax, ~0x8                   # ECHO off (ECHONL stays: newline is echoed by us)
        mov     [rip+cc_tio+12], eax
        mov     eax, SYS_ioctl
        mov     edi, ebx
        mov     esi, 0x5404                 # TCSETSF
        lea     rdx, [rip+cc_tio]
        syscall
        test    rax, rax
        js      .Lctr_errc
        mov     rdi, r12
        call    strlen
        mov     edi, ebx
        mov     rsi, r12
        mov     rdx, rax
        call    write_all
        mov     edi, ebx
        mov     rsi, r13
        call    cc_readfd_line
        mov     r12, rax
        mov     [rip+cc_tio+12], r14d       # restore
        mov     eax, SYS_ioctl
        mov     edi, ebx
        mov     esi, 0x5402                 # TCSETS
        lea     rdx, [rip+cc_tio]
        syscall
        mov     byte ptr [rip+cc_tmpnl], 10
        mov     edi, ebx
        lea     rsi, [rip+cc_tmpnl]
        mov     edx, 1
        call    write_all
        mov     eax, SYS_close
        mov     edi, ebx
        syscall
        mov     rax, r12
        jmp     .Lctr_x
.Lctr_errc:
        mov     eax, SYS_close
        mov     edi, ebx
        syscall
.Lctr_err:
        mov     rax, -1
.Lctr_x:
        pop     r14
        pop     r13
        pop     r12
        pop     rbx
        ret
        .section .bss
cc_tmpnl:       .skip 8
        .text

# cc_readfd_line(edi=fd, rsi=buf) -> rax = bytes up to (not incl.) newline / -1
cc_readfd_line:
        push    rbx
        push    r12
        mov     ebx, edi
        mov     r12, rsi
        xor     ecx, ecx
        push    rcx
.Lcrl_l:
        cmp     qword ptr [rsp], CC_PASSMAX
        jae     .Lcrl_d
        xor     eax, eax
        mov     edi, ebx
        mov     rsi, r12
        add     rsi, [rsp]
        mov     edx, 1
        syscall
        cmp     rax, EINTR_NEG
        je      .Lcrl_l
        test    rax, rax
        jle     .Lcrl_d
        mov     rcx, [rsp]
        cmp     byte ptr [r12+rcx], 10
        je      .Lcrl_d
        inc     qword ptr [rsp]
        jmp     .Lcrl_l
.Lcrl_d:
        pop     rax
        pop     r12
        pop     rbx
        ret

# lkcrypt_getpass(esi=confirm) -> eax 0 ok / -1.  Sources: cached, keyfile, fd, LK_KEY, tty.
lkcrypt_getpass:
        push    rbx
        push    r12
        mov     r12d, esi
        cmp     qword ptr [rip+pass_have], 0
        jne     .Lgp_ok
        mov     rdi, [rip+pass_file]
        test    rdi, rdi
        jz      .Lgp_fd
        mov     eax, SYS_open
        mov     esi, O_RDONLY|O_CLOEXEC
        xor     edx, edx
        syscall
        test    rax, rax
        js      .Lgp_fail
        mov     ebx, eax
        mov     edi, ebx
        lea     rsi, [rip+pass_buf]
        call    cc_readfd
        mov     r12, rax
        mov     eax, SYS_close
        mov     edi, ebx
        syscall
        test    r12, r12
        jle     .Lgp_fail
        mov     [rip+pass_len], r12         # keyfile bytes are used as-is
        mov     qword ptr [rip+pass_isfile], 1
        jmp     .Lgp_set
.Lgp_fd:
        mov     rdi, [rip+pass_fd]
        cmp     rdi, 0
        jl      .Lgp_env
        lea     rsi, [rip+pass_buf]
        call    cc_readfd
        test    rax, rax
        jle     .Lgp_fail
        lea     rdi, [rip+pass_buf]
        call    cc_strip
        test    rax, rax
        jz      .Lgp_fail
        mov     [rip+pass_len], rax
        jmp     .Lgp_set
.Lgp_env:
        lea     rdi, [rip+cc_s_lkkey]
        mov     rsi, [rip+envp_ptr]
        call    getenv
        test    rax, rax
        jz      .Lgp_tty
        mov     rsi, rax
        lea     rdi, [rip+pass_buf]
        lea     rdx, [rip+pass_buf+CC_PASSMAX]
        call    bcz
        test    rax, rax
        jz      .Lgp_fail
        lea     rcx, [rip+pass_buf]
        sub     rax, rcx
        jz      .Lgp_tty
        mov     [rip+pass_len], rax
        jmp     .Lgp_set
.Lgp_tty:
        lea     rdi, [rip+cc_s_prompt]
        lea     rsi, [rip+pass_buf]
        call    cc_tty_read
        test    rax, rax
        jle     .Lgp_fail
        mov     [rip+pass_len], rax
        test    r12d, r12d
        jz      .Lgp_set
        lea     rdi, [rip+cc_s_confirm]
        lea     rsi, [rip+pass_buf2]
        call    cc_tty_read
        cmp     rax, [rip+pass_len]
        jne     .Lgp_mis
        lea     rdi, [rip+pass_buf]
        lea     rsi, [rip+pass_buf2]
        mov     ecx, eax
        call    cr_ct_eq
        test    eax, eax
        jz      .Lgp_mis
.Lgp_set:
        mov     qword ptr [rip+pass_have], 1
        call    cc_prepkey
        lea     rdi, [rip+pass_buf2]
        mov     ecx, CC_PASSMAX+64
        call    cr_wipe
.Lgp_ok:
        xor     eax, eax
        jmp     .Lgp_x
.Lgp_mis:
        lea     rdi, [rip+pass_buf]
        mov     ecx, CC_PASSMAX+64
        call    cr_wipe
        lea     rdi, [rip+pass_buf2]
        mov     ecx, CC_PASSMAX+64
        call    cr_wipe
        mov     qword ptr [rip+pass_len], 0
        mov     qword ptr [rip+cc_err], 4
.Lgp_fail:
        mov     eax, -1
.Lgp_x:
        pop     r12
        pop     rbx
        ret

# cc_mkmask(rdi=salt16, rsi=nonce12) -> cc_mask[0..20]
cc_mkmask:
        push    rbx
        push    r12
        mov     rbx, rdi
        mov     r12, rsi
        lea     rdi, [rip+cc_in]
        lea     rsi, [rip+cc_t_mask]
        mov     ecx, 18
        rep movsb
        mov     rsi, rbx
        mov     ecx, 16
        rep movsb
        mov     rsi, r12
        mov     ecx, 12
        rep movsb
        lea     rdi, [rip+cc_mask]
        mov     esi, 20
        lea     rdx, [rip+cc_in]
        mov     ecx, 46
        mov     r8, [rip+cc_keyptr]
        mov     r9, [rip+cc_keylen]
        call    blake2b
        pop     r12
        pop     rbx
        ret

# cc_derive(rdi=salt16, rsi=nonce12) -> cc_key (32 bytes); uses cc_par and the passphrase
cc_derive:
        push    rbx
        push    r12
        mov     rbx, rdi
        mov     r12, rsi
        lea     rdi, [rip+cc_master]
        lea     rsi, [rip+pass_buf]
        mov     rdx, [rip+pass_len]
        mov     rcx, rbx
        mov     r8d, 16
        lea     r9, [rip+cc_par]
        call    argon2id
        test    rax, rax
        jnz     .Lcd_x
        lea     rdi, [rip+cc_in]
        lea     rsi, [rip+cc_t_key]
        mov     ecx, 19
        rep movsb
        mov     rsi, r12
        mov     ecx, 12
        rep movsb
        lea     rdi, [rip+cc_key]
        mov     esi, 32
        lea     rdx, [rip+cc_in]
        mov     ecx, 31
        lea     r8, [rip+cc_master]
        mov     r9d, 32
        call    blake2b
        lea     rdi, [rip+cc_master]
        mov     ecx, 64
        call    cr_wipe
        xor     eax, eax
.Lcd_x:
        pop     r12
        pop     rbx
        ret

# cc_build_hdr(rdi=salt16, rsi=nonce12) -> cc_hdr[0..48]
cc_build_hdr:
        push    rbx
        push    r12
        mov     rbx, rdi
        mov     r12, rsi
        lea     rdi, [rip+cc_hdr]
        mov     rsi, rbx
        mov     ecx, 16
        rep movsb
        mov     rsi, r12
        mov     ecx, 12
        rep movsb
        lea     rsi, [rip+cc_magic]
        mov     ecx, 8
        rep movsb
        lea     rsi, [rip+cc_par]
        mov     ecx, 12
        rep movsb
        mov     rdi, rbx
        mov     rsi, r12
        call    cc_mkmask
        xor     eax, eax
        lea     r8, [rip+cc_mask]
        lea     r9, [rip+cc_hdr+28]
.Lcbh_x:
        movzx   ecx, byte ptr [r8+rax]
        xor     [r9+rax], cl
        inc     eax
        cmp     eax, 20
        jb      .Lcbh_x
        pop     r12
        pop     rbx
        ret

# cc_setpar(): fill cc_par from options / defaults
cc_setpar:
        mov     eax, 16384
        mov     ecx, 3
        cmp     qword ptr [rip+pass_isfile], 0
        je      .Lsp1
        mov     eax, 4096
        mov     ecx, 1
.Lsp1:
        cmp     qword ptr [rip+cc_opt_m], 0
        je      .Lsp2
        mov     rax, [rip+cc_opt_m]
.Lsp2:
        cmp     qword ptr [rip+cc_opt_t], 0
        je      .Lsp3
        mov     rcx, [rip+cc_opt_t]
.Lsp3:
        mov     edx, 1
        cmp     qword ptr [rip+cc_opt_p], 0
        je      .Lsp4
        mov     rdx, [rip+cc_opt_p]
.Lsp4:
        mov     [rip+cc_par], eax
        mov     [rip+cc_par+4], ecx
        mov     [rip+cc_par+8], edx
        ret

# lkcrypt_seal(rdi=plain, rsi=plen) -> rax = out buffer (anon mmap) / 0 ; rdx = total length
#  (caller writes it and unmaps with cc_free(rax, rdx)); passphrase must be loaded.
lkcrypt_seal:
        push    rbx
        push    rbp
        push    r12
        push    r13
        push    r14
        push    r15
        sub     rsp, 64                     # [rsp] salt16 [16] nonce12 [32] jitter byte
        mov     r12, rdi
        mov     r13, rsi
        call    cc_setpar
        mov     rdi, rsp
        mov     esi, 29
        call    cr_random
        test    rax, rax
        jnz     .Lls_fail
        # jitter length 16..143
        movzx   eax, byte ptr [rsp+28]
        and     eax, 0x7F
        add     eax, 16
        mov     r14, rax                    # jitter_len
        lea     rbx, [r13+r14+CC_HDR+1+16]  # total
        mov     r15, rbx
        add     r15, 4095
        and     r15, -4096                  # mapping size
        mov     eax, SYS_mmap
        xor     edi, edi
        mov     rsi, r15
        mov     edx, PROT_READ|PROT_WRITE
        mov     r10d, MAP_PRIVATE|MAP_ANONYMOUS
        mov     r8, -1
        xor     r9d, r9d
        syscall
        cmp     rax, -4095
        jae     .Lls_fail
        mov     rbp, rax                    # out buffer
        lea     rdi, [rbp+CC_HDR]
        mov     rsi, r12
        mov     rcx, r13
        rep movsb                           # plaintext
        mov     rbx, rdi                    # jitter start
        mov     rdi, rbx
        mov     rsi, r14
        call    cr_random
        test    rax, rax
        jnz     .Lls_failfree
        mov     [rbx+r14], r14b             # jitter_len byte
        mov     rdi, rsp
        lea     rsi, [rsp+16]
        call    cc_derive
        test    rax, rax
        jnz     .Lls_failfree
        mov     rdi, rsp
        lea     rsi, [rsp+16]
        call    cc_build_hdr
        lea     rdi, [rbp]
        lea     rsi, [rip+cc_hdr]
        mov     ecx, CC_HDR
        rep movsb
        lea     rdi, [rip+cc_key]
        lea     rsi, [rsp+16]               # nonce
        lea     rdx, [rip+cc_hdr]
        mov     ecx, CC_HDR
        lea     r8, [rbp+CC_HDR]
        lea     r9, [r13+r14+1]
        call    aead_seal
        lea     rdi, [rbp+CC_HDR]
        add     rdi, r13
        add     rdi, r14
        inc     rdi
        lea     rsi, [rip+aead_tag]
        mov     ecx, 16
        rep movsb
        lea     rdi, [rip+cc_key]
        mov     ecx, 64
        call    cr_wipe
        lea     rdx, [r13+r14+CC_HDR+1+16]
        mov     rax, rbp
        mov     [rip+cc_maplen], r15
        jmp     .Lls_x
.Lls_failfree:
        mov     eax, SYS_munmap
        mov     rdi, rbp
        mov     rsi, r15
        syscall
.Lls_fail:
        xor     eax, eax
        xor     edx, edx
.Lls_x:
        push    rax
        push    rdx
        mov     rdi, rsp
        add     rdi, 16
        mov     ecx, 64
        call    cr_wipe
        pop     rdx
        pop     rax
        add     rsp, 64
        pop     r15
        pop     r14
        pop     r13
        pop     r12
        pop     rbp
        pop     rbx
        ret
        .section .bss
cc_maplen:      .skip 8
        .text

# lkcrypt_open(rdi=buf (private writable map of the file), rsi=len) -> rax = plaintext ptr (== buf) / 0,
#   rdx = plaintext length.  The plaintext is moved to the start of the buffer.  cc_err: 1 short, 2 meta/params, 3 auth.
lkcrypt_open:
        push    rbx
        push    rbp
        push    r12
        push    r13
        push    r14
        mov     rbx, rdi
        mov     r12, rsi
        cmp     r12, CC_HDR+16+2
        jb      .Lco_short
        mov     rdi, rbx
        lea     rsi, [rbx+16]
        call    cc_mkmask
        xor     eax, eax
        lea     r8, [rip+cc_mask]
        lea     r9, [rip+cc_hdr]
.Lco_m:
        movzx   ecx, byte ptr [r8+rax]
        xor     cl, [rbx+28+rax]
        mov     [r9+rax], cl                # unmasked meta (scratch, reused as cc_hdr[0..20])
        inc     eax
        cmp     eax, 20
        jb      .Lco_m
        lea     rdi, [rip+cc_hdr]
        lea     rsi, [rip+cc_magic]
        mov     ecx, 8
        call    cr_ct_eq
        test    eax, eax
        jz      .Lco_meta
        mov     eax, [rip+cc_hdr+8]
        mov     [rip+cc_par], eax
        mov     eax, [rip+cc_hdr+12]
        mov     [rip+cc_par+4], eax
        mov     eax, [rip+cc_hdr+16]
        mov     [rip+cc_par+8], eax
        cmp     dword ptr [rip+cc_par], 8
        jb      .Lco_meta
        cmp     dword ptr [rip+cc_par], 2097152
        ja      .Lco_meta
        cmp     dword ptr [rip+cc_par+4], 100
        ja      .Lco_meta
        cmp     dword ptr [rip+cc_par+4], 1
        jb      .Lco_meta
        cmp     dword ptr [rip+cc_par+8], 64
        ja      .Lco_meta
        cmp     dword ptr [rip+cc_par+8], 1
        jb      .Lco_meta
        mov     rdi, rbx
        lea     rsi, [rbx+16]
        call    cc_derive
        test    rax, rax
        jnz     .Lco_meta
        lea     rdi, [rip+cc_key]
        lea     rsi, [rbx+16]
        mov     rdx, rbx
        mov     ecx, CC_HDR
        lea     r8, [rbx+CC_HDR]
        lea     r9, [r12-CC_HDR-16]
        lea     r10, [rbx+r12-16]
        call    aead_open
        push    rax
        lea     rdi, [rip+cc_key]
        mov     ecx, 64
        call    cr_wipe
        pop     rax
        test    eax, eax
        jz      .Lco_auth
        # unpad: body = rbx+48, n = len-64
        lea     r13, [r12-CC_HDR-16]        # body length
        movzx   eax, byte ptr [rbx+CC_HDR+r13-1]
        lea     rcx, [rax+1]
        cmp     r13, rcx
        jb      .Lco_meta
        sub     r13, rcx                    # plaintext length
        mov     rdi, rbx
        lea     rsi, [rbx+CC_HDR]
        mov     rcx, r13
        rep movsb
        # wipe the rest of the plaintext copy and release unused tail pages
        lea     rdi, [rbx+r13]
        mov     rcx, r12
        sub     rcx, r13
        call    cr_wipe
        lea     rdi, [r13+4095]
        and     rdi, -4096
        lea     rsi, [r12+4095]
        and     rsi, -4096
        cmp     rsi, rdi
        jbe     .Lco_ok
        sub     rsi, rdi
        add     rdi, rbx
        mov     eax, SYS_munmap
        syscall
.Lco_ok:
        mov     rax, rbx
        mov     rdx, r13
        jmp     .Lco_x
.Lco_short:
        mov     qword ptr [rip+cc_err], 1
        jmp     .Lco_fail
.Lco_meta:
        mov     qword ptr [rip+cc_err], 2
        jmp     .Lco_fail
.Lco_auth:
        mov     qword ptr [rip+cc_err], 3
.Lco_fail:
        xor     eax, eax
        xor     edx, edx
.Lco_x:
        pop     r14
        pop     r13
        pop     r12
        pop     rbp
        pop     rbx
        ret

# lkcrypt_stream(): endless frames of ciphertext on fd 1 (for dieharder / ent / chi-square).
# Worst-case plaintext: one identical 64-byte CSV row repeated 64 times.
lkcrypt_stream:
        push    rbx
        push    rbp
        push    r12
        push    r13
        push    r14
        push    r15
        sub     rsp, 128                    # [0] salt [16] nonce [32] ctr [40] j
        call    cc_setpar
        mov     rdi, rsp
        mov     esi, 16
        call    cr_random
        lea     rdi, [rip+cc_master]
        lea     rsi, [rip+pass_buf]
        mov     rdx, [rip+pass_len]
        mov     rcx, rsp
        mov     r8d, 16
        lea     r9, [rip+cc_par]
        call    argon2id
        test    rax, rax
        jnz     .Lcst_x
        mov     qword ptr [rsp+32], 0
        # fixed plaintext: the 64-byte row repeated 64 times
        lea     rdi, [rip+st_plain]
        mov     r12d, 64
.Lcst_fill:
        lea     rsi, [rip+st_row]
        mov     ecx, 8
        rep movsq
        dec     r12d
        jnz     .Lcst_fill
.Lcst_loop:
        mov     rdi, rsp
        mov     esi, 29
        call    cr_random
        test    rax, rax
        jnz     .Lcst_x
        movzx   eax, byte ptr [rsp+28]
        and     eax, 0x7F
        add     eax, 16
        mov     r14, rax                    # jitter len
        # frame key = BLAKE2b_keyed(master, "lkcrypt-v6-stream-frame"||ctr||salt||nonce, 32)
        lea     rdi, [rip+cc_in]
        lea     rsi, [rip+cc_t_strm]
        mov     ecx, 23
        rep movsb
        mov     rax, [rsp+32]
        stosq
        mov     rsi, rsp
        mov     ecx, 28
        rep movsb
        lea     rdi, [rip+cc_key]
        mov     esi, 32
        lea     rdx, [rip+cc_in]
        mov     ecx, 59
        lea     r8, [rip+cc_master]
        mov     r9d, 32
        call    blake2b
        mov     rdi, rsp
        lea     rsi, [rsp+16]
        call    cc_build_hdr
        # body = plaintext || jitter || len
        lea     rdi, [rip+st_frame+CC_HDR]
        lea     rsi, [rip+st_plain]
        mov     ecx, 4096
        rep movsb
        mov     rbx, rdi
        mov     rdi, rbx
        mov     rsi, r14
        call    cr_random
        mov     [rbx+r14], r14b
        lea     r13, [r14+4096+1]           # body length
        lea     rdi, [rip+st_frame]
        lea     rsi, [rip+cc_hdr]
        mov     ecx, CC_HDR
        rep movsb
        lea     rdi, [rip+cc_key]
        lea     rsi, [rsp+16]
        lea     rdx, [rip+cc_hdr]
        mov     ecx, CC_HDR
        lea     r8, [rip+st_frame+CC_HDR]
        mov     r9, r13
        call    aead_seal
        lea     rdi, [rip+st_frame+CC_HDR]
        add     rdi, r13
        lea     rsi, [rip+aead_tag]
        mov     ecx, 16
        rep movsb
        mov     edi, 1
        lea     rsi, [rip+st_frame]
        lea     rdx, [r13+CC_HDR+16]
        call    write_all
        test    rax, rax
        jnz     .Lcst_x
        inc     qword ptr [rsp+32]
        jmp     .Lcst_loop
.Lcst_x:
        lea     rdi, [rip+cc_master]
        mov     ecx, 64
        call    cr_wipe
        lea     rdi, [rip+cc_key]
        mov     ecx, 64
        call    cr_wipe
        add     rsp, 128
        pop     r15
        pop     r14
        pop     r13
        pop     r12
        pop     rbp
        pop     rbx
        ret
        .section .rodata
st_row:         .ascii "20261201T103000,sys,identical_row_with_commas,and_newlines_xxxx\n"
        .balign 8
        .section .bss
        .balign 64
st_plain:       .skip 4096
st_frame:       .skip 4096+CC_HDR+160+16
        .text
