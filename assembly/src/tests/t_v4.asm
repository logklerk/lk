        .intel_syntax noprefix
        .include "config/consts.inc"
        .globl _start
        .section .bss
        .balign 16
fd:         .skip 8
sess_mode:  .skip 8
logk_hdr:   .skip 64
tbuf:       .skip 4194304
obuf:       .skip 4194304
        .section .data
opos:       .quad 0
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
# put_hex(rsi=ptr, rcx=len) -> appends hex to obuf
put_hex:
        lea rdi,[rip+obuf]; add rdi,[rip+opos]
        lea r8,[rip+v4_hexd]
1:      test rcx,rcx; jz 2f
        movzx eax, byte ptr [rsi]; inc rsi; dec rcx
        mov edx,eax; shr edx,4; mov dl,[r8+rdx]; mov [rdi],dl
        and eax,15; mov al,[r8+rax]; mov [rdi+1],al
        add rdi,2; jmp 1b
2:      lea rax,[rip+obuf]; sub rdi,rax; mov [rip+opos],rdi
        ret
put_ch:
        lea rdi,[rip+obuf]; add rdi,[rip+opos]; mov [rdi],al; inc qword ptr [rip+opos]; ret
cb:
        push rbx
        mov rbx, rdi
        lea rsi,[rbx]; mov ecx,8; call put_hex_be
        mov al,' '; call put_ch
        mov rsi,[rbx+8]; mov rcx,[rbx+16]; call put_hex
        mov al,' '; call put_ch
        mov rsi,[rbx+24]; mov rcx,[rbx+32]; call put_hex
        mov al,' '; call put_ch
        mov rsi,[rbx+40]; mov rcx,[rbx+48]; call put_hex
        mov al,10; call put_ch
        xor eax,eax
        pop rbx
        ret
put_hex_be:                      # 8 bytes at rsi printed most significant first
        mov rax,[rsi]; bswap rax
        sub rsp,8; mov [rsp],rax; mov rsi,rsp; mov ecx,8; call put_hex; add rsp,8
        ret
_start:
        xor r12d,r12d
1:      mov eax,0; xor edi,edi; lea rsi,[rip+tbuf]; add rsi,r12; mov edx,4000000; sub rdx,r12; syscall
        test rax,rax; jle 2f
        add r12,rax; jmp 1b
2:      cmp r12,1; jb 9f
        lea rbx,[rip+tbuf]
        movzx eax, byte ptr [rbx]
        lea rsi,[rbx+1]; lea rcx,[r12-1]
        cmp al,'E'; je enc
        cmp al,'H'; je hsh
        cmp al,'D'; je dec
        jmp 9f
enc:    lea rdi,[rip+obuf]; call v4_enc_text
        lea rcx,[rip+obuf]; sub rax,rcx; mov [rip+opos],rax; jmp out
hsh:    call v4_h64
        lea rdi,[rip+obuf]; mov [rdi],rax; mov qword ptr [rip+opos],8; jmp out
dec:    mov rdi,rsi; mov rsi,rcx; lea rdx,[rip+cb]
        call v4_walk
        mov r13d,eax
        mov al,'#'; call put_ch
        mov eax,r13d; and eax,0xff; mov [rip+tbuf],al; lea rsi,[rip+tbuf]; mov ecx,1; call put_hex
        mov eax,[rip+v4_flags]; mov [rip+tbuf],al; lea rsi,[rip+tbuf]; mov ecx,1; call put_hex
        mov al,10; call put_ch
out:    mov edi,1; lea rsi,[rip+obuf]; mov rdx,[rip+opos]; call write_all
9:      mov eax,60; xor edi,edi; syscall
