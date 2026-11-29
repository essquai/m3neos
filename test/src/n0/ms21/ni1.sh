#!/bin/sh
# ni1.sh -- build and run the reactor harness.  Usage: ni1.sh <m3neos checkout> <sdk sysroot> [wasmer]
# e.g.  ./ni1.sh ~/essquai/m3neos /opt/wasi-sysroot-33.0 /opt/wasmer-7.5.0/bin/wasmer
SRC=${1:?m3neos checkout}/pkg/neocore/src; SR=${2:?sysroot}; WM=${3:-wasmer}
CC=${CC:-clang}
D=$(cd "$(dirname "$0")" && pwd)
OUT=${TMPDIR:-/tmp}/ni1.$$; mkdir -p $OUT
set -e
$CC --target=wasm32-wasip1-threads --sysroot=$SR -pthread -matomics -mexception-handling -O1 \
  -D_WASI_EMULATED_SIGNAL -D_WASI_EMULATED_MMAN -I$SRC/thread/WTHREAD -I$SRC/runtime/common -I$SRC/unix/WASI \
  $D/ni1.c $D/stubs.c $SRC/thread/WTHREAD/nior.c $SRC/runtime/common/nsyn.c $SRC/runtime/common/nsyn_wasm32.c ${WASIXNET:-$D/WasixNet.c} \
  -lwasi-emulated-signal -lwasi-emulated-mman -lwasi-emulated-getpid \
  -Wl,--shared-memory,--import-memory,--max-memory=67108864 -o $OUT/ni1.wasm
for m in pipe react; do
  echo "== $m"; timeout -s KILL 60 $WM run $OUT/ni1.wasm -- $m </dev/null || echo "(exit $?)"
done
