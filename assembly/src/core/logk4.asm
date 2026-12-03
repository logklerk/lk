# =====================================================================
#  LOGK v4 core (lk-asm 0.2.0): universal-pointer binary format
#    h64 / ptr48 · 6-bit literal alphabet · Standard Dictionary (SD)
#    token codec · stream decoder ("walker") with callback
#  Spec: LOGK-v4.md rev 3.  Writer lives in core/logk4w.asm.
#
#  Normative choices where the spec is silent (see CHANGES-0.2.0.md):
#    * 6-bit packing is LSB-first, final byte padded with 1-bits
#    * SD-3 value bytes are big-endian after the 4-bit high nibble
#    * a CA entry's type is checked by content: in a context slot the
#      expansion must contain 0x1F (tag 0x1F context)
#    * SYNC resets time, tz and the current context; the dictionary of
#      DEFs is file-wide and is kept
#    * HAS_FOOTER: footer_len counts n_frames .. "LGKI" inclusive
# =====================================================================
        .equ V4_EPOCH,      1577836800
        .equ V4_HDR_SZ,     32
        .equ V4_TAB_SLOTS,  16384
        .equ V4_TAB_MAXN,   12288
        .equ V4_ARENA_SZ,   4194304
        .equ V4_ACT_MAX,    16384
        .equ V4_DEF_MAX,    4096
        .equ V4_CTX_MAX,    4352
        .equ V4_MAX_DEPTH,  16
        .equ V4F_CORRUPT,   1
        .equ V4F_SDUNK,     2
        .equ V4F_AMBIG,     4
        .equ V4F_NEWER,     8
        .equ V4F_UNDEF,     16

        .include "config/sd_rev1.inc"

        .section .rodata
v4_s_lb:        .byte 0xE2, 0x9F, 0xA8
v4_s_rb:        .byte 0xE2, 0x9F, 0xA9
v4_s_sd:        .ascii "sd:"
v4_s_undef:     .ascii "undef:"
v4_s_ambig:     .ascii "ambiguous:"
v4_s_bash:      .ascii "bash"
v4_s_q:         .ascii "?"
v4_hexd:        .ascii "0123456789abcdef"

        .section .bss
        .balign 16
v4_flags:       .skip 8
v4_gen:         .skip 8
v4_tab_n:       .skip 8
v4_arena_used:  .skip 8
v4_maxdepth:    .skip 8
v4_cb:          .skip 8
v4_tz:          .skip 8
v4_rowno:       .skip 8
v4_curctx_len:  .skip 8
v4_curctx:      .skip 80
v4_row:         .skip 64                    # +0 ts +8 tag p +16 tag l +24 ctx p +32 ctx l +40 act p +48 act l +56 row#
v4_hflags:      .skip 8                     # header flags of the last walked file
v4_hsdrev:      .skip 8
        .balign 16
v4_actbuf:      .skip V4_ACT_MAX+64
v4_ctxbuf:      .skip V4_CTX_MAX+64
v4_defbuf:      .skip V4_DEF_MAX+64
        .balign 64
v4_tab:         .skip V4_TAB_SLOTS*16
v4_arena:       .skip V4_ARENA_SZ

        .text
# ---------------------------------------------------------------------
# v4_h64(rsi=ptr, rcx=len) -> rax.  clobbers rcx rdx rsi r8
# ---------------------------------------------------------------------
v4_h64:
        mov     rax, 0xcbf29ce484222325
        mov     r8, 0x100000001b3
.Lv4h_lp:
        test    rcx, rcx
        jz      .Lv4h_fin
        movzx   edx, byte ptr [rsi]
        xor     rax, rdx
        imul    rax, r8
        inc     rsi
        dec     rcx
        jmp     .Lv4h_lp
.Lv4h_fin:
        mov     rdx, rax
        shr     rdx, 33
        xor     rax, rdx
        mov     r8, 0xff51afd7ed558ccd
        imul    rax, r8
        mov     rdx, rax
        shr     rdx, 33
        xor     rax, rdx
        mov     r8, 0xc4ceb9fe1a85ec53
        imul    rax, r8
        mov     rdx, rax
        shr     rdx, 33
        xor     rax, rdx
        ret

# ---------------------------------------------------------------------
# v4_toklen(rsi=ptr, r10=end) -> eax = token length, 0 = invalid/truncated
# ---------------------------------------------------------------------
v4_toklen:
        cmp     rsi, r10
        jae     .Lv4tl_bad
        movzx   eax, byte ptr [rsi]
        cmp     eax, 0x80
        jb      .Lv4tl_1
        cmp     eax, 0xC0
        jb      .Lv4tl_lit
        cmp     eax, 0xE0
        jb      .Lv4tl_2
        cmp     eax, 0xF0
        jb      .Lv4tl_3
        jne     .Lv4tl_bad
        mov     ecx, 7
        jmp     .Lv4tl_chk
