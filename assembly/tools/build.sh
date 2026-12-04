#!/bin/sh
# Build lk-asm 0.3.0 (no Makefile in the bundle): regenerates the SD tables, assembles, links.
#   tools/build.sh [outdir]      -> outdir/lk (default ./build)
set -e
here=$(cd "$(dirname "$0")/.." && pwd)
out=${1:-$here/build}
mkdir -p "$out"
python3 "$here/tools/gen_sd.py" "$here/src/sd/rev1.tsv" "$here/src/config/sd_rev1.inc"
cd "$here/src"
as -I . -o "$out/lk.o" main.asm
ld -o "$out/lk" "$out/lk.o"
# test harnesses (t_w is built with V4_TEST: injected clock, never part of the release binary)
as -I . -o "$out/t_v4.o" tests/t_v4.asm && ld -o "$out/t_v4" "$out/t_v4.o"
as --defsym V4_TEST=1 -I . -o "$out/t_w.o" tests/t_w.asm && ld -o "$out/t_w" "$out/t_w.o"
as -I . -o "$out/t_crypto.o" tests/t_crypto.asm && ld -o "$out/t_crypto" "$out/t_crypto.o"
echo "built: $out/lk"
