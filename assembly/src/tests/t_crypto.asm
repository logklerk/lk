# test harness: reads a request on stdin, writes the result on stdout
        .intel_syntax noprefix
        .include "config/consts.inc"
        .text
        .globl _start
        .include "core/crypto.asm"
        .section .bss
        .balign 64
rq:     .skip 1048576
rs:     .skip 1048576
        .text
_start:
        xor     r12d, r12d
.Lrd:
        xor     eax, eax
        xor     edi, edi
        lea     rsi, [rip+rq]
        add     rsi, r12
        mov     edx, 1048576
        sub     rdx, r12
        syscall
        test    rax, rax
        jle     .Lgo
        add     r12, rax
        jmp     .Lrd
.Lgo:
        lea     rbx, [rip+rq]
        movzx   eax, byte ptr [rbx]
        cmp     eax, 1
        je      .Lop_b2
        cmp     eax, 2
        je      .Lop_enc
        cmp     eax, 3
        je      .Lop_dec
        cmp     eax, 4
        je      .Lop_a2
        jmp     .Lexit
# op1: outlen(1) keylen(1) key.. data..  (datalen = rest)
.Lop_b2:
        movzx   esi, byte ptr [rbx+1]
        movzx   r9d, byte ptr [rbx+2]
        lea     r8, [rbx+3]
        lea     rdx, [r8+r9]
        mov     rcx, r12
        sub     rcx, 3
        sub     rcx, r9
        lea     rdi, [rip+rs]
        mov     r13, rsi
        call    blake2b
        mov     rdx, r13
        jmp     .Lwr
# op2/3: key32 nonce12 aadlen(u32) aad data ; enc -> ct||tag ; dec: data=ct||tag -> 1 byte status + pt
.Lop_enc:
        lea     rdi, [rbx+1]
        lea     rsi, [rbx+33]
        mov     r13d, [rbx+45]              # aadlen
        lea     rdx, [rbx+49]
        mov     rcx, r13
        lea     r8, [rdx+r13]
        mov     r9, r12
        sub     r9, 49
        sub     r9, r13
        mov     r14, r9
        mov     r15, r8
        call    aead_seal
        lea     rdi, [r15+r14]
        lea     rsi, [rip+aead_tag]
        mov     ecx, 16
        rep movsb
        mov     rdi, r15
        lea     rdx, [r14+16]
        mov     rsi, rdi
        mov     r13, rdx
        # write buffer r15 .. directly
        mov     edi, 1
        mov     rsi, r15
        mov     rdx, r13
        mov     eax, SYS_write
        syscall
        jmp     .Lexit
.Lop_dec:
        lea     rdi, [rbx+1]
        lea     rsi, [rbx+33]
        mov     r13d, [rbx+45]
        lea     rdx, [rbx+49]
        mov     rcx, r13
        lea     r8, [rdx+r13]
        mov     r9, r12
        sub     r9, 49
        sub     r9, r13
        sub     r9, 16
        mov     r14, r9
        mov     r15, r8
        lea     r10, [r8+r9]
        call    aead_open
        lea     rdi, [rip+rs]
        mov     [rdi], al
        test    eax, eax
        jz      .Ldec1
        mov     rsi, r15
        lea     rdi, [rip+rs+1]
        mov     rcx, r14
        rep movsb
        lea     rdx, [r14+1]
        jmp     .Lwr
.Ldec1:
        mov     edx, 1
        jmp     .Lwr
# op4: m(u32) t(u32) p(u32) pwlen(u32) pw saltlen(u32) salt
.Lop_a2:
        lea     r9, [rbx+1]
        mov     r13d, [rbx+13]
        lea     rsi, [rbx+17]
        mov     rdx, r13
        lea     rax, [rsi+r13]
        mov     r8d, [rax]
        lea     rcx, [rax+4]
        lea     rdi, [rip+rs]
        call    argon2id
        mov     edx, 32
.Lwr:
        mov     edi, 1
        lea     rsi, [rip+rs]
        mov     eax, SYS_write
        syscall
.Lexit:
        mov     eax, SYS_exit
        xor     edi, edi
        syscall