.Lv4tl_1:
        mov     ecx, 1
        jmp     .Lv4tl_chk
.Lv4tl_lit:
        and     eax, 0x3F
        lea     ecx, [rax+2]
        jmp     .Lv4tl_chk
.Lv4tl_2:
        mov     ecx, 2
        jmp     .Lv4tl_chk
.Lv4tl_3:
        mov     ecx, 3
.Lv4tl_chk:
        lea     rax, [rsi+rcx]
        cmp     rax, r10
        ja      .Lv4tl_bad
        mov     eax, ecx
        ret
.Lv4tl_bad:
        xor     eax, eax
        ret

# ---------------------------------------------------------------------
# v4_leb(rsi=ptr, rdx=end) -> rax = value (u32) or -1 on error; rsi advanced
# ---------------------------------------------------------------------
v4_leb:
        xor     eax, eax
        xor     ecx, ecx
.Lv4lb_lp:
        cmp     rsi, rdx
        jae     .Lv4lb_err
        movzx   r8d, byte ptr [rsi]
        inc     rsi
        mov     r9d, r8d
        and     r9d, 0x7F
        shl     r9, cl
        or      rax, r9
        add     ecx, 7
        test    r8b, 0x80
        jz      .Lv4lb_done
        cmp     ecx, 35
        jb      .Lv4lb_lp
.Lv4lb_err:
        mov     rax, -1
        ret
.Lv4lb_done:
        mov     r9, 0xFFFFFFFF
        cmp     rax, r9
        ja      .Lv4lb_err
        ret

# ---------------------------------------------------------------------
# v4_put_dec(r9=value, rdi=dst) -> rdi advanced
# v4_put_hex12(r9=value, rdi=dst) -> rdi advanced (12 lowercase hex digits)
# ---------------------------------------------------------------------
v4_put_dec:
        sub     rsp, 24
        lea     r10, [rsp+24]
        mov     rax, r9
        mov     r11d, 10
.Lv4pd_lp:
        xor     edx, edx
        div     r11
        add     dl, '0'
        dec     r10
        mov     [r10], dl
        test    rax, rax
        jnz     .Lv4pd_lp
        lea     rcx, [rsp+24]
        sub     rcx, r10
        mov     rsi, r10
        rep movsb
        add     rsp, 24
        ret
v4_put_hex12:
        lea     r10, [rip+v4_hexd]
        mov     ecx, 44
.Lv4ph_lp:
        mov     rax, r9
        shr     rax, cl
        and     eax, 15
        mov     al, [r10+rax]
        mov     [rdi], al
        inc     rdi
        sub     ecx, 4
        jns     .Lv4ph_lp
        ret

# placeholder writers: rdi=dst, rdx=dstend ; return rax=new dst or 0 if no room
# v4_ph(rsi=label ptr, ecx=label len, r9=value, r11d=0 dec / 1 hex12)
v4_ph:
        lea     rax, [rdi+64]
        cmp     rax, rdx
        ja      .Lv4ph_ovf
        push    rsi
        push    rcx
        lea     rsi, [rip+v4_s_lb]
        mov     ecx, 3
        rep movsb
        pop     rcx
        pop     rsi
        rep movsb
        test    r11d, r11d
        jnz     .Lv4ph_hex
        call    v4_put_dec
        jmp     .Lv4ph_end
.Lv4ph_hex:
        call    v4_put_hex12
.Lv4ph_end:
        lea     rsi, [rip+v4_s_rb]
        mov     ecx, 3
        rep movsb
        mov     rax, rdi
        ret
.Lv4ph_ovf:
        xor     eax, eax
        ret

# ---------------------------------------------------------------------
# v4_expand_lit(rsi=packed, ecx=nbytes, rdi=dst, rdx=dstend) -> rax = dst' / 0 overflow
# ---------------------------------------------------------------------
v4_expand_lit:
        push    rbx
        lea     r8, [rsi+rcx]
        lea     r9, [rip+v4_alpha]
        xor     eax, eax
        xor     ebx, ebx
.Lv4el_need:
        cmp     ebx, 6
        jae     .Lv4el_have
        cmp     rsi, r8
        jae     .Lv4el_done
        movzx   r10d, byte ptr [rsi]
        inc     rsi
        mov     ecx, ebx
        shl     r10, cl
        or      rax, r10
        add     ebx, 8
        jmp     .Lv4el_need
