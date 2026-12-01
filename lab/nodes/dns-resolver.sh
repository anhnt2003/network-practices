#!/usr/bin/env bash
# dns-resolver (203.0.113.53): "DNS của nhà mạng" mà client hỏi.
# Nó không tự biết shop.lab là gì: nó hỏi dùm máy chủ có thẩm quyền (dns-auth)
# rồi NHỚ câu trả lời trong cache cho tới khi hết TTL.
#
# Giản lược so với thực tế: resolver thật đi hỏi lần lượt root (.) -> TLD (.lab)
# -> máy chủ của shop.lab. Trong lab, resolver hỏi thẳng dns-auth để dễ quan sát.
set -e
source /lab/nodes/common.sh
isolate   # không có default route: xem common.sh

cat > /etc/dnsmasq.conf <<'EOF'
no-resolv
no-hosts
# mọi câu hỏi về *.lab -> chuyển cho máy chủ có thẩm quyền
server=/lab/203.0.113.54
cache-size=1000
log-queries
log-facility=-
EOF

exec dnsmasq --keep-in-foreground --conf-file=/etc/dnsmasq.conf
