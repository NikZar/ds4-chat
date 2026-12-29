#!/bin/bash
# Runs inside the VM (safe to repeat): delete-project.sh NAME
# Deletes one project for good: workshop, files, copies, sites, password, log.
# Nothing of the other projects is touched.
set -euo pipefail
name=${1:?}
[[ $name =~ ^[a-z0-9][a-z0-9-]{0,39}$ ]] || { echo "invalid name" >&2; exit 2; }

ws=/snap/bin/workshop lib=/usr/local/lib/ds4-proxy state=/var/lib/ds4-proxy
dir=$HOME/projects/$name copies=$HOME/copies/$name
status() { "$ws" -p "$dir" list </dev/null 2>/dev/null | awk '$1 == "agent" { print $2 }' || true; }

if [ -x "$ws" ] && [ -d "$dir" ]; then
    case $(status) in
        Off|'') ;;
        *) "$ws" -p "$dir" remove agent </dev/null >/dev/null 2>&1 || true ;;
    esac
    # With the workshop still there, its files are in use: stop before them.
    case $(status) in Off|'') ;; *) echo "The workshop cannot be removed" >&2; exit 4 ;; esac
fi

# The guardian keeps its list in memory, so it must be off while the list changes.
if sudo test -e "$state/projects.json"; then
    sudo systemctl stop ds4-proxy.service
    trap 'sudo systemctl start ds4-proxy.service' EXIT
    sudo python3 -I - "$state" "$name" <<'P'
import json, os, sys
os.chdir(sys.argv[1]); name = sys.argv[2]
with open("projects.json") as f: all = json.load(f)
if all.pop(name, None) is not None:
    owner = os.stat("projects.json")
    with open(os.open("projects.json.new", os.O_WRONLY | os.O_CREAT | os.O_TRUNC, 0o600), "w") as f:
        json.dump(all, f); f.flush(); os.fsync(f.fileno())
    os.chown("projects.json.new", owner.st_uid, owner.st_gid)
    os.replace("projects.json.new", "projects.json")
P
    sudo rm -f -- "$state/log/$name.jsonl" "$state/log/$name.jsonl.1"
    trap - EXIT
    sudo systemctl start ds4-proxy.service
fi

# rm never follows the links that the agent may have left.
sudo rm -rf --one-file-system -- "$dir" "$copies"
sudo rm -f -- "$lib/versions/$name"
if [ -e "$dir" ] || [ -L "$dir" ] || [ -e "$copies" ]; then echo "Some files could not be deleted" >&2; exit 5; fi

# The other projects need the guardian back.
if [ -e "$lib/control.py" ]; then
    for _ in $(seq 40); do
        sudo python3 "$lib/control.py" <<<"{\"op\": \"list\", \"project\": \"$name\"}" 2>/dev/null | grep -q 'unknown project' && exit 0
        sleep .5
    done
    echo "The site control does not start" >&2; exit 6
fi
