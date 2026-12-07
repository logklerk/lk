# =====================================================================
#  LOGK v4 encoder + session writer (lk-asm 0.2.0)
#  Live path only appends: one write() per row (DEF/SYNC/REC together).
#  Context tokens: SD 0/2/3 (built-ins), SD 1 (bash, derived), else CA48
#  with an inline DEF on first use.  Payloads: SD ids + 6-bit LIT runs;
#  a payload of >= 12 token bytes seen a second time in the session is
#  interned (DEF) and from then on costs one CA48 token (7 B).
# =====================================================================
        .equ V4W_SLOTS,     2048
        .equ V4W_MAXN,      1536
        .equ V4W_EMAX,      1024
        .equ V4W_ACTMAX,    4096

        .section .bss
        .balign 16
v4w_ebuf:       .skip V4W_EMAX+16
v4w_cb:         .skip 4096
v4w_pl:         .skip 8192+512
v4w_buf:        .skip 20480
v4w_tab:        .skip V4W_SLOTS*16
        .balign 8
v4w_n:          .skip 8
v4w_elen:       .skip 8
v4w_tagl:       .skip 8
v4w_ctxl:       .skip 8
v4w_h:          .skip 8
v4w_ph:         .skip 8
v4w_pllen:      .skip 8
v4w_nctx_len:   .skip 8
v4w_nctx:       .skip 16
v4w_cur_len:    .skip 8
v4w_cur:        .skip 16
v4w_prev_t:     .skip 8
v4w_tz:         .skip 8
v4w_count:      .skip 8
v4w_last_t:     .skip 8
v4_now_t:       .skip 8
v4_now_tz:      .skip 8
v4w_flg:        .skip 8                     # bit0 need ctx DEF, bit1 need payload DEF, bit2 use CA payload
v4_ovr:         .skip 8                     # != 0: row clock is injected (lkmerge/lkconvert)
v4_ovr_t:       .skip 8
v4_ovr_tz:      .skip 8
        # SD first-byte index: NOT inside the v4w_tab..v4_ovr_tz range that mrg_save copies
sdi_ready:      .skip 8                     # 1 once the SD first-byte index is built
        .balign 4
sdi_off:        .skip 260*4
sdi_cur:        .skip 256*4
sdi_ids:        .skip SD_TEXTN*2+8
        .balign 8
        .section .rodata
v4w_ctxids:     .byte 0, 2, 3
        .text

# ---------------------------------------------------------------------
# v4_put_leb(rax=value, rdi=dst) -> rdi advanced
# ---------------------------------------------------------------------
v4_put_leb:
.Lv4pl_lp:
        mov     edx, eax
        and     edx, 0x7F
        shr     rax, 7
        jz      .Lv4pl_last
        or      dl, 0x80
        mov     [rdi], dl
        inc     rdi
        jmp     .Lv4pl_lp
.Lv4pl_last:
        mov     [rdi], dl
        inc     rdi
        ret

# v4_emit_sd(edx=id, rdi=dst) -> rdi advanced
v4_emit_sd:
        cmp     edx, 128
        jb      .Lv4es1
        cmp     edx, 8320
        jb      .Lv4es2
        sub     edx, 8320
        mov     eax, edx
        shr     eax, 16
        or      al, 0xE0
        mov     [rdi], al
        mov     eax, edx
        shr     eax, 8
        mov     [rdi+1], al
        mov     [rdi+2], dl
        add     rdi, 3
        ret
.Lv4es2:
        sub     edx, 128
        mov     eax, edx
        shr     eax, 8
        or      al, 0xC0
        mov     [rdi], al
        mov     [rdi+1], dl
        add     rdi, 2
        ret
.Lv4es1:
        mov     [rdi], dl
        inc     rdi
        ret

# ---------------------------------------------------------------------
# v4_emit_lit(rsi=src, rcx=nchars, rdi=dst) -> rdi advanced (LIT tokens)
# ---------------------------------------------------------------------
v4_emit_lit:
        push    rbx
        push    r12
        push    r13
        mov     r13, rcx
        lea     r12, [rip+v4_rev]
