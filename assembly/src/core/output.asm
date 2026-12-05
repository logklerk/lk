# ---------------------------------------------------------------------
# Buffered stdout & colored CSV output
# ---------------------------------------------------------------------
out_flush:
        mov     rdx, [rip+out_pos]
        test    rdx, rdx
        jz      .Lof_d
        mov     qword ptr [rip+out_pos], 0
        mov     rdi, [rip+out_fd]
        lea     rsi, [rip+outbuf]
        call    write_all
.Lof_d:
        ret

out_bytes:
        push    rbx
        push    r12
        mov     rbx, rsi
        mov     r12, rdx
.Lob_l:
        test    r12, r12
        jz      .Lob_d
        mov     rax, [rip+out_pos]
        mov     rcx, OUTSZ
        sub     rcx, rax
        jnz     .Lob_room
        call    out_flush
        jmp     .Lob_l
.Lob_room:
        cmp     rcx, r12
        jbe     .Lob_n
        mov     rcx, r12
.Lob_n:
        lea     rdi, [rip+outbuf]
        add     rdi, rax
        mov     rsi, rbx
        add     rax, rcx
        mov     [rip+out_pos], rax
        sub     r12, rcx
        add     rbx, rcx
        rep movsb
        jmp     .Lob_l
.Lob_d:
        pop     r12
        pop     rbx
        ret

out_cstr:
        mov     rsi, rdi
        call    strlen
        mov     rdx, rax
        jmp     out_bytes

out_ch:
        mov     [rip+chbuf], dil
        lea     rsi, [rip+chbuf]
        mov     edx, 1
        jmp     out_bytes

out_colored:
        push    rbx
        push    r12
        push    r13
        push    r14
        mov     rbx, rsi
        mov     r12, rdx
        lea     rax, [rip+color_sgr]
        mov     r13, [rax+rcx*8]
        xor     r14d, r14d
        test    r12, r12
        jnz     .Loc_nz
        xor     r13d, r13d
        jmp     .Loc_plain
.Loc_nz:
        cmp     qword ptr [rip+pr_dim], 0
        je      .Loc_nd
        lea     rdi, [rip+s_dim]
        call    out_cstr
        mov     r14d, 1
.Loc_nd:
        test    r13, r13
        jz      .Loc_plain
        mov     rdi, r13
        call    out_cstr
.Loc_plain:
        mov     rsi, rbx
        mov     rdx, r12
        call    out_bytes
        or      r13, r14
        jz      .Loc_done
        lea     rdi, [rip+s_reset]
        call    out_cstr
.Loc_done:
        pop     r14
        pop     r13
        pop     r12
        pop     rbx
        ret

# out_col_open(ecx=column 0..3) -> eax = 1 if an SGR sequence was written (0 when colour is off)
out_col_open:
        push    rbx
        push    r12
        mov     ebx, ecx
        xor     r12d, r12d
        cmp     qword ptr [rip+color_on], 0
        je      .Lco_r
        cmp     qword ptr [rip+pr_dim], 0
        je      .Lco_nd
        lea     rdi, [rip+s_dim]
        call    out_cstr
        mov     r12d, 1
.Lco_nd:
        lea     rax, [rip+color_sgr]
        mov     rdi, [rax+rbx*8]
        test    rdi, rdi
        jz      .Lco_r
        call    out_cstr
        mov     r12d, 1
.Lco_r:
        mov     eax, r12d
        pop     r12
        pop     rbx
        ret

out_col_close:                              # edi = flag returned by out_col_open
        test    edi, edi
        jz      .Lcc_r
        lea     rdi, [rip+s_reset]
        jmp     out_cstr
.Lcc_r:
        ret

out_csv_field_colored:
        push    rbx
        push    rbp
        push    r12
        push    r13
        push    r14
        push    r15
        mov     rbx, rsi
        mov     r12d, edx
        mov     r13d, ecx
        mov     r14d, r8d
        xor     r15d, r15d
        xor     ecx, ecx
