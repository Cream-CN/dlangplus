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
    expected=$(sed -n 's/^\/\/ EXPECTED_ERROR: //p' "$src")
    log="$TMP/$name.log"

    if "$LDC" -c "$src" -of="$TMP/${name%.d}.o" >"$log" 2>&1; then
        status=0
    else
        status=$?
    fi

    if [ -n "$expected" ]; then
        if [ "$status" -eq 0 ]; then
            echo "FAIL $name: expected compilation to fail"
            fail=1
        elif ! grep -F -- "$expected" "$log" >/dev/null; then
            echo "FAIL $name: missing expected error: $expected"
            cat "$log"
            fail=1
        else
            echo "PASS $name (expected error)"
        fi
    else
        if [ "$status" -ne 0 ]; then
            echo "FAIL $name: compilation failed"
            cat "$log"
            fail=1
        else
            echo "PASS $name"
        fi
    fi
done

exit "$fail"