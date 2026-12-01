#!/usr/bin/env bash
# isp: router của nhà mạng, AS 64500.
#   - nói BGP với edge1 và edge2 của shop (AS 64510) để HỌC đường tới IP của shop
#   - quảng bá mạng khách hàng 10.30.1.0/24 để shop biết đường trả lời
#   - chạy luôn resolver DNS cho khách (giống 8.8.8.8 / DNS nhà mạng)
set -e
source /lab/nodes/common.sh
isolate

cat > /etc/frr/frr.conf <<'CONF'
frr defaults traditional
hostname isp
log stdout
!
router bgp 64500
 bgp router-id 10.255.1.1
 no bgp ebgp-requires-policy
 timers bgp 3 9
 neighbor 10.255.1.2 remote-as 64510
 neighbor 10.255.1.2 description edge1
 neighbor 10.255.2.2 remote-as 64510
 neighbor 10.255.2.2 description edge2
 address-family ipv4 unicast
  network 10.30.1.0/24
 exit-address-family
!
CONF
start_frr

# Resolver: unbound, loại phần mềm chạy ở nhiều nhà mạng. Câu hỏi về *.lab được gửi
# thẳng tới DNS có thẩm quyền của shop ở 198.51.100.53 (stub-zone), có cache theo TTL.
cat > /etc/unbound/unbound.conf <<'CONF'
server:
  interface: 10.30.1.1
  access-control: 10.30.1.0/24 allow
  do-ip6: no
  module-config: "iterator"
  do-not-query-localhost: no
  use-syslog: no
  logfile: ""
  log-queries: yes
  log-replies: yes
  verbosity: 1
  # Muốn thử "serve-expired" (một cách giảm thiệt hại): đổi thành yes rồi ./netlab scene bgp reset
  serve-expired: no
remote-control:
  control-enable: yes
  control-interface: 127.0.0.1
  control-use-cert: no
stub-zone:
  name: "lab."
  stub-addr: 198.51.100.53
CONF
exec unbound -d -c /etc/unbound/unbound.conf
