#!/usr/bin/env bash
# router: cửa ngõ giữa mạng nhà (lan) và internet.
#   chân trong   10.10.1.1     (gateway của client)
#   chân ngoài   203.0.113.10  (IP "công cộng" duy nhất của cả nhà)
# ip_forward=1 (đặt trong docker-compose.yml) cho phép router chuyển gói tin giữa hai chân.
set -e
source /lab/nodes/common.sh
isolate   # không có default route: xem common.sh

# NAT (masquerade): gói tin từ mạng nhà đi ra internet được đổi IP nguồn
# 10.10.1.x -> 203.0.113.10, để máy chủ bên ngoài biết đường trả lời.
iptables -t nat -C POSTROUTING -s 10.10.1.0/24 ! -d 10.10.1.0/24 -j MASQUERADE 2>/dev/null \
  || iptables -t nat -A POSTROUTING -s 10.10.1.0/24 ! -d 10.10.1.0/24 -j MASQUERADE

exec sleep infinity
