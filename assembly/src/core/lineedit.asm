# ============================================================================
# Interactive Line Editor (Zero-Dependency termios for Linux/macOS/BSD)
#
# Provides Bash/Readline-style cursor movement and command history inside LKI:
#   - Up / Down arrows           : cycle through session command history
#   - Left / Right arrows        : move cursor by one Unicode character
#   - Ctrl+Left / Ctrl+Right     : jump backward / forward by one word
#   - Alt+B / Alt+F              : jump backward / forward by one word
#   - Home / Ctrl+A              : move cursor to start of input
#   - End / Ctrl+E               : move cursor to end of input
#   - Ctrl+U                     : delete from cursor to start (or clear line)
#   - Ctrl+K                     : delete from cursor to end of line
#   - Ctrl+W                     : delete previous word
#   - Backspace / Delete         : delete character before / at cursor
#   - Ctrl+L                     : clear screen and redraw header
#   - Ctrl+C                     : cancel current input buffer
#   - Ctrl+D                     : exit LKI when buffer is empty
#
# Raw mode is held only while a line is being read; the saved termios is
# restored before returning so child processes always see a cooked tty.
# Contract = read_line: rax = length (linebuf NUL-terminated) or -1 on EOF.
# Redraw is multi-row aware: the terminal width is read with TIOCGWINSZ, the row the
# cursor sits on is tracked (le_row), and every repaint first climbs back to the first
# row of the input, rewrites prompt + buffer, clears to the end of the screen (ESC[J)
# and then places the cursor.  Lines longer than the terminal width therefore no
# longer leave stale copies of themselves behind.  Every code point counts as one
# column (wide CJK / emoji glyphs are not special-cased).
# ============================================================================
le_raw_on:
        mov     eax, SYS_ioctl
        xor     edi, edi
        mov     esi, 0x5401                 # TCGETS
        lea     rdx, [rip+le_tio0]
        syscall
        test    rax, rax
        jnz     .Lro_ret
        lea     rsi, [rip+le_tio0]
        lea     rdi, [rip+le_tio1]
        mov     ecx, 64
        rep movsb
        lea     rdi, [rip+le_tio1]
        and     dword ptr [rdi], ~0x5C0     # -INLCR -IGNCR -ICRNL -IXON
        and     dword ptr [rdi+12], ~0x800B # -ISIG -ICANON -ECHO -IEXTEN
        mov     byte ptr [rdi+22], 0        # VTIME
        mov     byte ptr [rdi+23], 1        # VMIN
        mov     eax, SYS_ioctl
        xor     edi, edi
        mov     esi, 0x5402                 # TCSETS
        lea     rdx, [rip+le_tio1]
        syscall
.Lro_ret:
        ret

le_raw_off:
        mov     eax, SYS_ioctl
        xor     edi, edi
        mov     esi, 0x5402
        lea     rdx, [rip+le_tio0]
        syscall
        ret

le_avail:                                   # eax = 1 if unread input is buffered
        xor     eax, eax
        mov     rcx, [rip+in_pos]
        cmp     rcx, [rip+in_len]
        setb    al
        ret

le_wmod:                                    # eax = 1 if CSI modifier (r12d) is Alt/Ctrl
        mov     eax, 1
        cmp     r12d, 3
        je      .Lwm_r
        cmp     r12d, 5
        je      .Lwm_r
        cmp     r12d, 7
        je      .Lwm_r
        xor     eax, eax
.Lwm_r:
        ret

read_line_edit:
        push    rbx
        push    r12
        push    r13
        call    le_raw_on
        test    rax, rax
        jz      .Lle_ok
        pop     r13
        pop     r12
        pop     rbx
        jmp     read_line_plain
.Lle_ok:
        mov     qword ptr [rip+line_trunc], 0
        mov     qword ptr [rip+le_len], 0
        mov     qword ptr [rip+le_cur], 0
        mov     qword ptr [rip+le_nav], 0
        mov     qword ptr [rip+le_row], 0
        call    le_getw
.Lle_next:
        call    getc
        cmp     eax, -1
        je      .Lle_eof
        cmp     eax, 13
        je      .Lle_cr
        cmp     eax, 10
        je      .Lle_enter
        cmp     eax, 27
        je      .Lle_esc
        cmp     eax, 127
        je      .Lle_a_bs
        cmp     eax, 32
        jb      .Lle_ctrl
        mov     edi, eax
        call    le_insert
        jmp     .Lle_next

