# =====================================================================
#  LogKlerk lkc module  v0.1.0                       (src/modules/lkc.asm)
#  Zero-copy mmap reader for .logk (LOGK\x01 Mode A stream & Mode B 7z-index),
#  with auto-detection for LKBIN\x03, LKBIN\x02, LKBIN\x01, and CSV.
#
#  Provides: cmd_lkc(rdi = writable argument cstr)
#            Shared decoders & helpers used by lks.asm:
#              ensure_arenas, list_dir, map_file_priv, unmap_file,
#              decode_mapped_file, print_rec_csv, print_rec_tsv,
#              print_rec_md_line, rec_arena_ptr, rec_count, file_count
# =====================================================================
        LK_MODULE lkc, "0.0.9", cmd_lkc
        
        .ifndef LOGK_OFF_DICT_SZ
        .equ LOGK_OFF_DICT_SZ, LOGK_OFF_DICT_OFF + 8
        .endif

        .equ FMT_CSV,           0
        .equ FMT_TSV,           1
        .equ FMT_MD,            2

        .equ MAX_MEM_RECS,      1048576     # 64 MiB / 64B per record
        .equ REC_ARENA_SZ,      67108864    # 64 MiB virtual (lazy anon mmap)
        .equ DEC_ARENA_SZ,      67108864    # 64 MiB virtual (lazy anon mmap)
        .equ MATCH_ARENA_SZ,    8388608     # 8 MiB -> 2,097,152 u32 indices
        .equ MAXTAGS,           4096

        .section .rodata
s_x_logk:       .asciz ".logk"
s_x_csv:        .asciz ".csv"
s_x_md:         .asciz ".md"
s_x_bin:        .asciz ".bin"
s_x_lkcrypt:    .asciz ".lkcrypt"
s_md_zero:      .ascii "00:00:00\n"
        .balign 8
lkc_ext_tab:    .quad s_x_logk, s_x_csv, s_x_md, s_x_bin, s_x_lkcrypt, 0
s_asc:          .asciz "asc"
s_desc:         .asciz "desc"
s_all:          .asciz "all"
s_flag_csv:     .asciz "-csv"
s_flag_tsv:     .asciz "-tsv"
s_flag_md:      .asciz "-md"
s_lbl_file:     .asciz "[!] "
s_noentries:    .asciz "[!] no entries\n"
s_tsv_hdr:      .ascii "timestamp\ttags\tcontext\tactivity\n"
        .equ s_tsv_hdr_len, . - s_tsv_hdr
s_7spaces:      .ascii "       "
s_charset_6bit: .ascii " etaoinshrdlcumwfgypbvkjxqzETAOINSHRDLCUMWFGYPBVKJXQZ012345678"

m_lkc_usage:
        .ascii "[!] lkc [all|YYYY[MM[DD[hh[mm[ss]]]]]|<from>-<to>|<file>] [asc|desc] [-csv|-tsv|-md]   (default: desc, newest first)\n"
        .equ m_lkc_usage_len, . - m_lkc_usage
m_nodir:
        .ascii "[!] lkc: folder log tidak bisa dibaca\n"
        .equ m_nodir_len, . - m_nodir
m_nomem:
        .ascii "[!] lkc: mmap arena gagal\n"
        .equ m_nomem_len, . - m_nomem

        .section .bss
        .balign 8
rec_arena_ptr:  .skip 8
dec_arena_ptr:  .skip 8
match_arena_ptr:.skip 8
rec_count:      .skip 8
dec_cursor:     .skip 8
match_count:    .skip 8
doc_is_csv:     .skip 8
doc_year:       .skip 4
doc_month:      .skip 4
doc_day:        .skip 4
doc_cr_hh:      .skip 4
doc_cr_mm:      .skip 4
doc_cr_ss:      .skip 4
doc_sum_ptr:    .skip 8
doc_sum_len:    .skip 8
tag_count:      .skip 8
lkc_have:       .skip 8
lkc_desc:       .skip 8
lkc_all:        .skip 8
lkc_fmt:        .skip 8
lkc_total:      .skip 8
lkc_lolen:      .skip 8
lkc_hilen:      .skip 8
lkc_lo:         .skip 24
lkc_hi:         .skip 24
lkc_lo_key:     .skip 8
lkc_hi_key:     .skip 8
file_count:     .skip 8
lkc_abs:        .skip 8           # 1: lkc_one_file(rdi) is an absolute/explicit path
lkc_quiet:      .skip 8           # 1: no "[!] path" line (lkconvert)
lkc_dedupe:     .skip 8           # 1: sort by time and drop identical rows (lkconvert to csv/md/tsv)
lkc_path:       .skip 8
lkc_md_day:     .skip 8
lkc_numbuf:     .skip 8
row_tsbuf:      .skip 24
lk_statbuf:     .skip 144

        .balign 64
tag_ptrs:       .skip MAXTAGS * 8
tag_lens:       .skip MAXTAGS * 4
hr_sum_ptrs:    .skip 24 * 8
hr_sum_lens:    .skip 24 * 4

        .text

# ---------------------------------------------------------------------
# ensure_arenas() -> rax = 0 ok / -1 error
# Allocates lazy virtual arenas once via anonymous mmap (0 physical cost until touched).
# ---------------------------------------------------------------------
ensure_arenas:
        cmp     qword ptr [rip+rec_arena_ptr], 0
        jne     .Lea_chk_dec
        mov     eax, SYS_mmap
        xor     edi, edi
        mov     rsi, REC_ARENA_SZ
        mov     edx, PROT_READ|PROT_WRITE
        mov     r10d, MAP_PRIVATE|MAP_ANONYMOUS
        mov     r8, -1
        xor     r9d, r9d
        syscall
        cmp     rax, -4095
        jae     .Lea_err
        mov     [rip+rec_arena_ptr], rax
.Lea_chk_dec:
        cmp     qword ptr [rip+dec_arena_ptr], 0
        jne     .Lea_chk_mat
        mov     eax, SYS_mmap
        xor     edi, edi
        mov     rsi, DEC_ARENA_SZ
        mov     edx, PROT_READ|PROT_WRITE
        mov     r10d, MAP_PRIVATE|MAP_ANONYMOUS
        mov     r8, -1
        xor     r9d, r9d
        syscall
        cmp     rax, -4095
        jae     .Lea_err
        mov     [rip+dec_arena_ptr], rax
.Lea_chk_mat:
        cmp     qword ptr [rip+match_arena_ptr], 0
        jne     .Lea_ok
        mov     eax, SYS_mmap
        xor     edi, edi
        mov     rsi, MATCH_ARENA_SZ
        mov     edx, PROT_READ|PROT_WRITE
        mov     r10d, MAP_PRIVATE|MAP_ANONYMOUS
        mov     r8, -1
        xor     r9d, r9d
        syscall
        cmp     rax, -4095
        jae     .Lea_err
        mov     [rip+match_arena_ptr], rax
.Lea_ok:
        xor     eax, eax
        ret
.Lea_err:
        mov     rax, -1
        ret

# ---------------------------------------------------------------------
# map_file_priv(rdi=path cstr) -> rax = map_ptr (0 on empty/err), rdx = size
# Maps file with PROT_READ|PROT_WRITE, MAP_PRIVATE (COW; disk untouched).
# ---------------------------------------------------------------------
map_file_priv:
        push    rbx
        push    r12
        mov     eax, SYS_open
        mov     esi, O_RDONLY|O_CLOEXEC|O_NOFOLLOW
        xor     edx, edx
        syscall
        test    rax, rax
        js      .Lmfp_err
        mov     rbx, rax
        mov     eax, SYS_fstat
        mov     rdi, rbx
        lea     rsi, [rip+lk_statbuf]
        syscall
        test    rax, rax
        js      .Lmfp_cl_err
        mov     r12, [rip+lk_statbuf+48]    # st_size
        test    r12, r12
        jle     .Lmfp_cl_err
        mov     eax, SYS_mmap
        xor     edi, edi
        mov     rsi, r12
        mov     edx, PROT_READ|PROT_WRITE
        mov     r10d, MAP_PRIVATE
        mov     r8, rbx
        xor     r9d, r9d
        syscall
        cmp     rax, -4095
        jae     .Lmfp_cl_err
        push    rax
        mov     eax, SYS_close
        mov     rdi, rbx
        syscall
        pop     rax
        mov     rdx, r12
        pop     r12
        pop     rbx
        ret
.Lmfp_cl_err:
        mov     eax, SYS_close
        mov     rdi, rbx
        syscall
.Lmfp_err:
        xor     eax, eax
        xor     edx, edx
        pop     r12
        pop     rbx
        ret

# unmap_file(rdi=ptr, rsi=size)
unmap_file:
        test    rdi, rdi
        jz      .Lumf_r
        test    rsi, rsi
        jz      .Lumf_r
        mov     eax, SYS_munmap
        syscall
.Lumf_r:
        ret

# ---------------------------------------------------------------------
# alloc_rec() -> rdi = *MEM_REC (64B) or 0 if full
# ---------------------------------------------------------------------
alloc_rec:
        mov     rax, [rip+rec_count]
        cmp     rax, MAX_MEM_RECS
        jae     .Lar_full
        inc     qword ptr [rip+rec_count]
        shl     rax, 6
        add     rax, [rip+rec_arena_ptr]
        mov     rdi, rax
        ret
.Lar_full:
        xor     edi, edi
        ret

# ---------------------------------------------------------------------
# alloc_dec(rcx=bytes) -> rax = ptr in dec_arena or 0
# ---------------------------------------------------------------------
alloc_dec:
        mov     rax, [rip+dec_cursor]
        lea     rdx, [rax+rcx]
        cmp     rdx, DEC_ARENA_SZ - 16
        jae     .Lad_full
        mov     [rip+dec_cursor], rdx
        add     rax, [rip+dec_arena_ptr]
        ret
.Lad_full:
        xor     eax, eax
        ret

# ---------------------------------------------------------------------
# pack_fields_ts(edi=y, esi=m, edx=d, ecx=hh, r8d=mm, r9d=ss) -> rax = u64 ts_key
# ---------------------------------------------------------------------
pack_fields_ts:
        mov     eax, edi
        shl     rax, 40
        mov     r10d, esi
        and     r10d, 0xFF
        shl     r10, 32
        or      rax, r10
        mov     r10d, edx
        and     r10d, 0xFF
        shl     r10, 24
        or      rax, r10
        mov     r10d, ecx
        and     r10d, 0xFF
        shl     r10, 16
        or      rax, r10
        mov     r10d, r8d
        and     r10d, 0xFF
        shl     r10, 8
        or      rax, r10
        mov     r10d, r9d
        and     r10d, 0xFF
        or      rax, r10
        ret

# sec_to_hms_pack(edi=y, esi=m, edx=d, ecx=sec_of_day) -> rax = u64 ts_key
sec_to_hms_pack:
        push    rbx
        mov     r10d, edi                   # y
        mov     r11d, esi                   # m
        mov     ebx, edx                    # d
        mov     eax, ecx
        xor     edx, edx
        mov     ecx, 3600
        div     ecx
        mov     ecx, eax                    # hh
        mov     eax, edx
        xor     edx, edx
        mov     r8d, 60
        div     r8d
        mov     r8d, eax                    # mm
        mov     r9d, edx                    # ss
        mov     edi, r10d
        mov     esi, r11d
        mov     edx, ebx
        call    pack_fields_ts
        pop     rbx
        ret

# ---------------------------------------------------------------------
# decode_logk_v1(rdi=buf, rsi=len) -> eax = 0 ok / -1 err
# Supports BOTH Mode A (append stream) and Mode B (7z-style indexed pointer).
# ---------------------------------------------------------------------
decode_logk_v1:
        push    rbx
        push    rbp
        push    r12
        push    r13
        push    r14
        push    r15
        cmp     rsi, LOGK_HDR_SZ
        jb      .Ldl1_err
        cmp     dword ptr [rdi+LOGK_OFF_CODEC], 0
        jne     .Ldl1_err

        mov     r12, rdi                    # base
        mov     r13, rsi                    # file_size
        movzx   ebx, word ptr [r12+LOGK_OFF_FLAGS]

        # Extract meta_date if present -> doc_year/month/day
        mov     eax, [r12+LOGK_OFF_META_DATE]
        test    eax, eax
        jz      .Ldl1_mode
        mov     ecx, eax
        and     ecx, 0x1F
        mov     [rip+doc_day], ecx
        mov     ecx, eax
        shr     ecx, 5
        and     ecx, 0x0F
        mov     [rip+doc_month], ecx
        shr     eax, 9
        and     eax, 0x7FFF
        mov     [rip+doc_year], eax

