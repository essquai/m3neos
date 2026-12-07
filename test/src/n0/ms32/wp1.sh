#!/bin/bash
# wp1.sh: tests of the wasm32 process shim (ms32): dup, dup2, spawn, waitpid, kill (unix/WASI/WasixProc.c) and
# getsockopt SO_ERROR, name resolution (unix/WASI/WasixNet.c), on Wasmer.  The REAL shim sources are compiled in, from
# a m3neos checkout; the harness stubs only the collector's safe region (stubs.c) and starts the spawner thread itself
# (-DM3WX_STANDALONE), because there is no Modula-3 runtime here.
# Usage: ./wp1.sh child       builds only wp1c.wasm (what the Modula-3 test ms32 needs); needs no SRC
#        SRC=~/essquai/m3neos CLANG=clang SYSROOT=/opt/wasi-sysroot-33.0 WASMER=/opt/wasmer-7.5.0/bin/wasmer ./wp1.sh [MODE ...]
#        WASMER_FLAGS=--llvm ./wp1.sh              the same on the LLVM backend
#        WP1_NAMES=example.com,dns.google ./wp1.sh resolve      real names for the resolve mode (needs a network)
# Needs wp1.c, wp1c.c and stubs.c next to this script.  A full run takes about 40 seconds.
# Writes wp1.wasm, wp1c.wasm, wp1.rep; the scratch directory sub/ is removed at the end.
# Exit status: 0 when every mode finished with 0 failed checks, 1 otherwise.
SRC=${SRC:-$HOME/essquai/m3neos}
CLANG=${CLANG:-clang}
SYSROOT=${SYSROOT:-}
# the sysroot of etc/wasm32, when nothing was given and it is there (without one clang uses the host's /usr/include)
[ -z "$SYSROOT" ] && [ -d /opt/wasi-sysroot-33.0 ] && SYSROOT=/opt/wasi-sysroot-33.0
WASMER=${WASMER:-wasmer}
WASMER_FLAGS=${WASMER_FLAGS:-}
EXTRA=()
[ -n "$SYSROOT" ] && EXTRA+=(--sysroot="$SYSROOT")
if [ "$1" = child ]; then
  cd "$(dirname "$0")" || exit 1
  "$CLANG" --target=wasm32-wasip1 "${EXTRA[@]}" -O1 -Wall wp1c.c -o wp1c.wasm && echo "built wp1c.wasm (mount this directory at /w)"
  exit $?
fi
CORE=$SRC/pkg/neocore/src
[ -f "$CORE/unix/WASI/WasixProc.c" ] || { echo "no WasixProc.c under SRC=$SRC"; exit 1; }
cd "$(dirname "$0")" || exit 1
HERE=$(pwd)
{
echo "wp1 report, $(date -u +%Y-%m-%dT%H:%M:%SZ)"
echo "clang:   $("$CLANG" --version | head -1)"
echo "sysroot: ${SYSROOT:-(none given, the default of clang)}"
echo "wasmer:  $("$WASMER" --version 2>&1 | head -1) ${WASMER_FLAGS:+(flags: $WASMER_FLAGS)}"
echo "host:    $(uname -sm)"
echo "shim:    $CORE/unix/WASI"
} | tee wp1.rep
rm -f wp1.wasm wp1c.wasm
PFLAGS=(--target=wasm32-wasip1-threads "${EXTRA[@]}" -pthread -matomics -mexception-handling -D_WASI_EMULATED_SIGNAL -D_WASI_EMULATED_MMAN -D_WASI_EMULATED_GETPID -O1 -Wall
        -DM3WX_STANDALONE -I"$CORE/unix/WASI" -I"$CORE/runtime/common" -I"$CORE/thread/WTHREAD")
"$CLANG" "${PFLAGS[@]}" wp1.c stubs.c "$CORE/unix/WASI/WasixProc.c" "$CORE/unix/WASI/WasixNet.c" \
    "$CORE/runtime/common/nsyn.c" "$CORE/runtime/common/nsyn_wasm32.c" \
    -lwasi-emulated-signal -lwasi-emulated-mman -lwasi-emulated-getpid \
    -Wl,--shared-memory,--import-memory,--max-memory=67108864 -o wp1.wasm || { echo "BUILD FAILED (wp1)"; exit 1; }
"$CLANG" --target=wasm32-wasip1 "${EXTRA[@]}" -O1 -Wall wp1c.c -o wp1c.wasm || { echo "BUILD FAILED (wp1c.c)"; exit 1; }

# mode : extra wasmer arguments
MODES=(
  "dup:"
  "spawn:"
  "errors:"
  "stdio:"
  "fds:"
  "wait:"
  "kill:"
  "thread:"
  "many:"
  "status:"
  "wd:"
  "resolve:--net"
  "sockerr:--net"
  "nonet:"
)
WANT=("$@")
pass=0; fail=0
for spec in "${MODES[@]}"; do
  IFS=: read -r mode extra <<<"$spec"
  if [ ${#WANT[@]} -gt 0 ]; then
    found=0; for w in "${WANT[@]}"; do [ "$w" = "$mode" ] && found=1; done
    [ $found -eq 0 ] && continue
  fi
  { echo; echo "=============== MODE $mode ${extra:+(wasmer $extra)}"; } | tee -a wp1.rep
  t0=$(date +%s%N)
  [ "$mode" = resolve ] && [ -n "$WP1_NAMES" ] && extra="$extra --env WP1_NAMES=$WP1_NAMES"
  # shellcheck disable=SC2086
  timeout -s KILL 120 "$WASMER" run $WASMER_FLAGS --volume "$HERE:/w" $extra wp1.wasm -- "$mode" </dev/null >wp1.out 2>&1
  rc=$?
  t1=$(date +%s%N)
  tee -a wp1.rep <wp1.out
  if [ $rc -eq 0 ]; then res=PASS; pass=$((pass+1))
  elif [ $rc -eq 137 ]; then res="FAIL (hung: killed after 120 s)"; fail=$((fail+1))
  else res="FAIL (exit $rc: that many checks failed, or a crash)"; fail=$((fail+1)); fi
  echo "--- $mode: exit $rc, $(( (t1 - t0) / 1000000 )) ms wall: $res" | tee -a wp1.rep
done
rm -rf wp1.out sub
echo | tee -a wp1.rep
echo "SUMMARY: $pass passed, $fail failed" | tee -a wp1.rep
[ $fail -eq 0 ]
