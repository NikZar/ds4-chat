# Runs inside the VM before every command: bash -s NAME VERSION. It changes nothing.
{ sudo nft list table inet ds4_isolation && sudo nft list table bridge ds4_isolation && sudo nft list table inet ds4_web; } >/dev/null 2>&1 || exit 21
dir=$HOME/progetti/${1:?}
[ -d "$dir" ] || exit 22
[ "$(/snap/bin/workshop -p "$dir" list </dev/null 2>/dev/null | awk '$1 == "agent" { print $2 }')" = Ready ] || exit 23
[ "$(cat "/usr/local/lib/ds4-proxy/versioni/$1" 2>/dev/null)" = "${2:?}" ] || exit 25
# The project must be known to the guardian.
sudo python3 /usr/local/lib/ds4-proxy/controllo.py <<<"{\"op\": \"elenco\", \"project\": \"$1\"}" 2>/dev/null | grep -q '"siti"' || exit 24
echo "$dir"
