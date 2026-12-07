# =====================================================================
#  lkio: shared plumbing for lkconvert / lkmerge / lke / lkc <file>  (lk-asm 0.3.0)
# =====================================================================
        .equ LKIO_POOL,   1048576
        .equ LKIO_MAXP,   4096
        .equ LKIO_MAXMAP, 4096
        .equ EXT_LOGK,    1
        .equ EXT_CSV,     2
        .equ EXT_MD,      4
        .equ EXT_BIN,     8
        .equ EXT_LKCRYPT, 16
        .section .rodata
lkio_ext_names: .quad s_x_logk, s_x_csv, s_x_md, s_x_bin, s_x_lkcrypt, 0
lkio_m_cant:    .asciz "[!] cannot read: "
lkio_m_crypt1:  .asciz "[!] lkcrypt: "
lkio_m_crypt2:  .asciz ": wrong passphrase, or not a (readable) .lkcrypt file\n"
lkio_m_crypt3:  .asciz ": no passphrase available (use a terminal, -k FILE, --pass-fd N or LK_KEY)\n"
lkio_m_nl:      .asciz "\n"
        .section .bss
        .balign 64
lkio_pool:      .skip LKIO_POOL
lkio_paths:     .skip LKIO_MAXP*8
lkio_dents:     .skip 32768
lkio_tmp:       .skip PATHMAX+512
lkio_nbuf:      .skip 32
lkio_tsb:       .skip 32
        .balign 8
lkio_pool_used: .skip 8
lkio_np:        .skip 8
        .text

# lkio_ends(rdi=str, rsi=suffix) -> eax 1 if str ends with suffix (and is longer)
lkio_ends:
        xor     ecx, ecx
.Lle_a:
        cmp     byte ptr [rdi+rcx], 0
        je      .Lle_b
        inc     rcx
        jmp     .Lle_a
.Lle_b:
        xor     edx, edx
.Lle_c:
        cmp     byte ptr [rsi+rdx], 0
        je      .Lle_d
        inc     rdx
        jmp     .Lle_c
.Lle_d:
        cmp     rcx, rdx
        jbe     .Lle_no
        sub     rcx, rdx
        add     rdi, rcx
        xor     ecx, ecx
.Lle_e:
        mov     al, [rsi+rcx]
        test    al, al
        jz      .Lle_yes
        cmp     al, [rdi+rcx]
        jne     .Lle_no
        inc     rcx
        jmp     .Lle_e
.Lle_yes:
        mov     eax, 1
        ret
.Lle_no:
        xor     eax, eax
        ret

# lkio_ext_ok(rdi=name, esi=mask) -> eax 1 if the name ends with an extension selected by mask
lkio_ext_ok:
        push    rbx
        push    r12
        push    r13
        mov     r12, rdi
        mov     r13d, esi
        xor     ebx, ebx
.Lleo_l:
        lea     rax, [rip+lkio_ext_names]
        mov     rsi, [rax+rbx*8]
        test    rsi, rsi
        jz      .Lleo_no
        bt      r13d, ebx
        jnc     .Lleo_n
        mov     rdi, r12
        call    lkio_ends
        test    eax, eax
        jnz     .Lleo_x
.Lleo_n:
        inc     ebx
        jmp     .Lleo_l
.Lleo_no:
        xor     eax, eax
.Lleo_x:
        pop     r13
        pop     r12
        pop     rbx
        ret

# lkio_is_path(rdi=cstr) -> eax 1 if it contains '/' or ends with a log extension
lkio_is_path:
        mov     rsi, rdi
.Lip_l:
        mov     al, [rsi]
        test    al, al
        jz      .Lip_ext
        cmp     al, '/'
        je      .Lip_yes
        inc     rsi
        jmp     .Lip_l
.Lip_yes:
        mov     eax, 1
        ret
.Lip_ext:
        mov     esi, 31
        jmp     lkio_ext_ok

# lkio_next(rdi=cursor) -> rax = token (NUL-terminated in place) or 0 ; rdx = next cursor
lkio_next:
.Lin_ws:
        mov     al, [rdi]
        cmp     al, ' '
        je      .Lin_s
        cmp     al, 9
        jne     .Lin_t
.Lin_s:
        inc     rdi
        jmp     .Lin_ws
.Lin_t:
        test    al, al
        jz      .Lin_end
        cmp     al, '"'
        je      .Lin_q
        cmp     al, 0x27
        je      .Lin_q
        mov     rcx, rdi
.Lin_w:
        mov     al, [rdi]
        test    al, al
        jz      .Lin_wd
        cmp     al, ' '
        je      .Lin_wc
        cmp     al, 9
        je      .Lin_wc
        inc     rdi
        jmp     .Lin_w
.Lin_wc:
        mov     byte ptr [rdi], 0
        inc     rdi
.Lin_wd:
        mov     rax, rcx
        mov     rdx, rdi
        ret
.Lin_q:
        mov     cl, al
        inc     rdi
        mov     rax, rdi
.Lin_qs:
        mov     dl, [rdi]
        test    dl, dl
        jz      .Lin_qd
        cmp     dl, cl
        je      .Lin_qc
        inc     rdi
        jmp     .Lin_qs
.Lin_qc:
        mov     byte ptr [rdi], 0
        inc     rdi
.Lin_qd:
        mov     rdx, rdi
        ret
.Lin_end:
        xor     eax, eax
        mov     rdx, rdi
        ret

# lkio_say(rdi=cstr): to the (possibly redirected) output buffer
lkio_say:
        jmp     out_cstr

