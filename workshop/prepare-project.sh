#!/bin/bash
# Runs inside the VM (safe to repeat): bash -s NAME. Called by prepare-environment.sh.
# Creates ~/projects/NAME with its own workshop "agent" and checks that it works.
# Files are at /project inside the workshop. Never run git or "workshop refresh"
# here for an existing project: the agent can edit .git and .workshop.
set -euo pipefail
name=${1:-}
[[ $name =~ ^[a-z0-9][a-z0-9-]{0,39}$ ]] || { echo "Invalid name: use lowercase letters, digits and hyphens" >&2; exit 2; }
{ sudo nft list table inet ds4_isolation && sudo nft list table bridge ds4_isolation && sudo nft list table inet ds4_web; } >/dev/null 2>&1 || { echo "The network is not isolated: run prepare-vm.sh" >&2; exit 3; }

ws=/snap/bin/workshop
dir=$HOME/projects/$name
state() { "$ws" -p "$dir" list </dev/null | awk '$1 == "agent" { print $2 }'; }

mkdir -p "$dir"
cd "$dir"
definition=$'name: agent\nbase: ubuntu@24.04'
if [ -z "$(ls -A)" ]; then
    mkdir .workshop
    echo "$definition" > .workshop/agent.yaml
fi
# The definition is in the folder where the agent writes, and the agent can turn its own workshop off.
# Ours and nothing else, as plain files: never a link, which would lead the tool somewhere else.
ours() {
    [ -d .workshop ] && [ ! -L .workshop ] && [ "$(ls -A .workshop 2>/dev/null)" = agent.yaml ] &&
    [ -f .workshop/agent.yaml ] && [ ! -L .workshop/agent.yaml ] && [ "$(cat .workshop/agent.yaml)" = "$definition" ] &&
    { [ ! -e .workshop.lock ] && [ ! -L .workshop.lock ] || { [ -f .workshop.lock ] && [ ! -L .workshop.lock ]; }; }
}
case $(state) in
    Ready) ;;
    Off)
        # Never launch a definition that the agent could have changed. Ours is
        # fine, even when an earlier preparation was interrupted.
        ours || { echo "The folder already exists but its workshop does not: it must be checked by hand" >&2; exit 5; }
        "$ws" -p "$dir" launch agent </dev/null ;;
    Stopped)
        ours || { echo "The definition of the workshop was changed from inside: it must be checked by hand" >&2; exit 4; }
        "$ws" -p "$dir" start agent </dev/null ;;
    *) echo "The workshop is in an unexpected state: $(state)" >&2; exit 4 ;;
esac
[ "$(state)" = Ready ] || { echo "The workshop is not ready: $(state)" >&2; exit 4; }
[ "$("$ws" -p "$dir" exec agent -- pwd </dev/null)" = /project ] || { echo "The workshop does not answer" >&2; exit 4; }
# The guardian needs the bridge, which exists once a workshop has been launched.
sudo systemctl start ds4-proxy.service
ctl() { sudo python3 /usr/local/lib/ds4-proxy/control.py <<<"$1" 2>/dev/null; }
word=
for _ in $(seq 30); do
    word=$(ctl "{\"op\": \"word\", \"project\": \"$name\"}" | sed -n 's/.*"word": "\([0-9a-f]*\)".*/\1/p') && [ -n "$word" ] && break
    sleep .5
done
[ -n "$word" ] || { echo "The site control does not start" >&2; exit 4; }
address=$(ip -4 -o addr show workshopbr0 | awk '{ split($4, a, "/"); print a[1] }')
{ echo "proxy=http://$name:$word@$address:8118"; cat <<'I'; sudo cat /var/lib/ds4-proxy/ca/mitmproxy-ca-cert.pem; } | "$ws" -p "$dir" exec --uid 0 --gid 0 agent -- bash -s >/dev/null
set -e
cat > /etc/profile.d/ds4-web.sh <<S
export http_proxy=$proxy https_proxy=$proxy HTTP_PROXY=$proxy HTTPS_PROXY=$proxy no_proxy=localhost,127.0.0.1 NO_PROXY=localhost,127.0.0.1
export SSL_CERT_FILE=/etc/ssl/certs/ca-certificates.crt REQUESTS_CA_BUNDLE=/etc/ssl/certs/ca-certificates.crt
export NODE_EXTRA_CA_CERTS=/usr/local/share/ca-certificates/ds4.crt NODE_USE_ENV_PROXY=1 npm_config_audit=false npm_config_fund=false
export PIP_DEFAULT_TIMEOUT=310 PIP_DISABLE_PIP_VERSION_CHECK=1
S
cat > /etc/apt/apt.conf.d/95ds4 <<S
Acquire::http::Proxy "$proxy"; Acquire::https::Proxy "$proxy"; Acquire::http::Timeout "310"; Acquire::https::Timeout "310";
S
echo 'Defaults env_keep += "http_proxy https_proxy HTTP_PROXY HTTPS_PROXY no_proxy NO_PROXY SSL_CERT_FILE REQUESTS_CA_BUNDLE NODE_EXTRA_CA_CERTS NODE_USE_ENV_PROXY npm_config_audit npm_config_fund PIP_DEFAULT_TIMEOUT"' > /etc/sudoers.d/ds4
chmod 440 /etc/sudoers.d/ds4
# There is no DNS here. sudo looks up its own host at every command, so give it
# an answer, and let every other lookup fail at once instead of waiting.
grep -q '^127.0.1.1 ' /etc/hosts || echo "127.0.1.1 $(hostname)" >> /etc/hosts
rm -f /etc/resolv.conf; echo '# No DNS: the guardian looks names up.' > /etc/resolv.conf
cat > /usr/local/share/ca-certificates/ds4.crt; update-ca-certificates
I

# All workshops share one disk image of 5 GiB. It only grows when used.
want=$((12 * 1024 * 1024 * 1024))
have=$(sudo /snap/bin/lxc storage get workshop size)
case $have in (*[!0-9]*|'') have=$(numfmt --from=iec-i "${have%B}") ;; esac
if [ "$have" -lt "$want" ]; then sudo /snap/bin/lxc storage set workshop size=12GiB; fi

echo "Project ready: $dir"
