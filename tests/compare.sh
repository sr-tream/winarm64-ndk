#!/usr/bin/env bash
# Diff the user's Win-on-ARM build outputs against the Linux-host goldens.
# Goal: every .so has the same sha256 as the golden. If not, print detail.
# Usage: compare.sh <path-to-user-built-dir>
set -euo pipefail

HERE="$(cd "$(dirname "$0")" && pwd)"
USER_DIR="${1:-$HERE/built-from-user}"
GOLDEN_DIR="$HERE/expected"
ABI="${ABI:-arm64-v8a}"

LLVM_READELF="${LLVM_READELF:-llvm-readelf}"

fail=0
for path in "$GOLDEN_DIR"/*/"$ABI"/*.so; do
    rel="${path#$GOLDEN_DIR/}"
    user="$USER_DIR/$rel"
    name="$(basename "$rel")"
    if [[ ! -f "$user" ]]; then
        echo "MISSING  $rel"
        fail=1
        continue
    fi
    g_sha=$(sha256sum "$path" | awk '{print $1}')
    u_sha=$(sha256sum "$user" | awk '{print $1}')
    if [[ "$g_sha" == "$u_sha" ]]; then
        echo "MATCH    $rel  $g_sha"
    else
        g_size=$(stat -c %s "$path")
        u_size=$(stat -c %s "$user")
        echo "DIFFER   $rel  golden=$g_sha ($g_size B)  user=$u_sha ($u_size B)"
        fail=1

        # Detail: which sections differ in size?
        diff -u \
            <($LLVM_READELF -WS "$path" | awk 'NR>2 && /\[/ {print $2, $3, $7}') \
            <($LLVM_READELF -WS "$user" | awk 'NR>2 && /\[/ {print $2, $3, $7}') \
            | head -30 || true

        # Detail: symbol-set diff
        if ! diff -q \
            <($LLVM_READELF -W --dyn-syms "$path" | awk '{print $NF}' | sort -u) \
            <($LLVM_READELF -W --dyn-syms "$user" | awk '{print $NF}' | sort -u) \
            > /dev/null; then
            echo "  -> symbol set differs:"
            diff -u \
                <($LLVM_READELF -W --dyn-syms "$path" | awk '{print $NF}' | sort -u) \
                <($LLVM_READELF -W --dyn-syms "$user" | awk '{print $NF}' | sort -u) \
                | head -40 || true
        fi
    fi
done

echo
if [[ $fail -ne 0 ]]; then
    echo "FAIL"
    exit 1
fi
echo "PASS — all .so files byte-identical to goldens."
