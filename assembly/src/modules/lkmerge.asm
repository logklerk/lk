# =====================================================================
#  lkmerge module  v0.1.0                              (src/modules/lkmerge.asm)
#    lkmerge <file|dir>... [-d TARGET.logk] [-f] [-n] [-r]      explicit files / folders
#    lkmerge -t|-m|-y|-h|-a [logk|csv|md|all|lkcrypt]            today | month | year | hour | everything in LK_DIR
#  Rows are merged by their date column (not by file name), sorted by time and written as ONE LOGK v4 file:
#    -h YYYYMMDDhh.logk  -t YYYYMMDD.logk  -m YYYYMM.logk  -y YYYY.logk  -a <LK_MERGE_NAME>.logk (default merged.logk)
#  -d overrides the target.  -f replaces an existing target that is not one of the inputs.
#  -n keeps duplicate rows; -r deletes the merged input files afterwards (explicit files / -a only).
# =====================================================================
        LK_MODULE lkmerge, "0.1.1", cmd_lkmerge
        .section .rodata
s_lkmerge:      .asciz "lkmerge"
lkm_usage:      .ascii "[!] lkmerge <file|dir>... [-d TARGET.logk] [-f] [-n] [-r]\n"
                .ascii "[!] lkmerge -t|-m|-y|-h|-a [logk|csv|md|all|lkcrypt]   (-t today, -m month, -y year, -h hour, -a all)\n"
                .asciz "[!] target: -h YYYYMMDDhh.logk  -t YYYYMMDD.logk  -m YYYYMM.logk  -y YYYY.logk  -a merged.logk (LK_MERGE_NAME)\n"
lkm_w_logk:     .asciz "logk"
lkm_w_csv:      .asciz "csv"
lkm_w_md:       .asciz "md"
lkm_w_all:      .asciz "all"
lkm_w_lkc:      .asciz "lkcrypt"
lkm_o_d:        .asciz "-d"
lkm_o_f:        .asciz "-f"
lkm_o_n:        .asciz "-n"
lkm_o_r:        .asciz "-r"
lkm_o_k:        .asciz "-k"
lkm_o_pfd:      .asciz "--pass-fd"
lkm_flags:      .ascii "hty\0"              # unused placeholder
lkm_nosrc:      .asciz "[!] lkmerge: no input files\n"
lkm_nothing:    .asciz "[!] lkmerge: no rows to merge\n"
lkm_full:       .asciz "[!] lkmerge: more than 1,048,576 rows or 64 MiB of text in memory; nothing written. Merge in smaller steps (-m / -t / -h)\n"
lkm_busy:       .asciz "[!] lkmerge: target is the live file of a running session (LK_CREATION_STYLE=\"unified\" writes the same name: use another LK_MERGE_NAME, or -d): "
lkm_exists:     .asciz "[!] lkmerge: target exists and is not an input (use -f to replace it): "
lkm_rm_period:  .asciz "[!] lkmerge: -r is only allowed with explicit inputs or -a (the period modes keep only part of each file)\n"
lkm_ioerr:      .asciz "[!] lkmerge: could not write the target (nothing was changed): "
lkm_ok1:        .asciz "[+] lkmerge: "
lkm_ok2:        .asciz " files, "
lkm_ok3:        .asciz " rows -> "
lkm_ok4:        .asciz "  (duplicates dropped: "
lkm_ok5:        .asciz ", unusable rows skipped: "
lkm_ok6:        .asciz ")\n"
lkm_rmmsg:      .asciz "[+] removed merged inputs: "
lkm_dirbad:     .asciz "[!] lkmerge: bad LK_DIR\n"
lkm_slash:      .asciz "/"
        .section .bss
        .balign 8
