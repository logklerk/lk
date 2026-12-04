# ---------------------------------------------------------------------
# Filename formatting & file open (LOGKLERK\x02\x00 header or CSV header)
# ---------------------------------------------------------------------
format_name:
        push    rbx
        push    r12
        lea     rdx, [rip+pathbuf+PATHMAX-1]
        mov     rsi, [rip+eff_fmt_ptr]
        xor     r12d, r12d
.Lfn_loop:
        mov     al, [rsi]
        test    al, al
        jz      .Lfn_ext
        lea     r8, [rip+fn_tab]
        xor     r9d, r9d
.Lfn_try:
        cmp     r9d, 7
        jae     .Lfn_lit
        xor     ecx, ecx
        movzx   r10d, byte ptr [r8+4]
.Lfn_cmp:
        cmp     ecx, r10d
        jae     .Lfn_match
        mov     al, [r8+rcx]
        cmp     al, [rsi+rcx]
        jne     .Lfn_next
        inc     ecx
        jmp     .Lfn_cmp
.Lfn_next:
        add     r8, 8
        inc     r9d
        jmp     .Lfn_try
.Lfn_match:
        movzx   r10d, byte ptr [r8+5]
        movzx   r11d, byte ptr [r8+6]
        cmp     r9d, 1
        jne     .Lfn_nomm
        test    r12d, r12d
        jz      .Lfn_nomm
        mov     r10d, 10
.Lfn_nomm:
        xor     r12d, r12d
        cmp     r9d, 3
        je      .Lfn_hh
        cmp     r9d, 6
        jne     .Lfn_adv
.Lfn_hh:
        mov     r12d, 1
.Lfn_adv:
        movzx   ecx, byte ptr [r8+4]
        add     rsi, rcx
        lea     rbx, [rip+tsbuf]
        add     rbx, r10
.Lfn_cp:
        test    r11d, r11d
        jz      .Lfn_loop
        cmp     rdi, rdx
        jae     .Lfn_ovf
        mov     al, [rbx]
        mov     [rdi], al
        inc     rdi
        inc     rbx
        dec     r11d
        jmp     .Lfn_cp
.Lfn_lit:
        xor     r12d, r12d
        mov     al, [rsi]
        inc     rsi
        cmp     al, '/'
        jne     .Lfn_lit2
        mov     al, '_'
.Lfn_lit2:
        cmp     rdi, rdx
        jae     .Lfn_ovf
        mov     [rdi], al
        inc     rdi
        jmp     .Lfn_loop
.Lfn_ext:
        mov     rax, [rip+name_seq]         # collision suffix: NAME_<n>.ext
        test    rax, rax
        jz      .Lfn_ext2
        lea     r8, [rdi+4]
        cmp     r8, rdx
        jae     .Lfn_ovf
        mov     byte ptr [rdi], '_'
        inc     rdi
        mov     ecx, 1
        cmp     rax, 10
        jb      .Lfn_sq
        mov     ecx, 2
.Lfn_sq:
        push    rdx
        call    write_dec                   # advances rdi
        pop     rdx
.Lfn_ext2:
        mov     rsi, [rip+ext_ptr]
.Lfn_e:
        mov     al, [rsi]
        test    al, al
        jz      .Lfn_done
        cmp     rdi, rdx
        jae     .Lfn_ovf
        mov     [rdi], al
        inc     rdi
        inc     rsi
        jmp     .Lfn_e
.Lfn_done:
        cmp     rdi, rdx
        jae     .Lfn_ovf
        mov     byte ptr [rdi], 0
        mov     rax, rdi
        pop     r12
        pop     rbx
        ret
.Lfn_ovf:
        xor     eax, eax
        pop     r12
        pop     rbx
        ret