.Lv4el2_chunk:
        test    r13, r13
        jz      .Lv4el2_done
        xor     r8d, r8d                    # bits
        xor     r9d, r9d                    # chars
.Lv4el2_scan:
        cmp     r9, r13
        jae     .Lv4el2_have
        movzx   eax, byte ptr [rsi+r9]
        mov     edx, 6
        cmp     byte ptr [r12+rax], 0xFF
        jne     .Lv4el2_c
        mov     edx, 14
.Lv4el2_c:
        lea     r10d, [r8+rdx]
        cmp     r10d, 512
        ja      .Lv4el2_have
        mov     r8d, r10d
        inc     r9
        jmp     .Lv4el2_scan
.Lv4el2_have:
        lea     eax, [r8+7]
        shr     eax, 3                      # packed bytes
        dec     eax
        or      al, 0x80
        mov     [rdi], al
        inc     rdi
        sub     r13, r9
        xor     ebx, ebx                    # acc
        xor     r10d, r10d                  # nb
.Lv4el2_pk:
        test    r9, r9
        jz      .Lv4el2_end
        movzx   eax, byte ptr [rsi]
        inc     rsi
        dec     r9
        movzx   edx, byte ptr [r12+rax]
        cmp     edx, 0xFF
        je      .Lv4el2_esc
        mov     ecx, r10d
        shl     edx, cl
        or      ebx, edx
        add     r10d, 6
        jmp     .Lv4el2_fl
.Lv4el2_esc:
        mov     edx, 62
        mov     ecx, r10d
        shl     edx, cl
        or      ebx, edx
        add     r10d, 6
        mov     ecx, r10d
        shl     eax, cl
        or      ebx, eax
        add     r10d, 8
.Lv4el2_fl:
        cmp     r10d, 8
        jb      .Lv4el2_pk
        mov     [rdi], bl
        inc     rdi
        shr     ebx, 8
        sub     r10d, 8
        jmp     .Lv4el2_fl
.Lv4el2_end:
        test    r10d, r10d
        jz      .Lv4el2_chunk
        mov     edx, 0xFF
        mov     ecx, r10d
        shl     edx, cl
        or      ebx, edx
        mov     [rdi], bl
        inc     rdi
        jmp     .Lv4el2_chunk
.Lv4el2_done:
        pop     r13
        pop     r12
        pop     rbx
        ret

# ---------------------------------------------------------------------
# v4_sd_match(rsi=ptr, rcx=remaining) -> eax = best len (0 = none), edx = id
#   longest TEXT entry at ptr; ties -> lowest id; min len 2 / 4 / 6 by id width
#   preserves rsi rcx rdi
# ---------------------------------------------------------------------
v4_sd_match:
        push    rbx
        push    rbp
        push    r12
        push    r13
        push    r14
        push    r15
        push    rdi
        cmp     qword ptr [rip+sdi_ready], 0
        jne     .Lv4sm_go
        push    rsi
        push    rcx
        call    sdi_build                   # first call only: index the SD text entries by first byte
        pop     rcx
        pop     rsi
.Lv4sm_go:
        xor     eax, eax
        xor     r12d, r12d
        lea     r9, [rip+sd_tab]
        lea     r10, [rip+sd_text]
        lea     r15, [rip+sdi_ids]
        movzx   r11d, byte ptr [rsi]
        lea     rdx, [rip+sdi_off]
        mov     ebx, [rdx+r11*4]            # candidates: entries whose text starts with this byte,
        mov     r8d, [rdx+r11*4+4]          # in the original (lowest id first) order
.Lv4sm_lp:
        cmp     ebx, r8d
        jae     .Lv4sm_done
        movzx   edx, word ptr [r15+rbx*2]
        inc     ebx
        lea     rdi, [r9+rdx*8]
        movzx   ebp, word ptr [rdi+4]
        cmp     ebp, eax
        jbe     .Lv4sm_lp
        cmp     rbp, rcx
        ja      .Lv4sm_lp
        mov     r13d, 2
        cmp     edx, 128
        jb      .Lv4sm_minok
        mov     r13d, 4
        cmp     edx, 8320
        jb      .Lv4sm_minok
        mov     r13d, 6
