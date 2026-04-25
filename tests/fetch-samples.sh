#!/usr/bin/env bash
# Fetch the third-party test samples (zlib, fmt) at the pinned commits
# the goldens were produced against. jni-hello is checked into this repo.
set -euo pipefail
HERE="$(cd "$(dirname "$0")" && pwd)"
cd "$HERE/samples"

if [[ ! -d zlib ]]; then
    git clone --depth=1 -b v1.3.1 https://github.com/madler/zlib.git zlib
fi
if [[ ! -d fmt ]]; then
    git clone --depth=1 -b 10.2.1 https://github.com/fmtlib/fmt.git fmt
fi

# Drop the nested .git so they don't appear as submodules of this repo.
rm -rf zlib/.git fmt/.git

echo "Samples ready under $HERE/samples/{zlib,fmt,jni-hello}"
