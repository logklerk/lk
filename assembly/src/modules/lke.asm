# =====================================================================
#  lke module  v0.2.0                                    (src/modules/lke.asm)
#    lke conf         edit lk.conf in $VISUAL / $EDITOR (fallback vi), then reload it
#    lke taxonomy     edit taxonomy.conf (only if that file exists)
#    lke <file>       edit ANY log file: /srv/logk/LOGK-v4.3/unified.logk, a name inside LK_DIR
#                     (the .logk extension may be left out), ./x.csv, ~/x.md ...
#      binary .logk / LKBIN files are decoded to a temporary CSV (date,tags,context,activity), opened
#      in the editor, then re-encoded as LOGK v4: rows sorted by time, rows identical down to the
#      second (same tag, context, activity) collapsed.  The previous file is kept as <file>.lke.bak.
#      If it is the live file of this very session (LK_CREATION_STYLE="unified"), the session releases
#      it first and re-opens it afterwards.  A file held by another running lk is refused.
#      csv / md / tsv and other text files are opened directly.
# =====================================================================
        LK_MODULE lke, "0.2.0", cmd_lke
        .section .rodata
s_lke:          .asciz "lke"
lke_conf:       .asciz "conf"
lke_tax:        .asciz "taxonomy"
lke_tax2:       .asciz "tax"
lke_pre:        .asciz "exec ${VISUAL:-${EDITOR:-vi}} '"
lke_post:       .asciz "'"
lke_usage:      .ascii "[!] lke conf        edit lk.conf (then reloaded)\n"
                .ascii "[!] lke taxonomy    edit taxonomy.conf (if you have one)\n"
                .asciz "[!] lke <file>      edit any .logk / .csv / .md / .tsv (e.g. lke /srv/logk/LOGK-v4.3/unified.logk)\n"
lke_notax:      .asciz "[!] no taxonomy.conf here; the taxonomy lives in the [taxonomy] section of lk.conf: use  lke conf\n"
lke_quote:      .asciz "[!] lke: refusing a path that contains a quote\n"
lke_reload:     .asciz "[+] lk.conf reloaded\n"
lke_reload_t:   .asciz "[+] taxonomy reloaded\n"
lke_pre2:       .asciz "exec ${VISUAL:-${EDITOR:-vi}} '"
lke_x_tmp:      .asciz ".lke.csv"
lke_x_bak:      .asciz ".lke.bak"
lke_x_logk:     .asciz ".logk"
lke_nofile:     .asciz "[!] lke: no such file: "
lke_isdir:      .asciz "[!] lke: that is a directory: "
lke_crypt:      .asciz "[!] lke: encrypted file; decrypt it first (lkcrypt dec) and edit the result: "
lke_inuse:      .asciz "[!] lke: file is in use by another running lk session (close it first): "
lke_cant:       .asciz "[!] lke: cannot read: "
lke_big:        .asciz "[!] lke: too many rows to edit in one go (use lkmerge -m/-t/-h to split)\n"
lke_tmpfail:    .asciz "[!] lke: cannot create the temporary file: "
lke_nochg:      .asciz "[=] lke: no changes, file left as it was\n"
lke_norows:     .asciz "[!] lke: the edited text has no usable rows; original kept untouched\n"
lke_wrfail:     .asciz "[!] lke: could not write the result; original restored: "
lke_ok1:        .asciz "[+] lke: saved "
lke_ok2:        .asciz " rows as LOGK v4"
lke_ok3:        .asciz ", duplicates dropped: "
lke_ok4:        .asciz ", unusable rows skipped: "
lke_ok5:        .asciz "\n    backup: "
lke_txt_done:   .asciz "[+] lke: editor closed\n"
        .section .bss
        .balign 8
lke_cmd:        .skip PATHMAX+256
lke_path:       .skip PATHMAX+64
lke_tmp:        .skip PATHMAX+64
lke_bak:        .skip PATHMAX+64
lke_hdr:        .skip 16
lke_st1:        .skip 160
lke_st2:        .skip 160
lke_st3:        .skip 160
lke_save_fd:    .skip 8
lke_save_col:   .skip 8
lke_nrows:      .skip 8
lke_ndrop:      .skip 8
lke_nskip:      .skip 8
        .text

