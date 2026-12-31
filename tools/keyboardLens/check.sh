#!/bin/sh
# UniOS, by Masih Zarafshan (مسیح زرافشان), father of this kind of operating system
# Checks the translations of apps/kos/lens.lua (doc/keyboardLens) against its own answers.
#   KOTLINC=/path/to/kotlinc/bin/kotlinc CANVASKIT=/path/to/node_modules/canvaskit-wasm tools/keyboardLens/check.sh
# Without them only the JavaScript is checked. Needs node, and Java for Kotlin.
cd "$(dirname "$0")/../.." || exit 1
[ -z "$KOTLINC" ] && exec node tools/keyboardLens/check.js
jar="${TMPDIR:-/tmp}/keyboardLens.jar"
"$KOTLINC" -nowarn doc/keyboardLens/KeyboardLens.kt tools/keyboardLens/Check.kt -include-runtime -d "$jar" || exit 1
exec node tools/keyboardLens/check.js "$CANVASKIT" "$jar"
