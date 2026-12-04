# ---------------------------------------------------------------------
# LK_CREATION_STYLE / LK_MERGE_NAME (lk-asm 0.3.0)
#   session (default) one file per run | hourly YYYYMMDDhh | daily YYYYMMDD
#   monthly YYYYMM | yearly YYYY | unified "unified"
# ---------------------------------------------------------------------
        .section .rodata
s_st_session:   .asciz "session"
s_st_hourly:    .asciz "hourly"
s_st_daily:     .asciz "daily"
s_st_monthly:   .asciz "monthly"
s_st_yearly:    .asciz "yearly"
s_st_unified:   .asciz "unified"
s_fm_hourly:    .asciz "YYYYMMDDhh"
s_fm_daily:     .asciz "YYYYMMDD"
s_fm_monthly:   .asciz "YYYYMM"
s_fm_yearly:    .asciz "YYYY"
s_fm_unified:   .asciz "unified"
s_merge_def:    .asciz "merged"
        .balign 8
style_names:    .quad s_st_session, s_st_hourly, s_st_daily, s_st_monthly, s_st_yearly, s_st_unified, 0
style_fmts:     .quad 0, s_fm_hourly, s_fm_daily, s_fm_monthly, s_fm_yearly, s_fm_unified
        .text

# validate_style(): sets cfg_style, eff_fmt_ptr, merge_name_ptr from the parsed settings
validate_style:
        push    rbx
        push    r12
        mov     qword ptr [rip+cfg_style], 0
        mov     rax, [rip+name_fmt_ptr]
        mov     [rip+eff_fmt_ptr], rax
        mov     r12, [rip+cfg_style_ptr]
        test    r12, r12
        jz      .Lvs_merge
        xor     ebx, ebx
.Lvs_l:
        lea     rax, [rip+style_names]
        mov     rsi, [rax+rbx*8]
        test    rsi, rsi
        jz      .Lvs_merge
        mov     rdi, r12
        call    streq
        test    eax, eax
        jnz     .Lvs_hit
        inc     ebx
        jmp     .Lvs_l
.Lvs_hit:
        mov     [rip+cfg_style], rbx
        test    rbx, rbx
        jz      .Lvs_merge
        lea     rax, [rip+style_fmts]
        mov     rax, [rax+rbx*8]
        mov     [rip+eff_fmt_ptr], rax
.Lvs_merge:
        lea     rax, [rip+s_merge_def]
        mov     [rip+merge_name_ptr], rax
        mov     rsi, [rip+cfg_merge_ptr]
        test    rsi, rsi
        jz      .Lvs_done
        xor     ecx, ecx
.Lvs_m1:
        movzx   eax, byte ptr [rsi+rcx]
        test    eax, eax
        jz      .Lvs_m3
        cmp     al, '0'
        jb      .Lvs_m2
        cmp     al, '9'
        jbe     .Lvs_mok
.Lvs_m2:
        cmp     al, '_'
        je      .Lvs_mok
        cmp     al, '-'
        je      .Lvs_mok
        cmp     al, '.'
        je      .Lvs_mok
        or      al, 0x20
        cmp     al, 'a'
        jb      .Lvs_done
        cmp     al, 'z'
        ja      .Lvs_done
.Lvs_mok:
        inc     ecx
        cmp     ecx, 64
        ja      .Lvs_done
        jmp     .Lvs_m1
.Lvs_m3:
        test    ecx, ecx
        jz      .Lvs_done
        cmp     byte ptr [rsi], '.'
        je      .Lvs_done
        mov     [rip+merge_name_ptr], rsi
.Lvs_done:
        pop     r12
        pop     rbx
        ret

# v4_cnt_cb(rdi=row): counts rows of an existing file
v4_cnt_cb:
        inc     qword ptr [rip+v4w_count]
        xor     eax, eax
        ret

# ---------------------------------------------------------------------
# v4_reopen(edi=fd [exclusively locked], pathbuf = its path) -> eax 0 reusable / 1 not
# A v4 file is appended to only when it was closed cleanly, was written by this SD
# revision, is not an archive and decodes without any damage.  The writer then starts
# with an empty dictionary and a forced SYNC frame, so nothing of the old state is needed.
# ---------------------------------------------------------------------
v4_reopen:
        push    rbx
        push    r12
        push    r13
        mov     ebx, edi
        mov     eax, SYS_pread64
        mov     edi, ebx
        lea     rsi, [rip+logk_hdr]
        mov     edx, V4_HDR_SZ
        xor     r10d, r10d
        syscall
        cmp     rax, V4_HDR_SZ
        jne     .Lvr_no
        lea     rdi, [rip+logk_hdr]
        cmp     dword ptr [rdi], 0x4B474F4C
        jne     .Lvr_no
        cmp     byte ptr [rdi+4], 4
        jne     .Lvr_no
        cmp     byte ptr [rdi+8], SD_REV
        jne     .Lvr_no
        cmp     byte ptr [rdi+9], 1
        jne     .Lvr_no
        movzx   eax, word ptr [rdi+6]
        test    eax, 2                      # CLEAN
        jz      .Lvr_no
        test    eax, 4                      # ARCHIVE
        jnz     .Lvr_no
        lea     rdi, [rip+pathbuf]
        call    map_file_priv
        test    rax, rax
        jz      .Lvr_no
        mov     r12, rax
        mov     r13, rdx
        mov     qword ptr [rip+v4w_count], 0
        mov     rdi, r12
        mov     rsi, r13
        lea     rdx, [rip+v4_cnt_cb]
        call    v4_walk
        mov     ebx, ebx
        push    rax
        mov     rdi, r12
        mov     rsi, r13
        call    unmap_file
        pop     rax
        test    eax, eax
        jnz     .Lvr_no
        test    dword ptr [rip+v4_flags], V4F_CORRUPT|V4F_SDUNK|V4F_AMBIG|V4F_NEWER|V4F_UNDEF
        jnz     .Lvr_no
        # writer state: empty dictionary, forced SYNC on the first row
        lea     rdi, [rip+logk_hdr]
        mov     eax, [rdi+16]
        mov     [rip+v4w_last_t], rax
        mov     [rip+v4w_prev_t], rax
        mov     qword ptr [rip+v4w_tz], 0x7FFF
        mov     qword ptr [rip+v4w_n], 0
        mov     qword ptr [rip+v4w_cur_len], 1
        mov     byte ptr [rip+v4w_cur], 0
        movzx   eax, word ptr [rdi+6]
        and     eax, ~2                     # no longer CLEAN while we write
        mov     [rdi+6], ax
        mov     [rip+fd], rbx
        xor     esi, esi
        call    v4_patch_hdr
        mov     eax, SYS_flock
        mov     edi, ebx
        mov     esi, 1                      # LOCK_SH (keeps other writers out of EX)
        syscall
        mov     eax, SYS_lseek
        mov     edi, ebx
        xor     esi, esi
        mov     edx, 2                      # SEEK_END
        syscall
        xor     eax, eax
        jmp     .Lvr_ret
.Lvr_no:
        mov     eax, 1
.Lvr_ret:
        pop     r13
        pop     r12
        pop     rbx
        ret