lkm_mode:       .skip 8                     # 0 explicit 1 hour 2 day 3 month 4 year 5 all
lkm_mask:       .skip 8
lkm_target:     .skip 8
lkm_force:      .skip 8
lkm_rm:         .skip 8
lkm_nfiles:     .skip 8
lkm_shift:      .skip 8
lkm_ref:        .skip 8
lkm_tbuf:       .skip PATHMAX+64
lkm_dirb:       .skip PATHMAX+64
lkm_nin:        .skip 8
lkm_intarget:   .skip 8
        .text

cmd_lkmerge:
        push    rbx
        push    rbp
        push    r12
        push    r13
        push    r14
        push    r15
        mov     r12, rdi
        mov     qword ptr [rip+lkio_np], 0
        mov     qword ptr [rip+lkio_pool_used], 0
        mov     qword ptr [rip+lkm_mode], 0
        mov     qword ptr [rip+lkm_mask], 9              # logk + bin
        mov     qword ptr [rip+lkm_target], 0
        mov     qword ptr [rip+lkm_force], 0
        mov     qword ptr [rip+lkm_rm], 0
        mov     qword ptr [rip+mrg_nodedupe], 0
        mov     qword ptr [rip+pass_file], 0
        mov     qword ptr [rip+pass_fd], -1
        mov     qword ptr [rip+pass_isfile], 0
        # LK_DIR as a NUL-terminated prefix of our own
        lea     rdi, [rip+lkm_dirb]
        lea     rsi, [rip+pathbuf]
        mov     rcx, [rip+dir_len]
        rep movsb
        mov     byte ptr [rdi], 0
        xor     r13d, r13d                  # positional count
.Lm_tok:
        mov     rdi, r12
        call    lkio_next
        mov     r12, rdx
        test    rax, rax
        jz      .Lm_run
        mov     rbx, rax
        cmp     byte ptr [rbx], '-'
        jne     .Lm_word
        cmp     byte ptr [rbx+1], 0
        je      .Lm_word
        cmp     byte ptr [rbx+2], 0
        jne     .Lm_long
        movzx   eax, byte ptr [rbx+1]
        mov     ecx, 1
        cmp     al, 'h'
        je      .Lm_period
        inc     ecx
        cmp     al, 't'
        je      .Lm_period
        inc     ecx
        cmp     al, 'm'
        je      .Lm_period
        inc     ecx
        cmp     al, 'y'
        je      .Lm_period
        inc     ecx
        cmp     al, 'a'
        je      .Lm_period
        cmp     al, 'f'
        je      .Lm_f
        cmp     al, 'n'
        je      .Lm_n
        cmp     al, 'r'
        je      .Lm_r
        cmp     al, 'd'
        je      .Lm_d
        cmp     al, 'k'
        je      .Lm_k
        jmp     .Lm_usage
.Lm_long:
        lea     rsi, [rip+lkm_o_pfd]
        mov     rdi, rbx
        call    streq
        test    eax, eax
        jz      .Lm_usage
        mov     rdi, r12
        call    lkio_next
        mov     r12, rdx
        test    rax, rax
        jz      .Lm_usage
        mov     rdi, rax
        call    parse_int
        mov     [rip+pass_fd], rax
        jmp     .Lm_tok
.Lm_period:
        mov     [rip+lkm_mode], rcx
        jmp     .Lm_tok
.Lm_f:
        mov     qword ptr [rip+lkm_force], 1
        jmp     .Lm_tok
.Lm_n:
        mov     qword ptr [rip+mrg_nodedupe], 1
        jmp     .Lm_tok
.Lm_r:
        mov     qword ptr [rip+lkm_rm], 1
        jmp     .Lm_tok
.Lm_d:
        mov     rdi, r12
        call    lkio_next
        mov     r12, rdx
        test    rax, rax
        jz      .Lm_usage
        mov     [rip+lkm_target], rax
        jmp     .Lm_tok
.Lm_k:
        mov     rdi, r12
        call    lkio_next
        mov     r12, rdx
        test    rax, rax
        jz      .Lm_usage
        mov     [rip+pass_file], rax
        jmp     .Lm_tok