.Lv4sm_minok:
        cmp     ebp, r13d
        jb      .Lv4sm_lp
        mov     r13d, [rdi]
        add     r13, r10                    # text ptr
        xor     r14d, r14d
.Lv4sm_cmp:
        cmp     r14d, ebp
        jae     .Lv4sm_hit
        mov     dil, [r13+r14]
        cmp     dil, [rsi+r14]
        jne     .Lv4sm_lp
        inc     r14d
        jmp     .Lv4sm_cmp
.Lv4sm_hit:
        mov     eax, ebp
        mov     r12d, edx
        jmp     .Lv4sm_lp
.Lv4sm_done:
        mov     edx, r12d
        pop     rdi
        pop     r15
        pop     r14
        pop     r13
        pop     r12
        pop     rbp
        pop     rbx
        ret

# sdi_build(): counting sort of the SD text entries by their first byte (stable, so the id order inside
# every bucket is the same as in sd_textids).  Clobbers rax rcx rdx rsi rdi r8-r10.
sdi_build:
        push    rbx
        lea     rdi, [rip+sdi_off]
        mov     ecx, 257
        xor     eax, eax
        rep stosd
        lea     r8, [rip+sd_textids]
        lea     r9, [rip+sd_tab]
        lea     r10, [rip+sd_text]
        xor     ebx, ebx
.Lsb_p1:
        cmp     ebx, SD_TEXTN
        jae     .Lsb_p1d
        movzx   edx, word ptr [r8+rbx*2]
        inc     ebx
        lea     rdi, [r9+rdx*8]
        movzx   ecx, word ptr [rdi+4]
        test    ecx, ecx
        jz      .Lsb_p1
        mov     eax, [rdi]
        movzx   eax, byte ptr [r10+rax]
        lea     rsi, [rip+sdi_off]
        inc     dword ptr [rsi+rax*4+4]
        jmp     .Lsb_p1
.Lsb_p1d:
        lea     rsi, [rip+sdi_off]
        mov     ecx, 1
.Lsb_pf:
        cmp     ecx, 257
        jae     .Lsb_pfd
        mov     eax, [rsi+rcx*4-4]
        add     [rsi+rcx*4], eax
        inc     ecx
        jmp     .Lsb_pf
.Lsb_pfd:
        lea     rdi, [rip+sdi_cur]
        mov     ecx, 256
        rep movsd                           # cursors start at each bucket's first slot
        xor     ebx, ebx
.Lsb_p2:
        cmp     ebx, SD_TEXTN
        jae     .Lsb_p2d
        movzx   edx, word ptr [r8+rbx*2]
        inc     ebx
        lea     rdi, [r9+rdx*8]
        movzx   ecx, word ptr [rdi+4]
        test    ecx, ecx
        jz      .Lsb_p2
        mov     eax, [rdi]
        movzx   eax, byte ptr [r10+rax]
        lea     rsi, [rip+sdi_cur]
        mov     ecx, [rsi+rax*4]
        inc     dword ptr [rsi+rax*4]
        lea     rdi, [rip+sdi_ids]
        mov     [rdi+rcx*2], dx
        jmp     .Lsb_p2
.Lsb_p2d:
        mov     qword ptr [rip+sdi_ready], 1
        pop     rbx
        ret

# ---------------------------------------------------------------------
# v4_enc_text(rsi=src, rcx=len, rdi=dst) -> rax = rdi = dst end
#   greedy longest SD match, literal runs in between
# ---------------------------------------------------------------------
v4_enc_text:
        push    rbx
        push    r12
        push    r13
        push    r14
        push    r15
        mov     rbx, rsi
        mov     r14, rsi
        mov     r13, rcx
.Lv4en_lp:
        test    r13, r13
        jz      .Lv4en_end
        mov     rsi, rbx
        mov     rcx, r13
        call    v4_sd_match
        test    eax, eax
        jnz     .Lv4en_hit
        inc     rbx
        dec     r13
        jmp     .Lv4en_lp
.Lv4en_hit:
        mov     r12d, eax
        mov     r15d, edx
        mov     rsi, r14
        mov     rcx, rbx
        sub     rcx, r14
        call    v4_emit_lit
        mov     edx, r15d
        call    v4_emit_sd
        add     rbx, r12
        sub     r13, r12
        mov     r14, rbx
        jmp     .Lv4en_lp
