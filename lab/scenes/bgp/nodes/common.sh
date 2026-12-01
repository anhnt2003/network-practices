#!/usr/bin/env bash
# Hàm dùng chung cho cảnh BGP.

# Gỡ default route Docker gán sẵn: mỗi máy chỉ biết các mạng nó cắm vào
# và những gì nó HỌC được qua BGP / route tĩnh khai báo dưới đây.
isolate() { ip route del default 2>/dev/null || true; }

# Bật FRR (zebra + bgpd) với file cấu hình /etc/frr/frr.conf đã viết sẵn.
# Xem trạng thái: vtysh -c 'show ip bgp'   ·   vtysh -c 'show ip bgp summary'
start_frr() {
  sed -i 's/^bgpd=no/bgpd=yes/' /etc/frr/daemons
  chown -R frr:frr /etc/frr 2>/dev/null || true
  /usr/lib/frr/frrinit.sh start >/tmp/frr-start.log 2>&1
}
