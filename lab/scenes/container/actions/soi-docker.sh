# Xem quy tắc iptables THẬT mà Docker tạo cho cảnh này (chỉ đọc, không sửa gì)
# Chạy một container dùng chung network namespace với "máy chạy Docker" (--net=host):
# trên Linux đó là chính máy bạn; trên Docker Desktop / OrbStack đó là máy ảo Linux bên dưới.
id=$(docker network inspect scene-container_lan -f '{{.Id}}' 2>/dev/null | cut -c1-12)
[ -n "$id" ] || { echo "Cảnh chưa chạy: ./netlab scene container up"; return 1; }
br="br-$id"
echo "Mạng lan của cảnh (10.60.0.0/24) là bridge ${br} trên máy chạy Docker."
docker run --rm --net=host --privileged netlab/node:2 sh -c "
  echo; echo '== bảng nat (DNAT cho cổng publish, MASQUERADE cho đường ra) =='
  iptables-save -t nat | grep -E -- '^-A (PREROUTING|OUTPUT) .*-j DOCKER\$|${br}'
  echo; echo '== bảng filter (chuỗi FORWARD) =='
  iptables-save -t filter | grep -E -- '^-A FORWARD |^-A DOCKER-USER |^-A DOCKER-FORWARD -j |${br}'
  echo; echo '== bảng raw =='
  iptables-save -t raw | grep -E -- '^-A ' || echo '(trống)'
"
echo
echo "Không thấy gì? Máy chạy Docker có thể dùng iptables-legacy hoặc nftables trực tiếp: trên Linux, thử 'sudo iptables-save' hoặc 'sudo nft list ruleset'."