.Lcfc_scan:
        cmp     rcx, r12
        jae     .Lcfc_chk_col
        mov     al, [rbx+rcx]
        cmp     al, ','
        jne     .Lcfc_s1
        mov     r14d, 1
        jmp     .Lcfc_snxt
.Lcfc_s1:
        cmp     al, '"'
        je      .Lcfc_sp
        cmp     al, 10
        je      .Lcfc_sp
        cmp     al, 13
        jne     .Lcfc_snxt
.Lcfc_sp:
        mov     r14d, 1
        mov     r15d, 1
.Lcfc_snxt:
        inc     rcx
        jmp     .Lcfc_scan

.Lcfc_chk_col:
        xor     ebp, ebp
        cmp     qword ptr [rip+color_on], 0
        je      .Lcfc_qopen
        test    r12, r12
        jz      .Lcfc_qopen
        cmp     qword ptr [rip+pr_dim], 0
        je      .Lcfc_col
        lea     rdi, [rip+s_dim]
        call    out_cstr
        mov     ebp, 1
.Lcfc_col:
        lea     rax, [rip+color_sgr]
        mov     rdi, [rax+r13*8]
        test    rdi, rdi
        jz      .Lcfc_qopen
        call    out_cstr
        mov     ebp, 1

.Lcfc_qopen:
        test    r14d, r14d
        jz      .Lcfc_body
        mov     edi, '"'
        call    out_ch
.Lcfc_body:
        test    r12, r12
        jz      .Lcfc_qclose
        test    r15d, r15d
        jnz     .Lcfc_slow
        mov     rsi, rbx
        mov     rdx, r12
        call    out_bytes
        jmp     .Lcfc_qclose
.Lcfc_slow:
        xor     r13d, r13d
.Lcfc_slp:
        cmp     r13, r12
        jae     .Lcfc_qclose
        movzx   edi, byte ptr [rbx+r13]
        cmp     dil, 10
        je      .Lcfc_space
        cmp     dil, 13
        je      .Lcfc_space
        cmp     dil, '"'
        jne     .Lcfc_put
        push    rdi
        call    out_ch
        pop     rdi
        jmp     .Lcfc_put
.Lcfc_space:
        mov     edi, ' '
.Lcfc_put:
        call    out_ch
        inc     r13
        jmp     .Lcfc_slp

.Lcfc_qclose:
        test    r14d, r14d
        jz      .Lcfc_reset
        mov     edi, '"'
        call    out_ch
.Lcfc_reset:
        test    ebp, ebp
        jz      .Lcfc_ret
        lea     rdi, [rip+s_reset]
        call    out_cstr
.Lcfc_ret:
        pop     r15
        pop     r14
        pop     r13
        pop     r12
        pop     rbp
        pop     rbx
        ret

print_rec_csv:
        push    rbx
        mov     rbx, rdi
        mov     rax, [rbx+MR_TS_KEY]
        lea     rdi, [rip+pr_tsbuf]
        call    key_to_ts14
        cmp     qword ptr [rip+color_on], 0
        je      .Lprc_ts_plain
        lea     rsi, [rip+pr_tsbuf]
        mov     edx, 14
        xor     ecx, ecx
        call    out_colored
        jmp     .Lprc_c1
.Lprc_ts_plain:
        lea     rsi, [rip+pr_tsbuf]
        mov     edx, 14
        call    out_bytes
.Lprc_c1:
        mov     edi, ','
        call    out_ch
        mov     rsi, [rbx+MR_TAG_PTR]
        mov     edx, [rbx+MR_TAG_LEN]
        mov     ecx, 1
        xor     r8d, r8d
        call    out_csv_field_colored
        mov     edi, ','
        call    out_ch
        mov     rsi, [rbx+MR_CTX_PTR]
        mov     edx, [rbx+MR_CTX_LEN]
        mov     ecx, 2
        mov     r8d, 1
        call    out_csv_field_colored
        mov     edi, ','
        call    out_ch
        mov     rsi, [rbx+MR_ACT_PTR]
        mov     edx, [rbx+MR_ACT_LEN]
        mov     ecx, 3
        mov     r8d, 1
        call    out_csv_field_colored
        mov     edi, 10
        call    out_ch
        pop     rbx
        ret

