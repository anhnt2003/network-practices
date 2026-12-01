#!/usr/bin/env bash
# dns-auth (203.0.113.54): máy chủ DNS CÓ THẨM QUYỀN cho vùng .lab
# Đây là nơi chủ shop khai báo "shop.lab = 203.0.113.80". Câu trả lời từ đây có cờ "aa".
set -e
source /lab/nodes/common.sh
isolate   # không có default route: xem common.sh

cat > /etc/dnsmasq.conf <<'EOF'
no-resolv
no-hosts
auth-server=ns1.lab,203.0.113.54
auth-zone=lab
auth-ttl=60
host-record=ns1.lab,203.0.113.54
# bản ghi của shop nằm trong file riêng để sửa được khi đang chạy (kill -HUP để nạp lại)
addn-hosts=/etc/lab-zone.hosts
cname=www.shop.lab,shop.lab
log-queries
log-facility=-
EOF

echo "203.0.113.80 shop.lab" > /etc/lab-zone.hosts

exec dnsmasq --keep-in-foreground --conf-file=/etc/dnsmasq.conf
