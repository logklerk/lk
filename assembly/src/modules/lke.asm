# =====================================================================
#  lke module  v0.1.0                                    (src/modules/lke.asm)
#    lke conf       edit lk.conf in $VISUAL / $EDITOR (fallback vi), then reload it
#    lke taxonomy   edit taxonomy.conf (only if that file exists)
# =====================================================================
        LK_MODULE lke, "0.1.0", cmd_lke
        .section .rodata
s_lke:          .asciz "lke"
lke_conf:       .asciz "conf"
lke_tax:        .asciz "taxonomy"
lke_tax2:       .asciz "tax"
lke_pre:        .asciz "exec ${VISUAL:-${EDITOR:-vi}} '"
lke_post:       .asciz "'"
lke_usage:      .ascii "[!] lke conf        edit lk.conf (then reloaded)\n"
                .asciz "[!] lke taxonomy    edit taxonomy.conf (if you have one)\n"
lke_notax:      .asciz "[!] no taxonomy.conf here; the taxonomy lives in the [taxonomy] section of lk.conf: use  lke conf\n"
lke_quote:      .asciz "[!] lke: refusing a path that contains a quote\n"
lke_reload:     .asciz "[+] lk.conf reloaded\n"
lke_reload_t:   .asciz "[+] taxonomy reloaded\n"
        .section .bss
lke_cmd:        .skip PATHMAX+256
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
        jz      .Lke_usage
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
        # reload the settings (and the taxonomy) so that the edit is live right away
        call    init_config
        lea     rdi, [rip+lke_reload]
        test    r12d, r12d
        jz      .Lke_say
        lea     rdi, [rip+lke_reload_t]
.Lke_say:
        call    out_cstr
        jmp     .Lke_done
.Lke_usage:
        lea     rdi, [rip+lke_usage]
        call    out_cstr
.Lke_done:
        call    out_flush
        xor     eax, eax
        pop     r12
        pop     rbx
        ret
