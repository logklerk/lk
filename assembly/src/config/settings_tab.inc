# Maps lk.conf keys -> variables (type 0=ptr 1=int 2=bool)
        .section .data
        .balign 8
setting_tab:
        .quad s_k_dir,       0, dir_ptr
        .quad s_k_namefmt,   0, name_fmt_ptr
        .quad s_k_defext,    0, raw_ext_ptr
        .quad s_k_defext_old,0, fmt_ext_ptr
        .quad s_k_tail,      1, tail_lines
        .quad s_k_lksettail, 1, lkset_tail
        .quad s_k_banner,    0, banner_ptr
        .quad s_k_lkslimit,  1, lks_cfg_limit
        .quad s_k_autoclr,   2, cfg_autoclear
        .quad s_k_keepban,   2, cfg_keepban
        .quad s_k_clrscr,    2, cfg_clrscroll
        .quad s_k_dimhist,   2, cfg_dimhist
        .quad s_k_logkver,   1, cfg_logkver
        .quad s_k_lknum,     2, cfg_lknum
        .quad s_k_style,     0, cfg_style_ptr
        .quad s_k_mergename, 0, cfg_merge_ptr
        .quad s_k_cdate,     0, col_ptr
        .quad s_k_ctags,     0, col_ptr+8
        .quad s_k_cctx,      0, col_ptr+16
        .quad s_k_cact,      0, col_ptr+24
        .quad 0

