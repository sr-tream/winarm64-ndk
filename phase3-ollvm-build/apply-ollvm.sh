#!/usr/bin/env bash
# Phase 3: produce an OLLVM-patched llvm-project tree from the AOSP-patched
# tree that phase 2 already prepared. The OLLVM patch in patches/ is the
# sr-tream/obfuscator release/17.x patch with the two AOSP-driven hunks
# (CMakeLists.txt LLD-default toggle, PassBuilderPipelines.cpp opts) hand-
# adjusted so it applies cleanly on top of svn r487747 patched LLVM 17.
#
# Required env vars:
#   ROOT  — base dir; expects $ROOT/llvm-project-patched to exist
#           (the AOSP-patched source from phase 2).
# Output:
#   $ROOT/llvm-project-ollvm — fresh copy with OLLVM patch applied.
set -euo pipefail

: "${ROOT:?need ROOT}"

THIS_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PATCH="$THIS_DIR/patches/0001-obfuscator-llvm-17-aosp-adapted.patch"

SRC_BASE=$ROOT/llvm-project-patched
SRC_OLLVM=$ROOT/llvm-project-ollvm

if [ ! -d "$SRC_BASE" ]; then
  echo "ERROR: $SRC_BASE not found. Apply AOSP patches first (see phase2-llvm-build/README.md)." >&2
  exit 1
fi

if [ -d "$SRC_OLLVM" ]; then
  echo "Removing existing $SRC_OLLVM"
  rm -rf "$SRC_OLLVM"
fi

echo "Copying $SRC_BASE -> $SRC_OLLVM"
cp -a "$SRC_BASE" "$SRC_OLLVM"

cd "$SRC_OLLVM"
echo "Applying OLLVM patch ($PATCH)..."
git apply --check "$PATCH" 2>/dev/null || true
patch -p1 --no-backup-if-mismatch < "$PATCH"

echo "OLLVM source ready at $SRC_OLLVM"
