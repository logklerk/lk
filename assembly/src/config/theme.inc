# Colours: names accepted in lk.conf, ANSI SGR codes, default per column.
        .section .rodata
s_reset:        .asciz "\033[0m"
s_dim:          .asciz "\033[2m"
cn_grey:        .asciz "grey"
cn_red:         .asciz "red"
cn_green:       .asciz "green"
cn_yellow:      .asciz "yellow"
cn_blue:        .asciz "blue"
cn_magenta:     .asciz "magenta"
cn_cyan:        .asciz "cyan"
cn_white:       .asciz "white"
sg_grey:        .asciz "\033[38;5;250m"
sg_red:         .asciz "\033[31m"
sg_green:       .asciz "\033[32m"
sg_yellow:      .asciz "\033[33m"
sg_blue:        .asciz "\033[34m"
sg_magenta:     .asciz "\033[35m"
sg_cyan:        .asciz "\033[36m"
sg_white:       .asciz "\033[37m"
cn_orange:      .asciz "orange"
cn_purple:      .asciz "purple"
sg_orange:      .asciz "\033[38;5;208m"
sg_purple:      .asciz "\033[38;5;135m"
        .section .data
        .balign 8
color_tab:
        .quad cn_grey,    sg_grey
        .quad cn_red,     sg_red
        .quad cn_green,   sg_green
        .quad cn_yellow,  sg_yellow
        .quad cn_blue,    sg_blue
        .quad cn_magenta, sg_magenta
        .quad cn_cyan,    sg_cyan
        .quad cn_white,   sg_white
        .quad cn_orange,  sg_orange
        .quad cn_purple,  sg_purple
        .quad 0, 0
col_defaults:
        .quad cn_orange, cn_yellow, cn_purple, cn_grey

