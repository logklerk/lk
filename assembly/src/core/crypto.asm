# =====================================================================
#  lkcrypt primitives (lk-asm 0.3.0): BLAKE2b, ChaCha20-Poly1305 (RFC 8439),
#  Argon2id (RFC 9106, v1.3), getrandom.  No libc, no tables indexed by
#  secret data.  Calling convention: SysV-like (rdi,rsi,rdx,rcx,r8,r9),
#  rbx rbp r12-r15 preserved.  Working state lives in .bss and is wiped by
#  the callers (cr_wipe).
# =====================================================================
        .include "core/b2b_tab.inc"

        .section .rodata
b2b_gidx:
        .byte 0,4,8,12, 1,5,9,13, 2,6,10,14, 3,7,11,15
        .byte 0,5,10,15, 1,6,11,12, 2,7,8,13, 3,4,9,14
cc_sigma:       .ascii "expand 32-byte k"
        .section .bss
        .balign 64
b2b_h:          .skip 64
b2b_blk:        .skip 128
cc_state:       .skip 64
aead_tag:       .skip 16
poly_h:         .skip 24
poly_r:         .skip 16
poly_s1:        .skip 8
poly_tmp:       .skip 16
poly_s:         .skip 16
aead_otk:       .skip 64
        .text

# cr_wipe(rdi=ptr, rcx=len)
cr_wipe:
        xor     eax, eax
        rep stosb
        ret

# cr_ct_eq(rdi=a, rsi=b, ecx=n) -> eax 1 equal / 0
cr_ct_eq:
        xor     eax, eax
.Lce1:
        test    ecx, ecx
        jz      .Lce2
        movzx   edx, byte ptr [rdi]
        xor     dl, [rsi]
        or      al, dl
        inc     rdi
        inc     rsi
        dec     ecx
        jmp     .Lce1
.Lce2:
        test    al, al
        setz    al
        movzx   eax, al
        ret

# ---------------------------------------------------------------------
# BLAKE2b compress: rdi=h[8], rsi=block(128), rdx=t (low 64 bits), rcx=last flag
# ---------------------------------------------------------------------
b2b_compress:
        push    rbx
        push    rbp
        push    r12
        push    r13
        push    r14
        push    r15
        sub     rsp, 128
        mov     r12, rsi
        mov     r13, rdi
        lea     r8, [rip+b2b_iv]
        xor     ebx, ebx
.Lbc_init:
        mov     rax, [r13+rbx*8]
        mov     [rsp+rbx*8], rax
        mov     rax, [r8+rbx*8]
        mov     [rsp+64+rbx*8], rax
        inc     ebx
        cmp     ebx, 8
        jb      .Lbc_init
        xor     [rsp+96], rdx
        test    rcx, rcx
        jz      .Lbc_nl
        not     qword ptr [rsp+112]
.Lbc_nl:
        lea     r14, [rip+b2b_sigma]
        mov     r15d, 12
.Lbc_round:
        xor     ebx, ebx
.Lbc_g:
        lea     rax, [rip+b2b_gidx]
        movzx   ecx, byte ptr [rax+rbx*4]
        movzx   edx, byte ptr [rax+rbx*4+1]
        movzx   esi, byte ptr [rax+rbx*4+2]
        movzx   edi, byte ptr [rax+rbx*4+3]
        mov     r8, [rsp+rcx*8]
        mov     r9, [rsp+rdx*8]
        mov     r10, [rsp+rsi*8]
        mov     r11, [rsp+rdi*8]
        movzx   eax, byte ptr [r14+rbx*2]
        mov     rax, [r12+rax*8]
        movzx   ebp, byte ptr [r14+rbx*2+1]
        mov     rbp, [r12+rbp*8]
        add     r8, r9
        add     r8, rax
        xor     r11, r8
        ror     r11, 32
        add     r10, r11
        xor     r9, r10
        ror     r9, 24
        add     r8, r9
        add     r8, rbp
        xor     r11, r8
        ror     r11, 16
        add     r10, r11
        xor     r9, r10
        ror     r9, 63
        mov     [rsp+rcx*8], r8
        mov     [rsp+rdx*8], r9
        mov     [rsp+rsi*8], r10
        mov     [rsp+rdi*8], r11
        inc     ebx
        cmp     ebx, 8
        jb      .Lbc_g
        add     r14, 16
        dec     r15d
        jnz     .Lbc_round
        xor     ebx, ebx
.Lbc_fin:
        mov     rax, [rsp+rbx*8]
        xor     rax, [rsp+64+rbx*8]
        xor     [r13+rbx*8], rax
        inc     ebx
        cmp     ebx, 8
        jb      .Lbc_fin
        mov     rdi, rsp
        mov     ecx, 128
        call    cr_wipe
        add     rsp, 128
        pop     r15
        pop     r14
        pop     r13
        pop     r12
        pop     rbp
        pop     rbx
        ret