# lkio_say_u(rax=value)
lkio_say_u:
        lea     rdi, [rip+lkio_nbuf+31]
        mov     byte ptr [rdi], 0
        mov     r8d, 10
        test    rax, rax
        jnz     .Lsu_l
        dec     rdi
        mov     byte ptr [rdi], '0'
        jmp     .Lsu_o
.Lsu_l:
        test    rax, rax
        jz      .Lsu_o
        xor     edx, edx
        div     r8
        add     dl, '0'
        dec     rdi
        mov     [rdi], dl
        jmp     .Lsu_l
.Lsu_o:
        jmp     out_cstr

# lkio_is_dir(rdi=path) -> eax 1/0
lkio_is_dir:
        mov     eax, SYS_open
        mov     esi, O_RDONLY|O_DIRECTORY|O_CLOEXEC
        xor     edx, edx
        syscall
        test    rax, rax
        js      .Lid_no
        mov     rdi, rax
        mov     eax, SYS_close
        syscall
        mov     eax, 1
        ret
.Lid_no:
        xor     eax, eax
        ret

# lkio_exists(rdi=path) -> eax 1/0 (opens read-only)
lkio_exists:
        mov     eax, SYS_open
        mov     esi, O_RDONLY|O_CLOEXEC
        xor     edx, edx
        syscall
        test    rax, rax
        js      .Lex_no
        mov     rdi, rax
        mov     eax, SYS_close
        syscall
        mov     eax, 1
        ret
.Lex_no:
        xor     eax, eax
        ret

# lkio_add_path(rdi=cstr) -> eax 0 ok / 1 full
lkio_add_path:
        mov     rax, [rip+lkio_np]
        cmp     rax, LKIO_MAXP
        jae     .Lap_full
        mov     rcx, rdi
        xor     edx, edx
.Lap_len:
        cmp     byte ptr [rcx+rdx], 0
        je      .Lap_l2
        inc     rdx
        jmp     .Lap_len
.Lap_l2:
        inc     rdx
        mov     r8, [rip+lkio_pool_used]
        lea     r9, [r8+rdx]
        cmp     r9, LKIO_POOL
        ja      .Lap_full
        mov     [rip+lkio_pool_used], r9
        lea     r9, [rip+lkio_pool]
        add     r9, r8
        lea     r10, [rip+lkio_paths]
        mov     [r10+rax*8], r9
        inc     qword ptr [rip+lkio_np]
        mov     rsi, rdi
        mov     rdi, r9
        mov     rcx, rdx
        rep movsb
        xor     eax, eax
        ret
.Lap_full:
        mov     eax, 1
        ret

# lkio_scan(rdi=dir path, esi=ext mask) -> appends dir/name for every matching regular file, sorted
lkio_scan:
        push    rbx
        push    rbp
        push    r12
        push    r13
        push    r14
        push    r15
        mov     r12, rdi
        mov     r13d, esi
        mov     r14, [rip+lkio_np]          # first new entry
        mov     eax, SYS_open
        mov     esi, O_RDONLY|O_DIRECTORY|O_CLOEXEC
        xor     edx, edx
        syscall
        test    rax, rax
        js      .Lsc_done
        mov     ebx, eax
.Lsc_rd:
        mov     eax, SYS_getdents64
        mov     edi, ebx
        lea     rsi, [rip+lkio_dents]
        mov     edx, 32768
        syscall
        test    rax, rax
        jle     .Lsc_close
        mov     r15, rax
        xor     ebp, ebp
.Lsc_ent:
        cmp     rbp, r15
        jae     .Lsc_rd
        lea     rdx, [rip+lkio_dents]
        add     rdx, rbp
        movzx   ecx, word ptr [rdx+16]
        movzx   eax, byte ptr [rdx+18]
        lea     rdi, [rdx+19]               # name
        add     rbp, rcx
        cmp     eax, 8                      # DT_REG
        je      .Lsc_ok
        test    eax, eax                    # DT_UNKNOWN
        jnz     .Lsc_ent
.Lsc_ok:
        cmp     byte ptr [rdi], '.'
        je      .Lsc_ent
        push    rdi
        mov     esi, r13d
        call    lkio_ext_ok
        pop     rdi
        test    eax, eax
        jz      .Lsc_ent
        # tmp = dir [/] name
        push    rdi
        lea     rdi, [rip+lkio_tmp]
        mov     rsi, r12
        lea     rdx, [rip+lkio_tmp+PATHMAX-8]
        call    bcz
        pop     rsi
        test    rax, rax
        jz      .Lsc_ent
        mov     rdi, rax
        cmp     byte ptr [rdi-1], '/'
        je      .Lsc_nm
        mov     byte ptr [rdi], '/'
        inc     rdi
.Lsc_nm:
        lea     rdx, [rip+lkio_tmp+PATHMAX+256]
        call    bcz
        lea     rdi, [rip+lkio_tmp]
        call    lkio_add_path
        jmp     .Lsc_ent
.Lsc_close:
        mov     eax, SYS_close
        mov     edi, ebx
        syscall
.Lsc_done:
        # insertion sort of paths[r14 .. np)
        mov     rbx, r14
        inc     rbx
.Lsc_o:
        cmp     rbx, [rip+lkio_np]
        jae     .Lsc_x
        lea     rax, [rip+lkio_paths]
        mov     rbp, [rax+rbx*8]
        mov     r15, rbx
