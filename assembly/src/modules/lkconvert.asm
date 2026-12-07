# =====================================================================
#  lkconvert module  v0.1.0                          (src/modules/lkconvert.asm)
#    lkconvert <from> <to> <file|dir>... [-d DIR] [-f] [-n] [-k KEYFILE | --pass-fd N]
#      from: logk | csv | md | lkcrypt | all        (selects files when a directory is given)
#      to:   csv | md | tsv | logk | lkcrypt        (logk = LOGK v4, lkcrypt = encrypted .logk)
#    Rows identical down to the second (tag, context, activity) are collapsed; -n keeps them.
#    One output file per input file, same base name, new extension, in DIR (or next to the input).
# =====================================================================
        LK_MODULE lkconvert, "0.1.1", cmd_lkconvert
        .section .rodata
s_lkconvert:    .asciz "lkconvert"
lkv_names:      .quad lkv_n_logk, lkv_n_csv, lkv_n_md, lkv_n_lkcrypt, lkv_n_all, lkv_n_tsv, 0
lkv_n_logk:     .asciz "logk"
lkv_n_csv:      .asciz "csv"
lkv_n_md:       .asciz "md"
lkv_n_lkcrypt:  .asciz "lkcrypt"
lkv_n_all:      .asciz "all"
lkv_n_tsv:      .asciz "tsv"
lkv_masks:      .long 9, 2, 4, 16, 31, 0
lkv_o_d:        .asciz "-d"
lkv_o_f:        .asciz "-f"
lkv_o_n:        .asciz "-n"
lkv_o_k:        .asciz "-k"
lkv_o_pfd:      .asciz "--pass-fd"
lkv_x_tsv:      .asciz ".tsv"
lkv_usage:      .ascii "[!] lkconvert <from> <to> <file|dir>... [-d DIR] [-f] [-n] [-k KEYFILE | --pass-fd N]\n"
                .ascii "[!]   from: logk | csv | md | lkcrypt | all     to: csv | md | tsv | logk | lkcrypt\n"
                .asciz "[!]   e.g.  lkconvert logk csv /srv/logk/20261203192734.logk -d /srv/export\n"
lkv_same:       .asciz "[!] skipped (output would overwrite its own input): "
lkv_exists:     .asciz "[!] exists (use -f to overwrite): "
lkv_okp:        .asciz "[+] "
lkv_rows:       .asciz " rows)\n"
lkv_dropm:      .asciz " rows, "
lkv_dropm2:     .asciz " duplicate rows dropped)\n"
lkv_empty:      .asciz "[!] nothing converted (no rows) from: "
lkv_nofiles:    .asciz "[!] lkconvert: no input files\n"
lkv_badio:      .asciz "[!] lkconvert: cannot write: "
lkv_cr_bad:     .asciz "[!] lkconvert: lkcrypt output needs a passphrase\n"
        .section .bss
        .balign 8
lkv_from:       .skip 8
lkv_to:         .skip 8
lkv_dir:        .skip 8
lkv_force:      .skip 8
lkv_dd:         .skip 8
lkv_tmp2:       .skip PATHMAX+64
lkv_dst:        .skip PATHMAX+64
lkv_base:       .skip 8
lkv_tmp:        .skip PATHMAX+64
lkv_save_color: .skip 8
lkv_save_lknum: .skip 8
lkv_nconv:      .skip 8
lkv_rc:         .skip 8
        .text

# lkv_word(rdi=token) -> eax = index in lkv_names / -1
lkv_word:
        push    rbx
        push    r12
        mov     r12, rdi
        xor     ebx, ebx
.Lvw_l:
        lea     rax, [rip+lkv_names]
        mov     rsi, [rax+rbx*8]
        test    rsi, rsi
        jz      .Lvw_no
        mov     rdi, r12
        call    streq
        test    eax, eax
        jnz     .Lvw_y
        inc     ebx
        jmp     .Lvw_l
.Lvw_y:
        mov     eax, ebx
        jmp     .Lvw_x
.Lvw_no:
        mov     eax, -1
.Lvw_x:
        pop     r12
        pop     rbx
        ret

