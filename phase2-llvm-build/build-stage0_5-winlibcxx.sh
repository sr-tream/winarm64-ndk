#!/usr/bin/env bash
# Stage 0.5: build libc++ + libc++abi for aarch64-w64-mingw32 from our patched
# LLVM-17 source. The static libs land in $ROOT/install/win-libcxx-aarch64/
# and are consumed by stage-1 as the host C++ runtime for the cross-compiled
# clang.exe. The install dir is renamed at the end so headers/libs sit under
# .../aarch64-w64-mingw32/ (libcxx CMake misnames it x86_64-w64-windows-gnu
# because of how it derives the per-target directory).
#
# Required env vars:
#   ROOT                  — base dir for sources/builds/installs
#   SRC                   — patched llvm-project source tree
#   AOSP_NDK_TOP          — AOSP NDK repo workspace (provides bootstrap clang/cmake/ninja prebuilts)
#   LLVM_MINGW            — path to llvm-mingw install (for aarch64-w64-mingw32 sysroot/headers/import libs)
#   CLANG17_RESOURCE_DIR  — scratch resource-dir built from clang-r487747c with windows-aarch64 builtins added
set -euo pipefail

: "${ROOT:?need ROOT}"
: "${SRC:?need SRC (patched llvm-project)}"
: "${AOSP_NDK_TOP:?need AOSP_NDK_TOP}"
: "${LLVM_MINGW:?need LLVM_MINGW}"
: "${CLANG17_RESOURCE_DIR:?need CLANG17_RESOURCE_DIR}"

BUILD=$ROOT/build/win-libcxx-aarch64
INSTALL=$ROOT/install/win-libcxx-aarch64

BOOTSTRAP_CLANG=$AOSP_NDK_TOP/prebuilts/clang/host/linux-x86/clang-r487747c/bin
CMAKE=$AOSP_NDK_TOP/prebuilts/cmake/linux-x86/bin/cmake
NINJA=$AOSP_NDK_TOP/prebuilts/build-tools/linux-x86/bin/ninja

rm -rf "$BUILD" "$INSTALL"
mkdir -p "$BUILD"
cd "$BUILD"

XFLAGS="--target=aarch64-w64-mingw32 --sysroot=$LLVM_MINGW/aarch64-w64-mingw32 \
-rtlib=compiler-rt --unwindlib=libunwind \
-resource-dir=$CLANG17_RESOURCE_DIR -fuse-ld=lld \
-isystem $LLVM_MINGW/aarch64-w64-mingw32/include"

LFLAGS="-fuse-ld=lld -L$LLVM_MINGW/aarch64-w64-mingw32/lib \
-L$CLANG17_RESOURCE_DIR/lib/windows"

"$CMAKE" -GNinja \
  -DCMAKE_MAKE_PROGRAM="$NINJA" \
  -DCMAKE_BUILD_TYPE=Release \
  -DCMAKE_INSTALL_PREFIX="$INSTALL" \
  -DCMAKE_SYSTEM_NAME=Windows \
  -DCMAKE_SYSTEM_PROCESSOR=aarch64 \
  -DCMAKE_C_COMPILER_WORKS=1 \
  -DCMAKE_CXX_COMPILER_WORKS=1 \
  -DCMAKE_C_COMPILER="$BOOTSTRAP_CLANG/clang" \
  -DCMAKE_CXX_COMPILER="$BOOTSTRAP_CLANG/clang++" \
  -DCMAKE_C_COMPILER_TARGET=aarch64-w64-mingw32 \
  -DCMAKE_CXX_COMPILER_TARGET=aarch64-w64-mingw32 \
  -DCMAKE_AR="$LLVM_MINGW/bin/llvm-ar" \
  -DCMAKE_RANLIB="$LLVM_MINGW/bin/llvm-ranlib" \
  -DCMAKE_NM="$LLVM_MINGW/bin/llvm-nm" \
  -DCMAKE_C_FLAGS="$XFLAGS" \
  -DCMAKE_CXX_FLAGS="$XFLAGS" \
  -DCMAKE_EXE_LINKER_FLAGS="$LFLAGS" \
  -DCMAKE_SHARED_LINKER_FLAGS="$LFLAGS" \
  -DCMAKE_MODULE_LINKER_FLAGS="$LFLAGS" \
  -DLLVM_ENABLE_RUNTIMES="libcxx;libcxxabi" \
  -DLLVM_ENABLE_PER_TARGET_RUNTIME_DIR=ON \
  -DLIBCXX_ENABLE_STATIC_ABI_LIBRARY=ON \
  -DLIBCXX_ENABLE_NEW_DELETE_DEFINITIONS=ON \
  -DLIBCXXABI_ENABLE_NEW_DELETE_DEFINITIONS=OFF \
  -DLIBCXX_CXX_ABI=libcxxabi \
  -DLIBCXX_HAS_WIN32_THREAD_API=ON \
  -DLIBCXX_TARGET_TRIPLE=aarch64-w64-mingw32 \
  -DLIBCXXABI_TARGET_TRIPLE=aarch64-w64-mingw32 \
  -DLIBCXX_ENABLE_SHARED=OFF \
  -DLIBCXXABI_ENABLE_SHARED=OFF \
  -DLIBCXX_ENABLE_EXPERIMENTAL_LIBRARY=OFF \
  -DLIBCXX_INCLUDE_BENCHMARKS=OFF \
  -DLIBCXX_INCLUDE_TESTS=OFF \
  -DLIBCXXABI_INCLUDE_TESTS=OFF \
  -S "$SRC/runtimes"

"$NINJA"
"$NINJA" install

# libcxx CMake derives the per-target install subdir from the host compiler's
# default triple, not LIBCXX_TARGET_TRIPLE. Rename to the right name so stage-1
# can reference it under aarch64-w64-mingw32/.
for d in include lib; do
  if [ -d "$INSTALL/$d/x86_64-w64-windows-gnu" ] && [ ! -d "$INSTALL/$d/aarch64-w64-mingw32" ]; then
    mv "$INSTALL/$d/x86_64-w64-windows-gnu" "$INSTALL/$d/aarch64-w64-mingw32"
  fi
done

echo "Stage 0.5 complete: $INSTALL"
ls -la "$INSTALL"
ls -la "$INSTALL/lib" 2>/dev/null || true
