#!/usr/bin/env bash
# Stage 0: build native Linux LLVM tablegens needed by the cross-build.
#
# Required env vars:
#   ROOT             — base dir for sources/builds/installs
#   SRC              — patched llvm-project source tree
#   AOSP_NDK_TOP     — AOSP NDK repo workspace (provides bootstrap clang/cmake/ninja prebuilts)
#
# Outputs five tablegen tools to $ROOT/install/stage0/bin: llvm-tblgen,
# clang-tblgen, clang-pseudo-gen, clang-tidy-confusable-chars-gen, llvm-config.
set -euo pipefail

: "${ROOT:?need ROOT}"
: "${SRC:?need SRC (patched llvm-project)}"
: "${AOSP_NDK_TOP:?need AOSP_NDK_TOP (path to AOSP NDK repo workspace)}"

STAGE0_BUILD=$ROOT/build/stage0
STAGE0_DIR=$ROOT/install/stage0

BOOTSTRAP_CLANG=$AOSP_NDK_TOP/prebuilts/clang/host/linux-x86/clang-r487747c/bin
CMAKE=$AOSP_NDK_TOP/prebuilts/cmake/linux-x86/bin/cmake
NINJA=$AOSP_NDK_TOP/prebuilts/build-tools/linux-x86/bin/ninja

mkdir -p "$STAGE0_BUILD"
cd "$STAGE0_BUILD"

"$CMAKE" -GNinja \
  -DCMAKE_MAKE_PROGRAM="$NINJA" \
  -DCMAKE_BUILD_TYPE=Release \
  -DCMAKE_INSTALL_PREFIX="$STAGE0_DIR" \
  -DCMAKE_C_COMPILER="$BOOTSTRAP_CLANG/clang" \
  -DCMAKE_CXX_COMPILER="$BOOTSTRAP_CLANG/clang++" \
  -DCMAKE_C_FLAGS="-Wno-unused-command-line-argument" \
  -DCMAKE_CXX_FLAGS="-Wno-unused-command-line-argument -stdlib=libc++" \
  -DCMAKE_EXE_LINKER_FLAGS="-fuse-ld=lld -stdlib=libc++ -L$BOOTSTRAP_CLANG/../lib -Wl,-rpath,$BOOTSTRAP_CLANG/../lib -lc++ -lc++abi" \
  -DLLVM_ENABLE_PROJECTS="clang;lld;clang-tools-extra" \
  -DLLVM_TARGETS_TO_BUILD="AArch64;ARM;BPF;X86;RISCV" \
  -DLLVM_INCLUDE_TESTS=OFF \
  -DLLVM_INCLUDE_EXAMPLES=OFF \
  -DLLVM_INCLUDE_BENCHMARKS=OFF \
  -DLLVM_INCLUDE_DOCS=OFF \
  -DLLVM_BUILD_TOOLS=OFF \
  -DLLVM_BUILD_UTILS=ON \
  -DLLVM_USE_LINKER=lld \
  -DCLANG_ENABLE_ARCMT=OFF \
  -DCLANG_ENABLE_STATIC_ANALYZER=OFF \
  -S "$SRC/llvm"

"$NINJA" llvm-tblgen clang-tblgen clang-pseudo-gen \
         clang-tidy-confusable-chars-gen llvm-config

mkdir -p "$STAGE0_DIR/bin"
for t in llvm-tblgen clang-tblgen clang-pseudo-gen \
         clang-tidy-confusable-chars-gen llvm-config; do
  cp -f "$STAGE0_BUILD/bin/$t" "$STAGE0_DIR/bin/$t"
done

echo "Stage 0 complete: $STAGE0_DIR/bin"
ls "$STAGE0_DIR/bin"
