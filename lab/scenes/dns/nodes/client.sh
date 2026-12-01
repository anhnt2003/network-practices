#!/usr/bin/env bash
set -e
ip route del default 2>/dev/null || true
echo "nameserver 10.50.0.53" > /etc/resolv.conf
exec sleep infinity
