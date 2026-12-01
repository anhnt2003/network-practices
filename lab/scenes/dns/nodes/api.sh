#!/usr/bin/env bash
# api: endpoint mà mọi service phụ thuộc vào (vai trò giống DynamoDB trong sự cố AWS 10/2025).
set -e
ip route del default 2>/dev/null || true
cat > /etc/nginx/nginx.conf <<'CONF'
worker_processes 1;
error_log /dev/stderr warn;
events {}
http { access_log off; server { listen 80; default_type text/plain; location / { return 200 "api.shop.lab: OK\n"; } } }
CONF
exec nginx -g 'daemon off;'
