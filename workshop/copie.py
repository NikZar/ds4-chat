"""Copies of a project, kept in the VM where its agent cannot reach them.

Runs in the VM as the ordinary user: python3 -I - OP PROJECT [ID] < copie.py
A copy is a tar stream made and unpacked inside the workshop. Here it is only
bytes, so nothing in it can lead this script anywhere.
"""
import fcntl, hashlib, json, os, re, shutil, subprocess, sys, tempfile, time
from compression import zstd

LIMIT, KEEP, TOTAL, FREE = 1 << 30, 20, 4 << 30, 3 << 30
op, name = sys.argv[1:3]
if not re.fullmatch(r"[a-z0-9][a-z0-9-]{0,39}", name): sys.exit("nome non valido")
os.umask(0o077)
here = os.path.join(os.path.expanduser("~/copie"), name)
os.makedirs(here, exist_ok=True)
ID = re.compile(r"(\d{13}-[0-9a-f]{16})\.tar\.zst")
SKIP = ["--exclude=./.workshop", "--exclude=./.workshop.lock", "--exclude=./.ds4-*"]


def inside(*command):
    project = os.path.expanduser("~/progetti/" + name)
    return ["/snap/bin/workshop", "-p", project, "exec", "--uid", "0", "--gid", "0", "agent", "--", "timeout", "300", *command]

def copies(): return sorted(m[1] for f in os.listdir(here) if (m := ID.fullmatch(f)))
def path(i): return os.path.join(here, i + ".tar.zst")

def create():
    if shutil.disk_usage(here).free < FREE: sys.exit("nella VM resta poco spazio")
    h, size = hashlib.sha256(), 0
    fd, new = tempfile.mkstemp(dir=here, prefix=".nuova.")
    try:
        p = subprocess.Popen(inside("tar", "-C", "/project", "-c", "-f", "-", "--format=gnu", "--sort=name", "--numeric-owner", *SKIP, "."),
                             stdin=subprocess.DEVNULL, stdout=subprocess.PIPE, stderr=subprocess.DEVNULL)
        with zstd.open(os.fdopen(fd, "wb"), "wb", level=1) as out:
            while d := p.stdout.read(1 << 20):
                size += len(d)
                if size > LIMIT: p.kill(); sys.exit("il progetto supera 1 GB")
                h.update(d); out.write(d)
        # 1 means that a file changed while it was read.
        if p.wait() not in (0, 1) or size == 0: sys.exit("la copia non è riuscita")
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
cd /project; t=$(mktemp -d ./.ds4-ripristino.XXXXXX); trap 'rm -rf -- "$t"' EXIT
tar -x -p --numeric-owner -f - -C "$t"
for f in ./*; do case $f in ./.workshop|./.workshop.lock|"$t") ;; *) rm -rf -- "$f" ;; esac; done
for f in "$t"/*; do mv -T -- "$f" "./${f##*/}"; done
"""

def restore(i):
    if i not in copies(): sys.exit("questa copia non c'è più")
    # Opened first: making the new copy may delete the oldest one.
    with zstd.open(path(i), "rb") as f:
        before = create()
        p = subprocess.Popen(inside("bash", "-c", RESTORE), stdin=subprocess.PIPE, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
        try:
            shutil.copyfileobj(f, p.stdin, 1 << 20); p.stdin.close()
        except BrokenPipeError: pass
        if p.wait() != 0: sys.exit("il ripristino non è riuscito")
    return before

with open(os.path.join(here, ".lock"), "w") as lock:
    fcntl.flock(lock, fcntl.LOCK_EX)
    if op == "crea": out = {"id": create()}
    elif op == "ripristina": out = {"id": restore(sys.argv[3])}
    elif op == "elenco": out = {"copie": [{"id": i, "bytes": os.path.getsize(path(i))} for i in copies()]}
    else: sys.exit("op")
print(json.dumps(out))
