# Fixed strings: command words, probe script, keyword table, bool words.
        .section .rodata
s_lk:           .asciz "lk"
s_lkc:          .asciz "lkc"
s_lks:          .asciz "lks"
s_lksn:         .asciz "lksn"
s_lkso:         .asciz "lkso"
s_lkset:        .asciz "lkset"
s_lkloader:     .asciz "lkloader"
s_clear:        .asciz "clear"
s_cd:           .asciz "cd"
s_exit:         .asciz "exit"
s_quit:         .asciz "quit"
s_taxonomy:     .asciz "taxonomy"
s_commands:     .asciz "commands"
s_lktags:       .asciz "lktags"
s_none:         .asciz "none"
s_bash:         .asciz "bash"
s_empty:        .asciz ""
s_opt_h:        .asciz "-h"
s_opt_help:     .asciz "--help"
s_opt_version:  .asciz "--version"
s_bin_sh:       .asciz "/bin/sh"
s_sh_name:      .asciz "sh"
s_dash_c:       .asciz "-c"
s_exec_arg:     .asciz "exec \"$@\""
s_tz_eq:        .asciz "TZ="
s_zoneinfo:     .asciz "/usr/share/zoneinfo/"
s_localtime:    .asciz "/etc/localtime"
s_dash_i:       .asciz "-i"
s_probe_script:
        .ascii "shopt -s expand_aliases 2>/dev/null\n"
        .ascii "[ -r \"$HOME/.profile\" ] && . \"$HOME/.profile\" >/dev/null 2>&1\n"
        .ascii "unset HISTFILE\n"
        .ascii "w=${1%%[[:space:]|&;<>()]*}\n"
        .ascii "case $w in\n"
        .ascii "\"\") ok=1;;\n"
        .ascii "*=*) ok=1;;\n"
        .ascii "-*) ok=0;;\n"
        .ascii "\"~\"/*) type \"$HOME${w#\\~}\" >/dev/null 2>&1 && ok=1 || ok=0;;\n"
        .ascii "*) type \"$w\" >/dev/null 2>&1 && ok=1 || ok=0;;\n"
        .ascii "esac\n"
        .ascii "echo $ok >&3\n"
        .ascii "exec 3>&-\n"
        .asciz "[ \"$ok\" = 1 ] && eval \"$1\"\n"
s_path_eq:      .asciz "PATH="
s_defpath:      .asciz "/usr/local/bin:/usr/bin:/bin:/run/current-system/sw/bin"

s_reserved:     .asciz "lk"
                .asciz "lkc"
                .asciz "lks"
                .asciz "lksn"
                .asciz "lkso"
                .asciz "lkset"
                .asciz "lkloader"
                .asciz "lkconvert"
                .asciz "lkmerge"
                .asciz "lke"
                .asciz "lkcrypt"
                .asciz "lkstat"
                .asciz "clear"
                .asciz "cd"
                .asciz "exit"
                .asciz "quit"
                .asciz ""

kw_tab:
        .long s_lkc,      3
        .long s_lkset,    4
        .long s_lks,      8
        .long s_lksn,     9
        .long s_lkso,     10
        .long s_clear,    11
        .long s_lkloader, 12
        .long s_lkconvert, 13
        .long s_lkmerge,  14
        .long s_lke,      15
        .long s_lkcrypt,  16
        .long s_lkstat,   17
        .long 0

s_off_false:    .asciz "false"
s_off_zero:     .asciz "0"
s_off_no:       .asciz "no"
s_off_off:      .asciz "off"
s_on_true:      .asciz "true"
s_on_one:       .asciz "1"
s_on_yes:       .asciz "yes"
s_on_on:        .asciz "on"

