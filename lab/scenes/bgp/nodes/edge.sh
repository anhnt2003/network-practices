#!/usr/bin/env bash
# edge1 / edge2: điểm biên (PoP) của shop, AS 64510.
#   - chạy DNS có thẩm quyền của shop.lab ở IP anycast 198.51.100.53 (CẢ HAI edge cùng IP này)
#   - quảng bá 198.51.100.0/24 (DNS) và 192.0.2.0/24 (web) qua BGP cho isp
#   - kiểm tra sức khoẻ: không thấy datacenter (dc) nữa thì TỰ RÚT quảng bá,
#     giống thiết kế DNS edge của Facebook: "không phục vụ được thì đừng nhận traffic"
set -e
source /lab/nodes/common.sh
isolate

N="$EDGE"                           # 1 hoặc 2
PEER="10.255.$N.1"                  # isp
ME="10.255.$N.2"
DC="10.40.$N.1"                     # chân dc trên đường backbone của edge này

# IP anycast của DNS: gắn vào một card ảo, edge nào cũng có
ip link add anycast0 type dummy 2>/dev/null || true
ip addr add 198.51.100.53/32 dev anycast0 2>/dev/null || true
ip link set anycast0 up
# web của shop nằm trong dc, đi qua backbone
ip route replace 192.0.2.0/24 via "$DC"

cat > /etc/frr/frr.conf <<CONF
frr defaults traditional
hostname edge$N
log stdout
!
router bgp 64510
 bgp router-id $ME
 no bgp ebgp-requires-policy
 no bgp network import-check
 timers bgp 3 9
 neighbor $PEER remote-as 64500
 neighbor $PEER description isp
 address-family ipv4 unicast
  network 198.51.100.0/24
  network 192.0.2.0/24
 exit-address-family
!
CONF
start_frr

# DNS có thẩm quyền cho shop.lab, trả lời ở IP anycast
cat > /etc/dnsmasq.conf <<'CONF'
no-resolv
no-hosts
listen-address=198.51.100.53
bind-interfaces
auth-server=ns.shop.lab,198.51.100.53
auth-zone=lab
auth-ttl=30
host-record=shop.lab,192.0.2.80
log-queries
log-facility=-
CONF
dnsmasq --conf-file=/etc/dnsmasq.conf

# Health check: mỗi giây ping dc. Hỏng 3 lần liền -> rút quảng bá. Khoẻ lại -> quảng bá lại.
fails=0; announced=1
while true; do
  if ping -c1 -W1 "$DC" >/dev/null 2>&1; then
    fails=0
    if [ "$announced" = 0 ]; then
      vtysh -c 'conf t' -c 'router bgp 64510' -c 'address-family ipv4 unicast' \
            -c 'network 198.51.100.0/24' -c 'network 192.0.2.0/24' >/dev/null
      announced=1; echo "edge$N: thấy lại dc -> QUẢNG BÁ lại 198.51.100.0/24, 192.0.2.0/24"
    fi
  else
    fails=$((fails+1))
    if [ "$announced" = 1 ] && [ "$fails" -ge 3 ]; then
      vtysh -c 'conf t' -c 'router bgp 64510' -c 'address-family ipv4 unicast' \
            -c 'no network 198.51.100.0/24' -c 'no network 192.0.2.0/24' >/dev/null
      announced=0; echo "edge$N: mất dc 3 lần liền -> RÚT quảng bá 198.51.100.0/24, 192.0.2.0/24"
    fi
  fi
  ip route replace 192.0.2.0/24 via "$DC" 2>/dev/null || true   # đặt lại route sau khi cắm lại dây
  sleep 1
done
