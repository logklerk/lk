# ---------------------------------------------------------------------
# Fast timestamp conversion helpers (shared by main, lkc, lks)
# ---------------------------------------------------------------------

write_2d_digits:
        cmp     eax, 100
        jb      .Lw2d_ok
        xor     edx, edx
        mov     ecx, 100
        div     ecx
        mov     eax, edx
.Lw2d_ok:
        lea     rcx, [rip+digits2_tab]
        movzx   eax, word ptr [rcx+rax*2]
        mov     [rdi], ax
        add     rdi, 2
        ret

key_to_ts14:
        mov     r8, rax
        shr     rax, 40
        xor     edx, edx
        mov     ecx, 100
        div     ecx
        push    rdx
        call    write_2d_digits
        pop     rax
        call    write_2d_digits
        mov     rax, r8
        shr     rax, 32
        and     eax, 0xFF
        call    write_2d_digits
        mov     rax, r8
        shr     rax, 24
        and     eax, 0xFF
        call    write_2d_digits
        mov     rax, r8
        shr     rax, 16
        and     eax, 0xFF
        call    write_2d_digits
        mov     rax, r8
        shr     rax, 8
        and     eax, 0xFF
        call    write_2d_digits
        mov     rax, r8
        and     eax, 0xFF
        jmp     write_2d_digits

ts14_to_key:
        movzx   eax, byte ptr [rsi]
        sub     eax, '0'
        imul    eax, 1000
        movzx   edx, byte ptr [rsi+1]
        sub     edx, '0'
        imul    edx, 100
        add     eax, edx
        movzx   edx, byte ptr [rsi+2]
        sub     edx, '0'
        imul    edx, 10
        add     eax, edx
        movzx   edx, byte ptr [rsi+3]
        sub     edx, '0'
        add     eax, edx
        shl     rax, 40
        mov     r8, rax

        movzx   eax, byte ptr [rsi+4]
        sub     eax, '0'
        imul    eax, 10
        movzx   edx, byte ptr [rsi+5]
        sub     edx, '0'
        add     eax, edx
        shl     rax, 32
        or      r8, rax

        movzx   eax, byte ptr [rsi+6]
        sub     eax, '0'
        imul    eax, 10
        movzx   edx, byte ptr [rsi+7]
        sub     edx, '0'
        add     eax, edx
        shl     rax, 24
        or      r8, rax

        movzx   eax, byte ptr [rsi+8]
        sub     eax, '0'
        imul    eax, 10
        movzx   edx, byte ptr [rsi+9]
        sub     edx, '0'
        add     eax, edx
        shl     rax, 16
        or      r8, rax

        movzx   eax, byte ptr [rsi+10]
        sub     eax, '0'
        imul    eax, 10
        movzx   edx, byte ptr [rsi+11]
        sub     edx, '0'
        add     eax, edx
        shl     rax, 8
        or      r8, rax

        movzx   eax, byte ptr [rsi+12]
        sub     eax, '0'
        imul    eax, 10
        movzx   edx, byte ptr [rsi+13]
        sub     edx, '0'
        add     eax, edx
        or      rax, r8
        ret

write_dec:
        add     rdi, rcx
        mov     r8, rdi
        mov     r10d, 10
.Lwd_l:
        xor     edx, edx
        div     r10
        add     dl, '0'
        dec     r8
        mov     [r8], dl
        dec     rcx
        jnz     .Lwd_l
        ret

# ---------------------------------------------------------------------
# TZif Local Timezone Loader & fmt_time
# ---------------------------------------------------------------------
tz_load:
        push    rbx
        mov     qword ptr [rip+tz_loaded], 1
        mov     qword ptr [rip+tz_ok], 0
        lea     rdi, [rip+s_tz_eq]
        mov     rsi, [rip+envp_ptr]
        call    getenv
        test    rax, rax
        jz      .Ltz_def
        cmp     byte ptr [rax], ':'
        jne     .Ltz_n1
        inc     rax
