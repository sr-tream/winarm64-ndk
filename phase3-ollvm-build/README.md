# Phase-3 build: clang/lld for windows-arm64 with OLLVM (obfuscator-llvm)

This directory builds the same windows-arm64 NDK host toolchain as
phase 2, but with the [obfuscator-llvm](https://github.com/sr-tream/obfuscator)
passes integrated into clang. The output is functionally a drop-in
replacement for the phase-2 archive — Android target ABI is unchanged,
and unobfuscated code paths produce bit-identical output to phase-2 — but
the new `clang` binary additionally accepts the OLLVM `-mllvm` options
(`-mllvm -fla`, `-mllvm -sub`, `-mllvm -bcf`, `-mllvm -split`, `-mllvm
-sobf`) and the corresponding function-attribute annotations.

## Why phase 3

Earlier OLLVM experiments at this org rebuilt **vanilla** LLVM 17 with the
obfuscator patch set and dropped the resulting binaries into a stock NDK
toolchain dir. That worked partially — exceptions sometimes walked
through OLLVM-built shared objects without firing the matching `catch`
block, ending in `abort()` instead. The cause was driver/runtime drift:
AOSP applies a sizeable patch set on top of upstream LLVM 17.0.2 (default
flags for Android, driver behavior, backend tweaks, EH plumbing
adjustments) and the vanilla compiler did not have those.

Phase 2 already proved we can rebuild the **AOSP-patched** clang/lld
from the exact source the official linux-x86 NDK clang-r487747c was
built from. Phase 3 just stacks the OLLVM patch on top of that same
patched tree. Result: the obfuscation passes run inside a clang driver
that matches the rest of the NDK byte-for-byte on the Android-target
side.

## OLLVM patch source

Upstream: `sr-tream/obfuscator` `release/17.x` branch (a single
`obfuscator.patch` against vanilla LLVM-17). The patch in
`patches/0001-obfuscator-llvm-17-aosp-adapted.patch` is that same patch
re-anchored to AOSP's `toolchain/llvm-project @ d9f89f4d` after the
`r487747` patch set has been applied. Two hunks needed manual
adjustment:

* `llvm/CMakeLists.txt` — upstream's hunk flips `LLVM_ENABLE_LLD` from
  OFF to ON. We drive the linker via explicit `-fuse-ld=...` flags
  instead, so this hunk is dropped (no behavior change).
* `llvm/lib/Passes/PassBuilderPipelines.cpp` — upstream's hunk anchors
  the new obfuscation `cl::opt`s to a backport (`cl::opt<bool>
  EnableMemProfContextDisambiguation`) that AOSP's r487747 set does not
  carry. We keep the same insertion site, anchored to the
  `AttributorRun` `cl::opt` block instead.

`heroims/obfuscator` `patches` branch was used as a reference for
understanding which obfuscator integration points changed when LLVM
migrated from the legacy pass manager (`PassManagerBuilder.cpp`) to the
new pass manager (`PassBuilder.cpp` + `PassBuilderPipelines.cpp` +
`PassRegistry.def`). The release/17.x patch we pull is already
new-pass-manager based, which matches AOSP's
`LLVM_ENABLE_NEW_PASS_MANAGER=TRUE` default, so no migration was needed
on our side.

## Pipeline

1. **Stage 0** + **Stage 0.5** are reused from phase 2. The OLLVM
   patches don't touch tablegens or the win-libcxx/libunwind runtimes,
   so those byproducts are bit-identical and the existing
   `$ROOT/install/stage0` and `$ROOT/install/win-libcxx-aarch64` are
   used as-is. (`build-all.sh` skips them when present.)

2. **Apply OLLVM patch** — `apply-ollvm.sh` copies
   `$ROOT/llvm-project-patched` → `$ROOT/llvm-project-ollvm` and applies
   `patches/0001-...patch` on top.

3. **Stage 1 cross-build** — same as phase 2 but with
   `SRC=$ROOT/llvm-project-ollvm`. Reuses
   `phase2-llvm-build/build-stage1-winarm64.sh` and the same
   `winarm64.cmake` toolchain file. Produces the OLLVM-enabled
   clang/lld for `aarch64-w64-mingw32`.

4. **Package** — `package-ollvm.sh` is structurally identical to
   `phase2-llvm-build/package-phase2.sh`, but emits
   `android-ndk-r26d-windows-arm64-ollvm.zip`.

## Run

Same env vars as phase 2:

```bash
export ROOT=/some/scratch                                   # already-set up phase-2 root
export AOSP_NDK_TOP=$HOME/aosp-ndk
export LLVM_MINGW=/opt/llvm-mingw
export CLANG17_RESOURCE_DIR=$ROOT/scratch/clang-resource/17
export V1_ZIP=/path/to/android-ndk-r26d-windows-arm64.zip   # phase-1 archive

./build-all.sh
```

Output: `$ROOT/dist/android-ndk-r26d-windows-arm64-ollvm.zip`.

## Reproducibility

Inherits phase 2's `-Wl,--no-insert-timestamp` discipline. Two runs with
the same OLLVM-patched source produce byte-identical binaries for code
paths that don't take any obfuscation flags. Obfuscation passes that
draw from the AES/random PRNG (i.e. `-fla`, `-sub`, `-bcf`, `-split`,
`-sobf` without an explicit `--seed=` / `--aesSeed=`) will of course
produce different code each invocation; pass `-mllvm --seed=...` to make
those reproducible.

## Validation

Smoke tests on the Snapdragon X Elite Windows-on-ARM laptop (Win11
26200 ARM64, accessed over SSH):

* `clang.exe --version` reports `clang version 17.0.0`, target
  `aarch64-w64-windows-gnu` — same driver as phase 2, no regressions.
* `opt.exe --print-passes | grep ^obf-` lists all five expected
  passes: `obf-fla`, `obf-sub`, `obf-bcf`, `obf-split`, `obf-str`.
* `aarch64-linux-android21-clang.cmd --version` runs through the per-API
  wrapper and reports `Target: aarch64-unknown-linux-android21`.
* End-to-end test compiles a sample `.c` with `-O2 -fPIC -shared` and
  six flag variants. The compiler exits cleanly each time and prints
  `Apply <pass> obfuscation for <function>` lines for the touched
  functions. `.so` sizes:
  | flags | size | disasm |
  |---|---|---|
  | baseline | 6400 B | 5965 B |
  | `-mllvm -fla` | 7288 B | 13201 B |
  | `-mllvm -sub` | 7024 B | 11286 B |
  | `-mllvm -bcf` | 8288 B | 13731 B |
  | all four global | 13936 B | 66083 B |
  | annotations only | 6792 B | 8288 B |
* `llvm-objdump -d` confirms code-shape change. E.g. for the
  `plain_compute` function:
  - baseline: `cmn w1, #0xb; eor w8, w2, w0; sub w9, w0, w1; csel ...`
    — straight `if`/`else` codegen.
  - `-mllvm -fla`: starts with `mov w10, #0x8f0; mov w11, #0xec17;`
    immediate-constant moves — the dispatch state values that
    control-flow flattening uses to drive its switch-based dispatch
    table. Function body is ~2.2× more instructions.

## Usage

OLLVM options can be applied two ways:

```c
// Per-function attribute
__attribute__((annotate("fla sub bcf"))) int sensitive_function(int x);
```

```bash
# Globally via clang flags
$ANDROID_NDK_HOME/toolchains/llvm/prebuilt/windows-arm64/bin/clang \
    --target=aarch64-linux-android21 \
    -O2 -mllvm -fla -mllvm -sub -mllvm -bcf \
    -shared -fPIC code.c -o libcode.so
```

**Obfuscation only runs at `-O1` or higher.** The OLLVM passes are
inserted into the new pass manager's `buildModuleOptimizationPipeline`,
which doesn't run at `-O0`. If you build a debug target, the flags and
annotations are silently ignored (which is also the right thing for
debuggability).

See the [upstream README](https://github.com/sr-tream/obfuscator) for
the full option list (split_num, sub_loop, bcf_prob, etc.).
