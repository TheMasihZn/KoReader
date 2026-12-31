#!/bin/bash
# UniOS, by Masih Zarafshan (مسیح زرافشان), father of this kind of operating system
# The same work in one version of UniOS, measured in processor time (functions/savings.function).
#   tools/savings/run.sh <unpacked koreader-linux release with the version's frontend, plugins and kernel in it> <name>
#   PAIR=1 every combination of the switches (OLD_QCORE=<libqcore.so before the change>), PROF=1 where the time goes,
#   SET='["kos_motion"] = false' one setting more, for the price of a feature
#   SAME=1 how many frames are the same as the one before, TIMERS=1 what wakes UniOS while it rests, SHOT=<png> the page
# A folder for each version: git archive <commit> frontend plugins reader.lua defaults.lua setupkoenv.lua datastorage.lua resources kernel,
# put over a copy of the release without its own frontend and plugins, then cargo build --release in kernel/qcore.
v=$(cd "$1" && pwd) tag=$2 DIR=$(cd "$(dirname "$0")" && pwd); export BENCH_DIR=$DIR
o=${OUT:-/tmp/savings}; h=$o/home-$tag; rm -rf "$h"; mkdir -p "$h/.config/koreader/patches" "$h/books"
echo 'return { ["night_mode"] = false, ["kos_sky"] = "on" }' | sed "s/ }$/, $SET }/" >"$h/.config/koreader/settings.reader.lua" # the page isn't turned round, as on Android
cat >"$h/.config/koreader/patches/2-bench.lua" <<L
local U=require("ui/uimanager")
G_reader_settings:saveSetting("kos_update_checked", os.time())
G_reader_settings:saveSetting("quickstart_shown_version", 999999999999)
local ok,G=pcall(require,"apps/kos/filegate") if ok then G.verdict=function() return "allow" end G.mayRun=G.verdict end
U:scheduleIn(8,function() for i=#U._window_stack,2,-1 do local w=U._window_stack[i].widget if not w.toast then U:close(w) end end
 local f=io.open("/proc/self/stat") local s=f:read("*a"):match("%) (.*)") f:close() local n=0 for w in s:gmatch("%S+") do n=n+1 if n==12 then START_CPU=tonumber(w)*10 elseif n==13 then START_CPU=START_CPU+tonumber(w)*10 end end
 local ok,e=xpcall(function() dofile("$DIR/work.lua") end,debug.traceback) if not ok then io.stderr:write("BENCH FAIL ",e,"\n") U:quit(1) end end)
L
for i in $(seq 400); do echo "Paragraph $i. It was a bright cold day in April, and the clocks were striking thirteen while the wind went round the corner of the street and into every open door of the house."; echo; done >"$h/books/b.txt"
export QCORE_LIB=$v/kernel/qcore/target/release/libqcore.so BOOK=$h/books/b.txt
read -r w hh dpi <<<"${SIZE:-1080 2340 420}"
(cd "$v" && HOME=$h KO_MULTIUSER=1 EMULATE_READER_W=$w EMULATE_READER_H=$hh EMULATE_READER_DPI=$dpi timeout 300 ./luajit reader.lua "$h/books" >"$o/$tag.log" 2>&1)
grep -a "BENCH" "$o/$tag.log" | sed "s/^.*BENCH/$tag/"
