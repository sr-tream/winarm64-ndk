# Phase-2 build: clang/lld for windows-arm64 from AOSP source

This directory holds scripts that cross-compile the LLVM/clang/lld host
binaries shipped in the NDK from the **same source AOSP uses for the
official linux-x86 NDK clang-r487747c**, instead of using the llvm-mingw
prebuilt drop-in that phase-1 ships.

## Why phase 2

The phase-1 NDK uses `/opt/llvm-mingw` clang/lld binaries renamed and
re-staged as the windows-arm64 host toolchain. That works, and the Android
target runtimes (compiler-rt, libc++, libunwind, libc++abi for
`*-linux-android` triples) are byte-identical to the linux-x86 NDK because
they're host-agnostic.

What phase 1 does **not** guarantee is that the host clang driver itself
matches the AOSP-patched clang. AOSP applies a set of patches on top of
upstream LLVM 17.0.2 (cherry-picks from later trunk plus Android-specific
fixes). Those patches affect things like driver behavior, default
flags for Android targets, and a few backend tweaks. Phase-2 closes that
gap by building clang/lld from `toolchain/llvm-project @ d9f89f4d` with
the patches at `toolchain/llvm_android @ 8443a75f` (svn `r487747`)
applied — i.e. the exact source the official linux-x86 clang-r487747c
prebuilt was built from.

The phase-2 archive **only changes host LLVM binaries**. Per-API
clang wrappers, sysroot, Android target runtimes, and headers are taken
unchanged from the phase-1 archive — they're host-agnostic and were
already byte-identical to the linux-x86 NDK before phase 2.

## Pipeline

The build runs in four stages on a Linux x86_64 host:

1. **Stage 0** — native Linux build of just the LLVM/clang tablegens
   (`llvm-tblgen`, `clang-tblgen`, `clang-pseudo-gen`,
   `clang-tidy-confusable-chars-gen`, `llvm-config`). These are needed at
   build time during the cross-build (CMake invokes them to generate
   sources from `.td` files). Bootstrap compiler: AOSP linux-x86
   clang-r487747c.

2. **Stage 0.5** — cross-build of `libc++`, `libc++abi`, and
   `libunwind` for `aarch64-w64-mingw32` from the same patched LLVM-17
   source. libc++/libc++abi build static and get embedded into
   `clang.exe`. libunwind builds shared (`libunwind.dll`) and the
   downstream binaries link against its import lib, picking up the DLL
   at runtime. We can't reuse llvm-mingw's own libc++ here because its
   headers require clang ≥ 20, while we're bootstrapping with clang-17.
   Static-linking llvm-mingw's `libunwind.a` works at link time but is
   inadvisable in practice — testing showed an unrelated v2-era
   regression that prompted this rebuild, and shipping a libunwind
   that exactly matches our clang's expectations is just safer.

