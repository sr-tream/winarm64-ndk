#!/usr/bin/env bash
# Stage and pack a phase-2 NDK windows-arm64 archive.
# Starts from the v1 zip (which has wrappers, runtimes, headers, sysroot
# for Android targets — all host-agnostic) and replaces the LLVM/clang
# binaries with our from-source builds plus our own libunwind.dll.
set -euo pipefail

# Required env vars:
#   ROOT                  — base dir for sources/builds/installs
#   V1_ZIP                — path to the phase-1 windows-arm64 NDK zip (provides
#                           wrappers, sysroot, Android target runtimes — all
#                           host-agnostic; we only swap the host LLVM binaries)
#   CLANG17_RESOURCE_DIR  — scratch resource-dir with windows-aarch64 builtins
: "${ROOT:?need ROOT}"
: "${V1_ZIP:?need V1_ZIP (phase-1 NDK windows-arm64 archive)}"
: "${CLANG17_RESOURCE_DIR:?need CLANG17_RESOURCE_DIR}"

STAGE1=$ROOT/install/stage1-winarm64
STAGE_DIR=$ROOT/staging-phase2
DIST=$ROOT/dist
NDK_ROOT_REL=android-ndk-r26d
TOOLCHAIN_REL=$NDK_ROOT_REL/toolchains/llvm/prebuilt/windows-arm64
BIN_REL=$TOOLCHAIN_REL/bin

rm -rf "$STAGE_DIR"
mkdir -p "$STAGE_DIR" "$DIST"

echo "[1/6] Extracting v1 NDK archive..."
cd "$STAGE_DIR"
unzip -q "$V1_ZIP"
cd "$STAGE_DIR/$BIN_REL"

echo "[2/6] Removing v1 dynamic libraries (replaced by static phase-2 binaries)..."
rm -f libLLVM-17.dll libclang-cpp.dll libc++.dll libunwind.dll \
      libwinpthread-1.dll libomp.dll libffi-8.dll libpython3.11.dll \
      liblldb.dll libclang.dll

# Strip llvm-mingw cruft that NDK's Android-target build flow does not
# invoke. NDK uses per-API-level .cmd wrappers in this dir (e.g.
# aarch64-linux-android21-clang.cmd) which call clang.exe directly with
# --target=aarch64-linux-android<api>. The mingw-host wrappers below
# target windows, not Android, and either ship as broken (linked vs the
# v1 DLLs we removed) or duplicate functionality already present.
rm -f dlltool.exe windres.exe ld.exe \
      c-index-test.exe lldb-mi.exe \
      clang-target-wrapper.exe llvm-wrapper.exe \
      gcc.exe g++.exe c++.exe cc.exe c11.exe c99.exe
# All aarch64-w64-mingw32-* prefixed wrappers (mingw-host binutils + clang
# variants). NDK doesn't reference these.
rm -f aarch64-w64-mingw32-*.exe

