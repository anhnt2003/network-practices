# Dựng lại từ đầu rồi làm sẵn bước 1-4 (ctr1 publish 8080->80, ctr2 chạy "database" 3306 không publish)
docker compose up -d --force-recreate >/dev/null 2>&1; sleep 2
ex host bash -c '
set -e
ip link add br0 type bridge
ip addr add 172.18.0.1/24 dev br0
ip link set br0 up
tao-ctr ctr1 172.18.0.2 >/dev/null
tao-ctr ctr2 172.18.0.3 >/dev/null
sysctl -qw net.ipv4.ip_forward=1
iptables -t nat -A POSTROUTING -s 172.18.0.0/24 ! -o br0 -j MASQUERADE
iptables -t nat -A PREROUTING -p tcp --dport 8080 -j DNAT --to-destination 172.18.0.2:80
ip netns exec ctr1 setsid mini-web ctr1 80 >/dev/null 2>&1 </dev/null &
ip netns exec ctr2 setsid mini-web "ctr2, database nội bộ" 3306 >/dev/null 2>&1 </dev/null &
sleep 1'
echo "Đã dựng sẵn: br0 172.18.0.1, ctr1 172.18.0.2 (web :80, publish 10.60.0.10:8080), ctr2 172.18.0.3 (database :3306, KHÔNG publish)."
echo "Vào máy: ./netlab scene container sh host   ·   ./netlab scene container sh hang-xom"
