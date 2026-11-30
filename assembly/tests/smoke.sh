#!/bin/sh
# smoke.sh ./lk : functional checks of the v0.0.6 features (isolated $HOME)
exe=${1:-./lk}; H=$(mktemp -d); export HOME=$H; trap 'rm -rf "$H"' EXIT
ok=0; bad=0
t() { if [ "$2" = "$3" ]; then ok=$((ok+1)); else bad=$((bad+1)); echo "FAIL: $1 (got '$3', want '$2')"; fi; }
$exe gg hello >/dev/null; f=$(ls $H/.local/share/logklerk/*.csv)
t "stamp is 14 digits" 14 "$(sed -n 2p $f | cut -d, -f1 | tr -d '\n' | wc -c)"
t "stamp all digits"   1  "$(sed -n 2p $f | cut -d, -f1 | grep -Ecx '[0-9]{14}')"
t "lkc line numbers"   "     2 " "$($exe lkc | sed -n 3p | cut -c1-7)"
t "version"            "LogKlerk asm v0.0.6" "$($exe --version | head -1)"
t "check default"      true  "$($exe lkloader lkc check)"
$exe lkloader lks false >/dev/null
t "check false"        false "$($exe lkloader lks check)"
$exe lks x >/dev/null 2>&1; t "disabled module exit" 1 $?
$exe lkloader lks true >/dev/null; t "re-enabled" true "$($exe lkloader lks check)"
$exe lkloader lkloader false >/dev/null 2>&1; t "core protected exit" 2 $?
$exe lkloader nope check >/dev/null 2>&1;     t "unknown module exit" 2 $?
n=$(grep -c LK_LOADER_LKS $H/.config/logklerk/lk.conf); t "single key line" 1 $n
t "version lists modules" "modules: lkc lkloader lks" "$($exe --version | sed -n 2p)"
t "no escape codes when piped" 0 "$($exe clear | od -c | grep -c 033)"
echo "smoke: $ok ok, $bad failed"; [ $bad = 0 ]