cmd_lke:
        push    rbx
        push    r12
        mov     r12, rdi
        call    lkio_next
        test    rax, rax
        jz      .Lke_usage
        mov     rbx, rax
        lea     rsi, [rip+lke_conf]
        mov     rdi, rbx
        call    streq
        test    eax, eax
        jz      .Lke_t
        lea     rbx, [rip+confpath]
        xor     r12d, r12d
        jmp     .Lke_go
.Lke_t:
        lea     rsi, [rip+lke_tax]
        mov     rdi, rbx
        call    streq
        test    eax, eax
        jnz     .Lke_t2
        lea     rsi, [rip+lke_tax2]
        mov     rdi, rbx
        call    streq
        test    eax, eax
        jz      .Lke_file
.Lke_t2:
        lea     rbx, [rip+taxpath]
        mov     rdi, rbx
        call    lkio_exists
        test    eax, eax
        jnz     .Lke_t3
        lea     rdi, [rip+lke_notax]
        call    out_cstr
        jmp     .Lke_done
.Lke_t3:
        mov     r12d, 1
.Lke_go:
        mov     rsi, rbx
.Lke_q:
        mov     al, [rsi]
        test    al, al
        jz      .Lke_build
        cmp     al, 0x27
        je      .Lke_isq
        inc     rsi
        jmp     .Lke_q
.Lke_isq:
        lea     rdi, [rip+lke_quote]
        call    out_cstr
        jmp     .Lke_done
.Lke_build:
        lea     rdi, [rip+lke_cmd]
        lea     rsi, [rip+lke_pre]
        lea     rdx, [rip+lke_cmd+PATHMAX+128]
        call    bcz
        mov     rdi, rax
        mov     rsi, rbx
        lea     rdx, [rip+lke_cmd+PATHMAX+128]
        call    bcz
        mov     rdi, rax
        lea     rsi, [rip+lke_post]
        lea     rdx, [rip+lke_cmd+PATHMAX+200]
        call    bcz
        call    out_flush
        lea     rdi, [rip+lke_cmd]
        call    run_shell_line
        cmp     r12d, 2
        je      .Lke_txtdone
        # reload the settings (and the taxonomy) so that the edit is live right away
        call    init_config
        lea     rdi, [rip+lke_reload]
        test    r12d, r12d
        jz      .Lke_say
        lea     rdi, [rip+lke_reload_t]
.Lke_say:
        call    out_cstr
        jmp     .Lke_done
.Lke_txtdone:
        lea     rdi, [rip+lke_txt_done]
        call    out_cstr
        jmp     .Lke_done
# ---- lke <file> ----
.Lke_file:
        mov     rdi, rbx                    # the word the user typed
        call    lke_resolve
        test    rax, rax
        jnz     .Lke_f1
        lea     rdi, [rip+lke_nofile]
        mov     rsi, rbx
        lea     rdx, [rip+lkio_m_nl]
        call    lkio_err3
        jmp     .Lke_done
.Lke_f1:
        mov     rbx, rax                    # resolved path (lke_path)
        lea     rdi, [rip+lke_crypt]
        lea     rsi, [rip+s_x_lkcrypt]
        mov     rdi, rbx
        call    lkio_ends
        test    eax, eax
        jz      .Lke_f2
        lea     rdi, [rip+lke_crypt]
        mov     rsi, rbx
        lea     rdx, [rip+lkio_m_nl]
        call    lkio_err3
        jmp     .Lke_done
.Lke_f2:
        mov     rsi, rbx
.Lke_fq:
        mov     al, [rsi]
        test    al, al
        jz      .Lke_fq_ok
        cmp     al, 0x27
        je      .Lke_isq
        inc     rsi
        jmp     .Lke_fq
