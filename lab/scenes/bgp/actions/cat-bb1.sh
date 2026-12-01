# Rút dây backbone giữa dc và edge1 (một PoP mất kết nối về datacenter)
IF=$(ex dc iface-of 10.40.1.1); ex dc ip link set "$IF" down
echo "Đã rút dây dc <-> edge1. Xem: ./netlab scene bgp logs edge1   và   vtysh -c 'show ip bgp' trên isp"
