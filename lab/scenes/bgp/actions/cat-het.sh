# Rút CẢ HAI dây backbone: mọi PoP cùng mất datacenter (giống lệnh bảo trì sai của Facebook 4/10/2021)
for ip in 10.40.1.1 10.40.2.1; do IF=$(ex dc iface-of $ip); ex dc ip link set "$IF" down; done
echo "Đã rút cả hai dây backbone. Datacenter vẫn chạy: ./netlab scene bgp sh dc   rồi   curl 192.0.2.80"