cmd_lkconvert:
        push    rbx
        push    rbp
        push    r12
        push    r13
        push    r14
        push    r15
        mov     r12, rdi
        mov     qword ptr [rip+lkio_np], 0
        mov     qword ptr [rip+lkio_pool_used], 0
        mov     qword ptr [rip+lkv_from], -1
        mov     qword ptr [rip+lkv_to], -1
        mov     qword ptr [rip+lkv_dir], 0
        mov     qword ptr [rip+lkv_force], 0
        mov     qword ptr [rip+mrg_nodedupe], 0
        mov     qword ptr [rip+lkv_nconv], 0
        mov     qword ptr [rip+pass_file], 0
        mov     qword ptr [rip+pass_fd], -1
        mov     qword ptr [rip+pass_isfile], 0
        mov     qword ptr [rip+cc_opt_m], 0
        mov     qword ptr [rip+cc_opt_t], 0
        mov     qword ptr [rip+cc_opt_p], 0
        # pass 1: words and options (directories are expanded once <from> is known)
        xor     r13d, r13d                  # words seen
        lea     r14, [rip+lkio_tmp]         # (unused scratch)
.Lvc_tok:
        mov     rdi, r12
        call    lkio_next
        mov     r12, rdx
        test    rax, rax
        jz      .Lvc_run
        mov     rbx, rax
        cmp     byte ptr [rbx], '-'
        jne     .Lvc_notopt
        cmp     byte ptr [rbx+1], 0
        je      .Lvc_notopt
        lea     rsi, [rip+lkv_o_f]
        mov     rdi, rbx
        call    streq
        test    eax, eax
        jz      .Lvc_on
        mov     qword ptr [rip+lkv_force], 1
        jmp     .Lvc_tok
.Lvc_on:
        lea     rsi, [rip+lkv_o_n]
        mov     rdi, rbx
        call    streq
        test    eax, eax
        jz      .Lvc_o1
        mov     qword ptr [rip+mrg_nodedupe], 1
        jmp     .Lvc_tok
.Lvc_o1:
        mov     rdi, r12
        call    lkio_next
        mov     r12, rdx
        test    rax, rax
        jz      .Lvc_usage
        mov     rbp, rax
        lea     rsi, [rip+lkv_o_d]
        mov     rdi, rbx
        call    streq
        test    eax, eax
        jz      .Lvc_o2
        mov     [rip+lkv_dir], rbp
        jmp     .Lvc_tok
.Lvc_o2:
        lea     rsi, [rip+lkv_o_k]
        mov     rdi, rbx
        call    streq
        test    eax, eax
        jz      .Lvc_o3
        mov     [rip+pass_file], rbp
        jmp     .Lvc_tok
.Lvc_o3:
        lea     rsi, [rip+lkv_o_pfd]
        mov     rdi, rbx
        call    streq
        test    eax, eax
        jz      .Lvc_usage
        mov     rdi, rbp
        call    parse_int
        mov     [rip+pass_fd], rax
        jmp     .Lvc_tok
.Lvc_notopt:
        cmp     r13d, 2
        jae     .Lvc_path
        mov     rdi, rbx
        call    lkv_word
        test    eax, eax
        js      .Lvc_usage
        cmp     r13d, 0
        jne     .Lvc_to
        cmp     eax, 5                      # tsv is not a source type
        je      .Lvc_usage
        mov     [rip+lkv_from], rax
        inc     r13d
        jmp     .Lvc_tok
.Lvc_to:
        cmp     eax, 4                      # "all" is not a target
        je      .Lvc_usage
        mov     [rip+lkv_to], rax
        inc     r13d
        jmp     .Lvc_tok
.Lvc_path:
        mov     rdi, rbx
        call    lkio_is_dir
        test    eax, eax
        jz      .Lvc_addf
        mov     rax, [rip+lkv_from]
        lea     rcx, [rip+lkv_masks]
        mov     esi, [rcx+rax*4]
        mov     rdi, rbx
        call    lkio_scan
        jmp     .Lvc_tok
.Lvc_addf:
        mov     rdi, rbx
        call    lkio_add_path
        jmp     .Lvc_tok
