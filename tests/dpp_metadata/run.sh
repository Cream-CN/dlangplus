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

adv_meta="$TMP/adversarial.json"
"$LDC" --dpp-metadata="$adv_meta" -I="$ROOT/runtime/phobos" -c \
    "$ROOT/tests/dpp_metadata/adversarial.d" -of="$TMP/adversarial.o"

python3 - "$adv_meta" <<'PY'
import json
import sys

with open(sys.argv[1], encoding="utf-8") as handle:
    data = json.load(handle)

assert data["format"] == "dpp-metadata-v1", data.get("format")
annotations = data["annotations"]
assert annotations, "expected annotations from spoofed std module"
assert all(a["module"] == "std.evil" for a in annotations), annotations

trusted = [a for a in annotations if a["kind"] == "trusted"]
assert len(trusted) == 1, trusted
expected_reason = (
    'quote:" slash:\\ newline:\n tab:\t ctrl:\x01\x1f '
    'raw:\u00ff\u0080\u00c3( utf8:中文 😀'
)
assert trusted[0]["reason"] == expected_reason, repr(trusted[0]["reason"])

templates = {a["name"]: a for a in annotations if a["kind"] == "template"}
assert set(templates) == {"escapedTemplate", "Box"}, templates
template = templates["escapedTemplate"]
assert template["reason"] == "reason\n\u00ffend", repr(template["reason"])
assert template["doc"] == 'doc\t"\\中文', repr(template["doc"])
assert templates["Box"]["reason"] == "box reason \u0080", templates["Box"]
PY

spoof_meta="$TMP/spoof_object.json"
"$LDC" --dpp-metadata="$spoof_meta" -I="$ROOT/runtime/phobos" -c \
    "$ROOT/tests/dpp_metadata/spoof_object.d" -of="$TMP/spoof_object.o"

python3 - "$spoof_meta" <<'PY'
import json
import sys

with open(sys.argv[1], encoding="utf-8") as handle:
    data = json.load(handle)
annotations = data["annotations"]
assert len(annotations) == 1, annotations
assert annotations[0]["module"] == "object", annotations[0]
assert annotations[0]["kind"] == "trusted", annotations[0]
assert annotations[0]["reason"] == "object spoof reason", annotations[0]
PY

expect_metadata_error() {
    name=$1
    needle=$2
    if "$LDC" --dpp-metadata="$TMP/$name.json" -c \
        "$ROOT/tests/dpp_metadata/$name.d" -of="$TMP/$name.o" >"$TMP/$name.log" 2>&1; then
        echo "FAIL metadata: expected $name to be rejected"
        exit 1
    fi
    if ! grep -F -- "$needle" "$TMP/$name.log" >/dev/null; then
        echo "FAIL metadata: missing diagnostic for $name: $needle"
        cat "$TMP/$name.log"
        exit 1
    fi
    if [ -e "$TMP/$name.json" ]; then
        echo "FAIL metadata: wrote metadata after $name failed"
        exit 1
    fi
}

expect_metadata_error nul_trusted '`@trusted` reason must not contain NUL bytes'
expect_metadata_error nul_trusted_mid '`@trusted` reason must not contain NUL bytes'
expect_metadata_error nul_template '`@reason` message must not contain NUL bytes'
expect_metadata_error nul_template_doc '`@doc` message must not contain NUL bytes'

if python3 - "$TMP" "$LDC" <<'PY'
import json
import os
import subprocess
import sys

if os.name != "posix":
    sys.exit(0)

tmp = os.fsencode(sys.argv[1])
ldc = os.fsencode(sys.argv[2])
src = tmp + b"/bad_\xff_name.d"
with open(src, "wb") as handle:
    handle.write(b'module bad_name;\n@trusted("ok") void f() {}\n')
meta = tmp + b"/bad_name.json"
if os.path.exists(meta):
    os.unlink(meta)
proc = subprocess.run(
    [ldc, b"--dpp-metadata=" + meta, b"-c", src, b"-of=" + tmp + b"/bad_name.o"],
    stdout=subprocess.PIPE, stderr=subprocess.PIPE,
)
assert proc.returncode == 0, proc.stderr
with open(meta, "rb") as handle:
    data = json.loads(handle.read().decode("utf-8"))
ann = data["annotations"][0]
assert ann["module"] == "bad_name", ann
assert ann["file"].endswith("bad_\u00ff_name.d"), repr(ann["file"])
PY
then
    :
else
    echo "FAIL metadata: invalid UTF-8 source path JSON is not valid"
    exit 1
fi

echo "PASS metadata adversarial cases"
