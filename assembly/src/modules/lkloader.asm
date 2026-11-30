# =====================================================================
#  LogKlerk lkloader module  v0.0.6               (src/modules/lkloader.asm)
#  Module manager: the bridge between main.asm and the other modules.
#
#  WHY IT DOES NOT "AUTO-DETECT" AT RUN TIME
#    LK is static assembly with no libc: modules are linked at BUILD time.
#    `make` runs scripts/genmods.sh, which scans src/modules/*.asm and writes
#    src/modules.inc (the .include lines + the table lk_mod_table). At run time
#    lkloader only switches the modules that are already compiled in on or off.
#    `lkloader list` shows exactly what is compiled in.
#
#  main.asm never reads LK_LOADER_* itself. For lkc / lks / lkloader it calls
#      lkl_gate(name) -> entry point | 0 (the reason was printed)
#  and lkl_print_list / lkl_print_enabled for `-h` / `--version`.
#
#  Commands
#      lkloader list             all modules: version + true/false in one view
#      lkloader refresh          reload lk.conf (+ other *.conf) and show the list
#      lkloader lkc true|false   enable / disable a module (writes lk.conf)
#      lkloader lkc check        print true / false
#
#  Settings  ~/.config/logklerk/lk.conf, one key per module:
#      [lkloader]
#      LK_LOADER_LKC="true"
#      LK_LOADER_LKS="false"
#    * a missing key = enabled
#    * `lkloader <mod> true|false` writes through the same temp file + atomic
#      rename() as lkset (write_conf_atomic); the section / key is created when
#      it does not exist
#    * LK_LOADER_X="value" is also read from any other
#      ~/.config/logklerk/<name>.conf (read lazily, only when a key is not in
#      lk.conf; lk.conf wins; between two other files the first one found wins)
#
#  Toggle rules (identical for every module; "current" = the effective value)
#      lkloader lkc false   current true   -> that line becomes "false"
#      lkloader lkc false   current false  -> nothing happens
#      lkloader lks true    current false  -> that line becomes "true"
#      lkloader lks true    current true   -> nothing happens
#      key missing: the line is appended (to [lkloader], created if needed)
#
#  Protection: lkloader is a CORE module (LK_MODF_CORE): it can not be disabled.
#  Unknown module names print an error and set the exit code to 2.
#  A module whose header ABI differs from LK_MOD_ABI is skipped with a warning.
#
#  Needs from main.asm : LK_MODULE, LK_MOD_ABI, LK_MODF_CORE, lk_mod_table (generated),
#      lkl_keys / lkl_vals / lkl_count / lkl_store / lkl_eused / lkl_xloaded / lkl_keybuf,
#      conf_put, init_config, parse_bool, s_sec_lkl, s_on_true, s_off_false, exit_code,
#      out_* , write_all, strlen, streq, starts_with, skip_ws, bcopy_z, read_conf_raw,
#      confpath, pbuf2, filebuf, dirbuf, entrybuf, ks_elen, ENTRYMAX, PATHMAX, SYS_*
# =====================================================================
        LK_MODULE lkloader, "0.0.6", cmd_lkloader, LK_MODF_CORE

        .section .rodata