.Lke_fq_ok:
        mov     rdi, rbx
        call    lke_is_binary
        test    eax, eax
        jz      .Lke_f_text
        mov     rdi, rbx
        call    lke_edit_logk
        jmp     .Lke_done
.Lke_f_text:
        mov     r12d, 2
        jmp     .Lke_go
.Lke_usage:
        lea     rdi, [rip+lke_usage]
        call    out_cstr
.Lke_done:
        call    out_flush
        xor     eax, eax
        pop     r12
        pop     rbx
        ret

# ---------------------------------------------------------------------
# lke_resolve(rdi=word) -> rax = &lke_path (an existing regular file) or 0
#   tries: the word as given (~/ expanded), then LK_DIR + word, each also with ".logk" appended
# ---------------------------------------------------------------------
lke_resolve:
        push    rbx
        push    r12
        mov     rbx, rdi
        cmp     byte ptr [rbx], '~'
        jne     .Lkr_plain
        cmp     byte ptr [rbx+1], '/'
        jne     .Lkr_plain
        mov     rsi, [rip+home_ptr]
        lea     rdi, [rip+lke_path]
        lea     rdx, [rip+lke_path+PATHMAX-8]
        call    bcz
        test    rax, rax
        jz      .Lkr_no
        mov     rdi, rax
        lea     rsi, [rbx+1]
        lea     rdx, [rip+lke_path+PATHMAX-8]
        call    bcz
        test    rax, rax
        jz      .Lkr_no
        call    lke_probe
        test    eax, eax
        jnz     .Lkr_yes
        jmp     .Lkr_no
.Lkr_plain:
        lea     rdi, [rip+lke_path]
        mov     rsi, rbx
        lea     rdx, [rip+lke_path+PATHMAX-8]
        call    bcz
        test    rax, rax
        jz      .Lkr_no
        call    lke_probe
        test    eax, eax
        jnz     .Lkr_yes
        cmp     byte ptr [rbx], '/'
        je      .Lkr_no
        # a bare / relative name: look inside LK_DIR
        lea     rdi, [rip+lke_path]
        lea     rsi, [rip+pathbuf]
        mov     rcx, [rip+dir_len]
        rep movsb
        mov     rsi, rbx
        lea     rdx, [rip+lke_path+PATHMAX-8]
        call    bcz
        test    rax, rax
        jz      .Lkr_no
        call    lke_probe
        test    eax, eax
        jnz     .Lkr_yes
.Lkr_no:
        xor     eax, eax
        jmp     .Lkr_ret
.Lkr_yes:
        lea     rax, [rip+lke_path]
.Lkr_ret:
        pop     r12
        pop     rbx
        ret

# lke_probe(): lke_path (+ ".logk" when missing) names an existing non-directory? eax 1/0.  Extends lke_path.
lke_probe:
        push    rbx
        lea     rdi, [rip+lke_path]
        call    lkio_is_dir
        test    eax, eax
        jnz     .Lkp_no
        lea     rdi, [rip+lke_path]
        call    lkio_exists
        test    eax, eax
        jnz     .Lkp_yes
        # try with the extension
        lea     rdi, [rip+lke_path]
        xor     ecx, ecx
.Lkp_e:
        cmp     byte ptr [rdi+rcx], 0
        je      .Lkp_x
        inc     rcx
        jmp     .Lkp_e
.Lkp_x:
        mov     rbx, rcx                    # length before the extension
        add     rdi, rcx
        lea     rsi, [rip+lke_x_logk]
        lea     rdx, [rip+lke_path+PATHMAX+32]
        call    bcz
        lea     rdi, [rip+lke_path]
        call    lkio_exists
        test    eax, eax
        jnz     .Lkp_yes
        lea     rdi, [rip+lke_path]
        mov     byte ptr [rdi+rbx], 0       # take the extension off again
.Lkp_no:
        xor     eax, eax
        pop     rbx
        ret
.Lkp_yes:
        mov     eax, 1
        pop     rbx
        ret

