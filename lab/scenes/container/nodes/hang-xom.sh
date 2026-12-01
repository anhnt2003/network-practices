#!/usr/bin/env bash
# hang-xom: một máy khác cùng LAN (đồng nghiệp, máy chủ bên cạnh, hay kẻ tò mò).
# Chạy web :80 cho biết gói tin tới từ IP nào, để thấy NAT có đổi IP nguồn hay không.
set -e
ip route del default 2>/dev/null || true
cat > /etc/nginx/nginx.conf <<'CONF'
worker_processes 1;
error_log /dev/stderr warn;
events {}
http { access_log off; server { listen 80; default_type text/plain; location / { return 200 "hang-xom (10.60.0.20): gói tin tới từ $remote_addr\n"; } } }
CONF
exec nginx -g 'daemon off;'
