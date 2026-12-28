#!/bin/zsh
# About 40 s of near-silent checks. They run one after another on purpose:
# the tap captures the whole Mac, so parallel runs would hear each other.
# Usage: run-quick.sh <main uid> <second uid>
set -u
cd "${0:A:h}"
app=${PWD:h:h}/build/m0.noindex/M0Probe.app; bin=$app/Contents/MacOS/M0Probe
logs=$(mktemp -d); E=$1; S=$2
trap 'kill $(jobs -p) 2>/dev/null' EXIT INT TERM
probe() { local n=$1; shift; : > $logs/$n; open -n -W --stdout $logs/$n --stderr $logs/$n $app --args measure "$@" }
tone() { $bin tone --uid $1 --db -50 --seconds $2 > /dev/null 2>&1 }
$bin devices > $logs/before

echo "== 1. volume and mute of the main device vs captured level"
tone $E 11 & sleep 0.5; probe vol --out $E --seconds 9 --tone-hz 1000 & sleep 2
$bin dip --uid $E; sleep 2; cat $logs/vol

echo "== 2. stacked / not stacked"
for st in "" --stacked; do probe lay --out $E --out $S --seconds 1 $st; head -1 $logs/lay; done

echo "== 3. two outputs at different gains"
tone $E 9 & sleep 0.5; probe two --out "$E@0.1" --out "$S@0.02@200" --seconds 7 --tone-hz 1000 --audible &
sleep 4; $bin devices > $logs/during; sleep 5; cat $logs/two
diff $logs/before $logs/during > /dev/null && echo "devices unchanged while running" || diff $logs/before $logs/during

echo "== 4. kill -9 while running"
probe kill --out $E --out $S --seconds 20 & sleep 3
victim=$(pgrep -f "^$bin measure"); echo "pid $victim"; $bin devices | head -1
[[ $victim == <-> ]] && kill -9 $victim
sleep 1; diff $logs/before =($bin devices) && echo "devices and taps back to the starting state"
