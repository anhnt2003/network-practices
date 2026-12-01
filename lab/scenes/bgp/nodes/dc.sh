#!/usr/bin/env bash
# dc: datacenter của shop. Web server ở 192.0.2.80, chỉ nối ra ngoài qua backbone tới hai edge.
set -e
source /lab/nodes/common.sh
isolate

ip link add web0 type dummy 2>/dev/null || true
ip addr add 192.0.2.80/32 dev web0 2>/dev/null || true
ip link set web0 up
# Đường về khách hàng: ưu tiên edge1, edge1 hỏng thì qua edge2.
# Kernel xoá route khi rút dây và không tự thêm lại khi cắm lại; router thật có
# giao thức định tuyến nội bộ lo việc này, ở đây một vòng lặp nhỏ làm thay.
keep_routes() {
  while true; do
    ip route replace 10.30.1.0/24 via 10.40.1.2 metric 10 2>/dev/null || true
    ip route replace 10.30.1.0/24 via 10.40.2.2 metric 20 2>/dev/null || true
    sleep 1
  done
}
keep_routes &

cat > /etc/nginx/nginx.conf <<'CONF'
worker_processes 1;
error_log /dev/stderr warn;
events {}
http {
  access_log /dev/stdout;
  server {
    listen 80;
    charset utf-8;
    default_type text/plain;
    location / { return 200 "shop.lab: datacenter vẫn chạy bình thường (192.0.2.80)\n"; }
  }
}
CONF
exec nginx -g 'daemon off;'
