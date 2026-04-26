#!/usr/bin/env bash
# Phase 3 driver. Reuses phase-2 stage 0 and 0.5 outputs (the OLLVM
# patches don't touch tablegens or runtime libs, so those byproducts
# are bit-identical). Stage 1 is rebuilt from the OLLVM-patched source.
#
# Required env vars (validated by sub-scripts):
#   ROOT                  — base dir for sources/builds/installs
#   AOSP_NDK_TOP          — AOSP NDK repo workspace
#   LLVM_MINGW            — path to llvm-mingw install
#   CLANG17_RESOURCE_DIR  — scratch resource-dir with windows-aarch64 builtins
#   V1_ZIP                — phase-1 NDK windows-arm64 archive
set -euo pipefail

: "${ROOT:?need ROOT}"

THIS_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PHASE2_DIR="$THIS_DIR/../phase2-llvm-build"

SRC_BASE=$ROOT/llvm-project-patched
SRC_OLLVM=$ROOT/llvm-project-ollvm

if [ ! -d "$SRC_BASE" ]; then
  echo "ERROR: $SRC_BASE missing. Run phase-2 prep (apply AOSP patches first)." >&2
  exit 1
fi

# 1. Reuse phase-2 stage 0 (native tablegens) if available.
if [ ! -x "$ROOT/install/stage0/bin/llvm-tblgen" ]; then
  echo "[1/5] Stage 0: building native tablegens..."
  SRC="$SRC_BASE" bash "$PHASE2_DIR/build-stage0.sh"
else
  echo "[1/5] Stage 0: reusing existing $ROOT/install/stage0"
fi

# 2. Reuse phase-2 stage 0.5 (win-libcxx) if available.
if [ ! -f "$ROOT/install/win-libcxx-aarch64/bin/libunwind.dll" ]; then
  echo "[2/5] Stage 0.5: building win-libcxx for aarch64..."
  SRC="$SRC_BASE" bash "$PHASE2_DIR/build-stage0_5-winlibcxx.sh"
else
  echo "[2/5] Stage 0.5: reusing existing $ROOT/install/win-libcxx-aarch64"
fi

# 3. Apply OLLVM patches on top of AOSP-patched source.
echo "[3/5] Applying OLLVM patch..."
bash "$THIS_DIR/apply-ollvm.sh"

# 4. Stage 1 cross-build using OLLVM source. Phase 2's stage-1 script
#    honors SRC and uses winarm64.cmake from its directory; we point SRC
#    at the OLLVM tree.
echo "[4/5] Stage 1: cross-build clang/lld with OLLVM..."
SRC="$SRC_OLLVM" bash "$PHASE2_DIR/build-stage1-winarm64.sh"

# 5. Package as android-ndk-r26d-windows-arm64-ollvm.zip
echo "[5/5] Packaging OLLVM archive..."
bash "$THIS_DIR/package-ollvm.sh"

echo "Phase 3 complete: $ROOT/dist/android-ndk-r26d-windows-arm64-ollvm.zip"
