# ---------------------------------------------------------------------
# show_tail(edi=1 => print "logged into <file>" first)
# Reads LOGKLERK\x02 pure-binary .logk via mmap OR .csv via pread64.
# ---------------------------------------------------------------------
show_tail:
        push    rbx
        push    rbp
        push    r12
        push    r13
        push    r14
        push    r15
        mov     r15d, edi
        cmp     qword ptr [rip+tail_lines], 0
        je      .Lst_ret
        cmp     byte ptr [rip+curname], 0
        je      .Lst_ret
        lea     rdi, [rip+pathbuf]
        add     rdi, [rip+dir_len]
        lea     rsi, [rip+curname]
        lea     rdx, [rip+pathbuf+PATHMAX-1]
        call    bcopy_z
        test    rax, rax
        jz      .Lst_ret
        mov     byte ptr [rax], 0
        test    r15d, r15d
        jz      .Lst_open
        lea     rdi, [rip+s_loggedinto]
        call    out_cstr
        lea     rdi, [rip+pathbuf]
        call    out_cstr
        mov     edi, 10
        call    out_ch
.Lst_open:
        cmp     qword ptr [rip+sess_mode], 3
        je      .Lst_v4
        cmp     qword ptr [rip+sess_mode], 0
        jne     .Lst_csv_open

        # --- Binary LOGKLERK v2 (.logk) tail via mmap ---
        mov     eax, SYS_open
        lea     rdi, [rip+pathbuf]
        mov     esi, O_RDONLY|O_CLOEXEC|O_NOFOLLOW
        xor     edx, edx
        syscall
        test    rax, rax
        js      .Lst_flush
        mov     rbx, rax
        mov     eax, SYS_fstat
        mov     rdi, rbx
        lea     rsi, [rip+main_stat]
        syscall
        test    rax, rax
        js      .Lst_closeflush
        mov     r12, [rip+main_stat+48]     # st_size
        cmp     r12, LOGK_HDR_SZ
        jb      .Lst_closeflush
        mov     eax, SYS_mmap
        xor     edi, edi
        mov     rsi, r12
        mov     edx, PROT_READ
        mov     r10d, MAP_PRIVATE
        mov     r8, rbx
        xor     r9d, r9d
        syscall
        push    rax
        mov     eax, SYS_close
        mov     rdi, rbx
        syscall
        pop     rbx                         # map_ptr
        cmp     rbx, -4095
        jae     .Lst_flush

        # Verify LOGKLERK\x02\x00 & codec == 2
        mov     rax, [rbx]
        cmp     rax, [rip+logk_magic_v2]
        jne     .Lst_unmap
        movzx   eax, word ptr [rbx+LOGK_OFF_VER]
        cmp     ax, [rip+logk_magic_v2+8]
        jne     .Lst_unmap
        cmp     dword ptr [rbx+LOGK_OFF_CODEC], 2
        jne     .Lst_unmap

        mov     rax, [rbx+LOGK_OFF_DATA_OFF]
        cmp     rax, LOGK_HDR_SZ
        jb      .Lst_unmap
        cmp     rax, r12
        ja      .Lst_unmap
        lea     r13, [rbx+rax]              # cur record ptr
        lea     r14, [rbx+r12]              # file end ptr
        xor     ebp, ebp                    # total walked
        lea     r15, [rip+tl_s]
.Lst_ma_lp:
        lea     rax, [r13+16]
        cmp     rax, r14
        ja      .Lst_ma_pr
        movzx   r8d, word ptr [r13+8]       # body_aligned_len
        cmp     r8d, 16
        jb      .Lst_ma_pr
        test    r8d, 7
        jnz     .Lst_ma_pr
        lea     rax, [r13+16]
        add     rax, r8
        cmp     rax, r14
        ja      .Lst_ma_pr
        mov     rcx, rbp
        and     ecx, 15
        mov     [r15+rcx*8], r13
        inc     rbp
        add     r13, 16
        add     r13, r8
        jmp     .Lst_ma_lp