s_lkl_prefix:   .asciz "LK_LOADER_"
s_lkl_conf:     .asciz ".conf"
s_lkl_lkconf:   .asciz "lk.conf"
s_lkl_list:     .asciz "list"
s_lkl_refresh:  .asciz "refresh"
s_lkl_check:    .asciz "check"
s_lkl_help:     .asciz "help"
s_lkl_h1:       .asciz "[!] lkloader: "
s_lkl_h2:       .asciz " module(s) compiled in (fixed at build time; lkloader switches them on/off)\n"
s_lkl_core:     .asciz " (core)"
s_lkl_abi:      .asciz "skipped (incompatible ABI)"
s_lkl_mods:     .asciz "modules:"
s_lkl_pre:      .asciz "[!] "
s_lkl_eq:       .asciz " = "
s_lkl_refd:     .asciz "[!] lkloader: settings reloaded\n"
s_lkl_same:     .asciz "[!] lkloader: nothing to do, already "
s_lkl_ind:      .asciz "    "
m_lkl_usage:    .asciz "[!] lkloader <list|refresh> | <module> <true|false|check>\n"
m_lkl_nocomp:   .asciz ": module not compiled in (modules are linked at build time: run make)\n"
m_lkl_off1:     .asciz ": module is disabled. Enable it with: lkloader "
m_lkl_off2:     .asciz " true\n"
m_lkl_abibad:   .asciz ": incompatible module header (ABI mismatch), skipped\n"
m_lkl_unk1:     .asciz "[!] lkloader: unknown module '"
m_lkl_unk2:     .asciz "' (compiled in:"
m_lkl_unk3:     .asciz ")\n"
m_lkl_corerr:   .asciz "[!] lkloader: lkloader is a core module and cannot be disabled\n"
m_lkl_big:      .asciz "[!] lkloader: lk.conf too big\n"
m_lkl_wr:       .asciz "[!] lkloader: could not write lk.conf\n"

        .text

# lkl_err(rdi=cstr): write the string to stderr.   CLOBBER: rax, rcx, rdx, rsi, rdi, r11
lkl_err:
        push    rbx
        mov     rbx, rdi
        call    strlen
        mov     rdx, rax
        mov     rsi, rbx
        mov     edi, 2
        call    write_all
        pop     rbx
        ret

# lkl_find(rdi=name cstr) -> rax = module header / 0.   CLOBBER: rax, rcx, rsi
lkl_find:
        push    rbx
        lea     rbx, [rip+lk_mod_table]
.Lkl_f1:
        mov     rsi, [rbx]
        test    rsi, rsi
        jz      .Lkl_f2
        mov     rsi, [rsi]                  # header -> name
        call    streq
        test    eax, eax
        jnz     .Lkl_f3
        add     rbx, 8
        jmp     .Lkl_f1
.Lkl_f2:
        xor     eax, eax
        pop     rbx
        ret
.Lkl_f3:
        mov     rax, [rbx]
        pop     rbx
        ret

# lkl_mkkey(rdi=module name) -> rax = lkl_keybuf = "LK_LOADER_" + NAME (upper case)
# CLOBBER: rax, rcx, rdx, rsi, rdi
lkl_mkkey:
        push    rdi
        lea     rdi, [rip+lkl_keybuf]
        lea     rsi, [rip+s_lkl_prefix]
        lea     rdx, [rip+lkl_keybuf+56]
        call    bcopy_z
        mov     rdi, rax
        pop     rsi
        lea     rdx, [rip+lkl_keybuf+62]
.Lkl_k1:
        mov     al, [rsi]
        test    al, al
        jz      .Lkl_k3
        cmp     rdi, rdx
        jae     .Lkl_k3
        cmp     al, 'a'
        jb      .Lkl_k2
        cmp     al, 'z'
        ja      .Lkl_k2
        sub     al, 32
.Lkl_k2:
        mov     [rdi], al
        inc     rdi
        inc     rsi
        jmp     .Lkl_k1
.Lkl_k3:
        mov     byte ptr [rdi], 0
        lea     rax, [rip+lkl_keybuf]
        ret

# lkl_lookup(rdi=module name) -> rax = value cstr of its LK_LOADER_ key / 0 (no key).
# lk.conf's [lkloader] is searched first; other *.conf files are read only when
# the key is missing there (once per config load).
# CLOBBER: rax, rcx, rdx, rsi, rdi, r8-r11
lkl_lookup:
        push    rbx
        push    r12
        call    lkl_mkkey
        mov     r12, rax
.Lkl_l0:
        xor     ebx, ebx
.Lkl_l1:
        cmp     rbx, [rip+lkl_count]
        jae     .Lkl_l3
        lea     rax, [rip+lkl_keys]
        mov     rdi, [rax+rbx*8]
        mov     rsi, r12
        call    streq
        test    eax, eax
        jnz     .Lkl_l2
        inc     rbx
        jmp     .Lkl_l1
.Lkl_l2:
        lea     rax, [rip+lkl_vals]
        mov     rax, [rax+rbx*8]
        jmp     .Lkl_l5