.Lsc_i:
        cmp     r15, r14
        jbe     .Lsc_p
        lea     rax, [rip+lkio_paths]
        mov     rdi, [rax+r15*8-8]
        mov     rsi, rbp
        call    strcmp
        test    eax, eax
        jle     .Lsc_p
        lea     rax, [rip+lkio_paths]
        mov     rcx, [rax+r15*8-8]
        mov     [rax+r15*8], rcx
        dec     r15
        jmp     .Lsc_i
.Lsc_p:
        lea     rax, [rip+lkio_paths]
        mov     [rax+r15*8], rbp
        inc     rbx
        jmp     .Lsc_o
.Lsc_x:
        pop     r15
        pop     r14
        pop     r13
        pop     r12
        pop     rbp
        pop     rbx
        ret

# lkio_err(rdi=prefix, rsi=path, rdx=suffix): one diagnostic line on stdout buffer
lkio_err3:
        push    rbx
        push    r12
        mov     rbx, rsi
        mov     r12, rdx
        call    out_cstr
        mov     rdi, rbx
        call    out_cstr
        mov     rdi, r12
        call    out_cstr
        pop     r12
        pop     rbx
        ret

# lk_map_any(rdi=path) -> rax = private writable map (plaintext for .lkcrypt), rdx = size ; rax=0 on error (message printed)
lk_map_any:
        push    rbx
        push    r12
        push    r13
        mov     rbx, rdi
        lea     rsi, [rip+s_x_lkcrypt]
        call    lkio_ends
        test    eax, eax
        jnz     .Lma_crypt
        mov     rdi, rbx
        call    map_file_priv
        test    rax, rax
        jnz     .Lma_x
        lea     rdi, [rip+lkio_m_cant]
        mov     rsi, rbx
        lea     rdx, [rip+lkio_m_nl]
        call    lkio_err3
        xor     eax, eax
        jmp     .Lma_x
.Lma_crypt:
        mov     rdi, rbx
        call    map_file_priv
        test    rax, rax
        jz      .Lma_cant
        mov     r12, rax
        mov     r13, rdx
        xor     esi, esi
        call    lkcrypt_getpass
        test    eax, eax
        jnz     .Lma_nopass
        mov     rdi, r12
        mov     rsi, r13
        call    lkcrypt_open
        test    rax, rax
        jnz     .Lma_x
        lea     rdi, [rip+lkio_m_crypt1]
        mov     rsi, rbx
        lea     rdx, [rip+lkio_m_crypt2]
        call    lkio_err3
        jmp     .Lma_unmap
.Lma_nopass:
        lea     rdi, [rip+lkio_m_crypt1]
        mov     rsi, rbx
        lea     rdx, [rip+lkio_m_crypt3]
        call    lkio_err3
.Lma_unmap:
        mov     rdi, r12
        mov     rsi, r13
        call    unmap_file
        xor     eax, eax
        jmp     .Lma_x
.Lma_cant:
        lea     rdi, [rip+lkio_m_cant]
        mov     rsi, rbx
        lea     rdx, [rip+lkio_m_nl]
        call    lkio_err3
        xor     eax, eax
.Lma_x:
        pop     r13
        pop     r12
        pop     rbx
        ret

# lkio_now_key() -> rax = ts key of the current local time (seconds as in the clock)
lkio_now_key:
        lea     rdi, [rip+lkio_tsb]
        call    fmt_time
        lea     rsi, [rip+lkio_tsb]
        jmp     ts14_to_key

# lkio_key_to_t(rdi=ts key) -> rax = seconds since 2020-01-01 (civil time read as UTC) or -1
lkio_key_to_t:
        mov     rax, rdi
        shr     rax, 40
        movzx   esi, al
        mov     r8d, eax
        and     r8d, 0xFFFF                 # year
        mov     rax, rdi
        shr     rax, 32
        movzx   r9d, al                     # month
        mov     rax, rdi
        shr     rax, 24
        movzx   r10d, al                    # day
        cmp     r8d, 2020
        jb      .Lkt_bad
        cmp     r8d, 2100
        ja      .Lkt_bad
        test    r9d, r9d
        jz      .Lkt_bad
        cmp     r9d, 12
        ja      .Lkt_bad
        test    r10d, r10d
        jz      .Lkt_bad
        cmp     r10d, 31
        ja      .Lkt_bad
        mov     eax, r8d
        cmp     r9d, 2
        ja      .Lkt_y
        dec     eax                         # y -= (m <= 2)
.Lkt_y:
        mov     r11d, eax
        mov     ecx, 400
        xor     edx, edx
        div     ecx                         # era = y/400 (y > 0)
        mov     esi, eax
        imul    eax, eax, 400
        sub     r11d, eax                   # yoe
        # doy = (153*(m + (m>2 ? -3 : 9)) + 2)/5 + d - 1
        lea     eax, [r9+9]
        cmp     r9d, 2
        jbe     .Lkt_m
        lea     eax, [r9-3]
.Lkt_m:
        imul    eax, eax, 153
        add     eax, 2
        xor     edx, edx
        mov     ecx, 5
        div     ecx
        add     eax, r10d
        dec     eax                         # doy
        mov     r10d, eax
        # doe = yoe*365 + yoe/4 - yoe/100 + doy
        mov     eax, r11d
        imul    eax, eax, 365
        mov     ecx, r11d
        shr     ecx, 2
        add     eax, ecx
        mov     ecx, r11d
        push    rax
        mov     eax, ecx
        xor     edx, edx
        mov     ecx, 100
        div     ecx
        mov     ecx, eax
        pop     rax
        sub     eax, ecx
        add     eax, r10d                   # doe
        imul    esi, esi, 146097
        add     eax, esi
        sub     eax, 719468                 # days since 1970-01-01
        mov     eax, eax
        imul    rax, rax, 86400
        mov     rcx, rdi
        shr     rcx, 16
        movzx   edx, cl
        imul    rdx, rdx, 3600
        add     rax, rdx
        mov     rcx, rdi
        shr     rcx, 8
        movzx   edx, cl
        imul    rdx, rdx, 60
        add     rax, rdx
        movzx   edx, dil
        add     rax, rdx
        sub     rax, V4_EPOCH
        ret
