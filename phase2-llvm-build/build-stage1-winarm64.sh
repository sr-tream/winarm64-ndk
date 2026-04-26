#!/usr/bin/env bash
# Stage 1: cross-compile clang/lld/clang-tools-extra for windows-arm64.
# Uses stage-0 tablegens, AOSP linux-x86 clang-r487747c as bootstrap, the
# stage-0.5 win-libcxx as the host C++ runtime, and llvm-mingw aarch64 for
# headers / Windows import libs.
#
# Important: the actual linker invocation goes through llvm-mingw's ld.lld
# (LLVM 22+) rather than AOSP's clang-r487747c-bundled lld 17.0.2. The latter
# has a bug where, when resolving `_assert` against llvm-mingw's libucrt.a,
# it emits an import-by-ordinal-0 entry for api-ms-win-crt-runtime-l1-1-0.dll
# in the produced binary. The Windows-on-ARM loader then fails the .exe at
# load time with STATUS_ORDINAL_NOT_FOUND (0xC0000138). Fixed in lld 22.
# We must NOT pass -DLLVM_USE_LINKER=lld because LLVM's CMake then appends
# an unqualified -fuse-ld=lld to the link line that overrides our explicit
# -fuse-ld=$LLVM_MINGW/bin/ld.lld.
#
# Required env vars:
#   ROOT                  — base dir for sources/builds/installs
#   SRC                   — patched llvm-project source tree
#   AOSP_NDK_TOP          — AOSP NDK repo workspace
#   LLVM_MINGW            — path to llvm-mingw install
#   CLANG17_RESOURCE_DIR  — scratch resource-dir with windows-aarch64 builtins
set -euo pipefail

: "${ROOT:?need ROOT}"
: "${SRC:?need SRC (patched llvm-project)}"
: "${AOSP_NDK_TOP:?need AOSP_NDK_TOP}"
: "${LLVM_MINGW:?need LLVM_MINGW}"
: "${CLANG17_RESOURCE_DIR:?need CLANG17_RESOURCE_DIR}"

STAGE0_DIR=$ROOT/install/stage0
STAGE1_BUILD=$ROOT/build/stage1-winarm64
STAGE1_DIR=$ROOT/install/stage1-winarm64

export BOOTSTRAP_CLANG=$AOSP_NDK_TOP/prebuilts/clang/host/linux-x86/clang-r487747c/bin
export LLVM_MINGW
export WINCXX_PREFIX=$ROOT/install/win-libcxx-aarch64
export CLANG17_RESOURCE_DIR

CMAKE=$AOSP_NDK_TOP/prebuilts/cmake/linux-x86/bin/cmake
NINJA=$AOSP_NDK_TOP/prebuilts/build-tools/linux-x86/bin/ninja

THIS_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
TOOLCHAIN_FILE="$THIS_DIR/winarm64.cmake"

mkdir -p "$STAGE1_BUILD"
cd "$STAGE1_BUILD"

"$CMAKE" -GNinja \
  -DCMAKE_TOOLCHAIN_FILE="$TOOLCHAIN_FILE" \
  -DCMAKE_MAKE_PROGRAM="$NINJA" \
  -DCMAKE_BUILD_TYPE=Release \
  -DCMAKE_INSTALL_PREFIX="$STAGE1_DIR" \
  -DCMAKE_CROSSCOMPILING=ON \
  -DLLVM_NATIVE_TOOL_DIR="$STAGE0_DIR/bin" \
  -DLLVM_TABLEGEN="$STAGE0_DIR/bin/llvm-tblgen" \
  -DCLANG_TABLEGEN="$STAGE0_DIR/bin/clang-tblgen" \
  -DCLANG_PSEUDO_GEN="$STAGE0_DIR/bin/clang-pseudo-gen" \
  -DCLANG_TIDY_CONFUSABLE_CHARS_GEN="$STAGE0_DIR/bin/clang-tidy-confusable-chars-gen" \
  -DLLVM_CONFIG_PATH="$STAGE0_DIR/bin/llvm-config" \
  -DLLVM_ENABLE_PROJECTS="clang;lld;clang-tools-extra" \
  -DLLVM_TARGETS_TO_BUILD="AArch64;ARM;BPF;X86;RISCV" \
  -DLLVM_DEFAULT_TARGET_TRIPLE=aarch64-w64-mingw32 \
  -DLLVM_HOST_TRIPLE=aarch64-w64-mingw32 \
  -DLLVM_BUILD_RUNTIME=OFF \
  -DLLVM_INCLUDE_TESTS=OFF \
  -DLLVM_INCLUDE_EXAMPLES=OFF \
  -DLLVM_INCLUDE_BENCHMARKS=OFF \
  -DLLVM_INCLUDE_DOCS=OFF \
  -DLLVM_TOOL_OPENMP_BUILD=OFF \
  -DLLVM_TOOL_CLANG_TOOLS_EXTRA_BUILD=ON \
  -DCLANG_ENABLE_ARCMT=OFF \
  -DCLANG_ENABLE_STATIC_ANALYZER=ON \
  -DCMAKE_CXX_STANDARD=17 \
  -DLLVM_INCLUDE_PROJECT_TESTS=OFF \
  -DCOMPILER_RT_BUILD_BUILTINS=OFF \
  -DCOMPILER_RT_BUILD_LIBFUZZER=OFF \
  -DCOMPILER_RT_BUILD_PROFILE=OFF \
  -DCOMPILER_RT_BUILD_SANITIZERS=OFF \
  -DCOMPILER_RT_BUILD_XRAY=OFF \
  -DCOMPILER_RT_BUILD_CRT=OFF \
  -DCOMPILER_RT_BUILD_ORC=OFF \
  -DCOMPILER_RT_BUILD_MEMPROF=OFF \
  -S "$SRC/llvm"

"$NINJA"
"$NINJA" install/strip

echo "Stage 1 complete: $STAGE1_DIR"
