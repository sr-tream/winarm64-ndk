set(CMAKE_SYSTEM_NAME Windows)
set(CMAKE_SYSTEM_PROCESSOR aarch64)

set(CMAKE_C_COMPILER_TARGET aarch64-w64-mingw32)
set(CMAKE_CXX_COMPILER_TARGET aarch64-w64-mingw32)
set(CMAKE_ASM_COMPILER_TARGET aarch64-w64-mingw32)

set(CMAKE_SYSROOT $ENV{LLVM_MINGW}/aarch64-w64-mingw32)
set(LLVM_MINGW_BIN $ENV{LLVM_MINGW}/bin)

set(CMAKE_C_COMPILER   $ENV{BOOTSTRAP_CLANG}/clang)
set(CMAKE_CXX_COMPILER $ENV{BOOTSTRAP_CLANG}/clang++)
set(CMAKE_AR           ${LLVM_MINGW_BIN}/llvm-ar)
set(CMAKE_RANLIB       ${LLVM_MINGW_BIN}/llvm-ranlib)
set(CMAKE_NM           ${LLVM_MINGW_BIN}/llvm-nm)
set(CMAKE_STRIP        ${LLVM_MINGW_BIN}/llvm-strip)
set(CMAKE_LINKER       ${LLVM_MINGW_BIN}/ld.lld)
set(CMAKE_RC_COMPILER  ${LLVM_MINGW_BIN}/llvm-rc)
set(CMAKE_DLLTOOL      ${LLVM_MINGW_BIN}/llvm-dlltool)
set(CMAKE_MT           ${LLVM_MINGW_BIN}/llvm-mt)

set(WINCXX_PREFIX $ENV{WINCXX_PREFIX})
set(_xflags
    "--target=aarch64-w64-mingw32"
    "--sysroot=${CMAKE_SYSROOT}"
    "-rtlib=compiler-rt"
    "--unwindlib=libunwind"
    "-stdlib=libc++"
    "-resource-dir=$ENV{CLANG17_RESOURCE_DIR}"
    # Use llvm-mingw's ld.lld (LLVM 22) instead of AOSP's clang-r487747c-
    # bundled lld (LLVM 17). The 17.0.2 lld emits a malformed
    # import-by-ordinal-0 entry when resolving _assert against llvm-mingw's
    # libucrt.a; the host loader then fails the .exe with
    # STATUS_ORDINAL_NOT_FOUND (0xC0000138). Fixed in lld 22.
    "-fuse-ld=$ENV{LLVM_MINGW}/bin/ld.lld"
    "-Wno-unused-command-line-argument"
    "-nostdinc++"
    "-cxx-isystem ${WINCXX_PREFIX}/include/aarch64-w64-mingw32/c++/v1"
    "-cxx-isystem ${WINCXX_PREFIX}/include/c++/v1"
)
string(REPLACE ";" " " _xflags_str "${_xflags}")

set(CMAKE_C_FLAGS_INIT   "${_xflags_str}")
set(CMAKE_CXX_FLAGS_INIT "${_xflags_str}")
set(CMAKE_ASM_FLAGS_INIT "${_xflags_str}")

set(_lflags
    "-fuse-ld=$ENV{LLVM_MINGW}/bin/ld.lld"
    "-rtlib=compiler-rt"
    "--unwindlib=libunwind"
    "-stdlib=libc++"
    "-static-libstdc++"
    "-Wl,--dynamicbase"
    "-Wl,--nxcompat"
    "-Wl,--high-entropy-va"
    # Reproducibility: zero out the COFF TimeDateStamp so two builds of
    # the same source produce byte-identical .exe / .dll. Without this,
    # consecutive links differ at one 16-byte row (the timestamp) in
    # the PE header.
    "-Wl,--no-insert-timestamp"
    # WINCXX_PREFIX/lib/aarch64-w64-mingw32 ships our own libunwind.dll.a so
    # the linker resolves -lunwind to OUR libunwind.dll (built from the same
    # patched LLVM-17 source as clang itself). Listed BEFORE the llvm-mingw
    # sysroot lib dir so we win over llvm-mingw's libunwind.{a,dll.a}.
    # Static linking llvm-mingw's libunwind.a triggers STATUS_DLL_INIT_FAILED
    # at process load on Windows-on-ARM (its global ctors / TLS callbacks
    # assume DLL context). Going dynamic with our matching libunwind.dll
    # bundled next to the tools sidesteps that.
    "-L${WINCXX_PREFIX}/lib/aarch64-w64-mingw32"
    "-L${CMAKE_SYSROOT}/lib"
    "-L$ENV{CLANG17_RESOURCE_DIR}/lib/windows"
)
string(REPLACE ";" " " _lflags_str "${_lflags}")

set(CMAKE_EXE_LINKER_FLAGS_INIT    "${_lflags_str}")
set(CMAKE_SHARED_LINKER_FLAGS_INIT "${_lflags_str}")
set(CMAKE_MODULE_LINKER_FLAGS_INIT "${_lflags_str}")

set(CMAKE_FIND_ROOT_PATH ${CMAKE_SYSROOT})
set(CMAKE_FIND_ROOT_PATH_MODE_PROGRAM NEVER)
set(CMAKE_FIND_ROOT_PATH_MODE_LIBRARY ONLY)
set(CMAKE_FIND_ROOT_PATH_MODE_INCLUDE ONLY)
set(CMAKE_FIND_ROOT_PATH_MODE_PACKAGE ONLY)