.Lv4el_have:
        mov     r10d, eax
        and     r10d, 63
        shr     rax, 6
        sub     ebx, 6
        cmp     r10d, 63
        je      .Lv4el_done
        cmp     r10d, 62
        je      .Lv4el_esc
        cmp     rdi, rdx
        jae     .Lv4el_ovf
        mov     r10b, [r9+r10]
        mov     [rdi], r10b
        inc     rdi
        jmp     .Lv4el_need
.Lv4el_esc:
        cmp     ebx, 8
        jae     .Lv4el_e8
        cmp     rsi, r8
        jae     .Lv4el_done
        movzx   r10d, byte ptr [rsi]
        inc     rsi
        mov     ecx, ebx
        shl     r10, cl
        or      rax, r10
        add     ebx, 8
        jmp     .Lv4el_esc
.Lv4el_e8:
        cmp     rdi, rdx
        jae     .Lv4el_ovf
        mov     [rdi], al
        inc     rdi
        shr     rax, 8
        sub     ebx, 8
        jmp     .Lv4el_need
.Lv4el_done:
        mov     rax, rdi
        pop     rbx
        ret
.Lv4el_ovf:
        xor     eax, eax
        pop     rbx
        ret

# ---------------------------------------------------------------------
# CA table.  slot (16 B): [0..5] ptr48 [6..7] len [8..11] arena off
#                         [12..13] gen [14] depth [15] flags(bit0 ambiguous)
# v4_ca_find(r9=ptr48) -> rax=1 found / 0 free (rdx=slot) ; rdx = slot
# ---------------------------------------------------------------------
v4_ca_find:
        movzx   r10d, word ptr [rip+v4_gen]
        mov     r11, r9
        and     r11d, V4_TAB_SLOTS-1
        lea     rcx, [rip+v4_tab]
        mov     esi, V4_TAB_SLOTS
.Lv4cf_lp:
        mov     rdx, r11
        shl     rdx, 4
        add     rdx, rcx
        cmp     word ptr [rdx+12], r10w
        jne     .Lv4cf_free
        mov     rax, [rdx]
        shl     rax, 16
        shr     rax, 16
        cmp     rax, r9
        je      .Lv4cf_hit
        inc     r11d
        and     r11d, V4_TAB_SLOTS-1
        dec     esi
        jnz     .Lv4cf_lp
.Lv4cf_free:
        xor     eax, eax
        ret
.Lv4cf_hit:
        mov     eax, 1
        ret

# ---------------------------------------------------------------------
# v4_exp_tok(rsi=token (validated), rdi=dst, rdx=dstend, r8d=mode 0 text/1 ctx)
#   -> rax = dst' or 0 (corrupt/overflow); ecx = token length
# ---------------------------------------------------------------------
v4_exp_tok:
        movzx   eax, byte ptr [rsi]
        cmp     eax, 0x80
        jb      .Lv4xt_sd1
        cmp     eax, 0xC0
        jb      .Lv4xt_lit
        cmp     eax, 0xE0
        jb      .Lv4xt_sd2
        cmp     eax, 0xF0
        jb      .Lv4xt_sd3
        # ---- CA48 ----
        mov     r9d, [rsi+1]
        movzx   r10d, word ptr [rsi+5]
        shl     r10, 32
        or      r9, r10
        push    r9
        call    v4_ca_find
        pop     r9
        test    eax, eax
        jz      .Lv4xt_undef
        test    byte ptr [rdx+15], 1
        jnz     .Lv4xt_ambig
        # found: rdx = slot but rdx is also dstend -> reload dstend afterwards
        mov     r10, rdx                    # slot
        movzx   ecx, word ptr [r10+6]       # len
        mov     r11d, [r10+8]               # arena off
        movzx   eax, byte ptr [r10+14]
        inc     eax
        cmp     eax, [rip+v4_maxdepth]
        jbe     .Lv4xt_nodp
        mov     [rip+v4_maxdepth], eax
.Lv4xt_nodp:
        lea     rsi, [rip+v4_arena]
        add     rsi, r11
        mov     rax, [rip+v4_dstend]
        mov     rdx, rax
        mov     rax, rdx
        sub     rax, rdi
        cmp     rax, rcx
        jb      .Lv4xt_err
        rep movsb
        mov     rax, rdi
        mov     ecx, 7
        ret
.Lv4xt_undef:
        or      dword ptr [rip+v4_flags], V4F_UNDEF
        mov     rdx, [rip+v4_dstend]
        lea     rsi, [rip+v4_s_undef]
        mov     ecx, 6
        mov     r11d, 1
        call    v4_ph
        mov     ecx, 7
        ret
.Lv4xt_ambig:
        or      dword ptr [rip+v4_flags], V4F_AMBIG
        mov     rdx, [rip+v4_dstend]
        lea     rsi, [rip+v4_s_ambig]
        mov     ecx, 10
        mov     r11d, 1
        call    v4_ph
        mov     ecx, 7
        ret
