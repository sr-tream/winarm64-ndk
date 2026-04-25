# Building android-ndk-r26d for Windows on ARM64

End-to-end recipe. Assumes a Linux x86_64 build host (Arch / Cachy /
Ubuntu — anything modern). Final output: a zip of an Android NDK r26d
where every host binary (`clang.exe`, `lld.exe`, `make.exe`, `python3`,
`ndk-stack.exe`, …) is a native ARM64 PE image, ready to run on a
Snapdragon Windows laptop without x64 emulation.

Wall-clock: ~5 min for `checkbuild.py` itself, plus AOSP `repo sync`
(15–30 min, ~37 GB) and llvm-mingw zip download (~120 MB).

## 0. Prerequisites

Build deps:

```bash
# Arch / CachyOS:
sudo pacman -S --needed git python python-poetry repo cmake ninja clang lld \
    llvm bison flex texinfo zip unzip xz bzip2 m4 swig perl base-devel

# Debian / Ubuntu (rough equivalents):
sudo apt install git python3 python3-poetry cmake ninja-build clang lld llvm \
    bison flex texinfo zip unzip xz-utils bzip2 m4 swig build-essential \
    && curl -L https://storage.googleapis.com/git-repo-downloads/repo \
       | sudo install /dev/stdin /usr/local/bin/repo
```

Disk: ~80 GB free for AOSP source + builds. RAM: 16 GB minimum.

## 1. Clone this repo

```bash
git clone <this repo URL> ~/Projects/winarm64-ndk
cd ~/Projects/winarm64-ndk
```

## 2. Get the llvm-mingw aarch64-Windows native zip

The patches expect llvm-mingw release **20231003** (LLVM 17.0.2), which
is the exact LLVM version of AOSP r26d's bundled clang-r487747c. This
matters: anything newer (LLVM 18+) breaks the link step because AOSP's
shipped compiler-rt / libunwind use the legacy merged section layout
that LLVM 17 still understands but LLVM 18+ does not.

```bash
mkdir -p ~/winarm64-ndk-work && cd ~/winarm64-ndk-work
curl -LO https://github.com/mstorsjo/llvm-mingw/releases/download/20231003/llvm-mingw-20231003-ucrt-aarch64.zip
unzip -q llvm-mingw-20231003-ucrt-aarch64.zip
export LLVM_MINGW_AARCH64="$PWD/llvm-mingw-20231003-ucrt-aarch64"
```

## 3. Sync AOSP NDK r26d

```bash
mkdir -p ~/winarm64-ndk-work/aosp-ndk && cd ~/winarm64-ndk-work/aosp-ndk
repo init -u https://android.googlesource.com/platform/manifest \
          -b ndk-r26d --partial-clone
repo sync -c -j$(nproc) --no-clone-bundle --optimized-fetch
export AOSP_NDK_TOP="$PWD"
```

After sync you should have `ndk/`, `prebuilts/`, `bionic/`, `external/`,
`development/`, `toolchain/{make,yasm}` at the top level.

## 4. Apply this repo's patches inside `ndk/`

```bash
cd "$AOSP_NDK_TOP/ndk"
git checkout -b windows-arm64-host
git am ~/Projects/winarm64-ndk/patches/*.patch
git log --oneline -3        # should show two new commits
```

## 5. Stage llvm-mingw as the windows-arm64 prebuilt clang

```bash
cd "$AOSP_NDK_TOP"
~/Projects/winarm64-ndk/stage-windows-arm64-clang.sh
```

This populates
`prebuilts/clang/host/windows-arm64/clang-r487747e/` from
`$LLVM_MINGW_AARCH64`, swapping the wrapper `clang.exe` for the real
`clang-17.exe`, dropping the auto-loaded `.cfg` files (so the NDK's
`--target=aarch64-linux-android21` isn't fought by an injected
`-target aarch64-w64-windows-gnu`), and tossing the unused
`armv7/i686/x86_64/uwp` cross variants.

Sanity output should end with:
```
bin .exe: ~80
bin .dll: ~9
lib/clang/17: yes
python3/: yes
.../bin/clang.exe: PE32+ executable for MS Windows 6.00 (console), ARM64
```

## 6. Bootstrap Poetry env

NDK r26 expects Python 3.10. AOSP ships one. The Poetry venv it sets up
needs `setuptools` and `wheel` — install them offline because the AOSP
prebuilt Python lacks SSL.