.Lkt_bad:
        mov     rax, -1
        ret

# ---------------------------------------------------------------------
# merge engine
# ---------------------------------------------------------------------
        .section .bss
        .balign 64
mrg_maps:       .skip LKIO_MAXMAP*16
mrg_save:       .skip (v4_ovr_tz+8-v4w_tab)+256
mrg_tagb:       .skip 1100
mrg_ctxb:       .skip 1100
mrg_hdrsave:    .skip 64
mrg_run:        .skip 2112
        .balign 8
mrg_nmap:       .skip 8
mrg_src:        .skip 8
mrg_full:       .skip 8
mrg_nodedupe:   .skip 8
        .balign 16
mrg_htab:       .skip 4<<21                 # dedupe hash table (2^21 slots of u32)
mrg_dropped:    .skip 8
mrg_skipped:    .skip 8
mrg_written:    .skip 8
mrg_fdsave:     .skip 8
        .text

# mrg_begin(): reset the arenas and the file table
mrg_begin:
        mov     qword ptr [rip+rec_count], 0
        mov     qword ptr [rip+dec_cursor], 0
        mov     qword ptr [rip+mrg_nmap], 0
        mov     qword ptr [rip+mrg_src], 0
        mov     qword ptr [rip+mrg_full], 0
        mov     qword ptr [rip+mrg_dropped], 0
        mov     qword ptr [rip+mrg_skipped], 0
        mov     qword ptr [rip+mrg_written], 0
        ret

# mrg_release(): unmap every source
mrg_release:
        push    rbx
        xor     ebx, ebx
.Lmr_l:
        cmp     rbx, [rip+mrg_nmap]
        jae     .Lmr_d
        lea     rax, [rip+mrg_maps]
        mov     rcx, rbx
        shl     rcx, 4
        mov     rdi, [rax+rcx]
        mov     rsi, [rax+rcx+8]
        call    unmap_file
        inc     rbx
        jmp     .Lmr_l
.Lmr_d:
        mov     qword ptr [rip+mrg_nmap], 0
        pop     rbx
        ret

# mrg_load(rdi=path, esi=shift (0 = no period filter), rdx=reference key) -> eax 0 ok / 1 error
mrg_load:
        push    rbx
        push    rbp
        push    r12
        push    r13
        push    r14
        push    r15
        mov     r13d, esi
        mov     r14, rdx
        cmp     qword ptr [rip+mrg_nmap], LKIO_MAXMAP
        jae     .Lml_err
        call    lk_map_any
        test    rax, rax
        jz      .Lml_err
        mov     rbx, rax
        mov     rbp, rdx
        mov     rcx, [rip+mrg_nmap]
        lea     r8, [rip+mrg_maps]
        shl     rcx, 4
        mov     [r8+rcx], rbx
        mov     [r8+rcx+8], rbp
        inc     qword ptr [rip+mrg_nmap]
        mov     r12, [rip+rec_count]        # first new record
        mov     rdi, rbx
        mov     rsi, rbp
        call    decode_mapped_keep
        inc     qword ptr [rip+mrg_src]
        mov     r15, [rip+mrg_src]
        cmp     qword ptr [rip+rec_count], 1048576          # MAX_MEM_RECS (lkc module)
        jb      .Lml_mark
        mov     qword ptr [rip+mrg_full], 1
.Lml_mark:
        # mark the source, apply the period filter by compacting the new rows
        mov     rsi, r12                    # read index
        mov     rdi, r12                    # write index
        mov     rax, r14
        mov     ecx, r13d
        shr     rax, cl                     # reference prefix
        mov     r14, rax
.Lml_c:
        cmp     rsi, [rip+rec_count]
        jae     .Lml_cd
        mov     r8, rsi
        shl     r8, 6
        add     r8, [rip+rec_arena_ptr]
        test    r13d, r13d
        jz      .Lml_keep
        mov     rax, [r8+MR_TS_KEY]
        mov     ecx, r13d
        shr     rax, cl
        cmp     rax, r14
        jne     .Lml_skip
.Lml_keep:
        mov     [r8+MR_FLAGS], r15d
        cmp     rsi, rdi
        je      .Lml_adv
        mov     r9, rdi
        shl     r9, 6
        add     r9, [rip+rec_arena_ptr]
        push    rsi
        push    rdi
        mov     rdi, r9
        mov     rsi, r8
        mov     ecx, 8
        rep movsq
        pop     rdi
        pop     rsi
.Lml_adv:
        inc     rdi
.Lml_skip:
        inc     rsi
        jmp     .Lml_c
.Lml_cd:
        mov     [rip+rec_count], rdi
        xor     eax, eax
        jmp     .Lml_x
.Lml_err:
        mov     eax, 1
.Lml_x:
        pop     r15
        pop     r14
        pop     r13
        pop     r12
        pop     rbp
        pop     rbx
        ret