# ---------------------------------------------------------------------
# blake2b(rdi=out, rsi=outlen(1..64), rdx=data, rcx=datalen, r8=key, r9=keylen(0..64))
# ---------------------------------------------------------------------
blake2b:
        push    rbx
        push    rbp
        push    r12
        push    r13
        push    r14
        push    r15
        mov     r12, rdi                    # out
        mov     r13, rsi                    # outlen
        mov     [rip+b2b_outlen_save], rsi
        mov     r14, rdx                    # data
        mov     r15, rcx                    # remaining
        mov     rbp, r9                     # keylen
        mov     rbx, r8                     # key
        lea     rdi, [rip+b2b_h]
        lea     rsi, [rip+b2b_iv]
        mov     ecx, 8
        rep movsq
        mov     rax, rbp
        shl     rax, 8
        xor     rax, 0x01010000
        xor     rax, r13
        xor     [rip+b2b_h], rax
        xor     r13d, r13d                  # r13 = t (reused)
        test    rbp, rbp
        jz      .Lb2_data
        lea     rdi, [rip+b2b_blk]
        xor     eax, eax
        mov     ecx, 128
        rep stosb
        lea     rdi, [rip+b2b_blk]
        mov     rsi, rbx
        mov     rcx, rbp
        rep movsb
        mov     r13d, 128
        lea     rdi, [rip+b2b_h]
        lea     rsi, [rip+b2b_blk]
        mov     rdx, r13
        xor     ecx, ecx
        test    r15, r15
        setz    cl
        call    b2b_compress
.Lb2_data:
        test    r15, r15
        jnz     .Lb2_loop
        test    rbp, rbp
        jnz     .Lb2_out
        lea     rdi, [rip+b2b_blk]
        xor     eax, eax
        mov     ecx, 128
        rep stosb
        lea     rdi, [rip+b2b_h]
        lea     rsi, [rip+b2b_blk]
        xor     edx, edx
        mov     ecx, 1
        call    b2b_compress
        jmp     .Lb2_out
.Lb2_loop:
        cmp     r15, 128
        jbe     .Lb2_last
        add     r13, 128
        lea     rdi, [rip+b2b_h]
        mov     rsi, r14
        mov     rdx, r13
        xor     ecx, ecx
        call    b2b_compress
        add     r14, 128
        sub     r15, 128
        jmp     .Lb2_loop
.Lb2_last:
        lea     rdi, [rip+b2b_blk]
        xor     eax, eax
        mov     ecx, 128
        rep stosb
        lea     rdi, [rip+b2b_blk]
        mov     rsi, r14
        mov     rcx, r15
        rep movsb
        add     r13, r15
        lea     rdi, [rip+b2b_h]
        lea     rsi, [rip+b2b_blk]
        mov     rdx, r13
        mov     ecx, 1
        call    b2b_compress
.Lb2_out:
        movzx   ecx, byte ptr [rip+b2b_outlen_save]
        mov     rdi, r12
        lea     rsi, [rip+b2b_h]
        rep movsb
        lea     rdi, [rip+b2b_h]
        mov     ecx, 64
        call    cr_wipe
        lea     rdi, [rip+b2b_blk]
        mov     ecx, 128
        call    cr_wipe
        pop     r15
        pop     r14
        pop     r13
        pop     r12
        pop     rbp
        pop     rbx
        ret
        .section .bss
b2b_outlen_save: .skip 8
        .text

# ---------------------------------------------------------------------
# ChaCha20 (RFC 8439)
# ---------------------------------------------------------------------
        .macro CCQR a, b, c, d
        mov     eax, [rsp+4*\a]
        mov     ebx, [rsp+4*\b]
        mov     ecx, [rsp+4*\c]
        mov     edx, [rsp+4*\d]
        add     eax, ebx
        xor     edx, eax
        rol     edx, 16
        add     ecx, edx
        xor     ebx, ecx
        rol     ebx, 12
        add     eax, ebx
        xor     edx, eax
        rol     edx, 8
        add     ecx, edx
        xor     ebx, ecx
        rol     ebx, 7
        mov     [rsp+4*\a], eax
        mov     [rsp+4*\b], ebx
        mov     [rsp+4*\c], ecx
        mov     [rsp+4*\d], edx
        .endm

# chacha20_block(rdi=out64, rsi=key32, edx=counter, rcx=nonce12)
chacha20_block:
        push    rbx
        push    r12
        push    r13
        sub     rsp, 64
        mov     r12, rdi
        lea     r8, [rip+cc_sigma]
        mov     eax, [r8]
        mov     [rsp], eax
        mov     eax, [r8+4]
        mov     [rsp+4], eax
        mov     eax, [r8+8]
        mov     [rsp+8], eax
        mov     eax, [r8+12]
        mov     [rsp+12], eax
        xor     eax, eax
.Lccb_k:
        mov     r9d, [rsi+rax*4]
        mov     [rsp+16+rax*4], r9d
        inc     eax
        cmp     eax, 8
        jb      .Lccb_k
        mov     [rsp+48], edx
        mov     eax, [rcx]
        mov     [rsp+52], eax
        mov     eax, [rcx+4]
        mov     [rsp+56], eax
        mov     eax, [rcx+8]
        mov     [rsp+60], eax
        lea     rdi, [rip+cc_state]
        mov     rsi, rsp
        mov     ecx, 8
        rep movsq                           # save initial state
        mov     r13d, 10
.Lccb_r:
        CCQR    0, 4, 8, 12
        CCQR    1, 5, 9, 13
        CCQR    2, 6, 10, 14
        CCQR    3, 7, 11, 15
        CCQR    0, 5, 10, 15
        CCQR    1, 6, 11, 12
        CCQR    2, 7, 8, 13
        CCQR    3, 4, 9, 14
        dec     r13d
        jnz     .Lccb_r
        lea     r8, [rip+cc_state]
        xor     eax, eax
