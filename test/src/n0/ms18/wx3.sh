#!/bin/bash
# wx3.sh: threads (own wasi_thread_start, as in nthr_wasi.s) + raw WASIX imports, under Wasmer.
# Usage: ./wx3.sh            (builds three modes, runs each)
# Override the toolchain if needed:  CLANG=clang-22 SYSROOT=/opt/wasi-sysroot-33.0 ./wx3.sh
# Needs wx3.c and thr.s in the same directory.
CLANG=${CLANG:-clang}
SYSROOT=${SYSROOT:-}
WASMER=${WASMER:-wasmer}
EXTRA=()
[ -n "$SYSROOT" ] && EXTRA+=(--sysroot="$SYSROOT")
cd "$(dirname "$0")" || exit 1
fail=0
echo "clang:   $("$CLANG" --version | head -1)"
echo "sysroot: ${SYSROOT:-(none given, the default of clang)}"
echo "wasmer:  $("$WASMER" --version 2>&1 | head -1)"
for m in 0 1 2; do
  rm -f wx3_$m.wasm
  "$CLANG" --target=wasm32-wasip1-threads "${EXTRA[@]}" -pthread -matomics -O1 -DMODE=$m \
      -Wl,--shared-memory,--import-memory,--max-memory=67108864 wx3.c thr.s -o wx3_$m.wasm || { echo "BUILD FAILED mode $m"; fail=1; continue; }
  echo "=============== MODE $m   (0 = threads only, 1 = WASIX call in main, 2 = WASIX in main and thread + pipe)"
  timeout -s KILL 30 "$WASMER" run wx3_$m.wasm --net > wx3_$m.out 2>&1 < /dev/null
  rc=$?; head -20 wx3_$m.out
  echo "exit $rc"; [ "$rc" -ne 0 ] && fail=1
done
[ $fail -eq 0 ] && echo "ALL PASS" || echo "SOMETHING FAILED"
