#!/bin/sh
set -eu

ROOT=$(CDPATH= cd -- "$(dirname -- "$0")/../.." && pwd)
LDC=${LDC:-"$ROOT/build/bin/ldc2"}
TMP=${TMPDIR:-/tmp}/dlangplus-stdcpp-tests-$$
trap 'rm -rf "$TMP"' EXIT
mkdir -p "$TMP"

fail=0
count=0

run_case() {
    label=$1
    shift
    count=$((count + 1))
    src=$1
    out=$TMP/$label
    shift
    log=$TMP/$label.log
    if "$LDC" -I="$ROOT/runtime/phobos" "$@" "$src" -of="$out" >"$log" 2>&1 && "$out" >>"$log" 2>&1; then
        if grep -q "${label}_ALL_OK\|ADVERSARIAL_ALL_OK\|SYMPY4DPP_ALL_OK\|BLAS4DPP_ALL_OK\|REALINF_ALL_OK\|REALINF_TRANSCENDENTAL_ALL_OK\|BIGINT4DPP_ALL_OK" "$log"; then
            echo "PASS $label"
        else
            echo "PASS $label (exit 0)"
        fi
    else
        echo "FAIL $label"
        cat "$log"
        fail=1
    fi
}

run_case BIGINT4DPP "$ROOT/tests/stdcpp/bigint4dpp.d" \
    "$ROOT/runtime/phobos/std/bigint4dpp.d"
run_case REALINF "$ROOT/tests/stdcpp/realinf.d" \
    "$ROOT/runtime/phobos/std/bigint4dpp.d" \
    "$ROOT/runtime/phobos/std/realinf.d"
run_case REALINF_TRANSCENDENTAL "$ROOT/tests/stdcpp/realinf_transcendental.d" \
    "$ROOT/runtime/phobos/std/bigint4dpp.d" \
    "$ROOT/runtime/phobos/std/realinf.d"
run_case BLAS4DPP "$ROOT/tests/stdcpp/blas4dpp.d" \
    "$ROOT/runtime/phobos/std/blas4dpp.d"
run_case SYMPY4DPP "$ROOT/tests/stdcpp/sympy4dpp.d" \
    "$ROOT/runtime/phobos/std/sympy4dpp.d" \
    "$ROOT/runtime/phobos/std/bigint4dpp.d" \
    "$ROOT/runtime/phobos/std/realinf.d"
run_case DPP_RESULT "$ROOT/tests/stdcpp/dpp_result.d" \
    "$ROOT/runtime/phobos/std/dpp/result.d"
run_case ADVERSARIAL "$ROOT/tests/stdcpp/adversarial.d" \
    "$ROOT/runtime/phobos/std/bigint4dpp.d" \
    "$ROOT/runtime/phobos/std/realinf.d" \
    "$ROOT/runtime/phobos/std/sympy4dpp.d" \
    "$ROOT/runtime/phobos/std/blas4dpp.d"

echo "$count test suites"
exit "$fail"
