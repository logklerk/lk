
write_all:
        push    rbx
        push    r12
        push    r13
        mov     ebx, edi
        mov     r12, rsi
        mov     r13, rdx
.Lwa_loop:
        test    r13, r13
        jz      .Lwa_ok
        mov     eax, SYS_write
        mov     edi, ebx
        mov     rsi, r12
        mov     rdx, r13
        syscall
        cmp     rax, EINTR_NEG
        je      .Lwa_loop
        test    rax, rax
        jle     .Lwa_err
        add     r12, rax
        sub     r13, rax
        jmp     .Lwa_loop
.Lwa_ok:
        xor     eax, eax
        jmp     .Lwa_out
.Lwa_err:
        mov     rax, -1
.Lwa_out:
        pop     r13
        pop     r12
        pop     rbx
        ret

strlen:
        xor     eax, eax
.Lsl_l:
        cmp     byte ptr [rdi+rax], 0
        je      .Lsl_d
        inc     rax
        jmp     .Lsl_l
.Lsl_d:
        ret

bcopy_z:
.Lbz_l:
        mov     cl, [rsi]
        test    cl, cl
        jz      .Lbz_d
        cmp     rdi, rdx
        jae     .Lbz_ovf
        mov     [rdi], cl
        inc     rdi
        inc     rsi
        jmp     .Lbz_l
.Lbz_d:
        mov     rax, rdi
        ret
.Lbz_ovf:
        xor     eax, eax
        ret

bcopy_n:
        lea     rax, [rip+newbuf+NEWMAX]
        sub     rax, rdi
        cmp     rcx, rax
        ja      .Lbn_ovf
        rep movsb
        mov     rax, rdi
        ret
.Lbn_ovf:
        xor     eax, eax
        ret

getenv:
.Lge_next:
        mov     r8, [rsi]
        test    r8, r8
        jz      .Lge_none
        add     rsi, 8
        xor     ecx, ecx
.Lge_cmp:
        mov     al, [rdi+rcx]
        test    al, al
        jz      .Lge_found
        cmp     al, [r8+rcx]
        jne     .Lge_next
        inc     rcx
        jmp     .Lge_cmp
.Lge_found:
        lea     rax, [r8+rcx]
        ret
.Lge_none:
        xor     eax, eax
        ret

streq:
        xor     ecx, ecx
.Lse_l:
        mov     al, [rdi+rcx]
        cmp     al, [rsi+rcx]
        jne     .Lse_no
        test    al, al
        jz      .Lse_yes
        inc     rcx
        jmp     .Lse_l
.Lse_yes:
        mov     eax, 1
        ret
.Lse_no:
        xor     eax, eax
        ret

strcmp:
        xor     ecx, ecx
.Lsc_l:
        movzx   eax, byte ptr [rdi+rcx]
        movzx   edx, byte ptr [rsi+rcx]
        cmp     eax, edx
        jne     .Lsc_d
        test    eax, eax
        jz      .Lsc_d
        inc     rcx
        jmp     .Lsc_l
.Lsc_d:
        sub     eax, edx
        ret

starts_with:
        xor     ecx, ecx
.Lsw_l:
        mov     al, [rsi+rcx]
        test    al, al
        jz      .Lsw_yes
        cmp     al, [rdi+rcx]
        jne     .Lsw_no
        inc     rcx
        jmp     .Lsw_l
.Lsw_yes:
        mov     eax, 1
        ret
.Lsw_no:
        xor     eax, eax
        ret

skip_ws:
.Lsk_l:
        mov     al, [rdi]
        cmp     al, ' '
        je      .Lsk_n
        cmp     al, 9
        jne     .Lsk_d
.Lsk_n:
        inc     rdi
        jmp     .Lsk_l
.Lsk_d:
        ret

match_words:
.Lmw_l:
        call    streq
        test    eax, eax
        jnz     .Lmw_r
.Lmw_s:
        cmp     byte ptr [rsi], 0
        je      .Lmw_n
        inc     rsi
        jmp     .Lmw_s
.Lmw_n:
        inc     rsi
        dec     edx
        jnz     .Lmw_l
        xor     eax, eax
.Lmw_r:
        ret

parse_bool:
        lea     rsi, [rip+s_on_true]
        mov     edx, 4
        call    match_words
        test    eax, eax
        jnz     .Lbv_r
        lea     rsi, [rip+s_off_false]
        mov     edx, 4
        call    match_words
        test    eax, eax
        mov     eax, -1
        jz      .Lbv_r
        xor     eax, eax
.Lbv_r:
        ret

tax_lookup:
        push    rbx
        xor     ebx, ebx
.Ltl_loop:
        cmp     rbx, [rip+tax_count]
        jae     .Ltl_none
        lea     r8, [rip+tax_keys]
        mov     rsi, [r8+rbx*8]
        call    streq
        test    eax, eax
        jnz     .Ltl_hit
        inc     rbx
        jmp     .Ltl_loop
.Ltl_hit:
        lea     r8, [rip+tax_vals]
        mov     rax, [r8+rbx*8]
        pop     rbx
        ret
.Ltl_none:
        xor     eax, eax
        pop     rbx
        ret

parse_int:
        xor     eax, eax
        xor     ecx, ecx
        xor     edx, edx
        cmp     byte ptr [rdi], '-'
        jne     .Lpi_plus
        inc     ecx
        inc     rdi
        jmp     .Lpi_d
.Lpi_plus:
        cmp     byte ptr [rdi], '+'
        jne     .Lpi_d
        inc     rdi
.Lpi_d:
        movzx   r8d, byte ptr [rdi]
        sub     r8d, '0'
        cmp     r8d, 9
        ja      .Lpi_end
        cmp     edx, 10
        jae     .Lpi_end
        imul    rax, rax, 10
        add     rax, r8
        inc     edx
        inc     rdi
        jmp     .Lpi_d
.Lpi_end:
        test    ecx, ecx
        jz      .Lpi_ret
        neg     rax
.Lpi_ret:
        ret