.Lm_word:
        # type words
        lea     rsi, [rip+lkm_w_logk]
        mov     rdi, rbx
        call    streq
        mov     ecx, 9
        test    eax, eax
        jnz     .Lm_setmask
        lea     rsi, [rip+lkm_w_csv]
        mov     rdi, rbx
        call    streq
        mov     ecx, 2
        test    eax, eax
        jnz     .Lm_setmask
        lea     rsi, [rip+lkm_w_md]
        mov     rdi, rbx
        call    streq
        mov     ecx, 4
        test    eax, eax
        jnz     .Lm_setmask
        lea     rsi, [rip+lkm_w_all]
        mov     rdi, rbx
        call    streq
        mov     ecx, 15                     # logk csv md bin (encrypted files only when named / type lkcrypt)
        test    eax, eax
        jnz     .Lm_setmask
        lea     rsi, [rip+lkm_w_lkc]
        mov     rdi, rbx
        call    streq
        mov     ecx, 16
        test    eax, eax
        jnz     .Lm_setmask
        # a path: directory (scanned with the type mask, after all words are known) or file
        mov     rdi, rbx
        call    lkio_is_dir
        test    eax, eax
        jz      .Lm_file
        # remember directories as they are; they are expanded in .Lm_run
        mov     rdi, rbx
        call    lkio_add_path
        jmp     .Lm_tok
.Lm_file:
        mov     rdi, rbx
        call    lkio_add_path
        jmp     .Lm_tok
.Lm_setmask:
        mov     [rip+lkm_mask], rcx
        jmp     .Lm_tok
.Lm_run:
        mov     rax, [rip+lkm_mode]
        test    rax, rax
        jnz     .Lm_pmode
        cmp     qword ptr [rip+lkio_np], 0
        je      .Lm_usage
        jmp     .Lm_expand
.Lm_pmode:
        cmp     qword ptr [rip+lkm_rm], 0
        je      .Lm_pm2
        cmp     rax, 5
        je      .Lm_pm2
        lea     rdi, [rip+lkm_rm_period]
        call    out_cstr
        jmp     .Lm_done
.Lm_pm2:
        cmp     qword ptr [rip+lkio_np], 0
        jne     .Lm_expand
        # period modes with no explicit inputs scan LK_DIR
        lea     rdi, [rip+lkm_dirb]
        cmp     byte ptr [rdi], 0
        je      .Lm_dirbad
        mov     esi, [rip+lkm_mask]
        call    lkio_scan
        jmp     .Lm_setup
.Lm_dirbad:
        lea     rdi, [rip+lkm_dirbad]
        call    out_cstr
        jmp     .Lm_done
.Lm_expand:
        # replace directory entries by their files (in place: build a second list after the first)
        mov     r14, [rip+lkio_np]
        xor     r15d, r15d
.Lm_ex:
        cmp     r15, r14
        jae     .Lm_exdone
        lea     rax, [rip+lkio_paths]
        mov     rdi, [rax+r15*8]
        inc     r15
        mov     rbp, rdi
        call    lkio_is_dir
        test    eax, eax
        jz      .Lm_exkeep
        mov     rdi, rbp
        mov     esi, [rip+lkm_mask]
        call    lkio_scan
        mov     rax, r15
        dec     rax
        lea     rcx, [rip+lkio_paths]
        mov     qword ptr [rcx+rax*8], 0    # mark the directory entry as consumed
        jmp     .Lm_ex
.Lm_exkeep:
        jmp     .Lm_ex
