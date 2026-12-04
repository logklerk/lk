#!/bin/sh
# Full test run: build, then differential tests of the assembly against the Python oracle.
set -e
here=$(cd "$(dirname "$0")/.." && pwd); b=/tmp/lk_build
"$here/tools/build.sh" $b >/dev/null
cd "$here"
python3 tools/test_core.py   $b/t_v4
for s in 11 21 22 23; do python3 tools/test_walk.py $b/t_v4 $s | tail -1; done
python3 tools/test_writer.py $b/t_w
python3 tools/test_e2e.py    $b/lk
python3 tools/test_crypto.py $b/t_crypto
python3 tools/test_style.py  $b/lk | tail -1
python3 tools/test_v03.py    $b/lk | tail -1
python3 tools/test_entropy.py $b/lk
