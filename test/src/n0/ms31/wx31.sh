#!/bin/bash
# wx31.sh: the WASIX probes behind the process half of M8 (register 93), name resolution (88),
# getsockopt and SO_ERROR (89) and the error shown without --net (91), on Wasmer.
# Builds wx31.c (the parent, wasm32-wasip1-threads) and wx31c.c (the child, plain wasm32-wasip1) and runs
# every mode of wx31.c under a hard kill, with the directory mounted at /w (a spawn needs an absolute path).
# Usage: CLANG=clang-22 SYSROOT=/opt/wasi-sysroot-33.0 WASMER=/opt/wasmer-7.5.0/bin/wasmer ./wx31.sh [MODE ...]
#        WASMER_FLAGS=--llvm ./wx31.sh      the same on the LLVM backend (Cranelift is the default)
#        NAME_HOSTS=example.com,dns.google ./wx31.sh resolve       extra real names (comma-separated) for the resolve mode
# Needs wx31.c and wx31c.c next to this script.  A full run takes about 60 seconds (about 3 minutes with --llvm).
# Writes wx31.wasm, wx31c.wasm, wx31.rep (the whole report), and the scratch files wx31.tmp and notwasm.txt
# (both removed at the end).  Modes named on the command line run alone.
# Exit status: 0 when every mode finished as expected, 1 otherwise.
CLANG=${CLANG:-clang}
SYSROOT=${SYSROOT:-}
WASMER=${WASMER:-wasmer}
WASMER_FLAGS=${WASMER_FLAGS:-}
EXTRA=()
[ -n "$SYSROOT" ] && EXTRA+=(--sysroot="$SYSROOT")
cd "$(dirname "$0")" || exit 1
HERE=$(pwd)
{
echo "wx31 report, $(date -u +%Y-%m-%dT%H:%M:%SZ)"
echo "clang:   $("$CLANG" --version | head -1)"
echo "sysroot: ${SYSROOT:-(none given, the default of clang)}"
echo "wasmer:  $("$WASMER" --version 2>&1 | head -1) ${WASMER_FLAGS:+(flags: $WASMER_FLAGS)}"
echo "host:    $(uname -sm)"
} | tee wx31.rep
rm -f wx31.wasm wx31c.wasm
PFLAGS=(--target=wasm32-wasip1-threads "${EXTRA[@]}" -pthread -matomics -mexception-handling -D_WASI_EMULATED_SIGNAL -D_WASI_EMULATED_MMAN -D_WASI_EMULATED_GETPID -O1 -Wall)
"$CLANG" "${PFLAGS[@]}" wx31.c -lwasi-emulated-signal -lwasi-emulated-mman -lwasi-emulated-getpid \
    -Wl,--shared-memory,--import-memory,--max-memory=67108864 -o wx31.wasm || { echo "BUILD FAILED (wx31.c)"; exit 1; }
"$CLANG" --target=wasm32-wasip1 "${EXTRA[@]}" -O1 -Wall wx31c.c -o wx31c.wasm || { echo "BUILD FAILED (wx31c.c)"; exit 1; }

# mode : extra wasmer arguments : expected exit status : what the exit status means when it is not 0
MODES=(
  "ids::0:"
  "dup::0:"
  "dup2::0:"
  "renum::0:"
  "spawn::0:"
  "spawn2:--env WX31_P=parent:0:"
  "exitsweep::0:"
  "spawnio::0:"
  "spawnfd::0:"
  "join::0:"
  "sig::0:"
  "sigblocked::0:"
  "orphan::0:"
  "spawnthr::0:"
  "thrmatrix::0:"
  "thrdie::0:"
  "many::0:"
  "fdscan::0:"
  "argstat::0:"
  "fork1::79:the process ends with status 79 when proc_fork is called in a plain module"
  "fork0::79:the process ends with status 79 when proc_fork is called in a plain module"
  "forkenv::0:"
  "forkenvthr::0:"
  "exec::0:the process is replaced by the child, so nothing after proc_exec4 runs"
  "resolve:--net:0:"
  "sockopt:--net:0:"
  "nonet::0:"
)
WANT=("$@")
pass=0; info=0; fail=0
for spec in "${MODES[@]}"; do
  IFS=: read -r mode extra want why <<<"$spec"
  if [ ${#WANT[@]} -gt 0 ]; then
    found=0; for w in "${WANT[@]}"; do [ "$w" = "$mode" ] && found=1; done
    [ $found -eq 0 ] && continue
  fi
  {
    echo
    echo "=============== MODE $mode ${extra:+(wasmer $extra)}"
  } | tee -a wx31.rep
  t0=$(date +%s%N)
  [ "$mode" = resolve ] && [ -n "$NAME_HOSTS" ] && extra="$extra --env WX31_NAMES=$NAME_HOSTS"
  # shellcheck disable=SC2086
  timeout -s KILL 120 "$WASMER" run $WASMER_FLAGS --volume "$HERE:/w" $extra wx31.wasm -- "$mode" </dev/null >wx31.out 2>&1
  rc=$?
  t1=$(date +%s%N)
  cat wx31.out | tee -a wx31.rep
  if [ $rc -eq "$want" ] && [ "$want" -eq 0 ]; then
    res=PASS; pass=$((pass+1))
  elif [ $rc -eq "$want" ]; then
    res="INFO ($why)"; info=$((info+1))
  elif [ $rc -eq 137 ]; then
    res="FAIL (hung: killed after 120 s)"; fail=$((fail+1))
  else
    res="FAIL (exit $rc, wanted $want)"; fail=$((fail+1))
  fi
  echo "--- $mode: exit $rc, $(( (t1 - t0) / 1000000 )) ms wall: $res" | tee -a wx31.rep
done
rm -f wx31.out wx31.tmp notwasm.txt
echo | tee -a wx31.rep
echo "SUMMARY: $pass passed, $info informational, $fail failed" | tee -a wx31.rep
[ $fail -eq 0 ]
