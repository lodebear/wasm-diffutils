#!/usr/bin/env bash
# Smoke test for the WASI diff and cmp components under the wasmtime CLI.
#
# Runs typical command lines on files in a temporary directory and compares
# the output and the exit status.
#
# Environment:
#   DIFF_WASM  component to test (default: build-wasip2/src/diff)
#   CMP_WASM   component to test (default: build-wasip2/src/cmp)
#   WASMTIME   wasmtime CLI (default: wasmtime on PATH)
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
DIFF_WASM="$(realpath "${DIFF_WASM:-$ROOT/build-wasip2/src/diff}")"
CMP_WASM="$(realpath "${CMP_WASM:-$ROOT/build-wasip2/src/cmp}")"
WASMTIME="${WASMTIME:-wasmtime}"

command -v "$WASMTIME" >/dev/null || { echo "Missing $WASMTIME"; exit 1; }
for wasm in "$DIFF_WASM" "$CMP_WASM"; do
  [[ -f "$wasm" ]] || { echo "Missing $wasm; run ./build-diffutils-wasi.sh"; exit 1; }
done

T="$(mktemp -d)"
trap 'rm -rf "$T"' EXIT
mkdir "$T/work"
cd "$T/work"

failures=0
pass() { echo "PASS $*"; }
fail() { echo "FAIL $*"; failures=$((failures + 1)); }

# The time limit turns a hang into a failed check. /dev is for /dev/null.
wasm() { timeout 60 "$WASMTIME" run --dir . --dir /dev --env TZ=UTC0 "$@"; }
diff_wasm() { wasm "$DIFF_WASM" "$@"; }
cmp_wasm() { wasm "$CMP_WASM" "$@"; }

# same NAME ACTUAL EXPECTED
same() {
  if [[ "$2" == "$3" ]]; then pass "$1"; else fail "$1: got '$2', want '$3'"; fi
}

# check NAME STATUS OUTPUT PROGRAM ARGUMENT... : run diff_wasm or cmp_wasm and
# compare status and stdout. The error output stays in $T/err.
check() {
  local name="$1" want="status $2: $3" status=0 out
  shift 3
  out="$("$@" 2>"$T/err")" || status=$?
  same "$name" "status $status: $out" "$want"
}

printf 'one\ntwo\nthree\nfour\n' >old.txt
printf 'one\nTWO\nthree\nfour\nfive\n' >new.txt
cp old.txt copy.txt
touch -d '2026-01-02 03:04:05.678901234 UTC' old.txt
touch -d '2026-02-03 04:05:06 UTC' new.txt
normal=$'2c2\n< two\n---\n> TWO\n4a5\n> five'
hunk=$'@@ -1,4 +1,5 @@\n one\n-two\n+TWO\n three\n four\n+five'

check "different files" 1 "$normal" diff_wasm old.txt new.txt
check "equal files" 0 "" diff_wasm old.txt copy.txt
check "one file twice" 0 "" diff_wasm old.txt old.txt
check "unified format with time stamps" 1 "--- old.txt	2026-01-02 03:04:05.678901234 +0000
+++ new.txt	2026-02-03 04:05:06.000000000 +0000
$hunk" diff_wasm -u old.txt new.txt
check "labels" 1 $'--- a/x\n+++ b/x\n'"$hunk" diff_wasm -u --label a/x --label b/x old.txt new.txt
check "short report" 1 "Files old.txt and new.txt differ" diff_wasm -q old.txt new.txt
check "report of equal files" 0 "Files old.txt and copy.txt are identical" diff_wasm -s old.txt copy.txt
check "case" 1 $'4a5\n> five' diff_wasm -i old.txt new.txt
check "no colour without a terminal" 1 "$normal" diff_wasm --color=auto old.txt new.txt
check "colour on request" 1 $'\e[36m4a5\e[0m\n\e[32m> five\e[0m' \
  diff_wasm -i --color=always old.txt new.txt
check "null device as the old file" 1 $'--- /dev/null\n+++ b/copy.txt\n@@ -0,0 +1,4 @@\n+one\n+two\n+three\n+four' \
  diff_wasm -u --label /dev/null --label b/copy.txt /dev/null copy.txt
