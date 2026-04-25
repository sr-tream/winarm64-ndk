#!/usr/bin/env bash
# Stage llvm-mingw aarch64-Windows native binaries into the AOSP NDK
# prebuilts tree as `prebuilts/clang/host/windows-arm64/clang-r487747e/`,
# mimicking the layout of the existing windows-x86 prebuilt so that
# `checkbuild.py --system windows_arm64` picks them up.
#
# Inputs (env vars, all required):
#   AOSP_NDK_TOP   path to the synced AOSP tree (the dir that contains
#                  `ndk/`, `prebuilts/`, `toolchain/`, ...)
#   LLVM_MINGW_AARCH64
#                  unpacked llvm-mingw 17.0.2 native aarch64-Windows release
#                  (e.g. .../llvm-mingw-20231003-ucrt-aarch64/)
#
# llvm-mingw 17.0.2 is the exact LLVM-version match for AOSP r26d's
# clang-r487747c. Earlier 22.x attempt failed: clang 22 looks for
# lib/clang/22 (per-target layout) while AOSP r26d ships lib/clang/17
# (merged layout). 17.0.2 has both matching version *and* matching layout,
# so the AOSP-shipped Android compiler-rt / libunwind / libatomic in
# lib/clang/17 just work.
set -euo pipefail

: "${AOSP_NDK_TOP:?set AOSP_NDK_TOP to the AOSP NDK source tree}"
: "${LLVM_MINGW_AARCH64:?set LLVM_MINGW_AARCH64 to the unpacked llvm-mingw aarch64-Windows release}"

SRC="$LLVM_MINGW_AARCH64"
DST="$AOSP_NDK_TOP/prebuilts/clang/host/windows-arm64/clang-r487747e"
CLANG_VERSION_TAG=clang-r487747e   # must match ndk/toolchains.py CLANG_VERSION

[[ -d "$SRC" ]] || { echo "SRC missing: $SRC" >&2; exit 1; }
[[ -d "$AOSP_NDK_TOP/ndk" ]] || { echo "AOSP_NDK_TOP doesn't look like an AOSP tree: $AOSP_NDK_TOP" >&2; exit 1; }

rm -rf "$DST"
mkdir -p "$(dirname "$DST")"

# Copy everything from llvm-mingw, then surgical edits.
cp -a "$SRC" "$DST"

# 1. Replace bin/clang.exe and clang++.exe with the real clang-17.exe.
#    The shipped clang.exe in llvm-mingw is a small target-wrapper that
#    injects a -target flag based on argv[0]; that conflicts with the NDK's
#    explicit --target=aarch64-linux-androidNN. Plain unwrapped clang lets
#    the NDK toolchain file's flags win cleanly. Also drop the .cfg files
#    that auto-load mingw32 defaults.
real_clang="$DST/bin/clang-17.exe"
[[ -f "$real_clang" ]] || { echo "Expected $real_clang in llvm-mingw bin/" >&2; exit 1; }
cp -f "$real_clang" "$DST/bin/clang.exe"
cp -f "$real_clang" "$DST/bin/clang++.exe"
cp -f "$real_clang" "$DST/bin/clang-cpp.exe" 2>/dev/null || true
# Drop llvm-mingw config files. They auto-load when clang sees
# --target=aarch64-w64-windows-gnu. For Android target builds we want
# a clean default — no mingw32 flag injection.
rm -f "$DST/bin"/*.cfg

# 2. lld.exe — windows-x86 prebuilt has it as a peer of ld.lld.exe.
[[ -f "$DST/bin/lld.exe" ]] || cp -f "$DST/bin/ld.lld.exe" "$DST/bin/lld.exe"

# 3. lib/clang/17 already matches AOSP r26d — nothing to rename.

# 4. Drop the *uwp* and non-aarch64 variants we'll never use — saves ~700 MB.
find "$DST/bin" -maxdepth 1 -name 'aarch64-w64-mingw32uwp-*' -delete
find "$DST/bin" -maxdepth 1 -name 'arm64ec-w64-mingw32*' -delete
find "$DST/bin" -maxdepth 1 -name 'armv7-w64-mingw32*' -delete
find "$DST/bin" -maxdepth 1 -name 'i686-w64-mingw32*' -delete
find "$DST/bin" -maxdepth 1 -name 'x86_64-w64-mingw32*' -delete
rm -rf "$DST/arm64ec-w64-mingw32" "$DST/armv7-w64-mingw32" "$DST/i686-w64-mingw32" "$DST/x86_64-w64-mingw32"
# Don't ship the target sysroot for windows-mingw — Android sysroot lives elsewhere.
rm -rf "$DST/aarch64-w64-mingw32"

# 5. AOSP wants python3/, llvm-mingw ships python/. Rename.
if [[ -d "$DST/python" && ! -d "$DST/python3" ]]; then
    mv "$DST/python" "$DST/python3"
fi

# 6. Required NDK metadata files — copy from the windows-x86 sibling.
SIB="$AOSP_NDK_TOP/prebuilts/clang/host/windows-x86/$CLANG_VERSION_TAG"
for f in AndroidVersion.txt clang_source_info.md NOTICE \
         MODULE_LICENSE_APACHE2 MODULE_LICENSE_BSD_LIKE MODULE_LICENSE_MIT; do
    [[ -f "$SIB/$f" ]] && cp "$SIB/$f" "$DST/" || true
done
for m in "$SIB"/manifest_*.xml; do
    [[ -f "$m" ]] && cp "$m" "$DST/" || true
done

# 7. Sanity report
echo "=== Staged at $DST ==="
du -sh "$DST"
echo "bin .exe: $(find "$DST/bin" -maxdepth 1 -name '*.exe' | wc -l)"
echo "bin .dll: $(find "$DST/bin" -maxdepth 1 -name '*.dll' | wc -l)"
echo "lib/clang/17: $([[ -d $DST/lib/clang/17 ]] && echo yes || echo MISSING)"
echo "python3/: $([[ -d $DST/python3 ]] && echo yes || echo MISSING)"
file "$DST/bin/clang.exe"