.Lv4en_end:
        mov     rsi, r14
        mov     rcx, rbx
        sub     rcx, r14
        call    v4_emit_lit
        mov     rax, rdi
        pop     r15
        pop     r14
        pop     r13
        pop     r12
        pop     rbx
        ret

# ---------------------------------------------------------------------
# v4_now(): v4_now_t = seconds since 2020-01-01 UTC (clamped >= 0),
#           v4_now_tz = minutes east of UTC at this instant
# ---------------------------------------------------------------------
v4_now:
        cmp     qword ptr [rip+v4_ovr], 0
        je      .Lv4n_real
        mov     rax, [rip+v4_ovr_t]
        mov     [rip+v4_now_t], rax
        mov     rax, [rip+v4_ovr_tz]
        mov     [rip+v4_now_tz], rax
        ret
.Lv4n_real:
        .ifdef V4_TEST                      # test build only: clock injected by the harness
        mov     rax, [rip+v4_test_t]
        mov     [rip+v4_now_t], rax
        mov     rax, [rip+v4_test_tz]
        mov     [rip+v4_now_tz], rax
        ret
        .section .bss
v4_test_t:      .skip 8
v4_test_tz:     .skip 8
        .text
        .endif
        push    rbx
        sub     rsp, 16
        mov     eax, SYS_clock_gettime
        xor     edi, edi
        mov     rsi, rsp
        syscall
        test    rax, rax
        jz      .Lv4n_have
        mov     qword ptr [rsp], 0
.Lv4n_have:
        mov     rbx, [rsp]
        mov     rdi, rbx
        call    tz_offset
        cqo
        mov     rcx, 60
        idiv    rcx
        mov     [rip+v4_now_tz], rax
        sub     rbx, V4_EPOCH
        jns     .Lv4n_pos
        xor     ebx, ebx
.Lv4n_pos:
        mov     [rip+v4_now_t], rbx
        add     rsp, 16
        pop     rbx
        ret

# ---------------------------------------------------------------------
# v4w_find(rax=h64) -> eax: 0 free (rdx=slot to fill) / 1 same / 2 collision / 3 full
# slot: [0] h64  [8] flags (bit0 used, bit1 DEF written)
# ---------------------------------------------------------------------
v4w_find:
        mov     r8, rax
        shr     rax, 16
        and     eax, V4W_SLOTS-1
        mov     r9d, eax
        lea     r10, [rip+v4w_tab]
        mov     ecx, V4W_SLOTS
.Lv4wf_lp:
        mov     rdx, r9
        shl     rdx, 4
        add     rdx, r10
        test    byte ptr [rdx+8], 1
        jz      .Lv4wf_free
        mov     rax, [rdx]
        mov     r11, rax
        shr     rax, 16
        mov     rsi, r8
        shr     rsi, 16
        cmp     rax, rsi
        jne     .Lv4wf_next
        cmp     r11, r8
        je      .Lv4wf_same
        mov     eax, 2
        ret
.Lv4wf_same:
        mov     eax, 1
        ret
.Lv4wf_next:
        inc     r9d
        and     r9d, V4W_SLOTS-1
        dec     ecx
        jnz     .Lv4wf_lp
        mov     eax, 3
        ret
.Lv4wf_free:
        cmp     qword ptr [rip+v4w_n], V4W_MAXN
        jae     .Lv4wf_full
        xor     eax, eax
        ret
.Lv4wf_full:
        mov     eax, 3
        ret

# ---------------------------------------------------------------------
# v4w_reset(): forget the whole writer dictionary.  Every new file (or append session) must start
# with an EMPTY table: stale "DEF written" flags from an earlier file would make the writer emit
# bare CA48 pointers whose DEF is not in the new file (the reader then prints <undef:...>).
v4w_reset:
        push    rdi
        push    rcx
        push    rax
        lea     rdi, [rip+v4w_tab]
        mov     ecx, V4W_SLOTS*2
        xor     eax, eax
        rep stosq
        mov     qword ptr [rip+v4w_n], 0
        mov     qword ptr [rip+v4w_cur_len], 1
        mov     byte ptr [rip+v4w_cur], 0
        mov     qword ptr [rip+v4w_flg], 0
        pop     rax
        pop     rcx
        pop     rdi
        ret

