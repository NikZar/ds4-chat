"""What an experiment found: every run, then each condition, then each condition against the first.

    python3 Tests/Trials/summary.py EXPERIMENT_FOLDER

The folder is the one Tests/Trials/run.sh made: a folder for each run, named CONDITION-NUMBER.
Nothing here decides anything: it counts, and says when a difference could be chance.
"""

import json
import math
import pathlib
import re
import statistics
import sys


def load(folder):
    found = {}
    for trace in sorted(pathlib.Path(folder).glob("*/trace.json")):
        m = re.match(r"(.+)-(\d+)\Z", trace.parent.name)
        if not m:
            continue
        t = json.loads(trace.read_text())
        t["name"] = trace.parent.name
        found.setdefault(m.group(1), []).append(t)
    return found


def measures(t):
    """The measures of one run. `whole` says whether all four requests were done and graded."""
    rs = t["requests"]
    last = rs[-1]
    return {
        "whole": len(rs) == 4 and all(r.get("graded") for r in rs),
        "solved": len(rs) == 4 and last["checks"] > 0 and last["passed"] == last["checks"],
        "checks": sum(r["passed"] for r in rs) / max(sum(r["checks"] for r in rs), 1),
        "full requests": sum(1 for r in rs if r["checks"] and r["passed"] == r["checks"]),
        "tokens": sum(r["tokens"] for r in rs),
        "steps": sum(r["calls"] for r in rs),
        "failed steps": sum(r["failed"] for r in rs),
        "repeats": sum(r["sameAsBefore"] for r in rs),
        "pauses": sum(r["pauses"] for r in rs),
        "summaries": sum(r["summaries"] for r in rs),
        "out of time": sum(1 for r in rs if r["outOfTime"]),
        "context": max(r["context"] for r in rs),
        "seconds": sum(r["seconds"] for r in rs),
    }


def fisher(a, b, c, d):
    """How likely a split at least this uneven is by chance: a of a+b against c of c+d, two-sided."""
    def p(a, b, c, d):
        return math.comb(a + b, a) * math.comb(c + d, c) / math.comb(a + b + c + d, a + c)
    here = p(a, b, c, d)
    total = 0.0
    for x in range(0, min(a + b, a + c) + 1):
        y, z, w = a + b - x, a + c - x, d - a + x
        if y < 0 or z < 0 or w < 0:
            continue
        q = p(x, y, z, w)
        if q <= here + 1e-12:
            total += q
    return min(total, 1.0)


def spread(values):
    values = sorted(values)
    return f"{statistics.median(values):,.0f} ({values[0]:,.0f}-{values[-1]:,.0f})"


def main(folder):
    runs = load(folder)
    if not runs:
        print("no runs in", folder)
        return 1
    info = pathlib.Path(folder) / "experiment.txt"
    if info.exists():
        print(info.read_text().strip())
    stamps = {(t.get("program", "?"), t.get("exercise", "?"), t.get("model", "?"), t.get("context"), t.get("effort")) for ts in runs.values() for t in ts}
    print("program, exercise, model, context, effort:", "; ".join(" ".join(map(str, s)) for s in sorted(stamps, key=str)))
    if len(stamps) > 1:
        print("WARNING: the runs were not all made by the same program on the same exercise: they cannot be compared.")
    print()
    print("Every run (checks passed at each request):")
    table = {}
    for condition, ts in runs.items():
        table[condition] = [measures(t) for t in ts]
        for t, m in zip(ts, table[condition]):
            marks = " ".join(f"{r['passed']}/{r['checks']}" for r in t["requests"])
            print(f"  {t['name']:<14} {marks:<28} tokens {m['tokens']:>6,}  steps {m['steps']:>3}  failed {m['failed steps']:>2}  pauses {m['pauses']}"
                  f"  context {m['context']:>6,}{'' if m['whole'] else '  NOT WHOLE'}{'  out of time' if m['out of time'] else ''}")
    print()
    print("Each condition: median (least-most)")
    names = list(runs)
    for condition in names:
        ms = table[condition]
        print(f"  {condition}: {len(ms)} runs, solved {sum(m['solved'] for m in ms)} of {len(ms)}, "
              f"requests with full marks {sum(m['full requests'] for m in ms)} of {4 * len(ms)}")
        for key in ("tokens", "steps", "failed steps", "pauses", "summaries", "context"):
            print(f"      {key:<13} {spread([m[key] for m in ms])}")
    print()
    base = names[0]
    for other in names[1:]:
        a, b = table[base], table[other]
        sa, sb = sum(m["solved"] for m in a), sum(m["solved"] for m in b)
        p = fisher(sa, len(a) - sa, sb, len(b) - sb)
        ta, tb = sorted(m["tokens"] for m in a), sorted(m["tokens"] for m in b)
        apart = ta[-1] < tb[0] or tb[-1] < ta[0]
        print(f"{other} against {base}:")
        print(f"  solved {sb} of {len(b)} against {sa} of {len(a)}: a split like this comes by chance {p:.0%} of the times"
              f"{' -> could be chance' if p > 0.05 else ' -> unlikely to be chance'}")
        print(f"  tokens: median {statistics.median(tb):,.0f} against {statistics.median(ta):,.0f} ({statistics.median(tb) / statistics.median(ta) - 1:+.0%}); "
              f"{'the two ranges do not touch' if apart else 'the ranges overlap -> no difference shown'}")
    if min(len(ms) for ms in table.values()) < 5:
        print("\nFewer than 5 runs for a condition: enough to find mistakes in the experiment, not to say what a change does.")
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1] if len(sys.argv) > 1 else "."))