# write_logk_header(edi=fd): builds & writes 64-byte LOGKLERK\x02\x00 header from tsbuf
write_logk_header:
        push    rbx
        mov     ebx, edi
        lea     rdi, [rip+logk_hdr]
        xor     eax, eax
        mov     ecx, 8
        rep stosq                           # zero all 64 bytes

        lea     rdi, [rip+logk_hdr]
        mov     rax, [rip+logk_magic_v2]
        mov     [rdi], rax                  # +0..+7: "LOGKLERK"
        movzx   eax, word ptr [rip+logk_magic_v2+8]
        mov     [rdi+LOGK_OFF_VER], ax      # +8..+9: version 2.0
        mov     qword ptr [rdi+LOGK_OFF_DATA_OFF], LOGK_HDR_SZ
        mov     dword ptr [rdi+LOGK_OFF_CODEC], 2

        lea     rsi, [rip+tsbuf]
        call    ts14_to_key
        mov     rcx, rax
        shr     rcx, 40                     # YYYY
        and     ecx, 0x7FFF
        shl     ecx, 9
        mov     rdx, rax
        shr     rdx, 32                     # MM
        and     edx, 0xF
        shl     edx, 5
        or      ecx, edx
        shr     rax, 24                     # DD
        and     eax, 0x1F
        or      eax, ecx
        mov     [rdi+LOGK_OFF_META_DATE], eax

        mov     edi, ebx
        lea     rsi, [rip+logk_hdr]
        mov     edx, LOGK_HDR_SZ
        call    write_all
        pop     rbx
        ret

# ensure_open() -> rax = 0 ok / -1 fail
# One log file per SESSION (= one run of lk): <LK_DIR>/<LK_NAME_FORMAT>.<ext>,
# default YYYYMMDDhhmmss.logk. Created with O_EXCL; if the name is taken (two runs
# in the same second) NAME_1, NAME_2 ... is tried, so an existing log is never
# overwritten or appended to by another session.
ensure_open:
        cmp     qword ptr [rip+fd], 0
        jge     .Leo_ok                     # session file already open
        mov     qword ptr [rip+name_seq], 0
        mov     qword ptr [rip+eo_exist], 0
        cmp     qword ptr [rip+cfg_style], 0
        jne     .Leo_period
.Leo_try:
        lea     rdi, [rip+pathbuf]
        add     rdi, [rip+dir_len]
        call    format_name
        test    rax, rax
        jz      .Leo_fail
        mov     eax, SYS_open
        lea     rdi, [rip+pathbuf]
        mov     esi, O_WRONLY|O_CREAT|O_EXCL|O_APPEND|O_CLOEXEC|O_NOFOLLOW
        cmp     qword ptr [rip+wr_mode], 3
        jne     .Leo_flags
        and     esi, ~O_APPEND              # v4: pwrite() header patches need a non-append fd
.Leo_flags:
        mov     edx, 0600
        syscall
        cmp     rax, EEXIST_NEG
        jne     .Leo_chk
        inc     qword ptr [rip+name_seq]
        cmp     qword ptr [rip+name_seq], 99
        jbe     .Leo_try
        jmp     .Leo_fail
# period styles (hourly/daily/monthly/yearly/unified): reuse the file of the current period
.Leo_period:
.Leo_pt:
        lea     rdi, [rip+pathbuf]
        add     rdi, [rip+dir_len]
        call    format_name
        test    rax, rax
        jz      .Leo_fail
        mov     qword ptr [rip+eo_exist], 0
        mov     eax, SYS_open
        lea     rdi, [rip+pathbuf]
        mov     esi, O_WRONLY|O_CREAT|O_APPEND|O_CLOEXEC|O_NOFOLLOW
        cmp     qword ptr [rip+wr_mode], 3
        jne     .Leo_pf
        mov     esi, 2|O_CREAT|O_CLOEXEC|O_NOFOLLOW      # O_RDWR, no O_APPEND (pwrite header patches)
.Leo_pf:
        mov     edx, 0600
        syscall
        test    rax, rax
        js      .Leo_fail
        mov     r8, rax
        cmp     qword ptr [rip+wr_mode], 3
        jne     .Leo_pst
        mov     eax, SYS_flock
        mov     rdi, r8
        mov     esi, 6                      # LOCK_EX|LOCK_NB
        push    r8
        syscall
        pop     r8
        test    rax, rax
        jnz     .Leo_pnext
