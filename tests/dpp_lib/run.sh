#!/bin/sh
set -eu

ROOT=$(CDPATH= cd -- "$(dirname -- "$0")/../.." && pwd)
LDC=${LDC:-"$ROOT/build/bin/ldc2"}
TMP=${TMPDIR:-/tmp}/dlangplus-dpp-lib-tests-$$
trap 'rm -rf "$TMP"' EXIT
mkdir -p "$TMP"
cd "$TMP"

fail=0
count=0

write_manifest() {
    path=$1
    name=$2
    version=$3
    capabilities=$4
    : > "$path"
    printf '%s\n' "name = \"$name\"" >> "$path"
    printf '%s\n' "version = \"$version\"" >> "$path"
    printf '%s\n' 'target = "x86_64-linux"' >> "$path"
    printf '%s\n' "capabilities = $capabilities" >> "$path"
}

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
    needle=$2
    shift 2
    log="$TMP/$label.log"
    count=$((count + 1))
    if "$@" >"$log" 2>&1; then
        echo "FAIL $label: expected failure"
        cat "$log"
        fail=1
    elif ! grep -F -- "$needle" "$log" >/dev/null; then
        echo "FAIL $label: missing expected error: $needle"
        cat "$log"
        fail=1
    else
        echo "PASS $label (expected error)"
    fi
}

cat > main_plain.d <<'D'
module main_plain;
int value() { return 1; }
D

cat > main_usegc.d <<'D'
module main_usegc;
@usegc void allocation() { auto p = new int(1); }
D

cat > main_unsafe_gc.d <<'D'
module main_unsafe_gc;
@unsafe void allocation() { auto p = new int(1); }
D

# 1. Valid top-level manifest.
mkdir -p valid_top
cat > valid_top/dpp.toml <<'T'
name = "demo"
version = "1.0.0"
target = "x86_64-linux"
capabilities = ["no-gc", "needs-io"]
T
check_ok valid_top_manifest_only "$LDC" --dpp-manifest=valid_top/dpp.toml --dpp-manifest-only

# 2. Valid [package] + [dependencies] tables.
mkdir -p valid_tables
cat > valid_tables/dpp.toml <<'T'
[package]
name = "demo_tables"
version = "0.2.0-beta.1+build"
target = "x86_64-linux"
capabilities = []

[dependencies]
foo = "^1.2.0"
bar = ">=2.0.0, <3.0.0"
T
check_ok valid_tables_manifest_only "$LDC" --dpp-manifest=valid_tables/dpp.toml --dpp-manifest-only

# 3. Missing mandatory capabilities field.
mkdir -p missing_caps
write_manifest missing_caps/dpp.toml bad 1.0.0 '[]'
sed -i '/capabilities/d' missing_caps/dpp.toml
check_fail missing_capabilities 'missing required package field `capabilities`' \
    "$LDC" --dpp-manifest=missing_caps/dpp.toml --dpp-manifest-only

# 4. Unknown capability.
mkdir -p unknown_cap
write_manifest unknown_cap/dpp.toml bad 1.0.0 '["no-gc", "bogus"]'
check_fail unknown_capability 'unknown capability `bogus`' \
    "$LDC" --dpp-manifest=unknown_cap/dpp.toml --dpp-manifest-only

# 5. Conflicting capabilities.
mkdir -p conflict_cap
write_manifest conflict_cap/dpp.toml bad 1.0.0 '["no-gc", "needs-usegc"]'
check_fail conflicting_capabilities 'mutually exclusive' \
    "$LDC" --dpp-manifest=conflict_cap/dpp.toml --dpp-manifest-only

# 6. Invalid package version.
mkdir -p bad_version
write_manifest bad_version/dpp.toml bad '1.2' '[]'
check_fail invalid_package_version 'invalid package version `1.2`' \
    "$LDC" --dpp-manifest=bad_version/dpp.toml --dpp-manifest-only

# 7. Invalid dependency requirement.
mkdir -p bad_req
write_manifest bad_req/dpp.toml bad 1.0.0 '[]'
printf '\n[dependencies]\nfoo = ">=not-a-version"\n' >> bad_req/dpp.toml
check_fail invalid_dependency_requirement 'dependency `foo`' \
    "$LDC" --dpp-manifest=bad_req/dpp.toml --dpp-manifest-only

