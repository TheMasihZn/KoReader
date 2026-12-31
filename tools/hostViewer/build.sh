#!/bin/bash
# UniOS, by Masih Zarafshan (مسیح زرافشان), father of this kind of operating system
# The viewer that UniOS hands out itself (plugins/hostwindows.koplugin/web/uniosWindows.jar). Needs a JDK, 11 or newer.
set -eu
cd "$(dirname "$0")"
OUT=$(mktemp -d)
trap 'rm -rf "$OUT"' EXIT
javac --release 11 -Xlint:all,-serial -d "$OUT" UniosWindows.java Zstd.java
jar --create --file ../../plugins/hostwindows.koplugin/web/uniosWindows.jar --main-class UniosWindows --date 2026-01-01T00:00:00Z -C "$OUT" .