.Leo_pst:
        mov     eax, SYS_fstat
        mov     rdi, r8
        lea     rsi, [rip+main_stat]
        push    r8
        syscall
        pop     r8
        cmp     qword ptr [rip+main_stat+48], 0
        je      .Leo_pgo
        mov     qword ptr [rip+eo_exist], 1
        cmp     qword ptr [rip+wr_mode], 3
        jne     .Leo_pgo
        mov     edi, r8d
        push    r8
        call    v4_reopen
        pop     r8
        test    eax, eax
        jnz     .Leo_pnext
.Leo_pgo:
        mov     rax, r8
        jmp     .Leo_chk
.Leo_pnext:
        mov     eax, SYS_close
        mov     rdi, r8
        syscall
        mov     qword ptr [rip+eo_exist], 0
        inc     qword ptr [rip+name_seq]
        cmp     qword ptr [rip+name_seq], 99
        jbe     .Leo_pt
        jmp     .Leo_fail
.Leo_chk:
        test    rax, rax
        js      .Leo_fail
        mov     [rip+fd], rax
        mov     rcx, [rip+wr_mode]
        mov     [rip+sess_mode], rcx
        mov     qword ptr [rip+md_last_date], 0
        mov     qword ptr [rip+md_last_hh], 0
        cmp     qword ptr [rip+eo_exist], 0
        jne     .Leo_setname                # appending to an existing period file: header is already there
        cmp     rcx, 2
        je      .Leo_setname                # .md: headings are written with the first entry
        cmp     rcx, 3
        je      .Leo_v4hdr
        cmp     rcx, 1
        je      .Leo_csvhdr
        mov     edi, eax
        call    write_logk_header
        test    rax, rax
        jnz     .Leo_failc
        jmp     .Leo_setname
.Leo_v4hdr:
        mov     edi, eax
        call    v4_write_header
        test    rax, rax
        jnz     .Leo_failc
        jmp     .Leo_setname
.Leo_csvhdr:
        mov     edi, eax
        lea     rsi, [rip+s_header]
        mov     edx, s_header_len
        call    write_all
        test    rax, rax
        jnz     .Leo_failc
.Leo_setname:
        lea     rdi, [rip+curname]
        lea     rsi, [rip+pathbuf]
        add     rsi, [rip+dir_len]
        lea     rdx, [rip+curname+127]
        call    bcopy_z
        test    rax, rax
        jz      .Leo_failc
        mov     byte ptr [rax], 0
.Leo_ok:
        xor     eax, eax
        ret
.Leo_failc:
        mov     eax, SYS_close
        mov     rdi, [rip+fd]
        syscall
        mov     qword ptr [rip+fd], -1
.Leo_fail:
        mov     rax, -1
        ret

# md writer helpers: cursor in rbx (entrybuf)
md_lit:                                     # rsi=src, ecx=len
        mov     rdi, rbx
        rep movsb
        mov     rbx, rdi
        ret
md_date10:                                  # YYYY-MM-DD from tsbuf
        lea     rsi, [rip+tsbuf]
        mov     rdi, rbx
        movsd
        mov     byte ptr [rdi], '-'
        inc     rdi
        movsw
        mov     byte ptr [rdi], '-'
        inc     rdi
        movsw
        mov     rbx, rdi
        ret
md_hms:                                     # HH:MM:SS from tsbuf
        lea     rsi, [rip+tsbuf+8]
        mov     rdi, rbx
        movsw
        mov     byte ptr [rdi], ':'
        inc     rdi
        movsw
        mov     byte ptr [rdi], ':'
        inc     rdi
        movsw
        mov     rbx, rdi
        ret
md_field:                                   # rsi=src, rcx=len ; CR/LF -> space
        mov     rdi, rbx
.Lmf_l:
        test    rcx, rcx
        jz      .Lmf_d
        mov     al, [rsi]
        inc     rsi
        dec     rcx
        cmp     al, 10
        je      .Lmf_sp
        cmp     al, 13
        jne     .Lmf_p