.Lccb_o:
        mov     ecx, [rsp+rax*4]
        add     ecx, [r8+rax*4]
        mov     [r12+rax*4], ecx
        inc     eax
        cmp     eax, 16
        jb      .Lccb_o
        mov     rdi, rsp
        mov     ecx, 64
        call    cr_wipe
        lea     rdi, [rip+cc_state]
        mov     ecx, 64
        call    cr_wipe
        add     rsp, 64
        pop     r13
        pop     r12
        pop     rbx
        ret

# chacha20_xor(rdi=buf, rsi=len, rdx=key, rcx=nonce, r8d=counter)
chacha20_xor:
        push    rbx
        push    r12
        push    r13
        push    r14
        push    r15
        sub     rsp, 64
        mov     r12, rdi
        mov     r13, rsi
        mov     r14, rdx
        mov     r15, rcx
        mov     ebx, r8d
.Lcxx_l:
        test    r13, r13
        jz      .Lcxx_done
        mov     rdi, rsp
        mov     rsi, r14
        mov     edx, ebx
        mov     rcx, r15
        call    chacha20_block
        mov     rcx, r13
        cmp     rcx, 64
        jbe     .Lcxx_n
        mov     ecx, 64
.Lcxx_n:
        xor     eax, eax
.Lcxx_x:
        mov     dl, [rsp+rax]
        xor     [r12+rax], dl
        inc     eax
        cmp     eax, ecx
        jb      .Lcxx_x
        add     r12, rcx
        sub     r13, rcx
        inc     ebx
        jmp     .Lcxx_l
.Lcxx_done:
        mov     rdi, rsp
        mov     ecx, 64
        call    cr_wipe
        add     rsp, 64
        pop     r15
        pop     r14
        pop     r13
        pop     r12
        pop     rbx
        ret

# ---------------------------------------------------------------------
# Poly1305 (radix 2^64, h = h0 + h1*2^64 + h2*2^128)
# ---------------------------------------------------------------------
# poly_init(rdi=otk32)
poly_init:
        mov     rax, 0x0ffffffc0fffffff
        and     rax, [rdi]
        mov     [rip+poly_r], rax
        mov     rax, 0x0ffffffc0ffffffc
        and     rax, [rdi+8]
        mov     [rip+poly_r+8], rax
        mov     rcx, rax
        shr     rcx, 2
        add     rax, rcx
        mov     [rip+poly_s1], rax
        mov     rax, [rdi+16]
        mov     [rip+poly_s], rax
        mov     rax, [rdi+24]
        mov     [rip+poly_s+8], rax
        xor     eax, eax
        mov     [rip+poly_h], rax
        mov     [rip+poly_h+8], rax
        mov     [rip+poly_h+16], rax
        ret

# poly_block(rsi=16-byte block; hibit added)
poly_block:
        push    r12
        push    r13
        push    r14
        mov     r8, [rip+poly_h]
        mov     r9, [rip+poly_h+8]
        mov     r10, [rip+poly_h+16]
        add     r8, [rsi]
        adc     r9, [rsi+8]
        adc     r10, 1
        mov     rax, r8
        mul     qword ptr [rip+poly_r]
        mov     r11, rax
        mov     r12, rdx
        mov     rax, r9
        mul     qword ptr [rip+poly_s1]
        add     r11, rax
        adc     r12, rdx
        mov     rax, r8
        mul     qword ptr [rip+poly_r+8]
        mov     r13, rax
        mov     r14, rdx
        mov     rax, r9
        mul     qword ptr [rip+poly_r]
        add     r13, rax
        adc     r14, rdx
        mov     rax, r10
        imul    rax, [rip+poly_s1]
        add     r13, rax
        adc     r14, 0
        mov     rax, r10
        imul    rax, [rip+poly_r]
        mov     r8, r11
        add     r12, r13
        adc     r14, rax
        mov     r9, r12
        mov     r10, r14
        mov     rax, r10
        shr     rax, 2
        and     r10d, 3
        lea     rax, [rax+rax*4]
        add     r8, rax
        adc     r9, 0
        adc     r10, 0
        mov     [rip+poly_h], r8
        mov     [rip+poly_h+8], r9
        mov     [rip+poly_h+16], r10
        pop     r14
        pop     r13
        pop     r12
        ret

# poly_feed(rdi=data, rsi=len): whole 16-byte blocks, a short tail is zero-padded
poly_feed:
        push    rbx
        push    r12
        mov     rbx, rdi
        mov     r12, rsi
.Lpf_l:
        cmp     r12, 16
        jb      .Lpf_t
        mov     rsi, rbx
        call    poly_block
        add     rbx, 16
        sub     r12, 16
        jmp     .Lpf_l
.Lpf_t:
        test    r12, r12
        jz      .Lpf_r
        lea     rdi, [rip+poly_tmp]
        xor     eax, eax
        mov     [rdi], rax
        mov     [rdi+8], rax
        mov     rsi, rbx
        mov     rcx, r12
        rep movsb
        lea     rsi, [rip+poly_tmp]
        call    poly_block
.Lpf_r:
        pop     r12
        pop     rbx
        ret

# poly_final(rdi=out16)
poly_final:
        mov     r8, [rip+poly_h]
        mov     r9, [rip+poly_h+8]
        mov     r10, [rip+poly_h+16]
        mov     r11, r8
        mov     rcx, r9
        mov     rdx, r10
        add     r11, 5
        adc     rcx, 0
        adc     rdx, 0
        cmp     rdx, 4
        jb      .Lpfin_s
        mov     r8, r11
        mov     r9, rcx
