#!/usr/bin/env bash
# lb (203.0.113.80): reverse proxy / load balancer đứng trước shop.
#   - là nơi shop.lab trỏ tới (IP công cộng của shop)
#   - giữ chứng chỉ TLS của shop.lab, giải mã HTTPS
#   - chia request cho web1 / web2 trong mạng nội bộ dc (10.20.0.0/24)
set -e
source /lab/nodes/common.sh
isolate   # không có default route: xem common.sh

# --- Chứng chỉ: tạo một "CA của lab" và ký chứng chỉ cho shop.lab (chỉ lần đầu) ---
if [ ! -f /pki/shop.lab.crt ]; then
  mkdir -p /pki/private
  openssl req -x509 -newkey rsa:2048 -nodes -days 3650 \
    -keyout /pki/private/ca.key -out /pki/ca.crt -subj "/CN=NetLab Root CA" \
    -addext "keyUsage=critical,keyCertSign,cRLSign" 2>/dev/null
  openssl req -newkey rsa:2048 -nodes \
    -keyout /pki/private/shop.lab.key -out /tmp/shop.lab.csr -subj "/CN=shop.lab" 2>/dev/null
  cat > /tmp/ext.cnf <<'EOF'
subjectAltName=DNS:shop.lab,DNS:www.shop.lab
basicConstraints=CA:FALSE
keyUsage=digitalSignature,keyEncipherment
extendedKeyUsage=serverAuth
subjectKeyIdentifier=hash
authorityKeyIdentifier=keyid,issuer
EOF
  openssl x509 -req -in /tmp/shop.lab.csr -CA /pki/ca.crt -CAkey /pki/private/ca.key \
    -CAcreateserial -days 825 -out /pki/shop.lab.crt -extfile /tmp/ext.cnf 2>/dev/null
  echo "lb: đã tạo CA của lab (/pki/ca.crt) và chứng chỉ cho shop.lab"
fi

# Chứng chỉ đang dùng được chép vào /run/tls để pki-lab (bài 14) đổi được khi đang chạy
mkdir -p /run/tls /srv
cp /pki/shop.lab.crt /run/tls/cert.pem
cp /pki/private/shop.lab.key /run/tls/key.pem
# File 300 KB cho bài 13 (MTU): đủ lớn để cần nhiều gói tin đầy cỡ
[ -f /srv/big.bin ] || head -c 300000 /dev/urandom > /srv/big.bin

# --- nginx: nhận ở cổng 80 (HTTP) và 443 (HTTPS), chuyển tiếp cho web1/web2 ---
cat > /etc/nginx/nginx.conf <<'EOF'
worker_processes 1;
error_log /dev/stderr warn;
events {}
http {
  # mỗi dòng log: ai gọi tới (IP:port) -> request -> status -> chuyển cho máy nào
  log_format lab '$remote_addr:$remote_port "$request" $status -> $upstream_addr';
  access_log /dev/stdout lab;

  upstream shop_backend {
    server 10.20.0.11:80 max_fails=1 fail_timeout=10s;   # web1
    server 10.20.0.12:80 max_fails=1 fail_timeout=10s;   # web2
  }

  # Phần 2: app.py chạy ở cổng 8080 trên web1/web2. lb giữ sẵn kết nối tới app (keep-alive)
  upstream app_backend {
    server 10.20.0.11:8080;
    server 10.20.0.12:8080;
    keepalive 16;
  }

  server {
    listen 80;
    listen 443 ssl;
    server_name shop.lab www.shop.lab;
    ssl_certificate     /run/tls/cert.pem;    # bản sao của /pki/shop.lab.crt
    ssl_certificate_key /run/tls/key.pem;

    location / {
      proxy_pass http://shop_backend;
      proxy_set_header Host $host;
      proxy_set_header X-Forwarded-For $remote_addr;
      proxy_set_header X-Forwarded-Proto $scheme;
      proxy_connect_timeout 2s;
      add_header X-Served-By $upstream_addr always;
    }

    location /api/ {
      proxy_pass http://app_backend;
      proxy_http_version 1.1;            # cần cho keep-alive tới backend
      proxy_set_header Connection "";
      proxy_set_header X-Forwarded-For $remote_addr;
      proxy_connect_timeout 2s;
      add_header X-Served-By $upstream_addr always;
    }

    location = /big.bin { root /srv; }
  }
}
EOF

exec nginx -g 'daemon off;'