.Lle_ctrl:
        cmp     eax, 8
        je      .Lle_a_bs
        cmp     eax, 1
        je      .Lle_a_home
        cmp     eax, 2
        je      .Lle_a_left
        cmp     eax, 3
        je      .Lle_cancel
        cmp     eax, 4
        je      .Lle_ctrld
        cmp     eax, 5
        je      .Lle_a_end
        cmp     eax, 6
        je      .Lle_a_right
        cmp     eax, 11
        je      .Lle_a_keol
        cmp     eax, 12
        je      .Lle_cls
        cmp     eax, 14
        je      .Lle_a_down
        cmp     eax, 16
        je      .Lle_a_up
        cmp     eax, 21
        je      .Lle_a_kbol
        cmp     eax, 23
        je      .Lle_a_kword
        jmp     .Lle_next

.Lle_a_up:      call le_hist_up
                jmp  .Lle_next
.Lle_a_down:    call le_hist_down
                jmp  .Lle_next
.Lle_a_left:    call le_left
                jmp  .Lle_next
.Lle_a_right:   call le_right
                jmp  .Lle_next
.Lle_a_wleft:   call le_wleft
                jmp  .Lle_next
.Lle_a_wright:  call le_wright
                jmp  .Lle_next
.Lle_a_home:    call le_home
                jmp  .Lle_next
.Lle_a_end:     call le_end
                jmp  .Lle_next
.Lle_a_bs:      call le_bksp
                jmp  .Lle_next
.Lle_a_del:     call le_del
                jmp  .Lle_next
.Lle_a_kbol:    call le_kill_bol
                jmp  .Lle_next
.Lle_a_keol:    call le_kill_eol
                jmp  .Lle_next
.Lle_a_kword:   call le_kill_word
                jmp  .Lle_next

.Lle_cls:
        call    do_clear
        mov     qword ptr [rip+le_row], 0
        call    le_redraw
        jmp     .Lle_next

.Lle_ctrld:
        cmp     qword ptr [rip+le_len], 0
        jne     .Lle_a_del
.Lle_eof:
        cmp     qword ptr [rip+le_len], 0
        jne     .Lle_enter
        call    le_raw_off
        mov     rax, -1
        jmp     .Lle_ret

.Lle_cancel:
        lea     rsi, [rip+s_le_cc]
        mov     edx, 3
        call    out_bytes
        mov     qword ptr [rip+le_len], 0
        mov     qword ptr [rip+le_cur], 0
        mov     qword ptr [rip+le_nav], 0
        mov     qword ptr [rip+le_row], 0
        call    le_redraw
        jmp     .Lle_next

.Lle_cr:                                    # swallow the LF of a pasted CRLF
        call    le_avail
        test    eax, eax
        jz      .Lle_enter
        lea     rdx, [rip+inbuf]
        mov     rax, [rip+in_pos]
        cmp     byte ptr [rdx+rax], 10
        jne     .Lle_enter
        inc     qword ptr [rip+in_pos]
.Lle_enter:
        mov     rcx, [rip+le_len]
        lea     rdx, [rip+linebuf]
        mov     byte ptr [rdx+rcx], 0
        call    le_hist_add
        mov     rax, [rip+le_len]
        cmp     [rip+le_cur], rax
        je      .Lle_atend
        mov     [rip+le_cur], rax           # park the cursor after the text first
        call    le_redraw
.Lle_atend:
        mov     rax, [rip+le_len]
        test    rax, rax
        jz      .Lle_nl
        mov     rdi, rax
        call    le_cols
        xor     edx, edx
        div     qword ptr [rip+le_w]
        test    rdx, rdx
        jz      .Lle_nonl                   # exactly full row: cursor is already on a fresh row
.Lle_nl:
        mov     edi, 10
        call    out_ch
.Lle_nonl:
        call    out_flush
        call    le_raw_off
        mov     rax, [rip+le_len]
.Lle_ret:
        pop     r13
        pop     r12
        pop     rbx
        ret

# ---- escape sequences: ESC [ p1 ; p2 final | ESC O final | ESC b/f ----
.Lle_esc:
        call    le_avail
        test    eax, eax
        jz      .Lle_next                   # lone ESC: ignore
        call    getc
        cmp     eax, '['
        je      .Lle_csi
        cmp     eax, 'O'
        je      .Lle_ss3
        cmp     eax, 'b'
        je      .Lle_a_wleft
        cmp     eax, 'f'
        je      .Lle_a_wright
        cmp     eax, 127
        je      .Lle_a_kword                # Alt+Backspace
        jmp     .Lle_next