echo "[3/6] Removing v1 LLVM/clang executables we will replace..."
to_remove=(
  clang.exe clang++.exe clang-cl.exe clang-cpp.exe clang-17.exe
  clang-format.exe clang-tidy.exe clangd.exe clang-check.exe
  clang-apply-replacements.exe clang-change-namespace.exe
  clang-doc.exe clang-extdef-mapping.exe clang-include-cleaner.exe
  clang-include-fixer.exe clang-linker-wrapper.exe clang-move.exe
  clang-offload-bundler.exe clang-offload-packager.exe clang-pseudo.exe
  clang-query.exe clang-refactor.exe clang-rename.exe
  clang-reorder-fields.exe clang-repl.exe clang-scan-deps.exe
  clang-tblgen.exe
  lld.exe lld-link.exe ld.lld.exe ld64.lld.exe
  llvm-ar.exe llvm-cov.exe llvm-dwarfdump.exe llvm-nm.exe
  llvm-objcopy.exe llvm-objdump.exe llvm-profdata.exe llvm-ranlib.exe
  llvm-readobj.exe llvm-strip.exe llvm-as.exe llvm-bcanalyzer.exe
  llvm-c-test.exe llvm-cat.exe llvm-cfi-verify.exe llvm-config.exe
  llvm-cvtres.exe llvm-cxxdump.exe llvm-cxxfilt.exe llvm-cxxmap.exe
  llvm-debuginfod-find.exe llvm-debuginfod.exe llvm-diff.exe
  llvm-dis.exe llvm-dwp.exe llvm-exegesis.exe llvm-extract.exe
  llvm-gsymutil.exe llvm-ifs.exe llvm-install-name-tool.exe
  llvm-jitlink.exe llvm-libtool-darwin.exe llvm-link.exe
  llvm-lipo.exe llvm-lto.exe llvm-lto2.exe llvm-mc.exe
  llvm-mca.exe llvm-ml.exe llvm-modextract.exe llvm-mt.exe
  llvm-opt-report.exe llvm-otool.exe llvm-pdbutil.exe llvm-PerfectShuffle.exe
  llvm-rc.exe llvm-readelf.exe llvm-reduce.exe llvm-remark-size-diff.exe
  llvm-remarkutil.exe llvm-rtdyld.exe llvm-sim.exe llvm-size.exe
  llvm-split.exe llvm-stress.exe llvm-symbolizer.exe llvm-tapi-diff.exe
  llvm-tblgen.exe llvm-tli-checker.exe llvm-undname.exe llvm-windres.exe
  llvm-xray.exe llc.exe lli.exe lli-child-target.exe opt.exe
  bugpoint.exe count.exe diagtool.exe FileCheck.exe not.exe
  obj2yaml.exe yaml2obj.exe sancov.exe sanstats.exe split-file.exe
  verify-uselistorder.exe yaml-bench.exe llvm-debuginfo-analyzer.exe
  llvm-min-tblgen.exe llvm-opt-fuzzer.exe llvm-isel-fuzzer.exe
  llvm-cgdata.exe llvm-driver.exe c-index-test.exe amdgpu-arch.exe
  nvptx-arch.exe pp-trace.exe modularize.exe find-all-symbols.exe
  hmaptool hmaptool.exe scan-build scan-build.bat scan-view scan-view.bat
  intercept-build intercept-build.bat analyze-build analyze-build.bat
  set-xcode-analyzer set-xcode-analyzer.bat
  lldb.exe lldb-server.exe lldb-argdumper.exe lldb-vscode.exe lldb-instr.exe
)
for f in "${to_remove[@]}"; do rm -f "$f"; done

echo "[4/6] Copying phase-2 stage-1 binaries..."
SRC_BIN=$STAGE1/bin
shopt -s nullglob
copied=0
for src in "$SRC_BIN"/*.exe; do
  name=$(basename "$src")
  # If the file is a symlink, resolve and copy real file under the link name.
  if [ -L "$src" ]; then
    target=$(readlink "$src")
    cp -f "$SRC_BIN/$target" "$name"
  else
    cp -f "$src" "$name"
  fi
  copied=$((copied + 1))
done
echo "  Copied $copied .exe files."

# clang-17.exe is what NDK wrappers reference indirectly; ensure it exists.
if [ ! -f clang-17.exe ] && [ -f clang.exe ]; then
  cp -f clang.exe clang-17.exe
fi

# Final cleanup: stage-1 ships a few binaries that link against the libclang
# DLL by design (c-index-test) regardless of our static-link flags. We have
# no libclang.dll to ship, and these tools aren't part of the NDK build flow,
# so remove them after the copy.
rm -f c-index-test.exe

echo "[5a/6] Bundling libunwind.dll alongside the host binaries..."
WINCXX_PREFIX="$ROOT/install/win-libcxx-aarch64"
cp -f "$WINCXX_PREFIX/bin/libunwind.dll" .

echo "[5b/6] Updating clang resource dir with windows-aarch64 builtins..."
RES_DIR="$STAGE_DIR/$TOOLCHAIN_REL/lib/clang/17"
mkdir -p "$RES_DIR/lib/windows"
cp -f "$CLANG17_RESOURCE_DIR/lib/windows/libclang_rt.builtins-aarch64.a" \
      "$RES_DIR/lib/windows/"

echo "[6/6] Repacking..."
cd "$STAGE_DIR"
OUT_ZIP="$DIST/android-ndk-r26d-windows-arm64-phase2.zip"
rm -f "$OUT_ZIP"
zip -qr "$OUT_ZIP" "$NDK_ROOT_REL"
sha256sum "$OUT_ZIP" | tee "$OUT_ZIP.sha256"

du -sh "$OUT_ZIP"
echo "Phase-2 archive ready: $OUT_ZIP"
