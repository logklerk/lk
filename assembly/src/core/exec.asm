# ---------------------------------------------------------------------
# Process Execution, Probe, cd
# ---------------------------------------------------------------------
spawn_wait:
        call    out_flush
        mov     eax, SYS_fork
        syscall
        test    rax, rax
        js      .Lsw2_err
        jz      .Lsw2_child
        mov     rdi, rax
.Lsw2_w:
        mov     eax, SYS_wait4
        lea     rsi, [rip+wstatus]
        xor     edx, edx
        xor     r10d, r10d
        syscall
        cmp     rax, EINTR_NEG
        je      .Lsw2_w
        test    rax, rax
        js      .Lsw2_err
        mov     eax, [rip+wstatus]
        mov     ecx, eax
        and     ecx, 0x7f
        jz      .Lsw2_exit
        add     ecx, 128
        mov     [rip+last_status], rcx
        ret
.Lsw2_exit:
        shr     eax, 8
        and     eax, 0xff
        mov     [rip+last_status], rax
        ret
.Lsw2_child:
        lea     rdi, [rip+s_bin_sh]
        lea     rsi, [rip+exec_argv]
        mov     rdx, [rip+envp_ptr]
        mov     eax, SYS_execve
        syscall
        mov     edi, 127
        mov     eax, SYS_exit
        syscall
.Lsw2_err:
        ERR     m_fork, m_fork_len
        mov     qword ptr [rip+last_status], 1
        ret

run_shell_line:
        lea     rax, [rip+exec_argv]
        lea     rcx, [rip+s_sh_name]
        mov     [rax], rcx
        lea     rcx, [rip+s_dash_c]
        mov     [rax+8], rcx
        mov     [rax+16], rdi
        mov     qword ptr [rax+24], 0
        jmp     spawn_wait

run_cli:
        mov     rcx, [rip+argc]
        cmp     rcx, 65
        ja      .Lrc2_many
        lea     rdx, [rip+exec_argv]
        lea     rax, [rip+s_sh_name]
        mov     [rdx], rax
        lea     rax, [rip+s_dash_c]
        mov     [rdx+8], rax
        lea     rax, [rip+s_exec_arg]
        mov     [rdx+16], rax
        lea     rax, [rip+s_lk]
        mov     [rdx+24], rax
        mov     r8, [rip+argv_ptr]
        mov     r9d, 1
.Lrc2_l:
        cmp     r9, rcx
        jae     .Lrc2_end
        mov     rax, [r8+r9*8]
        mov     [rdx+r9*8+24], rax
        inc     r9
        jmp     .Lrc2_l
.Lrc2_end:
        mov     qword ptr [rdx+r9*8+24], 0
        jmp     spawn_wait
.Lrc2_many:
        ERR     m_toomany, m_toomany_len
        mov     qword ptr [rip+last_status], 2
        ret

probe_start:
        push    rbx
        push    r12
        mov     r12, rdi
        call    out_flush
        mov     eax, SYS_pipe2
        lea     rdi, [rip+pipefds]
        mov     esi, O_CLOEXEC
        syscall
        test    rax, rax
        js      .Lpb_fail
        lea     rdx, [rip+exec_argv]
        lea     rax, [rip+s_bash]
        mov     [rdx], rax
        mov     ecx, 1
        cmp     qword ptr [rip+probe_mode], 0
        je      .Lpb_bashi
        lea     rax, [rip+s_sh_name]
        mov     [rdx], rax
        jmp     .Lpb_noi
.Lpb_bashi:
        cmp     qword ptr [rip+is_tty], 0
        je      .Lpb_noi
        lea     rax, [rip+s_dash_i]
        mov     [rdx+rcx*8], rax
        inc     ecx
.Lpb_noi:
        lea     rax, [rip+s_dash_c]
        mov     [rdx+rcx*8], rax
        inc     ecx
        lea     rax, [rip+s_probe_script]
        mov     [rdx+rcx*8], rax
        inc     ecx
        lea     rax, [rip+s_lk]
        mov     [rdx+rcx*8], rax
        inc     ecx
        mov     [rdx+rcx*8], r12
        inc     ecx
        mov     qword ptr [rdx+rcx*8], 0
        mov     eax, SYS_fork
        syscall
        test    rax, rax
        js      .Lpb_ferr
        jz      .Lpb_child
        mov     [rip+probe_pid], rax
        mov     eax, SYS_close
        mov     edi, [rip+pipefds+4]
        syscall
        mov     qword ptr [rip+probe_res], 0
.Lpb_rd:
        xor     eax, eax
        mov     edi, [rip+pipefds]
        lea     rsi, [rip+probe_res]
        mov     edx, 1
        syscall
        cmp     rax, EINTR_NEG
        je      .Lpb_rd
        mov     ebx, 2
        cmp     rax, 1
        jne     .Lpb_closer
        movzx   eax, byte ptr [rip+probe_res]
        cmp     al, '1'
        jne     .Lpb_n1
        mov     ebx, 1
        jmp     .Lpb_closer
