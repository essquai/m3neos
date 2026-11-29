#!/bin/bash
# wx6.sh: WASIX socket semantics that TCP.m3 and UDPPosix.m3 rely on (see the header of wx6.c).
# Usage: CLANG=clang-22 SYSROOT=/opt/wasi-sysroot-33.0 ./wx6.sh
# Needs wx6.c and wx6z.c. Neither uses threads or thr.s.
CLANG=${CLANG:-clang}
SYSROOT=${SYSROOT:-}
WASMER=${WASMER:-wasmer}
EXTRA=()
[ -n "$SYSROOT" ] && EXTRA+=(--sysroot="$SYSROOT")
cd "$(dirname "$0")" || exit 1
echo "clang:   $("$CLANG" --version | head -1)"
echo "sysroot: ${SYSROOT:-(none given, the default of clang)}"
echo "wasmer:  $("$WASMER" --version 2>&1 | head -1)"
rm -f wx6.wasm wx6.out
"$CLANG" --target=wasm32-wasip1 "${EXTRA[@]}" -O1 wx6.c -o wx6.wasm || { echo "BUILD FAILED"; exit 1; }
{ timeout -s KILL 60 "$WASMER" run wx6.wasm --net > wx6.out 2>&1 < /dev/null; } 2>/dev/null
rc=$?
cat wx6.out
echo "exit $rc"

echo
echo "=============== zero timeouts (wx6z.c): one run per case, hard kill after 6 s"
rm -f wx6z.wasm
"$CLANG" --target=wasm32-wasip1 "${EXTRA[@]}" -O1 wx6z.c -o wx6z.wasm || { echo "BUILD FAILED (wx6z)"; exit 1; }
names=("" "nanosleep(0)" "nanosleep(1 ms)" "poll(idle pipe, 0 ms)" "poll(idle pipe, 1 ms)" "poll(pipe with data, 0 ms)" "poll(no fds, 0 ms)" "usleep(0)")
for c in 1 2 3 4 5 6 7; do
  { timeout -s KILL 6 "$WASMER" run wx6z.wasm -- $c > wx6z_$c.out 2>&1 < /dev/null; } 2>/dev/null
  rc=$?
  # A case that returns prints a line. Judge by that, not by the exit code: timeout's
  # code for a killed child differs between systems (137 here, 124 on others).
  if [ ! -s wx6z_$c.out ]; then printf '  %-28s HANG (no output; killed after 6 s, exit %s)\n' "${names[$c]}" "$rc"
  else printf '  %-28s ok (%s)\n' "${names[$c]}" "$(tr -d '\n' < wx6z_$c.out)"; fi
done
rm -f wx6z_*.out