.Lle_ss3:
        call    le_avail
        test    eax, eax
        jz      .Lle_next
        call    getc
        xor     ebx, ebx
        xor     r12d, r12d
        jmp     .Lle_fin
.Lle_csi:
        xor     ebx, ebx                    # p1
        xor     r12d, r12d                  # p2 (modifier)
        xor     r13d, r13d                  # param index
.Lle_cl:
        call    le_avail
        test    eax, eax
        jz      .Lle_next
        call    getc
        cmp     eax, '0'
        jb      .Lle_fin
        cmp     eax, '9'
        ja      .Lle_cs
        sub     eax, '0'
        test    r13d, r13d
        jnz     .Lle_p2
        imul    ebx, ebx, 10
        add     ebx, eax
        jmp     .Lle_cl
.Lle_p2:
        imul    r12d, r12d, 10
        add     r12d, eax
        jmp     .Lle_cl
.Lle_cs:
        cmp     eax, ';'
        jne     .Lle_fin
        mov     r13d, 1
        jmp     .Lle_cl
.Lle_fin:                                   # eax = final byte
        cmp     eax, 'A'
        je      .Lle_a_up
        cmp     eax, 'B'
        je      .Lle_a_down
        cmp     eax, 'C'
        je      .Lle_fr
        cmp     eax, 'D'
        je      .Lle_fl
        cmp     eax, 'H'
        je      .Lle_a_home
        cmp     eax, 'F'
        je      .Lle_a_end
        cmp     eax, 'c'
        je      .Lle_a_wright               # rxvt Ctrl+Right
        cmp     eax, 'd'
        je      .Lle_a_wleft                # rxvt Ctrl+Left
        cmp     eax, '~'
        jne     .Lle_next
        cmp     ebx, 3
        je      .Lle_a_del
        cmp     ebx, 1
        je      .Lle_a_home
        cmp     ebx, 7
        je      .Lle_a_home
        cmp     ebx, 4
        je      .Lle_a_end
        cmp     ebx, 8
        je      .Lle_a_end
        jmp     .Lle_next
.Lle_fr:
        call    le_wmod
        test    eax, eax
        jnz     .Lle_a_wright
        jmp     .Lle_a_right
.Lle_fl:
        call    le_wmod
        test    eax, eax
        jnz     .Lle_a_wleft
        jmp     .Lle_a_left

# ---- buffer primitives (rdi/rsi/rax/rcx/rdx/r8/r9 only) ----
le_insert:                                  # edi = byte
        mov     rax, [rip+le_len]
        cmp     rax, LINEMAX
        jae     .Lli_full
        mov     rcx, [rip+le_cur]
        lea     rsi, [rip+linebuf]
        mov     rdx, rax
.Lli_sh:
        cmp     rdx, rcx
        jbe     .Lli_put
        mov     r8b, [rsi+rdx-1]
        mov     [rsi+rdx], r8b
        dec     rdx
        jmp     .Lli_sh
.Lli_put:
        mov     [rsi+rcx], dil
        inc     rax
        mov     [rip+le_len], rax
        inc     rcx
        mov     [rip+le_cur], rcx
        cmp     rcx, rax
        jne     .Lli_mid
        call    out_ch                      # append: echo the byte only
        call    le_tail_done                # eax = 1 when the last code point is complete
        test    eax, eax
        jz      out_flush
        call    le_post_append              # wrap bookkeeping (flushes)
        ret
.Lli_mid:
        mov     rax, [rip+in_pos]           # mid-UTF-8: defer repaint
        cmp     rax, [rip+in_len]
        jae     le_redraw
        lea     rdx, [rip+inbuf]
        movzx   eax, byte ptr [rdx+rax]
        and     eax, 0xC0
        cmp     eax, 0x80
        jne     le_redraw
        ret
.Lli_full:
        mov     qword ptr [rip+line_trunc], 1
        ret

le_cp_prev:                                 # rax = start of char before cursor
        mov     rax, [rip+le_cur]
        test    rax, rax
        jz      .Lcpp_r
        lea     rsi, [rip+linebuf]
.Lcpp_l:
        dec     rax
        jz      .Lcpp_r
        movzx   ecx, byte ptr [rsi+rax]
        and     ecx, 0xC0
        cmp     ecx, 0x80
        je      .Lcpp_l
.Lcpp_r:
        ret

