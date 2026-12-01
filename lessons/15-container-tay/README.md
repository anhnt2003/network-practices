# 15 · Tự dựng mạng container: Docker làm gì sau `-p 8080:80`

> **Phần 3 · Bên dưới container.** Cảnh riêng: `./netlab scene container`
> Cần biết trước: [01 · IP, gateway](../01-ip-subnet-gateway/README.md), [03 · TCP và port](../03-tcp/README.md), [04 · NAT](../04-nat/README.md)

Mỗi ngày bạn gõ `docker run -p 8080:80 nginx` hay `docker compose up`, và mọi thứ "cứ thế mà chạy".
Cả lab này cũng chạy trên Docker: mỗi máy `client`, `router`, `lb` là một container, mỗi mạng `lan`, `internet`, `dc` là một mạng Docker.
Bài này bỏ Docker sang một bên và **tự làm lại bằng tay**, khoảng hai chục lệnh: tạo "container", cắm dây cho nó, cho nó ra ngoài, rồi publish một cổng.
Sau đó, với chính những luật vừa viết, bạn tái hiện hai cái bẫy có thật mà Docker phải sửa hoặc cảnh báo trong tài liệu chính thức.

**Sau bài này bạn trả lời được:**
- Nhìn từ góc mạng, container là gì? `eth0@if12` trong container nghĩa là gì?
- `docker0`, `veth`, `-p 8080:80` thật ra là những lệnh Linux nào?
- Vì sao bật ufw chặn cổng 5432 mà database chạy bằng Docker vẫn bị gọi từ ngoài vào?
- Vì sao trước Docker 28, một máy cùng LAN gọi được cả những cổng bạn **không** publish?

## Câu chuyện thật

