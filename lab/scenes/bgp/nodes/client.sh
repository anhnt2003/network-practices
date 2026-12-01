#!/usr/bin/env bash
# client: máy người dùng ở nhà, đi ra internet qua nhà mạng (isp).
set -e
ip route replace default via 10.30.1.1
echo "nameserver 10.30.1.1" > /etc/resolv.conf     # resolver của nhà mạng chạy trên isp
exec sleep infinity