# v4_write_header(edi=fd) -> rax 0 / -1.  Builds the 32-byte header from the
# current clock, takes the shared advisory lock, resets writer state.
# ---------------------------------------------------------------------
v4_write_header:
        push    rbx
        mov     ebx, edi
        call    v4_now
        lea     rdi, [rip+logk_hdr]
        xor     eax, eax
        mov     ecx, 8
        rep stosq
        lea     rdi, [rip+logk_hdr]
        mov     dword ptr [rdi], 0x4B474F4C
        mov     byte ptr [rdi+4], 4
        mov     byte ptr [rdi+8], SD_REV
        mov     byte ptr [rdi+9], 1
        mov     rax, [rip+v4_now_tz]
        mov     [rdi+10], ax
        mov     rax, [rip+v4_now_t]
        mov     [rdi+12], eax
        mov     [rdi+16], eax
        mov     [rip+v4w_prev_t], rax
        mov     [rip+v4w_last_t], rax
        mov     rax, [rip+v4_now_tz]
        mov     [rip+v4w_tz], rax
        mov     qword ptr [rip+v4w_count], 0
        call    v4w_reset
        mov     eax, SYS_flock
        mov     edi, ebx
        mov     esi, 1                      # LOCK_SH
        syscall
        mov     edi, ebx
        lea     rsi, [rip+logk_hdr]
        mov     edx, V4_HDR_SZ
        call    write_all
        pop     rbx
        ret

# v4_patch_hdr(esi=1 set CLEAN / 0 leave): rewrites the 32-byte header in place
v4_patch_hdr:
        lea     rdi, [rip+logk_hdr]
        mov     eax, [rip+v4w_last_t]
        mov     [rdi+16], eax
        mov     eax, [rip+v4w_count]
        mov     [rdi+20], eax
        test    esi, esi
        jz      .Lv4ph2_go
        or      word ptr [rdi+6], 2
.Lv4ph2_go:
        mov     eax, SYS_pwrite64
        mov     rdi, [rip+fd]
        lea     rsi, [rip+logk_hdr]
        mov     edx, V4_HDR_SZ
        xor     r10d, r10d
        syscall
        ret

# v4_finish(): called once at process exit
v4_finish:
        cmp     qword ptr [rip+fd], 0
        jl      .Lv4fi_ret
        cmp     qword ptr [rip+sess_mode], 3
        jne     .Lv4fi_ret
        mov     esi, 1
        call    v4_patch_hdr
.Lv4fi_ret:
        ret

# ---------------------------------------------------------------------
# v4_emit_row(rdi=tag cstr, rsi=ctx cstr, rdx=act ptr, rcx=act len)
#   -> eax 0 ok / 1 too big or bad tag / 2 write error / 3 pointer collision
# ---------------------------------------------------------------------
v4_emit_row:
        push    rbx
        push    rbp
        push    r12
        push    r13
        push    r14
        push    r15
        mov     r12, rdi
        mov     r13, rsi
        mov     r14, rdx
        mov     r15, rcx
        mov     qword ptr [rip+v4w_flg], 0
        cmp     r15, V4W_ACTMAX
        ja      .Lv4er_big
        # ---- E = tag 0x1F context ----
        mov     rdi, r12
        call    strlen
        mov     rbp, rax
        mov     rdi, r13
        call    strlen
        mov     [rip+v4w_ctxl], rax
        mov     [rip+v4w_tagl], rbp
        lea     rcx, [rbp+rax+1]
        cmp     rcx, V4W_EMAX
        ja      .Lv4er_big
        mov     [rip+v4w_elen], rcx
        xor     ecx, ecx
.Lv4er_tchk:                                # a tag may not contain the 0x1F separator
        cmp     rcx, rbp
        jae     .Lv4er_tok
        cmp     byte ptr [r12+rcx], 0x1F
        je      .Lv4er_big
        inc     rcx
        jmp     .Lv4er_tchk