# mrg_less(rdi=a, rsi=b record indices) -> eax 1 if rec[a] sorts before rec[b]
mrg_less:
        mov     rax, [rip+rec_arena_ptr]
        mov     rcx, rdi
        shl     rcx, 6
        mov     rdx, rsi
        shl     rdx, 6
        mov     rcx, [rax+rcx+MR_TS_KEY]
        mov     rdx, [rax+rdx+MR_TS_KEY]
        cmp     rcx, rdx
        jb      .Lmlt_y
        ja      .Lmlt_n
        cmp     rdi, rsi
        jb      .Lmlt_y
.Lmlt_n:
        xor     eax, eax
        ret
.Lmlt_y:
        mov     eax, 1
        ret

# mrg_sift(r12=arr, rdi=root, rsi=n)
mrg_sift:
        push    rbx
        push    rbp
        push    r13
        push    r14
        mov     rbx, rdi
        mov     r13, rsi
.Lms_l:
        lea     rbp, [rbx*2+1]
        cmp     rbp, r13
        jae     .Lms_d
        lea     r14, [rbp+1]
        cmp     r14, r13
        jae     .Lms_c
        mov     edi, [r12+rbp*4]
        mov     esi, [r12+r14*4]
        call    mrg_less
        test    eax, eax
        jz      .Lms_c
        mov     rbp, r14
.Lms_c:
        mov     edi, [r12+rbx*4]
        mov     esi, [r12+rbp*4]
        call    mrg_less
        test    eax, eax
        jz      .Lms_d
        mov     eax, [r12+rbx*4]
        mov     ecx, [r12+rbp*4]
        mov     [r12+rbx*4], ecx
        mov     [r12+rbp*4], eax
        mov     rbx, rbp
        jmp     .Lms_l
.Lms_d:
        pop     r14
        pop     r13
        pop     rbp
        pop     rbx
        ret

# mrg_sort() -> eax = n ; match arena holds the record indices sorted by (time, load order)
mrg_sort:
        push    rbx
        push    r12
        push    r13
        mov     r12, [rip+match_arena_ptr]
        mov     r13, [rip+rec_count]
        xor     ecx, ecx
.Lmso_f:
        cmp     rcx, r13
        jae     .Lmso_b
        mov     [r12+rcx*4], ecx
        inc     rcx
        jmp     .Lmso_f
.Lmso_b:
        cmp     r13, 2
        jb      .Lmso_x
        lea     rbx, [r13-2]
        shr     rbx, 1
.Lmso_bl:
        mov     rdi, rbx
        mov     rsi, r13
        call    mrg_sift
        test    rbx, rbx
        jz      .Lmso_e
        dec     rbx
        jmp     .Lmso_bl
.Lmso_e:
        lea     rbx, [r13-1]
.Lmso_el:
        mov     eax, [r12]
        mov     ecx, [r12+rbx*4]
        mov     [r12], ecx
        mov     [r12+rbx*4], eax
        xor     edi, edi
        mov     rsi, rbx
        call    mrg_sift
        dec     rbx
        jnz     .Lmso_el
.Lmso_x:
        mov     rax, r13
        pop     r13
        pop     r12
        pop     rbx
        ret

# mrg_same(rdi=recA ptr, rsi=recB ptr) -> eax 1 if tag, ctx and activity are identical
# (the timestamp is compared by the caller).  Lengths first, then a byte compare of each field;
# zero-length fields are equal by definition (no reliance on stale flags from rep cmpsb).
mrg_same:
        push    rbx
        mov     eax, [rdi+MR_TAG_LEN]
        cmp     eax, [rsi+MR_TAG_LEN]
        jne     .Lmsm_no
        mov     eax, [rdi+MR_CTX_LEN]
        cmp     eax, [rsi+MR_CTX_LEN]
        jne     .Lmsm_no
        mov     eax, [rdi+MR_ACT_LEN]
        cmp     eax, [rsi+MR_ACT_LEN]
        jne     .Lmsm_no
        mov     rbx, rdi
        mov     r8, rsi
        mov     rdi, [rbx+MR_TAG_PTR]
        mov     rsi, [r8+MR_TAG_PTR]
        mov     ecx, [rbx+MR_TAG_LEN]
        call    mrg_bytes_eq
        test    eax, eax
        jz      .Lmsm_no
        mov     rdi, [rbx+MR_CTX_PTR]
        mov     rsi, [r8+MR_CTX_PTR]
        mov     ecx, [rbx+MR_CTX_LEN]
        call    mrg_bytes_eq
        test    eax, eax
        jz      .Lmsm_no
        mov     rdi, [rbx+MR_ACT_PTR]
        mov     rsi, [r8+MR_ACT_PTR]
        mov     ecx, [rbx+MR_ACT_LEN]
        call    mrg_bytes_eq
        jmp     .Lmsm_r
.Lmsm_no:
        xor     eax, eax
.Lmsm_r:
        pop     rbx
        ret

# mrg_bytes_eq(rdi=a, rsi=b, ecx=len) -> eax 1 equal.  Keeps r8 intact.
mrg_bytes_eq:
        test    ecx, ecx
        jz      .Lbe_yes
        cld
        mov     r9, r8
        repe cmpsb
        mov     r8, r9
        jne     .Lbe_no
.Lbe_yes:
        mov     eax, 1
        ret
.Lbe_no:
        xor     eax, eax
        ret

# mrg_hash(rdi=rec) -> rax = 64-bit FNV-1a over ts key, tag, context and activity (fields separated by
# bytes that never occur in UTF-8, so "ab"+"c" and "a"+"bc" hash differently)
mrg_hash:
        mov     rax, 0xcbf29ce484222325
        mov     r8, 0x100000001b3
        mov     rcx, [rdi+MR_TS_KEY]
        mov     r9d, 8