.Ldl1_mode:
        test    ebx, 1                      # bit 0: HAS_INDEX (Mode B)
        jnz     .Ldl1_mode_b

        # --- Mode A: Live Append Stream ---
        mov     rax, [r12+LOGK_OFF_DATA_OFF]
        cmp     rax, LOGK_HDR_SZ
        jb      .Ldl1_err
        cmp     rax, r13
        ja      .Ldl1_err
        lea     r14, [r12+rax]              # cursor
        lea     r15, [r12+r13]              # end
        mov     ebp, 1                      # 1-based record number
.Ldl1a_lp:
        lea     rax, [r14+16]
        cmp     rax, r15
        ja      .Ldl1_ok
        movzx   r8d, word ptr [r14+8]       # tag_len
        movzx   r9d, word ptr [r14+10]      # ctx_len
        mov     r10d, [r14+12]              # act_len
        mov     r11, r8
        add     r11, r9
        add     r11, r10
        lea     rax, [r14+16]
        add     rax, r11
        cmp     rax, r15
        ja      .Ldl1_ok

        push    r8
        push    r9
        push    r10
        push    r11
        call    alloc_rec
        pop     r11
        pop     r10
        pop     r9
        pop     r8
        test    rdi, rdi
        jz      .Ldl1_ok

        mov     rax, [r14]                  # ts_key
        mov     [rdi+MR_TS_KEY], rax
        mov     [rdi+MR_LINE_NO], rbp
        lea     rcx, [r14+16]
        mov     [rdi+MR_TAG_PTR], rcx
        mov     [rdi+MR_TAG_LEN], r8d
        add     rcx, r8
        mov     [rdi+MR_CTX_PTR], rcx
        mov     [rdi+MR_CTX_LEN], r9d
        add     rcx, r9
        mov     [rdi+MR_ACT_PTR], rcx
        mov     [rdi+MR_ACT_LEN], r10d
        mov     dword ptr [rdi+MR_FLAGS], 0

        # If meta_date was 0, seed doc_year/month/day from first record
        cmp     dword ptr [rip+doc_year], 0
        jne     .Ldl1a_adv
        call    seed_doc_ymd_from_ts

.Ldl1a_adv:
        add     r11, 16 + 7
        and     r11, -8
        add     r14, r11
        inc     rbp
        jmp     .Ldl1a_lp

.Ldl1_mode_b:
        # --- Mode B: 7z-Style Pointer Indexed Format ---
        mov     r14, [r12+LOGK_OFF_IDX_OFF]
        mov     r15, [r12+LOGK_OFF_IDX_SZ]
        cmp     r14, LOGK_HDR_SZ
        jb      .Ldl1_err
        lea     rax, [r14+r15]
        cmp     rax, r14
        jb      .Ldl1_err
        cmp     rax, r13
        ja      .Ldl1_err

        test    ebx, 2                      # HAS_HOUR_PTRS (384B jump table)
        jz      .Ldl1b_nohp
        cmp     r15, 384
        jb      .Ldl1_err
        add     r14, 384
        sub     r15, 384
.Ldl1b_nohp:
        mov     rbp, [r12+LOGK_OFF_REC_CNT]
        mov     rax, rbp
        shl     rax, 5                      # rec_count * 32
        cmp     rax, r15
        ja      .Ldl1_err

        # Validate dictionary if HAS_DICT (bit 2)
        xor     r8d, r8d                    # dict_base (0 if none)
        xor     r9d, r9d                    # dict_count
        test    ebx, 4
        jz      .Ldl1b_walk
        mov     rcx, [r12+LOGK_OFF_DICT_OFF]
        mov     rdx, [r12+LOGK_OFF_DICT_SZ]
        cmp     rcx, LOGK_HDR_SZ
        jb      .Ldl1_err
        lea     rax, [rcx+rdx]
        cmp     rax, rcx
        jb      .Ldl1_err
        cmp     rax, r13
        ja      .Ldl1_err
        cmp     rdx, 8
        jb      .Ldl1_err
        lea     r8, [r12+rcx]
        mov     r9d, [r8]                   # dict_count
        mov     rax, r9
        shl     rax, 4
        add     rax, 8
        cmp     rax, rdx
        ja      .Ldl1_err

.Ldl1b_walk:
        add     r14, r12                    # r14 = record table ptr
        xor     ebx, ebx                    # index i = 0..rbp-1
.Ldl1b_lp:
        cmp     rbx, rbp
        jae     .Ldl1_ok
        push    r8
        push    r9
        call    alloc_rec
        pop     r9
        pop     r8
        test    rdi, rdi
        jz      .Ldl1_ok

        mov     rax, [r14]                  # ts_key
        mov     [rdi+MR_TS_KEY], rax
        lea     rcx, [rbx+1]
        mov     [rdi+MR_LINE_NO], rcx

        # Lookup tag_id (+8)
        mov     eax, [r14+8]
        xor     ecx, ecx
        xor     edx, edx
        cmp     eax, r9d
        jae     .Ldl1b_tagset
        shl     rax, 4
        mov     r10, [r8+8+rax]             # str_off
        mov     edx, [r8+8+rax+8]           # str_len
        lea     r11, [r10+rdx]
        cmp     r11, r13
        ja      .Ldl1b_tagbad
        lea     rcx, [r12+r10]
        jmp     .Ldl1b_tagset
.Ldl1b_tagbad:
        xor     edx, edx
.Ldl1b_tagset:
        mov     [rdi+MR_TAG_PTR], rcx
        mov     [rdi+MR_TAG_LEN], edx

        # Lookup ctx_id (+12)
        mov     eax, [r14+12]
        xor     ecx, ecx
        xor     edx, edx
        cmp     eax, r9d
        jae     .Ldl1b_ctxset
        shl     rax, 4
        mov     r10, [r8+8+rax]
        mov     edx, [r8+8+rax+8]
        lea     r11, [r10+rdx]
        cmp     r11, r13
        ja      .Ldl1b_ctxbad
        lea     rcx, [r12+r10]
        jmp     .Ldl1b_ctxset
.Ldl1b_ctxbad:
        xor     edx, edx
.Ldl1b_ctxset:
        mov     [rdi+MR_CTX_PTR], rcx
        mov     [rdi+MR_CTX_LEN], edx

        # Activity (+16 off, +24 len)
        mov     r10, [r14+16]
        mov     edx, [r14+24]
        lea     r11, [r10+rdx]
        cmp     r11, r13
        ja      .Ldl1b_actbad
        lea     rcx, [r12+r10]
        jmp     .Ldl1b_actset
.Ldl1b_actbad:
        xor     ecx, ecx
        xor     edx, edx
.Ldl1b_actset:
        mov     [rdi+MR_ACT_PTR], rcx
        mov     [rdi+MR_ACT_LEN], edx
        mov     dword ptr [rdi+MR_FLAGS], 0

        cmp     dword ptr [rip+doc_year], 0
        jne     .Ldl1b_next
        mov     rax, [rdi+MR_TS_KEY]
        call    seed_doc_ymd_from_ts
.Ldl1b_next:
        add     r14, 32
        inc     rbx
        jmp     .Ldl1b_lp

.Ldl1_ok:
        xor     eax, eax
        jmp     .Ldl1_ret
.Ldl1_err:
        mov     eax, -1
.Ldl1_ret:
        pop     r15
        pop     r14
        pop     r13
        pop     r12
        pop     rbp
        pop     rbx
        ret

# seed_doc_ymd_from_ts(rax=ts_key): sets doc_year, doc_month, doc_day
seed_doc_ymd_from_ts:
        mov     rcx, rax
        shr     rcx, 40
        mov     [rip+doc_year], ecx
        mov     rcx, rax
        shr     rcx, 32
        and     ecx, 0xFF
        mov     [rip+doc_month], ecx
        mov     rcx, rax
        shr     rcx, 24
        and     ecx, 0xFF
        mov     [rip+doc_day], ecx
        ret

# ---------------------------------------------------------------------
# decode_lkbin_v3(rdi=buf, rsi=len) -> eax = 0 ok / -1 err
# ---------------------------------------------------------------------
decode_lkbin_v3:
        push    rbx
        push    r12
        push    r13
        push    r14
        push    r15
        cmp     rsi, 10
        jb      .Ldv3_err
        mov     ebx, [rdi+6]                # rec_count
        lea     r12, [rdi+10]
        lea     r13, [rdi+rsi]
        mov     r14d, 1
.Ldv3_lp:
        test    ebx, ebx
        jz      .Ldv3_ok
        lea     rax, [r12+16]
        cmp     rax, r13
        ja      .Ldv3_ok
        movzx   r8d, word ptr [r12+8]
        movzx   r9d, word ptr [r12+10]
        mov     r10d, [r12+12]
        mov     r11, r8
        add     r11, r9
        add     r11, r10
        lea     r15, [r12+16]
        add     r15, r11
        cmp     r15, r13
        ja      .Ldv3_ok

        push    r8
        push    r9
        push    r10
        call    alloc_rec
        pop     r10
        pop     r9
        pop     r8
        test    rdi, rdi
        jz      .Ldv3_ok

        mov     rax, [r12]
        mov     [rdi+MR_TS_KEY], rax
        mov     [rdi+MR_LINE_NO], r14
        lea     rcx, [r12+16]
        mov     [rdi+MR_TAG_PTR], rcx
        mov     [rdi+MR_TAG_LEN], r8d
        add     rcx, r8
        mov     [rdi+MR_CTX_PTR], rcx
        mov     [rdi+MR_CTX_LEN], r9d
        add     rcx, r9
        mov     [rdi+MR_ACT_PTR], rcx
        mov     [rdi+MR_ACT_LEN], r10d
        mov     dword ptr [rdi+MR_FLAGS], 0

        cmp     dword ptr [rip+doc_year], 0
        jne     .Ldv3_nxt
        call    seed_doc_ymd_from_ts
.Ldv3_nxt:
        mov     r12, r15
        inc     r14
        dec     ebx
        jmp     .Ldv3_lp
.Ldv3_ok:
        xor     eax, eax
        jmp     .Ldv3_ret
.Ldv3_err:
        mov     eax, -1
.Ldv3_ret:
        pop     r15
        pop     r14
        pop     r13
        pop     r12
        pop     rbx
        ret

# ---------------------------------------------------------------------
# decode_lkbin_v1(rdi=buf, rsi=len) -> eax = 0 ok / -1 err
# ---------------------------------------------------------------------
decode_lkbin_v1:
        push    rbx
        push    r12
        push    r13
        push    r14
        lea     r12, [rdi+6]
        lea     r13, [rdi+rsi]
        mov     r14d, 1
.Ldv1_lp:
        lea     rax, [r12+14]
        cmp     rax, r13
        ja      .Ldv1_ok
        movzx   r8d, word ptr [r12+8]
        mov     r9d, [r12+10]
        lea     rbx, [r12+14]
        add     rbx, r8
        add     rbx, r9
        cmp     rbx, r13
        ja      .Ldv1_ok

        push    r8
        push    r9
        call    alloc_rec
        pop     r9
        pop     r8
        test    rdi, rdi
        jz      .Ldv1_ok

        mov     rax, [r12]                  # packed: y(12)|m(4)|d(5)|hh(5)|mm(6)|ss(6)
        push    rdi
        push    r8
        push    r9
        mov     rcx, rax
        shr     rcx, 26
        and     ecx, 0xFFF
        mov     edi, ecx                    # y
        mov     rcx, rax
        shr     rcx, 22
        and     ecx, 0xF
        mov     esi, ecx                    # m
        mov     rcx, rax
        shr     rcx, 17
        and     ecx, 0x1F
        mov     edx, ecx                    # d
        mov     rcx, rax
        shr     rcx, 12
        and     ecx, 0x1F                   # hh
        mov     r8, rax
        shr     r8, 6
        and     r8d, 0x3F                   # mm
        mov     r9d, eax
        and     r9d, 0x3F                   # ss
        call    pack_fields_ts
        pop     r9
        pop     r8
        pop     rdi

        mov     [rdi+MR_TS_KEY], rax
        mov     [rdi+MR_LINE_NO], r14
        lea     rcx, [r12+14]
        mov     [rdi+MR_TAG_PTR], rcx
        mov     [rdi+MR_TAG_LEN], r8d
        mov     qword ptr [rdi+MR_CTX_PTR], 0
        mov     dword ptr [rdi+MR_CTX_LEN], 0
        add     rcx, r8
        mov     [rdi+MR_ACT_PTR], rcx
        mov     [rdi+MR_ACT_LEN], r9d
        mov     dword ptr [rdi+MR_FLAGS], 0

        cmp     dword ptr [rip+doc_year], 0
        jne     .Ldv1_nxt
        call    seed_doc_ymd_from_ts