le_cp_next:                                 # rax = end of char at cursor
        mov     rax, [rip+le_cur]
        mov     rdx, [rip+le_len]
        cmp     rax, rdx
        jae     .Lcpn_r
        lea     rsi, [rip+linebuf]
        inc     rax
.Lcpn_l:
        cmp     rax, rdx
        jae     .Lcpn_r
        movzx   ecx, byte ptr [rsi+rax]
        and     ecx, 0xC0
        cmp     ecx, 0x80
        jne     .Lcpn_r
        inc     rax
        jmp     .Lcpn_l
.Lcpn_r:
        ret

le_wprev:                                   # rax = start of previous word
        mov     rax, [rip+le_cur]
        lea     rsi, [rip+linebuf]
.Lwp_1:
        test    rax, rax
        jz      .Lwp_r
        cmp     byte ptr [rsi+rax-1], ' '
        jne     .Lwp_2
        dec     rax
        jmp     .Lwp_1
.Lwp_2:
        test    rax, rax
        jz      .Lwp_r
        cmp     byte ptr [rsi+rax-1], ' '
        je      .Lwp_r
        dec     rax
        jmp     .Lwp_2
.Lwp_r:
        ret

le_wnext:                                   # rax = end of next word
        mov     rax, [rip+le_cur]
        mov     rdx, [rip+le_len]
        lea     rsi, [rip+linebuf]
.Lwn_1:
        cmp     rax, rdx
        jae     .Lwn_r
        cmp     byte ptr [rsi+rax], ' '
        jne     .Lwn_2
        inc     rax
        jmp     .Lwn_1
.Lwn_2:
        cmp     rax, rdx
        jae     .Lwn_r
        cmp     byte ptr [rsi+rax], ' '
        je      .Lwn_r
        inc     rax
        jmp     .Lwn_2
.Lwn_r:
        ret

le_del_range:                               # remove [rdi,rsi); cursor = rdi
        cmp     rdi, rsi
        jae     .Ldr_r
        mov     rcx, [rip+le_len]
        lea     r8, [rip+linebuf]
        mov     rdx, rsi
        mov     rax, rdi
.Ldr_l:
        cmp     rdx, rcx
        jae     .Ldr_d
        mov     r9b, [r8+rdx]
        mov     [r8+rax], r9b
        inc     rdx
        inc     rax
        jmp     .Ldr_l
.Ldr_d:
        mov     [rip+le_len], rax
        mov     [rip+le_cur], rdi
        jmp     le_redraw
.Ldr_r:
        ret

le_left:
        call    le_cp_prev
        mov     [rip+le_cur], rax
        jmp     le_redraw
le_right:
        call    le_cp_next
        mov     [rip+le_cur], rax
        jmp     le_redraw
le_wleft:
        call    le_wprev
        mov     [rip+le_cur], rax
        jmp     le_redraw
le_wright:
        call    le_wnext
        mov     [rip+le_cur], rax
        jmp     le_redraw
le_home:
        mov     qword ptr [rip+le_cur], 0
        jmp     le_redraw
le_end:
        mov     rax, [rip+le_len]
        mov     [rip+le_cur], rax
        jmp     le_redraw
le_bksp:
        call    le_cp_prev
        mov     rdi, rax
        mov     rsi, [rip+le_cur]
        jmp     le_del_range
le_del:
        call    le_cp_next
        mov     rsi, rax
        mov     rdi, [rip+le_cur]
        jmp     le_del_range
le_kill_bol:
        xor     edi, edi
        mov     rsi, [rip+le_cur]
        test    rsi, rsi
        jnz     le_del_range
        mov     rsi, [rip+le_len]           # cursor already at start: clear line
        jmp     le_del_range
le_kill_eol:
        mov     rdi, [rip+le_cur]
        mov     rsi, [rip+le_len]
        jmp     le_del_range
le_kill_word:
        call    le_wprev
        mov     rdi, rax
        mov     rsi, [rip+le_cur]
        jmp     le_del_range

# ---- terminal geometry helpers ----
le_getw:                                    # [le_w] = terminal columns (80 if unknown)
        mov     eax, SYS_ioctl
        mov     rdi, [rip+out_fd]
        mov     esi, 0x5413                 # TIOCGWINSZ
        lea     rdx, [rip+le_ws]
        syscall
        mov     qword ptr [rip+le_w], 80
        test    rax, rax
        jnz     .Lgw_r
        movzx   eax, word ptr [rip+le_ws+2]
        test    eax, eax
        jz      .Lgw_r
        mov     [rip+le_w], rax
