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


(cd "$TMP" && "$LDC" -output-ll -c "$ROOT/tests/dpp_attrs/global_binding.d") >"$TMP/gb.out" 2>&1
GB="$TMP/global_binding.ll"
test -f "$GB" || { cat "$TMP/gb.out"; exit 1; }
test "$(grep -c 'store i32 9, ptr @_D14global_binding1gi' "$GB")" -eq 1 || { echo "FAIL global shadow"; cat "$GB" | grep 'store i32'; exit 1; }
test "$(grep -c 'store i32 11, ptr @_D14global_binding1gi' "$GB")" -eq 1 || { echo "FAIL global template"; exit 1; }
if grep -q 'store i32 9, ptr %g' "$GB" || grep -q 'store i32 11, ptr %g' "$GB"; then
    echo "FAIL global local store"; exit 1
fi

(cd "$TMP" && "$LDC" -wi -output-ll -c "$ROOT/tests/dpp_attrs/attrs_more.d") >"$TMP/more.out" 2>&1
MORE="$TMP/attrs_more.ll"
test -f "$MORE" || { cat "$TMP/more.out"; exit 1; }
grep -q 'load ptr, ptr @_D10attrs_more2gpPi.*!nonnull' "$MORE" || { echo "FAIL global nonnull metadata"; exit 1; }
test "$(grep -c 'separate_storage' "$MORE")" -ge 6 || { echo "FAIL restrict separate_storage"; exit 1; }
test "$(grep -c 'Warning: ignoring value of type' "$TMP/more.out")" -eq 3 || { echo "FAIL type nodiscard count"; cat "$TMP/more.out"; exit 1; }
grep -q 'marked `nodiscard`: why' "$TMP/more.out" || { echo "FAIL type nodiscard reason"; cat "$TMP/more.out"; exit 1; }

(cd "$TMP" && "$LDC" -wi -output-ll -c "$ROOT/tests/dpp_attrs/attrs_spoof.d") >"$TMP/spoof.out" 2>&1
SPOOF="$TMP/attrs_spoof.ll"
test -f "$SPOOF" || { cat "$TMP/spoof.out"; exit 1; }
if grep -q 'alwaysinline' "$SPOOF"; then echo "FAIL spoof alwaysinline"; exit 1; fi
grep -q 'marked `_Dlangplus_noDiscard_`: reason with' "$TMP/spoof.out" || { echo "FAIL marker separator/raw name"; cat "$TMP/spoof.out"; exit 1; }

(cd "$TMP" && "$LDC" -output-ll -c "$ROOT/tests/dpp_attrs/llvmattr_valid.d") >"$TMP/lav.out" 2>&1
LAV="$TMP/llvmattr_valid.ll"
test -f "$LAV" || { cat "$TMP/lav.out"; exit 1; }
grep -q 'nounwind memory(none)' "$LAV" || { echo "FAIL llvmattr fn attrs"; exit 1; }
grep -q '"target-cpu"="skylake"' "$LAV" || { echo "FAIL llvmattr target-cpu"; exit 1; }
grep -q 'ptr nonnull align 16 %p_arg' "$LAV" || { echo "FAIL llvmattr param attrs"; exit 1; }

expect_error llvmattr_unknown_error
grep -q 'unknown LLVM attribute' "$TMP/llvmattr_unknown_error.log" || { cat "$TMP/llvmattr_unknown_error.log"; exit 1; }
expect_error llvmattr_location_error
grep -q 'not valid on parameters' "$TMP/llvmattr_location_error.log" || { cat "$TMP/llvmattr_location_error.log"; exit 1; }
expect_error llvmattr_align_error
grep -q 'positive power-of-two' "$TMP/llvmattr_align_error.log" || { cat "$TMP/llvmattr_align_error.log"; exit 1; }
expect_error llvmattr_memory_error
grep -q 'invalid `memory` value' "$TMP/llvmattr_memory_error.log" || { cat "$TMP/llvmattr_memory_error.log"; exit 1; }
expect_error global_missing_error
grep -q 'does not name a module-level variable' "$TMP/global_missing_error.log" || { cat "$TMP/global_missing_error.log"; exit 1; }

echo "PASS D++ attribute tests"