```bash
cd "$AOSP_NDK_TOP/ndk"
poetry env use ../prebuilts/python/linux-x86/bin/python3
poetry install --no-interaction
# AOSP prebuilt python has no _ssl, so pip can't fetch from pypi.
# Drop in matching wheels offline:
mkdir -p /tmp/wheels && cd /tmp/wheels
curl -LO 'https://files.pythonhosted.org/packages/ff/97/9dc902414912192d68364cc01cf17e826d259ef9753504b7ae1a256f2e35/setuptools-65.7.0-py3-none-any.whl'
curl -LO 'https://files.pythonhosted.org/packages/fa/7f/4c07234086edbce4a0a446209dc0cb08a19bb206a3ea53b2f56a403f983b/wheel-0.41.3-py3-none-any.whl'
cd "$AOSP_NDK_TOP/ndk"
poetry run pip install --no-deps --no-build-isolation \
    /tmp/wheels/setuptools-65.7.0-py3-none-any.whl \
    /tmp/wheels/wheel-0.41.3-py3-none-any.whl
```

## 7. Run `checkbuild.py`

```bash
cd "$AOSP_NDK_TOP/ndk"
poetry run python checkbuild.py --system windows_arm64 --no-build-tests --package
```

Expected: ~5 min wall clock on a 16-core box. Output lands at
`$AOSP_NDK_TOP/out/dist/`:
- `android-ndk-0-windows-arm64.zip` (~339 MB, the build numbers it `0`
  because of `--build-number` default; rename to taste)
- `android-ndk-0-windows-arm64.tar.br` (~214 MB brotli)

## 8. Smoke test (optional, on Linux)

To confirm the produced NDK is structurally correct without involving a
Windows machine:

```bash
unzip -l "$AOSP_NDK_TOP/out/dist/android-ndk-0-windows-arm64.zip" | wc -l
# count >> 1000

NDK_DIR=$(mktemp -d)
unzip -q "$AOSP_NDK_TOP/out/dist/android-ndk-0-windows-arm64.zip" -d "$NDK_DIR"
file "$NDK_DIR"/android-ndk-r26d/toolchains/llvm/prebuilt/windows-arm64/bin/clang.exe
# expect: PE32+ executable for MS Windows 6.00 (console), ARM64, ...
```

## 9. Functional test (on the Win-on-ARM laptop)

Copy the zip + the test bundle to the laptop:

```bash
cd "$AOSP_NDK_TOP/out/dist"
mkdir -p ~/winarm64-ndk-work/handoff
cp android-ndk-0-windows-arm64.zip   ~/winarm64-ndk-work/handoff/android-ndk-r26d-windows-arm64.zip
cp ~/Projects/winarm64-ndk/tests/build-on-windows-arm64.cmd ~/winarm64-ndk-work/handoff/
cp -r ~/Projects/winarm64-ndk/tests/samples                  ~/winarm64-ndk-work/handoff/
cd ~/Projects/winarm64-ndk/tests && bash fetch-samples.sh
cp -r samples/{zlib,fmt} ~/winarm64-ndk-work/handoff/samples/
```

On the laptop, after unzipping `android-ndk-r26d-windows-arm64.zip` next
to `build-on-windows-arm64.cmd` and `samples/`:

```cmd
build-on-windows-arm64.cmd
```

Output `built\{zlib,fmt,jni-hello}\arm64-v8a\lib*.so` should be valid
ELF aarch64 shared libraries. The `clang.exe` invocation's process arch
in Task Manager should be **ARM64** (not "x64 (Emulated)").

## 10. Optional: build Linux goldens for diffing

If you want to compare your Win-on-ARM build to a Linux build of the same
samples (note: not byte-identical; see the README "Status" section):

```bash
cd ~/Projects/winarm64-ndk
bash tests/fetch-samples.sh
export STOCK_NDK=/path/to/an/extracted/official/android-ndk-r26d   # linux-x86_64
bash tests/build-reference.sh
# goldens land under tests/expected/{zlib,fmt,jni-hello}/arm64-v8a/
```

`tests/compare.sh` will diff the user-side outputs against these
goldens, reporting either MATCH or first-differing offset / symbol
delta.

## Known limitations

- `shader-tools` (`glslc`, `spirv-*`) is skipped for `windows_arm64`.
  shaderc's CMake hard-codes `-lpthreads` (GCC mingw name); llvm-mingw
  uses winpthread implicitly. Use the official x86_64 NDK alongside if
  you need shader compilation.
- `simpleperf` host binaries: only the x86_64 build is shipped (will
  run under emulation if invoked). Not normally needed during builds.
- `yasm.exe` ships as ARM64 native (built by the `yasm` AOSP module),
  but isn't heavily exercised since most users target arm64-v8a.

## Reference: branch / version pins

- AOSP manifest branch: `ndk-r26d`
- NDK version produced: r26d (Pkg.Revision 26.3.0)
- AOSP-shipped clang: `clang-r487747c` (LLVM 17.0.2)
- llvm-mingw release: `20231003` (LLVM 17.0.2)
- Both clang + lld at LLVM 17.0.2 — keeps Android compiler-rt
  layout/ABI compatible across the swap.