.Lpb_n1:
        cmp     al, '0'
        jne     .Lpb_closer
        xor     ebx, ebx
.Lpb_closer:
        mov     eax, SYS_close
        mov     edi, [rip+pipefds]
        syscall
        mov     rax, rbx
        pop     r12
        pop     rbx
        ret
.Lpb_child:
        mov     eax, SYS_dup2
        mov     edi, [rip+pipefds+4]
        mov     esi, 3
        syscall
        cmp     qword ptr [rip+probe_mode], 0
        jne     .Lpb_chsh
        lea     rdi, [rip+s_bash]
        jmp     .Lpb_chx
.Lpb_chsh:
        lea     rdi, [rip+s_bin_sh]
        lea     rsi, [rip+exec_argv]
        mov     rdx, [rip+envp_ptr]
        mov     eax, SYS_execve
        syscall
        lea     rdi, [rip+s_sh_name]
.Lpb_chx:
        call    exec_path
.Lpb_chdie:
        mov     edi, 127
        mov     eax, SYS_exit
        syscall
.Lpb_ferr:
        mov     eax, SYS_close
        mov     edi, [rip+pipefds]
        syscall
        mov     eax, SYS_close
        mov     edi, [rip+pipefds+4]
        syscall
.Lpb_fail:
        mov     qword ptr [rip+probe_pid], 0
        mov     eax, 2
        pop     r12
        pop     rbx
        ret

exec_path:
        push    rbx
        push    r13
        mov     r13, rdi
        lea     rdi, [rip+s_path_eq]
        mov     rsi, [rip+envp_ptr]
        call    getenv
        test    rax, rax
        jnz     .Lep_have
        lea     rax, [rip+s_defpath]
.Lep_have:
        mov     rbx, rax
.Lep_dir:
        lea     rdi, [rip+pbuf2]
        lea     rdx, [rip+pbuf2+PATHMAX-64]
.Lep_cp:
        mov     al, [rbx]
        test    al, al
        jz      .Lep_ex
        cmp     al, ':'
        je      .Lep_ex
        inc     rbx
        cmp     rdi, rdx
        jae     .Lep_cp
        mov     [rdi], al
        inc     rdi
        jmp     .Lep_cp
.Lep_ex:
        lea     rax, [rip+pbuf2]
        cmp     rdi, rax
        je      .Lep_nx
        mov     byte ptr [rdi], '/'
        inc     rdi
        mov     rsi, r13
        lea     rdx, [rip+pbuf2+PATHMAX-1]
        call    bcopy_z
        test    rax, rax
        jz      .Lep_nx
        mov     byte ptr [rax], 0
        lea     rdi, [rip+pbuf2]
        lea     rsi, [rip+exec_argv]
        mov     rdx, [rip+envp_ptr]
        mov     eax, SYS_execve
        syscall
.Lep_nx:
        cmp     byte ptr [rbx], 0
        je      .Lep_ret
        inc     rbx
        jmp     .Lep_dir
.Lep_ret:
        pop     r13
        pop     rbx
        ret

probe_run:
        push    rbx
        mov     rbx, rdi
        mov     qword ptr [rip+probe_mode], 0
        call    probe_start
        cmp     eax, 2
        jne     .Lprr_ret
        call    probe_finish
        mov     rdi, rbx
        mov     qword ptr [rip+probe_mode], 1
        call    probe_start
.Lprr_ret:
        pop     rbx
        ret

probe_finish:
        mov     rdi, [rip+probe_pid]
        test    rdi, rdi
        jz      .Lpf_ret
        mov     qword ptr [rip+probe_pid], 0
        jmp     .Lsw2_w
.Lpf_ret:
        ret

do_cd:
        push    rbx
        mov     rbx, rdi
        cmp     byte ptr [rbx], 0
        je      .Lcd_home
        cmp     byte ptr [rbx], '~'
        jne     .Lcd_lit
        cmp     byte ptr [rbx+1], 0
        je      .Lcd_home
        cmp     byte ptr [rbx+1], '/'
        jne     .Lcd_lit
        lea     rdi, [rip+pbuf2]
        mov     rsi, [rip+home_ptr]
        lea     rdx, [rip+pbuf2+PATHMAX-1]
        call    bcopy_z
        test    rax, rax
        jz      .Lcd_err
        mov     rdi, rax
        lea     rsi, [rbx+1]
        lea     rdx, [rip+pbuf2+PATHMAX-1]
        call    bcopy_z
        test    rax, rax
        jz      .Lcd_err
        mov     byte ptr [rax], 0
        lea     rdi, [rip+pbuf2]
        jmp     .Lcd_go
.Lcd_home:
        mov     rdi, [rip+home_ptr]
        jmp     .Lcd_go
.Lcd_lit:
        mov     rdi, rbx
.Lcd_go:
        mov     eax, SYS_chdir
        syscall
        test    rax, rax
        jns     .Lcd_ok
.Lcd_err:
        ERR     m_cd, m_cd_len
.Lcd_ok:
        pop     rbx
        ret