.Ldv1_nxt:
        mov     r12, rbx
        inc     r14
        jmp     .Ldv1_lp
.Ldv1_ok:
        xor     eax, eax
        pop     r14
        pop     r13
        pop     r12
        pop     rbx
        ret

# ---------------------------------------------------------------------
# LKBIN\x02 Helpers (prefixed lkc_ to avoid collisions with main.asm)
# ---------------------------------------------------------------------
lkc_unscramble_stream:
        xor     r8d, r8d
.Lus_lp:
        cmp     r8, rsi
        jae     .Lus_done
        mov     rax, rdx
        shl     rax, 13
        xor     rdx, rax
        mov     rax, rdx
        shr     rax, 7
        xor     rdx, rax
        mov     rax, rdx
        shl     rax, 17
        xor     rdx, rax

        mov     rcx, r8
        and     ecx, 7
        shl     ecx, 3
        mov     rax, rdx
        shr     rax, cl
        movzx   r9d, al

        mov     rcx, rdx
        shr     rcx, 59
        and     ecx, 7

        movzx   eax, byte ptr [rdi+r8]
        xor     al, r9b
        ror     al, cl
        mov     [rdi+r8], al

        inc     r8
        jmp     .Lus_lp
.Lus_done:
        ret

lkc_read_uvarint:
        xor     eax, eax
        xor     ecx, ecx
.Luv_lp:
        cmp     rsi, rdx
        jae     .Luv_err
        movzx   r8d, byte ptr [rsi]
        inc     rsi
        mov     r9d, r8d
        and     r9, 0x7F
        shl     r9, cl
        or      rax, r9
        test    r8d, 0x80
        jz      .Luv_ok
        add     ecx, 7
        cmp     ecx, 63
        jb      .Luv_lp
.Luv_err:
        stc
        ret
.Luv_ok:
        clc
        ret

lkc_unpack_str_6bit:
        push    rbx
        push    r12
        push    r13
        push    r14
        push    r15

        lea     r14, [rsi+rcx]
        mov     r15, [rip+dec_cursor]
        mov     rdi, [rip+dec_arena_ptr]
        lea     r10, [rdi+DEC_ARENA_SZ-4]
        add     rdi, r15
        mov     rax, rdi
        lea     r13, [rip+s_charset_6bit]

        xor     ebx, ebx
        xor     r12d, r12d

.Lu6_loop:
        cmp     r12d, 6
        jae     .Lu6_have6
        cmp     rsi, r14
        jae     .Lu6_done
        movzx   edx, byte ptr [rsi]
        inc     rsi
        mov     ecx, r12d
        shl     rdx, cl
        or      rbx, rdx
        add     r12d, 8
        jmp     .Lu6_loop

.Lu6_have6:
        mov     edx, ebx
        and     edx, 0x3F
        shr     rbx, 6
        sub     r12d, 6
        cmp     edx, 63
        je      .Lu6_done
        cmp     edx, 62
        je      .Lu6_esc
        cmp     rdi, r10
        jae     .Lu6_ovf
        mov     dl, [r13+rdx]
        mov     [rdi], dl
        inc     rdi
        jmp     .Lu6_loop

.Lu6_esc:
.Lu6_esc_fill:
        cmp     r12d, 8
        jae     .Lu6_esc_have8
        cmp     rsi, r14
        jae     .Lu6_done
        movzx   edx, byte ptr [rsi]
        inc     rsi
        mov     ecx, r12d
        shl     rdx, cl
        or      rbx, rdx
        add     r12d, 8
        jmp     .Lu6_esc_fill

.Lu6_esc_have8:
        cmp     rdi, r10
        jae     .Lu6_ovf
        mov     [rdi], bl
        inc     rdi
        shr     rbx, 8
        sub     r12d, 8
        jmp     .Lu6_loop

.Lu6_done:
        mov     byte ptr [rdi], 0
        mov     rdx, rdi
        sub     rdx, rax
        lea     rcx, [rdx+1]
        add     [rip+dec_cursor], rcx
        clc
        jmp     .Lu6_ret
.Lu6_ovf:
        stc
.Lu6_ret:
        pop     r15
        pop     r14
        pop     r13
        pop     r12
        pop     rbx
        ret

decode_lkbin_v2:
        push    rbx
        push    r12
        push    r13
        push    r14
        push    r15
        cmp     rsi, 20
        jb      .Ldb_err

        mov     rdx, [rdi+6]                # seed
        lea     rbx, [rdi+14]
        mov     r12, rsi
        sub     r12, 14

        mov     rdi, rbx
        mov     rsi, r12
        call    lkc_unscramble_stream

        mov     rsi, rbx
        lea     r13, [rbx+r12]

        # 1. Base date24 + created24
        movzx   eax, byte ptr [rsi]
        movzx   ecx, byte ptr [rsi+1]
        shl     ecx, 8
        or      eax, ecx
        movzx   ecx, byte ptr [rsi+2]
        shl     ecx, 16
        or      eax, ecx

        mov     ecx, eax
        and     ecx, 0x1F
        mov     [rip+doc_day], ecx
        mov     ecx, eax
        shr     ecx, 5
        and     ecx, 0x0F
        mov     [rip+doc_month], ecx
        shr     eax, 9
        and     eax, 0x7FFF
        mov     [rip+doc_year], eax

        movzx   eax, byte ptr [rsi+3]
        movzx   ecx, byte ptr [rsi+4]
        shl     ecx, 8
        or      eax, ecx
        movzx   ecx, byte ptr [rsi+5]
        shl     ecx, 16
        or      eax, ecx
        add     rsi, 6

        xor     edx, edx
        mov     ecx, 3600
        div     ecx
        mov     [rip+doc_cr_hh], eax
        mov     eax, edx
        xor     edx, edx
        mov     ecx, 60
        div     ecx
        mov     [rip+doc_cr_mm], eax
        mov     [rip+doc_cr_ss], edx

        # 2. Day summary
        mov     rdx, r13
        call    lkc_read_uvarint
        jc      .Ldb_err
        mov     rcx, rax
        lea     rax, [rsi+rcx]
        cmp     rax, r13
        ja      .Ldb_err
        push    rax
        call    lkc_unpack_str_6bit
        jc      .Ldb_err_pop1
        mov     [rip+doc_sum_ptr], rax
        mov     [rip+doc_sum_len], rdx
        pop     rsi

        # 3. Tag Dictionary
        mov     rdx, r13
        call    lkc_read_uvarint
        jc      .Ldb_err
        cmp     rax, MAXTAGS
        ja      .Ldb_err
        mov     [rip+tag_count], rax
        xor     r14d, r14d
.Ldb_tag_lp:
        cmp     r14, [rip+tag_count]
        jae     .Ldb_hr_sec
        mov     rdx, r13
        call    lkc_read_uvarint
        jc      .Ldb_err
        mov     rcx, rax
        lea     rax, [rsi+rcx]
        cmp     rax, r13
        ja      .Ldb_err
        push    rax
        call    lkc_unpack_str_6bit
        jc      .Ldb_err_pop1
        lea     rcx, [rip+tag_ptrs]
        mov     [rcx+r14*8], rax
        lea     rcx, [rip+tag_lens]
        mov     [rcx+r14*4], edx
        pop     rsi
        inc     r14
        jmp     .Ldb_tag_lp

.Ldb_hr_sec:
        cmp     rsi, r13
        jae     .Ldb_err
        movzx   r15d, byte ptr [rsi]
        inc     rsi
        xor     r14d, r14d
.Ldb_hr_lp:
        cmp     r14d, r15d
        jae     .Ldb_ent_sec
        cmp     rsi, r13
        jae     .Ldb_err
        movzx   ebx, byte ptr [rsi]
        inc     rsi
        mov     rdx, r13
        call    lkc_read_uvarint
        jc      .Ldb_err
        mov     rcx, rax
        lea     rax, [rsi+rcx]
        cmp     rax, r13
        ja      .Ldb_err
        push    rax
        call    lkc_unpack_str_6bit
        jc      .Ldb_err_pop1
        cmp     ebx, 24
        jae     .Ldb_hr_next
        lea     rcx, [rip+hr_sum_ptrs]
        mov     [rcx+rbx*8], rax
        lea     rcx, [rip+hr_sum_lens]
        mov     [rcx+rbx*4], edx
.Ldb_hr_next:
        pop     rsi
        inc     r14d
        jmp     .Ldb_hr_lp

.Ldb_ent_sec:
        mov     rdx, r13
        call    lkc_read_uvarint
        jc      .Ldb_err
        cmp     rax, MAX_MEM_RECS
        ja      .Ldb_err
        mov     r15, rax                    # entry_count
        xor     r14d, r14d
.Ldb_ent_lp:
        cmp     r14, r15
        jae     .Ldb_ok
        lea     rax, [rsi+3]
        cmp     rax, r13
        ja      .Ldb_err
        movzx   eax, byte ptr [rsi]
        movzx   ecx, byte ptr [rsi+1]
        shl     ecx, 8
        or      eax, ecx
        movzx   ecx, byte ptr [rsi+2]
        shl     ecx, 16
        or      eax, ecx
        add     rsi, 3

        mov     ebx, eax
        and     ebx, 0x1FFFF                # sec_of_day
        shr     eax, 17
        and     eax, 0x7F
        cmp     eax, 127
        jb      .Ldb_tid_ok
        push    rbx
        mov     rdx, r13
        call    lkc_read_uvarint
        pop     rbx
        jc      .Ldb_err
.Ldb_tid_ok:
        push    rax                         # tid
        push    rbx                         # sec_of_day
        mov     rdx, r13
        call    lkc_read_uvarint
        jc      .Ldb_err_pop2
        mov     rcx, rax
        lea     rax, [rsi+rcx]
        cmp     rax, r13
        ja      .Ldb_err_pop2
        push    rax                         # next cursor
        call    lkc_unpack_str_6bit
        jc      .Ldb_err_pop3
        pop     rsi                         # next cursor
        pop     rbx                         # sec_of_day
        pop     r8                          # tid

        push    rax                         # act_ptr
        push    rdx                         # act_len
        push    r8                          # tid
        mov     edi, [rip+doc_year]
        mov     ecx, ebx                    # sec_of_day
        mov     rbx, rsi                    # save 64-bit cursor in rbx
        mov     esi, [rip+doc_month]
        mov     edx, [rip+doc_day]
        call    sec_to_hms_pack
        mov     rsi, rbx                    # restore 64-bit cursor
        push    rax                         # ts_key
        call    alloc_rec
        pop     r10                         # ts_key
        pop     r8                          # tid
        pop     r9                          # act_len
        pop     r11                         # act_ptr
        test    rdi, rdi
        jz      .Ldb_ok

        mov     [rdi+MR_TS_KEY], r10
        lea     rcx, [r14+1]
        mov     [rdi+MR_LINE_NO], rcx

        xor     eax, eax
        xor     edx, edx
        cmp     r8, [rip+tag_count]
        jae     .Ldb_tset
        lea     rcx, [rip+tag_ptrs]
        mov     rax, [rcx+r8*8]
        lea     rcx, [rip+tag_lens]
        mov     edx, [rcx+r8*4]
.Ldb_tset:
        mov     [rdi+MR_TAG_PTR], rax
        mov     [rdi+MR_TAG_LEN], edx
        mov     qword ptr [rdi+MR_CTX_PTR], 0
        mov     dword ptr [rdi+MR_CTX_LEN], 0
        mov     [rdi+MR_ACT_PTR], r11
        mov     [rdi+MR_ACT_LEN], r9d
        mov     dword ptr [rdi+MR_FLAGS], 0

        inc     r14
        jmp     .Ldb_ent_lp

.Ldb_ok:
        xor     eax, eax
        jmp     .Ldb_ret
.Ldb_err_pop3:
        pop     rax
.Ldb_err_pop2:
        pop     rax
.Ldb_err_pop1:
        pop     rax
.Ldb_err:
        mov     eax, -1
.Ldb_ret:
        pop     r15
        pop     r14
        pop     r13
        pop     r12
        pop     rbx
        ret