.Lpfin_s:
        add     r8, [rip+poly_s]
        adc     r9, [rip+poly_s+8]
        mov     [rdi], r8
        mov     [rdi+8], r9
        lea     rdi, [rip+poly_h]
        mov     ecx, 24
        call    cr_wipe
        lea     rdi, [rip+poly_r]
        mov     ecx, 16
        call    cr_wipe
        lea     rdi, [rip+poly_s]
        mov     ecx, 16
        call    cr_wipe
        ret

# poly1305_aead(rdi=otk32, rsi=aad, rdx=aadlen, rcx=ct, r8=ctlen, r9=out16)
poly1305_aead:
        push    rbx
        push    r12
        push    r13
        push    r14
        push    r15
        sub     rsp, 16
        mov     r12, rsi
        mov     r13, rdx
        mov     r14, rcx
        mov     r15, r8
        mov     rbx, r9
        call    poly_init
        mov     rdi, r12
        mov     rsi, r13
        call    poly_feed
        mov     rdi, r14
        mov     rsi, r15
        call    poly_feed
        mov     [rsp], r13
        mov     [rsp+8], r15
        mov     rsi, rsp
        call    poly_block
        mov     rdi, rbx
        call    poly_final
        add     rsp, 16
        pop     r15
        pop     r14
        pop     r13
        pop     r12
        pop     rbx
        ret

# aead_seal(rdi=key, rsi=nonce, rdx=aad, rcx=aadlen, r8=buf, r9=len) -> aead_tag
aead_seal:
        push    rbx
        push    r12
        push    r13
        push    r14
        push    r15
        push    rbp
        mov     rbx, rdi
        mov     r12, rsi
        mov     r13, rdx
        mov     r14, rcx
        mov     r15, r8
        mov     rbp, r9
        lea     rdi, [rip+aead_otk]
        mov     rsi, rbx
        xor     edx, edx
        mov     rcx, r12
        call    chacha20_block
        mov     rdi, r15
        mov     rsi, rbp
        mov     rdx, rbx
        mov     rcx, r12
        mov     r8d, 1
        call    chacha20_xor
        lea     rdi, [rip+aead_otk]
        mov     rsi, r13
        mov     rdx, r14
        mov     rcx, r15
        mov     r8, rbp
        lea     r9, [rip+aead_tag]
        call    poly1305_aead
        lea     rdi, [rip+aead_otk]
        mov     ecx, 64
        call    cr_wipe
        pop     rbp
        pop     r15
        pop     r14
        pop     r13
        pop     r12
        pop     rbx
        ret

# aead_open(rdi=key, rsi=nonce, rdx=aad, rcx=aadlen, r8=buf, r9=len, r10=tag16) -> eax 1 ok / 0 bad
# On failure the buffer is left untouched (still ciphertext).
aead_open:
        push    rbx
        push    r12
        push    r13
        push    r14
        push    r15
        push    rbp
        mov     rbx, rdi
        mov     r12, rsi
        mov     r13, rdx
        mov     r14, rcx
        mov     r15, r8
        mov     rbp, r9
        push    r10
        lea     rdi, [rip+aead_otk]
        mov     rsi, rbx
        xor     edx, edx
        mov     rcx, r12
        call    chacha20_block
        lea     rdi, [rip+aead_otk]
        mov     rsi, r13
        mov     rdx, r14
        mov     rcx, r15
        mov     r8, rbp
        lea     r9, [rip+aead_tag]
        call    poly1305_aead
        lea     rdi, [rip+aead_otk]
        mov     ecx, 64
        call    cr_wipe
        pop     r10
        lea     rdi, [rip+aead_tag]
        mov     rsi, r10
        mov     ecx, 16
        call    cr_ct_eq
        mov     r13d, eax
        test    eax, eax
        jz      .Lao_ret
        mov     rdi, r15
        mov     rsi, rbp
        mov     rdx, rbx
        mov     rcx, r12
        mov     r8d, 1
        call    chacha20_xor
.Lao_ret:
        mov     eax, r13d
        pop     rbp
        pop     r15
        pop     r14
        pop     r13
        pop     r12
        pop     rbx
        ret

# ---------------------------------------------------------------------
# cr_random(rdi=buf, rsi=len) -> rax 0 ok / -1.  getrandom(2), /dev/urandom fallback
# ---------------------------------------------------------------------
cr_random:
        push    rbx
        push    r12
        mov     rbx, rdi
        mov     r12, rsi
.Lcrr_l:
        test    r12, r12
        jz      .Lcrr_ok
        mov     eax, 318
        mov     rdi, rbx
        mov     rsi, r12
        xor     edx, edx
        syscall
        cmp     rax, EINTR_NEG
        je      .Lcrr_l
        test    rax, rax
        jle     .Lcrr_fb
        add     rbx, rax
        sub     r12, rax
        jmp     .Lcrr_l
.Lcrr_fb:
        mov     eax, SYS_open
        lea     rdi, [rip+cr_s_urandom]
        mov     esi, O_RDONLY|O_CLOEXEC
        xor     edx, edx
        syscall
        test    rax, rax
        js      .Lcrr_err
        mov     r8, rax
.Lcrr_f2:
        test    r12, r12
        jz      .Lcrr_fc
        xor     eax, eax
        mov     rdi, r8
        mov     rsi, rbx
        mov     rdx, r12
        push    r8
        syscall
        pop     r8
        cmp     rax, EINTR_NEG
        je      .Lcrr_f2
        test    rax, rax
        jle     .Lcrr_fe
        add     rbx, rax
        sub     r12, rax
        jmp     .Lcrr_f2
.Lcrr_fe:
        mov     r12, 1
