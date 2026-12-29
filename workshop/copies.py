"""Copies of a project, kept in the VM where its agent cannot reach them.

Runs in the VM as the ordinary user: python3 -I - OP PROJECT [ID] < copies.py
A copy is a tar stream made and unpacked inside the workshop. Here it is only
bytes, so nothing in it can lead this script anywhere. To compare two copies
it reads their names and contents, and never writes a file out of them.
"""
import fcntl, hashlib, json, os, re, shutil, subprocess, sys, tarfile, tempfile, time
from compression import zstd

LIMIT, KEEP, TOTAL, FREE = 1 << 30, 20, 4 << 30, 3 << 30
op, name = sys.argv[1:3]
if not re.fullmatch(r"[a-z0-9][a-z0-9-]{0,39}", name): sys.exit("invalid name")
os.umask(0o077)
here = os.path.join(os.path.expanduser("~/copies"), name)
os.makedirs(here, exist_ok=True)
ID = re.compile(r"(\d{13}-[0-9a-f]{16})\.tar\.zst")
SKIP = ["--exclude=./.workshop", "--exclude=./.workshop.lock", "--exclude=./.ds4-*"]


def inside(*command):
    project = os.path.expanduser("~/projects/" + name)
    return ["/snap/bin/workshop", "-p", project, "exec", "--uid", "0", "--gid", "0", "agent", "--", "timeout", "300", *command]

def copies(): return sorted(m[1] for f in os.listdir(here) if (m := ID.fullmatch(f)))
def path(i): return os.path.join(here, i + ".tar.zst")

TAR = ["tar", "-C", "/project", "-c", "-f", "-", "--format=gnu", "--sort=name", "--numeric-owner", *SKIP, "."]
# Rebuilt by tools: counted, not listed.
NOISE = {".git", "node_modules", ".venv", "venv", "__pycache__", ".cache", ".npm", ".next", ".pytest_cache"}

class Limited:
    def __init__(self, f): self.f, self.left = f, LIMIT
    def read(self, n):
        d = self.f.read(min(n, 1 << 20)); self.left -= len(d)
        if self.left < 0: sys.exit("the project is larger than 1 GB")
        return d

def contents(stream):
    """Path -> what it is, for everything but folders."""
    out = {}
    with tarfile.open(fileobj=Limited(stream), mode="r|", errorlevel=0) as t:
        for m in t:
            if m.isdir(): continue
            if len(out) >= 200_000: sys.exit("the project has too many files")
            h = hashlib.sha256(f"{m.type} {m.mode} {m.linkname}".encode("utf-8", "surrogateescape"))
            if m.isreg():
                f = t.extractfile(m)
                while d := f.read(1 << 20): h.update(d)
            out[m.name.removeprefix("./")] = (h.digest(), m.size)
    return out

def changes(i):
    if i not in copies(): sys.exit("this copy no longer exists")
    with zstd.open(path(i), "rb") as f: old = contents(f)
    p = subprocess.Popen(inside(*TAR), stdin=subprocess.DEVNULL, stdout=subprocess.PIPE, stderr=subprocess.DEVNULL)
    new = contents(p.stdout)
    p.stdout.close()
    if p.wait() not in (0, 1): sys.exit("the files cannot be read")
    listed, others = [], 0
    for n in sorted(old.keys() | new.keys()):
        if old.get(n) == new.get(n): continue
        if len(listed) >= 300 or NOISE & set(n.split("/")): others += 1; continue
        kind = "added" if n not in old else "removed" if n not in new else "changed"
        listed.append({"path": n.encode("utf-8", "surrogateescape").decode("utf-8", "replace")[:1000], "kind": kind, "bytes": (new.get(n) or old[n])[1]})
    return {"listed": listed, "others": others}

def create():
    if shutil.disk_usage(here).free < FREE: sys.exit("little space is left in the VM")
    h, size = hashlib.sha256(), 0
    fd, new = tempfile.mkstemp(dir=here, prefix=".new.")
    try:
        p = subprocess.Popen(inside(*TAR),
                             stdin=subprocess.DEVNULL, stdout=subprocess.PIPE, stderr=subprocess.DEVNULL)
        with zstd.open(os.fdopen(fd, "wb"), "wb", level=1) as out:
            while d := p.stdout.read(1 << 20):
                size += len(d)
                if size > LIMIT: p.kill(); sys.exit("the project is larger than 1 GB")
                h.update(d); out.write(d)
        # 1 means that a file changed while it was read.
        if p.wait() not in (0, 1) or size == 0: sys.exit("the copy failed")
        old = copies()
        if old and old[-1].endswith("-" + h.hexdigest()[:16]): return old[-1]
        i = f"{max(int(time.time() * 1000), int(old[-1][:13]) + 1 if old else 0)}-{h.hexdigest()[:16]}"
        os.rename(new, path(i))
    finally:
        if os.path.exists(new): os.unlink(new)
    all = copies()
    while len(all) > 1 and (len(all) > KEEP or sum(os.path.getsize(path(x)) for x in all) > TOTAL): os.unlink(path(all.pop(0)))
    return i

RESTORE = r"""
set -e; shopt -s dotglob nullglob
systemctl stop 'ds4-*.service' 2>/dev/null || true
cd /project; t=$(mktemp -d ./.ds4-restore.XXXXXX); trap 'rm -rf -- "$t"' EXIT
tar -x -p --numeric-owner -f - -C "$t"
for f in ./*; do case $f in ./.workshop|./.workshop.lock|"$t") ;; *) rm -rf -- "$f" ;; esac; done
for f in "$t"/*; do mv -T -- "$f" "./${f##*/}"; done
"""

def restore(i):
    if i not in copies(): sys.exit("this copy no longer exists")
    # Opened first: making the new copy may delete the oldest one.
    with zstd.open(path(i), "rb") as f:
        before = create()
        p = subprocess.Popen(inside("bash", "-c", RESTORE), stdin=subprocess.PIPE, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
        try:
            shutil.copyfileobj(f, p.stdin, 1 << 20); p.stdin.close()
        except BrokenPipeError: pass
        if p.wait() != 0: sys.exit("restoring failed")
    return before

with open(os.path.join(here, ".lock"), "w") as lock:
    fcntl.flock(lock, fcntl.LOCK_EX)
    if op == "create": out = {"id": create()}
    elif op == "restore": out = {"id": restore(sys.argv[3])}
    elif op == "changes": out = changes(sys.argv[3])
    elif op == "list": out = {"copies": [{"id": i, "bytes": os.path.getsize(path(i))} for i in copies()]}
    else: sys.exit("op")
print(json.dumps(out))