# ---------------------------------------------------------------------
# decode_logk_v2(rdi=buf, rsi=len) -> eax = 0 ok / -1 err
# LOGKLERK\x02 : per record  seed(8) | body_len(2) | whitened block
# (unscrambled in place on the private COW mapping, strings 6-bit unpacked
#  into the decode arena).
# ---------------------------------------------------------------------
decode_logk_v2:
        push    rbx
        push    rbp
        push    r12
        push    r13
        push    r14
        push    r15
        sub     rsp, 32                     # [0]tag ptr [8]tag len [16]ctx ptr [24]ctx len
        cmp     dword ptr [rdi+LOGK_OFF_CODEC], 2
        jne     .Ldl2_err
        mov     r12, rdi
        mov     r13, rsi
        mov     eax, [r12+LOGK_OFF_META_DATE]
        test    eax, eax
        jz      .Ldl2_start
        mov     ecx, eax
        and     ecx, 0x1F
        mov     [rip+doc_day], ecx
        mov     ecx, eax
        shr     ecx, 5
        and     ecx, 0x0F
        mov     [rip+doc_month], ecx
        shr     eax, 9
        and     eax, 0x7FFF
        mov     [rip+doc_year], eax
.Ldl2_start:
        mov     rax, [r12+LOGK_OFF_DATA_OFF]
        cmp     rax, LOGK_HDR_SZ
        jb      .Ldl2_err
        cmp     rax, r13
        ja      .Ldl2_err
        lea     r14, [r12+rax]
        lea     r15, [r12+r13]
        mov     ebp, 1
.Ldl2_lp:
        lea     rax, [r14+16]
        cmp     rax, r15
        ja      .Ldl2_ok
        movzx   r8d, word ptr [r14+8]
        cmp     r8d, 16
        jb      .Ldl2_ok
        test    r8d, 7
        jnz     .Ldl2_ok
        lea     rbx, [rax+r8]               # next record
        cmp     rbx, r15
        ja      .Ldl2_ok
        lea     rdi, [r14+10]
        lea     rsi, [r8+6]
        mov     rdx, [r14]
        call    lkc_unscramble_stream
        cmp     word ptr [r14+10], 0xA5C3
        jne     .Ldl2_next
        cmp     word ptr [r14+14], 0x965A
        jne     .Ldl2_next
        movzx   eax, word ptr [r14+24]      # pk_tag_len
        movzx   ecx, word ptr [r14+26]      # pk_ctx_len
        mov     edx, [r14+28]               # pk_act_len
        lea     r8, [rax+rcx]
        add     r8, rdx
        add     r8, 22
        movzx   r9d, word ptr [r14+8]
        add     r9d, 6
        cmp     r8, r9
        ja      .Ldl2_next
        lea     rsi, [r14+32]
        mov     ecx, eax
        call    lkc_unpack_str_6bit
        jc      .Ldl2_ok
        mov     [rsp], rax
        mov     [rsp+8], rdx
        movzx   eax, word ptr [r14+24]
        lea     rsi, [r14+32+rax]
        movzx   ecx, word ptr [r14+26]
        call    lkc_unpack_str_6bit
        jc      .Ldl2_ok
        mov     [rsp+16], rax
        mov     [rsp+24], rdx
        movzx   eax, word ptr [r14+24]
        movzx   ecx, word ptr [r14+26]
        add     eax, ecx
        lea     rsi, [r14+32+rax]
        mov     ecx, [r14+28]
        call    lkc_unpack_str_6bit
        jc      .Ldl2_ok
        mov     r10, rax                    # act ptr
        mov     r11, rdx                    # act len
        call    alloc_rec
        test    rdi, rdi
        jz      .Ldl2_ok
        mov     rax, [r14+16]
        mov     [rdi+MR_TS_KEY], rax
        mov     [rdi+MR_LINE_NO], rbp
        mov     rcx, [rsp]
        mov     [rdi+MR_TAG_PTR], rcx
        mov     ecx, [rsp+8]
        mov     [rdi+MR_TAG_LEN], ecx
        mov     rcx, [rsp+16]
        mov     [rdi+MR_CTX_PTR], rcx
        mov     ecx, [rsp+24]
        mov     [rdi+MR_CTX_LEN], ecx
        mov     [rdi+MR_ACT_PTR], r10
        mov     [rdi+MR_ACT_LEN], r11d
        mov     dword ptr [rdi+MR_FLAGS], 0
        inc     ebp
        cmp     dword ptr [rip+doc_year], 0
        jne     .Ldl2_next
        call    seed_doc_ymd_from_ts        # rax = ts_key
.Ldl2_next:
        mov     r14, rbx
        jmp     .Ldl2_lp
.Ldl2_ok:
        xor     eax, eax
        jmp     .Ldl2_ret
.Ldl2_err:
        mov     eax, -1
.Ldl2_ret:
        add     rsp, 32
        pop     r15
        pop     r14
        pop     r13
        pop     r12
        pop     rbp
        pop     rbx
        ret

# ---------------------------------------------------------------------
# decode_md_buf(rdi=buf, rsi=len) -> eax = 0
# Reads the .md session outline (what the writer / `lkc -md` produce):
#   - # [[YYYY-MM-DD]]                     sets the current date
#   ........- HH:MM:SS - [[tag]] >> ctx :: act      (8 leading spaces)
# Zero-copy: tag / ctx / act point straight into the mapping.
# ---------------------------------------------------------------------
lkc_md_find:                                # rsi=from, rdx=end, rdi=needle, ecx=nlen -> rax ptr / 0
        mov     r8, rdx
        sub     r8, rcx                     # last valid start
.Lmf2_l:
        cmp     rsi, r8
        ja      .Lmf2_no
        xor     eax, eax
.Lmf2_c:
        cmp     eax, ecx
        jae     .Lmf2_y
        mov     r9b, [rsi+rax]
        cmp     r9b, [rdi+rax]
        jne     .Lmf2_n
        inc     eax
        jmp     .Lmf2_c
.Lmf2_n:
        inc     rsi
        jmp     .Lmf2_l
.Lmf2_y:
        mov     rax, rsi
        ret
.Lmf2_no:
        xor     eax, eax
        ret

lkc_d2:                                     # rsi -> eax = two ASCII digits
        movzx   eax, byte ptr [rsi]
        sub     eax, '0'
        imul    eax, eax, 10
        movzx   edx, byte ptr [rsi+1]
        sub     edx, '0'
        add     eax, edx
        ret

decode_md_buf:
        push    rbx
        push    rbp
        push    r12
        push    r13
        push    r14
        push    r15
        sub     rsp, 16
        mov     qword ptr [rip+doc_is_csv], 0
        mov     r12, rdi
        lea     r13, [rdi+rsi]
        xor     ebp, ebp                    # record counter
        xor     r14d, r14d                  # date part of ts_key
.Ldm_ln:
        cmp     r12, r13
        jae     .Ldm_ok
        mov     rbx, r12                    # line start
        mov     r15, r12
.Ldm_e:
        cmp     r15, r13
        jae     .Ldm_have
        cmp     byte ptr [r15], 10
        je      .Ldm_have
        inc     r15
        jmp     .Ldm_e
.Ldm_have:                                  # line = [rbx, r15)
        lea     r12, [r15+1]
        mov     rax, r15
        sub     rax, rbx
        cmp     rax, 16
        jb      .Ldm_ln
        cmp     dword ptr [rbx], 0x2023202D # "- # "
        jne     .Ldm_ent
        cmp     word ptr [rbx+4], 0x5B5B
        jne     .Ldm_ln
        lea     rsi, [rbx+6]
        call    lkc_d2
        imul    eax, eax, 100
        mov     ecx, eax
        lea     rsi, [rbx+8]
        call    lkc_d2
        add     eax, ecx
        mov     r8, rax
        shl     r8, 40                      # year
        lea     rsi, [rbx+11]
        call    lkc_d2
        shl     rax, 32
        or      r8, rax
        lea     rsi, [rbx+14]
        call    lkc_d2
        shl     rax, 24
        or      r8, rax
        mov     r14, r8
        jmp     .Ldm_ln
.Ldm_ent:
        cmp     rax, 21
        jb      .Ldm_ln
        test    r14, r14
        jz      .Ldm_ln
        mov     rax, 0x2020202020202020
        cmp     [rbx], rax
        jne     .Ldm_ln
        cmp     word ptr [rbx+8], 0x202D    # "- "
        jne     .Ldm_ln
        cmp     byte ptr [rbx+12], ':'
        jne     .Ldm_ln
        cmp     byte ptr [rbx+15], ':'
        jne     .Ldm_ln
        lea     rsi, [rbx+10]
        call    lkc_d2
        mov     r8, rax
        shl     r8, 16
        lea     rsi, [rbx+13]
        call    lkc_d2
        shl     rax, 8
        or      r8, rax
        lea     rsi, [rbx+16]
        call    lkc_d2
        or      r8, rax
        or      r8, r14
        mov     [rsp], r8                   # ts_key
        lea     rsi, [rbx+21]               # after "HH:MM:SS - "
        xor     eax, eax
        mov     [rsp+8], rax
        mov     qword ptr [rsp+8], 0        # tag len
        mov     r10, rsi                    # tag ptr (default empty)
        cmp     word ptr [rsi], 0x5B5B      # "[["
        jne     .Ldm_ctx
        lea     rsi, [rsi+2]
        mov     r10, rsi
        lea     rdi, [rip+s_md_tag_post]
        mov     rdx, r15
        mov     ecx, 6
        call    lkc_md_find
        test    rax, rax
        jz      .Ldm_ln
        mov     rcx, rax
        sub     rcx, r10
        mov     [rsp+8], rcx
        lea     rsi, [rax+6]
.Ldm_ctx:
        # rsi = start of "ctx :: act"
        push    rsi
        lea     rdi, [rip+s_md_ctx_sep]
        mov     rdx, r15
        mov     ecx, 4
        call    lkc_md_find
        pop     rsi
        xor     r8d, r8d                    # ctx len
        mov     r9, rsi                     # ctx ptr
        mov     r11, rsi                    # act ptr
        test    rax, rax
        jz      .Ldm_alloc
        mov     r8, rax
        sub     r8, rsi
        lea     r11, [rax+4]
.Ldm_alloc:
        mov     rdx, r15
        sub     rdx, r11                    # act len
        push    r8
        push    r9
        push    r10
        push    r11
        push    rdx
        call    alloc_rec
        pop     rdx
        pop     r11
        pop     r10
        pop     r9
        pop     r8
        test    rdi, rdi
        jz      .Ldm_ok
        inc     ebp
        mov     rax, [rsp]
        mov     [rdi+MR_TS_KEY], rax
        mov     [rdi+MR_LINE_NO], rbp
        mov     [rdi+MR_TAG_PTR], r10
        mov     rcx, [rsp+8]
        mov     [rdi+MR_TAG_LEN], ecx
        mov     [rdi+MR_CTX_PTR], r9
        mov     [rdi+MR_CTX_LEN], r8d
        mov     [rdi+MR_ACT_PTR], r11
        mov     [rdi+MR_ACT_LEN], edx
        mov     dword ptr [rdi+MR_FLAGS], 0
        cmp     dword ptr [rip+doc_year], 0
        jne     .Ldm_ln
        call    seed_doc_ymd_from_ts
        jmp     .Ldm_ln
.Ldm_ok:
        add     rsp, 16
        xor     eax, eax
        pop     r15
        pop     r14
        pop     r13
        pop     r12
        pop     rbp
        pop     rbx
        ret

# ---------------------------------------------------------------------
# decode_csv_buf(rdi=buf, rsi=len) -> eax = 0
# Non-destructive RFC 4180 CSV reader (supports 3-col and 4-col CSV).
# ---------------------------------------------------------------------
# lkc_parse_csv_tok(rdi=cur, rsi=line_end) -> rax=ptr, edx=len, ecx=had_comma, rdi=next
lkc_parse_csv_tok:
        cmp     rdi, rsi
        jae     .Lpct_empty
        cmp     byte ptr [rdi], '"'
        je      .Lpct_quoted
        mov     rax, rdi
.Lpct_unq:
        cmp     rdi, rsi
        jae     .Lpct_unq_end
        mov     cl, [rdi]
        cmp     cl, ','
        je      .Lpct_unq_com
        inc     rdi
        jmp     .Lpct_unq
.Lpct_unq_com:
        mov     rdx, rdi
        sub     rdx, rax
        inc     rdi
        mov     ecx, 1
        ret
.Lpct_unq_end:
        mov     rdx, rdi
        sub     rdx, rax
        xor     ecx, ecx
        ret

.Lpct_quoted:
        inc     rdi
        mov     r8, rdi                     # content start
        xor     ecx, ecx                    # unquoted len
        xor     r11d, r11d                  # had_escaped_quote
        mov     r9, rdi