.Lcrr_fc:
        mov     eax, SYS_close
        mov     rdi, r8
        syscall
        test    r12, r12
        jz      .Lcrr_ok
.Lcrr_err:
        mov     rax, -1
        jmp     .Lcrr_x
.Lcrr_ok:
        xor     eax, eax
.Lcrr_x:
        pop     r12
        pop     rbx
        ret
        .section .rodata
cr_s_urandom:   .asciz "/dev/urandom"
        .text

# ---------------------------------------------------------------------
# Argon2id (RFC 9106, version 0x13), single thread, any lane count
# ---------------------------------------------------------------------
        .section .bss
        .balign 64
a2_R:           .skip 1024
a2_Z:           .skip 1024
a2_tmp:         .skip 1024
a2_zero:        .skip 1024
a2_zin:         .skip 1024
a2_first:       .skip 1024
a2_addr:        .skip 1024
a2_h0:          .skip 64
a2_v:           .skip 64
a2_in:          .skip 1280
a2_seed:        .skip 1280
a2_idx:         .skip 16
        .balign 8
a2_out:         .skip 8
a2_p:           .skip 8
a2_t:           .skip 8
a2_m:           .skip 8
a2_q:           .skip 8
a2_seg:         .skip 8
a2_mem:         .skip 8
a2_pass:        .skip 8
a2_slice:       .skip 8
a2_lane:        .skip 8
a2_index:       .skip 8
a2_start:       .skip 8
a2_di:          .skip 8
a2_curr:        .skip 8
a2_prev:        .skip 8
a2_reflane:     .skip 8
a2_refarea:     .skip 8
        .text

        .macro BLM x, xd, y, yd
        mov     eax, \xd
        mov     ecx, \yd
        imul    rax, rcx
        add     rax, rax
        add     \x, \y
        add     \x, rax
        .endm

# a2_perm(): one BLAKE2b-style round P over a2_Z words selected by a2_idx[16]
a2_perm:
        push    rbx
        xor     ebx, ebx
.Lap_g:
        lea     rax, [rip+b2b_gidx]
        lea     r11, [rip+a2_idx]
        lea     r10, [rip+a2_Z]
        movzx   ecx, byte ptr [rax+rbx*4]
        movzx   ecx, byte ptr [r11+rcx]
        movzx   edx, byte ptr [rax+rbx*4+1]
        movzx   edx, byte ptr [r11+rdx]
        movzx   esi, byte ptr [rax+rbx*4+2]
        movzx   esi, byte ptr [r11+rsi]
        movzx   edi, byte ptr [rax+rbx*4+3]
        movzx   edi, byte ptr [r11+rdi]
        lea     rcx, [r10+rcx*8]
        lea     rdx, [r10+rdx*8]
        lea     rsi, [r10+rsi*8]
        lea     rdi, [r10+rdi*8]
        mov     r8, [rcx]
        mov     r9, [rdx]
        mov     r10, [rsi]
        mov     r11, [rdi]
        push    rcx
        push    rdx
        BLM     r8, r8d, r9, r9d
        xor     r11, r8
        ror     r11, 32
        BLM     r10, r10d, r11, r11d
        xor     r9, r10
        ror     r9, 24
        BLM     r8, r8d, r9, r9d
        xor     r11, r8
        ror     r11, 16
        BLM     r10, r10d, r11, r11d
        xor     r9, r10
        ror     r9, 63
        pop     rdx
        pop     rcx
        mov     [rcx], r8
        mov     [rdx], r9
        mov     [rsi], r10
        mov     [rdi], r11
        inc     ebx
        cmp     ebx, 8
        jb      .Lap_g
        pop     rbx
        ret

# a2_g(rdi=X, rsi=Y, rdx=out): out = P(P(X^Y)) ^ (X^Y)
a2_g:
        push    rbx
        push    r12
        mov     r12, rdx
        lea     r8, [rip+a2_R]
        lea     r9, [rip+a2_Z]
        xor     ebx, ebx
.Lag_x:
        mov     rax, [rdi+rbx*8]
        xor     rax, [rsi+rbx*8]
        mov     [r8+rbx*8], rax
        mov     [r9+rbx*8], rax
        inc     ebx
        cmp     ebx, 128
        jb      .Lag_x
        xor     ebx, ebx
.Lag_row:
        lea     rdi, [rip+a2_idx]
        mov     eax, ebx
        shl     eax, 4
        xor     ecx, ecx
.Lag_r1:
        lea     edx, [rax+rcx]
        mov     [rdi+rcx], dl
        inc     ecx
        cmp     ecx, 16
        jb      .Lag_r1
        call    a2_perm
        inc     ebx
        cmp     ebx, 8
        jb      .Lag_row
        xor     ebx, ebx
.Lag_col:
        lea     rdi, [rip+a2_idx]
        xor     ecx, ecx
.Lag_c1:
        mov     eax, ecx
        shr     eax, 1
        shl     eax, 4
        mov     edx, ecx
        and     edx, 1
        add     eax, edx
        lea     eax, [rax+rbx*2]
        mov     [rdi+rcx], al
        inc     ecx
        cmp     ecx, 16
        jb      .Lag_c1
        call    a2_perm
        inc     ebx
        cmp     ebx, 8
        jb      .Lag_col
        lea     r8, [rip+a2_R]
        lea     r9, [rip+a2_Z]
        xor     ebx, ebx
.Lag_o:
        mov     rax, [r9+rbx*8]
        xor     rax, [r8+rbx*8]
        mov     [r12+rbx*8], rax
        inc     ebx
        cmp     ebx, 128
        jb      .Lag_o
        pop     r12
        pop     rbx
        ret