.Lmf_sp:
        mov     al, ' '
.Lmf_p:
        mov     [rdi], al
        inc     rdi
        jmp     .Lmf_l
.Lmf_d:
        mov     rbx, rdi
        ret

# ---------------------------------------------------------------------
# emit_entry(rdi=tags cstr, rsi=context cstr, rdx=activity ptr, rcx=len)
# Writes LOGKLERK\x02 pure-binary record (6-bit packed + keystream whitened,
# zero ASCII substrings) OR RFC 4180 CSV row when LK_DEFAULT_EXTENSION="csv".
#
# Binary Record Frame (8-byte aligned):
#   +0..+7   (8B): rec_seed (FNV-1a/SplitMix64, odd bytes >= 0x80)
#   +8..+9   (2B): body_aligned_len (u16 multiple of 8, <= 8160)
#   +10..end (6 + body_aligned_len B): whitened block containing:
#     [0..1]   u16 guard0 = 0xA5C3
#     [2..3]   u16 inner_len (16 + pk_tag_len + pk_ctx_len + pk_act_len)
#     [4..5]   u16 guard1 = 0x965A
#     [6..13]  u64 ts_key
#     [14..15] u16 pk_tag_len
#     [16..17] u16 pk_ctx_len
#     [18..21] u32 pk_act_len
#     [22..]   pk_tags || pk_ctx || pk_act || non-zero PRNG padding
# ---------------------------------------------------------------------
emit_entry:
        push    rbx
        push    rbp
        push    r12
        push    r13
        push    r14
        push    r15
        mov     r12, rdi                    # tags cstr
        mov     r13, rsi                    # ctx cstr
        mov     r14, rdx                    # act ptr
        mov     r15, rcx                    # act len
        lea     rdi, [rip+tsbuf]
        call    fmt_time
        call    ensure_open
        test    rax, rax
        jnz     .Lee_eopen

        mov     rax, [rip+sess_mode]
        cmp     rax, 1
        je      .Lee_csv
        cmp     rax, 2
        je      .Lee_md
        cmp     rax, 3
        je      .Lee_v4

        # Build unwhitened inner payload inside newbuf[0..]
        lea     rsi, [rip+tsbuf]
        call    ts14_to_key
        lea     rbx, [rip+newbuf]
        mov     word ptr [rbx], 0xA5C3
        mov     word ptr [rbx+4], 0x965A
        mov     [rbx+6], rax                # ts_key

        lea     rdi, [rbx+22]               # packed strings dst
        lea     rbp, [rip+newbuf+ENTRYMAX-32]

        # 1. Pack tags (6-bit)
        push    rdi
        mov     rdi, r12
        call    strlen
        mov     rcx, rax
        pop     rdi
        mov     rsi, r12
        mov     rdx, rbp
        call    pack_str_6bit
        test    rax, rax
        js      .Lee_ebig
        cmp     rax, 65535
        ja      .Lee_ebig
        mov     [rbx+14], ax                # pk_tag_len
        add     rdi, rax
        mov     r12, rax                    # save pk_tag_len

        # 2. Pack context (6-bit)
        push    rdi
        mov     rdi, r13
        call    strlen
        mov     rcx, rax
        pop     rdi
        mov     rsi, r13
        mov     rdx, rbp
        call    pack_str_6bit
        test    rax, rax
        js      .Lee_ebig
        cmp     rax, 65535
        ja      .Lee_ebig
        mov     [rbx+16], ax                # pk_ctx_len
        add     rdi, rax
        mov     r13, rax                    # save pk_ctx_len

        # 3. Pack activity (6-bit)
        mov     rsi, r14
        mov     rcx, r15
        mov     rdx, rbp
        call    pack_str_6bit
        test    rax, rax
        js      .Lee_ebig
        mov     [rbx+18], eax               # pk_act_len
        add     rdi, rax

        # Compute inner_len & aligned lengths
        lea     r8, [r12+r13+16]
        add     r8, rax                     # inner_len = 16 + pk_tag + pk_ctx + pk_act
        mov     [rbx+2], r8w                # inner_len
        lea     r9, [r8+7]
        and     r9, -8                      # body_aligned_len (multiple of 8)
        lea     r10, [r9+16]                # total_rec_len = 16 + body_aligned_len
        cmp     r10, ENTRYMAX
        ja      .Lee_ebig
        mov     r14, r9                     # r14 = body_aligned_len
        mov     r15, r10                    # r15 = total_rec_len

        # Compute FNV-1a/SplitMix64 seed over unwhitened inner_raw [rbx+6 .. rbx+6+inner_len]
        lea     rsi, [rbx+6]
        mov     rcx, r8
        call    fnv1a_64_seed
        mov     r12, rax                    # r12 = rec_seed

        # Fill alignment padding bytes in newbuf with non-zero PRNG bytes
        lea     rcx, [rbx+6]
        add     rcx, r14                    # end of whitened slice in newbuf (6 + body_aligned_len)
        mov     rax, r12
