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

