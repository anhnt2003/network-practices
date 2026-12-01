#!/usr/bin/env bash
# Máy chủ DNS có thẩm quyền (NSD) cho một vùng: root | tld | auth
# Vùng được chép từ /lab/zones vào /var/lib/nsd/ để có thể sửa khi đang chạy
# (sửa xong: pkill -HUP nsd để nạp lại).
set -e
ip route del default 2>/dev/null || true
ROLE="$1"
case "$ROLE" in
  root) ZONE="."         ; FILE=root.zone ;;
  tld)  ZONE="lab."      ; FILE=lab.zone ;;
  auth) ZONE="shop.lab." ; FILE=shop.lab.zone ;;
esac
mkdir -p /var/lib/nsd /run/nsd
cp "/lab/zones/$FILE" "/var/lib/nsd/$FILE"
cat > /etc/nsd/nsd.conf <<CONF
server:
  ip-address: 0.0.0.0
  do-ip6: no
  zonesdir: /var/lib/nsd
  pidfile: /run/nsd/nsd.pid
  logfile: /dev/stdout
  verbosity: 2
  username: ""
zone:
  name: "$ZONE"
  zonefile: "$FILE"
CONF
exec nsd -d -c /etc/nsd/nsd.conf