.Ltz_n1:
        cmp     byte ptr [rax], 0
        je      .Ltz_def
        mov     rbx, rax
        lea     rdi, [rip+pbuf2]
        cmp     byte ptr [rax], '/'
        je      .Ltz_cat
        lea     rsi, [rip+s_zoneinfo]
        lea     rdx, [rip+pbuf2+PATHMAX-1]
        call    bcopy_z
        test    rax, rax
        jz      .Ltz_out
        mov     rdi, rax
.Ltz_cat:
        mov     rsi, rbx
        lea     rdx, [rip+pbuf2+PATHMAX-1]
        call    bcopy_z
        test    rax, rax
        jz      .Ltz_out
        mov     byte ptr [rax], 0
        lea     rdi, [rip+pbuf2]
        jmp     .Ltz_open
.Ltz_def:
        lea     rdi, [rip+s_localtime]
.Ltz_open:
        mov     eax, SYS_open
        mov     esi, O_RDONLY|O_CLOEXEC
        xor     edx, edx
        syscall
        test    rax, rax
        js      .Ltz_out
        mov     rbx, rax
        xor     r8d, r8d
.Ltz_rd:
        mov     rdx, TZMAX
        sub     rdx, r8
        jz      .Ltz_cl
        lea     rsi, [rip+tzbuf]
        add     rsi, r8
        xor     eax, eax
        mov     rdi, rbx
        syscall
        cmp     rax, EINTR_NEG
        je      .Ltz_rd
        test    rax, rax
        jle     .Ltz_cl
        add     r8, rax
        cmp     rax, rdx
        jae     .Ltz_rd
.Ltz_cl:
        mov     eax, SYS_close
        mov     rdi, rbx
        syscall
        cmp     r8, 44
        jb      .Ltz_out
        lea     rsi, [rip+tzbuf]
        lea     rbx, [rsi+r8]
        cmp     dword ptr [rsi], 0x66695a54
        jne     .Ltz_out
        mov     r9d, 4
        cmp     byte ptr [rsi+4], 0
        je      .Ltz_hdr
        mov     eax, [rsi+32]
        bswap   eax
        lea     rdx, [rax+rax*4]
        mov     eax, [rsi+36]
        bswap   eax
        lea     rax, [rax+rax*2]
        lea     rdx, [rdx+rax*2]
        mov     eax, [rsi+40]
        bswap   eax
        add     rdx, rax
        mov     eax, [rsi+28]
        bswap   eax
        lea     rdx, [rdx+rax*8]
        mov     eax, [rsi+24]
        bswap   eax
        add     rdx, rax
        mov     eax, [rsi+20]
        bswap   eax
        add     rdx, rax
        lea     rsi, [rsi+rdx+44]
        mov     r9d, 8
        lea     rax, [rsi+44]
        cmp     rax, rbx
        ja      .Ltz_out
.Ltz_hdr:
        mov     eax, [rsi+32]
        bswap   eax
        mov     r10, rax
        mov     eax, [rsi+36]
        bswap   eax
        mov     r11, rax
        test    r11, r11
        jz      .Ltz_out
        lea     rdi, [rsi+44]
        mov     rax, r10
        imul    rax, r9
        add     rax, rdi
        mov     rcx, rax
        add     rcx, r10
        lea     rdx, [r11+r11*2]
        lea     rdx, [rcx+rdx*2]
        cmp     rdx, rbx
        ja      .Ltz_out
        mov     [rip+tz_timecnt], r10
        mov     [rip+tz_typecnt], r11
        mov     [rip+tz_tsz], r9
        mov     [rip+tz_times], rdi
        mov     [rip+tz_idx], rax
        mov     [rip+tz_tt], rcx
        mov     qword ptr [rip+tz_ok], 1
.Ltz_out:
        pop     rbx
        ret

tz_offset:
        cmp     qword ptr [rip+tz_loaded], 0
        jne     .Lto_l
        push    rdi
        call    tz_load
        pop     rdi
.Lto_l:
        cmp     qword ptr [rip+tz_ok], 0
        je      .Lto_zero
        mov     rsi, [rip+tz_times]
        mov     rcx, [rip+tz_timecnt]
        xor     edx, edx
        xor     r8d, r8d
