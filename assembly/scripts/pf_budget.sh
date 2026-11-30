#!/bin/sh
# pf_budget.sh ./lk   - fail (exit 1) when startup page faults rise above the last release.
# Budget = scripts/pf_budget.txt (one number: mean faults of `lk lkc` in the last release).
# Uses `perf stat -r 50 -e page-faults:u` when perf exists, else scripts/pfcount.py
# (ru_minflt, user+kernel, so numbers differ between the two methods: keep the budget
# in the unit of the method CI uses).
exe=${1:-./lk}; here=$(dirname "$0")
budget=$(cat "$here/pf_budget.txt")
H=$(mktemp -d); export HOME=$H; trap 'rm -rf "$H"' EXIT
mkdir -p "$H/.local/share/logklerk"; d=$(date +%Y%m%d); f="$H/.local/share/logklerk/$d.csv"
echo "date,tags,context,activity" > "$f"
i=0; while [ $i -lt 20 ]; do printf '%s1200%02d,bash,"echo","echo %d"\n' "$d" $i $i >> "$f"; i=$((i+1)); done
if command -v perf >/dev/null 2>&1; then
    got=$(perf stat -r 50 -x, -e page-faults:u "$exe" lkc 2>&1 >/dev/null | awk -F, '/page-faults/{print $1}')
else
    got=$(python3 "$here/pfcount.py" 50 "$exe" lkc)
fi
echo "page faults: $got (budget $budget)"
awk -v g="$got" -v b="$budget" 'BEGIN{exit !(g+0 <= b+0)}' || { echo "FAIL: page faults rose above the last release" >&2; exit 1; }
