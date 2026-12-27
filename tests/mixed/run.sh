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

log=$TMP/mixed.log
out=$TMP/mixed_app

if "$LDC" $LDC_FLAGS --dpp-mixed \
    -I="$ROOT/tests/mixed" \
    -I="$ROOT/runtime/phobos/etc/sympy4dpp" \
    -L=-L"$SYMPY_LIB" -L=-lsympy4dpp \
    "$ROOT/tests/mixed/mixed_main.d" \
    "$ROOT/tests/mixed/helper.c" \
    "$ROOT/tests/mixed/helper.cpp" \
    "$ROOT/tests/mixed/sympy_wrap.cpp" \
    -of="$out" >"$log" 2>&1 && "$out" >>"$log" 2>&1 &&
   grep -q "MIXED_ALL_OK" "$log"; then
    echo "PASS MIXED"
else
    echo "FAIL MIXED"
    cat "$log"
    exit 1
fi

# A C++ compile error must surface as a non-zero driver exit.
cat >"$TMP/broken.cpp" <<'CPP'
int broken( { return 0; }
CPP
if "$LDC" $LDC_FLAGS --dpp-mixed "$ROOT/tests/mixed/mixed_main.d" "$TMP/broken.cpp" \
        -of="$TMP/broken_app" >"$TMP/broken.log" 2>&1; then
    echo "FAIL MIXED_ERROR (expected failure)"
    cat "$TMP/broken.log"
    exit 1
else
    echo "PASS MIXED_ERROR"
fi