# 8/9. Compiler option compatibility with capability tags.
mkdir -p needs_exc needs_rtti
write_manifest needs_exc/dpp.toml exc 1.0.0 '["needs-exceptions"]'
write_manifest needs_rtti/dpp.toml rtti 1.0.0 '["needs-rtti"]'
check_fail needs_exceptions_with_off 'declares `needs-exceptions`, but exceptions are disabled' \
    "$LDC" -exceptions=off --dpp-manifest=needs_exc/dpp.toml --dpp-manifest-only
check_fail needs_rtti_with_disabled 'declares `needs-rtti`, but RTTI is disabled' \
    "$LDC" -fno-rtti --dpp-manifest=needs_rtti/dpp.toml --dpp-manifest-only

# 10-15. Vendored dependency graph, capability propagation, lockfile and cycles.
mkdir -p vendor_pkg/vendor/foo vendor_pkg/vendor/bar
write_manifest vendor_pkg/dpp.toml root 1.0.0 '["no-gc"]'
printf '\n[dependencies]\nfoo = "^1.2.0"\n' >> vendor_pkg/dpp.toml
write_manifest vendor_pkg/vendor/foo/dpp.toml foo 1.3.0 '["needs-io"]'
printf '\n[dependencies]\nbar = "~2.1.0"\n' >> vendor_pkg/vendor/foo/dpp.toml
write_manifest vendor_pkg/vendor/bar/dpp.toml bar 2.1.4 '["no-gc"]'
check_fail dependency_capability_not_declared 'dependency `foo` declares `needs-io`, but package `root` does not declare it in capabilities' \
    "$LDC" --dpp-manifest=vendor_pkg/dpp.toml --dpp-manifest-only

write_manifest vendor_pkg/dpp.toml root 1.0.0 '["no-gc", "needs-io"]'
printf '\n[dependencies]\nfoo = "^1.2.0"\n' >> vendor_pkg/dpp.toml
cat > vendor_pkg/dpp.lock <<'L'
[resolved]
foo = "1.3.0"
bar = "2.1.4"
L
check_ok vendored_dependencies_and_lock "$LDC" --dpp-manifest=vendor_pkg/dpp.toml --dpp-manifest-only

sed -i 's/foo = "\^1.2.0"/foo = "2.0.0"/' vendor_pkg/dpp.toml
check_fail vendored_version_mismatch 'does not satisfy requirement `2.0.0`' \
    "$LDC" --dpp-manifest=vendor_pkg/dpp.toml --dpp-manifest-only
sed -i 's/foo = "2.0.0"/foo = "^1.2.0"/' vendor_pkg/dpp.toml

sed -i 's/bar = "2.1.4"/bar = "2.0.0"/' vendor_pkg/dpp.lock
check_fail lockfile_version_mismatch 'locked version `2.0.0` of `bar` does not satisfy requirement `~2.1.0`' \
    "$LDC" --dpp-manifest=vendor_pkg/dpp.toml --dpp-manifest-only
cat > vendor_pkg/dpp.lock <<'L'
[resolved]
foo = "1.3.0"
L
check_fail lockfile_missing_dependency 'missing dependency `bar`' \
    "$LDC" --dpp-manifest=vendor_pkg/dpp.toml --dpp-manifest-only
rm -f vendor_pkg/dpp.lock

printf '\n[dependencies]\nfoo = "^1.3.0"\n' >> vendor_pkg/vendor/bar/dpp.toml
check_fail package_dependency_cycle 'D++ package dependency cycle detected: foo -> bar -> foo' \
    "$LDC" --dpp-manifest=vendor_pkg/dpp.toml --dpp-manifest-only
# Restore bar manifest without the cycle for later tests.
write_manifest vendor_pkg/vendor/bar/dpp.toml bar 2.1.4 '["no-gc"]'

# 16-18. Capability consistency with source-level @usegc.
mkdir -p src_nogc src_missing_usegc src_needs_usegc
write_manifest src_nogc/dpp.toml nogc_pkg 1.0.0 '["no-gc"]'
write_manifest src_missing_usegc/dpp.toml plain_pkg 1.0.0 '["no-gc"]'
write_manifest src_needs_usegc/dpp.toml usegc_pkg 1.0.0 '["needs-usegc"]'
check_fail usegc_in_no_gc_package '`@usegc` is not allowed in package declaring the `no-gc` capability' \
    "$LDC" --dpp-manifest=src_nogc/dpp.toml -c main_usegc.d -of=/dev/null
check_fail gc_in_no_gc_package_even_unsafe 'not allowed in a package declaring the `no-gc` capability' \
    "$LDC" --dpp-manifest=src_nogc/dpp.toml -c main_unsafe_gc.d -of=/dev/null
