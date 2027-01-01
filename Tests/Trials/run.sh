#!/bin/bash
# One experiment: the same exercise under several conditions, the runs taking turns
# (A B C, A B C, ...) so that nothing that changes during the hours of the experiment
# falls on one condition alone. Every run is done by one frozen copy of dwarfshell-check.
#
#   Tests/Trials/run.sh DS4_FOLDER EXERCISE OUT_FOLDER RUNS CONDITION...
#   Tests/Trials/run.sh ../ds4 Tests/Trials/tally ~/trials/files-1 5 nofiles files
#
# EXERCISE is ledger, prefix or the folder of an exercise of ours; "all" is the whole suite,
# each exercise in a folder of its own inside OUT_FOLDER. The model is the one the folder of
# ds4 is set up with: to measure another model, set ds4 up with it and run this again.
# Each run writes down the model it found.
#
# An experiment that was stopped goes on where it was when OUT_FOLDER is the same and the
# other arguments too: it uses the copy of the program it started with, keeps the runs that
# ended, and puts a run that was cut short in OUT_FOLDER/stopped before doing it again. A CONDITION is what the
# agent is given: nofiles (commands only), files (the tools for files too, as in the app) or
# carry (also the files used last, put back after each summary). Run it from the folder of the project, with the
# Dwarfshell app closed: ds4 serves one program at a time. A request has 20 minutes, or MINUTES.
set -u
[ $# -ge 5 ] || { sed -n 2,19p "$0"; exit 2; }
ds4=$1; exercise=$2; out=$3; runs=$4; shift 4
minutes=${MINUTES:-20}
resumed=
if [ -e "$out" ] && [ "$exercise" != all ]; then
    [ -x "$out/dwarfshell-check" ] && grep -qx "conditions: $*" "$out/experiment.txt" 2>/dev/null && grep -qx "runs: $runs" "$out/experiment.txt" \
        || { echo "$out is already there, and is not this experiment stopped half way: an experiment gets a new folder"; exit 2; }
    resumed=1
    minutes=$(sed -n "s/^minutes: //p" "$out/experiment.txt"); minutes=${minutes:-20}
fi
if [ "$exercise" = all ]; then
    [ -e "$out" ] && { echo "$out is already there: an experiment gets a new folder"; exit 2; }
    mkdir -p "$out" || exit 1
    for e in ledger prefix "$(dirname "$0")"/*/; do
        [ -e "$e/grade.py" ] || [ "$e" = ledger ] || [ "$e" = prefix ] || continue
        "$0" "$ds4" "$e" "$out/$(basename "$e")" "$runs" "$@" || exit 1
    done
    exit 0
fi
case "$exercise" in ledger|prefix) ;; *) exercise=$(cd "$exercise" && pwd) || exit 2
    python3 "$exercise/prove.py" > /dev/null || { echo "the grader of $exercise does not prove: python3 $exercise/prove.py"; exit 2; } ;;
esac
[ -z "$(git status --porcelain -- Sources Tests/Trials workshop 2>/dev/null)" ] || echo "warning: the code has changes that are not committed; the experiment cannot be repeated from a commit"
if [ -n "$resumed" ]; then
    echo "resumed: $(date -u +%Y-%m-%dT%H:%M:%SZ)" >> "$out/experiment.txt"
else
swift build --product dwarfshell-check > /dev/null || exit 1
mkdir -p "$out" && cp .build/debug/dwarfshell-check "$out/dwarfshell-check" || exit 1
{ echo "commit: $(git rev-parse HEAD 2>/dev/null)"; echo "started: $(date -u +%Y-%m-%dT%H:%M:%SZ)"; echo "exercise: $exercise"; echo "runs: $runs"; echo "conditions: $*"; echo "minutes: $minutes";
  echo "mac: $(sysctl -n machdep.cpu.brand_string 2>/dev/null), $(( $(sysctl -n hw.memsize 2>/dev/null) / 1073741824 )) GB, macOS $(sw_vers -productVersion 2>/dev/null)"; } > "$out/experiment.txt"
fi
for i in $(seq 1 "$runs"); do
    for c in "$@"; do
        if [ -e "$out/$c-$i" ]; then
            python3 -c 'import json,sys; sys.exit(0 if len(json.load(open(sys.argv[1]))["requests"]) == len(json.load(open(sys.argv[2]))) else 1)' "$out/$c-$i/trace.json" "$out/$c-$i/exercise/turns.json" 2>/dev/null && continue
            mkdir -p "$out/stopped" && mv "$out/$c-$i" "$out/$c-$i.log" "$out/stopped/" && echo "cut short and done again: $c-$i" >> "$out/experiment.txt"
        fi
        "$out/dwarfshell-check" "$ds4" trial "$exercise" "$out/$c-$i" "$minutes" low "$c" > "$out/$c-$i.log" 2>&1
        echo "$c-$i: $(grep -c '^ok ' "$out/$c-$i.log") ok, $(grep -c '^FAIL' "$out/$c-$i.log") failed"
    done
done
echo "ended: $(date -u +%Y-%m-%dT%H:%M:%SZ)" >> "$out/experiment.txt"
python3 "$(dirname "$0")/summary.py" "$out"