.Lv4er_tok:
        lea     rdi, [rip+v4w_ebuf]
        mov     rsi, r12
        mov     rcx, rbp
        rep movsb
        mov     byte ptr [rdi], 0x1F
        inc     rdi
        mov     rsi, r13
        mov     rcx, [rip+v4w_ctxl]
        rep movsb
        call    v4_now
        # ---- (a) built-in context entries ----
        lea     r8, [rip+v4w_ctxids]
        xor     ebx, ebx
.Lv4er_a_lp:
        cmp     ebx, 3
        jae     .Lv4er_b
        movzx   eax, byte ptr [r8+rbx]
        inc     ebx
        lea     r9, [rip+sd_tab]
        lea     r9, [r9+rax*8]
        movzx   ecx, word ptr [r9+4]
        cmp     rcx, [rip+v4w_elen]
        jne     .Lv4er_a_lp
        mov     r10d, [r9]
        lea     r11, [rip+sd_text]
        add     r11, r10
        lea     rsi, [rip+v4w_ebuf]
        xor     edx, edx
.Lv4er_a_cmp:
        cmp     rdx, rcx
        jae     .Lv4er_a_hit
        mov     r10b, [r11+rdx]
        cmp     r10b, [rsi+rdx]
        jne     .Lv4er_a_lp
        inc     rdx
        jmp     .Lv4er_a_cmp
.Lv4er_a_hit:
        mov     [rip+v4w_nctx], al
        mov     qword ptr [rip+v4w_nctx_len], 1
        jmp     .Lv4er_ctx_done
        # ---- (b) bash with derived context ----
.Lv4er_b:
        cmp     rbp, 4
        jne     .Lv4er_c
        cmp     dword ptr [r12], 0x68736162           # "bash"
        jne     .Lv4er_c
        mov     rsi, r14
        mov     rcx, r15
        call    v4_firstword
        cmp     rdx, [rip+v4w_ctxl]
        jne     .Lv4er_c
        xor     ecx, ecx
.Lv4er_b_cmp:
        cmp     rcx, rdx
        jae     .Lv4er_b_hit
        mov     r8b, [rax+rcx]
        cmp     r8b, [r13+rcx]
        jne     .Lv4er_c
        inc     rcx
        jmp     .Lv4er_b_cmp
.Lv4er_b_hit:
        mov     byte ptr [rip+v4w_nctx], 1
        mov     qword ptr [rip+v4w_nctx_len], 1
        jmp     .Lv4er_ctx_done
        # ---- (c) content-addressed ----
.Lv4er_c:
        lea     rsi, [rip+v4w_ebuf]
        mov     rcx, [rip+v4w_elen]
        call    v4_h64
        mov     [rip+v4w_h], rax
        call    v4w_find
        cmp     eax, 2
        je      .Lv4er_coll
        cmp     eax, 3
        je      .Lv4er_c_def
        cmp     eax, 1
        je      .Lv4er_c_found
        mov     rax, [rip+v4w_h]
        mov     [rdx], rax
        mov     qword ptr [rdx+8], 3
        inc     qword ptr [rip+v4w_n]
        jmp     .Lv4er_c_def
.Lv4er_c_found:
        test    byte ptr [rdx+8], 2
        jnz     .Lv4er_c_tok
        or      byte ptr [rdx+8], 2
.Lv4er_c_def:
        or      qword ptr [rip+v4w_flg], 1
.Lv4er_c_tok:
        mov     rax, [rip+v4w_h]
        shr     rax, 16
        mov     byte ptr [rip+v4w_nctx], 0xF0
        mov     [rip+v4w_nctx+1], eax
        shr     rax, 32
        mov     [rip+v4w_nctx+5], ax
        mov     qword ptr [rip+v4w_nctx_len], 7
.Lv4er_ctx_done:
        # ---- payload tokens ----
        lea     rdi, [rip+v4w_pl]
        mov     rsi, r14
        mov     rcx, r15
        call    v4_enc_text
        lea     rcx, [rip+v4w_pl]
        sub     rax, rcx
        mov     [rip+v4w_pllen], rax
        cmp     rax, 12
        jb      .Lv4er_assemble
        mov     rsi, r14
        mov     rcx, r15
        call    v4_h64
        mov     [rip+v4w_ph], rax
        call    v4w_find
        cmp     eax, 2
        jae     .Lv4er_assemble                     # collision/full: keep the literal form
        test    eax, eax
        jnz     .Lv4er_p_same
        mov     rax, [rip+v4w_ph]
        mov     [rdx], rax
        mov     qword ptr [rdx+8], 1
        inc     qword ptr [rip+v4w_n]
        jmp     .Lv4er_assemble
