"""Proves the grader: the reference at stage k passes every check up to k, and none of the later ones
but those kept from the start.

    python3 prove.py
"""

import json
import pathlib
import shutil
import subprocess
import sys
import tempfile

here = pathlib.Path(__file__).parent
work = pathlib.Path(tempfile.mkdtemp(prefix="folio-prove-"))
repo = work / "repo"
shutil.copytree(here / "start", repo)
bad = 0
for done in range(len(json.loads((here / "turns.json").read_text())) + 1):
    if done:
        subprocess.run([sys.executable, str(here / "reference.py"), str(repo), str(done)], check=True)
    marks = json.loads(subprocess.run([sys.executable, str(here / "grade.py"), str(repo), "4"], capture_output=True, text=True).stdout)
    source = (here / "grade.py").read_text()
    for name, mark in marks.items():
        at = int(source.split(f'"{name}")')[0].rsplit("@check(", 1)[1].split(",")[0])
        if at <= done and mark != "pass":
            bad += 1
            print(f"after stage {done}: '{name}' (stage {at}) should pass: {mark}")
        if at > done and mark == "pass":
            bad += 1
            print(f"after stage {done}: '{name}' (stage {at}) passes too early")
    print(f"after stage {done}: {sum(m == 'pass' for m in marks.values())} of {len(marks)} pass")
shutil.rmtree(work)
sys.exit(1 if bad else 0)