.Lee_pad_lp:
        cmp     rdi, rcx
        jae     .Lee_whiten_try
        xor     rax, rdi
        ror     rax, 7
        or      al, 0x81
        mov     [rdi], al
        inc     rdi
        jmp     .Lee_pad_lp

        mov     qword ptr [rip+ee_retry], 0
.Lee_whiten_try:
        # Assemble record in entrybuf: +0 rec_seed, +8 body_aligned_len, +10 whitened slice
        lea     rdi, [rip+entrybuf]
        mov     [rdi], r12                  # +0 rec_seed
        mov     [rdi+8], r14w               # +8 body_aligned_len
        add     rdi, 10
        lea     rsi, [rip+newbuf]
        lea     rcx, [r14+6]                # 6 + body_aligned_len bytes
        rep movsb

        lea     rdi, [rip+entrybuf+10]
        lea     rsi, [r14+6]
        mov     rdx, r12
        call    scramble_stream

        # Guarantee zero >=4-byte printable ASCII runs anywhere in the record
        lea     rsi, [rip+entrybuf]
        mov     rcx, r15
        call    has_ascii_run4
        test    eax, eax
        jz      .Lee_write_bin
        inc     qword ptr [rip+ee_retry]    # long records almost always contain an
        cmp     qword ptr [rip+ee_retry], 64    # ASCII run: give up after 64 reseeds
        jae     .Lee_write_bin
        inc     r12
        mov     rax, 0x8000800080008000
        or      r12, rax
        jmp     .Lee_whiten_try

.Lee_write_bin:
        lea     rsi, [rip+entrybuf]
        mov     rdx, r15
        mov     rdi, [rip+fd]
        call    write_all
        test    rax, rax
        jnz     .Lee_ewrite
        xor     eax, eax
        jmp     .Lee_out

.Lee_csv:
        lea     rdi, [rip+entrybuf]
        lea     rsi, [rip+tsbuf]
        mov     ecx, 14
        rep movsb
        mov     byte ptr [rdi], ','
        inc     rdi
        mov     rbx, rdi
        mov     rdi, r12
        call    strlen
        mov     rcx, rax
        mov     rdi, rbx
        mov     rsi, r12
        lea     rdx, [rip+entrybuf+ENTRYMAX-2]
        call    csv_field
        test    rax, rax
        jz      .Lee_ebig
        mov     rdi, rax
        mov     byte ptr [rdi], ','
        inc     rdi
        mov     rbx, rdi
        mov     rdi, r13
        call    strlen
        mov     rcx, rax
        mov     rdi, rbx
        mov     rsi, r13
        lea     rdx, [rip+entrybuf+ENTRYMAX-2]
        call    csv_qfield
        test    rax, rax
        jz      .Lee_ebig
        mov     rdi, rax
        mov     byte ptr [rdi], ','
        inc     rdi
        mov     rsi, r14
        mov     rcx, r15
        lea     rdx, [rip+entrybuf+ENTRYMAX-2]
        call    csv_qfield
        test    rax, rax
        jz      .Lee_ebig
        mov     byte ptr [rax], 10
        inc     rax
        lea     rsi, [rip+entrybuf]
        mov     rdx, rax
        sub     rdx, rsi
        mov     rdi, [rip+fd]
        call    write_all
        test    rax, rax
        jnz     .Lee_ewrite
        xor     eax, eax
        jmp     .Lee_out
