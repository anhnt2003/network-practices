# Dựng lại client với dải port tạm hẹp, vd: ./netlab do client-ports "40000 40009" (bài 10)
CLIENT_PORTS="${1:-40000 40009}" docker compose -f docker-compose.yml -f overrides/client-ports.yml up -d --no-build client >/dev/null 2>&1
echo "client giờ chỉ có các port tạm: $(ex client cat /proc/sys/net/ipv4/ip_local_port_range | tr '\t' '-')"
echo "Bỏ giới hạn: ./netlab reset"
