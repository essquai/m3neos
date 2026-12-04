#!/bin/sh
# usage: ./x86.sh Hello.mc Boot.ic Main.ic RTHooks.ic RTHooks.mc
# Each IR file goes through the patched m3llhost for i686, then llc.
# X.mc -> X_mc_x86.o and X.ic -> X_ic_x86.o (an interface and a module of
# the same name, like RTHooks, must not collide).
for f in "$@"; do
  b=${f%.*}
  e=${f##*.}
  m3llhost -b -t i686 -o "${b}_${e}_x86.mb" "$f" &&
  llc -mtriple=i686 -mcpu=i686 -relocation-model=static -O0 -filetype=obj \
      "${b}_${e}_x86.mb" -o "${b}_${e}_x86.o" || exit 1
done
