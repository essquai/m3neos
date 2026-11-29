#!/bin/bash
# wx4.sh: blocking WASIX socket calls in a spawned thread (see the header of wx4.c).
# Usage: CLANG=clang-22 SYSROOT=/opt/wasi-sysroot-33.0 ./wx4.sh
# Needs wx4.c and thr.s (the one from the first test) in the same directory.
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
desc=("" "UDP recv_from blocked, woken by sendto" "TCP accept blocked, woken by connect" "INFO: UDP recv_from blocked, main closes the fd" "TCP accept blocked, main returns" "INFO: TCP accept blocked, main closes the fd" "INFO: TCP accept blocked, main shuts the socket down" "INFO: UDP recv_from blocked, main shuts the socket down" "pipe read blocked, woken by write" "pipe read blocked, woken by close of the write end (EOF)" "INFO: pipe read blocked, main closes the read end" "poll() on {UDP socket, pipe} blocked, woken by write to the pipe")
for m in 1 2 4 8 9 11 3 5 6 7 10; do
  rm -f wx4_$m.wasm wx4_$m.out
  "$CLANG" --target=wasm32-wasip1-threads "${EXTRA[@]}" -pthread -matomics -O1 -DMODE=$m \
      -Wl,--shared-memory,--import-memory,--max-memory=67108864 wx4.c thr.s -o wx4_$m.wasm || { echo "BUILD FAILED mode $m"; fail=1; continue; }
  echo "=============== MODE $m: ${desc[$m]}"
  t0=$(date +%s%N)
  timeout -s KILL 30 "$WASMER" run wx4_$m.wasm --net > wx4_$m.out 2>&1 < /dev/null
  rc=$?; t1=$(date +%s%N)
  head -30 wx4_$m.out
  echo "exit $rc, $(( (t1 - t0) / 1000000 )) ms wall"
  [ "$rc" -ne 0 ] && fail=1
done
[ $fail -eq 0 ] && echo "ALL PASS" || echo "SOMETHING FAILED"
