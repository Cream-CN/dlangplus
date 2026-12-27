#!/bin/sh
set -eu

ROOT=$(CDPATH= cd -- "$(dirname -- "$0")/../.." && pwd)
LDC=${LDC:-"$ROOT/build/bin/ldc2"}
TMP=${TMPDIR:-/tmp}/dlangplus-stdcpp-tests-$$
trap 'rm -rf "$TMP"' EXIT
mkdir -p "$TMP"

if [ -z "${CXX:-}" ]; then
    if command -v clang++ >/dev/null 2>&1; then
        CXX=clang++
    else
        CXX=g++
    fi
fi
if [ -z "${CC:-}" ]; then
    if command -v clang >/dev/null 2>&1; then
        CC=clang
    else
        CC=gcc
    fi
fi

# Build the native C++ engine used by std.sympy4dpp (Clang preferred).
SYMPY_LIB=$TMP/sp4lib
mkdir -p "$SYMPY_LIB"
"$CXX" -std=c++17 -O2 -fPIC -I"$ROOT/runtime/phobos/etc/sympy4dpp" \
    -c "$ROOT/runtime/phobos/etc/sympy4dpp/sympy4dpp.cpp" \
    -o "$TMP/sympy4dpp.o"
"$CXX" -std=c++17 -O2 -fPIC -I"$ROOT/runtime/phobos/etc/sympy4dpp" \
    -c "$ROOT/runtime/phobos/etc/sympy4dpp/sympy4dpp_c.cpp" \
    -o "$TMP/sympy4dpp_c.o"
ar rcs "$SYMPY_LIB/libsympy4dpp.a" "$TMP/sympy4dpp.o" "$TMP/sympy4dpp_c.o"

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
        if grep -q "${label}_ALL_OK\|SYMPY4DPP_ALL_OK\|BLAS4DPP_ALL_OK\|REALINF_ALL_OK\|BIGINT4DPP_ALL_OK" "$log"; then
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
run_case BLAS4DPP "$ROOT/tests/stdcpp/blas4dpp.d" \
    "$ROOT/runtime/phobos/std/blas4dpp.d"

echo "$count test suites"
exit "$fail"