.Lvc_run:
        cmp     r13d, 2
        jb      .Lvc_usage
        cmp     qword ptr [rip+lkio_np], 0
        je      .Lvc_nofiles
        mov     rdi, [rip+lkv_dir]
        test    rdi, rdi
        jz      .Lvc_loop0
        lea     rdi, [rip+lkv_tmp]
        mov     rsi, [rip+lkv_dir]
        lea     rdx, [rip+lkv_tmp+PATHMAX-8]
        call    bcz
        mov     rdi, rax
        mov     byte ptr [rdi], '/'
        mov     byte ptr [rdi+1], 0
        lea     rdi, [rip+lkv_tmp]
        mov     rsi, PATHMAX
        call    mkdir_p
.Lvc_loop0:
        xor     r14d, r14d
.Lvc_loop:
        cmp     r14, [rip+lkio_np]
        jae     .Lvc_done
        lea     rax, [rip+lkio_paths]
        mov     rdi, [rax+r14*8]
        call    lkv_one
        test    eax, eax
        js      .Lvc_done
        inc     r14
        jmp     .Lvc_loop
.Lvc_nofiles:
        lea     rdi, [rip+lkv_nofiles]
        call    out_cstr
        jmp     .Lvc_done
.Lvc_usage:
        lea     rdi, [rip+lkv_usage]
        call    out_cstr
.Lvc_done:
        call    lkcrypt_forget
        call    out_flush
        xor     eax, eax
        pop     r15
        pop     r14
        pop     r13
        pop     r12
        pop     rbp
        pop     rbx
        ret

# lkv_target(rdi=src) -> rax = &lkv_dst (built from -d or the source's own directory)
lkv_target:
        push    rbx
        push    r12
        mov     r12, rdi
        # base name start
        mov     rbx, rdi
        mov     rsi, rdi
.Lvt_b:
        mov     al, [rsi]
        test    al, al
        jz      .Lvt_bd
        cmp     al, '/'
        jne     .Lvt_bn
        lea     rbx, [rsi+1]
.Lvt_bn:
        inc     rsi
        jmp     .Lvt_b
.Lvt_bd:
        # destination prefix
        lea     rdi, [rip+lkv_dst]
        cmp     qword ptr [rip+lkv_dir], 0
        je      .Lvt_same
        mov     rsi, [rip+lkv_dir]
        lea     rdx, [rip+lkv_dst+PATHMAX-300]
        call    bcz
        mov     rdi, rax
        cmp     byte ptr [rdi-1], '/'
        je      .Lvt_name
        mov     byte ptr [rdi], '/'
        inc     rdi
        jmp     .Lvt_name
.Lvt_same:
        mov     rcx, rbx
        sub     rcx, r12                    # length of the directory part of the source
        mov     rsi, r12
        rep movsb
.Lvt_name:
        mov     rsi, rbx
        lea     rdx, [rip+lkv_dst+PATHMAX-100]
        call    bcz
        # strip a known extension, then add the target one
        lea     rdi, [rip+lkv_dst]
        mov     r12, rax                    # end
        lea     rbx, [rip+lkio_ext_names]
.Lvt_x:
        mov     rsi, [rbx]
        test    rsi, rsi
        jz      .Lvt_add
        lea     rdi, [rip+lkv_dst]
        call    lkio_ends
        test    eax, eax
        jnz     .Lvt_cut
        add     rbx, 8
        jmp     .Lvt_x
.Lvt_cut:
        mov     rsi, [rbx]
        xor     ecx, ecx
.Lvt_cl:
        cmp     byte ptr [rsi+rcx], 0
        je      .Lvt_cd
        inc     rcx
        jmp     .Lvt_cl
.Lvt_cd:
        sub     r12, rcx
        mov     byte ptr [r12], 0
.Lvt_add:
        mov     rax, [rip+lkv_to]
        lea     rcx, [rip+lkv_exts]
        mov     rsi, [rcx+rax*8]
        mov     rdi, r12
        lea     rdx, [rip+lkv_dst+PATHMAX+32]
        call    bcz
        lea     rax, [rip+lkv_dst]
        pop     r12
        pop     rbx
        ret
        .section .rodata
        .balign 8
