#!/bin/bash
# UniOS, by Masih Zarafshan (مسیح زرافشان), father of this kind of operating system
# Works UniOS's windows without a screen: functions/windowTests.function says how.
# docs needs DOCS_ZIP, made by tools/docs.py, book needs BOOK_ZIP, made by tools/book.py pages; they are not in the list either.
# leave (every program closed in every way) is long and not in the list below: LIMIT=400 LEAVE_PART=1/4 … 4/4, each with its own OUT.
#   [SIZE="1812 2000 320"] KO_RUN=<unpacked koreader-linux release> tools/windowTests/run.sh [bookAndEditor|windows|bar|native|room|closed|lists|chooser|rescale|desktop|controls|keyboardLens|drag|thumb|telegram|point|completeness|motion|music|place|modules|fit|blueprint|iconFont|characters|tasks|energy|lock|voice|alm|audit|kept|drawer|inside|leave|executor|record|ask|pieces|themes|share|loads|words|exit|texkeys|newkey|overkb|searchkb|closekb|dock|entropyFrames|swipekb|keys|quantum|sizeleast|statusline|truth|fileshare|hostwindows|corridor|corridorown|panedirty|ownupdate|wall|wallall|wallover|wallpages|wallfull|emptyroom|cluster|animator|handwriting|once|keyboardBlur|grip|grid|low|simrate|timebar|tray|aside|stick|pages|oneset|onecopy|workbar|keptpicture|tablehome|wallrest|wallfar|wallring|wallticks|wallstart|wallboot|onlyvisible|fermions|book|iconOrWord|functioncases|onchange|made|knob|fire|docs]
set -u
DIR=$(cd "$(dirname "$0")" && pwd)
ROOT=$(cd "$DIR/../.." && pwd)
RUN=${KO_RUN:?the folder of an unpacked koreader-linux release, with luajit in it}
OUT=${OUT:-/tmp/windowTests}
mkdir -p "$OUT/empty"
# Several runs at once share $RUN: only what changed is copied, each file whole at once.
(
    flock 9
    cd "$ROOT" && find frontend plugins reader.lua defaults.lua setupkoenv.lua datastorage.lua resources/icons -type f | while IFS= read -r f; do
        cmp -s "$f" "$RUN/$f" || { mkdir -p "$RUN/$(dirname "$f")" && cp -a "$f" "$RUN/$f.new" && mv "$RUN/$f.new" "$RUN/$f"; }
    done
) 9>"$RUN/.copying"
if [ -z "${DISPLAY:-}" ]; then
    Xvfb -displayfd 3 -screen 0 2000x2100x24 3>"$OUT/display" >"$OUT/xvfb.log" 2>&1 & # it looks for a free number itself
    trap "kill $!" EXIT
    for _ in $(seq 50); do [ -s "$OUT/display" ] && break; sleep 0.2; done
    DISPLAY=":$(cat "$OUT/display")"
    export DISPLAY
fi
export QCORE_LIB=${QCORE_LIB:-$ROOT/kernel/qcore/target/release/libqcore.so} # cargo build --release --manifest-path kernel/qcore/Cargo.toml
failed=0
for test in ${1:-bookAndEditor input windows bar native room closed lists chooser rescale desktop controls keyboardLens drag thumb telegram point completeness motion music place modules fit blueprint iconFont characters tasks energy lock voice alm audit kept drawer inside executor record ask pieces themes share loads words exit texkeys newkey overkb searchkb closekb dock entropyFrames swipekb keys quantum sizeleast statusline truth fileshare hostwindows cluster animator handwriting once keyboardBlur grip corridor corridorown panedirty ownupdate onlyvisible wall walldrag wallall wallover wallpages wallfull emptyroom grid low simrate timebar tray aside stick oneset onecopy workbar keptpicture tablehome fire onchange functioncases}; do
    sizes=("1812 2000 320" "720 1700 320" "1400 900 200")
    [ -z "${SIZE:-}" ] || sizes=("$SIZE")
    for size in "${sizes[@]}"; do
        read -r w h dpi <<<"$size"
        tag="$test-${w}x$h"
        home="$OUT/home-$tag"
        rm -rf "$home"; mkdir -p "$home/.config/koreader/patches"
        cat >"$home/.config/koreader/patches/2-test.lua" <<LUA
DIR, OUT, TAG = "$DIR", "$OUT", "$tag"
local UIManager = require("ui/uimanager")
G_reader_settings:saveSetting("kos_update_checked", os.time()) -- no dialog about a new version during the test
if "$test" ~= "record" then local G = require("apps/kos/filegate") G.verdict = function() return "allow" end G.mayRun = G.verdict end -- no question in the middle of a test
G_reader_settings:saveSetting("kos_table_home", "$test" == "tablehome" or "$test" == "wallboot" or "$test" == "fermions") -- the others are about the simple page
if os.getenv("PADDING") then G_reader_settings:saveSetting("kos_padding", tonumber(os.getenv("PADDING"))) end -- the global padding, 0 to 3
do local early = loadfile(DIR .. "/$test.early.lua") if early then early() end end -- what has to be there before UniOS starts
UIManager:scheduleIn(4, function()
    local ok, err = xpcall(function() dofile(DIR .. "/$test.lua") end, debug.traceback)
    if not ok then io.stderr:write("DRIVE FAIL ", tostring(err), "\n") UIManager:quit(1) end
end)
LUA
        standin=
        if [ "$test" = telegram ]; then
            port=$((20000 + RANDOM % 20000))
            python3 "$DIR/telegramStandIn.py" "$port" 2>"$OUT/$tag-standin.log" &
            standin=$!
            export UNIOS_TELEGRAM_STANDIN="http://127.0.0.1:$port"
            sleep 1
        elif [ "$test" = fire ]; then
            port=$((20000 + RANDOM % 20000))
            python3 "$DIR/modelStandIn.py" "$port" 2>"$OUT/$tag-standin.log" &
            standin=$!
            export UNIOS_MODEL_STANDIN="http://127.0.0.1:$port"
            sleep 1
        elif [ "$test" = pieces ]; then
            port=$((20000 + RANDOM % 20000))
            python3 "$DIR/driveStandIn.py" "$port" 2>"$OUT/$tag-standin.log" &
            standin=$!
            export UNIOS_DRIVE_STANDIN="http://127.0.0.1:$port"
            sleep 1
        elif [ "$test" = cluster ] && [ -z "${CLUSTERLIVE:-}" ]; then
            export UNIOS_CLUSTER="$home/cluster"
            python3 "$DIR/clusterStandIn.py" "$UNIOS_CLUSTER" 2>"$OUT/$tag-standin.log" &
            standin=$!
            sleep 1
        fi
        (cd "$RUN" && HOME="$home" KO_MULTIUSER=1 EMULATE_READER_W=$w EMULATE_READER_H=$h EMULATE_READER_DPI=$dpi \
            timeout ${LIMIT:-240} ./luajit reader.lua "$OUT/empty" >"$OUT/$tag.log" 2>&1)
        [ $? != 124 ] || echo "$test ${w}x$h: LIMIT (${LIMIT:-240} s) was over and closed every window; what failed last comes from that"
        [ -z "$standin" ] || kill "$standin"
        grep -a "DRIVE FAIL\|DRIVE ERROR\|luajit:" "$OUT/$tag.log"
        result=$(grep -a -o "[0-9]* checks, [0-9]* failed" "$OUT/$tag.log")
        echo "$test ${w}x$h: ${result:-did not finish, see $OUT/$tag.log}"
        case "$result" in *" 0 failed") ;; *) failed=1 ;; esac
    done
done
exit $failed
