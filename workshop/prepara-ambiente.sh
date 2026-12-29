#!/bin/bash
# Runs on the Mac (safe to repeat): prepara-ambiente.sh VM PROJECT
# Creates the VM if there is none, starts it if it is off, then prepares the
# project's own workshop. Lines that start with "==> " are shown by the app.
set -euo pipefail
vm=${1:?} project=${2:?}
here=$(cd "$(dirname "$0")" && pwd)
lima=${LIMACTL:-/opt/homebrew/bin/limactl}
[ -x "$lima" ] || { echo "Lima non è installato (manca $lima)" >&2; exit 10; }
[[ $vm =~ ^[a-z0-9][a-z0-9-]{0,39}$ ]] || { echo "Nome della VM non valido" >&2; exit 2; }
[[ $project =~ ^[a-z0-9][a-z0-9-]{0,39}$ ]] || { echo "Nome del progetto non valido: usa lettere minuscole, cifre e trattini" >&2; exit 2; }

info() { "$lima" list --format '{{.Name}} {{.Status}} {{len .Config.Mounts}}' 2>/dev/null </dev/null | awk -v n="$vm" '$1 == n { print $2, $3 }'; }
inside() { "$lima" shell --start=false --workdir / "$vm" bash -s "$@"; }

if [ -z "$(info)" ]; then
    echo "==> Creo la macchina virtuale $vm (solo la prima volta, può richiedere alcuni minuti)"
    "$lima" create --tty=false --name="$vm" --cpus=4 --memory=4 --disk=30 \
        --containerd=none --mount-none template:ubuntu-26.04 </dev/null
fi
read -r status mounts <<<"$(info)"
[ "$mounts" = 0 ] || { echo "La VM $vm può leggere cartelle del Mac: non la uso" >&2; exit 6; }
if [ "$status" != Running ]; then
    echo "==> Accendo la macchina virtuale $vm"
    "$lima" start --tty=false "$vm" </dev/null
fi
echo "==> Controllo l'isolamento"
for f in guardiano.py controllo.py avvia-guardiano.sh; do
    "$lima" shell --start=false --workdir / "$vm" sudo bash -c 'mkdir -p /usr/local/lib/ds4-proxy; cat > "/usr/local/lib/ds4-proxy/$1.new"
        if cmp -s "/usr/local/lib/ds4-proxy/$1.new" "/usr/local/lib/ds4-proxy/$1"; then rm "/usr/local/lib/ds4-proxy/$1.new"
        else mv "/usr/local/lib/ds4-proxy/$1.new" "/usr/local/lib/ds4-proxy/$1"; systemctl stop ds4-proxy.service 2>/dev/null || true; fi' ds4 "$f" < "$here/$f"
done
inside < "$here/prepara-vm.sh"
echo "==> Preparo il workshop del progetto $project"
inside "$project" < "$here/prepara-progetto.sh"
# The app compares this before every command, so that an update reaches everyone.
version=$(cd "$here" && cat guardiano.py controllo.py avvia-guardiano.sh prepara-vm.sh prepara-progetto.sh | shasum -a 256 | cut -d' ' -f1)
"$lima" shell --start=false --workdir / "$vm" sudo bash -c 'mkdir -p /usr/local/lib/ds4-proxy/versioni; echo "$2" > "/usr/local/lib/ds4-proxy/versioni/$1"' ds4 "$project" "$version" </dev/null