lkv_exts:       .quad s_x_logk, s_x_csv, s_x_md, s_x_lkcrypt, 0, lkv_x_tsv
        .text

# lkv_dedupe_src(rdi=src path) -> rax = path to encrypt.  Decodes the source; when it holds rows that are
# identical down to the second (same tag, context, activity) a de-duplicated LOGK v4 copy is written to
# lkv_tmp2 (lkv_dd = 1, the caller unlinks it) and that path is returned instead of the source.
lkv_dedupe_src:
        push    rbx
        push    r12
        mov     rbx, rdi
        mov     qword ptr [rip+lkv_dd], 0
        call    ensure_arenas
        test    rax, rax
        jnz     .Lds_src
        call    mrg_begin
        mov     rdi, rbx
        xor     esi, esi
        xor     edx, edx
        call    mrg_load
        test    eax, eax
        jnz     .Lds_rel
        cmp     qword ptr [rip+mrg_full], 0
        jne     .Lds_rel
        call    mrg_sort
        mov     rdi, rax
        mov     qword ptr [rip+mrg_dropped], 0
        call    mrg_dedupe
        cmp     qword ptr [rip+mrg_dropped], 0
        je      .Lds_rel
        mov     r12, rax
        lea     rdi, [rip+lkv_tmp2]
        lea     rsi, [rip+lkv_dst]
        lea     rdx, [rip+lkv_tmp2+PATHMAX-8]
        call    bcz
        mov     rdi, rax
        lea     rsi, [rip+lkv_x_dd]
        lea     rdx, [rip+lkv_tmp2+PATHMAX+8]
        call    bcz
        lea     rdi, [rip+lkv_tmp2]
        mov     rsi, r12
        call    mrg_write_v4
        mov     r12d, eax
        call    mrg_release
        test    r12d, r12d
        jnz     .Lds_src
        mov     qword ptr [rip+lkv_dd], 1
        lea     rax, [rip+lkv_tmp2]
        jmp     .Lds_ret
.Lds_rel:
        call    mrg_release
.Lds_src:
        mov     rax, rbx
.Lds_ret:
        pop     r12
        pop     rbx
        ret
        .section .rodata
lkv_x_dd:       .asciz ".dd"
        .text

# lkv_one(rdi=src) -> eax 0 ok / 1 skipped / -1 fatal
lkv_one:
        push    rbx
        push    rbp
        push    r12
        push    r13
        push    r14
        push    r15
        mov     rbx, rdi
        mov     qword ptr [rip+mrg_dropped], 0
        call    lkv_target
        mov     r12, rax                    # dst
        mov     rdi, rbx
        mov     rsi, r12
        call    strcmp
        test    eax, eax
        jnz     .Lvo_diff
        lea     rdi, [rip+lkv_same]
        mov     rsi, rbx
        lea     rdx, [rip+lkio_m_nl]
        call    lkio_err3
        mov     eax, 1
        jmp     .Lvo_x
.Lvo_diff:
        cmp     qword ptr [rip+lkv_force], 0
        jne     .Lvo_go
        mov     rdi, r12
        call    lkio_exists
        test    eax, eax
        jz      .Lvo_go
        lea     rdi, [rip+lkv_exists]
        mov     rsi, r12
        lea     rdx, [rip+lkio_m_nl]
        call    lkio_err3
        mov     eax, 1
        jmp     .Lvo_x
.Lvo_go:
        mov     rdi, r12
        call    lkio_busy
        test    eax, eax
        jz      .Lvo_free
        lea     rdi, [rip+lkv_same]
        mov     rsi, r12
        lea     rdx, [rip+lkio_m_nl]
        call    lkio_err3
        mov     eax, 1
        jmp     .Lvo_x