# lke_is_binary(rdi=path) -> eax 1 when the file starts with the LOGK or LKBIN magic
lke_is_binary:
        push    rbx
        mov     eax, SYS_open
        mov     esi, O_RDONLY|O_CLOEXEC
        xor     edx, edx
        syscall
        test    rax, rax
        js      .Lib_no
        mov     ebx, eax
        mov     eax, SYS_pread64
        mov     edi, ebx
        lea     rsi, [rip+lke_hdr]
        mov     edx, 16
        xor     r10d, r10d
        syscall
        mov     r8, rax
        mov     eax, SYS_close
        mov     edi, ebx
        syscall
        cmp     r8, 4
        jb      .Lib_no
        cmp     dword ptr [rip+lke_hdr], 0x4B474F4C     # "LOGK"
        je      .Lib_yes
        cmp     dword ptr [rip+lke_hdr], 0x49424B4C     # "LKBI"
        je      .Lib_yes
.Lib_no:
        xor     eax, eax
        pop     rbx
        ret
.Lib_yes:
        mov     eax, 1
        pop     rbx
        ret

# ---------------------------------------------------------------------
# lke_edit_logk(rdi=path): decode -> temporary CSV -> editor -> re-encode as LOGK v4
# ---------------------------------------------------------------------
lke_edit_logk:
        push    rbx
        push    rbp
        push    r12
        push    r13
        push    r14
        push    r15
        sub     rsp, 8
        mov     rbx, rdi
        mov     qword ptr [rsp], 0
        # --- 1. if this very session holds the file open, finish and release it ---
        cmp     qword ptr [rip+fd], 0
        jl      .Lel_lock
        mov     eax, SYS_open
        mov     rdi, rbx
        mov     esi, O_RDONLY|O_CLOEXEC
        xor     edx, edx
        syscall
        test    rax, rax
        js      .Lel_lock
        mov     r12, rax
        mov     eax, SYS_fstat
        mov     rdi, r12
        lea     rsi, [rip+lke_st1]
        syscall
        mov     eax, SYS_fstat
        mov     rdi, [rip+fd]
        lea     rsi, [rip+lke_st2]
        syscall
        mov     eax, SYS_close
        mov     rdi, r12
        syscall
        mov     rax, [rip+lke_st1]
        cmp     rax, [rip+lke_st2]
        jne     .Lel_lock
        mov     rax, [rip+lke_st1+8]
        cmp     rax, [rip+lke_st2+8]
        jne     .Lel_lock
        call    out_flush
        call    v4_finish                   # clean flag + final counters of the v4 session file
        mov     eax, SYS_close
        mov     rdi, [rip+fd]
        syscall
        mov     qword ptr [rip+fd], -1      # the next logged row re-opens it (after our rewrite)
.Lel_lock:
        # --- 2. nobody else may be writing it ---
        mov     eax, SYS_open
        mov     rdi, rbx
        mov     esi, O_RDONLY|O_CLOEXEC
        xor     edx, edx
        syscall
        test    rax, rax
        js      .Lel_cant
        mov     r13, rax                    # lock fd
        mov     eax, SYS_flock
        mov     rdi, r13
        mov     esi, 6                      # LOCK_EX|LOCK_NB
        syscall
        test    rax, rax
        jnz     .Lel_inuse
        # --- 3. decode ---
        call    ensure_arenas
        test    rax, rax
        jnz     .Lel_cant
        call    mrg_begin
        mov     rdi, rbx
        xor     esi, esi
        xor     edx, edx
        call    mrg_load
        test    eax, eax
        jnz     .Lel_cant_rel
        cmp     qword ptr [rip+mrg_full], 0
        jne     .Lel_big
        call    mrg_sort
        mov     r14, rax                    # rows in the original
        mov     [rip+lke_nrows], rax
        # --- 4. temporary CSV next to the file (0600) ---
        lea     rdi, [rip+lke_tmp]
        mov     rsi, rbx
        lea     rdx, [rip+lke_tmp+PATHMAX-16]
        call    bcz
        test    rax, rax
        jz      .Lel_tmpfail
        mov     rdi, rax
        lea     rsi, [rip+lke_x_tmp]
        lea     rdx, [rip+lke_tmp+PATHMAX+8]
        call    bcz
        mov     eax, SYS_unlink
        lea     rdi, [rip+lke_tmp]
        syscall
        mov     eax, SYS_open
        lea     rdi, [rip+lke_tmp]
        mov     esi, 1|O_CREAT|O_EXCL|O_CLOEXEC|O_NOFOLLOW
        mov     edx, 0600
        syscall
        test    rax, rax
        js      .Lel_tmpfail
        mov     r15, rax
        call    out_flush
        mov     rax, [rip+out_fd]
        mov     [rip+lke_save_fd], rax
        mov     [rip+out_fd], r15
        mov     rax, [rip+color_on]
        mov     [rip+lke_save_col], rax
        mov     qword ptr [rip+color_on], 0
        lea     rsi, [rip+s_header]
        mov     edx, s_header_len
        call    out_bytes
        xor     ebp, ebp