3. **Stage 1** — actual cross-build of `clang`, `lld`, and
   `clang-tools-extra` for `aarch64-w64-mingw32`. Statically linked
   against the stage-0.5 libc++. Produces ~128 ARM64 PE32+ executables
   after the package step strips orphaned wrappers.

   **Important: the link is driven by llvm-mingw's `ld.lld` (LLVM 22+),
   not the lld bundled with the AOSP linux-x86 clang-r487747c (lld
   17.0.2).** The 17.0.2 lld has a bug where, when resolving `_assert`
   against llvm-mingw's `libucrt.a`, it emits an
   import-by-ordinal-0 entry for `api-ms-win-crt-runtime-l1-1-0.dll`
   in the produced binary. The Windows-on-ARM loader rejects that with
   `STATUS_ORDINAL_NOT_FOUND` (`0xC0000138`). Fixed in lld 22; we pin
   the path explicitly via `-fuse-ld=$LLVM_MINGW/bin/ld.lld` in the
   toolchain flags, and we deliberately do **not** pass
   `-DLLVM_USE_LINKER=lld` to CMake (LLVM appends an unqualified
   `-fuse-ld=lld` when that's set, which would override our pinned
   path back to AOSP's lld 17).

4. **Package** — extract the phase-1 NDK archive, delete the v1 LLVM
   binaries and DLLs, drop in the phase-2 binaries, bundle our
   `libunwind.dll` next to `clang.exe`, copy the windows-aarch64
   `libclang_rt.builtins-aarch64.a` into `lib/clang/17/lib/windows/`,
   strip llvm-mingw target wrappers / mingw binutils that the NDK
   doesn't invoke, and repack as
   `android-ndk-r26d-windows-arm64-phase2.zip`.

## Requirements

* AOSP NDK repo workspace synced for `ndk-r26d` (provides bootstrap
  clang-r487747c, cmake, ninja, python prebuilts under
  `prebuilts/{clang,cmake,build-tools,python}/...`).
* `toolchain/llvm-project` checked out at commit
  `d9f89f4d16663d5012e5c09495f3b30ece3d2362` and patched per
  `toolchain/llvm_android` (`8443a75fcd5c80245b194f6510b98a11098fe7fe`,
  svn `r487747`) using
  `external/toolchain-utils/llvm_tools/patch_manager.py`. (See the
  `Apply patches` step below.)
* llvm-mingw install (any recent release with `aarch64-w64-mingw32/`
  sysroot — we used release `20231003`, LLVM 17.0.2, but newer works too;
  it's only used for the `.h` headers and Windows import libs).
* A scratch resource-dir cloned from clang-r487747c's `lib/clang/17`
  with `libclang_rt.builtins-aarch64.a` (from
  `<llvm-mingw>/lib/clang/<ver>/lib/windows/`) added under
  `lib/windows/`.
* The phase-1 NDK archive at `$V1_ZIP` (we ship one as the
  `r26d-v0.1` GitHub release).

## Apply patches

The AOSP patch set is applied via
`external/toolchain-utils/llvm_tools/patch_manager.py`:

```bash
git clone https://android.googlesource.com/platform/external/toolchain-utils
PYTHONPATH=$PWD/toolchain-utils/llvm_tools \
$AOSP_NDK_TOP/prebuilts/python/linux-x86/bin/python3.10 \
  toolchain-utils/llvm_tools/patch_manager.py \
  --svn_version 487747 \
  --patch_metadata_file $LLVM_ANDROID/patches/PATCHES.json \
  --src_path $SRC \
  --failure_mode fail
```

(where `$LLVM_ANDROID` is a checkout of `toolchain/llvm_android` at the
pinned revision and `$SRC` is a fresh copy of `toolchain/llvm-project`
at `d9f89f4d`.)

## Run

Set the env vars and invoke `build-all.sh`:

```bash
export ROOT=/some/scratch
export SRC=$ROOT/llvm-project-patched
export AOSP_NDK_TOP=$HOME/aosp-ndk     # the repo workspace from BUILD.md
export LLVM_MINGW=/opt/llvm-mingw
export CLANG17_RESOURCE_DIR=$ROOT/scratch/clang-resource/17
export V1_ZIP=/path/to/android-ndk-r26d-windows-arm64.zip   # phase-1 archive

./build-all.sh
```

Output: `$ROOT/dist/android-ndk-r26d-windows-arm64-phase2.zip` (~1.1 GB
because everything is statically linked — a future iteration can switch
to `LLVM_BUILD_LLVM_DYLIB=ON` for a much smaller archive).

## Reproducibility

The build is deterministic: two consecutive runs of the full pipeline
on the same source produce byte-identical `.exe` and `.dll` outputs
(verified by sha256). The key flag is
`-Wl,--no-insert-timestamp` in the cross link flags — without it, the
COFF `TimeDateStamp` field varies per link and every binary differs
in one 16-byte row of its PE header. The `.zip` archive itself has
zip-internal timestamps, so its sha256 will vary across packagings,
but the contents inside are reproducible.

## Validation

Verified on a Snapdragon X Elite Windows-on-ARM laptop (Win11 build
26200, native ARM64, accessed over SSH):

* `clang.exe --version` runs and reports
  `clang version 17.0.0, Target: aarch64-w64-windows-gnu`.
* `aarch64-linux-android21-clang.cmd --version` runs through the per-API
  wrapper and reports `Target: aarch64-unknown-linux-android21`.
* `llvm-strip.exe --version`, `llvm-objdump.exe`, `llvm-readelf.exe`
  etc. all run.
* End-to-end cross compile: `clang --target=aarch64-linux-android21
  -shared -fPIC tiny.c -o tiny-a.so` produces a valid
  `EM_AARCH64 SharedObject` linking against `libdl.so` / `libc.so`.
* Sample build (`zlib`, `fmt`, `jni-hello` via the existing
  `tests/build-on-windows-arm64.cmd`): all three produce identical-size
  `.so` files compared to the linux-x86 NDK goldens. Same exported
  function set, same `NEEDED` libs. The byte-level diff is exactly one
  16-byte row inside `.note.android.ident` — the embedded NDK build
  number metadata, which neither affects code nor ABI. Acceptable.

## Known regressions vs phase 1

* **No `lldb`** — phase-2 stage-1 currently doesn't build lldb. Use
  the phase-1 archive if you need on-device lldb.
* **Larger archive** — 1.1 GB vs phase-1's 339 MB because of static
  linking. Each tool (clang, clangd, clang-tidy, …) embeds its own copy
  of the LLVM/clang code.
* **No mingw target wrappers** — phase-2 strips
  `aarch64-w64-mingw32-*.exe`, `clang-target-wrapper.exe`, and the
  `gcc.exe` / `g++.exe` / `c++.exe` / `cc.exe` / `c11.exe` / `c99.exe`
  aliases. NDK's Android-target build flow doesn't reference any of
  them; if you were using the NDK as a general-purpose Windows-on-ARM
  mingw cross compiler (not just for Android), keep the phase-1
  archive on hand.
