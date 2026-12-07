# Banner, prompts, prefixes, help text and messages.
        .section .rodata
banner_art:
        .incbin "assets/banner.txt"
        .equ banner_art_len, . - banner_art
s_ban1:         .ascii "| LogKlerk (LK) Assembly Binary (.logk) v0.3.2 |\n"
        .equ s_ban1_len, . - s_ban1
s_ban2:         .ascii "| 'Just Open Terminal, Type, Enter, Forget' |\n"
        .equ s_ban2_len, . - s_ban2
s_ban3b:        .ascii "| Source: "
        .equ s_ban3b_len, . - s_ban3b
s_ban3c:        .ascii " |\n"
        .equ s_ban3c_len, . - s_ban3c
banner_tab:
        .long banner_art, banner_art_len, 0
        .long s_ban1,     s_ban1_len,     1
        .long s_ban2,     s_ban2_len,     2
        .long s_ban3b,    s_ban3b_len,    3
        .long confpath,   -1,             3
        .long s_ban3c,    s_ban3c_len,    3
        .long 0
s_header:       .ascii "date,tags,context,activity\n"
        .equ s_header_len, . - s_header
s_prompt:       .asciz "lk "
s_pm1:          .asciz "lk [["
s_pm2:          .asciz "]] "
s_pm3:          .asciz " > "
s_sep:          .asciz "-------------------------------------------\n"
s_le_el:        .asciz "\033[K"
s_le_ed:        .asciz "\033[J"
s_le_wrap:      .asciz " \r"
s_le_csi:       .asciz "\033["
s_le_cc:        .asciz "^C\n"
s_pfx_new:      .asciz "[>] "
s_pfx_old:      .asciz "    "
s_loggedinto:   .asciz "[>] logged into "
s_taxblock:     .asciz "[!] [taxonomy]\n"
s_eqq:          .ascii "=\""
s_qnl:          .ascii "\"\n"
s_clr:          .ascii "\033[H\033[2J\033[3J"
        .equ s_clr_len, . - s_clr
m_usage:
s_verline:
        .ascii "LogKlerk asm v0.3.2\n"
        .equ s_verline_len, . - s_verline
        .ascii "  lk                      mode interaktif (exit/quit/Ctrl-D keluar)\n"
        .ascii "  lk <key> <teks...>      catat dgn konteks dari [taxonomy]\n"
        .ascii "  lk lkc [all|filter] [asc|desc] [-csv|-tsv|-md]   baca .logk/.bin/.csv\n"
        .ascii "  lk lks <newest|oldest> [periode] [filter...]     cari di semua log (lksn/lkso)\n"
        .ascii "  lk lkset taxonomy k=\"V\"      tambah/ubah taxonomy di lk.conf\n"
        .ascii "  lk lkloader <list|refresh|modul true|false|check>   kelola modul\n"
        .ascii "  lk lkc <file>           baca satu file log tertentu\n"
        .ascii "  lk lkconvert <logk|csv|md|lkcrypt> <csv|md|tsv|logk|lkcrypt> <file|dir> [-d DIR] [-n]\n"
        .ascii "  lk lkmerge <file|dir>... [-d OUT.logk] | -h|-t|-m|-y|-a [logk|csv|md|all]   gabung jadi satu .logk\n"
        .ascii "  lk lkstat [YYYY|YYYYMM|YYYYMMDD]   analitik semua log (kata, hari aktif, jam puncak, top tag/context)\n"
        .ascii "  lk lke <conf|taxonomy|FILE>  edit lk.conf / taxonomy.conf / any .logk (mis. /srv/logk/LOGK-v4.3/unified.logk), .csv, .md, .tsv\n"
        .ascii "  lk lkcrypt <enc|dec|stream|selftest> ...   .lkcrypt (ChaCha20-Poly1305 + Argon2id)\n"
        .ascii "  clear                   bersihkan layar (+ banner bila LK_KEEP_BANNER)\n"
        .ascii "  lk <perintah...>        jalankan perintah/alias Linux dan catat sbg \"bash\"\n"
        .ascii "  <teks biasa>            kata pertama bukan perintah => hanya dicatat sbg catatan\n"
        .ascii "  lk --version            versi + modul aktif + format LOGK/SD\n"
        .ascii "config: ~/.config/logklerk/lk.conf (default LK_DEFAULT_EXTENSION=\"logk\")\n"
        .ascii "format: LK_LOGK_VERSION=\"4\" menulis LOGK v4 (default \"2\"); baca v1-v4\n"
        .ascii "file:   LK_CREATION_STYLE=\"session|hourly|daily|monthly|yearly|unified\"  LK_MERGE_NAME=\"merged\"\n"
        .equ m_usage_len, . - m_usage
s_verlogk:
        .ascii "logk: baca v1-v4, tulis v2 (default) atau v4 (LK_LOGK_VERSION=\"4\"); SD rev 1, h64 "
        .equ s_verlogk_len, . - s_verlogk
m_nohome:   .ascii "lk: variabel HOME tidak ada\n"
        .equ m_nohome_len, . - m_nohome
m_noact:    .ascii "lk: key dikenal tapi teks kosong. Pakai: lk <key> <teks>\n"
        .equ m_noact_len, . - m_noact
m_dirlong:  .ascii "lk: path terlalu panjang\n"
        .equ m_dirlong_len, . - m_dirlong
m_dirrel:   .ascii "lk: LK_DIR harus path absolut (boleh diawali $HOME atau ~)\n"
        .equ m_dirrel_len, . - m_dirrel
m_open:     .ascii "lk: gagal membuka/membuat file log (cek LK_DIR, LK_NAME_FORMAT & izin)\n"
        .equ m_open_len, . - m_open
m_big:      .ascii "lk: entri log melebihi buffer, tidak ditulis\n"
        .equ m_big_len, . - m_big
m_write:    .ascii "lk: gagal menulis ke file log\n"
        .equ m_write_len, . - m_write
m_trunc:    .ascii "lk: baris terlalu panjang (>2047), dicatat terpotong dan TIDAK dijalankan\n"
        .equ m_trunc_len, . - m_trunc
m_cd:       .ascii "lk: cd: gagal pindah direktori\n"
        .equ m_cd_len, . - m_cd
m_fork:     .ascii "lk: fork/wait gagal\n"
        .equ m_fork_len, . - m_fork
m_toomany:  .ascii "lk: terlalu banyak argumen (maks 64)\n"
        .equ m_toomany_len, . - m_toomany
m_lkset_usage:
        .ascii "[!] pakai: lkset taxonomy key=\"Value\"  (key: huruf/angka/_/-, maks 32; value maks 128, tanpa tanda kutip)\n"
        .equ m_lkset_usage_len, . - m_lkset_usage
m_reserved: .ascii "[!] lkset: key itu dicadangkan (lk, lkc, lks, lksn, lkso, lkset, lkloader, clear, cd, exit, quit)\n"
        .equ m_reserved_len, . - m_reserved
m_conf_big: .ascii "[!] lkset: lk.conf terlalu besar\n"
        .equ m_conf_big_len, . - m_conf_big
m_conf_wr:  .ascii "[!] lkset: gagal menulis lk.conf\n"
        .equ m_conf_wr_len, . - m_conf_wr

