#!/bin/bash
# One experiment: the same exercise under several conditions, the runs taking turns
# (A B C, A B C, ...) so that nothing that changes during the hours of the experiment
# falls on one condition alone. Every run is done by one frozen copy of dwarfshell-check.
#
#   Tests/Trials/run.sh DS4_FOLDER EXERCISE OUT_FOLDER RUNS CONDITION...
#   Tests/Trials/run.sh ../ds4 Tests/Trials/tally ~/trials/search-1 5 nofiles files search
#
# EXERCISE is ledger, prefix or the folder of an exercise of ours; "all" is the whole suite,
# each exercise in a folder of its own inside OUT_FOLDER. The model is the one the folder of
# ds4 is set up with: to measure another model, set ds4 up with it and run this again.
# Each run writes down the model it found. A CONDITION is what the
# agent is given: nofiles, files or search. Run it from the folder of the project, with the
# Dwarfshell app closed: ds4 serves one program at a time.
set -u
[ $# -ge 5 ] || { sed -n 2,14p "$0"; exit 2; }
ds4=$1; exercise=$2; out=$3; runs=$4; shift 4
[ -e "$out" ] && { echo "$out is already there: an experiment gets a new folder"; exit 2; }
if [ "$exercise" = all ]; then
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
swift build --product dwarfshell-check > /dev/null || exit 1
mkdir -p "$out" && cp .build/debug/dwarfshell-check "$out/dwarfshell-check" || exit 1
{ echo "commit: $(git rev-parse HEAD 2>/dev/null)"; echo "started: $(date -u +%Y-%m-%dT%H:%M:%SZ)"; echo "exercise: $exercise"; echo "runs: $runs"; echo "conditions: $*";
  echo "mac: $(sysctl -n machdep.cpu.brand_string 2>/dev/null), $(( $(sysctl -n hw.memsize 2>/dev/null) / 1073741824 )) GB, macOS $(sw_vers -productVersion 2>/dev/null)"; } > "$out/experiment.txt"
for i in $(seq 1 "$runs"); do
    for c in "$@"; do
        "$out/dwarfshell-check" "$ds4" trial "$exercise" "$out/$c-$i" 20 low "$c" > "$out/$c-$i.log" 2>&1
        echo "$c-$i: $(grep -c '^ok ' "$out/$c-$i.log") ok, $(grep -c '^FAIL' "$out/$c-$i.log") failed"
    done
done
echo "ended: $(date -u +%Y-%m-%dT%H:%M:%SZ)" >> "$out/experiment.txt"
python3 "$(dirname "$0")/summary.py" "$out"
