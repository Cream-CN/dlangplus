#!/bin/sh
set -eu

ROOT=$(CDPATH= cd -- "$(dirname -- "$0")/../.." && pwd)
LDC=${LDC:-"$ROOT/build/bin/ldc2"}
TMP=${TMPDIR:-/tmp}/dlangplus-dpp-metadata-tests-$$
trap 'rm -rf "$TMP"' EXIT
mkdir -p "$TMP"

meta="$TMP/annotations.json"
"$LDC" --dpp-metadata="$meta" -I="$ROOT/runtime/phobos" -c \
    "$ROOT/tests/dpp_metadata/annotations.d" -of="$TMP/annotations.o"

python3 - "$meta" <<'PY'
import json
import sys

with open(sys.argv[1], encoding="utf-8") as handle:
    data = json.load(handle)

assert data["format"] == "dpp-metadata-v1", data.get("format")
annotations = data["annotations"]
assert all(a["module"] == "dpp_metadata_fixture" for a in annotations), annotations

trusted = [a for a in annotations if a["kind"] == "trusted"]
assert len(trusted) == 1, trusted
assert trusted[0]["line"] == 3, trusted[0]
assert trusted[0]["reason"] == "keeps bounds invariant: index < data.length", trusted[0]

templates = {a["name"]: a for a in annotations if a["kind"] == "template"}
assert set(templates) == {"zero", "twice", "Box"}, templates

zero = templates["zero"]
assert zero["line"] == 9, zero
assert zero["reason"] == "computes the zero value for element type T", zero
assert zero["doc"] == "Returns T.init without calling any constructors.", zero

twice = templates["twice"]
assert twice["line"] == 16, twice
assert twice["reason"] == "twice only accepts int", twice
assert twice["doc"] == "twice doubles its integer argument", twice

box = templates["Box"]
assert box["line"] == 23, box
assert box["reason"] == "Box requires an integer payload", box
assert box["doc"] == "Box wraps a single T value.", box

for annotation in annotations:
    assert annotation["file"].endswith("tests/dpp_metadata/annotations.d"), annotation
    assert annotation["column"] >= 1, annotation
PY

if "$LDC" --dpp-metadata="$TMP/missing-dir/annotations.json" -c \
    "$ROOT/tests/dpp_metadata/annotations.d" -of="$TMP/fail.o" >"$TMP/fail.log" 2>&1; then
    echo "FAIL metadata: expected unwritable output path to fail"
    exit 1
fi
if ! grep -F -- "could not open" "$TMP/fail.log" >/dev/null; then
    echo "FAIL metadata: missing open failure diagnostic"
    cat "$TMP/fail.log"
    exit 1
fi

echo "PASS metadata annotations"