.Lgw_r:
        ret

le_promptw:                                 # rax = display width of the prompt
        cmp     byte ptr [rip+mode_key], 0
        jne     .Lpw_m
        mov     eax, 20                     # "lk " + 14-digit stamp + " > "
        ret
.Lpw_m:
        mov     eax, 25                     # "lk [[" + key + "]] " + 14-digit stamp + " > "
        lea     rsi, [rip+mode_key]
.Lpw_l:
        movzx   ecx, byte ptr [rsi]
        test    ecx, ecx
        jz      .Lpw_r
        and     ecx, 0xC0
        cmp     ecx, 0x80
        je      .Lpw_s
        inc     eax
.Lpw_s:
        inc     rsi
        jmp     .Lpw_l
.Lpw_r:
        ret

le_cols:                                    # rdi = byte offset -> rax = prompt width + code points before it
        push    rdi
        call    le_promptw
        pop     rdi
        lea     rsi, [rip+linebuf]
        xor     ecx, ecx
.Lcl_l:
        cmp     rcx, rdi
        jae     .Lcl_r
        movzx   edx, byte ptr [rsi+rcx]
        and     edx, 0xC0
        cmp     edx, 0x80
        je      .Lcl_s
        inc     rax
.Lcl_s:
        inc     rcx
        jmp     .Lcl_l
.Lcl_r:
        ret

le_tail_done:                               # eax = 1 if the code point ending at le_cur is complete
        mov     rcx, [rip+le_cur]
        lea     rsi, [rip+linebuf]
        mov     rdx, rcx
.Ltd_b:
        test    rdx, rdx
        jz      .Ltd_ok
        dec     rdx
        movzx   eax, byte ptr [rsi+rdx]
        mov     r8d, eax
        and     r8d, 0xC0
        cmp     r8d, 0x80
        je      .Ltd_b                      # continuation byte: keep walking back
        mov     r8, rcx
        sub     r8, rdx                     # bytes present
        mov     r9d, 1
        cmp     eax, 0xC0
        jb      .Ltd_c
        mov     r9d, 2
        cmp     eax, 0xE0
        jb      .Ltd_c
        mov     r9d, 3
        cmp     eax, 0xF0
        jb      .Ltd_c
        mov     r9d, 4
.Ltd_c:
        xor     eax, eax
        cmp     r8, r9
        setae   al
        ret
.Ltd_ok:
        mov     eax, 1
        ret

le_csi_num:                                 # ESC [ <edi> <esi: final byte>
        push    rbx
        push    r12
        mov     r12d, esi
        mov     eax, edi
        lea     rdi, [rip+le_tmp+15]
        mov     ecx, 10
.Lcn_d:
        xor     edx, edx
        div     ecx
        add     dl, '0'
        dec     rdi
        mov     [rdi], dl
        test    eax, eax
        jnz     .Lcn_d
        mov     rbx, rdi
        lea     rsi, [rip+s_le_csi]
        mov     edx, 2
        call    out_bytes
        lea     rdx, [rip+le_tmp+15]
        sub     rdx, rbx
        mov     rsi, rbx
        call    out_bytes
        mov     edi, r12d
        call    out_ch
        pop     r12
        pop     rbx
        ret

# after echoing an appended code point: track the cursor row and, when the text just
# filled the last column, push the cursor onto the next row (the terminal would
# otherwise sit in its deferred-wrap state and later repaints would be off by one row)
le_post_append:
        call    le_getw
        mov     rdi, [rip+le_cur]
        call    le_cols
        xor     edx, edx
        div     qword ptr [rip+le_w]
        mov     [rip+le_row], rax
        test    rdx, rdx
        jnz     .Lpa_f
        lea     rsi, [rip+s_le_wrap]
        mov     edx, 2
        call    out_bytes
.Lpa_f:
        jmp     out_flush

# ---- repaint: climb to the first row, \r + prompt + buffer + ESC[J, then place the cursor ----
le_redraw:
        push    rbx
        push    r12
        push    r13
        push    r14
        call    le_getw
        mov     rdi, [rip+le_row]
        test    rdi, rdi
        jz      .Lrd_nu
        mov     esi, 'A'
        call    le_csi_num
