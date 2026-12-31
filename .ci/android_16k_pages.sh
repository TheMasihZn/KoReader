#!/usr/bin/env bash
# UniOS, by Masih Zarafshan (مسیح زرافشان), father of this kind of operating system
# 16 KB memory pages (Android 15+): every LOAD segment of every native library must be
# aligned to 16 KB, or the library cannot be mapped on a 16 KB-page phone (and Android shows
# "not 16 KB compatible ... LOAD segment not aligned" for debuggable builds on any phone).
#
# KOReader's Android toolchain is NDK r23, which links with 4 KB alignment. This adds
# -Wl,-z,max-page-size=16384 to koreader-base's Android LDFLAGS (base/Makefile.defs). The same
# LDFLAGS feed LuaJIT (TARGET_LDFLAGS), every third-party library (autotools/meson/CMake) and the
# CMake toolchain file that builds the launcher natives (libluajit-launcher, libioctl), so this
# one line covers libluajit, libkoreader-monolibtic, libsdcv, libluajit-launcher and libioctl.
#
# Idempotent; run from the repository root after `git submodule update`.
# Checked afterwards by .ci/android_16k_check.sh on the built APK.
set -euo pipefail

defs="${1:-base/Makefile.defs}"
flag='-Wl,-z,max-page-size=16384'

if grep -qF -- "${flag}" "${defs}"; then
    echo "16 KB pages: already in ${defs}"
    exit 0
fi
anchor=$'\tLDFLAGS+=-no-canonical-prefixes'
if ! grep -qxF -- "${anchor}" "${defs}"; then
    echo "16 KB pages: anchor line not found in ${defs} (koreader-base changed?)" >&2
    exit 1
fi
sed -i "s|^\tLDFLAGS+=-no-canonical-prefixes\$|&\n\tLDFLAGS+=${flag}|" "${defs}"
grep -qF -- "${flag}" "${defs}"
echo "16 KB pages: added ${flag} to ${defs}"
