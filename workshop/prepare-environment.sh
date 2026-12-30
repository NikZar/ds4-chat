#!/bin/bash
# Runs on the Mac (safe to repeat): prepare-environment.sh VM [PROJECT]
# Creates the VM if there is none, starts it if it is off, then prepares the
# project's own workshop. Without a project it stops when the VM is ready. Lines that start with "==> " are shown by the app.
set -euo pipefail
vm=${1:?} project=${2:-}
here=$(cd "$(dirname "$0")" && pwd)
lima=${LIMACTL:-/opt/homebrew/bin/limactl}
[ -x "$lima" ] || { echo "Lima is not installed ($lima is missing)" >&2; exit 10; }
[[ $vm =~ ^[a-z0-9][a-z0-9-]{0,39}$ ]] || { echo "Invalid VM name" >&2; exit 2; }
[ -z "$project" ] || [[ $project =~ ^[a-z0-9][a-z0-9-]{0,39}$ ]] || { echo "Invalid project name: use lowercase letters, digits and hyphens" >&2; exit 2; }

info() { "$lima" list --format '{{.Name}} {{.Status}} {{len .Config.Mounts}}' 2>/dev/null </dev/null | awk -v n="$vm" '$1 == n { print $2, $3 }'; }
inside() { "$lima" shell --start=false --workdir / "$vm" bash -s "$@"; }

if [ -z "$(info)" ]; then
    echo "==> Creating the virtual machine $vm (only the first time, it can take a few minutes)"
    "$lima" create --tty=false --name="$vm" --cpus=4 --memory=4 --disk=30 \
        --containerd=none --mount-none template:ubuntu-26.04 </dev/null
fi
read -r status mounts <<<"$(info)"
[ "$mounts" = 0 ] || { echo "The VM $vm can read folders of the Mac: it will not be used" >&2; exit 6; }
if [ "$status" != Running ]; then
    echo "==> Starting the virtual machine $vm"
    "$lima" start --tty=false "$vm" </dev/null
fi
echo "==> Checking the isolation"
inside < "$here/migrate.sh"
for f in guardian.py control.py start-guardian.sh; do
    "$lima" shell --start=false --workdir / "$vm" sudo bash -c 'mkdir -p /usr/local/lib/ds4-proxy; cat > "/usr/local/lib/ds4-proxy/$1.new"
        if cmp -s "/usr/local/lib/ds4-proxy/$1.new" "/usr/local/lib/ds4-proxy/$1"; then rm "/usr/local/lib/ds4-proxy/$1.new"
        else mv "/usr/local/lib/ds4-proxy/$1.new" "/usr/local/lib/ds4-proxy/$1"; systemctl stop ds4-proxy.service 2>/dev/null || true; fi' ds4 "$f" < "$here/$f"
done
inside < "$here/prepare-vm.sh"
[ -n "$project" ] || exit 0
echo "==> Preparing the workshop of the project $project"
inside "$project" < "$here/prepare-project.sh"
# The app compares this before every command, so that an update reaches everyone.
version=$(cd "$here" && cat guardian.py control.py start-guardian.sh prepare-vm.sh prepare-project.sh | shasum -a 256 | cut -d' ' -f1)
"$lima" shell --start=false --workdir / "$vm" sudo bash -c 'mkdir -p /usr/local/lib/ds4-proxy/versions; echo "$2" > "/usr/local/lib/ds4-proxy/versions/$1"' ds4 "$project" "$version" </dev/null
