#!/bin/bash
# Runs inside the VM (safe to repeat). Called by prepara-ambiente.sh.
# Installs LXD and Workshop, then closes the network around the workshops.
# Workshops keep Internet access, but cannot reach the Mac, the local network,
# the VM itself or each other. The rules live outside the workshops, whose users are root.
set -euo pipefail

snap list lxd >/dev/null 2>&1 || { echo "==> Installo LXD"; sudo snap install --channel=6/stable lxd; }
snap list workshop >/dev/null 2>&1 || { echo "==> Installo Workshop"; sudo snap install --classic workshop; }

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
		tcp dport 53 accept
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

echo "VM pronta"
