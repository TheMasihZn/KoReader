# UniOS, by Masih Zarafshan (مسیح زرافشان), father of this kind of operating system
# Keeps programs under their limit of processing (functions/taskLimits.function). One small process of its own, so that a
# limit also holds while UniOS sleeps or draws. Started by apps/kos/tasks.lua; written for Android's shell (mksh, 32-bit numbers).
#
#   sh tasklimit.sh <rules> <folder>
#
# A line of the rules: how <tab> thousandths of a core <tab> mask of cores (hex) <tab> text that is in its command line
#   slice   the process gets its share of time: it is stopped as long as it is over it. For the engines of models: their
#           threads wait for each other by spinning, so fewer cores would make them many times slower, short stops do not.
#   tree    the process and all it started run on the cores of the mask only (Linux programs: stopping them breaks proot)
#   own     the same for the process alone (Android's processes: stopping them would look like a program that hangs)
rules=$1 dir=$2
me=$$ tab='	' all=0
[ -r "$rules" ] || exit 1

set -A how; set -A mc; set -A mask; set -A text
n=0
while IFS="$tab" read -r a b c d; do
    [ -n "$d" ] || continue
    how[n]=$a mc[n]=$b mask[n]=$c text[n]=$d n=$((n + 1))
done <"$rules"
[ $n -gt 0 ] || exit 0
echo $me >"$dir/pid"

# one mask with every core of the phone
for c in /sys/devices/system/cpu/cpu[0-9]*; do all=$((all * 2 + 1)); done
[ $all -gt 0 ] || all=255

# waiting without starting a program: reading from a pipe into which nobody writes
pipe=$dir/wait.$me
if mkfifo "$pipe" 2>/dev/null && exec 3<>"$pipe"; then
    rm -f "$pipe"
    pause() { read -r -t $1 nothing <&3; } 2>/dev/null
else
    pause() { sleep $1; }
fi

set -A share; set -A credit; set -A used; set -A held # by process: its share now, what it may still use, its ticks, stopped by us
sliced=
free() { for p in $sliced; do kill -CONT $p; done 2>/dev/null; }
trap 'free; exit 0' TERM INT HUP
trap free EXIT

stat() { # → $state $parent $ticks
    IFS= read -r line 2>/dev/null <"/proc/$1/stat" || return 1
    fields ${line##*) }
}
fields() { state=$1 parent=$2 ticks=$((${12} + ${13})); }

command() { # → $said: the words of its command line with a space around each
    said=' '
    while IFS= read -r -d '' word; do said="$said$word "; done 2>/dev/null <"/proc/$1/cmdline"
}

cores() { # process, mask in hex: only when it may use a core outside of the mask
    may=
    while IFS="$tab" read -r a b; do [ "$a" = Cpus_allowed: ] && may=${b##*,} && break; done 2>/dev/null <"/proc/$1/status"
    [ -n "$may" ] || return
    [ $((16#$may & ~16#$2)) = 0 ] || taskset -ap $2 $1 >/dev/null 2>&1
}

look() { # finds the processes of every rule
    read -r a <"$dir/pid" && [ "$a" != $me ] && exit 0 # a newer one has taken over
    set -A rule; set -A up
    pids= found= pids_ruled=0
    for d in /proc/[0-9]*; do
        p=${d#/proc/}
        [ $p != $me ] && stat $p || continue
        command $p
        [ "$said" != " " ] || continue
        up[p]=$parent pids="$pids $p"
        i=0
        while [ $i -lt $n ]; do
            case "$said" in *"${text[i]}"*) rule[p]=$i; break ;; esac
            i=$((i + 1))
        done
    done
    for p in $pids; do
        i=${rule[p]:-} q=$p steps=0
        while [ -z "$i" ] && [ $steps -lt 40 ]; do # what a limited Linux program started
            q=${up[q]:-} steps=$((steps + 1))
            [ -n "$q" ] || break
            i=${rule[q]:-}
            [ -n "$i" ] && [ "${how[i]}" != tree ] && { [ $steps = 1 ] && [ "${how[i]}" = own ] && widen $p; i=; break; }
        done
        [ -n "$i" ] || continue
        pids_ruled=1
        if [ "${how[i]}" = slice ]; then
            found="$found $p"
            if [ -z "${share[p]:-}" ]; then
                stat $p || continue
                share[p]=${mc[i]} credit[p]=0 used[p]=$ticks held[p]=0
                kill -CONT $p 2>/dev/null # an earlier limiter may have been ended in the wrong moment
                widen $p
            fi
        else cores $p ${mask[i]}; fi
    done
    for p in $sliced; do case "$found " in *" $p "*) ;; *) unset share[p] ;; esac; done
    sliced=$found
}
widen() { # a child of a limited process begins with that one's cores
    w=
    while IFS="$tab" read -r a b; do [ "$a" = Cpus_allowed: ] && w=${b##*,} && break; done 2>/dev/null <"/proc/$1/status"
    [ -n "$w" ] && [ $((16#$w)) != $all ] && taskset -ap $(printf %x $all) $1 >/dev/null 2>&1
}

clock() { # → $now in milliseconds, starting again every 27 hours
    t=$EPOCHREALTIME
    s=${t%.*} f=${t#*.}
    now=$(((1${s#"${s%?????}"} - 100000) * 1000 + 1${f%"${f#???}"} - 1000))
}

clock; before=$now last= again=0 age=0 seen=0 pids_ruled=0
while :; do
    # twice a second only the names in /proc are read; the processes themselves when these changed, and every three seconds
    # (fifteen while none of them runs)
    if [ $((age - seen)) -ge 450 ] || [ -z "$last" ]; then
        set -- /proc/[0-9]*; names="$*" seen=$age
        [ "$names" = "$last" ] || again=2 last=$names
    fi
    if [ $again -gt 0 ] || [ $age -ge $((pids_ruled ? 3000 : 15000)) ]; then look; again=$((again - 1)) age=0 seen=0; [ $again -ge 0 ] || again=0; fi
    clock; dt=$((now - before)) before=$now
    [ $dt -ge 0 ] || dt=50
    age=$((age + dt))
    [ $dt -le 1000 ] || dt=1000
    wait=0.5
    for p in $sliced; do
        stat $p || { last=; continue; }
        did=$((ticks - ${used[p]})) used[p]=$ticks
        m=${share[p]}
        c=$((${credit[p]} + m * dt - did * 10000)) # a tick is 10 ms of one core
        [ $c -le $((m * 200)) ] || c=$((m * 200))
        [ $c -ge $((m * -1000)) ] || c=$((m * -1000)) # never stopped for longer than a second
        credit[p]=$c
        if [ ${held[p]} = 1 ]; then
            wait=0.05
            [ $c -lt 0 ] || { kill -CONT $p; held[p]=0; }
        else
            [ $did = 0 ] || wait=0.05
            [ $c -ge 0 ] || { kill -STOP $p; held[p]=1; wait=0.05; }
        fi 2>/dev/null
    done
    pause $wait
done
