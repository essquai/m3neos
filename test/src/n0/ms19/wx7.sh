#!/bin/bash
# wx7.sh: builds pkg/neocore/src/unix/WASI/WasixNet.c with the project's own WASI m3core.h and runs wx7.c against it.
# Usage: CLANG=clang-22 SYSROOT=/opt/wasi-sysroot-33.0 ./wx7.sh
# Run it inside the m3neos checkout (or set M3NEOS=/path/to/m3neos). Needs wx7.c next to this script.
CLANG=${CLANG:-clang}
SYSROOT=${SYSROOT:-}
WASMER=${WASMER:-wasmer}
EXTRA=()
[ -n "$SYSROOT" ] && EXTRA+=(--sysroot="$SYSROOT")
cd "$(dirname "$0")" || exit 1
HERE=$(pwd)
M3NEOS=${M3NEOS:-$(git rev-parse --show-toplevel 2>/dev/null)}
WASI_DIR=$M3NEOS/pkg/neocore/src/unix/WASI
[ -f "$WASI_DIR/WasixNet.c" ] || { echo "no $WASI_DIR/WasixNet.c (set M3NEOS=...)"; exit 1; }
echo "clang:   $("$CLANG" --version | head -1)"
echo "sysroot: ${SYSROOT:-(none given, the default of clang)}"
echo "wasmer:  $("$WASMER" --version 2>&1 | head -1)"
FLAGS=(--target=wasm32-wasip1-threads "${EXTRA[@]}" -pthread -matomics -mexception-handling -D_WASI_EMULATED_SIGNAL -D_WASI_EMULATED_MMAN -O1 -Wall -I"$WASI_DIR")
rm -f wx7.wasm wx7.out WasixNet.o wx7.o
"$CLANG" "${FLAGS[@]}" -c "$WASI_DIR/WasixNet.c" -o WasixNet.o || { echo "BUILD FAILED: WasixNet.c"; exit 1; }
"$CLANG" "${FLAGS[@]}" -Wno-unused-function -c wx7.c -o wx7.o || { echo "BUILD FAILED: wx7.c"; exit 1; }
"$CLANG" "${FLAGS[@]}" wx7.o WasixNet.o -lwasi-emulated-signal -lwasi-emulated-mman -lwasi-emulated-getpid \
    -Wl,--shared-memory,--import-memory,--max-memory=67108864 -o wx7.wasm || { echo "LINK FAILED"; exit 1; }
{ timeout -s KILL 60 "$WASMER" run wx7.wasm --net > wx7.out 2>&1 < /dev/null; } 2>/dev/null
rc=$?
cat wx7.out
echo "exit $rc"
rm -f wx7.o WasixNet.o
