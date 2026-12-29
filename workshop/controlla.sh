# Runs inside the VM before every command: bash -s NAME. It changes nothing.
{ sudo nft list table inet ds4_isolation && sudo nft list table bridge ds4_isolation; } >/dev/null 2>&1 || exit 21
dir=$HOME/progetti/${1:?}
[ -d "$dir" ] || exit 22
[ "$(/snap/bin/workshop -p "$dir" list </dev/null 2>/dev/null | awk '$1 == "agent" { print $2 }')" = Ready ] || exit 23
echo "$dir"
