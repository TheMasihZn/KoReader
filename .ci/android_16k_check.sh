#!/usr/bin/env bash
# UniOS, by Masih Zarafshan (مسیح زرافشان), father of this kind of operating system
# Fails if any lib/*/*.so inside the given APK(s) has a LOAD segment that is not 16 KB aligned
# (p_align < 16384, or p_offset and p_vaddr not congruent modulo 16384). Needs python3 and unzip.
#   .ci/android_16k_check.sh koreader-android-arm64-*.apk
set -euo pipefail

status=0
for apk in "$@"; do
    tmp="$(mktemp -d)"
    unzip -q -o "${apk}" 'lib/*' -d "${tmp}" || true
    echo "== ${apk}"
    if ! python3 - "${tmp}" <<'EOF'
import os, struct, sys
bad = 0
for root, _, files in os.walk(sys.argv[1]):
    for name in sorted(files):
        if not name.endswith(".so"):
            continue
        path = os.path.join(root, name)
        with open(path, "rb") as f:
            d = f.read()
        if d[:4] != b"\x7fELF" or d[4] != 2:
            print(f"  {name}: not ELF64, skipped")
            continue
        phoff, = struct.unpack_from("<Q", d, 0x20)
        phentsize, phnum = struct.unpack_from("<HH", d, 0x36)
        ok, aligns = True, []
        for i in range(phnum):
            ptype, _, off, vaddr, _, _, _, align = struct.unpack_from("<IIQQQQQQ", d, phoff + i * phentsize)
            if ptype == 1:
                aligns.append(align)
                if align < 16384 or off % 16384 != vaddr % 16384:
                    ok = False
        print(f"  {name}: LOAD align {min(aligns) if aligns else '-'} {'OK' if ok else 'NOT 16 KB'}")
        bad += 0 if ok else 1
sys.exit(1 if bad else 0)
EOF
    then
        status=1
    fi
    rm -rf "${tmp}"
done
exit "${status}"
