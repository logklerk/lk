#!/usr/bin/env bash
set -euo pipefail

BIN="${1:-./lk}"
if [[ ! -x "$BIN" ]]; then
    echo "FAIL: Binary '$BIN' not found or not executable"
    exit 1
fi

TEST_DIR=$(mktemp -d)
trap 'rm -rf "$TEST_DIR"' EXIT

mkdir -p "$TEST_DIR/.config/logklerk" "$TEST_DIR/logs"
cat << EOF > "$TEST_DIR/.config/logklerk/lk.conf"
[settings]
LK_DIR="$TEST_DIR/logs"
EOF

# Helper to assert binary exited cleanly (no SIGSEGV/SIGABRT/etc., exit code < 128)
assert_no_crash() {
    local rc=$1
    local label=$2
    if [[ "$rc" -ge 128 ]]; then
        echo "FAIL: $label crashed with signal $((rc - 128)) (exit code $rc)"
        exit 1
    fi
}

echo "=== 1. Check ELF Hardening (W^X & NX Stack) ==="
readelf -lW "$BIN" | grep -q "GNU_STACK.*RW " || { echo "FAIL: Stack executable!"; exit 1; }
echo "PASS: Stack non-executable (NX)"

echo "=== 2. Read Fragmentation & Binary .logk Storage Test ==="
HOME="$TEST_DIR" timeout 5 python3 -c '
import sys, time
for ch in "echo tes_ok #ci_frag\n":
    sys.stdout.write(ch)
    sys.stdout.flush()
    time.sleep(0.005)
' | HOME="$TEST_DIR" "$BIN" > /dev/null

LOGK_FILE=$(find "$TEST_DIR/logs" -maxdepth 1 -name "*.logk" | head -n 1)
if [[ -z "$LOGK_FILE" || ! -s "$LOGK_FILE" ]]; then
    echo "FAIL: No non-empty .logk file generated in $TEST_DIR/logs"
    exit 1
fi

# Verify LOGKLERK binary header (v2: \x02 or v3: \x03)
FMT_VER=$(python3 -c '
import sys
with open(sys.argv[1], "rb") as f:
    hdr = f.read(9)
assert hdr in (b"LOGKLERK\x02", b"LOGKLERK\x03"), f"Unexpected header: {hdr!r}"
print(f"v{hdr[8]}")
' "$LOGK_FILE") || { echo "FAIL: Invalid .logk binary header"; exit 1; }
echo "PASS: Read fragmentation & .logk ($FMT_VER) binary header verified"

echo "=== 3. lkc & lks Module Decode / Filter Integrity ==="
printf 'true # alpha_task\nfalse # beta_task\n' | HOME="$TEST_DIR" timeout 5 "$BIN" > /dev/null

LKC_OUT=$(printf 'lkc -csv\n' | HOME="$TEST_DIR" timeout 5 "$BIN" 2>&1 || true)
echo "$LKC_OUT" | grep -q "echo tes_ok" || { echo "FAIL: lkc -csv did not decode 'echo tes_ok'"; exit 1; }
echo "$LKC_OUT" | grep -q "alpha_task" || { echo "FAIL: lkc -csv did not decode 'alpha_task'"; exit 1; }

LKS_OUT=$(printf 'lks beta_task\n' | HOME="$TEST_DIR" timeout 5 "$BIN" 2>&1 || true)
echo "$LKS_OUT" | grep -q "beta_task" || { echo "FAIL: lks search failed for 'beta_task'"; exit 1; }
echo "PASS: lkc (-csv) and lks module decoding passed"

echo "=== 4. Line Length & Payload Boundary Fuzzing ==="
set +e
HOME="$TEST_DIR" timeout 5 python3 -c '
import random, string
safe_chars = string.ascii_letters + string.digits + ".,-_/:() "
for size in [10, 500, 2046, 2047, 2048, 4095, 4096, 8192]:
    payload = "".join(random.choice(safe_chars) for _ in range(size))
    print("true # " + payload)
' | HOME="$TEST_DIR" "$BIN" > /dev/null
RC=$?
set -e
assert_no_crash "$RC" "Buffer boundary fuzzing (10..8192 bytes)"
echo "PASS: Buffer boundary fuzzing (10..8192 bytes) completed without crash"

echo "=== 5. Binary Null-Byte, Escape Char & Non-UTF8 Fuzzing ==="
set +e
HOME="$TEST_DIR" timeout 5 python3 -c '
import os, sys
for size in [1, 64, 2048, 4096]:
    sys.stdout.buffer.write(b"true # " + os.urandom(size) + b"\n")
' | HOME="$TEST_DIR" "$BIN" > /dev/null
RC=$?
set -e
assert_no_crash "$RC" "Binary & null-byte fuzzing"
echo "PASS: Random binary & null-byte safe"

echo "=== 6. Oversized Config File Fuzzing (>16KB) ==="
python3 -c '
import os
with open("'"$TEST_DIR"'/.config/logklerk/lk.conf", "wb") as f:
    f.write(b"[settings]\nLK_DIR=\"'"$TEST_DIR"'/logs\"\n" + os.urandom(17000))
'
set +e
HOME="$TEST_DIR" timeout 5 "$BIN" < /dev/null > /dev/null
RC=$?
set -e
assert_no_crash "$RC" "Oversized config parser (>16KB)"
echo "PASS: Config parser >16KB safe"

echo "=== ALL TESTS PASSED! ==="