.Lm_exdone:
.Lm_setup:
        # reference time / shift
        call    lkio_now_key
        mov     [rip+lkm_ref], rax
        mov     rax, [rip+lkm_mode]
        lea     rcx, [rip+lkm_shifts]
        mov     rax, [rcx+rax*8]
        mov     [rip+lkm_shift], rax
        # target path
        mov     rdi, [rip+lkm_target]
        test    rdi, rdi
        jnz     .Lm_havetgt
        lea     rdi, [rip+lkm_tbuf]
        lea     rsi, [rip+lkm_dirb]
        lea     rdx, [rip+lkm_tbuf+PATHMAX-200]
        call    bcz
        mov     rbx, rax
        mov     rax, [rip+lkm_mode]
        cmp     rax, 5
        jae     .Lm_namedef
        test    rax, rax
        jz      .Lm_namedef
        # digits from the current time: hour 10, day 8, month 6, year 4
        lea     rcx, [rip+lkm_ndig]
        mov     rcx, [rcx+rax*8]
        lea     rsi, [rip+lkio_tsb]
        mov     rdi, rbx
        rep movsb
        mov     byte ptr [rdi], 0
        mov     rdi, rdi
        jmp     .Lm_ext
.Lm_namedef:
        mov     rdi, rbx
        mov     rsi, [rip+merge_name_ptr]
        lea     rdx, [rip+lkm_tbuf+PATHMAX-100]
        call    bcz
        mov     rdi, rax
.Lm_ext:
        lea     rsi, [rip+s_x_logk]
        lea     rdx, [rip+lkm_tbuf+PATHMAX+32]
        call    bcz
        lea     rax, [rip+lkm_tbuf]
        mov     [rip+lkm_target], rax
.Lm_havetgt:
        # nothing to do without inputs
        xor     r14d, r14d
        xor     r15d, r15d                  # number of real inputs
.Lm_cnt:
        cmp     r14, [rip+lkio_np]
        jae     .Lm_cntd
        lea     rax, [rip+lkio_paths]
        cmp     qword ptr [rax+r14*8], 0
        je      .Lm_cn
        inc     r15
.Lm_cn:
        inc     r14
        jmp     .Lm_cnt
.Lm_cntd:
        test    r15, r15
        jz      .Lm_nosrc
        mov     [rip+lkm_nin], r15
        # refuse a target that is a running session's file
        mov     rdi, [rip+lkm_target]
        call    lkio_busy
        test    eax, eax
        jz      .Lm_notbusy
        lea     rdi, [rip+lkm_busy]
        mov     rsi, [rip+lkm_target]
        lea     rdx, [rip+lkio_m_nl]
        call    lkio_err3
        jmp     .Lm_done
.Lm_notbusy:
        # is the target one of the inputs?
        mov     qword ptr [rip+lkm_intarget], 0
        xor     r14d, r14d
.Lm_it:
        cmp     r14, [rip+lkio_np]
        jae     .Lm_itd
        lea     rax, [rip+lkio_paths]
        mov     rdi, [rax+r14*8]
        inc     r14
        test    rdi, rdi
        jz      .Lm_it
        mov     rsi, [rip+lkm_target]
        call    strcmp
        test    eax, eax
        jnz     .Lm_it
        mov     qword ptr [rip+lkm_intarget], 1
        jmp     .Lm_it
.Lm_itd:
        cmp     qword ptr [rip+lkm_force], 0
        jne     .Lm_load
        cmp     qword ptr [rip+lkm_intarget], 0
        jne     .Lm_load
        mov     rdi, [rip+lkm_target]
        call    lkio_exists
        test    eax, eax
        jz      .Lm_load
        lea     rdi, [rip+lkm_exists]
        mov     rsi, [rip+lkm_target]
        lea     rdx, [rip+lkio_m_nl]
        call    lkio_err3
        jmp     .Lm_done
.Lm_load:
        call    ensure_arenas
        test    rax, rax
        jnz     .Lm_done
        call    mrg_begin
        xor     r14d, r14d