.Lv4xt_lit:
        and     eax, 0x3F
        lea     ecx, [rax+1]
        push    rcx
        inc     rsi
        call    v4_expand_lit
        pop     rcx
        inc     ecx
        ret
.Lv4xt_sd1:
        mov     r9d, eax
        mov     r11d, 1
        jmp     .Lv4xt_sd
.Lv4xt_sd2:
        shl     eax, 8
        and     eax, 0x1F00
        movzx   r9d, byte ptr [rsi+1]
        or      r9d, eax
        add     r9d, 128
        mov     r11d, 2
        jmp     .Lv4xt_sd
.Lv4xt_sd3:
        mov     r9d, eax
        and     r9d, 0x0F
        shl     r9d, 16
        movzx   eax, byte ptr [rsi+1]
        shl     eax, 8
        or      r9d, eax
        movzx   eax, byte ptr [rsi+2]
        or      r9d, eax
        add     r9d, 8320
        mov     r11d, 3
.Lv4xt_sd:
        cmp     r9d, SD_COUNT
        jae     .Lv4xt_unk
        lea     r10, [rip+sd_tab]
        lea     r10, [r10+r9*8]
        movzx   eax, byte ptr [r10+6]
        test    eax, eax
        jz      .Lv4xt_unk
        test    r8d, r8d
        jnz     .Lv4xt_cm
        cmp     eax, 1
        jne     .Lv4xt_err
        jmp     .Lv4xt_cp
.Lv4xt_cm:
        cmp     eax, 2
        jne     .Lv4xt_err
.Lv4xt_cp:
        mov     esi, [r10]
        lea     rax, [rip+sd_text]
        add     rsi, rax
        movzx   ecx, word ptr [r10+4]
        mov     rax, rdx
        sub     rax, rdi
        cmp     rax, rcx
        jb      .Lv4xt_err
        rep movsb
        mov     rax, rdi
        mov     ecx, r11d
        ret
.Lv4xt_unk:
        or      dword ptr [rip+v4_flags], V4F_SDUNK
        push    r11
        lea     rsi, [rip+v4_s_sd]
        mov     ecx, 3
        mov     r11d, 0
        call    v4_ph
        pop     rcx
        ret
.Lv4xt_err:
        xor     eax, eax
        mov     ecx, r11d
        ret

        .section .bss
        .balign 8
v4_dstend:      .skip 8
        .text

# ---------------------------------------------------------------------
# v4_expand_seq(rsi=ptr, rcx=len, rdi=dst, rdx=dstend, r8d=mode) -> rax=dst' / 0
# ---------------------------------------------------------------------
v4_expand_seq:
        push    rbx
        push    r12
        push    r13
        mov     [rip+v4_dstend], rdx
        mov     r13d, r8d
        mov     rbx, rsi
        lea     r12, [rsi+rcx]
.Lv4es_lp:
        cmp     rbx, r12
        jae     .Lv4es_ok
        mov     rsi, rbx
        mov     r10, r12
        call    v4_toklen
        test    eax, eax
        jz      .Lv4es_bad
        mov     rsi, rbx
        mov     rdx, [rip+v4_dstend]
        mov     r8d, r13d
        call    v4_exp_tok
        test    rax, rax
        jz      .Lv4es_bad
        mov     rdi, rax
        mov     ecx, ecx
        add     rbx, rcx
        jmp     .Lv4es_lp
.Lv4es_ok:
        mov     rax, rdi
        pop     r13
        pop     r12
        pop     rbx
        ret
.Lv4es_bad:
        xor     eax, eax
        pop     r13
        pop     r12
        pop     rbx
        ret