.Lkl_l3:
        cmp     qword ptr [rip+lkl_xloaded], 0
        jne     .Lkl_l4
        call    lkl_load_extra
        jmp     .Lkl_l0
.Lkl_l4:
        xor     eax, eax
.Lkl_l5:
        pop     r12
        pop     rbx
        ret

# lkl_isenabled(rdi=module name) -> eax 1/0 (missing or unknown value = enabled)
lkl_isenabled:
        call    lkl_lookup
        test    rax, rax
        jz      .Lkl_e1
        mov     rdi, rax
        call    parse_bool
        test    eax, eax
        jns     .Lkl_e2
.Lkl_e1:
        mov     eax, 1
.Lkl_e2:
        ret

# lkl_effective(rdi=module header) -> eax 1 = usable and switched on
# (core modules are always on; a module with a foreign ABI is never on)
lkl_effective:
        test    qword ptr [rdi+32], LK_MODF_CORE
        jnz     .Lkl_y1
        cmp     qword ptr [rdi+24], LK_MOD_ABI
        jne     .Lkl_y0
        mov     rdi, [rdi]
        jmp     lkl_isenabled
.Lkl_y1:
        mov     eax, 1
        ret
.Lkl_y0:
        xor     eax, eax
        ret

# ---------------------------------------------------------------------
# lkl_gate(rdi=module name) -> rax = entry point / 0
# The only door main.asm uses. On 0 the reason went to stderr and exit_code = 1:
#   not compiled in / ABI mismatch (skipped) / switched off.
# ---------------------------------------------------------------------
lkl_gate:
        push    rbx
        push    r12
        mov     r12, rdi
        call    lkl_find
        test    rax, rax
        jz      .Lkl_g1
        mov     rbx, rax
        cmp     qword ptr [rbx+24], LK_MOD_ABI
        jne     .Lkl_g2
        test    qword ptr [rbx+32], LK_MODF_CORE
        jnz     .Lkl_g0
        mov     rdi, r12
        call    lkl_isenabled
        test    eax, eax
        jz      .Lkl_g3
.Lkl_g0:
        mov     rax, [rbx+16]
        jmp     .Lkl_gx
.Lkl_g1:
        lea     rdi, [rip+s_lkl_pre]
        call    lkl_err
        mov     rdi, r12
        call    lkl_err
        lea     rdi, [rip+m_lkl_nocomp]
        jmp     .Lkl_gf
.Lkl_g2:
        lea     rdi, [rip+s_lkl_pre]
        call    lkl_err
        mov     rdi, r12
        call    lkl_err
        lea     rdi, [rip+m_lkl_abibad]
        jmp     .Lkl_gf
.Lkl_g3:
        lea     rdi, [rip+s_lkl_pre]
        call    lkl_err
        mov     rdi, r12
        call    lkl_err
        lea     rdi, [rip+m_lkl_off1]
        call    lkl_err
        mov     rdi, r12
        call    lkl_err
        lea     rdi, [rip+m_lkl_off2]
.Lkl_gf:
        call    lkl_err
        mov     qword ptr [rip+exit_code], 1
        xor     eax, eax
.Lkl_gx:
        pop     r12
        pop     rbx
        ret

# ---------------------------------------------------------------------
# lkl_add(rdi=key cstr, rsi=value cstr): remember a key/value read from another
# *.conf (copied into lkl_store). Keys that are already known are ignored, so
# lk.conf (parsed first) wins. CLOBBER: rax, rcx, rdx, rsi, rdi, r8-r11
# ---------------------------------------------------------------------
lkl_add:
        push    rbx
        push    r12
        push    r13
        mov     r12, rdi
        mov     r13, rsi
        xor     ebx, ebx
.Lkl_a1:
        cmp     rbx, [rip+lkl_count]
        jae     .Lkl_a2
        lea     rax, [rip+lkl_keys]
        mov     rdi, [rax+rbx*8]
        mov     rsi, r12
        call    streq
        test    eax, eax
        jnz     .Lkl_a9                     # already known
        inc     rbx
        jmp     .Lkl_a1