# a2_hprime(rdi=out, rsi=tau, rdx=input, rcx=inlen)
a2_hprime:
        push    rbx
        push    r12
        push    r13
        push    r14
        push    r15
        mov     r12, rdi
        mov     r13, rsi
        mov     r14, rdx
        mov     r15, rcx
        lea     rdi, [rip+a2_seed]
        mov     [rdi], r13d
        add     rdi, 4
        mov     rsi, r14
        mov     rcx, r15
        rep movsb
        lea     rbx, [r15+4]                # seed length
        cmp     r13, 64
        ja      .Lah_long
        mov     rdi, r12
        mov     rsi, r13
        lea     rdx, [rip+a2_seed]
        mov     rcx, rbx
        xor     r8d, r8d
        xor     r9d, r9d
        call    blake2b
        jmp     .Lah_x
.Lah_long:
        lea     rax, [r13+31]
        shr     rax, 5
        sub     rax, 2
        mov     r15, rax                    # r
        lea     rdi, [rip+a2_v]
        mov     esi, 64
        lea     rdx, [rip+a2_seed]
        mov     rcx, rbx
        xor     r8d, r8d
        xor     r9d, r9d
        call    blake2b
        lea     rsi, [rip+a2_v]
        mov     rdi, r12
        mov     ecx, 32
        rep movsb
        mov     r12, rdi
        mov     r14d, 2
.Lah_lp:
        cmp     r14, r15
        ja      .Lah_last
        lea     rdi, [rip+a2_v]
        mov     esi, 64
        lea     rdx, [rip+a2_v]
        mov     ecx, 64
        xor     r8d, r8d
        xor     r9d, r9d
        call    blake2b
        lea     rsi, [rip+a2_v]
        mov     rdi, r12
        mov     ecx, 32
        rep movsb
        mov     r12, rdi
        inc     r14
        jmp     .Lah_lp
.Lah_last:
        mov     rsi, r15
        shl     rsi, 5
        mov     rax, r13
        sub     rax, rsi
        mov     rsi, rax                    # last_len
        mov     rdi, r12
        lea     rdx, [rip+a2_v]
        mov     ecx, 64
        xor     r8d, r8d
        xor     r9d, r9d
        call    blake2b
.Lah_x:
        lea     rdi, [rip+a2_seed]
        mov     ecx, 1280
        call    cr_wipe
        lea     rdi, [rip+a2_v]
        mov     ecx, 64
        call    cr_wipe
        pop     r15
        pop     r14
        pop     r13
        pop     r12
        pop     rbx
        ret

# a2_blk(rdi=lane, rsi=col) -> rax = &mem[lane*q+col]
a2_blk:
        mov     rax, [rip+a2_q]
        imul    rax, rdi
        add     rax, rsi
        shl     rax, 10
        add     rax, [rip+a2_mem]
        ret

# argon2id(rdi=out32, rsi=pw, rdx=pwlen, rcx=salt, r8=saltlen, r9=&{u32 m,t,p}) -> rax 0 / -1
argon2id:
        push    rbx
        push    rbp
        push    r12
        push    r13
        push    r14
        push    r15
        mov     [rip+a2_out], rdi
        mov     r12, rsi                    # pw
        mov     r13, rdx                    # pwlen
        mov     r14, rcx                    # salt
        mov     r15, r8                     # saltlen
        mov     eax, [r9+8]
        test    eax, eax
        jnz     .Lax_p
        mov     eax, 1
.Lax_p:
        mov     [rip+a2_p], rax
        mov     ecx, [r9+4]
        test    ecx, ecx
        jnz     .Lax_t
        mov     ecx, 1
.Lax_t:
        mov     [rip+a2_t], rcx
        mov     ebx, [r9]
        lea     rdx, [rax*8]
        cmp     rbx, rdx
        jae     .Lax_m1
        mov     rbx, rdx
.Lax_m1:
        lea     rcx, [rax*4]
        mov     rax, rbx
        xor     edx, edx
        div     rcx
        sub     rbx, rdx
        mov     [rip+a2_m], rbx
        mov     rax, rbx
        xor     edx, edx
        div     qword ptr [rip+a2_p]
        mov     [rip+a2_q], rax
        shr     rax, 2
        mov     [rip+a2_seg], rax
        # ---- H0 ----
        lea     rdi, [rip+a2_in]
        mov     rax, [rip+a2_p]
        stosd
        mov     eax, 32
        stosd
        mov     rax, [rip+a2_m]
        stosd
        mov     rax, [rip+a2_t]
        stosd
        mov     eax, 0x13
        stosd
        mov     eax, 2
        stosd
        mov     eax, r13d
        stosd
        mov     rsi, r12
        mov     rcx, r13
        rep movsb
        mov     eax, r15d
        stosd
        mov     rsi, r14
        mov     rcx, r15
        rep movsb
        xor     eax, eax
        stosd
        stosd
        lea     rcx, [rip+a2_in]
        sub     rdi, rcx
        mov     rcx, rdi
        lea     rdi, [rip+a2_h0]
        mov     esi, 64
        lea     rdx, [rip+a2_in]
        xor     r8d, r8d
        xor     r9d, r9d
        call    blake2b
        lea     rdi, [rip+a2_in]
        mov     ecx, 1280
        call    cr_wipe
        # ---- memory ----
        mov     eax, SYS_mmap
        xor     edi, edi
        mov     rsi, [rip+a2_m]
        shl     rsi, 10
        mov     edx, PROT_READ|PROT_WRITE
        mov     r10d, MAP_PRIVATE|MAP_ANONYMOUS
        mov     r8, -1
        xor     r9d, r9d
        syscall
        cmp     rax, -4095
        jae     .Lax_fail
        mov     [rip+a2_mem], rax
        # ---- first two blocks of every lane ----
        xor     r12d, r12d
