# winarm64-ndk

Patches and tooling to produce a **native Windows-on-ARM64** build of the
Android NDK r26d, instead of the official `windows-x86_64` build that has
to run under x64 emulation on Snapdragon laptops.

## Why this exists

I do most of my Android native work on a Snapdragon X Elite laptop running
Windows on ARM. The official Android NDK ships only `darwin-x86_64`,
`linux-x86_64`, and `windows-x86_64`. There is no `windows-arm64`, so
every `clang.exe` invocation goes through Microsoft Prism x64 emulation —
slower, hotter, and burns more battery than it should.

This repo carries a small AOSP NDK r26d patch series that adds a
`windows_arm64` host target to `checkbuild.py`, plus a staging script that
plugs [llvm-mingw][] (Martin Storsjö's LLVM/Clang/LLD-based mingw-w64
toolchain — it's the only public LLVM build that ships native
aarch64-Windows host binaries) into AOSP's prebuilts tree. Running the
patched `checkbuild.py` then produces an NDK r26d zip whose host binaries
all run natively on ARM64 Windows.

I chose the **drop-in** path (use stock llvm-mingw clang + lld) over the
**rebuild** path (recompile AOSP's downstream LLVM for `aarch64-w64-mingw32`
host) because OLLVM and similar third-party LLVM forks have shown that
AOSP's downstream Clang patches are not load-bearing for typical Android
target builds — pinning the *same LLVM version* (17.0.2) is enough for
the AOSP-shipped Android compiler-rt / libunwind / libatomic to link
correctly. The rebuild path takes hours and isn't necessary.

End result: a 339 MB `android-ndk-r26d-windows-arm64.zip` with native
ARM64 `clang.exe`, `lld.exe`, all `llvm-*` tools, `make.exe`, `python3`,
`ndk-stack.exe`, etc. Validated end-to-end on real Snapdragon X Elite
hardware: zlib, fmt, and a JNI hello-world all build cleanly to the
`arm64-v8a` Android target.

## Disclosure: AI-generated

This patch series and its tooling were authored by [Claude Code][cc] (an
agentic coding tool by Anthropic) under my direction. I reviewed the
result, ran the validation on real Win-on-ARM hardware, and accept
responsibility for it being shipped — but I did not write the patches by
hand. If you spot something that looks AI-shaped (over-defensive
fallbacks, redundant comments, etc.), feel free to send a PR cleaning it
up.

## How to build

See [BUILD.md](BUILD.md). Short version: install build deps and an
`llvm-mingw 20231003` aarch64-Windows zip, `repo init` AOSP at
`ndk-r26d`, `git am patches/*.patch` inside `ndk/`, run
`stage-windows-arm64-clang.sh`, then `python checkbuild.py
--system windows_arm64 --no-build-tests --package`.

## What's in here

- `patches/` — two `git format-patch`-style patches against AOSP
  `platform/ndk` `ndk-r26d`. First adds the `Host.WindowsArm64` enum
  and threads it through the build infra; second patches up edge cases
  the cross-build hits (`shader-tools` skip, missing-file tolerance,
  pytest deadlock workaround).
- `stage-windows-arm64-clang.sh` — drops a llvm-mingw aarch64-Windows
  release into `prebuilts/clang/host/windows-arm64/clang-r487747e/` so
  AOSP's own `Clang` module picks it up.
- `tests/` — three small samples (zlib, fmt, JNI hello), a Linux-side
  reference builder, the `.cmd` to run on the Win-on-ARM laptop, and a
  hash-diff harness. Used to confirm the produced NDK actually builds
  Android code.
- `phase2-llvm-build/` — scripts that cross-compile clang/lld for
  `aarch64-w64-mingw32` from the same LLVM 17.0.2 source AOSP uses for
  the linux-x86 NDK clang-r487747c (with the same patch set applied).
  Replaces the llvm-mingw drop-in with a from-source equivalent. See
  `phase2-llvm-build/README.md` for details.
- `phase3-ollvm-build/` — same as phase 2 plus the `sr-tream/obfuscator`
  release/17.x patch (re-anchored to AOSP's r487747-patched LLVM-17
  tree). Produces an OLLVM-enabled NDK
  (`android-ndk-r26d-windows-arm64-ollvm.zip`); reuses phase-2 stage 0
  and 0.5 unchanged. See `phase3-ollvm-build/README.md`.

## Status

**Phase 1: builds and runs.** Functional cross-host equivalence verified
(symbols, sections, ABI, JNI behavior). Byte-identity with Linux NDK
goldens not achieved — the divergence is purely lld merge-string
ordering between two LLD binaries built against different host C++
runtimes; the `.text` instruction stream is identical except for one
string-offset immediate. Acceptable for the use case.

**Phase 2: validated end-to-end.** ~128 ARM64 PE32+ binaries produced
from `toolchain/llvm-project @ d9f89f4d` + AOSP patches at
`toolchain/llvm_android @ 8443a75f`. Same source, same patch level,
same LLVM version (17.0.2) as the official linux-x86 NDK
clang-r487747c. Tested on a Snapdragon X Elite Windows-on-ARM laptop
(via SSH) — `clang.exe`/`lld.exe` run, the per-API-level wrappers
target Android correctly, and the three samples (`zlib`, `fmt`,
`jni-hello`) cross-compile to identical-size, identical-ABI `.so`
files compared to the linux-x86 goldens. The byte-level delta is one
metadata field in `.note.android.ident` (the embedded NDK build
number) and nothing else.

**v0–v4 are wrong; only the final v5 archive ships.** The earlier
attempts hit a sequence of distinct issues that were each hard to
diagnose remotely; the relevant lessons live in commit messages on
the `phase2-llvm-from-source` branch and in
[phase2-llvm-build/README.md](phase2-llvm-build/README.md).

## License

The patches and scripts here are distributed under the same Apache 2.0
license as the upstream AOSP NDK they apply to. llvm-mingw is also
permissively licensed (see its own LICENSE.txt). Bundled samples (zlib,
fmt) keep their original upstream licenses.

[llvm-mingw]: https://github.com/mstorsjo/llvm-mingw
[cc]: https://claude.com/claude-code
