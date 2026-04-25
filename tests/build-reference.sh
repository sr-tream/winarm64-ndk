#!/usr/bin/env bash
# Build the three test libs against the stock linux-x86_64 NDK r26d.
# Goal: byte-identical .so files vs. the same build on Win-on-ARM with our
# ported NDK. Strategy is to neutralise every known source of non-determinism
# at compile time AND post-process with llvm-strip to remove anything residual.
set -euo pipefail

HERE="$(cd "$(dirname "$0")" && pwd)"
: "${STOCK_NDK:?set STOCK_NDK to the path of an extracted official NDK r26d (linux-x86_64)}"
ABI="${ABI:-arm64-v8a}"
API="${API:-21}"

if [[ ! -d "$STOCK_NDK" ]]; then
    echo "Stock NDK not found at $STOCK_NDK — set STOCK_NDK env var." >&2
    exit 1
fi

LLVM_STRIP="$STOCK_NDK/toolchains/llvm/prebuilt/linux-x86_64/bin/llvm-strip"

# Reproducibility:
#   SOURCE_DATE_EPOCH=0   — clang uses it for __DATE__/__TIME__/__TIMESTAMP__
#   -g0                   — no DWARF (huge non-determinism source)
#   -fno-ident            — drop .comment section (compiler version string)
#   -ffile-prefix-map      — normalise __FILE__ + DWARF paths to "."
#   -fdebug-compilation-dir=.       — DWARF compilation dir
#   -no-canonical-prefixes — don't embed toolchain absolute path
#   -Wl,--build-id=none   — no .note.gnu.build-id
#   -Wl,--no-rosegment    — keep section layout consistent
export SOURCE_DATE_EPOCH=0
export ZERO_AR_DATE=1   # llvm-ar / binutils ar — zero archive member timestamps
DET_C_FLAGS="-g0 -fno-ident -fno-merge-constants -no-canonical-prefixes -ffile-prefix-map=$HERE=. -fdebug-compilation-dir=."
DET_LD_FLAGS="-Wl,--build-id=none -Wl,--no-rosegment"

COMMON_FLAGS=(
    -DCMAKE_TOOLCHAIN_FILE="$STOCK_NDK/build/cmake/android.toolchain.cmake"
    -DANDROID_ABI="$ABI"
    -DANDROID_PLATFORM="android-$API"
    -DCMAKE_BUILD_TYPE=Release
    -DCMAKE_C_FLAGS="$DET_C_FLAGS"
    -DCMAKE_CXX_FLAGS="$DET_C_FLAGS"
    -DCMAKE_EXE_LINKER_FLAGS="$DET_LD_FLAGS"
    -DCMAKE_SHARED_LINKER_FLAGS="$DET_LD_FLAGS"
    -DCMAKE_MODULE_LINKER_FLAGS="$DET_LD_FLAGS"
    -GNinja
)

scrub() {
    # Strip everything inessential from the .so. After this, two .so files
    # produced from the same sources with the same flags should be byte-equal
    # regardless of build host.
    local f="$1"
    "$LLVM_STRIP" --strip-all \
                  --remove-section=.comment \
                  --remove-section=.note \
                  --remove-section=.note.GNU-stack \
                  --remove-section=.note.gnu.gold-version \
                  "$f"
}

build_one() {
    local name="$1"; shift
    local src="$HERE/samples/$name"
    local bld="$HERE/build/$name-$ABI"
    local out="$HERE/expected/$name/$ABI"
    rm -rf "$bld" "$out"
    mkdir -p "$bld" "$out"
    cmake -S "$src" -B "$bld" "${COMMON_FLAGS[@]}" "$@"
    cmake --build "$bld"
    while IFS= read -r so; do
        scrub "$so"
        cp -v "$so" "$out/"
    done < <(find "$bld" -maxdepth 2 -name '*.so')
}

build_one zlib
build_one fmt -DFMT_TEST=OFF -DFMT_DOC=OFF -DBUILD_SHARED_LIBS=ON
build_one jni-hello

echo
echo "=== Goldens (post-scrub) ==="
for so in "$HERE/expected"/*/"$ABI"/*.so; do
    [[ -f "$so" ]] || continue
    printf '%s  %s\n' "$(sha256sum "$so" | awk '{print $1}')" "${so#$HERE/expected/}"
done