.Lto_scan:
        cmp     rdx, rcx
        jae     .Lto_pick
        cmp     qword ptr [rip+tz_tsz], 8
        jne     .Lto_t4
        mov     rax, [rsi+rdx*8]
        bswap   rax
        jmp     .Lto_cmp
.Lto_t4:
        mov     eax, [rsi+rdx*4]
        bswap   eax
        movsxd  rax, eax
.Lto_cmp:
        cmp     rax, rdi
        jg      .Lto_pick
        mov     r9, [rip+tz_idx]
        movzx   r8d, byte ptr [r9+rdx]
        inc     rdx
        jmp     .Lto_scan
.Lto_pick:
        cmp     r8, [rip+tz_typecnt]
        jae     .Lto_zero
        mov     r9, [rip+tz_tt]
        lea     r8, [r8+r8*2]
        mov     eax, [r9+r8*2]
        bswap   eax
        movsxd  rax, eax
        ret
.Lto_zero:
        xor     eax, eax
        ret

fmt_time:
        push    rbx
        push    r12
        push    r13
        push    r14
        push    r15
        sub     rsp, 16
        mov     r12, rdi
        mov     eax, SYS_clock_gettime
        xor     edi, edi
        mov     rsi, rsp
        syscall
        test    rax, rax
        jz      .Lft_have
        mov     qword ptr [rsp], 0
        mov     qword ptr [rsp+8], 0
.Lft_have:
        mov     rbx, [rsp]
        mov     rdi, rbx
        call    tz_offset
        add     rbx, rax
        mov     rax, rbx
        xor     edx, edx
        mov     rcx, 86400
        div     rcx
        mov     r15, rdx
        add     rax, 719468
        xor     edx, edx
        mov     rcx, 146097
        div     rcx
        mov     r8, rax
        mov     r9, rdx
        mov     rax, r9
        xor     edx, edx
        mov     rcx, 1460
        div     rcx
        mov     r10, rax
        mov     rax, r9
        xor     edx, edx
        mov     rcx, 36524
        div     rcx
        mov     r11, rax
        mov     rax, r9
        xor     edx, edx
        mov     rcx, 146096
        div     rcx
        mov     rcx, r9
        sub     rcx, r10
        add     rcx, r11
        sub     rcx, rax
        mov     rax, rcx
        xor     edx, edx
        mov     rcx, 365
        div     rcx
        mov     r10, rax
        imul    r8, r8, 400
        add     r8, r10
        mov     rax, r10
        shr     rax, 2
        mov     rcx, r10
        imul    rcx, rcx, 365
        add     rcx, rax
        mov     rax, r10
        xor     edx, edx
        mov     r11, 100
        div     r11
        sub     rcx, rax
        mov     rax, r9
        sub     rax, rcx
        mov     r9, rax
        lea     rax, [rax+rax*4+2]
        xor     edx, edx
        mov     rcx, 153
        div     rcx
        mov     r10, rax
        imul    rax, rax, 153
        add     rax, 2
        xor     edx, edx
        mov     rcx, 5
        div     rcx
        sub     r9, rax
        inc     r9
        cmp     r10, 10
        jb      .Lft_lt
        sub     r10, 9
        jmp     .Lft_m
.Lft_lt:
        add     r10, 3
.Lft_m:
        cmp     r10, 2
        ja      .Lft_noadj
        inc     r8
.Lft_noadj:
        mov     rbx, r8
        mov     r13, r10
        mov     [rsp], r9
        mov     rdi, r12
        mov     rax, rbx
        mov     ecx, 4
        call    write_dec
        mov     rax, r13
        mov     ecx, 2
        call    write_dec
        mov     rax, [rsp]
        mov     ecx, 2
        call    write_dec
        mov     rax, r15
        xor     edx, edx
        mov     rcx, 3600
        div     rcx
        mov     r15, rdx
        mov     ecx, 2
        call    write_dec
        mov     rax, r15
        xor     edx, edx
        mov     rcx, 60
        div     rcx
        mov     r15, rdx
        mov     ecx, 2
        call    write_dec
        mov     rax, r15
        mov     ecx, 2
        call    write_dec
        add     rsp, 16
        pop     r15
        pop     r14
        pop     r13
        pop     r12
        pop     rbx
        ret


