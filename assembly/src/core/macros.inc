        .globl _start

.macro ERR msg, len
        mov     edi, 2
        lea     rsi, [rip+\msg]
        mov     edx, \len
        call    write_all
.endm

.macro DIE msg, len, code
        ERR     \msg, \len
        mov     edi, \code
        mov     eax, SYS_exit
        syscall
.endm