# A no-gc package cannot declare needs-usegc (conflict is caught first), so use a
# package without no-gc for the undeclared-capability case.
write_manifest src_missing_usegc/dpp.toml plain_pkg 1.0.0 '["needs-io"]'
check_fail usegc_without_capability '`@usegc` requires the `needs-usegc` capability to be declared in dpp.toml' \
    "$LDC" --dpp-manifest=src_missing_usegc/dpp.toml -c main_usegc.d -of=/dev/null
check_ok usegc_with_capability "$LDC" --dpp-manifest=src_needs_usegc/dpp.toml -c main_usegc.d -of=/dev/null

# 19. Automatic discovery next to the source file.
mkdir -p project
write_manifest project/dpp.toml auto_pkg 1.0.0 '["no-gc"]'
cat > project/app.d <<'D'
module app;
int answer() { return 42; }
D
check_ok auto_discovered_manifest sh -c "cd project && '$LDC' -c app.d -of=/dev/null"

# 20. --dpp-manifest-only without a manifest.
mkdir -p empty
check_fail manifest_only_without_manifest 'no `dpp.toml` manifest found' \
    sh -c "cd empty && '$LDC' --dpp-manifest-only"

# 21. --dpp-lock-write generates a sibling dpp.lock from vendored manifests.
rm -f vendor_pkg/dpp.lock
check_ok lockfile_write_generates "$LDC" --dpp-manifest=vendor_pkg/dpp.toml --dpp-manifest-only --dpp-lock-write
count=$((count + 1))
if grep -F 'foo = "1.3.0"' vendor_pkg/dpp.lock >/dev/null && grep -F 'bar = "2.1.4"' vendor_pkg/dpp.lock >/dev/null; then
    echo "PASS lockfile_write_contents"
else
    echo "FAIL lockfile_write_contents"
    cat vendor_pkg/dpp.lock
    fail=1
fi

check_ok lockfile_written_validates "$LDC" --dpp-manifest=vendor_pkg/dpp.toml --dpp-manifest-only

# 22. --dpp-lock-write with an explicit destination and a stale existing lock.
write_manifest vendor_pkg/dpp.toml root 1.0.0 '["no-gc", "needs-io"]'
printf '\n[dependencies]\nfoo = "^1.2.0"\n' >> vendor_pkg/dpp.toml
cat > vendor_pkg/dpp.lock <<'L'
[resolved]
foo = "1.0.0"
L
check_ok lockfile_write_overwrites_stale "$LDC" --dpp-manifest=vendor_pkg/dpp.toml --dpp-manifest-only --dpp-lock-write
if grep -F 'foo = "1.3.0"' vendor_pkg/dpp.lock >/dev/null; then
    echo "PASS lockfile_refreshed"
else
    echo "FAIL lockfile_refreshed"
    cat vendor_pkg/dpp.lock
    fail=1
fi

check_ok lockfile_write_explicit_path "$LDC" --dpp-manifest=vendor_pkg/dpp.toml --dpp-manifest-only --dpp-lock-write --dpp-lock=vendor_pkg/custom.lock
count=$((count + 1))
if [ -f vendor_pkg/custom.lock ] && grep -F 'bar = "2.1.4"' vendor_pkg/custom.lock >/dev/null; then
    echo "PASS lockfile_explicit_path_contents"
else
    echo "FAIL lockfile_explicit_path_contents"
    fail=1
fi

# 23. --dpp-lock-write fails cleanly for a non-vendored dependency.
mkdir -p no_vendor
write_manifest no_vendor/dpp.toml novendor 1.0.0 '[]'
printf '\n[dependencies]\nghost = "^1.0.0"\n' >> no_vendor/dpp.toml
check_fail lockfile_write_missing_vendor 'dependency `ghost` is not vendored' \
    "$LDC" --dpp-manifest=no_vendor/dpp.toml --dpp-manifest-only --dpp-lock-write
count=$((count + 1))

if [ ! -f no_vendor/dpp.lock ]; then
    echo "PASS lockfile_not_written_on_error"
else
    echo "FAIL lockfile_not_written_on_error"
    fail=1
fi

# 24. --dpp-lock-write without a manifest.
check_fail lockfile_write_without_manifest 'no `dpp.toml` manifest found' \
    sh -c "cd empty && '$LDC' --dpp-lock-write"

echo "D++ library management tests: $count passed"
exit "$fail"