.Lm_ld:
        cmp     r14, [rip+lkio_np]
        jae     .Lm_ldd
        lea     rax, [rip+lkio_paths]
        mov     rdi, [rax+r14*8]
        inc     r14
        test    rdi, rdi
        jz      .Lm_ld
        mov     esi, [rip+lkm_shift]
        mov     rdx, [rip+lkm_ref]
        call    mrg_load
        test    eax, eax
        jnz     .Lm_abort                   # an unreadable input: do not write a partial merge
        cmp     qword ptr [rip+mrg_full], 0
        je      .Lm_ld
        lea     rdi, [rip+lkm_full]
        call    out_cstr
        jmp     .Lm_abort
.Lm_ldd:
        call    mrg_sort
        test    rax, rax
        jz      .Lm_empty
        cmp     qword ptr [rip+mrg_nodedupe], 0
        jne     .Lm_wr
        mov     rdi, rax
        call    mrg_dedupe
.Lm_wr:
        mov     rbx, rax
        mov     rdi, [rip+lkm_target]
        mov     rsi, rbx
        call    mrg_write_v4
        test    eax, eax
        jz      .Lm_wrote
        cmp     eax, 1
        je      .Lm_empty
        lea     rdi, [rip+lkm_ioerr]
        mov     rsi, [rip+lkm_target]
        lea     rdx, [rip+lkio_m_nl]
        call    lkio_err3
        jmp     .Lm_abort
.Lm_empty:
        lea     rdi, [rip+lkm_nothing]
        call    out_cstr
        jmp     .Lm_abort
.Lm_wrote:
        lea     rdi, [rip+lkm_ok1]
        call    out_cstr
        mov     rax, [rip+lkm_nin]
        call    lkio_say_u
        lea     rdi, [rip+lkm_ok2]
        call    out_cstr
        mov     rax, [rip+mrg_written]
        call    lkio_say_u
        lea     rdi, [rip+lkm_ok3]
        call    out_cstr
        mov     rdi, [rip+lkm_target]
        call    out_cstr
        lea     rdi, [rip+lkm_ok4]
        call    out_cstr
        mov     rax, [rip+mrg_dropped]
        call    lkio_say_u
        lea     rdi, [rip+lkm_ok5]
        call    out_cstr
        mov     rax, [rip+mrg_skipped]
        call    lkio_say_u
        lea     rdi, [rip+lkm_ok6]
        call    out_cstr
        # -r: delete merged inputs, only when everything was written (no skipped rows) and the input is idle
        cmp     qword ptr [rip+lkm_rm], 0
        je      .Lm_abort
        cmp     qword ptr [rip+mrg_skipped], 0
        jne     .Lm_abort
        xor     r14d, r14d
.Lm_rm:
        cmp     r14, [rip+lkio_np]
        jae     .Lm_abort
        lea     rax, [rip+lkio_paths]
        mov     rdi, [rax+r14*8]
        inc     r14
        test    rdi, rdi
        jz      .Lm_rm
        mov     rbp, rdi
        mov     rsi, [rip+lkm_target]
        call    strcmp
        test    eax, eax
        jz      .Lm_rm
        mov     rdi, rbp
        call    lkio_busy
        test    eax, eax
        jnz     .Lm_rm
        mov     eax, SYS_unlink
        mov     rdi, rbp
        syscall
        lea     rdi, [rip+lkm_rmmsg]
        mov     rsi, rbp
        lea     rdx, [rip+lkio_m_nl]
        call    lkio_err3
        jmp     .Lm_rm
.Lm_abort:
        call    mrg_release
        jmp     .Lm_done
.Lm_nosrc:
        lea     rdi, [rip+lkm_nosrc]
        call    out_cstr
        jmp     .Lm_done
.Lm_usage:
        lea     rdi, [rip+lkm_usage]
        call    out_cstr
.Lm_done:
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
        .section .rodata
        .balign 8
lkm_shifts:     .quad 0, 16, 24, 32, 40, 0
lkm_ndig:       .quad 0, 10, 8, 6, 4, 0
        .text