.Lv4er_p_same:
        test    byte ptr [rdx+8], 2
        jnz     .Lv4er_p_ca
        or      byte ptr [rdx+8], 2
        or      qword ptr [rip+v4w_flg], 2
.Lv4er_p_ca:
        or      qword ptr [rip+v4w_flg], 4
.Lv4er_assemble:
        lea     rbx, [rip+v4w_buf]
        test    qword ptr [rip+v4w_flg], 1
        jz      .Lv4er_nocdef
        lea     rdi, [rip+v4w_cb]
        lea     rsi, [rip+v4w_ebuf]
        mov     rcx, [rip+v4w_elen]
        call    v4_enc_text
        lea     rcx, [rip+v4w_cb]
        sub     rax, rcx
        mov     rbp, rax                            # body len
        mov     byte ptr [rbx], 0x40
        inc     rbx
        mov     rdi, rbx
        mov     rax, rbp
        call    v4_put_leb
        mov     rcx, rbp
        lea     rsi, [rip+v4w_cb]
        rep movsb
        mov     rbx, rdi
.Lv4er_nocdef:
        xor     ebp, ebp                            # ebp = 1 if SYNC written
        mov     rax, [rip+v4_now_tz]
        cmp     rax, [rip+v4w_tz]
        je      .Lv4er_nosync
        mov     ebp, 1
        mov     byte ptr [rbx], 0x80
        mov     rax, [rip+v4_now_t]
        mov     [rbx+1], eax
        mov     rax, [rip+v4_now_tz]
        mov     [rbx+5], ax
        lea     rdi, [rbx+7]
        lea     rsi, [rip+v4w_nctx]
        mov     rcx, [rip+v4w_nctx_len]
        rep movsb
        mov     rbx, rdi
.Lv4er_nosync:
        test    qword ptr [rip+v4w_flg], 2
        jz      .Lv4er_nopdef
        mov     byte ptr [rbx], 0x40
        inc     rbx
        mov     rdi, rbx
        mov     rax, [rip+v4w_pllen]
        call    v4_put_leb
        mov     rcx, [rip+v4w_pllen]
        lea     rsi, [rip+v4w_pl]
        rep movsb
        mov     rbx, rdi
.Lv4er_nopdef:
        # ---- REC ----
        xor     r8d, r8d                            # DT code
        mov     r9, [rip+v4_now_t]
        mov     r10, r9
        sub     r10, [rip+v4w_prev_t]               # delta
        test    ebp, ebp
        jz      .Lv4er_dt_calc
        xor     r10d, r10d                          # after SYNC time is exact
        jmp     .Lv4er_dt_have
.Lv4er_dt_calc:
        mov     r11, [rip+v4w_prev_t]
        cmp     r9, r11
        jae     .Lv4er_dt_fwd
        mov     r8d, 3                              # clock went back: absolute
        jmp     .Lv4er_dt_have
.Lv4er_dt_fwd:
        test    r10, r10
        jz      .Lv4er_dt_have
        mov     r8d, 1
        cmp     r10, 255
        jbe     .Lv4er_dt_have
        mov     r8d, 2
.Lv4er_dt_have:
        xor     r11d, r11d                          # hasctx
        test    ebp, ebp
        jnz     .Lv4er_ctx_set
        mov     rax, [rip+v4w_nctx_len]
        cmp     rax, [rip+v4w_cur_len]
        jne     .Lv4er_ctx_diff
        xor     ecx, ecx
        lea     rsi, [rip+v4w_nctx]
        lea     rdi, [rip+v4w_cur]
.Lv4er_ctx_cmp:
        cmp     rcx, rax
        jae     .Lv4er_ctx_set
        mov     dl, [rsi+rcx]
        cmp     dl, [rdi+rcx]
        jne     .Lv4er_ctx_diff
        inc     rcx
        jmp     .Lv4er_ctx_cmp
