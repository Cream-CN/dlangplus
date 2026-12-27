#!/bin/sh
set -eu

ROOT=$(CDPATH= cd -- "$(dirname -- "$0")/../.." && pwd)
LDC=${LDC:-"$ROOT/build/bin/ldc2"}
TMP=${TMPDIR:-/tmp}/dlangplus-dpp-tests-$$
trap 'rm -rf "$TMP"' EXIT
mkdir -p "$TMP"

fail=0

for src in "$ROOT"/tests/dpp/*.d; do
    name=$(basename "$src")
    expected_error=$(sed -n 's/^\/\/ EXPECTED_ERROR: //p' "$src")
    expected_warning=$(sed -n 's/^\/\/ EXPECTED_WARNING: //p' "$src")
    expected_no_warning=$(sed -n 's/^\/\/ EXPECTED_NO_WARNING: //p' "$src")
    flags=$(sed -n 's/^\/\/ FLAGS: //p' "$src")
    log="$TMP/$name.log"

    if "$LDC" $flags -I="$ROOT/tests/dpp/imports" -c "$src" -of="$TMP/${name%.d}.o" >"$log" 2>&1; then
        status=0
    else
        status=$?
    fi

    if [ -n "$expected_error" ]; then
        if [ "$status" -eq 0 ]; then
            echo "FAIL $name: expected compilation to fail"
            fail=1
        elif ! grep -F -- "$expected_error" "$log" >/dev/null; then
            echo "FAIL $name: missing expected error: $expected_error"
            cat "$log"
            fail=1
        else
            echo "PASS $name (expected error)"
        fi
    elif [ -n "$expected_warning" ]; then
        if [ "$status" -ne 0 ]; then
            echo "FAIL $name: compilation failed"
            cat "$log"
            fail=1
        elif ! grep -F -- "$expected_warning" "$log" >/dev/null; then
            echo "FAIL $name: missing expected warning: $expected_warning"
            cat "$log"
            fail=1
        else
            echo "PASS $name (expected warning)"
        fi
    else
        if [ "$status" -ne 0 ]; then
            echo "FAIL $name: compilation failed"
            cat "$log"
            fail=1
        elif [ -n "$expected_no_warning" ] && grep -F -- "$expected_no_warning" "$log" >/dev/null; then
            echo "FAIL $name: unexpected warning: $expected_no_warning"
            cat "$log"
            fail=1
        else
            echo "PASS $name"
        fi
    fi
done

exit "$fail"