.Lkl_a2:
        cmp     qword ptr [rip+lkl_count], LKL_MAX
        jae     .Lkl_a9
        mov     rdi, r12
        call    strlen
        mov     rbx, rax                    # key length
        mov     rdi, r13
        call    strlen
        mov     r9, rax                     # value length
        lea     rcx, [rbx+r9+2]
        mov     rdx, [rip+lkl_eused]
        lea     r8, [rdx+rcx]
        cmp     r8, LKL_STORE
        ja      .Lkl_a9
        mov     [rip+lkl_eused], r8
        lea     rdi, [rip+lkl_store]
        add     rdi, rdx
        mov     r8, [rip+lkl_count]
        lea     rax, [rip+lkl_keys]
        mov     [rax+r8*8], rdi
        mov     rsi, r12
        lea     rcx, [rbx+1]
        rep movsb
        lea     rax, [rip+lkl_vals]
        mov     [rax+r8*8], rdi
        mov     rsi, r13
        lea     rcx, [r9+1]
        rep movsb
        inc     r8
        mov     [rip+lkl_count], r8
.Lkl_a9:
        pop     r13
        pop     r12
        pop     rbx
        ret

# ---------------------------------------------------------------------
# lkl_ingest(rdi=NUL-terminated config text, modified in place): every line
# LK_LOADER_<X> = "value" (any section, blanks and quotes allowed) goes to lkl_add.
# CLOBBER: everything caller-saved
# ---------------------------------------------------------------------
lkl_ingest:
        push    rbx
        push    r12
        push    r13
        push    r14
        mov     rbx, rdi
.Lkl_i1:
        cmp     byte ptr [rbx], 0
        je      .Lkl_ix
.Lkl_i2:                                    # leading blanks
        mov     al, [rbx]
        cmp     al, ' '
        je      .Lkl_i3
        cmp     al, 9
        jne     .Lkl_i4
.Lkl_i3:
        inc     rbx
        jmp     .Lkl_i2
.Lkl_i4:
        mov     r12, rbx                    # find the end of the line
.Lkl_i5:
        mov     al, [r12]
        test    al, al
        jz      .Lkl_i6
        cmp     al, 10
        je      .Lkl_i6
        inc     r12
        jmp     .Lkl_i5
.Lkl_i6:
        mov     r13, r12                    # r13 = end of the line
        mov     r14, r12                    # r14 = start of the next line
        cmp     byte ptr [r12], 0
        je      .Lkl_i7
        inc     r14
.Lkl_i7:
        mov     byte ptr [r13], 0
.Lkl_i8:                                    # trailing blanks / CR
        cmp     r13, rbx
        jbe     .Lkl_i10
        mov     al, [r13-1]
        cmp     al, ' '
        je      .Lkl_i9
        cmp     al, 9
        je      .Lkl_i9
        cmp     al, 13
        jne     .Lkl_i10
.Lkl_i9:
        dec     r13
        mov     byte ptr [r13], 0
        jmp     .Lkl_i8
.Lkl_i10:
        mov     rdi, rbx
        lea     rsi, [rip+s_lkl_prefix]
        call    starts_with
        test    eax, eax
        jz      .Lkl_inx
        mov     rsi, rbx                    # find '='
.Lkl_i11:
        mov     al, [rsi]
        test    al, al
        jz      .Lkl_inx
        cmp     al, '='
        je      .Lkl_i12
        inc     rsi
        jmp     .Lkl_i11
.Lkl_i12:
        mov     rdi, rsi
        mov     byte ptr [rsi], 0
        inc     rsi                         # rsi = value start
.Lkl_i13:                                   # blanks before '='
        cmp     rdi, rbx
        jbe     .Lkl_i15
        mov     al, [rdi-1]
        cmp     al, ' '
        je      .Lkl_i14
        cmp     al, 9
        jne     .Lkl_i15
.Lkl_i14:
        dec     rdi
        mov     byte ptr [rdi], 0
        jmp     .Lkl_i13
.Lkl_i15:
        mov     al, [rsi]                   # blanks after '='
        cmp     al, ' '
        je      .Lkl_i16
        cmp     al, 9
        jne     .Lkl_i17