.Lax_f1:
        cmp     r12, [rip+a2_p]
        jae     .Lax_main
        xor     r13d, r13d
.Lax_f2:
        lea     rdi, [rip+a2_in]
        lea     rsi, [rip+a2_h0]
        mov     ecx, 8
        rep movsq
        mov     [rdi], r13d
        mov     [rdi+4], r12d
        mov     rdi, r12
        mov     rsi, r13
        call    a2_blk
        mov     rdi, rax
        mov     esi, 1024
        lea     rdx, [rip+a2_in]
        mov     ecx, 72
        call    a2_hprime
        inc     r13d
        cmp     r13d, 2
        jb      .Lax_f2
        inc     r12d
        jmp     .Lax_f1
.Lax_main:
        lea     rdi, [rip+a2_h0]
        mov     ecx, 64
        call    cr_wipe
        mov     qword ptr [rip+a2_pass], 0
.Lax_pass:
        mov     rax, [rip+a2_pass]
        cmp     rax, [rip+a2_t]
        jae     .Lax_final
        mov     qword ptr [rip+a2_slice], 0
.Lax_slice:
        cmp     qword ptr [rip+a2_slice], 4
        jae     .Lax_pnext
        xor     eax, eax
        cmp     qword ptr [rip+a2_pass], 0
        jne     .Lax_di
        cmp     qword ptr [rip+a2_slice], 2
        setb    al
.Lax_di:
        mov     [rip+a2_di], rax
        mov     qword ptr [rip+a2_lane], 0
.Lax_lane:
        mov     rax, [rip+a2_lane]
        cmp     rax, [rip+a2_p]
        jae     .Lax_snext
        xor     eax, eax
        cmp     qword ptr [rip+a2_pass], 0
        jne     .Lax_st
        cmp     qword ptr [rip+a2_slice], 0
        jne     .Lax_st
        mov     eax, 2
.Lax_st:
        mov     [rip+a2_start], rax
        mov     [rip+a2_index], rax
.Lax_idx:
        mov     rax, [rip+a2_index]
        cmp     rax, [rip+a2_seg]
        jae     .Lax_lnext
        mov     rcx, [rip+a2_slice]
        imul    rcx, [rip+a2_seg]
        add     rcx, rax
        mov     [rip+a2_curr], rcx
        lea     rdx, [rcx-1]
        test    rcx, rcx
        jnz     .Lax_pv
        mov     rdx, [rip+a2_q]
        dec     rdx
.Lax_pv:
        mov     [rip+a2_prev], rdx
        cmp     qword ptr [rip+a2_di], 0
        je      .Lax_dep
        # data-independent address
        mov     rax, [rip+a2_index]
        test    eax, 127
        jz      .Lax_regen
        cmp     rax, [rip+a2_start]
        jne     .Lax_haveaddr
.Lax_regen:
        lea     rdi, [rip+a2_zin]
        xor     eax, eax
        mov     ecx, 128
        rep stosq
        lea     rdi, [rip+a2_zin]
        mov     rax, [rip+a2_pass]
        mov     [rdi], rax
        mov     rax, [rip+a2_lane]
        mov     [rdi+8], rax
        mov     rax, [rip+a2_slice]
        mov     [rdi+16], rax
        mov     rax, [rip+a2_m]
        mov     [rdi+24], rax
        mov     rax, [rip+a2_t]
        mov     [rdi+32], rax
        mov     qword ptr [rdi+40], 2
        mov     rax, [rip+a2_index]
        shr     rax, 7
        inc     rax
        mov     [rdi+48], rax
        lea     rdi, [rip+a2_zero]
        lea     rsi, [rip+a2_zin]
        lea     rdx, [rip+a2_first]
        call    a2_g
        lea     rdi, [rip+a2_zero]
        lea     rsi, [rip+a2_first]
        lea     rdx, [rip+a2_addr]
        call    a2_g
.Lax_haveaddr:
        mov     rax, [rip+a2_index]
        and     eax, 127
        lea     rcx, [rip+a2_addr]
        mov     rax, [rcx+rax*8]
        jmp     .Lax_j
.Lax_dep:
        mov     rdi, [rip+a2_lane]
        mov     rsi, [rip+a2_prev]
        call    a2_blk
        mov     rax, [rax]
.Lax_j:
        mov     r8d, eax                    # j1
        shr     rax, 32                     # j2
        # ref lane
        mov     r9, [rip+a2_lane]
        cmp     qword ptr [rip+a2_pass], 0
        jne     .Lax_rl
        cmp     qword ptr [rip+a2_slice], 0
        je      .Lax_rlset
.Lax_rl:
        xor     edx, edx
        div     qword ptr [rip+a2_p]
        mov     r9, rdx
.Lax_rlset:
        mov     [rip+a2_reflane], r9
        # ref area
        mov     r10, [rip+a2_index]
        mov     r11, [rip+a2_seg]
        cmp     qword ptr [rip+a2_pass], 0
        jne     .Lax_ra1
        cmp     qword ptr [rip+a2_slice], 0
        jne     .Lax_ra0
        lea     rax, [r10-1]
        jmp     .Lax_raset
