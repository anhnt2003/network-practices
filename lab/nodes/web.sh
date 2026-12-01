#!/usr/bin/env bash
# web1 / web2 (10.20.0.11 / 10.20.0.12): máy chủ ứng dụng thật của shop.
# Nằm trong mạng nội bộ dc, internet không gọi thẳng tới được: mọi request đi qua lb.
set -e
source /lab/nodes/common.sh
isolate   # không có default route: xem common.sh

NAME=$(hostname)
MYIP=$(ip -4 -o addr show scope global | awk '{print $4}' | cut -d/ -f1 | head -1)

cat > /etc/nginx/nginx.conf <<EOF
worker_processes 1;
error_log /dev/stderr warn;
events {}
http {
  log_format lab '\$remote_addr:\$remote_port "\$request" \$status xff=\$http_x_forwarded_for';
  access_log /dev/stdout lab;
  server {
    listen 80;
    charset utf-8;
    default_type text/plain;
    location / {
      return 200 "Xin chào từ ${NAME} (${MYIP})\nKết nối TCP tới tôi đến từ: \$remote_addr\nX-Forwarded-For (người gọi lb): \$http_x_forwarded_for\n";
    }
  }
}
EOF

# Phần 2: ứng dụng giả lập ở cổng 8080 (xem lab/bin/app.py)
python3 /lab/bin/app.py &

exec nginx -g 'daemon off;'