.Lkl_i16:
        inc     rsi
        jmp     .Lkl_i15
.Lkl_i17:
        cmp     byte ptr [rsi], '"'         # "value"
        jne     .Lkl_i18
        inc     rsi
        cmp     r13, rsi
        jbe     .Lkl_i18
        cmp     byte ptr [r13-1], '"'
        jne     .Lkl_i18
        mov     byte ptr [r13-1], 0
.Lkl_i18:
        mov     rdi, rbx                    # key = rbx, value = rsi
        call    lkl_add
.Lkl_inx:
        mov     rbx, r14
        jmp     .Lkl_i1
.Lkl_ix:
        pop     r14
        pop     r13
        pop     r12
        pop     rbx
        ret

# ---------------------------------------------------------------------
# lkl_load_extra(): read LK_LOADER_* keys from every ~/.config/logklerk/*.conf
# except lk.conf (already parsed). Called at most once per config load, and only
# when a key was not found in lk.conf. It borrows dirbuf / filebuf (nobody keeps
# data in them between commands); the results are copied into lkl_store.
# CLOBBER: everything caller-saved
# ---------------------------------------------------------------------
lkl_load_extra:
        push    rbx
        push    r12
        push    r13
        push    r14
        push    r15
        mov     qword ptr [rip+lkl_xloaded], 1
        lea     rdi, [rip+confpath]
        call    strlen
        mov     r13, rax                    # r13 = length of the folder part (up to the last '/')
        lea     rcx, [rip+confpath]
.Lkl_x1:
        test    r13, r13
        jz      .Lkl_xr
        cmp     byte ptr [rcx+r13-1], '/'
        je      .Lkl_x2
        dec     r13
        jmp     .Lkl_x1
.Lkl_x2:
        lea     rdi, [rip+pbuf2]
        lea     rsi, [rip+confpath]
        mov     rcx, r13
        rep movsb
        mov     byte ptr [rdi], 0
        mov     eax, SYS_open
        lea     rdi, [rip+pbuf2]
        mov     esi, O_RDONLY|O_DIRECTORY|O_CLOEXEC
        xor     edx, edx
        syscall
        test    rax, rax
        js      .Lkl_xr
        mov     rbx, rax
        mov     eax, SYS_getdents64
        mov     rdi, rbx
        lea     rsi, [rip+dirbuf]
        mov     edx, 32768
        syscall
        mov     r12, rax
        mov     eax, SYS_close
        mov     rdi, rbx
        syscall
        test    r12, r12
        jle     .Lkl_xr
        lea     r14, [rip+dirbuf]
        lea     r15, [r14+r12]
.Lkl_x3:
        cmp     r14, r15
        jae     .Lkl_xr
        movzx   ecx, word ptr [r14+16]
        test    ecx, ecx
        jz      .Lkl_xr
        lea     rbx, [r14+19]               # file name
        movzx   edx, byte ptr [r14+18]      # d_type
        add     r14, rcx
        cmp     dl, 8
        je      .Lkl_x4
        test    dl, dl
        jnz     .Lkl_x3
.Lkl_x4:
        mov     rdi, rbx
        call    strlen
        mov     r12, rax
        cmp     r12, 6                      # longer than ".conf", and short enough for pbuf2
        jbe     .Lkl_x3
        cmp     r12, 120
        ja      .Lkl_x3
        lea     rdi, [rbx+r12-5]
        lea     rsi, [rip+s_lkl_conf]
        call    streq
        test    eax, eax
        jz      .Lkl_x3
        mov     rdi, rbx
        lea     rsi, [rip+s_lkl_lkconf]
        call    streq
        test    eax, eax
        jnz     .Lkl_x3                     # lk.conf: its [lkloader] section is parsed already
        lea     rdi, [rip+pbuf2]
        lea     rsi, [rip+confpath]
        mov     rcx, r13
        rep movsb
        mov     rsi, rbx
        lea     rdx, [rip+pbuf2+PATHMAX-1]
        call    bcopy_z
        test    rax, rax
        jz      .Lkl_x3
        mov     byte ptr [rax], 0
        lea     rdi, [rip+filebuf]
        lea     rsi, [rip+pbuf2]
        call    read_conf_raw
        test    rax, rax
        jle     .Lkl_x3
        lea     rdi, [rip+filebuf]
        call    lkl_ingest
        jmp     .Lkl_x3