.Lst_ma_pr:
        mov     rcx, [rip+tail_lines]
        cmp     rbp, rcx
        cmovb   rcx, rbp                    # K = min(total, tail_lines)
        test    rcx, rcx
        jz      .Lst_unmap
        mov     r13, rbp
        sub     r13, rcx                    # start index = total - K
.Lst_ma_plp:
        cmp     r13, rbp
        jae     .Lst_unmap
        mov     rax, r13
        and     eax, 15
        mov     r14, [r15+rax*8]            # record ptr
        lea     rax, [rbp-1]
        cmp     r13, rax
        je      .Lst_ma_new
        lea     rdi, [rip+s_pfx_old]
        mov     rax, [rip+cfg_dimhist]
        mov     [rip+pr_dim], rax
        jmp     .Lst_ma_go
.Lst_ma_new:
        lea     rdi, [rip+s_pfx_new]
        mov     qword ptr [rip+pr_dim], 0
.Lst_ma_go:
        call    out_cstr

        mov     rdi, r14
        call    decode_logk2_rec
        test    eax, eax
        jnz     .Lst_ma_skip
        lea     rdi, [rip+tail_rec]
        call    print_rec_csv
.Lst_ma_skip:
        mov     qword ptr [rip+pr_dim], 0
        inc     r13
        jmp     .Lst_ma_plp

.Lst_unmap:
        mov     eax, SYS_munmap
        mov     rdi, rbx
        mov     rsi, r12
        syscall
        jmp     .Lst_flush

        # --- LOGK v4 tail ---
.Lst_v4:
        call    v4_tail
        jmp     .Lst_flush

        # --- CSV tail path (legacy LK_DEFAULT_EXTENSION="csv") ---
.Lst_csv_open:
        mov     eax, SYS_open
        lea     rdi, [rip+pathbuf]
        mov     esi, O_RDONLY|O_CLOEXEC|O_NOFOLLOW
        xor     edx, edx
        syscall
        test    rax, rax
        js      .Lst_flush
        mov     rbx, rax
        mov     eax, SYS_lseek
        mov     rdi, rbx
        xor     esi, esi
        mov     edx, 2
        syscall
        test    rax, rax
        js      .Lst_closeflush
        mov     r12, rax
        xor     r13d, r13d
        cmp     r12, TAILWIN
        jbe     .Lst_seek
        mov     r13, r12
        sub     r13, TAILWIN
.Lst_seek:
        xor     r14d, r14d
.Lst_rd:
        mov     rdx, r12
        sub     rdx, r13
        sub     rdx, r14
        jbe     .Lst_rdd
        lea     rsi, [rip+tailbuf]
        add     rsi, r14
        mov     r10, r13
        add     r10, r14
        mov     eax, SYS_pread64
        mov     rdi, rbx
        syscall
        cmp     rax, EINTR_NEG
        je      .Lst_rd
        test    rax, rax
        jle     .Lst_rdd
        add     r14, rax
        jmp     .Lst_rd
.Lst_rdd:
        mov     eax, SYS_close
        mov     rdi, rbx
        syscall
        xor     r10d, r10d
        lea     rsi, [rip+tailbuf]
        test    r13, r13
        jz      .Lst_p0ok
        xor     ecx, ecx
.Lst_fnl:
        cmp     rcx, r14
        jae     .Lst_flush
        cmp     byte ptr [rsi+rcx], 10
        je      .Lst_fnl2
        inc     rcx
        jmp     .Lst_fnl
.Lst_fnl2:
        lea     r10, [rcx+1]
.Lst_p0ok:
        mov     r8, r14
        cmp     r8, r10
        jbe     .Lst_flush
        cmp     byte ptr [rsi+r8-1], 10
        jne     .Lst_col0
        dec     r8
.Lst_col0:
        xor     r11d, r11d
.Lst_cl:
        cmp     r11, [rip+tail_lines]
        jae     .Lst_print
        cmp     r8, r10
        jbe     .Lst_print
        mov     r9, r8