.Lpct_qm:
        cmp     r9, rsi
        jae     .Lpct_qd
        mov     al, [r9]
        cmp     al, '"'
        jne     .Lpct_qc
        lea     r10, [r9+1]
        cmp     r10, rsi
        jae     .Lpct_qend
        cmp     byte ptr [r10], '"'
        jne     .Lpct_qend
        mov     r11d, 1
        inc     ecx
        add     r9, 2
        jmp     .Lpct_qm
.Lpct_qc:
        inc     ecx
        inc     r9
        jmp     .Lpct_qm
.Lpct_qend:
        mov     r10, r9                     # closing quote pos
        inc     r9
        jmp     .Lpct_qdone
.Lpct_qd:
        mov     r10, r9
.Lpct_qdone:
        test    r11d, r11d
        jnz     .Lpct_alloc
        mov     rax, r8                     # zero-copy when no "" inside!
        mov     rdx, r10
        sub     rdx, r8
        jmp     .Lpct_comma
.Lpct_alloc:
        push    r8
        push    r9
        push    rcx
        call    alloc_dec
        pop     rcx
        pop     r9
        pop     r8
        test    rax, rax
        jz      .Lpct_empty
        mov     r10, rax
        mov     rdi, r8
        xor     edx, edx
.Lpct_cp:
        cmp     edx, ecx
        jae     .Lpct_comma
        mov     r11b, [rdi]
        cmp     r11b, '"'
        jne     .Lpct_cpc
        mov     byte ptr [r10+rdx], '"'
        inc     edx
        add     rdi, 2
        jmp     .Lpct_cp
.Lpct_cpc:
        mov     [r10+rdx], r11b
        inc     edx
        inc     rdi
        jmp     .Lpct_cp
.Lpct_comma:
        xor     ecx, ecx
        mov     rdi, r9
        cmp     rdi, rsi
        jae     .Lpct_ret
        cmp     byte ptr [rdi], ','
        jne     .Lpct_ret
        inc     rdi
        mov     ecx, 1
.Lpct_ret:
        ret
.Lpct_empty:
        mov     rax, rdi
        xor     edx, edx
        xor     ecx, ecx
        ret

decode_csv_buf:
        push    rbx
        push    rbp
        push    r12
        push    r13
        push    r14
        push    r15
        mov     qword ptr [rip+doc_is_csv], 1
        mov     r12, rdi
        lea     r13, [rdi+rsi]
        xor     ebp, ebp                    # 1-based line_no
.Ldcb_ln:
        cmp     r12, r13
        jae     .Ldcb_ok
        inc     ebp
        mov     r14, r12
.Ldcb_f:
        cmp     r14, r13
        jae     .Ldcb_e
        cmp     byte ptr [r14], 10
        je      .Ldcb_e
        inc     r14
        jmp     .Ldcb_f
.Ldcb_e:
        lea     r15, [r14+1]
        cmp     r14, r13
        jb      .Ldcb_cr
        mov     r15, r14
.Ldcb_cr:
        cmp     r14, r12
        jbe     .Ldcb_next
        cmp     byte ptr [r14-1], 13
        jne     .Ldcb_chk
        dec     r14
        cmp     r14, r12
        jbe     .Ldcb_next
.Ldcb_chk:
        movzx   eax, byte ptr [r12]
        sub     eax, '0'
        cmp     eax, 9
        ja      .Ldcb_next

        # Col 0: timestamp (YYYYMMDDhhmmss or YYYYMMDDThhmmss)
        mov     rdi, r12
        mov     rsi, r14
        call    lkc_parse_csv_tok
        test    ecx, ecx
        jz      .Ldcb_next
        mov     rbx, rdi                    # cursor after col 0
        cmp     rdx, 14
        jb      .Ldcb_next
        mov     rsi, rax
        push    rdx
        call    lkc_ts_str_to_key
        pop     rdx
        test    rax, rax
        jz      .Ldcb_next
        push    rax                         # ts_key

        # Col 1: tags
        mov     rdi, rbx
        mov     rsi, r14
        call    lkc_parse_csv_tok
        push    rax                         # tag_ptr
        push    rdx                         # tag_len

        # Col 2: context (if 4-col) or payload (if 3-col)
        mov     rsi, r14
        call    lkc_parse_csv_tok
        test    ecx, ecx
        jz      .Ldcb_3col

        push    rax                         # ctx_ptr
        push    rdx                         # ctx_len
        mov     rsi, r14
        call    lkc_parse_csv_tok
        mov     r8, rax                     # act_ptr
        mov     r9, rdx                     # act_len
        jmp     .Ldcb_store
.Ldcb_3col:
        mov     r8, rax
        mov     r9, rdx
        push    0                           # ctx_ptr = 0
        push    0                           # ctx_len = 0
.Ldcb_store:
        pop     rcx                         # ctx_len
        pop     rdx                         # ctx_ptr
        pop     rsi                         # tag_len
        pop     r10                         # tag_ptr
        pop     r11                         # ts_key

        push    r8
        push    r9
        push    rcx
        push    rdx
        push    rsi
        push    r10
        push    r11
        call    alloc_rec
        pop     r11
        pop     r10
        pop     rsi
        pop     rdx
        pop     rcx
        pop     r9
        pop     r8
        test    rdi, rdi
        jz      .Ldcb_ok

        mov     [rdi+MR_TS_KEY], r11
        mov     [rdi+MR_LINE_NO], rbp
        mov     [rdi+MR_TAG_PTR], r10
        mov     [rdi+MR_TAG_LEN], esi
        mov     [rdi+MR_CTX_PTR], rdx
        mov     [rdi+MR_CTX_LEN], ecx
        mov     [rdi+MR_ACT_PTR], r8
        mov     [rdi+MR_ACT_LEN], r9d
        mov     dword ptr [rdi+MR_FLAGS], 0

        cmp     dword ptr [rip+doc_year], 0
        jne     .Ldcb_next
        mov     rax, r11
        call    seed_doc_ymd_from_ts

.Ldcb_next:
        mov     r12, r15
        jmp     .Ldcb_ln
.Ldcb_ok:
        xor     eax, eax
        pop     r15
        pop     r14
        pop     r13
        pop     r12
        pop     rbp
        pop     rbx
        ret

# lkc_ts_str_to_key(rsi=str, rdx=len>=14) -> rax=ts_key (0 if invalid)
lkc_ts_str_to_key:
        push    rbx
        mov     r8, rsi
        mov     r9, rdx
        cmp     r9, 14
        jb      .Ltsk_bad
        # Verify first 8 digits
        xor     ecx, ecx
.Ltsk_d8:
        movzx   eax, byte ptr [r8+rcx]
        sub     eax, '0'
        cmp     eax, 9
        ja      .Ltsk_bad
        inc     ecx
        cmp     ecx, 8
        jb      .Ltsk_d8

        # Optional 'T' at +8
        lea     r10, [r8+8]
        cmp     byte ptr [r8+8], 'T'
        jne     .Ltsk_hms
        cmp     r9, 15
        jb      .Ltsk_bad
        inc     r10
.Ltsk_hms:
        xor     ecx, ecx
.Ltsk_d6:
        movzx   eax, byte ptr [r10+rcx]
        sub     eax, '0'
        cmp     eax, 9
        ja      .Ltsk_bad
        inc     ecx
        cmp     ecx, 6
        jb      .Ltsk_d6

        # Parse YYYY
        movzx   eax, byte ptr [r8]
        sub     eax, '0'
        imul    eax, 1000
        movzx   edx, byte ptr [r8+1]
        sub     edx, '0'
        imul    edx, 100
        add     eax, edx
        movzx   edx, byte ptr [r8+2]
        sub     edx, '0'
        imul    edx, 10
        add     eax, edx
        movzx   edx, byte ptr [r8+3]
        sub     edx, '0'
        add     eax, edx
        mov     edi, eax                    # y

        movzx   eax, byte ptr [r8+4]
        sub     eax, '0'
        imul    eax, 10
        movzx   edx, byte ptr [r8+5]
        sub     edx, '0'
        lea     esi, [rax+rdx]              # m

        movzx   eax, byte ptr [r8+6]
        sub     eax, '0'
        imul    eax, 10
        movzx   edx, byte ptr [r8+7]
        sub     edx, '0'
        lea     edx, [rax+rdx]              # d

        movzx   eax, byte ptr [r10]
        sub     eax, '0'
        imul    eax, 10
        movzx   ecx, byte ptr [r10+1]
        sub     ecx, '0'
        add     ecx, eax                    # hh

        movzx   eax, byte ptr [r10+2]
        sub     eax, '0'
        imul    eax, 10
        movzx   r11d, byte ptr [r10+3]
        sub     r11d, '0'
        lea     r8d, [rax+r11]              # mm

        movzx   eax, byte ptr [r10+4]
        sub     eax, '0'
        imul    eax, 10
        movzx   r11d, byte ptr [r10+5]
        sub     r11d, '0'
        lea     r9d, [rax+r11]              # ss

        call    pack_fields_ts
        pop     rbx
        ret
.Ltsk_bad:
        xor     eax, eax
        pop     rbx
        ret

# ---------------------------------------------------------------------
# decode_mapped_file(rdi=buf, rsi=len) -> eax = 0 ok / -1 error
# Dispatches by magic header: LOGK\x01\x00, LKBIN\x03, LKBIN\x02, LKBIN\x01, or CSV.
# ---------------------------------------------------------------------
decode_mapped_file:
        mov     qword ptr [rip+rec_count], 0
        mov     qword ptr [rip+dec_cursor], 0
decode_mapped_keep:                         # same, but keeps the rows already in the arenas (lkmerge)
        mov     qword ptr [rip+doc_is_csv], 0
        mov     dword ptr [rip+doc_year], 0
        mov     dword ptr [rip+doc_month], 0
        mov     dword ptr [rip+doc_day], 0
        mov     dword ptr [rip+doc_cr_hh], 0
        mov     dword ptr [rip+doc_cr_mm], 0
        mov     dword ptr [rip+doc_cr_ss], 0
        mov     qword ptr [rip+doc_sum_len], 0
        mov     qword ptr [rip+tag_count], 0
        push    rdi
        push    rsi
        lea     rdi, [rip+hr_sum_lens]
        xor     eax, eax
        mov     ecx, 24
        rep stosd
        pop     rsi
        pop     rdi

        cmp     rsi, 6
        jb      .Ldmf_csv
        cmp     dword ptr [rdi], 0x2023202D         # "- # "
        jne     .Ldmf_nomd
        cmp     word ptr [rdi+4], 0x5B5B            # "[["
        je      decode_md_buf
.Ldmf_nomd:
        cmp     dword ptr [rdi], 0x4B474F4C # "LOGK"
        jne     .Ldmf_chk_bin
        movzx   eax, byte ptr [rdi+4]       # LOGK v4: major byte = 4 (LOGKLERK has 'L' here)
        cmp     eax, 4
        je      decode_logk_v4
        cmp     eax, 5                      # LOGK major 5..31: written by a newer lk
        jb      .Ldmf_v1chk
        cmp     eax, 31
        ja      .Ldmf_v1chk
        mov     eax, 4
        call    v4_warn_once
        mov     eax, -1
        ret
.Ldmf_v1chk:
        cmp     word ptr [rdi+4], 0x0001
        je      decode_logk_v1
        cmp     rsi, LOGK_HDR_SZ                    # LOGKLERK\x02 (6-bit + whitened)
        jb      .Ldmf_chk_bin
        mov     rax, 0x4B52454C4B474F4C             # "LOGKLERK"
        cmp     [rdi], rax
        jne     .Ldmf_chk_bin
        cmp     word ptr [rdi+8], 0x0002
        je      decode_logk_v2
.Ldmf_chk_bin:
        cmp     dword ptr [rdi], 0x49424B4C # "LKBI"
        jne     .Ldmf_csv
        cmp     byte ptr [rdi+4], 'N'
        jne     .Ldmf_csv
        cmp     byte ptr [rdi+5], 0x03
        je      decode_lkbin_v3
        cmp     byte ptr [rdi+5], 0x02
        je      decode_lkbin_v2
        cmp     byte ptr [rdi+5], 0x01
        je      decode_lkbin_v1
.Ldmf_csv:
        jmp     decode_csv_buf

