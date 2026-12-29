#!/bin/bash
# Runs inside the VM (safe to repeat). Called by prepare-environment.sh.
# Installs LXD and Workshop, then closes the network around the workshops.
# Workshops cannot reach the Mac, the local network, the VM, each other or the
# Internet: only the guardian, which decides site by site. The rules live
# outside the workshops, whose users are root.
set -euo pipefail

snap list lxd >/dev/null 2>&1 || { echo "==> Installing LXD"; sudo snap install --channel=6/stable lxd; }
snap list workshop >/dev/null 2>&1 || { echo "==> Installing Workshop"; sudo snap install --classic workshop; }

if ! command -v mitmdump >/dev/null; then
    echo "==> Installing the site control"
    sudo apt-get update -qq
    sudo DEBIAN_FRONTEND=noninteractive apt-get install -y -qq --no-install-recommends mitmproxy >/dev/null
fi
id ds4proxy >/dev/null 2>&1 || sudo useradd --system --no-create-home --shell /usr/sbin/nologin ds4proxy

sudo tee /etc/ds4-isolation.nft >/dev/null <<'N'
table inet ds4_isolation
delete table inet ds4_isolation
table inet ds4_isolation {
	chain forward {
		type filter hook forward priority filter - 10; policy accept;
		iifname != "workshopbr0" accept
		ct state established,related accept
		ip daddr { 0.0.0.0/8, 10.0.0.0/8, 100.64.0.0/10, 127.0.0.0/8, 169.254.0.0/16, 172.16.0.0/12, 192.168.0.0/16, 224.0.0.0/3 } reject
		ip6 daddr { ::/8, 64:ff9b::/96, fc00::/7, fe80::/10, ff00::/8 } reject
	}
	chain input {
		type filter hook input priority filter - 10; policy accept;
		iifname != "workshopbr0" accept
		ct state established,related accept
		meta l4proto { icmp, ipv6-icmp } accept
		udp dport { 53, 67, 547 } accept
		tcp dport { 53, 8118 } accept
		reject
	}
}
table bridge ds4_isolation
delete table bridge ds4_isolation
table bridge ds4_isolation {
	chain forward {
		type filter hook forward priority filter; policy accept;
		meta ibrname "workshopbr0" drop
	}
}
N

sudo tee /etc/systemd/system/ds4-isolation.service >/dev/null <<'U'
[Unit]
Description=Keep workshops away from the Mac and the local network
DefaultDependencies=no
Before=network-pre.target
Wants=network-pre.target
After=local-fs.target

[Service]
Type=oneshot
RemainAfterExit=yes
ExecStart=/usr/sbin/nft -f /etc/ds4-isolation.nft

[Install]
WantedBy=multi-user.target
U
sudo systemctl daemon-reload
sudo systemctl enable ds4-isolation.service
sudo systemctl restart ds4-isolation.service

# Apart from the rest: versions of the app older than the guardian rewrite the
# other file, and must not open the Internet again.
sudo tee /etc/ds4-web.nft >/dev/null <<'R'
table inet ds4_web
delete table inet ds4_web
table inet ds4_web {
	chain forward {
		type filter hook forward priority filter - 20; policy accept;
		iifname "workshopbr0" reject with icmpx admin-prohibited
	}
	# No DNS either: a name can carry data out.
	chain input {
		type filter hook input priority filter - 20; policy accept;
		iifname != "workshopbr0" accept
		ct state established,related accept
		tcp dport 8118 accept
		udp dport { 67, 547 } accept
		icmpv6 type { nd-router-solicit, nd-neighbor-solicit, nd-neighbor-advert } accept
		reject with icmpx admin-prohibited
	}
	# The guardian must not become a way back to the Mac.
	chain output {
		type filter hook output priority filter - 20; policy accept;
		meta skuid != "ds4proxy" accept
		ct state established,related accept
		ip daddr { 127.0.0.53, 127.0.0.54 } udp dport 53 accept
		ip daddr { 127.0.0.53, 127.0.0.54 } tcp dport 53 accept
		ip daddr { 0.0.0.0/8, 10.0.0.0/8, 100.64.0.0/10, 127.0.0.0/8, 169.254.0.0/16, 172.16.0.0/12, 192.0.0.0/24, 192.168.0.0/16, 198.18.0.0/15, 224.0.0.0/3 } reject
		ip6 daddr { ::/8, 64:ff9b::/96, fc00::/7, fe80::/10, ff00::/8 } reject
		tcp dport { 80, 443 } accept
		reject
	}
}
R
sudo tee /etc/systemd/system/ds4-web.service >/dev/null <<'U'
[Unit]
Description=Let the workshops reach only the guardian
DefaultDependencies=no
Before=network-pre.target
Wants=network-pre.target
After=local-fs.target

[Service]
Type=oneshot
RemainAfterExit=yes
ExecStart=/usr/sbin/nft -f /etc/ds4-web.nft

[Install]
WantedBy=multi-user.target
U
sudo systemctl daemon-reload
sudo systemctl enable -q ds4-web.service
sudo systemctl restart ds4-web.service

sudo tee /etc/systemd/system/ds4-proxy.service >/dev/null <<'U'
[Unit]
Description=Decide which sites each project may reach
After=network-online.target ds4-isolation.service ds4-web.service
Requires=ds4-isolation.service ds4-web.service
StartLimitIntervalSec=0

[Service]
User=ds4proxy
StateDirectory=ds4-proxy
StateDirectoryMode=0700
RuntimeDirectory=ds4-proxy
RuntimeDirectoryMode=0700
Environment=HOME=/var/lib/ds4-proxy
ExecStart=/bin/bash /usr/local/lib/ds4-proxy/start-guardian.sh
Restart=always
RestartSec=2
MemoryMax=600M
NoNewPrivileges=yes
CapabilityBoundingSet=
ProtectSystem=strict
ProtectHome=yes
PrivateTmp=yes
PrivateDevices=yes

[Install]
WantedBy=multi-user.target
U
sudo systemctl daemon-reload
sudo systemctl enable -q ds4-proxy.service

echo "VM ready"