.Lst_sb:
        cmp     r9, r10
        jbe     .Lst_sbd
        cmp     byte ptr [rsi+r9-1], 10
        je      .Lst_sbd
        dec     r9
        jmp     .Lst_sb
.Lst_sbd:
        cmp     r9, r8
        jae     .Lst_skipe
        lea     rax, [rip+tl_s]
        mov     [rax+r11*8], r9
        lea     rax, [rip+tl_e]
        mov     [rax+r11*8], r8
        inc     r11
.Lst_skipe:
        cmp     r9, r10
        jbe     .Lst_print
        lea     r8, [r9-1]
        jmp     .Lst_cl
.Lst_print:
        mov     r12, r11
.Lst_pl:
        test    r12, r12
        jz      .Lst_flush
        dec     r12
        lea     rax, [rip+tl_s]
        mov     rsi, [rax+r12*8]
        lea     rax, [rip+tl_e]
        mov     rdx, [rax+r12*8]
        sub     rdx, rsi
        lea     rcx, [rip+tailbuf]
        add     rsi, rcx
        cmp     qword ptr [rip+sess_mode], 2
        je      .Lst_mdchk
        movzx   eax, byte ptr [rsi]         # csv: data rows start with a digit
        sub     eax, '0'
        cmp     eax, 9
        ja      .Lst_pl
        jmp     .Lst_okline
.Lst_mdchk:                                 # md: "        - HH:MM:SS - ..."
        cmp     rdx, 21
        jb      .Lst_pl
        mov     rax, 0x2020202020202020
        cmp     [rsi], rax
        jne     .Lst_pl
        cmp     word ptr [rsi+8], 0x202d    # "- "
        jne     .Lst_pl
        movzx   eax, byte ptr [rsi+10]
        sub     eax, '0'
        cmp     eax, 9
        ja      .Lst_pl
.Lst_okline:
        mov     rbx, rsi
        mov     r13, rdx
        test    r12, r12
        jnz     .Lst_old
        lea     rdi, [rip+s_pfx_new]
        mov     qword ptr [rip+pr_dim], 0
        jmp     .Lst_pp
.Lst_old:
        lea     rdi, [rip+s_pfx_old]
        mov     rax, [rip+cfg_dimhist]
        mov     [rip+pr_dim], rax
.Lst_pp:
        call    out_cstr
        mov     rsi, rbx
        mov     rdx, r13
        cmp     qword ptr [rip+sess_mode], 2
        je      .Lst_pmd
        call    print_row
        jmp     .Lst_pdone
.Lst_pmd:
        add     rsi, 10                     # drop the outline indent
        sub     rdx, 10
        mov     ecx, 3
        call    out_colored
        mov     edi, 10
        call    out_ch
.Lst_pdone:
        mov     qword ptr [rip+pr_dim], 0
        jmp     .Lst_pl
.Lst_closeflush:
        mov     eax, SYS_close
        mov     rdi, rbx
        syscall
.Lst_flush:
        call    out_flush
.Lst_ret:
        pop     r15
        pop     r14
        pop     r13
        pop     r12
        pop     rbp
        pop     rbx
        ret