.Lvo_free:
        mov     rax, [rip+lkv_to]
        cmp     rax, 3
        je      .Lvo_crypt
        cmp     rax, 0
        je      .Lvo_logk
        # --- csv / md / tsv: run the lkc reader with its output redirected into dst.tmp ---
        call    ensure_arenas
        test    rax, rax
        jnz     .Lvo_fail
        lea     rdi, [rip+lkv_tmp]
        mov     rsi, r12
        lea     rdx, [rip+lkv_tmp+PATHMAX-8]
        call    bcz
        mov     rdi, rax
        lea     rsi, [rip+cc_s_tmp]
        lea     rdx, [rip+lkv_tmp+PATHMAX+8]
        call    bcz
        mov     eax, SYS_unlink
        lea     rdi, [rip+lkv_tmp]
        syscall
        mov     eax, SYS_open
        lea     rdi, [rip+lkv_tmp]
        mov     esi, 1|O_CREAT|O_EXCL|O_CLOEXEC|O_NOFOLLOW
        mov     edx, 0600
        syscall
        test    rax, rax
        js      .Lvo_fail
        mov     r13, rax
        call    out_flush
        mov     r14, [rip+out_fd]
        mov     [rip+out_fd], r13
        mov     rax, [rip+color_on]
        mov     [rip+lkv_save_color], rax
        mov     qword ptr [rip+color_on], 0
        mov     rax, [rip+cfg_lknum]
        mov     [rip+lkv_save_lknum], rax
        mov     qword ptr [rip+cfg_lknum], 0
        mov     qword ptr [rip+lkc_have], 0
        mov     qword ptr [rip+lkc_desc], 0
        mov     qword ptr [rip+lkc_total], 0
        mov     qword ptr [rip+lkc_quiet], 1
        mov     qword ptr [rip+lkc_abs], 1
        mov     rax, [rip+lkv_to]
        mov     edx, FMT_CSV
        cmp     rax, 1
        je      .Lvo_f1
        mov     edx, FMT_MD
        cmp     rax, 2
        je      .Lvo_f1
        mov     edx, FMT_TSV
.Lvo_f1:
        mov     [rip+lkc_fmt], rdx
        mov     qword ptr [rip+lkc_desc], 0         # files are always written oldest first
        xor     eax, eax
        cmp     qword ptr [rip+mrg_nodedupe], 0
        sete    al
        mov     [rip+lkc_dedupe], rax
        mov     rdi, rbx
        call    lkc_one_file
        mov     qword ptr [rip+lkc_dedupe], 0
        call    out_flush
        mov     qword ptr [rip+lkc_quiet], 0
        mov     qword ptr [rip+lkc_abs], 0
        mov     rax, [rip+lkv_save_color]
        mov     [rip+color_on], rax
        mov     rax, [rip+lkv_save_lknum]
        mov     [rip+cfg_lknum], rax
        mov     [rip+out_fd], r14
        mov     r15, [rip+lkc_total]
        mov     eax, 74
        mov     rdi, r13
        syscall
        mov     eax, SYS_close
        mov     rdi, r13
        syscall
        test    r15, r15
        jz      .Lvo_norows
        mov     eax, SYS_rename
        lea     rdi, [rip+lkv_tmp]
        mov     rsi, r12
        syscall
        test    rax, rax
        js      .Lvo_rm
        jmp     .Lvo_ok
.Lvo_norows:
        mov     eax, SYS_unlink
        lea     rdi, [rip+lkv_tmp]
        syscall
        lea     rdi, [rip+lkv_empty]
        mov     rsi, rbx
        lea     rdx, [rip+lkio_m_nl]
        call    lkio_err3
        mov     eax, 1
        jmp     .Lvo_x
.Lvo_rm:
        mov     eax, SYS_unlink
        lea     rdi, [rip+lkv_tmp]
        syscall
        jmp     .Lvo_fail
        # --- to logk (v4): decode, sort, rewrite ---
.Lvo_logk:
        call    ensure_arenas
        test    rax, rax
        jnz     .Lvo_fail
        call    mrg_begin
        mov     rdi, rbx
        xor     esi, esi
        xor     edx, edx
        call    mrg_load
        test    eax, eax
        jnz     .Lvo_lkfail
        cmp     qword ptr [rip+mrg_full], 0
        jne     .Lvo_lkfail
        call    mrg_sort
        mov     rdi, rax
        cmp     qword ptr [rip+mrg_nodedupe], 0
        jne     .Lvo_nodd
        call    mrg_dedupe                  # drop rows identical down to the second