# ---------------------------------------------------------------------
# Timestamp ASCII comparison helper for lkc range [lkc_lo, lkc_hi]
# lkc_check_ts_range(rax=ts_key) -> eax = 1 match / 0 no match
# ---------------------------------------------------------------------
lkc_check_ts_range:
        cmp     qword ptr [rip+lkc_have], 0
        je      .Lctr_yes
        lea     rdi, [rip+row_tsbuf]
        call    key_to_ts14
        lea     rsi, [rip+row_tsbuf]
        lea     rdi, [rip+lkc_lo]
        mov     rcx, [rip+lkc_lolen]
        repe cmpsb
        jb      .Lctr_no
        lea     rsi, [rip+row_tsbuf]
        lea     rdi, [rip+lkc_hi]
        mov     rcx, [rip+lkc_hilen]
        repe cmpsb
        ja      .Lctr_no
.Lctr_yes:
        mov     eax, 1
        ret
.Lctr_no:
        xor     eax, eax
        ret

# ---------------------------------------------------------------------
# Formatting helpers for lkc & lks (-tsv, -md); (-csv uses print_rec_csv)
# ---------------------------------------------------------------------
lkc_out_clean_tsv:
        push    rbx
        push    r12
        push    r13
        mov     rbx, rsi
        mov     r12, rdx
        xor     r13d, r13d
.Loct_lp:
        cmp     r13, r12
        jae     .Loct_r
        movzx   edi, byte ptr [rbx+r13]
        cmp     dil, 9
        je      .Loct_sp
        cmp     dil, 10
        je      .Loct_sp
        cmp     dil, 13
        jne     .Loct_put
.Loct_sp:
        mov     edi, ' '
.Loct_put:
        call    out_ch
        inc     r13
        jmp     .Loct_lp
.Loct_r:
        pop     r13
        pop     r12
        pop     rbx
        ret

# Colours: -tsv and -md rows use the same four column colours as -csv
# (LK_COLOR_DATE / _TAGS / _CONTEXT / _ACTIVITY; plain when piped or NO_COLOR is set).
print_rec_tsv:
        push    rbx
        push    r12
        mov     rbx, rdi
        mov     rax, [rbx+MR_TS_KEY]
        lea     rdi, [rip+row_tsbuf]
        call    key_to_ts14
        xor     ecx, ecx
        call    out_col_open
        mov     r12d, eax
        lea     rsi, [rip+row_tsbuf]
        mov     edx, 8
        call    out_bytes
        mov     edi, 'T'
        call    out_ch
        lea     rsi, [rip+row_tsbuf+8]
        mov     edx, 6
        call    out_bytes
        mov     edi, r12d
        call    out_col_close
        mov     edi, 9
        call    out_ch
        mov     ecx, 1
        call    out_col_open
        mov     r12d, eax
        mov     rsi, [rbx+MR_TAG_PTR]
        mov     edx, [rbx+MR_TAG_LEN]
        call    lkc_out_clean_tsv
        mov     edi, r12d
        call    out_col_close
        mov     edi, 9
        call    out_ch
        mov     ecx, 2
        call    out_col_open
        mov     r12d, eax
        mov     rsi, [rbx+MR_CTX_PTR]
        mov     edx, [rbx+MR_CTX_LEN]
        call    lkc_out_clean_tsv
        mov     edi, r12d
        call    out_col_close
        mov     edi, 9
        call    out_ch
        mov     ecx, 3
        call    out_col_open
        mov     r12d, eax
        mov     rsi, [rbx+MR_ACT_PTR]
        mov     edx, [rbx+MR_ACT_LEN]
        call    lkc_out_clean_tsv
        mov     edi, r12d
        call    out_col_close
        mov     edi, 10
        call    out_ch
        pop     r12
        pop     rbx
        ret

# print_rec_md_line(rdi=*MEM_REC, esi=include_date_in_ts 0/1)
print_rec_md_line:
        push    rbx
        push    r12
        push    r13
        mov     rbx, rdi
        mov     r13d, esi
        lea     rsi, [rip+s_md_ent_pre]
        mov     edx, 10
        call    out_bytes
        mov     rax, [rbx+MR_TS_KEY]
        lea     rdi, [rip+row_tsbuf]
        call    key_to_ts14
        xor     ecx, ecx
        call    out_col_open
        mov     r12d, eax
        test    r13d, r13d
        jz      .Lpml_hms
        lea     rsi, [rip+row_tsbuf]
        mov     edx, 4
        call    out_bytes
        mov     edi, '-'
        call    out_ch
        lea     rsi, [rip+row_tsbuf+4]
        mov     edx, 2
        call    out_bytes
        mov     edi, '-'
        call    out_ch
        lea     rsi, [rip+row_tsbuf+6]
        mov     edx, 2
        call    out_bytes
        mov     edi, ' '
        call    out_ch
.Lpml_hms:
        lea     rsi, [rip+row_tsbuf+8]
        mov     edx, 2
        call    out_bytes
        mov     edi, ':'
        call    out_ch
        lea     rsi, [rip+row_tsbuf+10]
        mov     edx, 2
        call    out_bytes
        mov     edi, ':'
        call    out_ch
        lea     rsi, [rip+row_tsbuf+12]
        mov     edx, 2
        call    out_bytes
        mov     edi, r12d
        call    out_col_close
        lea     rsi, [rip+s_md_ent_sep]
        mov     edx, 3
        call    out_bytes

        mov     edx, [rbx+MR_TAG_LEN]
        test    edx, edx
        jz      .Lpml_ctx
        lea     rsi, [rip+s_md_tag_pre]
        mov     edx, 2
        call    out_bytes
        mov     ecx, 1
        call    out_col_open
        mov     r12d, eax
        mov     rsi, [rbx+MR_TAG_PTR]
        mov     edx, [rbx+MR_TAG_LEN]
        call    out_bytes
        mov     edi, r12d
        call    out_col_close
        lea     rsi, [rip+s_md_tag_post]
        mov     edx, 6
        call    out_bytes
.Lpml_ctx:
        mov     edx, [rbx+MR_CTX_LEN]
        test    edx, edx
        jz      .Lpml_act
        mov     ecx, 2
        call    out_col_open
        mov     r12d, eax
        mov     rsi, [rbx+MR_CTX_PTR]
        mov     edx, [rbx+MR_CTX_LEN]
        call    out_bytes
        mov     edi, r12d
        call    out_col_close
        lea     rsi, [rip+s_md_ctx_sep]
        mov     edx, 4
        call    out_bytes
.Lpml_act:
        mov     ecx, 3
        call    out_col_open
        mov     r12d, eax
        mov     rsi, [rbx+MR_ACT_PTR]
        mov     edx, [rbx+MR_ACT_LEN]
        call    out_bytes
        mov     edi, r12d
        call    out_col_close
        mov     edi, 10
        call    out_ch
        pop     r13
        pop     r12
        pop     rbx
        ret

# ---------------------------------------------------------------------
# list_dir(): collect all files ending with *ext_ptr in pathbuf, Shell-sorted.
# ---------------------------------------------------------------------
list_dir:
        push    rbx
        push    r12
        push    r13
        push    r14
        push    r15
        mov     qword ptr [rip+file_count], 0
        lea     rdi, [rip+pbuf2]
        lea     rsi, [rip+pathbuf]
        mov     rcx, [rip+dir_len]
        rep movsb
        mov     byte ptr [rdi], 0
        mov     eax, SYS_open
        lea     rdi, [rip+pbuf2]
        mov     esi, O_RDONLY|O_DIRECTORY|O_CLOEXEC
        xor     edx, edx
        syscall
        test    rax, rax
        js      .Lld2_fail
        mov     rbx, rax
        xor     r12d, r12d
.Lld2_read:
        mov     rdx, DIRSZ
        sub     rdx, r12
        cmp     rdx, 1024
        jb      .Lld2_done
        mov     eax, SYS_getdents64
        mov     rdi, rbx
        lea     rsi, [rip+dirbuf]
        add     rsi, r12
        syscall
        cmp     rax, EINTR_NEG
        je      .Lld2_read
        test    rax, rax
        jle     .Lld2_done
        lea     r14, [rip+dirbuf]
        add     r14, r12
        add     r12, rax
.Lld2_ent:
        lea     rax, [rip+dirbuf]
        add     rax, r12
        cmp     r14, rax
        jae     .Lld2_read
        movzx   ecx, word ptr [r14+16]
        test    ecx, ecx
        jz      .Lld2_done
        lea     r15, [r14+19]
        movzx   edx, byte ptr [r14+18]
        add     r14, rcx
        cmp     dl, 8
        je      .Lld2_chk
        test    dl, dl
        jnz     .Lld2_ent
.Lld2_chk:
        mov     rdi, r15
        call    strlen
        mov     r8, rax
        lea     r10, [rip+lkc_ext_tab]      # .logk .csv .md .bin
.Lld2_x:
        mov     rsi, [r10]
        test    rsi, rsi
        jz      .Lld2_ent
        add     r10, 8
        mov     rdi, rsi
        call    strlen
        mov     r9, rax
        cmp     r8, r9
        jbe     .Lld2_x
        lea     rdi, [r15+r8]
        sub     rdi, r9
        call    streq
        test    eax, eax
        jz      .Lld2_x
        mov     rax, [rip+file_count]
        cmp     rax, MAXFILES
        jae     .Lld2_ent
        lea     rcx, [rip+fileptrs]
        mov     [rcx+rax*8], r15
        inc     rax
        mov     [rip+file_count], rax
        jmp     .Lld2_ent
.Lld2_done:
        mov     eax, SYS_close
        mov     rdi, rbx
        syscall

        # Shell sort fileptrs[0..file_count)
        lea     r8, [rip+fileptrs]
        mov     r9, [rip+file_count]
        mov     r12, r9
        shr     r12, 1                      # gap = n / 2
.Lsh_gap:
        test    r12, r12
        jz      .Lso_done
        mov     r10, r12                    # i = gap
.Lsh_i:
        cmp     r10, r9
        jae     .Lsh_ngap
        mov     r11, [r8+r10*8]             # temp
        mov     rbx, r10                    # j = i
.Lsh_j:
        cmp     rbx, r12
        jb      .Lsh_ins
        mov     rax, rbx
        sub     rax, r12
        mov     rdi, [r8+rax*8]
        mov     rsi, r11
        call    strcmp
        test    eax, eax
        jle     .Lsh_ins
        mov     rax, rbx
        sub     rax, r12
        mov     rcx, [r8+rax*8]
        mov     [r8+rbx*8], rcx
        mov     rbx, rax
        jmp     .Lsh_j
.Lsh_ins:
        mov     [r8+rbx*8], r11
        inc     r10
        jmp     .Lsh_i
.Lsh_ngap:
        shr     r12, 1
        jmp     .Lsh_gap
.Lso_done:
        xor     eax, eax
        jmp     .Lld2_out
.Lld2_fail:
        mov     rax, -1
.Lld2_out:
        pop     r15
        pop     r14
        pop     r13
        pop     r12
        pop     rbx
        ret

# lkc_out_lnum(edi=number): "  1234 " right aligned in 6 columns + space
lkc_out_lnum:
        lea     r9, [rip+lkc_numbuf]
        mov     dword ptr [r9], 0x20202020
        mov     dword ptr [r9+4], 0x20202020
        lea     r8, [r9+6]
        mov     eax, edi
        mov     ecx, 10
.Lkn_d:
        xor     edx, edx
        div     ecx
        add     dl, '0'
        dec     r8
        mov     [r8], dl
        test    eax, eax
        jz      .Lkn_o
        cmp     r8, r9
        ja      .Lkn_d
.Lkn_o:
        cmp     qword ptr [rip+color_on], 0
        je      .Lkn_p
        lea     rdi, [rip+s_dim]
        call    out_cstr
.Lkn_p:
        lea     rsi, [rip+lkc_numbuf]
        mov     edx, 7
        call    out_bytes
        cmp     qword ptr [rip+color_on], 0
        je      .Lkn_r
        lea     rdi, [rip+s_reset]
        call    out_cstr
.Lkn_r:
        ret

# ---------------------------------------------------------------------
# lkc_one_file(rdi=filename): mmap, decode, filter, render, munmap
# ---------------------------------------------------------------------
lkc_one_file:
        push    rbx
        push    rbp
        push    r12
        push    r13
        push    r14
        push    r15
        mov     r15, rdi
        lea     rdi, [rip+pbuf2]
        lea     rsi, [rip+pathbuf]
        mov     rcx, [rip+dir_len]
        cmp     qword ptr [rip+lkc_abs], 0
        je      .Lof2_pfx
        xor     ecx, ecx