# ---------------------------------------------------------------------
# decode_logk2_rec(rdi = record ptr in a mapped LOGKLERK v2 file)
#   -> eax 0 ok / -1 bad; fills tail_rec (strings unpacked into entrybuf)
# ---------------------------------------------------------------------
decode_logk2_rec:
        push    rbx
        push    r12
        push    r13
        push    r14
        mov     rbx, rdi
        movzx   ecx, word ptr [rbx+8]
        add     ecx, 6
        lea     rsi, [rbx+10]
        lea     rdi, [rip+newbuf]
        rep movsb
        lea     rdi, [rip+newbuf]
        movzx   esi, word ptr [rbx+8]
        add     esi, 6
        mov     rdx, [rbx]
        call    unscramble_stream
        lea     r12, [rip+newbuf]
        cmp     word ptr [r12], 0xA5C3
        jne     .Ldr_bad
        cmp     word ptr [r12+4], 0x965A
        jne     .Ldr_bad
        movzx   eax, word ptr [r12+14]
        movzx   ecx, word ptr [r12+16]
        add     eax, ecx
        mov     ecx, [r12+18]
        add     rax, rcx
        add     rax, 22
        movzx   ecx, word ptr [rbx+8]
        add     ecx, 6
        cmp     rax, rcx                    # strings must fit the whitened block
        ja      .Ldr_bad
        lea     r13, [rip+tail_rec]
        mov     rax, [r12+6]
        mov     [r13+MR_TS_KEY], rax
        lea     r14, [rip+entrybuf]
        lea     rsi, [r12+22]               # tags
        movzx   ecx, word ptr [r12+14]
        mov     rdi, r14
        lea     rdx, [rip+entrybuf+ENTRYMAX-8]
        call    unpack_str_6bit
        test    rax, rax
        js      .Ldr_bad
        mov     [r13+MR_TAG_PTR], r14
        mov     [r13+MR_TAG_LEN], eax
        add     r14, rax
        inc     r14
        movzx   eax, word ptr [r12+14]      # context
        lea     rsi, [r12+22+rax]
        movzx   ecx, word ptr [r12+16]
        mov     rdi, r14
        lea     rdx, [rip+entrybuf+ENTRYMAX-8]
        call    unpack_str_6bit
        test    rax, rax
        js      .Ldr_bad
        mov     [r13+MR_CTX_PTR], r14
        mov     [r13+MR_CTX_LEN], eax
        add     r14, rax
        inc     r14
        movzx   eax, word ptr [r12+14]      # activity
        movzx   ecx, word ptr [r12+16]
        add     eax, ecx
        lea     rsi, [r12+22+rax]
        mov     ecx, [r12+18]
        mov     rdi, r14
        lea     rdx, [rip+entrybuf+ENTRYMAX-8]
        call    unpack_str_6bit
        test    rax, rax
        js      .Ldr_bad
        mov     [r13+MR_ACT_PTR], r14
        mov     [r13+MR_ACT_LEN], eax
        xor     eax, eax
        jmp     .Ldr_ret
.Ldr_bad:
        mov     eax, -1
.Ldr_ret:
        pop     r14
        pop     r13
        pop     r12
        pop     rbx
        ret



# ---------------------------------------------------------------------
# v4_tail(): last tail_lines rows (max 16) of the open v4 session file
# ---------------------------------------------------------------------
        .equ V4T_SLOT, 8192
        .section .bss
        .balign 16
v4t_ring:       .skip 16*V4T_SLOT
v4t_n:          .skip 8
        .text
v4_tail:
        push    rbx
        push    rbp
        push    r12
        push    r13
        push    r14
        push    r15
        mov     eax, SYS_open
        lea     rdi, [rip+pathbuf]
        mov     esi, O_RDONLY|O_CLOEXEC|O_NOFOLLOW
        xor     edx, edx
        syscall
        test    rax, rax
        js      .Lv4t_ret
        mov     rbx, rax
        mov     eax, SYS_fstat
        mov     rdi, rbx
        lea     rsi, [rip+main_stat]
        syscall
        test    rax, rax
        js      .Lv4t_close
        mov     r12, [rip+main_stat+48]     # st_size
        cmp     r12, V4_HDR_SZ
        jb      .Lv4t_close
        mov     eax, SYS_mmap
        xor     edi, edi
        mov     rsi, r12
        mov     edx, PROT_READ
        mov     r10d, MAP_PRIVATE
        mov     r8, rbx
        xor     r9d, r9d
        syscall
        push    rax
        mov     eax, SYS_close
        mov     rdi, rbx
        syscall
        pop     rbx                         # map ptr
        cmp     rbx, -4095
        jae     .Lv4t_ret
        mov     qword ptr [rip+v4t_n], 0
        mov     rdi, rbx
        mov     rsi, r12
        lea     rdx, [rip+v4_tail_cb]
        call    v4_walk
        mov     rbp, [rip+v4t_n]
        mov     rcx, [rip+tail_lines]
        cmp     rcx, 16
        jbe     .Lv4t_k1
        mov     ecx, 16
