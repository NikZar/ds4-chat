#!/bin/bash
# Started by ds4-proxy.service, in the VM.
# LXD creates the bridge, so without an address systemd tries again later.
a=$(ip -4 -o addr show workshopbr0 | awk '{ split($4, x, "/"); print x[1] }')
[ -n "$a" ] || exit 1
exec mitmdump -q -s /usr/local/lib/ds4-proxy/guardiano.py --listen-host "$a" -p 8118 \
    --set confdir=/var/lib/ds4-proxy/ca --set connection_strategy=lazy --set upstream_cert=false \
    --set rawtcp=false --set websocket=false --set http2=false --set onboarding=false --set block_global=false
