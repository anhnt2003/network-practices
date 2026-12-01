# Cắm lại mọi dây backbone
for ip in 10.40.1.1 10.40.2.1; do IF=$(ex dc iface-of $ip); ex dc ip link set "$IF" up; done
echo "Đã cắm lại backbone. Edge sẽ quảng bá lại sau vài giây."
