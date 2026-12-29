#!/bin/sh
set -eu

ROOT=$(CDPATH= cd -- "$(dirname -- "$0")/../.." && pwd)
LDC=${LDC:-"$ROOT/build/bin/ldc2"}
TMP=${TMPDIR:-/tmp}/dlangplus-dpp-attrs-tests-$$
trap 'rm -rf "$TMP"' EXIT
mkdir -p "$TMP"

(cd "$TMP" && "$LDC" -wi -output-ll -c "$ROOT/tests/dpp_attrs/attrs_ir.d") >"$TMP/attrs.out" 2>&1
LL="$TMP/attrs_ir.ll"
test -f "$LL" || { echo "FAIL attrs: no LLVM IR emitted"; cat "$TMP/attrs.out"; exit 1; }

grep -q 'alwaysinline' "$LL" && grep -q 'define i32 @_D8attrs_ir3addFiiZi' "$LL" || { echo "FAIL inline"; exit 1; }
grep -q 'noinline' "$LL" && grep -q 'define i32 @_D8attrs_ir5noinlFiZi' "$LL" || { echo "FAIL noinline"; exit 1; }
grep -q 'memory(read)' "$LL" && grep -q 'define i32 @_D8attrs_ir8pureReadFKiZi' "$LL" || { echo "FAIL pure"; exit 1; }
grep -q 'memory(none)' "$LL" && grep -q 'define i32 @_D8attrs_ir9pureConstFiZi' "$LL" || { echo "FAIL const"; exit 1; }
grep -q 'nounwind' "$LL" && grep -q 'define i32 @_D8attrs_ir5llvmaFZi' "$LL" || { echo "FAIL llvmattribute"; exit 1; }
grep -q 'llvm.used.*_D8attrs_ir6usedfnFiZi' "$LL" || { echo "FAIL used function"; exit 1; }
grep -q 'llvm.used.*_D8attrs_ir10usedGlobali' "$LL" || { echo "FAIL used variable"; exit 1; }
grep -q 'noalias ptr @_D8attrs_ir7makePtrFPiZQd' "$LL" || { echo "FAIL noalias return"; exit 1; }
grep -q 'ptr nonnull %p_arg' "$LL" || { echo "FAIL nonnull param"; exit 1; }
grep -q 'ptr noalias %q_arg' "$LL" || { echo "FAIL restrict param"; exit 1; }
grep -q 'call void @llvm.assume' "$LL" || { echo "FAIL local nonnull assume"; exit 1; }
grep -q '%attrs_ir.Packed = type <{ i8, i32 }>' "$LL" || { echo "FAIL packed struct"; exit 1; }
grep -q 'define.*setGlobal' "$LL" || { echo "FAIL global helper"; exit 1; }
grep -q 'store i32.*@_D8attrs_ir12moduleGlobali' "$LL" || { echo "FAIL _Global_ assignment"; exit 1; }

"$LDC" -wi -c "$ROOT/tests/dpp_attrs/diag_warning.d" -of="$TMP/diag_warning.o" >"$TMP/diag.out" 2>&1
[ "$(grep -c 'Warning: ignoring return value' "$TMP/diag.out")" -eq 2 ] || {
    echo "FAIL diag warning count"; cat "$TMP/diag.out"; exit 1
}

expect_error() {
    name=$1
    if "$LDC" -c "$ROOT/tests/dpp_attrs/$name.d" -of="$TMP/$name.o" >"$TMP/$name.log" 2>&1; then
        echo "FAIL $name: expected compilation error"; exit 1
    fi
}

expect_error const_impure_error
grep -q 'cannot access mutable static data' "$TMP/const_impure_error.log" || { cat "$TMP/const_impure_error.log"; exit 1; }
if ! "$LDC" -release -c "$ROOT/tests/dpp_attrs/const_impure_error.d" -of="$TMP/const_release.o" >/dev/null 2>&1; then
    echo "FAIL const_impure_error: -release should skip purity check"; exit 1
fi
expect_error noalias_nonpointer_error
expect_error nonnull_nonpointer_error
expect_error inline_conflict_error

echo "PASS D++ attribute tests"
