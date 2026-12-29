"""How much of the VM is in use. It changes nothing.

Runs in the VM as the ordinary user, outside the workshops: python3 -I - < usage.py
"""
import json, os, re, shutil, subprocess

def number(text, name):
    m = re.search(rf"^{name}\W+(?:4\s+)?(\d+)", text, re.M)
    return int(m[1]) if m else 0

def memory():
    with open("/proc/meminfo") as f: free = number(f.read(), "MemAvailable") * 1024
    try:
        # Linux counts the cache of ZFS as used, but it is given back on request.
        with open("/proc/spl/kstat/zfs/arcstats") as f: arc = f.read()
        free += max(0, number(arc, "size") - number(arc, "c_min"))
    except OSError: pass
    return free

def lxc(*command):
    return subprocess.run(["sudo", "-n", "/snap/bin/lxc", *command], stdin=subprocess.DEVNULL, capture_output=True, text=True, timeout=15, check=True).stdout.strip()

def programs():
    """The disk image that all workshops share."""
    try:
        space = json.loads(lxc("query", "/1.0/storage-pools/workshop/resources"))["space"]
        m = re.fullmatch(r"(\d+)(GiB|GB|MiB|B)?", lxc("storage", "get", "workshop", "size"))
        unit = {"GiB": 1 << 30, "GB": 10**9, "MiB": 1 << 20, "B": 1, None: 1}[m[2]]
        return {"size": int(m[1]) * unit, "free": space["total"] - space["used"]}
    except (OSError, subprocess.SubprocessError, ValueError, KeyError, TypeError): return None

def copies():
    here = os.path.expanduser("~/copies")
    if not os.path.isdir(here): return {}
    return {p: sum(f.endswith(".tar.zst") for f in os.listdir(os.path.join(here, p)))
            for p in os.listdir(here) if os.path.isdir(os.path.join(here, p))}

print(json.dumps({"memoryFree": memory(), "diskFree": shutil.disk_usage("/").free, "programs": programs(), "copies": copies()}))
