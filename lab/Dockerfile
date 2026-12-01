# Một image dùng chung cho mọi máy trong lab: đủ công cụ để quan sát mạng.
# Mỗi máy chạy một script khác nhau trong lab/nodes/ để đóng vai trò của nó.
# frr (BGP), unbound/nsd (DNS thật), python3 (backend giả lập) dùng ở Phần 2.
FROM alpine:3.24

RUN apk add --no-cache \
      bash bash-completion less procps \
      iproute2 iputils mtr \
      bind-tools curl openssl ca-certificates \
      tcpdump iptables conntrack-tools \
      netcat-openbsd socat \
      nginx dnsmasq \
      frr unbound nsd \
      python3 iperf3 ethtool \
 && mkdir -p /run/nginx

ENV PS1='\[\e[1;36m\]\h\[\e[0m\]:\w\$ '
WORKDIR /root
CMD ["sleep", "infinity"]
