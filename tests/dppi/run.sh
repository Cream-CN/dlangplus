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

rm -f "$TMP/gen/foo.d"
printf 'import foo;\nint main() { return add(1, 2) == 3 ? 0 : 1; }\n' > "$TMP/use/main.d"
check_ok "import_interface_without_source" "$LDC" -I="$TMP/gen" -c "$TMP/use/main.d" -of="$TMP/use/main.o"

printf 'module bad;\nint f() { return 1; }\n' > "$TMP/bad.dppi"
check_fail "reject_function_body" "function body is not allowed in a .dppi interface file" "$LDC" -c "$TMP/bad.dppi" -of="$TMP/bad.o"

printf 'module bad2;\nunittest { assert(1); }\n' > "$TMP/bad2.dppi"
check_fail "reject_unittest" "unittest" "$LDC" -c "$TMP/bad2.dppi" -of="$TMP/bad2.o"

printf 'module bad3;\nstatic this() {}\n' > "$TMP/bad3.dppi"
check_fail "reject_static_ctor" "static constructors/destructors" "$LDC" -c "$TMP/bad3.dppi" -of="$TMP/bad3.o"

mkdir -p "$TMP/pkg/pkg"
printf 'module pkg;\nint g();\n' > "$TMP/pkg/pkg/package.dppi"
printf 'import pkg;\nint h() { return g(); }\n' > "$TMP/pkg/use.d"
check_ok "package_dppi_lookup" "$LDC" -I="$TMP/pkg" -c "$TMP/pkg/use.d" -of="$TMP/pkg/use.o"

mkdir -p "$TMP/legacy"
printf 'module legacy;\nint f() { return 1; }\n' > "$TMP/legacy/legacy.d"
(cd "$TMP/legacy" && "$LDC" -H -c -o- legacy.d) >"$TMP/legacy.log" 2>&1 || { cat "$TMP/legacy.log"; fail=1; }
count=$((count + 1))
if [ -f "$TMP/legacy/legacy.di" ] && [ ! -f "$TMP/legacy/legacy.dppi" ]; then
    echo "PASS legacy_di_output_unchanged"
else
    echo "FAIL legacy_di_output_unchanged"
    fail=1
fi


if [ "$fail" -ne 0 ]; then
    echo "$count tests: FAILED"
    exit 1
fi
echo "$count tests: PASSED"