print_row:
        push    rbx
        push    r12
        push    r13
        push    r14
        push    r15
        mov     rbx, rsi
        mov     r12, rdx
        cmp     qword ptr [rip+color_on], 0
        je      .Lpr_plain
        mov     r14, rbx
        xor     r13d, r13d
        lea     r15, [rbx+r12]
.Lpr_seg:
        cmp     r13, 3
        jae     .Lpr_last
        mov     rsi, r14
        xor     edx, edx
.Lpr_scan:
        cmp     rsi, r15
        jae     .Lpr_fend
        mov     al, [rsi]
        cmp     al, '"'
        jne     .Lpr_nq
        xor     edx, 1
        jmp     .Lpr_nx
.Lpr_nq:
        cmp     al, ','
        jne     .Lpr_nx
        test    edx, edx
        jz      .Lpr_fend
.Lpr_nx:
        inc     rsi
        jmp     .Lpr_scan
.Lpr_fend:
        mov     [rip+pr_fend], rsi
        mov     rdx, rsi
        mov     rsi, r14
        sub     rdx, rsi
        mov     ecx, r13d
        call    out_colored
        mov     rsi, [rip+pr_fend]
        cmp     rsi, r15
        jae     .Lpr_nl
        mov     edi, ','
        call    out_ch
        mov     r14, [rip+pr_fend]
        inc     r14
        inc     r13
        jmp     .Lpr_seg
.Lpr_last:
        mov     rsi, r14
        mov     rdx, r15
        sub     rdx, rsi
        mov     ecx, 3
        call    out_colored
        jmp     .Lpr_nl
.Lpr_plain:
        mov     rsi, rbx
        mov     rdx, r12
        call    out_bytes
.Lpr_nl:
        mov     edi, 10
        call    out_ch
        pop     r15
        pop     r14
        pop     r13
        pop     r12
        pop     rbx
        ret

csv_field:
        lea     r9, [rsi+rcx]
        mov     r8, rsi
        xor     r11d, r11d
.Lcf_scan:
        cmp     r8, r9
        jae     .Lcf_go
        mov     r10b, [r8]
        inc     r8
        cmp     r10b, ','
        je      .Lcf_q
        cmp     r10b, '"'
        jne     .Lcf_scan
.Lcf_q:
        mov     r11d, 1
.Lcf_go:
        test    r11d, r11d
        jz      .Lcf_copy
        lea     rax, [rdi+1]
        cmp     rax, rdx
        jae     .Lcf_ovf
        mov     byte ptr [rdi], '"'
        inc     rdi
.Lcf_copy:
        cmp     rsi, r9
        jae     .Lcf_end
        lea     rax, [rdi+3]
        cmp     rax, rdx
        ja      .Lcf_ovf
        mov     r10b, [rsi]
        inc     rsi
        cmp     r10b, 10
        je      .Lcf_sp
        cmp     r10b, 13
        je      .Lcf_sp
        cmp     r10b, '"'
        jne     .Lcf_put
        mov     byte ptr [rdi], '"'
        inc     rdi
        jmp     .Lcf_put
.Lcf_sp:
        mov     r10b, ' '
.Lcf_put:
        mov     [rdi], r10b
        inc     rdi
        jmp     .Lcf_copy
.Lcf_end:
        test    r11d, r11d
        jz      .Lcf_done
        cmp     rdi, rdx
        jae     .Lcf_ovf
        mov     byte ptr [rdi], '"'
        inc     rdi
.Lcf_done:
        mov     rax, rdi
        ret
.Lcf_ovf:
        xor     eax, eax
        ret

csv_qfield:
        lea     r9, [rsi+rcx]
        mov     r11d, 1
        jmp     .Lcf_go