.Lax_ra0:
        mov     rax, [rip+a2_slice]
        imul    rax, r11
        cmp     r9, [rip+a2_lane]
        jne     .Lax_ra0o
        add     rax, r10
        dec     rax
        jmp     .Lax_raset
.Lax_ra0o:
        test    r10, r10
        jnz     .Lax_raset
        dec     rax
        jmp     .Lax_raset
.Lax_ra1:
        mov     rax, [rip+a2_q]
        sub     rax, r11
        cmp     r9, [rip+a2_lane]
        jne     .Lax_ra1o
        add     rax, r10
        dec     rax
        jmp     .Lax_raset
.Lax_ra1o:
        test    r10, r10
        jnz     .Lax_raset
        dec     rax
.Lax_raset:
        mov     [rip+a2_refarea], rax
        # x = (j1*j1)>>32 ; y = (area*x)>>32 ; zz = area-1-y
        mov     ecx, r8d
        imul    rcx, rcx
        shr     rcx, 32
        imul    rcx, rax
        shr     rcx, 32
        dec     rax
        sub     rax, rcx                    # zz
        xor     ecx, ecx
        cmp     qword ptr [rip+a2_pass], 0
        je      .Lax_sp0
        cmp     qword ptr [rip+a2_slice], 3
        je      .Lax_sp0
        mov     rcx, [rip+a2_slice]
        inc     rcx
        imul    rcx, [rip+a2_seg]
.Lax_sp0:
        # pass==0 or slice==3 -> start_pos 0 (handled above only for slice 3); pass>0,slice<3 -> (slice+1)*seg
        add     rax, rcx
        xor     edx, edx
        div     qword ptr [rip+a2_q]
        mov     rsi, rdx                    # ref_col
        mov     rdi, [rip+a2_reflane]
        call    a2_blk
        mov     rbx, rax                    # ref block
        mov     rdi, [rip+a2_lane]
        mov     rsi, [rip+a2_prev]
        call    a2_blk
        mov     rbp, rax                    # prev block
        mov     rdi, [rip+a2_lane]
        mov     rsi, [rip+a2_curr]
        call    a2_blk
        mov     r12, rax                    # dst
        mov     rdi, rbp
        mov     rsi, rbx
        lea     rdx, [rip+a2_tmp]
        call    a2_g
        lea     rsi, [rip+a2_tmp]
        xor     ecx, ecx
        cmp     qword ptr [rip+a2_pass], 0
        jne     .Lax_xor
.Lax_cp:
        mov     rax, [rsi+rcx*8]
        mov     [r12+rcx*8], rax
        inc     ecx
        cmp     ecx, 128
        jb      .Lax_cp
        jmp     .Lax_inext
.Lax_xor:
        mov     rax, [rsi+rcx*8]
        xor     [r12+rcx*8], rax
        inc     ecx
        cmp     ecx, 128
        jb      .Lax_xor
.Lax_inext:
        inc     qword ptr [rip+a2_index]
        jmp     .Lax_idx
.Lax_lnext:
        inc     qword ptr [rip+a2_lane]
        jmp     .Lax_lane
.Lax_snext:
        inc     qword ptr [rip+a2_slice]
        jmp     .Lax_slice
.Lax_pnext:
        inc     qword ptr [rip+a2_pass]
        jmp     .Lax_pass
.Lax_final:
        # final = XOR of last block of each lane
        mov     rdi, 0
        mov     rsi, [rip+a2_q]
        dec     rsi
        call    a2_blk
        lea     rdi, [rip+a2_R]
        mov     rsi, rax
        mov     ecx, 128
        rep movsq
        mov     r12d, 1
.Lax_fl:
        cmp     r12, [rip+a2_p]
        jae     .Lax_fh
        mov     rdi, r12
        mov     rsi, [rip+a2_q]
        dec     rsi
        call    a2_blk
        lea     rdi, [rip+a2_R]
        xor     ecx, ecx
.Lax_fx:
        mov     rdx, [rax+rcx*8]
        xor     [rdi+rcx*8], rdx
        inc     ecx
        cmp     ecx, 128
        jb      .Lax_fx
        inc     r12d
        jmp     .Lax_fl
.Lax_fh:
        mov     rdi, [rip+a2_mem]
        mov     rcx, [rip+a2_m]
        shl     rcx, 7
        xor     eax, eax
        rep stosq                           # wipe the whole matrix before releasing it
        mov     eax, SYS_munmap
        mov     rdi, [rip+a2_mem]
        mov     rsi, [rip+a2_m]
        shl     rsi, 10
        syscall
        mov     rdi, [rip+a2_out]
        mov     esi, 32
        lea     rdx, [rip+a2_R]
        mov     ecx, 1024
        call    a2_hprime
        lea     rdi, [rip+a2_R]
        mov     ecx, 1024
        call    cr_wipe
        lea     rdi, [rip+a2_Z]
        mov     ecx, 1024
        call    cr_wipe
        lea     rdi, [rip+a2_tmp]
        mov     ecx, 1024
        call    cr_wipe
        lea     rdi, [rip+a2_addr]
        mov     ecx, 1024
        call    cr_wipe
        lea     rdi, [rip+a2_first]
        mov     ecx, 1024
        call    cr_wipe
        xor     eax, eax
        jmp     .Lax_ret
.Lax_fail:
        mov     rax, -1
.Lax_ret:
        pop     r15
        pop     r14
        pop     r13
        pop     r12
        pop     rbp
        pop     rbx
        ret
