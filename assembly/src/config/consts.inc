# Syscalls, flags, buffer sizes, record/header layouts. Rarely edited.
# ---------- Linux x86-64 syscall numbers ----------
        .equ SYS_read,          0
        .equ SYS_write,         1
        .equ SYS_open,          2
        .equ SYS_close,         3
        .equ SYS_fstat,         5
        .equ SYS_lseek,         8
        .equ SYS_mmap,          9
        .equ SYS_munmap,        11
        .equ SYS_ioctl,         16
        .equ SYS_pread64,       17
        .equ SYS_dup2,          33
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
        .equ SYS_pipe2,         293
        .equ SYS_pwrite64,      18
        .equ SYS_flock,         73

# ---------- open() / mmap() flags ----------
        .equ O_RDONLY,      0x0
        .equ O_WRONLY,      0x1
        .equ O_CREAT,       0x40
        .equ O_EXCL,        0x80
        .equ O_APPEND,      0x400
        .equ O_DIRECTORY,   0x10000
        .equ O_NOFOLLOW,    0x20000
        .equ O_CLOEXEC,     0x80000
        .equ PROT_READ,     0x1
        .equ PROT_WRITE,    0x2
        .equ MAP_PRIVATE,   0x2
        .equ MAP_ANONYMOUS, 0x20
        .equ EEXIST_NEG,    -17
        .equ EINTR_NEG,     -4

# ---------- buffer & format constants ----------
        .equ LINEMAX,       2047
        .equ ACTMAX,        2047
        .equ ENTRYMAX,      8192
        .equ PATHMAX,       4096
        .equ PATH_RESERVE,  160
        .equ CONFMAX,       16383
        .equ NEWMAX,        17408
        .equ INBUF_SZ,      4096
        .equ HIST_MAX,      64              # line-editor history slots (power of 2)
        .equ OUTSZ,         65536
        .equ TAILWIN,       65536
        .equ TZMAX,         16384
        .equ TAX_MAX,       256
        .equ DIRSZ,         524288
        .equ MAXFILES,      8192
        .equ LKL_MAX,       32
        .equ LKL_STORE,     1024
        .equ LK_MOD_ABI,    1
        .equ LK_MODF_CORE,  1

# ---------- unified 64-byte cache-line MEM_REC layout ----------
        .equ REC_SIZE,      64
        .equ MR_TS_KEY,     0       # u64: (YYYY<<40)|(MM<<32)|(DD<<24)|(HH<<16)|(mm<<8)|ss
        .equ MR_LINE_NO,    8       # u64: 1-based record/line number
        .equ MR_TAG_PTR,    16      # u64
        .equ MR_TAG_LEN,    24      # u32
        .equ MR_CTX_LEN,    28      # u32
        .equ MR_CTX_PTR,    32      # u64
        .equ MR_ACT_PTR,    40      # u64
        .equ MR_ACT_LEN,    48      # u32
        .equ MR_FLAGS,      52      # u32

# ---------- LOGK v1 (.logk) 64-byte header offsets ----------
        .equ LOGK_HDR_SZ,        64
        .equ LOGK_OFF_VER,       8
        .equ LOGK_OFF_FLAGS,     10
        .equ LOGK_OFF_META_DATE, 12
        .equ LOGK_OFF_IDX_OFF,   16
        .equ LOGK_OFF_IDX_SZ,    24
        .equ LOGK_OFF_REC_CNT,   32
        .equ LOGK_OFF_DATA_OFF,  40
        .equ LOGK_OFF_DICT_OFF,  48
        .equ LOGK_OFF_CODEC,     56
        .equ LOGK_OFF_RESERVED,  60

        .macro LK_MODULE mod, ver, entry, flags=0
        .section .rodata
        .balign 8
lkmod_hdr_\mod:
        .quad lkmod_n_\mod, lkmod_v_\mod, \entry, LK_MOD_ABI, \flags
lkmod_n_\mod:  .asciz "\mod"
lkmod_v_\mod:  .asciz "\ver"
        .text
        .endm


