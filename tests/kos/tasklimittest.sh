#!/bin/bash
# UniOS, by Masih Zarafshan (مسیح زرافشان), father of this kind of operating system
# frontend/apps/kos/tasklimit.sh with real processes (Linux; needs mksh, which is Android's shell, gcc and 4 cores). About 20 s.
cd "$(dirname "$0")/../.." || exit 1
T=$(mktemp -d); LIMIT=$PWD/frontend/apps/kos/tasklimit.sh
trap 'kill $(jobs -p) 2>/dev/null; pkill -f "$T" ; rm -rf "$T"' EXIT
exec 2>/dev/null
failed=0; check() { [ "$1" = yes ] && echo "ok   $2" || { echo "FAIL $2"; failed=1; }; }
printf '#include <pthread.h>\nstatic volatile long x;static void*f(void*a){for(;;)x++;}int main(){pthread_t t;pthread_create(&t,0,f,0);pthread_create(&t,0,f,0);f(0);}' >"$T/spin.c"
gcc -O1 -pthread "$T/spin.c" -o "$T/libllamaserver.so"
printf '#!/bin/bash\n"%s/libllamaserver.so" inner & wait\n' "$T" >"$T/libproot.so"
printf '#!/bin/bash\nsleep 30 & wait\n' >"$T/part"
chmod +x "$T"/*
ticks() { awk '{print $14+$15}' "/proc/$1/stat"; }
allowed() { awk '/Cpus_allowed_list/{print $2}' "/proc/$1/status"; }
printf 'slice\t600\t1\t/my model.gguf \ntree\t1000\t1\t/Paint:/unios/app \nown\t2000\t3\t %s:djai \n' zn.app >"$T/rules"
mksh "$LIMIT" "$T/rules" "$T" & L=$!
sleep 1
"$T/libllamaserver.so" -m "/x/my model.gguf" & M=$!
"$T/libproot.so" -b /Paint:/unios/app & P=$!
(exec -a "$T/part" bash "$T/part" zn.app:djai) & A=$!
sleep 3
a=$(ticks $M); b=$(ticks $L); sleep 10; a=$(($(ticks $M) - a)) b=$(($(ticks $L) - b))
echo "model: $a thousandths of a core, wanted 600; the limiter itself: $b"
check "$([ $a -ge 540 ] && [ $a -le 660 ] && echo yes)" "a model keeps its share"
check "$([ $b -lt 100 ] && echo yes)" "keeping it costs little"
check "$([ "$(allowed $P)$(allowed "$(pgrep -P $P)")" = 00 ] && echo yes)" "a program and its child are on one core"
check "$([ "$(allowed $A)" = 0-1 ] && echo yes)" "a part is on two cores"
check "$([ "$(allowed "$(pgrep -P $A)")" = "$(allowed $$)" ] && echo yes)" "what the part started is not"
kill $L; sleep 0.3
check "$(grep -q ' [RS] ' <(cut -d' ' -f1-4 /proc/$M/stat) && echo yes)" "the model goes on when the limiter ends"
kill -STOP $M; mksh "$LIMIT" "$T/rules" "$T" & L=$!
sleep 1.5; a=$(ticks $M); sleep 1
check "$([ $(($(ticks $M) - a)) -gt 20 ] && echo yes)" "a new limiter frees what a killed one left stopped"
mksh "$LIMIT" "$T/rules" "$T" & N=$!
sleep 4; check "$([ ! -d /proc/$L ] && [ -d /proc/$N ] && echo yes)" "the newer limiter takes over"
exit $failed
