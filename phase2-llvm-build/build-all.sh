#!/usr/bin/env bash
# Top-level driver for the phase-2 cross-build pipeline.
# Runs the four stages in order: tablegens → win-libcxx → clang/lld cross-build → repackage.
#
# Required env vars (validated by sub-scripts):
#   ROOT                  — base dir for sources/builds/installs
#   SRC                   — patched llvm-project source tree
#   AOSP_NDK_TOP          — AOSP NDK repo workspace
#   LLVM_MINGW            — path to llvm-mingw install
#   CLANG17_RESOURCE_DIR  — scratch resource-dir with windows-aarch64 builtins
#   V1_ZIP                — phase-1 NDK windows-arm64 archive
set -euo pipefail

THIS_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

bash "$THIS_DIR/build-stage0.sh"
bash "$THIS_DIR/build-stage0_5-winlibcxx.sh"
bash "$THIS_DIR/build-stage1-winarm64.sh"
bash "$THIS_DIR/package-phase2.sh"
