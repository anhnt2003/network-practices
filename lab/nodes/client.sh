#!/usr/bin/env bash
# client: máy của bạn trong mạng nhà (lan 10.10.1.0/24).
# Để đi được ra ngoài, nó chỉ cần biết ba điều:
#   1. IP của chính nó      10.10.1.10/24   (Docker gán sẵn)
#   2. gateway (router)     10.10.1.1       -> gửi mọi thứ "không cùng mạng" cho router
#   3. DNS resolver         203.0.113.53    -> hỏi "tên này là IP nào?"
set -e

# Docker mặc định cho client đi ra qua máy host (10.10.1.254).
# Lab thay bằng router của lab để mọi gói tin đi đúng đường trong bài học.
ip route replace default via 10.10.1.1

# Docker mặc định dùng DNS nội bộ 127.0.0.11. Lab hỏi thẳng resolver "của nhà mạng".
echo "nameserver 203.0.113.53" > /etc/resolv.conf

exec sleep infinity
