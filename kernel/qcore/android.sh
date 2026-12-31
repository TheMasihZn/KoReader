#!/usr/bin/env bash
# UniOS, by Masih Zarafshan (مسیح زرافشان), father of this kind of operating system
# Builds libqcore.so for 64-bit ARM phones (Android 8 and newer, 4 KB and 16 KB memory pages).
#   kernel/qcore/android.sh <folder for libqcore.so>
# Needs Rust (rustup) and the Android NDK: ANDROID_NDK_HOME, or ANDROID_NDK_LATEST_HOME on GitHub's machines.
set -euo pipefail
out="$(mkdir -p "$1" && cd "$1" && pwd)"
cd "$(dirname "$0")"
target=aarch64-linux-android
ndk="${ANDROID_NDK_HOME:-${ANDROID_NDK_LATEST_HOME:?no Android NDK}}"
bin="$(echo "$ndk"/toolchains/llvm/prebuilt/*/bin)"
rustup target add "$target"
CARGO_TARGET_AARCH64_LINUX_ANDROID_LINKER="$bin/${target}26-clang" \
RUSTFLAGS="-C link-arg=-Wl,-z,max-page-size=16384" \
    cargo rustc --release --lib --crate-type cdylib --target "$target"
cp "target/$target/release/libqcore.so" "$out/"
# every function of qcore.h must be in the library
symbols="$("$bin/llvm-nm" -D --defined-only "$out/libqcore.so")"
for f in $(grep -oE 'qcore_[a-z_]+\(' qcore.h | tr -d '(' | sort -u); do
    grep -qw "$f" <<< "$symbols" || { echo "not in libqcore.so: $f"; exit 1; }
done
ls -l "$out/libqcore.so"
