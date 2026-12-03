# ---------------------------------------------------------------------
# Pure-Binary 6-Bit Packing & Xorshift64 Keystream Whitening
# ---------------------------------------------------------------------

# pack_str_6bit(rsi = src, rcx = src_len, rdi = dst, rdx = dst_end)
# -> rax = packed_len (or -1 on overflow)
pack_str_6bit:
        push    rbx
        push    r12
        push    r13
        push    r14
        mov     r12, rdi
        mov     r13, rdx
        lea     r14, [rip+charset_rev_tab]
        xor     eax, eax                    # bit accumulator
        xor     ebx, ebx                    # bit count (0..7 at loop top)
        mov     r9, rcx                     # remaining input bytes
.Lps6_lp:
        test    r9, r9
        jz      .Lps6_eos
        movzx   edx, byte ptr [rsi]
        inc     rsi
        dec     r9
        movzx   r8d, byte ptr [r14+rdx]
        cmp     r8d, 0xFF
        je      .Lps6_esc
        mov     ecx, ebx
        shl     r8d, cl
        or      eax, r8d
        add     ebx, 6
        jmp     .Lps6_fl
.Lps6_esc:
        mov     r8d, 62
        mov     ecx, ebx
        shl     r8d, cl
        or      eax, r8d
        add     ebx, 6
        mov     ecx, ebx
        shl     edx, cl
        or      eax, edx
        add     ebx, 8
.Lps6_fl:
        cmp     ebx, 8
        jb      .Lps6_lp
        cmp     rdi, r13
        jae     .Lps6_ovf
        mov     [rdi], al
        inc     rdi
        shr     eax, 8
        sub     ebx, 8
        jmp     .Lps6_fl
.Lps6_eos:
        mov     r8d, 63                     # explicit end-of-string token (63)
        mov     ecx, ebx
        shl     r8d, cl
        or      eax, r8d
        add     ebx, 6
.Lps6_efl:
        cmp     ebx, 8
        jb      .Lps6_rem
        cmp     rdi, r13
        jae     .Lps6_ovf
        mov     [rdi], al
        inc     rdi
        shr     eax, 8
        sub     ebx, 8
        jmp     .Lps6_efl
.Lps6_rem:
        test    ebx, ebx
        jz      .Lps6_ok
        cmp     rdi, r13
        jae     .Lps6_ovf
        mov     r8d, 0xFF
        mov     ecx, ebx
        shl     r8d, cl
        or      eax, r8d
        mov     [rdi], al
        inc     rdi
.Lps6_ok:
        mov     rax, rdi
        sub     rax, r12
        jmp     .Lps6_ret
.Lps6_ovf:
        mov     rax, -1
.Lps6_ret:
        mov     rdi, r12                    # contract: rdi = dst start, rax = length
        pop     r14
        pop     r13
        pop     r12
        pop     rbx
        ret

# unpack_str_6bit(rsi = src, rcx = src_len, rdi = dst, rdx = dst_end)
# -> rax = decoded_len (or -1 on overflow)
unpack_str_6bit:
        push    rbx
        push    r12
        push    r13
        push    r14
        mov     r12, rdi
        mov     r13, rdx
        mov     r8, rsi
        lea     r9, [rsi+rcx]
        lea     r14, [rip+charset_6bit_tab]
        xor     eax, eax                    # bit accumulator
        xor     ebx, ebx                    # valid bits
.Lup6_need6:
        cmp     ebx, 6
        jae     .Lup6_have6
        cmp     r8, r9
        jae     .Lup6_ok
        movzx   edx, byte ptr [r8]
        inc     r8
        mov     ecx, ebx
        shl     edx, cl
        or      eax, edx
        add     ebx, 8
        jmp     .Lup6_need6
.Lup6_have6:
        mov     edx, eax
        and     edx, 0x3F
        shr     eax, 6
        sub     ebx, 6
        cmp     edx, 63
        je      .Lup6_ok
        cmp     edx, 62
        je      .Lup6_esc
        cmp     rdi, r13
        jae     .Lup6_ovf
        mov     dl, [r14+rdx]
        mov     [rdi], dl
        inc     rdi
        jmp     .Lup6_need6
.Lup6_esc:
        cmp     ebx, 8
        jae     .Lup6_have8
        cmp     r8, r9
        jae     .Lup6_ok
        movzx   edx, byte ptr [r8]
        inc     r8
        mov     ecx, ebx
        shl     edx, cl
        or      eax, edx
        add     ebx, 8
        jmp     .Lup6_esc