.Lmh_k:
        movzx   edx, cl
        xor     rax, rdx
        imul    rax, r8
        shr     rcx, 8
        dec     r9d
        jnz     .Lmh_k
        mov     rsi, [rdi+MR_TAG_PTR]
        mov     ecx, [rdi+MR_TAG_LEN]
        mov     r10d, 0xFF
        call    mrg_hash_run
        mov     rsi, [rdi+MR_CTX_PTR]
        mov     ecx, [rdi+MR_CTX_LEN]
        mov     r10d, 0xFE
        call    mrg_hash_run
        mov     rsi, [rdi+MR_ACT_PTR]
        mov     ecx, [rdi+MR_ACT_LEN]
        mov     r10d, 0xFF
        call    mrg_hash_run
        ret
mrg_hash_run:                               # rax = hash, rsi/ecx = bytes, r10 = separator; keeps rdi, r8
        test    ecx, ecx
        jz      .Lhr_s
.Lhr_l:
        movzx   edx, byte ptr [rsi]
        xor     rax, rdx
        imul    rax, r8
        inc     rsi
        dec     ecx
        jnz     .Lhr_l
.Lhr_s:
        xor     rax, r10
        imul    rax, r8
        ret

# mrg_dedupe(rdi=n) -> rax = new n.  Any row identical to an earlier kept row (same second, tag,
# context and activity, byte for byte) is dropped, whichever file it came from.  A row that differs
# even by one second is a different row.  Linear time: open-addressing hash table of kept rows.
# Compaction is in place (write <= read); the match arena stays in time order.
mrg_dedupe:
        push    rbx
        push    rbp
        push    r12
        push    r13
        push    r14
        push    r15
        sub     rsp, 24
        mov     [rsp], rdi                  # n
        mov     r12, [rip+match_arena_ptr]
        # table size: power of two >= 2n, 1024 .. 2^21 slots
        mov     ebx, 1024
        lea     rdx, [rdi+rdi]              # want slots >= 2n so a free slot always exists
.Lmd_sz:
        cmp     rbx, rdx
        jae     .Lmd_szd
        cmp     ebx, 1<<21
        jae     .Lmd_szd
        add     ebx, ebx
        jmp     .Lmd_sz
.Lmd_szd:
        mov     [rsp+16], rbx               # slots
        lea     rdi, [rip+mrg_htab]
        mov     rcx, rbx
        xor     eax, eax
        rep stosd                           # empty table
        xor     r13d, r13d                  # read position
        xor     r14d, r14d                  # write position
.Lmd_row:
        cmp     r13, [rsp]
        jae     .Lmd_done
        mov     eax, [r12+r13*4]
        shl     rax, 6
        add     rax, [rip+rec_arena_ptr]
        mov     [rsp+8], rax                # candidate record
        mov     rdi, rax
        call    mrg_hash
        mov     rcx, [rsp+16]
        dec     rcx
        mov     rbp, rax
        and     rbp, rcx                    # slot
.Lmd_probe:
        lea     rax, [rip+mrg_htab]
        mov     eax, [rax+rbp*4]
        test    eax, eax
        jz      .Lmd_keep                   # free slot: first time we see this row
        dec     eax                         # write position of the kept row in this slot
        mov     eax, [r12+rax*4]
        shl     rax, 6
        add     rax, [rip+rec_arena_ptr]
        mov     rdi, rax
        mov     rsi, [rsp+8]
        mov     rdx, [rdi+MR_TS_KEY]
        cmp     rdx, [rsi+MR_TS_KEY]
        jne     .Lmd_next
        call    mrg_same
        test    eax, eax
        jnz     .Lmd_drop
.Lmd_next:
        inc     rbp
        mov     rcx, [rsp+16]
        dec     rcx
        and     rbp, rcx
        jmp     .Lmd_probe
.Lmd_keep:
        lea     rax, [r14+1]
        lea     rcx, [rip+mrg_htab]
        mov     [rcx+rbp*4], eax
        mov     eax, [r12+r13*4]
        mov     [r12+r14*4], eax
        inc     r14
        inc     r13
        jmp     .Lmd_row
.Lmd_drop:
        inc     qword ptr [rip+mrg_dropped]
        inc     r13
        jmp     .Lmd_row
.Lmd_done:
        mov     rax, r14
        add     rsp, 24
        pop     r15
        pop     r14
        pop     r13
        pop     r12
        pop     rbp
        pop     rbx
        ret

# mrg_write_v4(rdi=final path, rsi=n) -> eax 0 ok / 1 nothing to write / 2 io error
#   rows come from the match arena (sorted).  Written to path.tmp, renamed over path at the end.
mrg_write_v4:
        push    rbx
        push    rbp
        push    r12
        push    r13
        push    r14
        push    r15
        sub     rsp, 8
        mov     r12, rdi
        mov     r13, rsi
        # tmp path
        lea     rdi, [rip+lkio_tmp]
        mov     rsi, r12
        lea     rdx, [rip+lkio_tmp+PATHMAX-8]
        call    bcz
        test    rax, rax
        jz      .Lmw_io
        mov     rdi, rax
        lea     rsi, [rip+cc_s_tmp]
        lea     rdx, [rip+lkio_tmp+PATHMAX+8]
        call    bcz
        # first usable row -> header time
        mov     r14, [rip+match_arena_ptr]
        xor     ebx, ebx