# ---------------------------------------------------------------------
# civil time: v4_civil(rax = local unix seconds) -> rax = ts_key
#   (YYYY<<40)|(MM<<32)|(DD<<24)|(HH<<16)|(mm<<8)|ss
# ---------------------------------------------------------------------
v4_civil:
        mov     r8, rax
        xor     edx, edx
        mov     rcx, 86400
        div     rcx
        mov     r9, rdx                     # seconds of day
        add     rax, 719468                 # z
        xor     edx, edx
        mov     rcx, 146097
        div     rcx
        mov     r10, rax                    # era
        mov     r11, rdx                    # doe
        mov     rax, r11
        xor     edx, edx
        mov     rcx, 1460
        div     rcx
        mov     rsi, rax                    # doe/1460
        mov     rax, r11
        xor     edx, edx
        mov     rcx, 36524
        div     rcx
        mov     rdi, rax                    # doe/36524
        mov     rax, r11
        xor     edx, edx
        mov     rcx, 146096
        div     rcx                         # doe/146096
        mov     rcx, r11
        sub     rcx, rsi
        add     rcx, rdi
        sub     rcx, rax
        mov     rax, rcx
        xor     edx, edx
        mov     rcx, 365
        div     rcx
        mov     rsi, rax                    # yoe
        imul    rax, r10, 400
        add     rax, rsi                    # y (before month adj)
        mov     r10, rax
        mov     rax, rsi
        imul    rcx, rsi, 365
        shr     rax, 2
        add     rcx, rax
        mov     rax, rsi
        xor     edx, edx
        mov     rdi, 100
        div     rdi
        sub     rcx, rax
        mov     rax, r11
        sub     rax, rcx                    # doy
        mov     r11, rax
        lea     rax, [rax+rax*4+2]
        xor     edx, edx
        mov     rcx, 153
        div     rcx
        mov     rsi, rax                    # mp
        imul    rax, rax, 153
        add     rax, 2
        xor     edx, edx
        mov     rcx, 5
        div     rcx
        mov     rdi, r11
        sub     rdi, rax
        inc     rdi                         # d
        cmp     rsi, 10
        jb      .Lv4cv_lt
        sub     rsi, 9
        jmp     .Lv4cv_m
.Lv4cv_lt:
        add     rsi, 3
.Lv4cv_m:
        cmp     rsi, 2
        ja      .Lv4cv_noadj
        inc     r10
.Lv4cv_noadj:
        mov     rax, r9
        xor     edx, edx
        mov     rcx, 3600
        div     rcx                         # rax=HH rdx=rem
        mov     r8, rax
        mov     rax, rdx
        xor     edx, edx
        mov     rcx, 60
        div     rcx                         # rax=mm rdx=ss
        shl     r10, 40
        shl     rsi, 32
        or      r10, rsi
        shl     rdi, 24
        or      r10, rdi
        shl     r8, 16
        or      r10, r8
        shl     rax, 8
        or      r10, rax
        or      r10, rdx
        mov     rax, r10
        ret

# ---------------------------------------------------------------------
# v4_firstword(rsi=ptr, rcx=len) -> rax = word ptr, rdx = word len
# whitespace = 0x09..0x0D and 0x20
# ---------------------------------------------------------------------
v4_firstword:
        lea     r8, [rsi+rcx]
.Lv4fw_skip:
        cmp     rsi, r8
        jae     .Lv4fw_empty
        movzx   eax, byte ptr [rsi]
        cmp     eax, 0x20
        je      .Lv4fw_s
        lea     edx, [rax-9]
        cmp     edx, 4
        ja      .Lv4fw_go
.Lv4fw_s:
        inc     rsi
        jmp     .Lv4fw_skip
.Lv4fw_go:
        mov     r9, rsi
.Lv4fw_w:
        cmp     rsi, r8
        jae     .Lv4fw_end
        movzx   eax, byte ptr [rsi]
        cmp     eax, 0x20
        je      .Lv4fw_end
        lea     edx, [rax-9]
        cmp     edx, 4
        jbe     .Lv4fw_end
        inc     rsi
        jmp     .Lv4fw_w
.Lv4fw_end:
        mov     rax, r9
        mov     rdx, rsi
        sub     rdx, r9
        ret
.Lv4fw_empty:
        mov     rax, rsi
        xor     edx, edx
        ret

# ---------------------------------------------------------------------
# v4_resolve_ctx(rdi=act ptr, rsi=act len) : resolves v4_curctx into v4_row
#   -> eax 0 ok / -1 corrupt
# ---------------------------------------------------------------------
v4_resolve_ctx:
        push    rbx
        push    r12
        lea     r12, [rip+v4_row]
        cmp     qword ptr [rip+v4_curctx_len], 1
        jne     .Lv4rc_exp
        cmp     byte ptr [rip+v4_curctx], 1
        jne     .Lv4rc_exp
        # derived bash context: first word of the payload
        mov     rcx, rsi
        mov     rsi, rdi
        call    v4_firstword
        lea     rcx, [rip+v4_s_bash]
        mov     [r12+8], rcx
        mov     qword ptr [r12+16], 4
        mov     [r12+24], rax
        mov     [r12+32], rdx
        xor     eax, eax
        jmp     .Lv4rc_ret
.Lv4rc_exp:
        lea     rsi, [rip+v4_curctx]
        mov     rcx, [rip+v4_curctx_len]
        lea     rdi, [rip+v4_ctxbuf]
        lea     rdx, [rdi+V4_CTX_MAX]
        movzx   eax, byte ptr [rsi]
        xor     r8d, r8d
        cmp     eax, 0x80
        jb      .Lv4rc_sd
        cmp     eax, 0xC0
        jb      .Lv4rc_go
        cmp     eax, 0xF0
        je      .Lv4rc_go
