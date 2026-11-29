#!/bin/bash
# wx8.sh: stdio and pipeline probe (fds 0, 1, 2 as pipes and files, slow and vanished readers,
# memory.atomic.wait32 with zero timeouts). Builds wx8.c and runs thirteen cases, each under a hard kill.
# Usage: CLANG=clang-22 SYSROOT=/opt/wasi-sysroot-33.0 WASMER=/opt/wasmer-7.5.0/bin/wasmer ./wx8.sh
# Needs wx8.c next to this script. Takes about 40 seconds. Writes wx8.wasm, wx8.rep, wx8.in, wx8.o in this directory.
CLANG=${CLANG:-clang}
SYSROOT=${SYSROOT:-}
WASMER=${WASMER:-wasmer}
EXTRA=()
[ -n "$SYSROOT" ] && EXTRA+=(--sysroot="$SYSROOT")
cd "$(dirname "$0")" || exit 1
echo "clang:   $("$CLANG" --version | head -1)"
echo "sysroot: ${SYSROOT:-(none given, the default of clang)}"
echo "wasmer:  $("$WASMER" --version 2>&1 | head -1)"
FLAGS=(--target=wasm32-wasip1-threads "${EXTRA[@]}" -pthread -matomics -mexception-handling -D_WASI_EMULATED_SIGNAL -D_WASI_EMULATED_MMAN -O1 -Wall)
rm -f wx8.wasm wx8.rep wx8.in wx8.o
"$CLANG" "${FLAGS[@]}" wx8.c -lwasi-emulated-signal -lwasi-emulated-mman -lwasi-emulated-getpid \
    -Wl,--shared-memory,--import-memory,--max-memory=67108864 -o wx8.wasm || { echo "BUILD FAILED"; exit 1; }

K="timeout -s KILL 30"
W="$WASMER run wx8.wasm --"

show() {   # $1 = description
    echo
    echo "== $1"
    cat wx8.rep 2>/dev/null
    grep -q '^wx8: done' wx8.rep 2>/dev/null || echo "NO COMPLETION: the case hung or was killed"
}

printf hello > wx8.in

: > wx8.rep; printf x | $K $W flags 2>wx8.rep | cat >/dev/null
show "flags: stdin = pipe, stdout = pipe, stderr = file"

: > wx8.rep; $K $W flags 2>wx8.rep >wx8.o <wx8.in
show "flags: stdin = file, stdout = file, stderr = file"

: > wx8.rep; (sleep 1; printf hello; sleep 1) | $K $W stdin pipe 2>wx8.rep >/dev/null
show "stdin pipe: producer writes 'hello' after 1 s, closes after 2 s"

: > wx8.rep; (sleep 1; printf hello; sleep 1) | $K $W stdin pipepoll 2>wx8.rep >/dev/null
show "stdin pipe, poll first and read only when ready (same producer)"

: > wx8.rep; $K $W stdin null 2>wx8.rep >/dev/null </dev/null
show "stdin = /dev/null"

: > wx8.rep; $K $W stdin file 2>wx8.rep >/dev/null <wx8.in
show "stdin = regular file"

: > wx8.rep; $K $W wr1 2>wx8.rep </dev/null | (sleep 2; cat >/dev/null)
show "stdout = pipe to a reader that sleeps 2 s, then drains"

: > wx8.rep; $K $W wr2 >wx8.rep </dev/null 2> >(sleep 2; cat >/dev/null)
sleep 3
show "stderr = pipe to a reader that sleeps 2 s, then drains"

: > wx8.rep; $K $W wr1p 2>wx8.rep </dev/null | (sleep 2; cat >/dev/null)
show "stdout = slow pipe, 4096-byte pieces, poll(POLLOUT) before each"

: > wx8.rep; $K $W wr2p >wx8.rep </dev/null 2> >(sleep 2; cat >/dev/null)
sleep 3
show "stderr = slow pipe, 4096-byte pieces, poll(POLLOUT) before each"

: > wx8.rep; $K $W wc1 2>wx8.rep </dev/null | true
show "stdout = pipe whose reader exited at once"

: > wx8.rep; $K $W wc2 >wx8.rep </dev/null 2> >(true)
sleep 1
show "stderr = pipe whose reader exited at once"

: > wx8.rep; $K $W atomic0 2>wx8.rep >/dev/null </dev/null
show "memory.atomic.wait32 timeouts (zero, 1 ms, 50 ms)"

echo
rm -f wx8.in wx8.o