.Lmw_first:
        cmp     rbx, r13
        jae     .Lmw_none
        mov     eax, [r14+rbx*4]
        shl     rax, 6
        add     rax, [rip+rec_arena_ptr]
        mov     rdi, [rax+MR_TS_KEY]
        call    lkio_key_to_t
        test     rax, rax
        jns     .Lmw_have
        inc     rbx
        jmp     .Lmw_first
.Lmw_have:
        mov     rbp, rax                    # t of the first usable row
        mov     eax, SYS_open
        lea     rdi, [rip+lkio_tmp]
        mov     esi, 2|O_CREAT|O_EXCL|O_CLOEXEC|O_NOFOLLOW
        mov     edx, 0600
        syscall
        cmp     rax, -17                    # EEXIST: stale temp file
        jne     .Lmw_o2
        mov     eax, SYS_unlink
        lea     rdi, [rip+lkio_tmp]
        syscall
        mov     eax, SYS_open
        lea     rdi, [rip+lkio_tmp]
        mov     esi, 2|O_CREAT|O_EXCL|O_CLOEXEC|O_NOFOLLOW
        mov     edx, 0600
        syscall
.Lmw_o2:
        test    rax, rax
        js      .Lmw_io
        mov     r15, rax                    # out fd
        # save the live session writer
        lea     rsi, [rip+v4w_tab]
        lea     rdi, [rip+mrg_save]
        mov     ecx, v4_ovr_tz+8-v4w_tab
        rep movsb
        lea     rsi, [rip+logk_hdr]
        lea     rdi, [rip+mrg_hdrsave]
        mov     ecx, 64
        rep movsb
        mov     rax, [rip+fd]
        mov     [rip+mrg_fdsave], rax
        mov     [rip+fd], r15
        mov     qword ptr [rip+v4_ovr], 1
        mov     qword ptr [rip+v4_ovr_tz], 0
        mov     [rip+v4_ovr_t], rbp
        mov     edi, r15d
        call    v4_write_header
        mov     qword ptr [rip+mrg_written], 0
        mov     qword ptr [rip+mrg_skipped], 0
        mov     qword ptr [rsp], 0          # io error flag
.Lmw_row:
        cmp     rbx, r13
        jae     .Lmw_fin
        mov     eax, [r14+rbx*4]
        shl     rax, 6
        add     rax, [rip+rec_arena_ptr]
        mov     rbp, rax
        inc     rbx
        mov     rdi, [rbp+MR_TS_KEY]
        call    lkio_key_to_t
        test    rax, rax
        js      .Lmw_skip
        mov     [rip+v4_ovr_t], rax
        mov     ecx, [rbp+MR_TAG_LEN]
        cmp     ecx, 1024
        ja      .Lmw_skip
        mov     edx, [rbp+MR_CTX_LEN]
        cmp     edx, 1024
        ja      .Lmw_skip
        lea     rdi, [rip+mrg_tagb]
        mov     rsi, [rbp+MR_TAG_PTR]
        rep movsb
        mov     byte ptr [rdi], 0
        mov     ecx, edx
        lea     rdi, [rip+mrg_ctxb]
        mov     rsi, [rbp+MR_CTX_PTR]
        rep movsb
        mov     byte ptr [rdi], 0
        lea     rdi, [rip+mrg_tagb]
        lea     rsi, [rip+mrg_ctxb]
        mov     rdx, [rbp+MR_ACT_PTR]
        mov     ecx, [rbp+MR_ACT_LEN]
        call    v4_emit_row
        cmp     eax, 2
        je      .Lmw_ioerr
        test    eax, eax
        jnz     .Lmw_skip
        inc     qword ptr [rip+mrg_written]
        jmp     .Lmw_row
.Lmw_skip:
        inc     qword ptr [rip+mrg_skipped]
        jmp     .Lmw_row
.Lmw_ioerr:
        mov     qword ptr [rsp], 1
.Lmw_fin:
        mov     esi, 1
        call    v4_patch_hdr
        mov     eax, 74                     # fsync
        mov     rdi, r15
        syscall
        mov     eax, SYS_close
        mov     rdi, r15
        syscall
        # restore the session writer
        lea     rsi, [rip+mrg_save]
        lea     rdi, [rip+v4w_tab]
        mov     ecx, v4_ovr_tz+8-v4w_tab
        rep movsb
        lea     rsi, [rip+mrg_hdrsave]
        lea     rdi, [rip+logk_hdr]
        mov     ecx, 64
        rep movsb
        mov     rax, [rip+mrg_fdsave]
        mov     [rip+fd], rax
        mov     qword ptr [rip+v4_ovr], 0
        cmp     qword ptr [rsp], 0
        jne     .Lmw_rmtmp
        cmp     qword ptr [rip+mrg_written], 0
        je      .Lmw_rmtmp
        mov     eax, SYS_rename
        lea     rdi, [rip+lkio_tmp]
        mov     rsi, r12
        syscall
        test    rax, rax
        js      .Lmw_rmtmp
        xor     eax, eax
        jmp     .Lmw_x
.Lmw_rmtmp:
        mov     eax, SYS_unlink
        lea     rdi, [rip+lkio_tmp]
        syscall
.Lmw_io:
        mov     eax, 2
        jmp     .Lmw_x
.Lmw_none:
        mov     eax, 1
.Lmw_x:
        add     rsp, 8
        pop     r15
        pop     r14
        pop     r13
        pop     r12
        pop     rbp
        pop     rbx
        ret