- **Bật firewall mà cổng vẫn mở.** Kịch bản quen thuộc: một VPS bật ufw, chỉ cho phép cổng 22, 80, 443. Bạn chạy `docker run -p 5432:5432 postgres` để tiện kết nối từ máy mình, và database lộ ra Internet dù ufw nói 5432 bị chặn. Tài liệu Docker ghi thẳng: *"Docker routes container traffic in the `nat` table, which means that packets are diverted before it reaches the `INPUT` and `OUTPUT` chains that ufw uses"*, tức là *"effectively ignoring your firewall configuration"*. ([Docker docs: packet filtering and firewalls][docker-ufw])
- **Docker Engine trước 28: cổng không publish vẫn gọi được từ LAN.** Ngày 28/2/2025, Docker công bố Engine 28 *"hardening container networking by default"*. Trước đó, nếu máy chạy Docker bật `ip_forward` và chuỗi `FORWARD` để `ACCEPT`, thì một máy khác **cùng LAN** chỉ cần thêm một route (`ip route add 172.17.0.2/32 via 10.0.0.3`) là gọi thẳng được vào container (`nc 172.17.0.2 3306`), kể cả cổng không publish. Lỗi này *"did not affect machines across the public internet"*, và Docker Desktop không bị ảnh hưởng. Từ bản 28, Docker *"explicitly drop[s] unsolicited inbound traffic to each container's internal IP unless that port was explicitly published"*. ([Docker blog][docker-28])
- Một báo cáo liên quan mở trên GitHub từ 25/5/2023: cổng publish chỉ cho `127.0.0.1` vẫn bị máy cùng LAN gọi tới, nếu máy đó tự thêm route. Issue được xếp vào milestone 28.0.0. ([moby/moby#45610][moby-45610])

Cả hai đều không phải lỗi "phần mềm viết sai" theo nghĩa thông thường. Chúng xảy ra vì **thứ tự** gói tin đi qua các luật trong kernel. Bài này cho bạn tự nhìn thấy thứ tự đó.

## Đoán trước

1. Bạn tạo một network namespace mới tinh. Gõ `ip addr` bên trong nó thì thấy gì?
2. "Container" `ctr1` (IP `172.18.0.2`) gửi request tới một máy khác trong LAN. Máy chủ đã bật chuyển tiếp gói nhưng **chưa** có NAT. Gói có tới được máy kia không? Trả lời có về được không?
3. Bạn publish cổng 8080 vào `ctr1`, rồi chặn cổng 8080 ở chuỗi `INPUT`, đúng chỗ ufw đặt luật. Máy cùng LAN gọi `:8080` có còn vào được không?

## Ý chính

Container **không** phải máy ảo. Nó là một tiến trình bình thường, được kernel đặt vào vài **namespace**: mỗi namespace che đi một phần của máy.
**Network namespace** cho tiến trình một bộ mạng riêng: card mạng riêng, IP riêng, bảng route riêng, iptables riêng, danh sách cổng đang nghe riêng.
Một namespace mới tinh chỉ có `lo`, và nó còn tắt. Muốn nó nói chuyện được, phải cắm dây:

- **veth**: một cặp card mạng ảo nối với nhau bằng một sợi "cáp". Gói vào đầu này thì ra đầu kia. Docker đặt một đầu vào namespace của container và đổi tên thành `eth0`, đầu còn lại để ở máy chủ.
- **bridge**: một switch ảo trong máy chủ. Docker gọi nó là `docker0` (mạng mặc định) hay `br-xxxx` (mạng tự tạo). Các đầu veth cắm vào bridge. Bridge có IP (`172.17.0.1`), làm gateway cho container.
- **Ra ngoài**: máy chủ bật `ip_forward` rồi thêm một luật `MASQUERADE`, đúng như router ở [bài 04](../04-nat/README.md).
- **Vào trong**: `-p 8080:80` là một luật `DNAT`: gói tới máy chủ cổng 8080 thì đổi đích thành `IP-container:80`.

<!-- FIGURE: tu-dung-docker
Người đọc: dev dùng Docker hằng ngày, đã học bài 01, 03, 04. Chế độ explainer.
Câu bước 1: Người đọc THẤY bên trong máy host 10.60.0.10 có bridge br0 172.18.0.1 (vai docker0) nối bằng hai cặp veth tới hai namespace ctr1 172.18.0.2 (web :80) và ctr2 172.18.0.3 (database :3306); hang-xom 10.60.0.20 ở ngoài cùng LAN; hai luật iptables trên host là cửa ra (MASQUERADE) và cửa vào (DNAT 8080 → 172.18.0.2:80).
Dữ kiện thật: ip -br link trên host: eth0@if936, br0, veth-ctr1@if2; trong ctr1: eth0@if4 172.18.0.2/24, default via 172.18.0.1; luật: -t nat -A POSTROUTING -s 172.18.0.0/24 ! -o br0 -j MASQUERADE; -t nat -A PREROUTING -p tcp --dport 8080 -j DNAT --to-destination 172.18.0.2:80.
-->
<picture>
  <source media="(prefers-color-scheme: dark)" srcset="figures/tu-dung-docker-dark.png">
  <img src="figures/tu-dung-docker-light.png" alt="Máy host 10.60.0.10 chứa bridge br0 172.18.0.1, hai cặp veth nối tới namespace ctr1 172.18.0.2 (web cổng 80) và ctr2 172.18.0.3 (database cổng 3306); hang-xom 10.60.0.20 ở cùng LAN; hai luật iptables trên host: MASQUERADE cho đường ra, DNAT 8080 tới 172.18.0.2:80 cho đường vào" width="666">
</picture>

| Docker làm | Lệnh Linux tương đương (bạn sẽ gõ) |
|---|---|
| Tạo container (về mặt mạng) | `ip netns add ctr1` |
| Tạo mạng `docker0` | `ip link add br0 type bridge` + gán `172.18.0.1/24` |
| Cắm container vào mạng | `ip link add veth-ctr1 type veth peer name eth0 netns ctr1` + `master br0` |
| Gán IP, gateway cho container | `ip -n ctr1 addr add 172.18.0.2/24 dev eth0` + `route add default via 172.18.0.1` |
| Cho container ra Internet | `sysctl net.ipv4.ip_forward=1` + `MASQUERADE` |
| `-p 8080:80` | `iptables -t nat ... -j DNAT --to-destination 172.18.0.2:80` |

## Thực hành

```bash
./netlab scene container up
./netlab scene container sh host
```

Cảnh có hai máy cùng một LAN `10.60.0.0/24`:

- `host` (`10.60.0.10`): đóng vai máy chạy Docker, nhưng chưa có Docker. Bạn dựng mọi thứ ở đây. Máy này chạy chế độ privileged để được tạo namespace.
- `hang-xom` (`10.60.0.20`): một máy khác trong LAN (đồng nghiệp, máy chủ bên cạnh, hay kẻ tò mò). Nó chạy một web nhỏ ở cổng 80, trả lời "gói tin tới từ IP nào".

```bash
ip -br addr
```

```
lo               UNKNOWN        127.0.0.1/8 ::1/128
eth0@if936       UP             10.60.0.10/24
```

Chưa có bridge nào, chưa có container nào. (Số sau `@if` của bạn sẽ khác. Bước 2 giải thích con số đó.)

### Bước 1: một namespace trống

```bash
ip netns add ctr1
ip netns exec ctr1 ip -br addr
ip netns exec ctr1 ping -c1 10.60.0.20
```

```
lo               DOWN
ping: connect: Network unreachable
```

`ip netns exec ctr1 <lệnh>` chạy một lệnh **bên trong** namespace `ctr1`, giống `docker exec`.
Bên trong chỉ có `lo`, và nó còn tắt. Không IP, không route, nên ping báo `Network unreachable` ngay, không phải đợi timeout.
Đây chính là `docker run --network none`. Thử thêm `ip netns exec ctr1 iptables -S`: `ctr1` có cả bộ iptables riêng, trống trơn.

### Bước 2: cắm dây: bridge và veth

Tạo "docker0" của riêng bạn, rồi một sợi cáp veth từ nó vào `ctr1`. `ip -n ctr1 ...` là cách viết tắt của `ip netns exec ctr1 ip ...`.

```bash
ip link add br0 type bridge
ip addr add 172.18.0.1/24 dev br0
ip link set br0 up

ip link add veth-ctr1 type veth peer name eth0 netns ctr1
ip link set veth-ctr1 master br0 up

ip -n ctr1 addr add 172.18.0.2/24 dev eth0
ip -n ctr1 link set eth0 up
ip -n ctr1 link set lo up
ip -n ctr1 route add default via 172.18.0.1
```

Dòng thứ tư tạo cả cặp veth một lúc: đầu `veth-ctr1` ở lại host, đầu kia được đặt thẳng vào `ctr1` với tên `eth0`. Dòng thứ năm cắm `veth-ctr1` vào bridge.

```bash
ip -n ctr1 -br addr
ip -n ctr1 route
ip -br link
```

```
lo               UNKNOWN        127.0.0.1/8 ::1/128
eth0@if4         UP             172.18.0.2/24 fe80::3496:66ff:fea3:5514/64

default via 172.18.0.1 dev eth0
172.18.0.0/24 dev eth0 proto kernel scope link src 172.18.0.2

lo               UNKNOWN        00:00:00:00:00:00 <LOOPBACK,UP,LOWER_UP>
eth0@if936       UP             3e:d1:af:92:34:ae <BROADCAST,MULTICAST,UP,LOWER_UP>
br0              UNKNOWN        fa:90:7f:5f:67:b9 <BROADCAST,MULTICAST,UP,LOWER_UP>
veth-ctr1@if2    UP             fa:90:7f:5f:67:b9 <BROADCAST,MULTICAST,UP,LOWER_UP>
```

Đọc tên card:

- Trong `ctr1`, `eth0@if4` nghĩa là "đầu bên kia của tôi là card số 4". Trên host, `veth-ctr1` chính là card số 4 (`ip link show veth-ctr1` in ra `4: veth-ctr1@if2`).
- Ngược lại, `veth-ctr1@if2` trỏ về card số 2 trong `ctr1`, tức `eth0` của nó.
- `eth0@if936` của chính `host` cũng vậy: `host` là một container, và đầu bên kia của nó là card số 936 trên máy chạy Docker. Vào `./netlab sh client` ở lab chính, gõ `ip -br link`: bạn sẽ thấy đúng kiểu tên này.

Container thứ hai làm y hệt. Để khỏi gõ lại, dùng `tao-ctr`: nó chạy đúng các lệnh trên và in ra từng lệnh.

```bash
tao-ctr ctr2 172.18.0.3
ip netns exec ctr1 ping -c2 172.18.0.3
```

```
+ ip netns add ctr2
+ ip link add veth-ctr2 type veth peer name eth0 netns ctr2
+ ip link set veth-ctr2 master br0 up
+ ip -n ctr2 addr add 172.18.0.3/24 dev eth0
+ ip -n ctr2 link set eth0 up
+ ip -n ctr2 link set lo up
+ ip -n ctr2 route add default via 172.18.0.1
64 bytes from 172.18.0.3: icmp_seq=1 ttl=64 time=0.539 ms
64 bytes from 172.18.0.3: icmp_seq=2 ttl=64 time=0.290 ms
```

`ctr1` gọi `ctr2` không qua router, không NAT: hai bên cùng subnet nên `ctr1` hỏi ARP rồi gửi thẳng (bài 01). `ttl=64` không bị trừ, vì không có bước định tuyến nào. Bridge học được MAC nào nằm ở cổng nào, giống một switch thật:

```bash
bridge fdb show br br0 | grep -v permanent
```

```
36:96:66:a3:55:14 dev veth-ctr1 master br0
86:d5:8c:5d:73:82 dev veth-ctr2 master br0
```

Đây là lý do hai container cùng một mạng Docker gọi nhau được mà không cần `-p`.

### Bước 3: ra ngoài: chuyển tiếp gói và MASQUERADE

Mở **terminal thứ hai**, vào `hang-xom` và nghe:

```bash
./netlab scene container sh hang-xom
tcpdump -lni eth0 tcp port 80
```

Quay lại terminal của `host`:

```bash
ip netns exec ctr1 curl -m 3 http://10.60.0.20
```

```
curl: (28) Connection timed out after 3004 milliseconds
```

`tcpdump` trên `hang-xom` không thấy gì. Gói của `ctr1` tới được `host` (qua veth, qua bridge) nhưng dừng ở đó:

```bash
sysctl net.ipv4.ip_forward
```

```
net.ipv4.ip_forward = 0
```

Mặc định Linux **không** chuyển tiếp gói của người khác. Gói của `ctr1` có đích `10.60.0.20`, không phải của `host`, nên bị bỏ. Docker bật cái này lúc khởi động. Bạn tự bật:

```bash
sysctl -w net.ipv4.ip_forward=1
ip netns exec ctr1 curl -m 3 http://10.60.0.20
```

Vẫn timeout. Nhưng lần này `tcpdump` bên `hang-xom` thấy:

```
04:47:35.113932 IP 172.18.0.2.56506 > 10.60.0.20.80: Flags [S], seq 1531269469, ...
04:47:36.168373 IP 172.18.0.2.56506 > 10.60.0.20.80: Flags [S], seq 1531269469, ...
04:47:37.193305 IP 172.18.0.2.56506 > 10.60.0.20.80: Flags [S], seq 1531269469, ...
```

Gói **tới nơi**, với IP nguồn `172.18.0.2`. `hang-xom` muốn trả lời nhưng không biết `172.18.0.0/24` nằm ở đâu: dải đó chỉ tồn tại bên trong `host`. Không có `SYN-ACK` nào, `ctr1` gửi lại `SYN` hai lần rồi bỏ cuộc.
Đây đúng là tình huống của mạng nhà ở [bài 04](../04-nat/README.md): IP private không ai ngoài kia trả lời được. `conntrack` trên host cho thấy nó đang chờ một câu trả lời gửi tới `dst=172.18.0.2`:

```bash
conntrack -L -p tcp --dport 80
```

```
tcp  6 116 SYN_SENT src=172.18.0.2 dst=10.60.0.20 sport=56506 dport=80 [UNREPLIED] src=10.60.0.20 dst=172.18.0.2 sport=80 dport=56506 ...
```

Sửa giống router nhà bạn, và giống hệt luật Docker tạo cho mỗi mạng:

```bash
iptables -t nat -A POSTROUTING -s 172.18.0.0/24 ! -o br0 -j MASQUERADE
ip netns exec ctr1 curl -m 3 http://10.60.0.20
ip netns exec ctr2 curl -m 3 http://10.60.0.20
```

```
hang-xom (10.60.0.20): gói tin tới từ 10.60.0.10
hang-xom (10.60.0.20): gói tin tới từ 10.60.0.10
```

Đọc luật: gói **từ** `172.18.0.0/24`, **không** đi ra qua `br0` (tức là đi ra ngoài, không phải container gọi nhau), thì đổi IP nguồn thành IP của card đi ra.
`hang-xom` giờ thấy `10.60.0.10` và trả lời về đó. Dòng conntrack mới có nửa sau là `dst=10.60.0.10`:

```
tcp  6 119 TIME_WAIT src=172.18.0.2 dst=10.60.0.20 sport=56520 dport=80 src=10.60.0.20 dst=10.60.0.10 sport=80 dport=56520 [ASSURED] ...
```

### Bước 4: publish một cổng: DNAT

Chạy một web nhỏ trong `ctr1`, cổng 80:

```bash
ip netns exec ctr1 mini-web ctr1 80 &
```

Từ `hang-xom` (terminal 2, `Ctrl+C` để thoát tcpdump):

```bash
curl -m 3 http://10.60.0.10:8080
```

```
curl: (7) Failed to connect to 10.60.0.10:8080 after 0 ms: Could not connect to server
```

Trên `host` không ai nghe cổng 8080 nên kernel trả `RST` ngay (bài 03). Giờ làm điều `-p 8080:80` làm:

```bash
iptables -t nat -A PREROUTING -p tcp --dport 8080 -j DNAT --to-destination 172.18.0.2:80
```

Gọi lại từ `hang-xom`:

```
Xin chào từ ctr1 (172.18.0.2:80)
Bạn đến từ: 10.60.0.20
```

Gói tới `10.60.0.10:8080` bị đổi đích thành `172.18.0.2:80` ngay khi vừa vào host. `ctr1` thấy IP thật của `hang-xom`, vì DNAT chỉ đổi đích, không đổi nguồn. Khác với `lb` ở [bài 06](../06-load-balancer/README.md): `lb` là proxy, mở một kết nối mới nên web1 chỉ thấy IP của `lb`.

Hai điều lạ đáng để ý:

```bash
ss -lnt
curl -m 3 http://10.60.0.10:8080
```

```
State  Recv-Q Send-Q Local Address:Port  Peer Address:Port
LISTEN 0      4096      127.0.0.11:42837      0.0.0.0:*

curl: (7) Failed to connect to 10.60.0.10:8080 after 0 ms: Could not connect to server
```

- `ss` **không** thấy ai nghe cổng 8080, vậy mà từ ngoài gọi vào được. Cổng "mở" nhờ một luật NAT, không nhờ một tiến trình. (`127.0.0.11` là DNS nội bộ Docker cấp cho chính container `host`, bỏ qua.)
- Chính `host` gọi `10.60.0.10:8080` thì **không** được. Gói do máy tự tạo ra không đi qua `PREROUTING`, nên luật DNAT không áp dụng. Phần "Phá thử" bắt bạn sửa chỗ này.

### So với Docker thật

Mở một terminal trên máy bạn (không phải trong `host`):

```bash
./netlab scene container do soi-docker
```

Lệnh này chạy một container dùng chung mạng với **máy chạy Docker** (`--net=host`), rồi in các luật iptables Docker đã tạo cho mạng LAN của cảnh này. Máy bạn có thể là chính Linux, hoặc máy ảo Linux bên dưới Docker Desktop / OrbStack. Lệnh chỉ đọc, không sửa gì. Trên máy mình (OrbStack, Docker Engine 29.4.0):

```
Mạng lan của cảnh (10.60.0.0/24) là bridge br-70ea4d5b3992 trên máy chạy Docker.

== bảng nat (DNAT cho cổng publish, MASQUERADE cho đường ra) ==
-A PREROUTING -m addrtype --dst-type LOCAL -j DOCKER
-A OUTPUT ! -d 127.0.0.0/8 -m addrtype --dst-type LOCAL -j DOCKER
-A POSTROUTING -s 10.60.0.0/24 ! -o br-70ea4d5b3992 -j MASQUERADE
-A DOCKER -d 127.0.0.1/32 ! -i br-70ea4d5b3992 -p tcp -m tcp --dport 18080 -j DNAT --to-destination 10.60.0.20:80

== bảng filter (chuỗi FORWARD) ==
-A FORWARD -j DOCKER-USER
-A FORWARD -j DOCKER-FORWARD
-A DOCKER -d 10.60.0.20/32 ! -i br-70ea4d5b3992 -o br-70ea4d5b3992 -p tcp -m tcp --dport 80 -j ACCEPT
-A DOCKER ! -i br-70ea4d5b3992 -o br-70ea4d5b3992 -j DROP
-A DOCKER-BRIDGE -o br-70ea4d5b3992 -j DOCKER
-A DOCKER-CT -o br-70ea4d5b3992 -m conntrack --ctstate RELATED,ESTABLISHED -j ACCEPT
-A DOCKER-FORWARD -j DOCKER-CT
-A DOCKER-FORWARD -j DOCKER-INTERNAL
-A DOCKER-FORWARD -j DOCKER-BRIDGE
-A DOCKER-FORWARD -i br-70ea4d5b3992 -j ACCEPT
-A DOCKER-USER -j ACCEPT

== bảng raw ==
(trống)
```

Cảnh này có đúng một cổng publish: `hang-xom` khai báo `ports: ["127.0.0.1:18080:80"]` trong `docker-compose.yml`. Đặt cạnh luật bạn tự viết:

| Bạn viết | Docker viết |
|---|---|
| `-A POSTROUTING -s 172.18.0.0/24 ! -o br0 -j MASQUERADE` | `-A POSTROUTING -s 10.60.0.0/24 ! -o br-70ea... -j MASQUERADE` |
| `-A PREROUTING -p tcp --dport 8080 -j DNAT --to-destination 172.18.0.2:80` | `-A DOCKER -d 127.0.0.1/32 ! -i br-70ea... -p tcp --dport 18080 -j DNAT --to-destination 10.60.0.20:80` |

Khác biệt nhỏ: Docker chỉ nhảy vào chuỗi `DOCKER` khi đích là một IP **của chính máy này** (`--dst-type LOCAL`), có thêm một luật ở `OUTPUT` cho gói do máy tự tạo, và `-d 127.0.0.1` vì cổng chỉ publish cho localhost.
Các luật ở bảng `filter` thì bạn sẽ tự viết lại ở sự cố 2.

Dòng `-A DOCKER-USER -j ACCEPT` **không** phải của Docker: Docker để trống chuỗi `DOCKER-USER` cho bạn tự thêm luật. Trên máy mình có dòng này, nhiều khả năng do OrbStack thêm vào để máy Mac gọi thẳng được IP container. Dòng đó chấp nhận mọi gói ngay đầu `FORWARD`, nên các luật `DROP` phía sau không bao giờ được chạy tới. Máy ảo đó không nằm trong LAN thật của bạn, nhưng trên một máy chủ Linux thì một dòng như vậy sẽ mở toang mọi container.

## Sự cố 1: bật firewall mà cổng vẫn mở

Sếp dặn: "cổng 8080 không được mở ra LAN". Bạn làm như ufw: thêm luật chặn vào chuỗi `INPUT` của `host`.

```bash
iptables -A INPUT -p tcp --dport 8080 -j DROP
```

Đoán trước khi chạy: `hang-xom` gọi `:8080` còn được không?

```bash
# trên hang-xom
curl -m 3 http://10.60.0.10:8080
```

```
Xin chào từ ctr1 (172.18.0.2:80)
Bạn đến từ: 10.60.0.20
```

Vẫn vào được. Xem bộ đếm của từng luật (`-v` in cột `pkts`):

```bash
iptables -L INPUT -v -n
iptables -t nat -L PREROUTING -v -n
```

```
Chain INPUT (policy ACCEPT 0 packets, 0 bytes)
 pkts bytes target     prot opt in     out     source               destination
    0     0 DROP       tcp  --  *      *       0.0.0.0/0            0.0.0.0/0            tcp dpt:8080

Chain PREROUTING (policy ACCEPT 0 packets, 0 bytes)
 pkts bytes target     prot opt in     out     source               destination
    2   120 DNAT       tcp  --  *      *       0.0.0.0/0            0.0.0.0/0            tcp dpt:8080 to:172.18.0.2:80
```

Luật `DROP` đếm được **0 gói**: không gói nào đi qua nó. Còn luật `DNAT` đếm 2 gói, mỗi lần `hang-xom` gọi là một gói. (Bảng `nat` chỉ xem gói **đầu tiên** của mỗi kết nối, các gói sau đi theo sổ conntrack.)

<!-- FIGURE: hai-nga-re
Người đọc: dev đã làm bước 1-4 bài này, đã học NAT/conntrack bài 04. Chế độ explainer.
Câu bước 1: Người đọc THẤY gói tới 10.60.0.10:8080 đi qua raw PREROUTING (đích vẫn là 10.60.0.10:8080), rồi nat PREROUTING đổi đích thành 172.18.0.2:80, rồi tới ngã rẽ định tuyến: vì đích giờ là máy khác nên rẽ sang FORWARD (DOCKER-USER, DOCKER) rồi POSTROUTING rồi br0 tới ctr1; nhánh INPUT, nơi ufw đặt luật, gói không bao giờ đi qua; ở FORWARD luật --dport 8080 không khớp nữa vì cổng đã là 80, phải dùng --ctorigdstport 8080.
Dữ kiện thật: iptables -L INPUT -v: DROP tcp dpt:8080 = 0 pkts; nat PREROUTING DNAT = 2 pkts; FORWARD -p tcp --dport 8080 -j DROP = 0 pkts (curl vẫn chạy); FORWARD -m conntrack --ctorigdstport 8080 -j DROP = 3 pkts (curl timeout); raw PREROUTING -d 172.18.0.0/24 ! -i br0 -j DROP chặn gọi thẳng 172.18.0.2 nhưng 10.60.0.10:8080 vẫn chạy.
-->
<picture>
  <source media="(prefers-color-scheme: dark)" srcset="figures/hai-nga-re-dark.png">
  <img src="figures/hai-nga-re-light.png" alt="Đường đi của gói tới 10.60.0.10:8080 trong kernel: raw PREROUTING, rồi nat PREROUTING đổi đích thành 172.18.0.2:80, rồi ngã rẽ định tuyến; vì đích là máy khác nên gói rẽ sang FORWARD, POSTROUTING, br0 tới ctr1, không bao giờ đi qua INPUT nơi ufw đặt luật" width="666">
</picture>

Thứ tự là mấu chốt. Gói vào card mạng đi qua `PREROUTING` **trước**, và luật DNAT nằm ở đó. Ra khỏi `PREROUTING`, đích của gói đã là `172.18.0.2:80`.
Sau đó kernel mới quyết định: đích có phải IP của máy này không?

- **Có** → chuỗi `INPUT` → giao cho tiến trình trên máy. ufw đặt luật ở đây.
- **Không** → chuỗi `FORWARD` → chuyển tiếp sang card khác. Gói publish đi đường này.

Luật trong `INPUT` chỉ bảo vệ những gì **chính máy chủ** đang nghe. Cổng publish không bao giờ đi qua đó.

Thử chặn ở `FORWARD` thay vì `INPUT`:

```bash
iptables -I FORWARD -p tcp --dport 8080 -j DROP
```

Gọi lại từ `hang-xom`: vẫn vào được. `iptables -L FORWARD -v -n` vẫn đếm **0 gói** ở luật này. Bạn đoán được vì sao không?

<details><summary>Vì sao</summary>

Tới `FORWARD` thì đích đã bị DNAT đổi thành `172.18.0.2:80`. Không còn gói nào có cổng đích 8080 để khớp. Tài liệu Docker nói đúng điều này về chuỗi `DOCKER-USER`: *"When packets arrive to the `DOCKER-USER` chain, they have already passed through a Destination Network Address Translation (DNAT) filter."* ([Docker docs: iptables][docker-ipt])
</details>

Muốn khớp theo cổng **gốc**, hỏi sổ conntrack: nó vẫn nhớ gói lúc đầu đi tới cổng nào.

```bash
iptables -D FORWARD -p tcp --dport 8080 -j DROP
iptables -I FORWARD -p tcp -m conntrack --ctorigdstport 8080 -j DROP
```

```
curl: (28) Connection timed out after 3001 milliseconds
```

```
 pkts bytes target     prot opt in     out     source               destination
    3   180 DROP       tcp  --  *      *       0.0.0.0/0            0.0.0.0/0            ctorigdstport 8080
```

Chặn được: 3 gói `SYN` (1 lần gửi, 2 lần gửi lại) bị vứt. Tài liệu Docker hướng dẫn đúng cách này, đặt trong `DOCKER-USER`: `iptables -I DOCKER-USER -p tcp -m conntrack --ctorigdst 198.51.100.2 --ctorigdstport 80 -j ACCEPT`.

Trong thực tế, cách sửa tốt hơn là **đừng publish** những gì không cần ra ngoài. Database chỉ app dùng thì để app gọi qua mạng nội bộ của Docker. Cần gọi từ chính máy mình thì publish cho localhost: `-p 127.0.0.1:5432:5432`.

Dọn luật trước khi sang sự cố 2:

```bash
iptables -D FORWARD -p tcp -m conntrack --ctorigdstport 8080 -j DROP
iptables -D INPUT -p tcp --dport 8080 -j DROP
```

## Sự cố 2: cổng không publish vẫn bị gọi từ LAN (Docker trước bản 28)

`ctr2` chạy "database nội bộ" ở cổng 3306 và **không** publish:

```bash
ip netns exec ctr2 mini-web "ctr2, database nội bộ" 3306 &
```

Từ `hang-xom`, gọi thẳng IP của container:

```bash
curl -m 3 http://172.18.0.3:3306
```

```
curl: (7) Failed to connect to 172.18.0.3:3306 after 0 ms: Could not connect to server
```

Có vẻ an toàn: `hang-xom` không biết đường tới `172.18.0.0/24`. Nhưng một route là thứ **ai cũng tự thêm được** trên máy của mình. Đây đúng là lệnh trong bài viết của Docker, chỉ khác IP:

```bash
ip route add 172.18.0.0/24 via 10.60.0.10
curl -m 3 http://172.18.0.3:3306
curl -m 3 http://172.18.0.2
```

```
Xin chào từ ctr2, database nội bộ (172.18.0.3:3306)
Bạn đến từ: 10.60.0.20
Xin chào từ ctr1 (172.18.0.2:80)
Bạn đến từ: 10.60.0.20
```

Database "nội bộ" trả lời một máy lạ trong LAN. Không có luật NAT nào dính vào đây cả: `hang-xom` gửi gói tới `172.18.0.3`, `host` thấy đó không phải IP của mình, mà `ip_forward` đang bật và `FORWARD` để `ACCEPT`, nên nó chuyển tiếp vào `br0`.
"Publish" chỉ là một luật DNAT. Không publish **không** có nghĩa là bị chặn, nếu không có luật nào chặn.

Docker từ bản 28 chặn chuyện này bằng chính các luật bạn đã thấy trong `soi-docker`. Viết lại cho `br0`:

```bash
iptables -A FORWARD -o br0 -m conntrack --ctstate RELATED,ESTABLISHED -j ACCEPT   # DOCKER-CT: trả lời cho kết nối đã có
iptables -A FORWARD -d 172.18.0.2 ! -i br0 -o br0 -p tcp --dport 80 -j ACCEPT    # DOCKER: cổng đã publish
iptables -A FORWARD ! -i br0 -o br0 -j DROP                                       # DOCKER: mọi thứ khác đi vào bridge
```

Kiểm tra lại từ `hang-xom` và từ trong các container:

```
hang-xom$ curl -m 3 http://172.18.0.3:3306        → curl: (28) Connection timed out after 3002 milliseconds
hang-xom$ curl -m 3 http://10.60.0.10:8080        → Xin chào từ ctr1 (172.18.0.2:80)
host$ ip netns exec ctr2 curl -m 3 http://10.60.0.20         → hang-xom (10.60.0.20): gói tin tới từ 10.60.0.10
host$ ip netns exec ctr1 curl -m 3 http://172.18.0.3:3306    → Xin chào từ ctr2, database nội bộ (172.18.0.3:3306)
```

Database đã kín. Cổng publish vẫn chạy, container vẫn ra ngoài được và vẫn gọi nhau được.
Luật thứ nhất cần thiết vì gói **trả lời** từ ngoài vào (của kết nối do container mở) cũng đi vào `br0` từ một card khác: thiếu nó thì `DROP` chặn luôn cả câu trả lời.

### Thêm một lớp: bảng raw

Còn một khe: `hang-xom` vẫn gọi thẳng được `172.18.0.2:80`, vì luật `ACCEPT` cổng đã publish khớp sau DNAT, mà gọi thẳng thì đích cũng là `172.18.0.2:80`.
Tài liệu Docker mô tả cách chặn việc gọi thẳng IP container: *"These packets are dropped by a rule in the `raw` table's `PREROUTING` chain, which is processed before the `filter` table"*. ([Docker docs: iptables][docker-ipt])

```bash
iptables -t raw -A PREROUTING -d 172.18.0.0/24 ! -i br0 -j DROP
```

```
hang-xom$ curl -m 3 http://172.18.0.2          → curl: (28) Connection timed out after 3006 milliseconds
hang-xom$ curl -m 3 http://10.60.0.10:8080     → Xin chào từ ctr1 (172.18.0.2:80)
```

Vì sao luật này không làm hỏng cổng 8080? Nhìn lại hình: bảng `raw` đứng **trước** DNAT. Ở đó gói publish vẫn còn đích `10.60.0.10:8080`, không khớp `-d 172.18.0.0/24`. Chỉ gói gọi thẳng IP container mới khớp.
(Trên máy mình, bảng raw trống, khớp với việc OrbStack cho máy Mac gọi thẳng IP container.)

Dọn dẹp: `./netlab scene container reset` dựng lại cả hai máy từ đầu. Muốn nhảy thẳng tới hai sự cố mà không gõ lại bước 1-4: `./netlab scene container do dung-san`.

## Phá thử

- Cho chính `host` gọi được `http://10.60.0.10:8080`. Gợi ý: gói do máy tự tạo đi qua chuỗi `OUTPUT` của bảng `nat`, không qua `PREROUTING`. So với dòng `-A OUTPUT ! -d 127.0.0.0/8 -m addrtype --dst-type LOCAL -j DOCKER` của Docker. Sau đó thử `curl localhost:8080`: vì sao vẫn không được, và vì sao Docker phải chạy thêm tiến trình `docker-proxy`?
- Tạo mạng thứ hai: `br1` với `172.19.0.1/24` và `ctr3` (`172.19.0.2`) cắm vào đó. Khi chưa có luật `DROP`, `ctr3` gọi được `172.18.0.3:3306` không? Khi có thì sao? Đây là cách Docker cách ly hai mạng khác nhau trên cùng một máy.
- Bỏ luật `MASQUERADE`, giữ nguyên DNAT. `hang-xom` gọi `:8080` còn được không? Vì sao chiều vào không cần MASQUERADE?

## Áp vào hệ thống của bạn

- **Đừng publish database, cache, service nội bộ.** Để chúng trong mạng của Compose, app gọi bằng tên service. Cần gọi từ máy mình thì publish cho localhost: `"127.0.0.1:5432:5432"`.
- **Firewall trên máy chạy Docker:** luật cho container đặt trong `DOCKER-USER`, khớp theo IP/cổng **bên trong** container, hoặc theo cổng gốc với `-m conntrack --ctorigdstport`. Luật ufw ở `INPUT` không có tác dụng với cổng publish.
- **Kiểm tra từ một máy khác**, không phải từ chính máy chủ: `nc -vz <ip> <cổng>` hoặc `nmap`. `ss -lnt` trên máy chủ không đủ: một luật DNAT mở cổng mà không cần ai "nghe".
- **Docker Engine trên máy chủ Linux nên từ bản 28 trở lên** (`docker version`). Kiểm tra `sudo iptables -S DOCKER` có dòng `! -i docker0 -o docker0 -j DROP`.
- **Kubernetes dùng đúng các mảnh này:** mỗi Pod là một network namespace, CNI cắm veth cho nó, Service và NodePort là các luật DNAT do kube-proxy viết (ở chế độ iptables). Điều bạn vừa thấy về `INPUT` và `FORWARD` vẫn đúng ở đó.

## Tự kiểm tra

<details><summary>1. Nhìn từ góc mạng, container khác một tiến trình bình thường ở điểm nào?</summary>

Nó chạy trong một network namespace riêng: card mạng, IP, bảng route, iptables, danh sách cổng đang nghe đều riêng. Ngoài ra nó vẫn là một tiến trình của cùng một kernel, không có máy ảo nào.
</details>

<details><summary>2. Trong container bạn thấy <code>eth0@if12</code>. Số 12 là gì?</summary>

Chỉ số (ifindex) của đầu veth bên kia, nằm trong namespace của máy chạy Docker. `ip link` trên máy đó sẽ có card số 12 tên `vethxxxx`, cắm vào bridge `docker0` hoặc `br-xxxx`.
</details>

<details><summary>3. Đã bật <code>ip_forward</code>, vì sao <code>ctr1</code> gọi <code>hang-xom</code> vẫn timeout? Bằng chứng nằm ở đâu?</summary>

Gói tới nơi với IP nguồn `172.18.0.2` (tcpdump trên `hang-xom` thấy 3 gói `SYN`), nhưng `hang-xom` không có đường tới `172.18.0.0/24` nên không trả lời được. Dòng conntrack `[UNREPLIED] ... dst=172.18.0.2` cho thấy host đang chờ một câu trả lời gửi tới IP private đó. MASQUERADE đổi nguồn thành `10.60.0.10` thì mới có đường về.
</details>

<details><summary>4. Vì sao luật chặn 8080 ở <code>INPUT</code> không có tác dụng, và chặn <code>--dport 8080</code> ở <code>FORWARD</code> cũng không?</summary>

DNAT ở `PREROUTING` chạy trước quyết định định tuyến. Sau DNAT, đích là `172.18.0.2:80`, không phải máy này, nên gói đi `FORWARD` chứ không qua `INPUT`. Tới `FORWARD` thì cổng đích đã là 80, nên `--dport 8080` không khớp. Phải dùng `-m conntrack --ctorigdstport 8080`, hoặc khớp theo `-d 172.18.0.2 --dport 80`.
</details>

<details><summary>5. Docker 28 chặn sự cố 2 thế nào? Vì sao luật ở bảng raw không làm hỏng cổng đã publish?</summary>

Trong `filter`, Docker thêm luật: vào bridge từ card khác thì chỉ cho qua gói trả lời của kết nối đã có và gói tới đúng cổng đã publish, còn lại `DROP`. Ở bảng `raw`, luật chặn gói đi thẳng tới IP container từ ngoài bridge. Bảng `raw` chạy trước DNAT, nên gói publish lúc đó còn đích là IP của máy chủ và không khớp.
</details>

<details><summary>6. Bằng lời của bạn: <code>docker run -p 8080:80 nginx</code> làm gì trên mạng?</summary>

Tạo một network namespace cho container. Tạo một cặp veth, đặt một đầu vào container tên `eth0`, cắm đầu kia vào bridge `docker0`. Gán IP `172.17.0.x` và default route qua `172.17.0.1`. Máy chủ đã bật `ip_forward` và có luật MASQUERADE cho dải đó để container ra ngoài. Cuối cùng thêm một luật DNAT: gói tới cổng 8080 của máy chủ thì đổi đích thành `172.17.0.x:80`, kèm một luật `ACCEPT` trong `FORWARD` cho đúng cổng đó.
</details>

## Thuật ngữ

| Thuật ngữ | Nghĩa trong bài này |
|---|---|
| Network namespace | Một bộ mạng riêng trong kernel: card, IP, route, iptables, cổng |
| veth | Cặp card mạng ảo nối với nhau, vào đầu này ra đầu kia |
| Bridge | Switch ảo trong máy chủ (`docker0`, `br-xxxx`, `br0` trong bài) |
| `ip_forward` | Công tắc cho phép Linux chuyển tiếp gói không phải của mình |
| DNAT | Đổi địa chỉ/cổng **đích** của gói. `-p 8080:80` là một luật DNAT |
| MASQUERADE | Đổi địa chỉ **nguồn** thành IP của card đi ra (bài 04) |
| `PREROUTING`, `INPUT`, `FORWARD`, `POSTROUTING` | Các điểm trên đường đi của gói trong kernel nơi iptables chạy luật |
| Bảng `raw` | Bảng chạy sớm nhất ở `PREROUTING`, trước cả conntrack và DNAT |
| `DOCKER-USER` | Chuỗi Docker để trống cho bạn đặt luật firewall cho container |

## Nguồn

- [docker-28]: Docker blog, *Docker Engine v28: Hardening Container Networking by Default* (28/2/2025). https://www.docker.com/blog/docker-engine-28-hardening-container-networking-by-default/
- [moby-45610]: GitHub moby/moby #45610, *Publishing ports explicitly to private networks should not be accessible from LAN hosts* (mở 25/5/2023). https://github.com/moby/moby/issues/45610
- [docker-ufw]: Docker docs, *Packet filtering and firewalls*. https://docs.docker.com/engine/network/packet-filtering-firewalls/
- [docker-ipt]: Docker docs, *Docker with iptables*. https://docs.docker.com/engine/network/firewall-iptables/

[docker-28]: https://www.docker.com/blog/docker-engine-28-hardening-container-networking-by-default/
[moby-45610]: https://github.com/moby/moby/issues/45610
[docker-ufw]: https://docs.docker.com/engine/network/packet-filtering-firewalls/
[docker-ipt]: https://docs.docker.com/engine/network/firewall-iptables/

Bài trước: [← 14 · Chứng chỉ](../14-chung-chi/README.md) · Về [bản đồ](../00-ban-do/README.md) · Tiếp theo: [Lộ trình](../../README.md#lộ-trình-tiếp-theo)