.Lel_wr:
        cmp     rbp, r14
        jae     .Lel_wrd
        mov     rax, [rip+match_arena_ptr]
        mov     eax, [rax+rbp*4]
        shl     rax, 6
        add     rax, [rip+rec_arena_ptr]
        mov     rdi, rax
        call    print_rec_csv
        inc     rbp
        jmp     .Lel_wr
.Lel_wrd:
        call    out_flush
        mov     rax, [rip+lke_save_fd]
        mov     [rip+out_fd], rax
        mov     rax, [rip+lke_save_col]
        mov     [rip+color_on], rax
        mov     eax, 74                     # fsync
        mov     rdi, r15
        syscall
        mov     eax, SYS_fstat
        mov     rdi, r15
        lea     rsi, [rip+lke_st1]
        syscall
        mov     eax, SYS_close
        mov     rdi, r15
        syscall
        call    mrg_release
        # --- 5. editor ---
        lea     rdi, [rip+lke_cmd]
        lea     rsi, [rip+lke_pre2]
        lea     rdx, [rip+lke_cmd+PATHMAX+128]
        call    bcz
        mov     rdi, rax
        lea     rsi, [rip+lke_tmp]
        lea     rdx, [rip+lke_cmd+PATHMAX+128]
        call    bcz
        mov     rdi, rax
        lea     rsi, [rip+lke_post]
        lea     rdx, [rip+lke_cmd+PATHMAX+200]
        call    bcz
        call    out_flush
        lea     rdi, [rip+lke_cmd]
        call    run_shell_line
        # --- 6. changed at all? (size + mtime) ---
        mov     eax, SYS_open
        lea     rdi, [rip+lke_tmp]
        mov     esi, O_RDONLY|O_CLOEXEC
        xor     edx, edx
        syscall
        test    rax, rax
        js      .Lel_cleanup
        mov     r15, rax
        mov     eax, SYS_fstat
        mov     rdi, r15
        lea     rsi, [rip+lke_st3]
        syscall
        mov     eax, SYS_close
        mov     rdi, r15
        syscall
        mov     rax, [rip+lke_st3+48]
        cmp     rax, [rip+lke_st1+48]
        jne     .Lel_changed
        mov     rax, [rip+lke_st3+88]
        cmp     rax, [rip+lke_st1+88]
        jne     .Lel_changed
        mov     rax, [rip+lke_st3+96]
        cmp     rax, [rip+lke_st1+96]
        jne     .Lel_changed
        lea     rdi, [rip+lke_nochg]
        call    out_cstr
        jmp     .Lel_cleanup
.Lel_changed:
        # --- 7. re-read the edited text, sort, drop identical rows ---
        call    mrg_begin
        lea     rdi, [rip+lke_tmp]
        xor     esi, esi
        xor     edx, edx
        call    mrg_load
        test    eax, eax
        jnz     .Lel_norows
        call    mrg_sort
        mov     r15, rax
        mov     qword ptr [rip+mrg_dropped], 0
        mov     rdi, rax
        call    mrg_dedupe
        mov     r15, rax
        test    r15, r15
        jnz     .Lel_save
        cmp     qword ptr [rip+lke_nrows], 0
        je      .Lel_cleanup                # was empty, still empty: nothing to write