.Lkl_xr:
        pop     r15
        pop     r14
        pop     r13
        pop     r12
        pop     rbx
        ret

# lkl_pad(rdi=cstr, esi=width): print the string, then spaces up to `width` (at least one)
lkl_pad:
        push    rbx
        push    r12
        mov     r12d, esi
        mov     rbx, rdi
        call    out_cstr
        mov     rdi, rbx
        call    strlen
        sub     r12d, eax
        jg      .Lkl_p1
        mov     r12d, 1
.Lkl_p1:
        mov     edi, ' '
        call    out_ch
        dec     r12d
        jnz     .Lkl_p1
        pop     r12
        pop     rbx
        ret

# lkl_out_u(eax = 0..99): decimal number into the stdout buffer
lkl_out_u:
        push    rbx
        mov     ebx, eax
        cmp     ebx, 10
        jb      .Lkl_u1
        mov     eax, ebx
        xor     edx, edx
        mov     ecx, 10
        div     ecx
        mov     ebx, edx                    # units
        lea     edi, [rax+'0']
        call    out_ch
.Lkl_u1:
        lea     edi, [rbx+'0']
        call    out_ch
        pop     rbx
        ret

# ---------------------------------------------------------------------
# lkl_print_list(): the one-view table (stdout buffer, the caller flushes):
#   [!] lkloader: 3 module(s) compiled in (...)
#       lkc       0.0.6   true
#       lkloader  0.0.6   true (core)
#       lks       0.0.6   false
# ---------------------------------------------------------------------
lkl_print_list:
        push    rbx
        push    r12
        push    r13
        xor     r12d, r12d
        lea     rbx, [rip+lk_mod_table]
.Lkl_t1:
        cmp     qword ptr [rbx], 0
        je      .Lkl_t2
        inc     r12d
        add     rbx, 8
        jmp     .Lkl_t1
.Lkl_t2:
        lea     rdi, [rip+s_lkl_h1]
        call    out_cstr
        mov     eax, r12d
        call    lkl_out_u
        lea     rdi, [rip+s_lkl_h2]
        call    out_cstr
        lea     rbx, [rip+lk_mod_table]
.Lkl_t3:
        mov     r13, [rbx]
        test    r13, r13
        jz      .Lkl_t9
        lea     rdi, [rip+s_lkl_ind]
        call    out_cstr
        mov     rdi, [r13]
        mov     esi, 10
        call    lkl_pad
        mov     rdi, [r13+8]
        mov     esi, 8
        call    lkl_pad
        cmp     qword ptr [r13+24], LK_MOD_ABI
        jne     .Lkl_t6
        mov     rdi, r13
        call    lkl_effective
        lea     rdi, [rip+s_on_true]
        test    eax, eax
        jnz     .Lkl_t4
        lea     rdi, [rip+s_off_false]
.Lkl_t4:
        call    out_cstr
        test    qword ptr [r13+32], LK_MODF_CORE
        jz      .Lkl_t7
        lea     rdi, [rip+s_lkl_core]
        call    out_cstr
        jmp     .Lkl_t7
.Lkl_t6:
        lea     rdi, [rip+s_lkl_abi]
        call    out_cstr
.Lkl_t7:
        mov     edi, 10
        call    out_ch
        add     rbx, 8
        jmp     .Lkl_t3
.Lkl_t9:
        pop     r13
        pop     r12
        pop     rbx
        ret

# lkl_print_enabled(): "modules: lkc lkloader lks\n" = the modules that are on (--version)
lkl_print_enabled:
        push    rbx
        push    r12
        lea     rdi, [rip+s_lkl_mods]
        call    out_cstr
        lea     rbx, [rip+lk_mod_table]
.Lkl_n1:
        mov     r12, [rbx]
        test    r12, r12
        jz      .Lkl_n3
        mov     rdi, r12
        call    lkl_effective
        test    eax, eax
        jz      .Lkl_n2
        mov     edi, ' '
        call    out_ch
        mov     rdi, [r12]
        call    out_cstr