.Lv4rc_sd:
        mov     r8d, 1
.Lv4rc_go:
        call    v4_expand_seq
        test    rax, rax
        jz      .Lv4rc_bad
        mov     [rip+v4_exp_end], rax
        lea     rbx, [rip+v4_ctxbuf]        # start
        mov     rcx, rax
        sub     rcx, rbx                    # total len
        mov     rsi, rbx
.Lv4rc_f:
        test    rcx, rcx
        jz      .Lv4rc_nous
        cmp     byte ptr [rsi], 0x1F
        je      .Lv4rc_found
        inc     rsi
        dec     rcx
        jmp     .Lv4rc_f
.Lv4rc_found:
        mov     rax, rsi
        sub     rax, rbx                    # tag len
        mov     [r12+8], rbx
        mov     [r12+16], rax
        lea     rdx, [rsi+1]
        mov     [r12+24], rdx
        dec     rcx
        mov     [r12+32], rcx
        xor     eax, eax
        jmp     .Lv4rc_ret
.Lv4rc_nous:                                # no 0x1F: only a placeholder is legal
        lea     rax, [rip+v4_ctxbuf]
        mov     rcx, [rip+v4_exp_end]
        sub     rcx, rax
        cmp     rcx, 3
        jb      .Lv4rc_bad
        cmp     byte ptr [rax], 0xE2
        jne     .Lv4rc_bad
        cmp     byte ptr [rax+1], 0x9F
        jne     .Lv4rc_bad
        cmp     byte ptr [rax+2], 0xA8
        jne     .Lv4rc_bad
        lea     rcx, [rip+v4_s_q]
        mov     [r12+8], rcx
        mov     qword ptr [r12+16], 1
        mov     [r12+24], rax
        mov     rax, [rip+v4_exp_end]
        lea     rcx, [rip+v4_ctxbuf]
        sub     rax, rcx
        mov     [r12+32], rax
        xor     eax, eax
        jmp     .Lv4rc_ret
.Lv4rc_bad:
        mov     eax, -1
.Lv4rc_ret:
        pop     r12
        pop     rbx
        ret

        .section .bss
        .balign 8
v4_exp_end:     .skip 8
        .text

# ---------------------------------------------------------------------
# v4_walk(rdi=buf, rsi=len, rdx=callback) -> eax
#   0 ok (flags in v4_flags) / -1 not a (supported) v4 file / -2 bad hash_alg
#   callback(rdi=&v4_row) -> eax != 0 stops the walk.  Strings in v4_row stay
#   valid only until the callback returns.
# ---------------------------------------------------------------------
v4_walk:
        push    rbx
        push    rbp
        push    r12
        push    r13
        push    r14
        push    r15
        mov     [rip+v4_cb], rdx
        mov     dword ptr [rip+v4_flags], 0
        cmp     rsi, V4_HDR_SZ
        jb      .Lv4w_nothdr
        cmp     dword ptr [rdi], 0x4B474F4C         # "LOGK"
        jne     .Lv4w_nothdr
        cmp     byte ptr [rdi+4], 4
        jne     .Lv4w_nothdr
        cmp     byte ptr [rdi+9], 1
        jne     .Lv4w_badhash
        movzx   eax, word ptr [rdi+6]
        mov     [rip+v4_hflags], rax
        movzx   ecx, byte ptr [rdi+8]
        mov     [rip+v4_hsdrev], rcx
        cmp     ecx, SD_REV
        jbe     .Lv4w_rev_ok
        or      dword ptr [rip+v4_flags], V4F_NEWER
.Lv4w_rev_ok:
        movsx   rcx, word ptr [rdi+10]
        mov     [rip+v4_tz], rcx
        mov     r14d, [rdi+12]                      # t
        mov     rbx, rdi                            # cursor (set below)
        lea     r12, [rdi+rsi]                      # end
        mov     r13, rdi                            # base
        test    eax, 4
        jz      .Lv4w_nofoot
        cmp     rsi, V4_HDR_SZ+12
        jb      .Lv4w_nofoot
        mov     ecx, [r12-8]                        # footer_len
        cmp     dword ptr [r12-4], 0x494B474C       # "LGKI"
        jne     .Lv4w_nofoot
        cmp     ecx, 12
        jb      .Lv4w_nofoot
        lea     rax, [rsi-V4_HDR_SZ]
        cmp     rcx, rax
        ja      .Lv4w_nofoot
        sub     r12, rcx