version="$(diff_wasm --version)"
same "release number" "${version%%$'\n'*}" "diff (GNU diffutils) 3.12"

# White space, blank lines, ignored lines, line ends and a missing last newline.
printf 'a  b\n\n# 1\n' >w1.txt
printf 'a b\n# 2\n' >w2.txt
printf 'ab\n# 2\n' >w3.txt
check "amount of white space" 0 "" diff_wasm -b -B -I '^#' w1.txt w2.txt
check "all white space" 0 "" diff_wasm -w -B -I '^#' w1.txt w3.txt
check "white space that counts" 1 $'1,3c1,2\n< a  b\n< \n< # 1\n---\n> ab\n> # 2' diff_wasm -b w1.txt w3.txt
printf 'one\r\ntwo\r\n' >crlf.txt
printf 'one\ntwo\n' >lf.txt
printf 'one\nTWO\n' >upper.txt
printf 'one\nTWO' >nonl.txt
check "carriage returns" 0 "" diff_wasm --strip-trailing-cr crlf.txt lf.txt
check "missing last newline" 1 $'2c2\n< two\n---\n> TWO\n\\ No newline at end of file' diff_wasm lf.txt nonl.txt
check "side by side" 1 $'one\t\tone\ntwo\t      |\tTWO' diff_wasm -y -W 30 lf.txt upper.txt

# Standard input, binary data and two 5 MB files.
status=0
out="$(printf 'one\n' | diff_wasm - lf.txt)" || status=$?
same "standard input" "status $status: $out" $'status 1: 1a2\n> two'
printf 'a\0b\1' >one.bin
printf 'a\0c\1' >two.bin
check "binary files" 1 "Binary files one.bin and two.bin differ" diff_wasm one.bin two.bin
seq 700000 >big1.txt
sed -e '350000s/$/ changed/' -e '699999d' big1.txt >big2.txt
check "5 MB files" 1 $'350000c350000\n< 350000\n---\n> 350000 changed\n699999d699998\n< 699999' \
  diff_wasm big1.txt big2.txt

# Directories.
mkdir -p d1/sub d2/sub
printf 'x\n' >d1/sub/f
printf 'y\n' >d2/sub/f
printf 'l\n' >d1/left
printf '1\n' >d1/x.o
printf '2\n' >d2/x.o
check "directories" 1 $'Only in d1: left\nFiles d1/sub/f and d2/sub/f differ' diff_wasm -rq -x '*.o' d1 d2
check "new files" 1 $'diff -rN -x \'*.o\' d1/left d2/left\n1d0\n< l\ndiff -rN -x \'*.o\' d1/sub/f d2/sub/f\n1c1\n< x\n---\n> y' \
  diff_wasm -rN -x '*.o' d1 d2

# Errors: the message starts with the program name.
check "missing file" 2 "" diff_wasm old.txt missing.txt
same "missing file message" "$(cat "$T/err")" "diff: missing.txt: No such file or directory"
check "pagination" 2 "" diff_wasm -l old.txt new.txt
same "pagination message" "$(head -1 "$T/err")" "diff: pagination not supported on this host"

# cmp
check "cmp different files" 1 "old.txt new.txt differ: char 5, line 2" cmp_wasm old.txt new.txt
check "cmp equal files" 0 "" cmp_wasm old.txt copy.txt
check "cmp without output" 1 "" cmp_wasm -s old.txt new.txt
check "cmp first bytes" 0 "" cmp_wasm -n 4 old.txt new.txt
check "cmp list of bytes" 1 "3 142 143" cmp_wasm -l one.bin two.bin
check "cmp with the bytes" 1 "one.bin two.bin differ: byte 3, line 1 is 142 b 143 c" cmp_wasm -b one.bin two.bin
check "cmp missing file" 2 "" cmp_wasm old.txt missing.txt
same "cmp missing file message" "$(cat "$T/err")" "cmp: missing.txt: No such file or directory"
status=0
out="$(cmp_wasm - lf.txt <crlf.txt)" || status=$?
same "cmp standard input" "status $status: $out" "status 1: - lf.txt differ: char 4, line 1"

if [[ $failures -ne 0 ]]; then
  echo "$failures check(s) failed"
  exit 1
fi
echo "All checks passed"
