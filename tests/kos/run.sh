#!/bin/sh
# UniOS, by Masih Zarafshan (مسیح زرافشان), father of this kind of operating system
# Runs every headless test from the repo root: sh tests/kos/run.sh   (needs texlua, luajit, python3, gcc for the link test)
cd "$(dirname "$0")/../.."
# KOReader runs LuaJIT (Lua 5.1 syntax): every app file must parse there, not only in texlua (Lua 5.3).
if command -v luajit >/dev/null; then
  bad=0
  for f in $(find frontend/apps/kos plugins/*.koplugin -name '*.lua'); do luajit -b "$f" /dev/null 2>&1 || bad=1; done
  [ $bad = 0 ] && echo "luajit parse: ok" || echo "luajit parse: FAILED"
else echo "luajit parse: skipped (no luajit)"; fi
[ -x /tmp/kosLinkTest ] || gcc -std=c99 -o /tmp/kosLinkTest embedded/kosLink/kosLink.c embedded/kosLink/test.c
fail=0
for t in tests/kos/*.lua; do printf "%s: " "$(basename $t)"; timeout 120 texlua $t 2>&1 | tail -1 | cut -c1-70; [ "${PIPESTATUS:-0}" ] ; done
python3 tests/kos/regtest.py 2>&1 | tail -1
texlua tools/kosSim/sim.lua | tail -1
