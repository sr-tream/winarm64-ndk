@echo off
setlocal enabledelayedexpansion
:: Run this on the Windows-on-ARM laptop AFTER unzipping our ported NDK.
:: Goal: produce .so files that are BYTE-IDENTICAL to the Linux goldens.
:: Layout next to this script:
::   .\android-ndk-r26d\        (our ported NDK)
::   .\samples\zlib\
::   .\samples\fmt\
::   .\samples\jni-hello\
:: After it finishes, zip up .\built\ and send it back.

set "NDK=%~dp0android-ndk-r26d"
set "ANDROID_NDK_HOME=%NDK%"
set "ANDROID_NDK_ROOT=%NDK%"
set "PATH=%NDK%;%NDK%\toolchains\llvm\prebuilt\windows-arm64\bin;%NDK%\prebuilt\windows-arm64\bin;%PATH%"
set "LLVM_STRIP=%NDK%\toolchains\llvm\prebuilt\windows-arm64\bin\llvm-strip.exe"

set "ABI=arm64-v8a"
set "API=21"

:: Determinism (must match build-reference.sh exactly).
set "SOURCE_DATE_EPOCH=0"
set "ZERO_AR_DATE=1"
set "DET_C_FLAGS=-g0 -fno-ident -fno-merge-constants -no-canonical-prefixes -ffile-prefix-map=%~dp0=. -fdebug-compilation-dir=."
set "DET_LD_FLAGS=-Wl,--build-id=none -Wl,--no-rosegment"

echo === Sanity ===
echo PROCESSOR_ARCHITECTURE=%PROCESSOR_ARCHITECTURE%
clang --version || (echo CLANG MISSING & exit /b 1)
clang -dumpmachine
echo.

call :build_one zlib       || exit /b 1
call :build_one fmt "-DFMT_TEST=OFF" "-DFMT_DOC=OFF" "-DBUILD_SHARED_LIBS=ON" || exit /b 1
call :build_one jni-hello  || exit /b 1

echo.
echo === Outputs (post-scrub) ===
for /r "%~dp0built" %%F in (*.so) do (
  for /f %%H in ('certutil -hashfile "%%F" SHA256 ^| findstr /r "^[0-9a-f]"') do echo %%H  %%F
)
echo.
echo Done. Please zip "%~dp0built" and send it back.
exit /b 0

:build_one
set "NAME=%~1"
shift
set "EXTRA="
:collect_extra
if not "%~1"=="" ( set "EXTRA=!EXTRA! %~1" & shift & goto collect_extra )

set "SRC=%~dp0samples\%NAME%"
set "BLD=%~dp0build\%NAME%-%ABI%"
set "OUT=%~dp0built\%NAME%\%ABI%"
if exist "%BLD%" rmdir /s /q "%BLD%"
if exist "%OUT%" rmdir /s /q "%OUT%"
mkdir "%BLD%" 2>nul
mkdir "%OUT%" 2>nul

cmake -S "%SRC%" -B "%BLD%" ^
  -DCMAKE_TOOLCHAIN_FILE="%NDK%\build\cmake\android.toolchain.cmake" ^
  -DANDROID_ABI=%ABI% ^
  -DANDROID_PLATFORM=android-%API% ^
  -DCMAKE_BUILD_TYPE=Release ^
  -DCMAKE_C_FLAGS="%DET_C_FLAGS%" ^
  -DCMAKE_CXX_FLAGS="%DET_C_FLAGS%" ^
  -DCMAKE_EXE_LINKER_FLAGS="%DET_LD_FLAGS%" ^
  -DCMAKE_SHARED_LINKER_FLAGS="%DET_LD_FLAGS%" ^
  -DCMAKE_MODULE_LINKER_FLAGS="%DET_LD_FLAGS%" ^
  -GNinja %EXTRA%
if errorlevel 1 exit /b 1

cmake --build "%BLD%"
if errorlevel 1 exit /b 1

for /r "%BLD%" %%F in (*.so) do (
  "%LLVM_STRIP%" --strip-all --remove-section=.comment --remove-section=.note --remove-section=.note.GNU-stack --remove-section=.note.gnu.gold-version "%%F"
  copy /y "%%F" "%OUT%\" >nul
)
exit /b 0