.Lof2_pfx:
        rep movsb
        mov     rsi, r15
        lea     rdx, [rip+pbuf2+PATHMAX-1]
        call    bcopy_z
        test    rax, rax
        jz      .Lof2_ret
        mov     byte ptr [rax], 0

        lea     rdi, [rip+pbuf2]
        call    lk_map_any
        test    rax, rax
        jz      .Lof2_ret
        mov     rbx, rax                    # map_ptr
        mov     rbp, rdx                    # map_size

        mov     rdi, rbx
        mov     rsi, rbp
        call    decode_mapped_file
        test    eax, eax
        jnz     .Lof2_unmap

        cmp     qword ptr [rip+lkc_dedupe], 0
        je      .Lof2_nodd
        call    mrg_sort                    # every row, time order (stable)
        mov     rdi, rax
        call    mrg_dedupe                  # identical second+tag+context+activity: keep one
        mov     [rip+match_count], rax
        jmp     .Lof2_flt_done
.Lof2_nodd:
        # Filter records into match_arena_ptr
        mov     qword ptr [rip+match_count], 0
        xor     r12d, r12d
        mov     r13, [rip+rec_arena_ptr]
        mov     r14, [rip+match_arena_ptr]
.Lof2_flt:
        cmp     r12, [rip+rec_count]
        jae     .Lof2_flt_done
        mov     rax, [r13+MR_TS_KEY]
        call    lkc_check_ts_range
        test    eax, eax
        jz      .Lof2_fnxt
        mov     rax, [rip+match_count]
        cmp     rax, (MATCH_ARENA_SZ / 4)
        jae     .Lof2_flt_done
        mov     [r14+rax*4], r12d
        inc     rax
        mov     [rip+match_count], rax
.Lof2_fnxt:
        add     r13, REC_SIZE
        inc     r12
        jmp     .Lof2_flt

.Lof2_flt_done:
        mov     rax, [rip+match_count]
        test    rax, rax
        jz      .Lof2_unmap
        add     [rip+lkc_total], rax

        cmp     qword ptr [rip+lkc_quiet], 0
        jne     .Lof2_nolbl
        lea     rdi, [rip+s_lbl_file]
        call    out_cstr
        lea     rdi, [rip+pbuf2]
        call    out_cstr
        mov     edi, 10
        call    out_ch
.Lof2_nolbl:
        mov     rax, [rip+lkc_fmt]
        cmp     rax, FMT_MD
        je      .Lof2_md
        cmp     rax, FMT_TSV
        je      .Lof2_tsv_hdr

        # CSV header
        cmp     qword ptr [rip+cfg_lknum], 0
        je      .Lof2_nh
        cmp     qword ptr [rip+doc_is_csv], 0
        je      .Lof2_binhdr_sp
        mov     edi, 1
        call    lkc_out_lnum
        jmp     .Lof2_nh
.Lof2_binhdr_sp:
        lea     rsi, [rip+s_7spaces]
        mov     edx, 7
        call    out_bytes
.Lof2_nh:
        lea     rsi, [rip+s_header]
        mov     edx, s_header_len
        call    out_bytes
        jmp     .Lof2_row_loop_init
.Lof2_tsv_hdr:
        lea     rsi, [rip+s_tsv_hdr]
        mov     edx, s_tsv_hdr_len
        call    out_bytes

.Lof2_row_loop_init:
        xor     r12d, r12d
.Lof2_pr:
        cmp     r12, [rip+match_count]
        jae     .Lof2_unmap
        mov     rax, r12
        cmp     qword ptr [rip+lkc_desc], 0
        je      .Lof2_pi
        mov     rax, [rip+match_count]
        dec     rax
        sub     rax, r12
.Lof2_pi:
        mov     r14, [rip+match_arena_ptr]
        mov     r13d, [r14+rax*4]
        shl     r13, 6
        add     r13, [rip+rec_arena_ptr]
        cmp     qword ptr [rip+lkc_fmt], FMT_TSV
        je      .Lof2_pr_tsv

        cmp     qword ptr [rip+cfg_lknum], 0
        je      .Lof2_nn
        mov     edi, [r13+MR_LINE_NO]
        call    lkc_out_lnum
.Lof2_nn:
        mov     rdi, r13
        call    print_rec_csv
        jmp     .Lof2_pr_nxt
.Lof2_pr_tsv:
        mov     rdi, r13
        call    print_rec_tsv
.Lof2_pr_nxt:
        inc     r12
        jmp     .Lof2_pr

.Lof2_md:
        # Markdown file header
        lea     rsi, [rip+s_md_top]
        mov     edx, 6
        call    out_bytes
        mov     edi, [rip+doc_year]
        mov     esi, [rip+doc_month]
        mov     edx, [rip+doc_day]
        lea     rcx, [rip+row_tsbuf]
        call    lkc_fmt_ymd10_buf
        lea     rsi, [rip+row_tsbuf]
        mov     edx, 10
        call    out_bytes
        mov     rdx, [rip+doc_sum_len]
        test    rdx, rdx
        jz      .Lof2_md_nosum
        lea     rsi, [rip+s_md_top_end]
        mov     edx, 2                      # "]]"
        call    out_bytes
        lea     rsi, [rip+s_md_ent_sep]
        mov     edx, 3
        call    out_bytes
        mov     rsi, [rip+doc_sum_ptr]
        mov     rdx, [rip+doc_sum_len]
        call    out_bytes
        mov     edi, 10
        call    out_ch
        jmp     .Lof2_md_cr
.Lof2_md_nosum:
        lea     rsi, [rip+s_md_top_end]
        mov     edx, 3
        call    out_bytes
.Lof2_md_cr:
        lea     rsi, [rip+s_md_cr_pre]
        mov     edx, 15
        call    out_bytes
        lea     rsi, [rip+row_tsbuf]
        mov     edx, 10
        call    out_bytes
        lea     rsi, [rip+s_md_cr_mid]
        mov     edx, 5
        call    out_bytes
        mov     eax, [rip+doc_cr_hh]
        lea     rdi, [rip+row_tsbuf]
        call    write_2d_digits
        mov     byte ptr [rip+row_tsbuf+2], ':'
        mov     eax, [rip+doc_cr_mm]
        lea     rdi, [rip+row_tsbuf+3]
        call    write_2d_digits
        mov     byte ptr [rip+row_tsbuf+5], ':'
        mov     eax, [rip+doc_cr_ss]
        lea     rdi, [rip+row_tsbuf+6]
        call    write_2d_digits
        mov     byte ptr [rip+row_tsbuf+8], 10
        lea     rsi, [rip+row_tsbuf]
        mov     edx, 9
        call    out_bytes

        mov     r15, -1                     # current open hour
        xor     r12d, r12d
        # current day = day of the first printed row (the file header already announced it)
        mov     qword ptr [rip+lkc_md_day], -1
        cmp     qword ptr [rip+match_count], 0
        je      .Lof2_mlp
        mov     rax, [rip+match_arena_ptr]
        mov     eax, [rax]
        cmp     qword ptr [rip+lkc_desc], 0
        je      .Lof2_mday0
        mov     rax, [rip+match_count]
        dec     rax
        mov     rcx, [rip+match_arena_ptr]
        mov     eax, [rcx+rax*4]
.Lof2_mday0:
        shl     rax, 6
        add     rax, [rip+rec_arena_ptr]
        mov     rax, [rax+MR_TS_KEY]
        shr     rax, 24
        mov     [rip+lkc_md_day], rax
.Lof2_mlp:
        cmp     r12, [rip+match_count]
        jae     .Lof2_unmap
        mov     rax, r12
        cmp     qword ptr [rip+lkc_desc], 0
        je      .Lof2_midx
        mov     rax, [rip+match_count]
        dec     rax
        sub     rax, r12
.Lof2_midx:
        mov     r14, [rip+match_arena_ptr]
        mov     r13d, [r14+rax*4]
        shl     r13, 6
        add     r13, [rip+rec_arena_ptr]

        mov     rax, [r13+MR_TS_KEY]
        shr     rax, 24
        cmp     rax, [rip+lkc_md_day]
        je      .Lof2_sameday
        mov     [rip+lkc_md_day], rax
        mov     r15, -1                     # a new day: new outline root + new hour group
        lea     rsi, [rip+s_md_top]
        mov     edx, 6
        call    out_bytes
        mov     rax, [r13+MR_TS_KEY]
        mov     rdi, rax
        shr     rdi, 40
        and     edi, 0xFFFF
        mov     rsi, rax
        shr     rsi, 32
        and     esi, 0xFF
        mov     rdx, rax
        shr     rdx, 24
        and     edx, 0xFF
        lea     rcx, [rip+row_tsbuf]
        call    lkc_fmt_ymd10_buf
        lea     rsi, [rip+row_tsbuf]
        mov     edx, 10
        call    out_bytes
        lea     rsi, [rip+s_md_top_end]
        mov     edx, 3
        call    out_bytes
        lea     rsi, [rip+s_md_cr_pre]
        mov     edx, 15
        call    out_bytes
        lea     rsi, [rip+row_tsbuf]
        mov     edx, 10
        call    out_bytes
        lea     rsi, [rip+s_md_cr_mid]
        mov     edx, 5
        call    out_bytes
        lea     rsi, [rip+s_md_zero]
        mov     edx, 9
        call    out_bytes
.Lof2_sameday:
        mov     rax, [r13+MR_TS_KEY]
        shr     rax, 16
        and     eax, 0xFF
        cmp     rax, r15
        je      .Lof2_ment
        mov     r15, rax

        lea     rsi, [rip+s_md_hr_pre]
        mov     edx, 9
        call    out_bytes
        mov     eax, r15d
        lea     rdi, [rip+row_tsbuf]
        call    write_2d_digits
        lea     rsi, [rip+row_tsbuf]
        mov     edx, 2
        call    out_bytes
        lea     rsi, [rip+s_md_hr_mid]
        mov     edx, 6
        call    out_bytes
        cmp     r15, 24
        jae     .Lof2_hrdef
        lea     rcx, [rip+hr_sum_lens]
        mov     edx, [rcx+r15*4]
        test    edx, edx
        jz      .Lof2_hrdef
        lea     rcx, [rip+hr_sum_ptrs]
        mov     rsi, [rcx+r15*8]
        call    out_bytes
        mov     edi, 10
        call    out_ch
        jmp     .Lof2_ment
.Lof2_hrdef:
        lea     rsi, [rip+s_md_hr_def]
        mov     edx, 17
        call    out_bytes
.Lof2_ment:
        mov     rdi, r13
        xor     esi, esi                    # HH:MM:SS only inside hour group
        call    print_rec_md_line
        inc     r12
        jmp     .Lof2_mlp

.Lof2_unmap:
        mov     rdi, rbx
        mov     rsi, rbp
        call    unmap_file
.Lof2_ret:
        pop     r15
        pop     r14
        pop     r13
        pop     r12
        pop     rbp
        pop     rbx
        ret

# lkc_fmt_ymd10_buf(edi=y, esi=m, edx=d, rcx=dst)
lkc_fmt_ymd10_buf:
        push    rsi
        push    rdx
        push    rcx
        mov     eax, edi
        xor     edx, edx
        mov     r8d, 100
        div     r8d
        push    rdx
        mov     rdi, rcx
        call    write_2d_digits
        pop     rax
        call    write_2d_digits
        mov     byte ptr [rdi], '-'
        inc     rdi
        mov     rax, [rsp+16]
        call    write_2d_digits
        mov     byte ptr [rdi], '-'
        inc     rdi
        mov     rax, [rsp+8]
        call    write_2d_digits
        pop     rcx
        pop     rdx
        pop     rsi
        ret

# ---------------------------------------------------------------------
# lkc_default_today() / lkc_parse_spec()
# ---------------------------------------------------------------------
lkc_default_today:
        cmp     qword ptr [rip+lkc_have], 0
        jne     .Lkd_ret
        cmp     qword ptr [rip+lkc_all], 0
        jne     .Lkd_ret
        lea     rdi, [rip+tsbuf]
        call    fmt_time
        mov     qword ptr [rip+lkc_lolen], 8
        mov     qword ptr [rip+lkc_hilen], 8
        lea     rsi, [rip+tsbuf]
        lea     rdi, [rip+lkc_lo]
        mov     ecx, 8
        rep movsb
        mov     byte ptr [rdi], 0
        lea     rsi, [rip+tsbuf]
        lea     rdi, [rip+lkc_hi]
        mov     ecx, 8
        rep movsb
        mov     byte ptr [rdi], 0
        mov     qword ptr [rip+lkc_have], 1
.Lkd_ret:
        ret

lkc_parse_spec:
        mov     r10, rdi
        xor     ecx, ecx
        mov     r8, -1
