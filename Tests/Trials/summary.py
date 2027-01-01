"""What an experiment found: every run, then each condition, then each condition against the first one named.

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
        turns = trace.parent / "exercise" / "turns.json"
        t["asked"] = len(json.loads(turns.read_text())) if turns.exists() else 4
        found.setdefault(m.group(1), []).append(t)
    return found


def measures(t):
    """The measures of one run. `whole` says whether all the requests were done and graded."""
    rs = t["requests"]
    last = rs[-1]
    return {
        "whole": len(rs) == t["asked"] and all(r.get("graded") for r in rs),
        "solved": len(rs) == t["asked"] and last["checks"] > 0 and last["passed"] == last["checks"],
        "checks": sum(r["passed"] for r in rs) / max(sum(r["checks"] for r in rs), 1),
        "full requests": sum(1 for r in rs if r["checks"] and r["passed"] == r["checks"]),
        # What is written for the summaries counts too. Runs made before it was kept do not have it.
        "tokens": sum(r["tokens"] + r.get("summaryTokens", 0) for r in rs),
        "of summaries": sum(r.get("summaryTokens", 0) for r in rs),
        "opened again": sum(r.get("openedAgain", 0) for r in rs),
        "though carried": sum(r.get("openedAgainThoughCarried", 0) for r in rs),
        "carried": sum(sum(r.get("carried", [])) for r in rs),
        "read anew": sum(r.get("readAnew", 0) for r in rs),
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


def ranks(a, b):
    """How likely it is by chance that the values of a and b are set apart at least this much, two-sided:
    the rank-sum test (Mann-Whitney), worked out on every way to split the runs."""
    values = sorted(a + b)
    rank = {v: sum(i + 1 for i, x in enumerate(values) if x == v) / values.count(v) for v in values}
    every = [round(2 * rank[v]) for v in a + b]
    # ways[k][s]: how many choices of k runs have ranks that add up to s, all doubled to stay whole.
    ways = [{0: 1}] + [{} for _ in a]
    for r in every:
        for k in range(len(a), 0, -1):
            for s, n in ways[k - 1].items():
                ways[k][s + r] = ways[k].get(s + r, 0) + n
    middle, here = len(a) * sum(every) / len(every), sum(every[:len(a)])
    far = sum(n for s, n in ways[-1].items() if abs(s - middle) >= abs(here - middle) - 1e-9)
    return far / sum(ways[-1].values())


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
        # In the order they were asked for: the first is the one the others are held against.
        named = next((line.split(":", 1)[1].split() for line in info.read_text().splitlines() if line.startswith("conditions:")), [])
        runs = {c: runs[c] for c in sorted(runs, key=lambda c: named.index(c) if c in named else len(named))}
    # Runs made before these were counted say nothing about them, which is not zero.
    later = {"of summaries": "summaryTokens", "opened again": "openedAgain", "though carried": "openedAgainThoughCarried", "carried": "carried", "read anew": "readAnew"}
    first = next(iter(runs.values()))[0]["requests"][0]
    unknown = {k for k, name in later.items() if name not in first}
    stamps = {(t.get("program", "?"), t.get("exercise", "?"), t.get("model", "?"), t.get("context"), t.get("effort"), t.get("minutes")) for ts in runs.values() for t in ts}
    print("program, exercise, model, context, effort, minutes:", "; ".join(" ".join(map(str, s)) for s in sorted(stamps, key=str)))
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
              f"requests with full marks {sum(m['full requests'] for m in ms)} of {sum(t['asked'] for t in runs[condition])}")
        for key in ("tokens", "of summaries", "summaries", "opened again", "though carried", "carried", "read anew", "steps", "failed steps", "pauses", "context"):
            if key in unknown:
                continue
            print(f"      {key:<13} {spread([m[key] for m in ms])}")
    print()
    base = names[0]
    for other in names[1:]:
        a, b = table[base], table[other]
        sa, sb = sum(m["solved"] for m in a), sum(m["solved"] for m in b)
        p = fisher(sa, len(a) - sa, sb, len(b) - sb)
        print(f"{other} against {base}:")
        print(f"  solved {sb} of {len(b)} against {sa} of {len(a)}: a split like this comes by chance {p:.0%} of the times"
              f"{' -> could be chance' if p > 0.05 else ' -> unlikely to be chance'}")
        for key in ("tokens",) if unknown else ("tokens", "opened again", "summaries"):
            ta, tb = [m[key] for m in a], [m[key] for m in b]
            # A run that gave up or ran out of time wrote less because it did less: for the tokens it comes after every run that was solved.
            worst = [[v if m["solved"] or key != "tokens" else math.inf for v, m in zip(t, ms)] for t, ms in ((ta, a), (tb, b))]
            p, before = ranks(*worst), statistics.median(ta)
            change = f" ({statistics.median(tb) / before - 1:+.0%})" if before else ""
            print(f"  {key}: median {statistics.median(tb):,.0f} against {before:,.0f}{change}; set apart like this by chance {p:.1%} of the times"
                  f"{' -> no difference shown' if p > 0.05 else ' -> unlikely to be chance'}")
            if key == "tokens" and not all(m["solved"] for m in a + b):
                only = [[m[key] for m in ms if m["solved"]] for ms in (b, a)]
                print("    a run not solved is ranked after every solved one; solved runs alone: median "
                      + " against ".join(f"{statistics.median(t):,.0f} ({len(t)} runs)" if t else "none" for t in only))
    if min(len(ms) for ms in table.values()) < 5:
        print("\nFewer than 5 runs for a condition: enough to find mistakes in the experiment, not to say what a change does.")
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1] if len(sys.argv) > 1 else "."))