.Lel_norows:
        lea     rdi, [rip+lke_norows]
        call    out_cstr
        jmp     .Lel_cleanup
.Lel_save:
        mov     rax, [rip+mrg_dropped]
        mov     [rip+lke_ndrop], rax
        # keep the old file as <file>.lke.bak, then write the new one in its place
        lea     rdi, [rip+lke_bak]
        mov     rsi, rbx
        lea     rdx, [rip+lke_bak+PATHMAX-16]
        call    bcz
        mov     rdi, rax
        lea     rsi, [rip+lke_x_bak]
        lea     rdx, [rip+lke_bak+PATHMAX+8]
        call    bcz
        mov     eax, SYS_rename
        mov     rdi, rbx
        lea     rsi, [rip+lke_bak]
        syscall
        test    rax, rax
        js      .Lel_wrfail
        mov     rdi, rbx
        mov     rsi, r15
        call    mrg_write_v4
        mov     r12d, eax
        test    r12d, r12d
        jnz     .Lel_restore
        mov     rax, [rip+mrg_skipped]
        mov     [rip+lke_nskip], rax
        lea     rdi, [rip+lke_ok1]
        call    out_cstr
        mov     rax, [rip+mrg_written]
        call    lkio_say_u
        lea     rdi, [rip+lke_ok2]
        call    out_cstr
        cmp     qword ptr [rip+lke_ndrop], 0
        je      .Lel_m1
        lea     rdi, [rip+lke_ok3]
        call    out_cstr
        mov     rax, [rip+lke_ndrop]
        call    lkio_say_u
.Lel_m1:
        cmp     qword ptr [rip+lke_nskip], 0
        je      .Lel_m2
        lea     rdi, [rip+lke_ok4]
        call    out_cstr
        mov     rax, [rip+lke_nskip]
        call    lkio_say_u
.Lel_m2:
        lea     rdi, [rip+lke_ok5]
        call    out_cstr
        lea     rdi, [rip+lke_bak]
        call    out_cstr
        lea     rdi, [rip+lkio_m_nl]
        call    out_cstr
        jmp     .Lel_cleanup
.Lel_restore:
        mov     eax, SYS_rename             # put the original back
        lea     rdi, [rip+lke_bak]
        mov     rsi, rbx
        syscall
.Lel_wrfail:
        lea     rdi, [rip+lke_wrfail]
        mov     rsi, rbx
        lea     rdx, [rip+lkio_m_nl]
        call    lkio_err3
        jmp     .Lel_cleanup
.Lel_big:
        lea     rdi, [rip+lke_big]
        call    out_cstr
        jmp     .Lel_rel
.Lel_tmpfail:
        lea     rdi, [rip+lke_tmpfail]
        lea     rsi, [rip+lke_tmp]
        lea     rdx, [rip+lkio_m_nl]
        call    lkio_err3
        jmp     .Lel_rel
.Lel_inuse:
        lea     rdi, [rip+lke_inuse]
        mov     rsi, rbx
        lea     rdx, [rip+lkio_m_nl]
        call    lkio_err3
        mov     eax, SYS_close
        mov     rdi, r13
        syscall
        jmp     .Lel_ret
.Lel_cant_rel:
        call    mrg_release
.Lel_cant:
        lea     rdi, [rip+lke_cant]
        mov     rsi, rbx
        lea     rdx, [rip+lkio_m_nl]
        call    lkio_err3
        jmp     .Lel_ret
.Lel_cleanup:
        mov     eax, SYS_unlink
        lea     rdi, [rip+lke_tmp]
        syscall
.Lel_rel:
        call    mrg_release
        mov     eax, SYS_close
        mov     rdi, r13
        syscall
.Lel_ret:
        add     rsp, 8
        pop     r15
        pop     r14
        pop     r13
        pop     r12
        pop     rbp
        pop     rbx
        ret
