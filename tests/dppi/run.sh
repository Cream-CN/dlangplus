#!/bin/sh
set -eu

ROOT=$(CDPATH= cd -- "$(dirname -- "$0")/../.." && pwd)
LDC=${LDC:-"$ROOT/build/bin/ldc2"}
TMP=${TMPDIR:-/tmp}/dlangplus-dppi-tests-$$
trap 'rm -rf "$TMP"' EXIT
mkdir -p "$TMP"

fail=0
count=0

check_ok() {
    label=$1
    shift
    log="$TMP/$label.log"
    count=$((count + 1))
    if "$@" >"$log" 2>&1; then
        echo "PASS $label"
    else
        echo "FAIL $label: expected success"
        cat "$log"
        fail=1
    fi
}

check_fail() {
    label=$1
    pattern=$2
    shift 2
    log="$TMP/$label.log"
    count=$((count + 1))
    if "$@" >"$log" 2>&1; then
        echo "FAIL $label: expected failure"
        fail=1
    elif ! grep -F -- "$pattern" "$log" >/dev/null; then
        echo "FAIL $label: missing expected diagnostic: $pattern"
        cat "$log"
        fail=1
    else
        echo "PASS $label"
    fi
}

mkdir -p "$TMP/gen" "$TMP/use"
cat > "$TMP/gen/foo.d" <<'D'
module foo;
int add(int a, int b) { return a + b; }
struct Point { int x; int y; }
D
(cd "$TMP/gen" && "$LDC" --dppi -c -o- foo.d) >"$TMP/gen.log" 2>&1 || { cat "$TMP/gen.log"; fail=1; }
count=$((count + 1))
if [ -f "$TMP/gen/foo.dppi" ] && grep -F 'int add(int a, int b);' "$TMP/gen/foo.dppi" >/dev/null; then
    echo "PASS generate_dppi"
else
    echo "FAIL generate_dppi: .dppi was not generated"
    cat "$TMP/gen.log" 2>/dev/null || true
    fail=1
fi


if [ "$fail" -ne 0 ]; then
    echo "$count tests: FAILED"
    exit 1
fi
echo "$count tests: PASSED"