# wr_atomic(rdi=final path, rsi=buf, rdx=len) -> eax 0 ok / 1 error.  path.tmp (0600, O_EXCL) -> fsync -> rename
wr_atomic:
        push    rbx
        push    r12
        push    r13
        push    r14
        mov     r12, rdi
        mov     r13, rsi
        mov     r14, rdx
        lea     rdi, [rip+lkio_tmp]
        mov     rsi, r12
        lea     rdx, [rip+lkio_tmp+PATHMAX-8]
        call    bcz
        test    rax, rax
        jz      .Lwat_err
        mov     rdi, rax
        lea     rsi, [rip+cc_s_tmp]
        lea     rdx, [rip+lkio_tmp+PATHMAX+8]
        call    bcz
        mov     eax, SYS_unlink
        lea     rdi, [rip+lkio_tmp]
        syscall
        mov     eax, SYS_open
        lea     rdi, [rip+lkio_tmp]
        mov     esi, 1|O_CREAT|O_EXCL|O_CLOEXEC|O_NOFOLLOW
        mov     edx, 0600
        syscall
        test    rax, rax
        js      .Lwat_err
        mov     ebx, eax
        mov     edi, ebx
        mov     rsi, r13
        mov     rdx, r14
        call    write_all
        test    rax, rax
        jnz     .Lwat_bad
        mov     eax, 74
        mov     edi, ebx
        syscall
        mov     eax, SYS_close
        mov     edi, ebx
        syscall
        mov     eax, SYS_rename
        lea     rdi, [rip+lkio_tmp]
        mov     rsi, r12
        syscall
        test    rax, rax
        js      .Lwat_ul
        xor     eax, eax
        jmp     .Lwat_x
.Lwat_bad:
        mov     eax, SYS_close
        mov     edi, ebx
        syscall
.Lwat_ul:
        mov     eax, SYS_unlink
        lea     rdi, [rip+lkio_tmp]
        syscall
.Lwat_err:
        mov     eax, 1
.Lwat_x:
        pop     r14
        pop     r13
        pop     r12
        pop     rbx
        ret

# lkio_swap_ext(rdi=dst buf, rsi=src path, rdx=old ext cstr, rcx=new ext cstr) -> rax end ptr / 0
#   "x.logk" -> "x.lkcrypt"; if the old extension is not present the new one is appended
lkio_swap_ext:
        push    rbx
        push    r12
        push    r13
        push    r14
        mov     rbx, rdi
        mov     r12, rsi
        mov     r13, rdx
        mov     r14, rcx
        lea     rdx, [rbx+PATHMAX-16]
        call    bcz
        test    rax, rax
        jz      .Lswx_x
        mov     rdi, rbx
        mov     rsi, r13
        call    lkio_ends
        test    eax, eax
        jz      .Lswx_app
        mov     rdi, r13
        xor     ecx, ecx
.Lswx_l:
        cmp     byte ptr [rdi+rcx], 0
        je      .Lswx_cut
        inc     rcx
        jmp     .Lswx_l
.Lswx_cut:
        mov     rax, rbx
.Lswx_e:
        cmp     byte ptr [rax], 0
        je      .Lswx_f
        inc     rax
        jmp     .Lswx_e
.Lswx_f:
        sub     rax, rcx
        mov     byte ptr [rax], 0
        jmp     .Lswx_cp
.Lswx_app:
        mov     rax, rbx
.Lswx_a2:
        cmp     byte ptr [rax], 0
        je      .Lswx_cp
        inc     rax
        jmp     .Lswx_a2
.Lswx_cp:
        mov     rdi, rax
        mov     rsi, r14
        lea     rdx, [rbx+PATHMAX-2]
        call    bcz
.Lswx_x:
        pop     r14
        pop     r13
        pop     r12
        pop     rbx
        ret

# lkio_busy(rdi=path) -> eax 1 if the file exists and a running session holds it (flock) or it is OUR live session file
lkio_busy:
        push    rbx
        push    r12
        sub     rsp, 320
        mov     eax, SYS_open
        mov     esi, O_RDONLY|O_CLOEXEC
        xor     edx, edx
        syscall
        test    rax, rax
        js      .Lbz_no
        mov     ebx, eax
        mov     eax, SYS_flock
        mov     edi, ebx
        mov     esi, 6                      # LOCK_EX|LOCK_NB
        syscall
        test    rax, rax
        jnz     .Lbz_yes
        mov     eax, SYS_flock
        mov     edi, ebx
        mov     esi, 8                      # LOCK_UN
        syscall
        cmp     qword ptr [rip+fd], 0
        jl      .Lbz_no
        mov     eax, SYS_fstat
        mov     edi, ebx
        mov     rsi, rsp
        syscall
        mov     eax, SYS_fstat
        mov     rdi, [rip+fd]
        lea     rsi, [rsp+160]
        syscall
        mov     rax, [rsp]
        cmp     rax, [rsp+160]
        jne     .Lbz_no
        mov     rax, [rsp+8]
        cmp     rax, [rsp+168]
        jne     .Lbz_no
.Lbz_yes:
        mov     eax, SYS_close
        mov     edi, ebx
        syscall
        mov     eax, 1
        jmp     .Lbz_x
.Lbz_no:
        test    rbx, rbx
        jz      .Lbz_n2
        mov     eax, SYS_close
        mov     edi, ebx
        syscall
.Lbz_n2:
        xor     eax, eax
.Lbz_x:
        add     rsp, 320
        pop     r12
        pop     rbx
        ret

# bcz: bcopy_z + terminating NUL (bcopy_z itself leaves the end unterminated). rax = end ptr / 0
bcz:
        call    bcopy_z
        test    rax, rax
        jz      .Lbcz_x
        mov     byte ptr [rax], 0
.Lbcz_x:
        ret
