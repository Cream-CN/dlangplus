#!/bin/sh
set -eu

ROOT=$(CDPATH= cd -- "$(dirname -- "$0")/../.." && pwd)
LDC=${LDC:-"$ROOT/build/bin/ldc2"}
LDC_FLAGS=${LDC_FLAGS:-}
TMP=${TMPDIR:-/tmp}/dlangplus-mixed-tests-$$
trap 'rm -rf "$TMP"' EXIT
mkdir -p "$TMP"

if [ -z "${CXX:-}" ]; then
    if command -v clang++ >/dev/null 2>&1; then
        CXX=clang++
    else
        CXX=g++
    fi
fi

SYMPY_LIB=$TMP/sp4lib
mkdir -p "$SYMPY_LIB"
"$CXX" -std=c++17 -O2 -fPIC -I"$ROOT/runtime/phobos/etc/sympy4dpp" \
    -c "$ROOT/runtime/phobos/etc/sympy4dpp/sympy4dpp.cpp" \
    -o "$TMP/sympy4dpp.o"
"$CXX" -std=c++17 -O2 -fPIC -I"$ROOT/runtime/phobos/etc/sympy4dpp" \
    -c "$ROOT/runtime/phobos/etc/sympy4dpp/sympy4dpp_c.cpp" \
    -o "$TMP/sympy4dpp_c.o"
ar rcs "$SYMPY_LIB/libsympy4dpp.a" "$TMP/sympy4dpp.o" "$TMP/sympy4dpp_c.o"

