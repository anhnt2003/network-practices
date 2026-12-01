#!/usr/bin/env bash
# host: "máy chạy Docker", nhưng chưa có Docker. Bạn tự dựng bridge, namespace, NAT ở đây.
set -e
ip route del default 2>/dev/null || true   # chỉ nói chuyện trong LAN, không ra Internet thật
exec sleep infinity
