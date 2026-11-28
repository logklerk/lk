# =====================================================================
#  common.inc  --  constants and macros shared by main.asm and every
#                  file in src/modules/.  Include it AFTER the
#                  ".intel_syntax noprefix" directive:
#
#        .intel_syntax noprefix
#        .include "common.inc"        (assemble with: as -I src ...)
#
#  Only things that must be identical in every module live here.
#  Module-private limits stay in the module that owns them.
# =====================================================================

# ---------- Linux x86-64 syscall numbers ----------
        .equ SYS_read,          0
        .equ SYS_write,         1
        .equ SYS_open,          2
        .equ SYS_close,         3
        .equ SYS_lseek,         8
        .equ SYS_ioctl,         16
        .equ SYS_fork,          57
        .equ SYS_execve,        59
        .equ SYS_exit,          60
        .equ SYS_wait4,         61
        .equ SYS_chdir,         80
        .equ SYS_rename,        82
        .equ SYS_mkdir,         83
        .equ SYS_unlink,        87
        .equ SYS_getdents64,    217
        .equ SYS_clock_gettime, 228

# ---------- open(2) flags ----------
        .equ O_RDONLY,    0x0
        .equ O_WRONLY,    0x1
        .equ O_CREAT,     0x40
        .equ O_EXCL,      0x80
        .equ O_APPEND,    0x400
        .equ O_DIRECTORY, 0x10000
        .equ O_NOFOLLOW,  0x20000
        .equ O_CLOEXEC,   0x80000

# ---------- negative errno values returned by raw syscalls ----------
        .equ EEXIST_NEG,  -17
        .equ EINTR_NEG,   -4

# ---------- limits that cross module boundaries ----------
        .equ PATHMAX,     4096      # size of every path buffer

# ---------- print an error message on stderr ----------
.macro ERR msg, len
        mov     edi, 2
        lea     rsi, [rip+\msg]
        mov     edx, \len
        call    write_all
.endm

# ---------- print an error message and exit(code) ----------
.macro DIE msg, len, code
        ERR     \msg, \len
        mov     edi, \code
        mov     eax, SYS_exit
        syscall
.endm