.Lps_l:
        mov     al, [r10+rcx]
        test    al, al
        jz      .Lps_end
        cmp     al, '-'
        jne     .Lps_nd
        cmp     r8, -1
        jne     .Lps_bad
        mov     r8, rcx
        jmp     .Lps_n
.Lps_nd:
        cmp     al, '0'
        jb      .Lps_bad
        cmp     al, '9'
        ja      .Lps_bad
.Lps_n:
        inc     rcx
        cmp     rcx, 64
        ja      .Lps_bad
        jmp     .Lps_l
.Lps_end:
        mov     r11, r10
        mov     r9, rcx
        mov     rax, r10
        mov     rdx, rcx
        cmp     r8, -1
        je      .Lps_have
        mov     r9, r8
        lea     rax, [r10+r8+1]
        mov     rdx, rcx
        sub     rdx, r8
        dec     rdx
.Lps_have:
        test    r9, r9
        jz      .Lps_bad
        cmp     r9, 14
        ja      .Lps_bad
        test    rdx, rdx
        jz      .Lps_bad
        cmp     rdx, 14
        ja      .Lps_bad
        mov     [rip+lkc_lolen], r9
        mov     [rip+lkc_hilen], rdx
        mov     rsi, r11
        lea     rdi, [rip+lkc_lo]
        mov     rcx, r9
        rep movsb
        mov     byte ptr [rdi], 0
        mov     rsi, rax
        lea     rdi, [rip+lkc_hi]
        mov     rcx, rdx
        rep movsb
        mov     byte ptr [rdi], 0
        xor     eax, eax
        ret
.Lps_bad:
        mov     eax, 1
        ret

# ---------------------------------------------------------------------
# cmd_lkc(rdi=writable argument cstr)
# ---------------------------------------------------------------------
cmd_lkc:
        push    rbx
        push    r12
        push    r13
        push    r14
        push    r15
        mov     rbx, rdi
        mov     qword ptr [rip+lkc_have], 0
        mov     qword ptr [rip+lkc_desc], 1         # v0.3.2: newest first by default (asc = oldest first)
        mov     qword ptr [rip+lkc_total], 0
        mov     qword ptr [rip+lkc_all], 0
        mov     qword ptr [rip+lkc_path], 0
        mov     qword ptr [rip+lkc_abs], 0
        mov     qword ptr [rip+lkc_fmt], FMT_CSV

.Lkc_tok:
        mov     rdi, rbx
        call    skip_ws
        mov     rbx, rdi
        cmp     byte ptr [rbx], 0
        je      .Lkc_run
        mov     r12, rbx
.Lkc_te:
        mov     al, [rbx]
        test    al, al
        jz      .Lkc_tend
        cmp     al, ' '
        je      .Lkc_tend
        cmp     al, 9
        je      .Lkc_tend
        inc     rbx
        jmp     .Lkc_te
.Lkc_tend:
        cmp     byte ptr [rbx], 0
        je      .Lkc_nonul
        mov     byte ptr [rbx], 0
        inc     rbx
.Lkc_nonul:
        mov     rdi, r12
        lea     rsi, [rip+s_asc]
        call    streq
        test    eax, eax
        jz      .Lkc_t1
        mov     qword ptr [rip+lkc_desc], 0
        jmp     .Lkc_tok
.Lkc_t1:
        mov     rdi, r12
        lea     rsi, [rip+s_desc]
        call    streq
        test    eax, eax
        jz      .Lkc_t2
        mov     qword ptr [rip+lkc_desc], 1
        jmp     .Lkc_tok
.Lkc_t2:
        mov     rdi, r12
        lea     rsi, [rip+s_flag_csv]
        call    streq
        test    eax, eax
        jz      .Lkc_t3
        mov     qword ptr [rip+lkc_fmt], FMT_CSV
        jmp     .Lkc_tok
.Lkc_t3:
        mov     rdi, r12
        lea     rsi, [rip+s_flag_tsv]
        call    streq
        test    eax, eax
        jz      .Lkc_t4
        mov     qword ptr [rip+lkc_fmt], FMT_TSV
        jmp     .Lkc_tok
.Lkc_t4:
        mov     rdi, r12
        lea     rsi, [rip+s_flag_md]
        call    streq
        test    eax, eax
        jz      .Lkc_t5
        mov     qword ptr [rip+lkc_fmt], FMT_MD
        jmp     .Lkc_tok
.Lkc_t5:
        mov     rdi, r12
        lea     rsi, [rip+s_all]
        call    streq
        test    eax, eax
        jz      .Lkc_t6
        cmp     qword ptr [rip+lkc_have], 0
        jne     .Lkc_usage
        mov     qword ptr [rip+lkc_all], 1
        jmp     .Lkc_tok
        # a path (contains '/' or has a log extension) = read that one file
.Lkc_t6:
        mov     rdi, r12
        call    lkio_is_path
        test    eax, eax
        jz      .Lkc_t6b
        cmp     qword ptr [rip+lkc_path], 0
        jne     .Lkc_usage
        mov     [rip+lkc_path], r12
        jmp     .Lkc_tok
.Lkc_t6b:
        cmp     qword ptr [rip+lkc_have], 0
        jne     .Lkc_usage
        cmp     qword ptr [rip+lkc_all], 0
        jne     .Lkc_usage
        mov     rdi, r12
        call    lkc_parse_spec
        test    rax, rax
        jnz     .Lkc_usage
        mov     qword ptr [rip+lkc_have], 1
        jmp     .Lkc_tok

.Lkc_run:
        call    ensure_arenas
        test    rax, rax
        jnz     .Lkc_nomem
        cmp     qword ptr [rip+lkc_path], 0
        je      .Lkc_today
        mov     qword ptr [rip+lkc_abs], 1
        mov     rdi, [rip+lkc_path]
        call    lkc_one_file
        mov     qword ptr [rip+lkc_abs], 0
        jmp     .Lkc_end
.Lkc_today:
        call    lkc_default_today
        call    list_dir
        test    rax, rax
        jnz     .Lkc_nodir
        mov     r13, [rip+file_count]
        xor     r12d, r12d
.Lkc_file:
        cmp     r12, r13
        jae     .Lkc_end
        mov     rax, r12
        cmp     qword ptr [rip+lkc_desc], 0
        je      .Lkc_idx
        mov     rax, r13
        dec     rax
        sub     rax, r12
.Lkc_idx:
        lea     rcx, [rip+fileptrs]
        mov     rdi, [rcx+rax*8]
        inc     r12
        call    lkc_one_file
        jmp     .Lkc_file
.Lkc_end:
        cmp     qword ptr [rip+lkc_total], 0
        jne     .Lkc_flush
        lea     rdi, [rip+s_noentries]
        call    out_cstr
.Lkc_flush:
        call    out_flush
        jmp     .Lkc_ret
.Lkc_nomem:
        ERR     m_nomem, m_nomem_len
        mov     qword ptr [rip+exit_code], 1
        jmp     .Lkc_ret
.Lkc_nodir:
        ERR     m_nodir, m_nodir_len
        jmp     .Lkc_ret
.Lkc_usage:
        ERR     m_lkc_usage, m_lkc_usage_len
        mov     qword ptr [rip+exit_code], 2
.Lkc_ret:
        pop     r15
        pop     r14
        pop     r13
        pop     r12
        pop     rbx
        ret



# ---------------------------------------------------------------------
# LOGK v4 reader (lk-asm 0.2.0): walk the stream with the shared decoder
# decode_logk_v4(rdi=buf, rsi=len) -> eax 0 ok / -1 error
# ---------------------------------------------------------------------
decode_logk_v4:
        lea     rdx, [rip+v4_lkc_cb]
        call    v4_walk
        test    eax, eax
        js      .Ldv4_bad
        mov     ecx, [rip+v4_flags]
        test    ecx, V4F_CORRUPT
        jz      .Ldv4_c1
        mov     eax, 0
        push    rcx
        call    v4_warn_once
        pop     rcx
.Ldv4_c1:
        test    ecx, V4F_NEWER|V4F_SDUNK
        jz      .Ldv4_ok
        mov     eax, 1
        call    v4_warn_once
.Ldv4_ok:
        xor     eax, eax
        ret
.Ldv4_bad:
        cmp     eax, -2
        jne     .Ldv4_nm
        mov     eax, 3
        call    v4_warn_once
.Ldv4_nm:
        mov     eax, -1
        ret

# v4_warn_once(eax = message index 0..4): prints to stderr at most once per process
v4_warn_once:
        push    rbx
        mov     ecx, eax
        mov     ebx, 1
        shl     ebx, cl
        test    [rip+v4_warned], ebx
        jnz     .Lv4wo_ret
        or      [rip+v4_warned], ebx
        shl     eax, 4
        lea     rdx, [rip+v4_msgtab]
        mov     rsi, [rdx+rax]
        mov     rdx, [rdx+rax+8]
        mov     edi, 2
        call    write_all
.Lv4wo_ret:
        pop     rbx
        ret

# v4_lkc_cb(rdi=&v4_row): copies one decoded row into the record + decode arenas.
# Preserves callee-saved registers; returns eax != 0 when the arenas are full.
v4_lkc_cb:
        push    rbx
        push    r12
        push    r13
        push    r14
        push    r15
        mov     rbx, rdi
        mov     rcx, [rbx+16]
        add     rcx, [rbx+32]
        add     rcx, [rbx+48]
        add     rcx, 3
        call    alloc_dec
        test    rax, rax
        jz      .Lv4cb_stop
        mov     r12, rax
        call    alloc_rec
        test    rdi, rdi
        jz      .Lv4cb_stop
        mov     r13, rdi
        mov     r14, r12                    # tag ptr
        mov     rdi, r12
        mov     rsi, [rbx+8]
        mov     rcx, [rbx+16]
        rep movsb
        mov     byte ptr [rdi], 0
        inc     rdi
        mov     r15, rdi                    # ctx ptr
        mov     rsi, [rbx+24]
        mov     rcx, [rbx+32]
        rep movsb
        mov     byte ptr [rdi], 0
        inc     rdi
        mov     r12, rdi                    # act ptr
        mov     rsi, [rbx+40]
        mov     rcx, [rbx+48]
        rep movsb
        mov     byte ptr [rdi], 0
        mov     rax, [rbx]
        mov     [r13+MR_TS_KEY], rax
        mov     rcx, [rbx+56]
        mov     [r13+MR_LINE_NO], rcx
        mov     [r13+MR_TAG_PTR], r14
        mov     rcx, [rbx+16]
        mov     [r13+MR_TAG_LEN], ecx
        mov     [r13+MR_CTX_PTR], r15
        mov     rcx, [rbx+32]
        mov     [r13+MR_CTX_LEN], ecx
        mov     [r13+MR_ACT_PTR], r12
        mov     rcx, [rbx+48]
        mov     [r13+MR_ACT_LEN], ecx
        mov     dword ptr [r13+MR_FLAGS], 0
        cmp     dword ptr [rip+doc_year], 0
        jne     .Lv4cb_ok
        call    seed_doc_ymd_from_ts        # rax = ts_key
.Lv4cb_ok:
        xor     eax, eax
        jmp     .Lv4cb_ret
.Lv4cb_stop:
        mov     eax, 1
.Lv4cb_ret:
        pop     r15
        pop     r14
        pop     r13
        pop     r12
        pop     rbx
        ret

        .section .rodata
        .balign 8
v4_msg0:  .ascii "[!] lkc: LOGK v4 rusak/terpotong; baris setelah kerusakan dilewati\n"
          .equ v4_msg0_len, . - v4_msg0
v4_msg1:  .ascii "[!] lkc: LOGK v4 butuh Standard Dictionary lebih baru (perbarui lk)\n"
          .equ v4_msg1_len, . - v4_msg1
v4_msg2:  .ascii "[!] lkc: LOGK v4 tidak dikenal\n"
          .equ v4_msg2_len, . - v4_msg2
v4_msg3:  .ascii "[!] lkc: LOGK v4 hash_alg tidak didukung (perbarui lk)\n"
          .equ v4_msg3_len, . - v4_msg3
v4_msg4:  .ascii "[!] lkc: versi mayor LOGK lebih baru dari lk ini (perbarui lk)\n"
          .equ v4_msg4_len, . - v4_msg4
        .balign 8
v4_msgtab:
        .quad v4_msg0, v4_msg0_len, v4_msg1, v4_msg1_len, v4_msg2, v4_msg2_len
        .quad v4_msg3, v4_msg3_len, v4_msg4, v4_msg4_len
        .section .bss
v4_warned:      .skip 8
        .text
