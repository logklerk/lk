        .intel_syntax noprefix
        .include "config/consts.inc"
        .globl _start
        .section .bss
        .balign 16
fd:         .skip 8
sess_mode:  .skip 8
logk_hdr:   .skip 64
tbuf:       .skip 1048576
tagb:       .skip 512
ctxb:       .skip 2048
        .text
write_all:
        push rbx; push r12; push r13
        mov ebx, edi; mov r12, rsi; mov r13, rdx
1:      test r13,r13; jz 2f
        mov eax,1; mov edi,ebx; mov rsi,r12; mov rdx,r13; syscall
        test rax,rax; jle 3f
        add r12,rax; sub r13,rax; jmp 1b
2:      xor eax,eax; jmp 4f
3:      mov rax,-1
4:      pop r13; pop r12; pop rbx; ret
strlen:
        xor eax,eax
1:      cmp byte ptr [rdi+rax],0; je 2f; inc rax; jmp 1b
2:      ret
tz_offset:
        xor eax,eax
        ret
        .include "core/logk4.asm"
        .include "core/logk4w.asm"
        .text
# stdin script: repeat { u32 t, i16 tz, u8 taglen, tag, u16 ctxlen, ctx, u16 actlen, act }; output goes to fd 3
_start:
        xor r12d,r12d
1:      xor eax,eax; xor edi,edi; lea rsi,[rip+tbuf]; add rsi,r12; mov edx,1000000; sub rdx,r12; syscall
        test rax,rax; jle 2f
        add r12,rax; jmp 1b
2:      lea rbx,[rip+tbuf]; lea r13,[rbx+r12]
        mov qword ptr [rip+fd],3
        mov qword ptr [rip+sess_mode],3
        xor r14d,r14d                       # header written flag
3:      lea rax,[rbx+8]; cmp rax,r13; ja 9f
        mov eax,[rbx]; mov [rip+v4_test_t],rax
        movsx rax, word ptr [rbx+4]; mov [rip+v4_test_tz],rax
        movzx ecx, byte ptr [rbx+6]; lea rsi,[rbx+7]
        lea rdi,[rip+tagb]; rep movsb; mov byte ptr [rdi],0
        movzx ecx, word ptr [rsi]; add rsi,2
        lea rdi,[rip+ctxb]; rep movsb; mov byte ptr [rdi],0
        movzx r15d, word ptr [rsi]; add rsi,2
        mov rbx,rsi                         # act ptr
        test r14d,r14d; jnz 4f
        mov edi,3; call v4_write_header
        mov r14d,1
4:      lea rdi,[rip+tagb]; lea rsi,[rip+ctxb]; mov rdx,rbx; mov rcx,r15
        call v4_emit_row
        test eax,eax; jnz 8f
        add rbx,r15
        jmp 3b
8:      mov edi,3; mov eax,60; syscall
9:      call v4_finish
        mov eax,60; xor edi,edi; syscall
