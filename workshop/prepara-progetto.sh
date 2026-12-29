#!/bin/bash
# Runs inside the VM (safe to repeat): bash -s NAME. Called by prepara-ambiente.sh.
# Creates ~/progetti/NAME with its own workshop "agent" and checks that it works.
# Files are at /project inside the workshop. Never run git or "workshop refresh"
# here for an existing project: the agent can edit .git and .workshop.
set -euo pipefail
name=${1:-}
[[ $name =~ ^[a-z0-9][a-z0-9-]{0,39}$ ]] || { echo "Nome non valido: usa lettere minuscole, cifre e trattini" >&2; exit 2; }
{ sudo nft list table inet ds4_isolation && sudo nft list table bridge ds4_isolation; } >/dev/null 2>&1 || { echo "Isolamento della rete non attivo: esegui prepara-vm.sh" >&2; exit 3; }

ws=/snap/bin/workshop
dir=$HOME/progetti/$name
state() { "$ws" -p "$dir" list </dev/null | awk '$1 == "agent" { print $2 }'; }

mkdir -p "$dir"
cd "$dir"
definition=$'name: agent\nbase: ubuntu@24.04'
if [ -z "$(ls -A)" ]; then
    mkdir .workshop
    echo "$definition" > .workshop/agent.yaml
fi
case $(state) in
    Ready) ;;
    Off)
        # Never launch a definition that the agent could have changed. Ours is
        # fine, even when an earlier preparation was interrupted.
        [ "$(ls .workshop 2>/dev/null)" = agent.yaml ] && [ "$(cat .workshop/agent.yaml)" = "$definition" ] || { echo "La cartella esiste già ma il suo workshop no: va controllata a mano" >&2; exit 5; }
        "$ws" -p "$dir" launch agent </dev/null ;;
    Stopped) "$ws" -p "$dir" start agent </dev/null ;;
    *) echo "Il workshop è in uno stato inatteso: $(state)" >&2; exit 4 ;;
esac
[ "$(state)" = Ready ] || { echo "Il workshop non è pronto: $(state)" >&2; exit 4; }
[ "$("$ws" -p "$dir" exec agent -- pwd </dev/null)" = /project ] || { echo "Il workshop non risponde" >&2; exit 4; }
# All workshops share one disk image of 5 GiB. It only grows when used.
want=$((12 * 1024 * 1024 * 1024))
have=$(sudo /snap/bin/lxc storage get workshop size)
case $have in (*[!0-9]*|'') have=$(numfmt --from=iec-i "${have%B}") ;; esac
if [ "$have" -lt "$want" ]; then sudo /snap/bin/lxc storage set workshop size=12GiB; fi

echo "Progetto pronto: $dir"