.Lkl_n2:
        add     rbx, 8
        jmp     .Lkl_n1
.Lkl_n3:
        mov     edi, 10
        call    out_ch
        pop     r12
        pop     rbx
        ret

# lkl_word(rdi=text) -> rax = start of the next word (or the final NUL).
# The word at rdi is NUL-terminated in place.  CLOBBER: rax, rdi
lkl_word:
.Lkl_w1:
        mov     al, [rdi]
        test    al, al
        jz      .Lkl_w3
        cmp     al, ' '
        je      .Lkl_w2
        cmp     al, 9
        je      .Lkl_w2
        inc     rdi
        jmp     .Lkl_w1
.Lkl_w2:
        mov     byte ptr [rdi], 0
        inc     rdi
.Lkl_w3:
        call    skip_ws
        mov     rax, rdi
        ret

# ---------------------------------------------------------------------
# cmd_lkloader(rdi=argument cstr, writable)   entry of this module
# ---------------------------------------------------------------------
cmd_lkloader:
        push    rbx
        push    r12
        push    r13
        push    r14
        push    r15
        call    skip_ws
        cmp     byte ptr [rdi], 0
        je      .Lkl_c_info
        mov     r12, rdi                    # token 1
        call    lkl_word
        mov     rbx, rax
        mov     r13, rbx                    # token 2 (may be empty)
        cmp     byte ptr [rbx], 0
        je      .Lkl_c_one
        mov     rdi, rbx
        call    lkl_word
        cmp     byte ptr [rax], 0
        jne     .Lkl_c_bad                  # more than two words
        jmp     .Lkl_c_two
.Lkl_c_one:
        mov     rdi, r12
        lea     rsi, [rip+s_lkl_list]
        call    streq
        test    eax, eax
        jnz     .Lkl_c_info
        mov     rdi, r12
        lea     rsi, [rip+s_lkl_help]
        call    streq
        test    eax, eax
        jnz     .Lkl_c_info
        mov     rdi, r12
        lea     rsi, [rip+s_lkl_refresh]
        call    streq
        test    eax, eax
        jz      .Lkl_c_bad
        call    init_config                 # refresh: the table is fixed at build time,
        lea     rdi, [rip+s_lkl_refd]       # so this reloads lk.conf (+ other *.conf)
        call    out_cstr                    # and shows the result
.Lkl_c_info:
        call    lkl_print_list
        call    out_flush
        jmp     .Lkl_c_ret
.Lkl_c_two:
        mov     rdi, r12
        call    lkl_find
        test    rax, rax
        jz      .Lkl_c_unk
        mov     r14, rax                    # module header
        mov     rdi, r13
        lea     rsi, [rip+s_lkl_check]
        call    streq
        test    eax, eax
        jnz     .Lkl_c_chk
        mov     r15d, 1                     # wanted value
        mov     rdi, r13
        lea     rsi, [rip+s_on_true]
        call    streq
        test    eax, eax
        jnz     .Lkl_c_set
        xor     r15d, r15d
        mov     rdi, r13
        lea     rsi, [rip+s_off_false]
        call    streq
        test    eax, eax
        jz      .Lkl_c_bad
.Lkl_c_set:
        test    r15d, r15d
        jnz     .Lkl_c_s1
        test    qword ptr [r14+32], LK_MODF_CORE
        jz      .Lkl_c_s1
        lea     rdi, [rip+m_lkl_corerr]     # never disable lkloader itself
        call    lkl_err
        mov     qword ptr [rip+exit_code], 2
        jmp     .Lkl_c_ret
.Lkl_c_s1:
        mov     rdi, r12
        call    lkl_lookup
        test    rax, rax
        jz      .Lkl_c_wr                   # no key anywhere: write it
        mov     rdi, rax
        call    parse_bool
        test    eax, eax
        jns     .Lkl_c_s2
        mov     eax, 1                      # unknown word = enabled