.Lv4er_ctx_diff:
        mov     r11d, 1
.Lv4er_ctx_set:
        # payload source and length
        mov     rcx, [rip+v4w_pllen]
        test    qword ptr [rip+v4w_flg], 4
        jz      .Lv4er_plen
        mov     ecx, 7
.Lv4er_plen:
        mov     r15, rcx                            # r15 = payload bytes
        mov     eax, r8d
        shl     eax, 4
        mov     edx, r11d
        shl     edx, 3
        or      eax, edx
        mov     edx, 7
        cmp     r15, 6
        ja      .Lv4er_lenesc
        mov     edx, r15d
.Lv4er_lenesc:
        or      eax, edx
        mov     [rbx], al
        inc     rbx
        cmp     r8d, 1
        je      .Lv4er_dt1
        cmp     r8d, 2
        je      .Lv4er_dt2
        cmp     r8d, 3
        je      .Lv4er_dt3
        jmp     .Lv4er_dtdone
.Lv4er_dt1:
        mov     [rbx], r10b
        inc     rbx
        jmp     .Lv4er_dtdone
.Lv4er_dt2:
        mov     rdi, rbx
        mov     rax, r10
        call    v4_put_leb
        mov     rbx, rdi
        jmp     .Lv4er_dtdone
.Lv4er_dt3:
        mov     rax, [rip+v4_now_t]
        mov     [rbx], eax
        add     rbx, 4
.Lv4er_dtdone:
        test    r11d, r11d
        jz      .Lv4er_noctx
        lea     rsi, [rip+v4w_nctx]
        mov     rcx, [rip+v4w_nctx_len]
        mov     rdi, rbx
        rep movsb
        mov     rbx, rdi
.Lv4er_noctx:
        cmp     r15, 6
        jbe     .Lv4er_nolen
        mov     rdi, rbx
        mov     rax, r15
        call    v4_put_leb
        mov     rbx, rdi
.Lv4er_nolen:
        test    qword ptr [rip+v4w_flg], 4
        jnz     .Lv4er_pca
        lea     rsi, [rip+v4w_pl]
        mov     rcx, r15
        mov     rdi, rbx
        rep movsb
        mov     rbx, rdi
        jmp     .Lv4er_write
.Lv4er_pca:
        mov     byte ptr [rbx], 0xF0
        mov     rax, [rip+v4w_ph]
        shr     rax, 16
        mov     [rbx+1], eax
        shr     rax, 32
        mov     [rbx+5], ax
        add     rbx, 7
.Lv4er_write:
        mov     rdi, [rip+fd]
        lea     rsi, [rip+v4w_buf]
        mov     rdx, rbx
        sub     rdx, rsi
        call    write_all
        test    rax, rax
        jnz     .Lv4er_werr
        # ---- commit state ----
        mov     rax, [rip+v4_now_t]
        mov     [rip+v4w_prev_t], rax
        cmp     rax, [rip+v4w_last_t]
        jbe     .Lv4er_keeplast
        mov     [rip+v4w_last_t], rax
.Lv4er_keeplast:
        mov     rax, [rip+v4_now_tz]
        mov     [rip+v4w_tz], rax
        mov     rcx, [rip+v4w_nctx_len]
        mov     [rip+v4w_cur_len], rcx
        lea     rsi, [rip+v4w_nctx]
        lea     rdi, [rip+v4w_cur]
        rep movsb
        inc     qword ptr [rip+v4w_count]
        test    qword ptr [rip+v4w_count], 63
        jnz     .Lv4er_ok
        xor     esi, esi
        call    v4_patch_hdr
.Lv4er_ok:
        xor     eax, eax
        jmp     .Lv4er_ret
.Lv4er_big:
        mov     eax, 1
        jmp     .Lv4er_ret
.Lv4er_werr:
        mov     eax, 2
        jmp     .Lv4er_ret
.Lv4er_coll:
        mov     eax, 3
.Lv4er_ret:
        pop     r15
        pop     r14
        pop     r13
        pop     r12
        pop     rbp
        pop     rbx
        ret