.Lup6_have8:
        cmp     rdi, r13
        jae     .Lup6_ovf
        mov     [rdi], al
        inc     rdi
        shr     eax, 8
        sub     ebx, 8
        jmp     .Lup6_need6
.Lup6_ok:
        mov     rax, rdi
        sub     rax, r12
        jmp     .Lup6_ret
.Lup6_ovf:
        mov     rax, -1
.Lup6_ret:
        mov     rdi, r12                    # contract: rdi = dst start, rax = length
        pop     r14
        pop     r13
        pop     r12
        pop     rbx
        ret

# fnv1a_64_seed(rsi = ptr, rcx = len) -> rax = non-ASCII-safe 64-bit seed
fnv1a_64_seed:
        mov     rax, 0xcbf29ce484222325
        mov     r8, 0x100000001b3
.Lfnv_lp:
        test    rcx, rcx
        jz      .Lfnv_mix
        movzx   edx, byte ptr [rsi]
        xor     rax, rdx
        imul    rax, r8
        inc     rsi
        dec     rcx
        jmp     .Lfnv_lp
.Lfnv_mix:
        mov     rdx, rax
        shr     rdx, 30
        xor     rax, rdx
        mov     r8, 0xbf58476d1ce4e5b9
        imul    rax, r8
        mov     rdx, rax
        shr     rdx, 27
        xor     rax, rdx
        mov     r8, 0x94d049bb133111eb
        imul    rax, r8
        mov     rdx, rax
        shr     rdx, 31
        xor     rax, rdx
        mov     r8, 0x8000800080008000
        or      rax, r8                     # ensure odd bytes >= 0x80 (zero ASCII runs)
        ret

# scramble_stream(rdi = buf, rsi = len, rdx = seed)
scramble_stream:
        mov     r8, rdx
        xor     r9d, r9d
.Lscr_lp:
        cmp     r9, rsi
        jae     .Lscr_done
        mov     rax, r8
        shl     rax, 13
        xor     r8, rax
        mov     rax, r8
        shr     rax, 7
        xor     r8, rax
        mov     rax, r8
        shl     rax, 17
        xor     r8, rax

        mov     ecx, r9d
        and     ecx, 7
        shl     ecx, 3
        mov     rax, r8
        shr     rax, cl                     # al = keystream byte

        mov     rcx, r8
        shr     rcx, 59                     # cl = bit rotation 0..7

        mov     dl, [rdi+r9]
        rol     dl, cl
        xor     dl, al
        mov     [rdi+r9], dl
        inc     r9
        jmp     .Lscr_lp
.Lscr_done:
        ret

# unscramble_stream(rdi = buf, rsi = len, rdx = seed)
unscramble_stream:
        mov     r8, rdx
        xor     r9d, r9d
.Luscr_lp:
        cmp     r9, rsi
        jae     .Luscr_done
        mov     rax, r8
        shl     rax, 13
        xor     r8, rax
        mov     rax, r8
        shr     rax, 7
        xor     r8, rax
        mov     rax, r8
        shl     rax, 17
        xor     r8, rax

        mov     ecx, r9d
        and     ecx, 7
        shl     ecx, 3
        mov     rax, r8
        shr     rax, cl

        mov     rcx, r8
        shr     rcx, 59

        mov     dl, [rdi+r9]
        xor     dl, al
        ror     dl, cl
        mov     [rdi+r9], dl
        inc     r9
        jmp     .Luscr_lp
.Luscr_done:
        ret

# has_ascii_run4(rsi = buf, rcx = len) -> eax = 1 if >=4 consecutive printable ASCII bytes
has_ascii_run4:
        xor     edx, edx
.Lhar_lp:
        test    rcx, rcx
        jz      .Lhar_no
        movzx   eax, byte ptr [rsi]
        inc     rsi
        dec     rcx
        sub     eax, 0x20
        cmp     eax, 0x5E
        ja      .Lhar_rst
        inc     edx
        cmp     edx, 4
        jae     .Lhar_yes
        jmp     .Lhar_lp
.Lhar_rst:
        xor     edx, edx
        jmp     .Lhar_lp
.Lhar_yes:
        mov     eax, 1
        ret
.Lhar_no:
        xor     eax, eax
        ret