.Lrd_nu:
        mov     edi, 13
        call    out_ch
        call    print_prompt                # flushes
        lea     rsi, [rip+linebuf]
        mov     rdx, [rip+le_len]
        call    out_bytes
        mov     rdi, [rip+le_len]
        call    le_cols
        xor     edx, edx
        div     qword ptr [rip+le_w]
        mov     r13, rax                    # row the text ends on
        test    rdx, rdx
        jnz     .Lrd_nw
        cmp     qword ptr [rip+le_len], 0
        je      .Lrd_nw
        lea     rsi, [rip+s_le_wrap]        # text ends exactly at the margin: force the wrap
        mov     edx, 2
        call    out_bytes
.Lrd_nw:
        lea     rsi, [rip+s_le_ed]          # erase whatever an older, longer paint left below
        mov     edx, 3
        call    out_bytes
        mov     rdi, [rip+le_cur]
        call    le_cols
        xor     edx, edx
        div     qword ptr [rip+le_w]
        mov     r14, rdx                    # cursor column
        mov     [rip+le_row], rax
        sub     r13, rax                    # rows between the end of the text and the cursor
        jle     .Lrd_nup
        mov     rdi, r13
        mov     esi, 'A'
        call    le_csi_num
.Lrd_nup:
        mov     edi, 13
        call    out_ch
        test    r14, r14
        jz      .Lrd_f
        mov     rdi, r14
        mov     esi, 'C'
        call    le_csi_num
.Lrd_f:
        call    out_flush
        pop     r14
        pop     r13
        pop     r12
        pop     rbx
        ret

# ---- history: HIST_MAX-slot ring, slot = n & (HIST_MAX-1), 2048 B each ----
le_hist_add:                                # linebuf NUL-terminated, len = le_len
        lea     rdi, [rip+linebuf]
        call    skip_ws
        cmp     byte ptr [rdi], 0
        je      .Lha_r                      # empty / blank: not stored
        mov     rcx, [rip+hist_cnt]
        test    rcx, rcx
        jz      .Lha_st
        lea     rax, [rcx-1]
        and     rax, HIST_MAX-1
        shl     rax, 11
        lea     rdi, [rip+hist_buf]
        add     rdi, rax
        lea     rsi, [rip+linebuf]
        call    streq
        test    eax, eax
        jnz     .Lha_r                      # same as previous: skip
.Lha_st:
        mov     rax, [rip+hist_cnt]
        and     rax, HIST_MAX-1
        shl     rax, 11
        lea     rdi, [rip+hist_buf]
        add     rdi, rax
        lea     rsi, [rip+linebuf]
        mov     rcx, [rip+le_len]
        inc     rcx
        rep movsb
        inc     qword ptr [rip+hist_cnt]
.Lha_r:
        ret

le_hist_up:
        mov     rcx, [rip+hist_cnt]
        cmp     rcx, HIST_MAX
        jbe     .Lhu_c
        mov     ecx, HIST_MAX
.Lhu_c:
        mov     rax, [rip+le_nav]
        inc     rax
        cmp     rax, rcx
        ja      .Lhu_r                      # no older entry
        cmp     qword ptr [rip+le_nav], 0
        jne     .Lhu_go
        lea     rsi, [rip+linebuf]          # stash the live line
        lea     rdi, [rip+le_stash]
        mov     rcx, [rip+le_len]
        mov     byte ptr [rsi+rcx], 0
        inc     rcx
        rep movsb
.Lhu_go:
        inc     qword ptr [rip+le_nav]
        jmp     le_hist_load
.Lhu_r:
        ret

le_hist_down:
        cmp     qword ptr [rip+le_nav], 0
        je      .Lhd_r
        dec     qword ptr [rip+le_nav]
        jmp     le_hist_load
.Lhd_r:
        ret

le_hist_load:                               # linebuf <- entry le_nav (0 = stash)
        mov     rax, [rip+le_nav]
        lea     rsi, [rip+le_stash]
        test    rax, rax
        jz      .Lhl2_c
        mov     rdx, [rip+hist_cnt]
        sub     rdx, rax
        and     rdx, HIST_MAX-1
        shl     rdx, 11
        lea     rsi, [rip+hist_buf]
        add     rsi, rdx
.Lhl2_c:
        lea     rdi, [rip+linebuf]
        xor     ecx, ecx
.Lhl2_l:
        mov     al, [rsi+rcx]
        mov     [rdi+rcx], al
        test    al, al
        jz      .Lhl2_d
        inc     rcx
        jmp     .Lhl2_l
.Lhl2_d:
        mov     [rip+le_len], rcx
        mov     [rip+le_cur], rcx
        jmp     le_redraw

