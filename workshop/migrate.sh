#!/bin/bash
# Runs inside the VM (safe to repeat). Called by prepare-environment.sh.
# Up to version 0.1 folders, files and saved values had Italian names. This
# carries sites, passwords, logs and copies over, and is the only place that
# still knows the old names. It does nothing in a VM made by a later version.
set -euo pipefail
lib=/usr/local/lib/ds4-proxy state=/var/lib/ds4-proxy

# A workshop belongs to the path of its folder, so the projects stay there.
if [ -d ~/progetti ] && [ ! -e ~/projects ]; then ln -s progetti ~/projects; fi
if [ -d ~/copie ] && [ ! -e ~/copies ]; then mv ~/copie ~/copies; fi

if sudo test -e "$state/progetti.json"; then
    sudo systemctl stop ds4-proxy.service 2>/dev/null || true
    sudo python3 -I - "$state" <<'P'
import glob, json, os, shutil, sys
os.chdir(sys.argv[1]); os.umask(0o077)
WORDS = {"leggi": "read", "invia": "send", "consentito": "allowed", "negato": "denied", "nessuna risposta": "no answer",
         "troppe domande": "too many questions", "indirizzo non pubblico": "address not public", "porta non consentita": "port not allowed",
         "nomi del sito diversi": "site names do not match", "richiesta non consentita": "request not allowed",
         "lettura con dati da inviare": "read with data to send", "indirizzo troppo lungo per una lettura": "address too long for a read"}
owner = os.stat("progetti.json")

def write(path, text):
    with open(path + ".new", "w") as f: f.write(text); f.flush(); os.fsync(f.fileno())
    os.chown(path + ".new", owner.st_uid, owner.st_gid)
    os.replace(path + ".new", path)

if not os.path.exists("projects.json"):
    os.makedirs("log", exist_ok=True); os.chown("log", owner.st_uid, owner.st_gid)
    for p in glob.glob("registro/*.jsonl*"):
        rows = []
        for line in open(p, errors="replace"):
            try: r = json.loads(line)
            except ValueError: continue
            r["outcome"] = WORDS.get(r.get("esito"), r.pop("esito", "allowed")); r.pop("esito", None)
            r["command"] = r.pop("comando", None)
            rows.append(json.dumps(r) + "\n")
        write("log/" + os.path.basename(p), "".join(rows))
    with open("progetti.json") as f: old = json.load(f)
    # Written last: until then, a second run starts over.
    write("projects.json", json.dumps({n: {"word": p["word"], "sites": {h: WORDS[l] for h, l in p["siti"].items()}} for n, p in old.items()}))
shutil.rmtree("registro", ignore_errors=True)
os.unlink("progetti.json")
P
fi
sudo rm -rf "$lib/versioni" "$lib/guardiano.py" "$lib/controllo.py" "$lib/avvia-guardiano.sh"