.Lv4w_nofoot:
        # fresh decoder state (dictionary generation)
        movzx   eax, word ptr [rip+v4_gen]
        inc     ax
        jnz     .Lv4w_gen_ok
        push    rdi
        lea     rdi, [rip+v4_tab]
        mov     ecx, V4_TAB_SLOTS*2
        xor     eax, eax
        rep stosq
        pop     rdi
        mov     eax, 1
.Lv4w_gen_ok:
        movzx   eax, ax
        mov     [rip+v4_gen], rax
        mov     qword ptr [rip+v4_tab_n], 0
        mov     qword ptr [rip+v4_arena_used], 0
        mov     qword ptr [rip+v4_rowno], 0
        mov     qword ptr [rip+v4_curctx_len], 1
        mov     byte ptr [rip+v4_curctx], 0
        lea     rbx, [r13+V4_HDR_SZ]
.Lv4w_lp:
        cmp     rbx, r12
        jae     .Lv4w_ok
        movzx   eax, byte ptr [rbx]
        mov     ecx, eax
        shr     ecx, 6
        test    ecx, ecx
        jz      .Lv4w_rec
        cmp     ecx, 1
        je      .Lv4w_def
        cmp     ecx, 2
        je      .Lv4w_sync
        # PAD
        cmp     eax, 0xC0
        jne     .Lv4w_corrupt
        inc     rbx
        jmp     .Lv4w_lp

# ----- REC -----
.Lv4w_rec:
        mov     r15d, eax                           # control
        inc     rbx
        mov     ecx, eax
        shr     ecx, 4
        and     ecx, 3
        jz      .Lv4w_dt_done
        cmp     ecx, 1
        je      .Lv4w_dt1
        cmp     ecx, 2
        je      .Lv4w_dt2
        lea     rax, [rbx+4]                        # absolute u32
        cmp     rax, r12
        ja      .Lv4w_corrupt
        mov     r14d, [rbx]
        mov     rbx, rax
        jmp     .Lv4w_dt_done
.Lv4w_dt1:
        cmp     rbx, r12
        jae     .Lv4w_corrupt
        movzx   eax, byte ptr [rbx]
        inc     rbx
        add     r14, rax
        jmp     .Lv4w_dt_done
.Lv4w_dt2:
        mov     rsi, rbx
        mov     rdx, r12
        call    v4_leb
        cmp     rax, -1
        je      .Lv4w_corrupt
        mov     rbx, rsi
        add     r14, rax
.Lv4w_dt_done:
        test    r15d, 8
        jz      .Lv4w_noctx
        mov     rsi, rbx
        mov     r10, r12
        call    v4_toklen
        test    eax, eax
        jz      .Lv4w_corrupt
        mov     ecx, eax
        cmp     ecx, 72
        ja      .Lv4w_corrupt
        mov     [rip+v4_curctx_len], rcx
        lea     rdi, [rip+v4_curctx]
        mov     rsi, rbx
        add     rbx, rcx
        rep movsb
.Lv4w_noctx:
        mov     ebp, r15d
        and     ebp, 7
        cmp     ebp, 7
        jne     .Lv4w_len_ok
        mov     rsi, rbx
        mov     rdx, r12
        call    v4_leb
        cmp     rax, -1
        je      .Lv4w_corrupt
        mov     rbx, rsi
        mov     rbp, rax
.Lv4w_len_ok:
        mov     rax, r12
        sub     rax, rbx
        cmp     rbp, rax
        ja      .Lv4w_corrupt
        mov     rsi, rbx
        mov     rcx, rbp
        lea     rdi, [rip+v4_actbuf]
        lea     rdx, [rdi+V4_ACT_MAX]
        xor     r8d, r8d
        call    v4_expand_seq
        test    rax, rax
        jz      .Lv4w_corrupt
        lea     rcx, [rip+v4_actbuf]
        sub     rax, rcx
        mov     r15, rax                            # act len
        add     rbx, rbp
        lea     rdi, [rip+v4_actbuf]
        mov     rsi, r15
        call    v4_resolve_ctx
        test    eax, eax
        jnz     .Lv4w_corrupt
        lea     r8, [rip+v4_row]
        lea     rax, [rip+v4_actbuf]
        mov     [r8+40], rax
        mov     [r8+48], r15
        mov     rax, [rip+v4_tz]
        imul    rax, rax, 60
        lea     rcx, [r14+V4_EPOCH]
        add     rax, rcx
        call    v4_civil
        lea     r8, [rip+v4_row]
        mov     [r8], rax
        inc     qword ptr [rip+v4_rowno]
        mov     rax, [rip+v4_rowno]
        mov     [r8+56], rax
        mov     rdi, r8
        call    [rip+v4_cb]
        test    eax, eax
        jnz     .Lv4w_stop
        jmp     .Lv4w_lp