.Lkl_c_s2:
        cmp     eax, r15d
        jne     .Lkl_c_wr
        lea     rdi, [rip+s_lkl_same]       # already in that state: do nothing
        call    out_cstr
        lea     rdi, [rip+s_on_true]
        test    r15d, r15d
        jnz     .Lkl_c_s3
        lea     rdi, [rip+s_off_false]
.Lkl_c_s3:
        call    out_cstr
        mov     edi, 10
        call    out_ch
        call    out_flush
        jmp     .Lkl_c_ret
.Lkl_c_wr:                                  # entrybuf = LK_LOADER_<NAME>="value"\n
        mov     rdi, r12
        call    lkl_mkkey
        lea     rdi, [rip+entrybuf]
        lea     rsi, [rip+lkl_keybuf]
        lea     rdx, [rip+entrybuf+ENTRYMAX-16]
        call    bcopy_z
        mov     rdi, rax
        mov     word ptr [rdi], 0x223d      # ="
        add     rdi, 2
        lea     rsi, [rip+s_on_true]
        test    r15d, r15d
        jnz     .Lkl_c_w1
        lea     rsi, [rip+s_off_false]
.Lkl_c_w1:
        lea     rdx, [rip+entrybuf+ENTRYMAX-8]
        call    bcopy_z
        mov     rdi, rax
        mov     byte ptr [rdi], '"'
        mov     byte ptr [rdi+1], 10
        add     rdi, 2
        lea     rax, [rip+entrybuf]
        sub     rdi, rax
        mov     [rip+ks_elen], rdi
        lea     rdi, [rip+s_sec_lkl]        # same temp file + atomic rename as lkset
        lea     rsi, [rip+lkl_keybuf]
        call    conf_put
        cmp     eax, 1
        je      .Lkl_c_big
        test    eax, eax
        jnz     .Lkl_c_werr
        call    init_config                 # reload: the new value is live at once
        lea     rdi, [rip+s_lkl_pre]
        call    out_cstr
        mov     rdi, r12
        call    out_cstr
        lea     rdi, [rip+s_lkl_eq]
        call    out_cstr
        lea     rdi, [rip+s_on_true]
        test    r15d, r15d
        jnz     .Lkl_c_w2
        lea     rdi, [rip+s_off_false]
.Lkl_c_w2:
        call    out_cstr
        mov     edi, 10
        call    out_ch
        call    out_flush
        jmp     .Lkl_c_ret
.Lkl_c_chk:
        mov     rdi, r14
        call    lkl_effective
        lea     rdi, [rip+s_on_true]
        test    eax, eax
        jnz     .Lkl_c_k1
        lea     rdi, [rip+s_off_false]
.Lkl_c_k1:
        call    out_cstr
        mov     edi, 10
        call    out_ch
        call    out_flush
        jmp     .Lkl_c_ret
.Lkl_c_unk:                                 # unknown module: error + exit code 2
        lea     rdi, [rip+m_lkl_unk1]
        call    lkl_err
        mov     rdi, r12
        call    lkl_err
        lea     rdi, [rip+m_lkl_unk2]
        call    lkl_err
        lea     rbx, [rip+lk_mod_table]
.Lkl_c_u1:
        mov     rax, [rbx]
        test    rax, rax
        jz      .Lkl_c_u2
        lea     rdi, [rip+s_lkl_ind+3]      # a single space
        call    lkl_err
        mov     rax, [rbx]
        mov     rdi, [rax]
        call    lkl_err
        add     rbx, 8
        jmp     .Lkl_c_u1
.Lkl_c_u2:
        lea     rdi, [rip+m_lkl_unk3]
        call    lkl_err
        jmp     .Lkl_c_e2
.Lkl_c_big:
        lea     rdi, [rip+m_lkl_big]
        jmp     .Lkl_c_e1
.Lkl_c_werr:
        lea     rdi, [rip+m_lkl_wr]
        jmp     .Lkl_c_e1
.Lkl_c_bad:
        lea     rdi, [rip+m_lkl_usage]
.Lkl_c_e1:
        call    lkl_err
.Lkl_c_e2:
        mov     qword ptr [rip+exit_code], 2
.Lkl_c_ret:
        pop     r15
        pop     r14
        pop     r13
        pop     r12
        pop     rbx
        ret
