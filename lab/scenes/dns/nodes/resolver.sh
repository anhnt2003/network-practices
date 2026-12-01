#!/usr/bin/env bash
# resolver: unbound, resolver ĐỆ QUY thật. Nó không được cấu hình sẵn shop.lab ở đâu:
# chỉ biết IP của root (root hints), rồi tự đi hỏi root -> tld -> auth.
set -e
ip route del default 2>/dev/null || true
cat > /etc/unbound/root.hints <<'H'
.                       3600000 IN NS ns1.root-servers.lab.
ns1.root-servers.lab.   3600000 IN A  10.50.0.2
H
cat > /etc/unbound/unbound.conf <<'CONF'
server:
  interface: 0.0.0.0
  access-control: 10.50.0.0/24 allow
  do-ip6: no
  module-config: "iterator"
  root-hints: /etc/unbound/root.hints
  qname-minimisation: no
  use-syslog: no
  logfile: ""
  log-queries: yes
  log-replies: yes
  verbosity: 1
  # thử nghiệm ở bài 09: serve-expired cho phép trả bản ghi đã hết hạn khi nguồn gốc không trả lời
  serve-expired: no
remote-control:
  control-enable: yes
  control-interface: 127.0.0.1
  control-use-cert: no
CONF
exec unbound -d -c /etc/unbound/unbound.conf