# ----- DEF -----
.Lv4w_def:
        cmp     eax, 0x40
        jne     .Lv4w_corrupt
        lea     rsi, [rbx+1]
        mov     rdx, r12
        call    v4_leb
        cmp     rax, -1
        je      .Lv4w_corrupt
        mov     rbp, rax                            # body len
        mov     rbx, rsi
        mov     rax, r12
        sub     rax, rbx
        cmp     rbp, rax
        ja      .Lv4w_corrupt
        mov     qword ptr [rip+v4_maxdepth], 0
        mov     rsi, rbx
        mov     rcx, rbp
        lea     rdi, [rip+v4_defbuf]
        lea     rdx, [rdi+V4_DEF_MAX]
        xor     r8d, r8d
        call    v4_expand_seq
        test    rax, rax
        jz      .Lv4w_corrupt
        cmp     qword ptr [rip+v4_maxdepth], V4_MAX_DEPTH
        ja      .Lv4w_corrupt
        lea     rsi, [rip+v4_defbuf]
        mov     rcx, rax
        sub     rcx, rsi
        mov     r15, rcx                            # expansion length
        call    v4_h64
        shr     rax, 16
        mov     r9, rax                             # ptr48
        call    v4_ca_find
        test    eax, eax
        jnz     .Lv4w_def_exist
        # insert
        cmp     qword ptr [rip+v4_tab_n], V4_TAB_MAXN
        jae     .Lv4w_corrupt
        mov     rax, [rip+v4_arena_used]
        lea     rcx, [rax+r15]
        cmp     rcx, V4_ARENA_SZ
        ja      .Lv4w_corrupt
        mov     [rip+v4_arena_used], rcx
        mov     r10, rax                            # arena offset
        mov     rcx, r15
        shl     rcx, 48
        or      rcx, r9
        mov     [rdx], rcx
        mov     [rdx+8], r10d
        movzx   eax, word ptr [rip+v4_gen]
        mov     [rdx+12], ax
        mov     rax, [rip+v4_maxdepth]
        mov     [rdx+14], al                        # depth (flags byte cleared below)
        mov     byte ptr [rdx+15], 0
        inc     qword ptr [rip+v4_tab_n]
        lea     rdi, [rip+v4_arena]
        add     rdi, r10
        lea     rsi, [rip+v4_defbuf]
        mov     rcx, r15
        rep movsb
        add     rbx, rbp
        jmp     .Lv4w_lp
.Lv4w_def_exist:
        movzx   eax, word ptr [rdx+6]
        cmp     rax, r15
        jne     .Lv4w_def_amb
        mov     esi, [rdx+8]
        lea     rdi, [rip+v4_arena]
        add     rsi, rdi
        lea     rdi, [rip+v4_defbuf]
        mov     rcx, r15
        repe cmpsb
        jne     .Lv4w_def_amb
        add     rbx, rbp
        jmp     .Lv4w_lp
.Lv4w_def_amb:
        mov     byte ptr [rdx+15], 1
        or      dword ptr [rip+v4_flags], V4F_AMBIG
        add     rbx, rbp
        jmp     .Lv4w_lp

# ----- SYNC -----
.Lv4w_sync:
        cmp     eax, 0x80
        jne     .Lv4w_corrupt
        lea     rax, [rbx+7]
        cmp     rax, r12
        ja      .Lv4w_corrupt
        mov     r14d, [rbx+1]
        movsx   rcx, word ptr [rbx+5]
        mov     [rip+v4_tz], rcx
        lea     rsi, [rbx+7]
        mov     r10, r12
        call    v4_toklen
        test    eax, eax
        jz      .Lv4w_corrupt
        mov     ecx, eax
        cmp     ecx, 72
        ja      .Lv4w_corrupt
        mov     [rip+v4_curctx_len], rcx
        lea     rdi, [rip+v4_curctx]
        lea     rbx, [rbx+7]
        mov     rsi, rbx
        add     rbx, rcx
        rep movsb
        jmp     .Lv4w_lp

.Lv4w_ok:
        xor     eax, eax
        jmp     .Lv4w_ret
.Lv4w_stop:
        xor     eax, eax
        jmp     .Lv4w_ret
.Lv4w_corrupt:
        or      dword ptr [rip+v4_flags], V4F_CORRUPT
        xor     eax, eax
        jmp     .Lv4w_ret
.Lv4w_nothdr:
        mov     eax, -1
        jmp     .Lv4w_ret
.Lv4w_badhash:
        mov     eax, -2
.Lv4w_ret:
        pop     r15
        pop     r14
        pop     r13
        pop     r12
        pop     rbp
        pop     rbx
        ret