.Lv4t_k1:
        cmp     rbp, rcx
        cmovb   rcx, rbp
        mov     r13, rbp
        sub     r13, rcx                    # first index to print
.Lv4t_pl:
        cmp     r13, rbp
        jae     .Lv4t_unmap
        mov     rax, r13
        and     eax, 15
        imul    rax, rax, V4T_SLOT
        lea     r14, [rip+v4t_ring]
        add     r14, rax                    # slot
        lea     rax, [rbp-1]
        cmp     r13, rax
        je      .Lv4t_new
        lea     rdi, [rip+s_pfx_old]
        mov     rax, [rip+cfg_dimhist]
        mov     [rip+pr_dim], rax
        jmp     .Lv4t_go
.Lv4t_new:
        lea     rdi, [rip+s_pfx_new]
        mov     qword ptr [rip+pr_dim], 0
.Lv4t_go:
        call    out_cstr
        lea     rdi, [rip+tail_rec]
        mov     rax, [r14]
        mov     [rdi+MR_TS_KEY], rax
        mov     eax, [r14+8]                # tag len
        mov     ecx, [r14+12]               # ctx len
        mov     edx, [r14+16]               # act len
        mov     [rdi+MR_TAG_LEN], eax
        mov     [rdi+MR_CTX_LEN], ecx
        mov     [rdi+MR_ACT_LEN], edx
        lea     rsi, [r14+24]
        mov     [rdi+MR_TAG_PTR], rsi
        lea     rsi, [rsi+rax+1]
        mov     [rdi+MR_CTX_PTR], rsi
        lea     rsi, [rsi+rcx+1]
        mov     [rdi+MR_ACT_PTR], rsi
        mov     dword ptr [rdi+MR_FLAGS], 0
        call    print_rec_csv
        mov     qword ptr [rip+pr_dim], 0
        inc     r13
        jmp     .Lv4t_pl
.Lv4t_unmap:
        mov     eax, SYS_munmap
        mov     rdi, rbx
        mov     rsi, r12
        syscall
        jmp     .Lv4t_ret
.Lv4t_close:
        mov     eax, SYS_close
        mov     rdi, rbx
        syscall
.Lv4t_ret:
        pop     r15
        pop     r14
        pop     r13
        pop     r12
        pop     rbp
        pop     rbx
        ret

# v4_tail_cb(rdi=&v4_row): copy the row into ring slot (n & 15). Preserves callee-saved regs.
v4_tail_cb:
        mov     rax, [rip+v4t_n]
        inc     qword ptr [rip+v4t_n]
        and     eax, 15
        imul    rax, rax, V4T_SLOT
        lea     rdx, [rip+v4t_ring]
        add     rdx, rax                    # slot
        mov     rax, [rdi]
        mov     [rdx], rax
        mov     rcx, [rdi+16]
        cmp     rcx, 255
        jbe     .Lv4tc_t
        mov     ecx, 255
.Lv4tc_t:
        mov     [rdx+8], ecx
        mov     r8, [rdi+32]
        cmp     r8, 1024
        jbe     .Lv4tc_c
        mov     r8d, 1024
.Lv4tc_c:
        mov     [rdx+12], r8d
        mov     r9, [rdi+48]
        cmp     r9, V4T_SLOT-24-255-1024-8
        jbe     .Lv4tc_a
        mov     r9d, V4T_SLOT-24-255-1024-8
.Lv4tc_a:
        mov     [rdx+16], r9d
        mov     r10, rdi
        lea     rdi, [rdx+24]
        mov     rsi, [r10+8]
        rep movsb                           # tag (rcx)
        mov     byte ptr [rdi], 0
        inc     rdi
        mov     rsi, [r10+24]
        mov     rcx, r8
        rep movsb                           # ctx
        mov     byte ptr [rdi], 0
        inc     rdi
        mov     rsi, [r10+40]
        mov     rcx, r9
        rep movsb                           # act
        mov     byte ptr [rdi], 0
        xor     eax, eax
        ret