.Lvo_nodd:
        mov     rsi, rax
        mov     rdi, r12
        call    mrg_write_v4
        mov     r15d, eax
        call    mrg_release
        test    r15d, r15d
        jnz     .Lvo_fail
        mov     r15, [rip+mrg_written]
        jmp     .Lvo_ok
.Lvo_lkfail:
        call    mrg_release
        jmp     .Lvo_fail
        # --- to lkcrypt: encrypt the raw file bytes ---
.Lvo_crypt:
        mov     esi, 1
        call    lkcrypt_getpass
        test    eax, eax
        jz      .Lvo_cp
        lea     rdi, [rip+lkv_cr_bad]
        call    out_cstr
        mov     eax, -1
        jmp     .Lvo_x
.Lvo_cp:
        mov     rax, rbx
        cmp     qword ptr [rip+mrg_nodedupe], 0
        jne     .Lvo_cpn
        mov     rdi, rbx
        call    lkv_dedupe_src              # rax = file to encrypt (the source, or a de-duplicated copy)
        mov     qword ptr [rip+lkv_dd], 0
.Lvo_cpn:
        mov     rdi, rax
        call    lk_map_any
        push    rax
        push    rdx
        cmp     qword ptr [rip+lkv_dd], 0
        je      .Lvo_ddn
        mov     eax, SYS_unlink             # the mapping stays valid after unlink
        lea     rdi, [rip+lkv_tmp2]
        syscall
        mov     qword ptr [rip+lkv_dd], 0
.Lvo_ddn:
        pop     rdx
        pop     rax
        test    rax, rax
        test    rax, rax
        jz      .Lvo_fail
        mov     r13, rax
        mov     r14, rdx
        mov     rdi, rax
        mov     rsi, rdx
        call    lkcrypt_seal
        test    rax, rax
        jz      .Lvo_cf
        mov     rbp, rax
        mov     r15, rdx
        mov     rdi, r12
        mov     rsi, rbp
        call    wr_atomic
        mov     [rip+lkv_rc], rax
        mov     eax, SYS_munmap
        mov     rdi, rbp
        mov     rsi, [rip+cc_maplen]
        syscall
        mov     rdi, r13
        mov     rsi, r14
        call    unmap_file
        cmp     qword ptr [rip+lkv_rc], 0
        jne     .Lvo_fail
        lea     rdi, [rip+lkv_okp]
        call    out_cstr
        mov     rdi, rbx
        call    out_cstr
        lea     rdi, [rip+lkcr_arrow]
        call    out_cstr
        mov     rdi, r12
        call    out_cstr
        lea     rdi, [rip+lkio_m_nl]
        call    out_cstr
        inc     qword ptr [rip+lkv_nconv]
        xor     eax, eax
        jmp     .Lvo_x
.Lvo_cf:
        mov     rdi, r13
        mov     rsi, r14
        call    unmap_file
.Lvo_fail:
        lea     rdi, [rip+lkv_badio]
        mov     rsi, r12
        lea     rdx, [rip+lkio_m_nl]
        call    lkio_err3
        mov     eax, 1
        jmp     .Lvo_x
.Lvo_ok:
        lea     rdi, [rip+lkv_okp]
        call    out_cstr
        mov     rdi, rbx
        call    out_cstr
        lea     rdi, [rip+lkcr_arrow]
        call    out_cstr
        mov     rdi, r12
        call    out_cstr
        lea     rdi, [rip+lkcr_open]
        call    out_cstr
        mov     rax, r15
        call    lkio_say_u
        cmp     qword ptr [rip+mrg_dropped], 0
        je      .Lvo_nodrop
        lea     rdi, [rip+lkv_dropm]
        call    out_cstr
        mov     rax, [rip+mrg_dropped]
        call    lkio_say_u
        lea     rdi, [rip+lkv_dropm2]
        call    out_cstr
        jmp     .Lvo_dropd
.Lvo_nodrop:
        lea     rdi, [rip+lkv_rows]
        call    out_cstr
.Lvo_dropd:
        inc     qword ptr [rip+lkv_nconv]
        xor     eax, eax
.Lvo_x:
        pop     r15
        pop     r14
        pop     r13
        pop     r12
        pop     rbp
        pop     rbx
        ret