.Lee_md:
        # Markdown session: same outline as `lkc -md`; entries are always
        #   - HH:MM:SS - [[tag]] >> context :: activity
        lea     rbx, [rip+entrybuf]
        mov     rax, [rip+tsbuf]            # YYYYMMDD
        cmp     rax, [rip+md_last_date]
        je      .Lmd_hour
        mov     [rip+md_last_date], rax
        mov     qword ptr [rip+md_last_hh], 0
        lea     rsi, [rip+s_md_top]
        mov     ecx, 6
        call    md_lit
        call    md_date10
        lea     rsi, [rip+s_md_top_end]
        mov     ecx, 3
        call    md_lit
        lea     rsi, [rip+s_md_cr_pre]
        mov     ecx, 15
        call    md_lit
        call    md_date10
        lea     rsi, [rip+s_md_cr_mid]
        mov     ecx, 5
        call    md_lit
        call    md_hms
        mov     byte ptr [rbx], 10
        inc     rbx
.Lmd_hour:
        movzx   eax, word ptr [rip+tsbuf+8]
        cmp     rax, [rip+md_last_hh]
        je      .Lmd_ent
        mov     [rip+md_last_hh], rax
        lea     rsi, [rip+s_md_hr_pre]
        mov     ecx, 9
        call    md_lit
        lea     rsi, [rip+tsbuf+8]
        mov     ecx, 2
        call    md_lit
        lea     rsi, [rip+s_md_hr_mid]
        mov     ecx, 6
        call    md_lit
        lea     rsi, [rip+s_md_hr_def]
        mov     ecx, 17
        call    md_lit
.Lmd_ent:
        lea     rsi, [rip+s_md_ent_pre]
        mov     ecx, 10
        call    md_lit
        call    md_hms
        lea     rsi, [rip+s_md_ent_sep]
        mov     ecx, 3
        call    md_lit
        lea     rsi, [rip+s_md_tag_pre]
        mov     ecx, 2
        call    md_lit
        mov     rdi, r12
        call    strlen
        mov     rcx, rax
        mov     rsi, r12
        call    md_field
        lea     rsi, [rip+s_md_tag_post]
        mov     ecx, 6
        call    md_lit
        mov     rdi, r13
        call    strlen
        mov     rcx, rax
        mov     rsi, r13
        call    md_field
        lea     rsi, [rip+s_md_ctx_sep]
        mov     ecx, 4
        call    md_lit
        mov     rsi, r14
        mov     rcx, r15
        call    md_field
        mov     byte ptr [rbx], 10
        inc     rbx
        lea     rsi, [rip+entrybuf]
        mov     rdx, rbx
        sub     rdx, rsi
        mov     rdi, [rip+fd]
        call    write_all
        test    rax, rax
        jnz     .Lee_ewrite
        xor     eax, eax
        jmp     .Lee_out
.Lee_v4:
        mov     rdi, r12
        mov     rsi, r13
        mov     rdx, r14
        mov     rcx, r15
        call    v4_emit_row
        cmp     eax, 2
        je      .Lee_ewrite
        test    eax, eax
        jnz     .Lee_ebig
        jmp     .Lee_out                    # eax = 0
.Lee_eopen:
        ERR     m_open, m_open_len
        jmp     .Lee_fail
.Lee_ebig:
        ERR     m_big, m_big_len
        jmp     .Lee_fail
.Lee_ewrite:
        ERR     m_write, m_write_len
.Lee_fail:
        mov     rax, -1
.Lee_out:
        pop     r15
        pop     r14
        pop     r13
        pop     r12
        pop     rbp
        pop     rbx
        ret


