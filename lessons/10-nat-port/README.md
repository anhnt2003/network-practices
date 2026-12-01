# 10 · Hết port: NAT gateway, conntrack, và client không biết dùng lại kết nối

> **Phần 2 · Đào sâu qua sự cố thật.** Lab chính (`./netlab up`)
> Cần biết trước: [03 · TCP và port](../03-tcp/README.md), [04 · NAT](../04-nat/README.md)

Bài 04 cho thấy router đổi IP nguồn và ghi mỗi kết nối vào "sổ" conntrack. Nhưng sổ có giới hạn, và mỗi kết nối cần một **port** ở phía ngoài.
Trên cloud, đây là nguồn gốc của một loại sự cố rất hay gặp và rất khó hiểu: *"service gọi API bên ngoài bị timeout chập chờn, CPU thấp, không có lỗi gì trong log"*.

**Sau bài này bạn trả lời được:**
- Một IP của NAT gateway mở được bao nhiêu kết nối? Vì sao giới hạn tính theo **từng đích**?
- `TIME_WAIT` là gì, và vì sao một client gọi API "đúng cách" (mỗi request một kết nối mới) lại tự làm cạn port của chính mình?
- Connection pooling / keep-alive giải quyết điều đó thế nào?

## Câu chuyện thật

**Giới hạn của NAT trên cloud là con số cụ thể, có metric riêng:**
- AWS NAT Gateway: *"Each IPv4 address can support up to 55,000 simultaneous connections to each unique destination"*. "Đích" là bộ (IP đích, port đích, giao thức). Metric `ErrorPortAllocation` đếm số lần NAT gateway **không cấp được port nguồn**. ([AWS NAT gateway basics][aws-nat], [metrics][aws-metric])
- Kết nối qua NAT gateway idle **350 giây** thì bị cắt. Gói tiếp theo sẽ nhận **RST**, không phải FIN. Client giữ kết nối cũ trong pool sẽ gặp lỗi "connection reset" khi dùng lại. ([AWS troubleshooting][aws-ts])
- Azure Load Balancer mặc định chia port SNAT theo kích thước pool: 1.024 port mỗi VM khi có tới 50 VM, xuống còn **32 port** mỗi VM khi có 801-1.000 VM. Microsoft viết rõ: *"Don't use default port allocation for production workloads"*. App Service chỉ có **128** port SNAT mỗi instance; triệu chứng là chậm, 5xx chập chờn, timeout. ([Azure outbound][azure-lb], [App Service][azure-app])

**Phía client cũng có thể tự cạn port:**
- **Bluesky, 4/2026:** một endpoint thiếu giới hạn concurrency. Mỗi request có thể chứa 15-20 nghìn URI, mỗi URI mở một kết nối tới memcached rồi đóng. Socket đóng dồn vào `TIME_WAIT` và *"exhaust all available ports"*. Log đầy `bind: address already in use`. Khoảng một nửa người dùng bị ảnh hưởng, chập chờn trong khoảng 8 giờ. ([Bluesky postmortem][bsky])
- **Heroku, 8/2016:** router gặp `EADDRINUSE` ngay cả khi chưa mở hết 65.536 kết nối, vì cách thư viện gọi `bind()` trước `connect()`. ([Heroku][heroku])

**Bảng conntrack đầy:** khi số kết nối vượt `nf_conntrack_max`, kernel in `nf_conntrack: table full, dropping packet` và vứt gói. Một báo cáo thật trên Kubernetes: health check của pod hỏng, pod restart liên tục, ingress chết. ([kubernetes#71261][k8s])

## Đoán trước

1. Một NAT chỉ còn **5** port. Đã có 5 kết nối đang mở tới `203.0.113.80:80`. Kết nối thứ 6 tới **cùng đích** thì sao? Còn kết nối tới `203.0.113.80:443`?
2. Client có 10 port tạm. Nó gọi API 12 lần liên tiếp, mỗi lần một kết nối mới, mỗi lần xong ngay. Lần thứ mấy thì hỏng, và hỏng kiểu gì?

## Ý chính

### Vì sao giới hạn là "theo từng đích"

Một kết nối TCP được định danh bằng **4 thứ**: IP nguồn, port nguồn, IP đích, port đích (bài 03).
Sau NAT, IP nguồn của mọi kết nối là **một**, IP của NAT. Vậy với **cùng một đích**, thứ duy nhất phân biệt các kết nối là **port nguồn**. Port có khoảng 64 nghìn giá trị, nên trần là vài chục nghìn kết nối đồng thời tới một đích.
Với đích **khác**, cùng port nguồn đó dùng lại được, vì bộ 4 đã khác nhau. Đó là lý do AWS ghi "55.000 tới **mỗi** đích".

### TIME_WAIT: port bị giữ thêm sau khi đóng

Bên nào **đóng kết nối trước** thì giữ socket ở trạng thái `TIME_WAIT` thêm một lúc, để gói tin đến muộn của kết nối cũ không bị nhầm sang kết nối mới cùng bộ 4.
Trên Linux đó là **60 giây**, một hằng số biên dịch sẵn trong kernel (`TCP_TIMEWAIT_LEN`), không chỉnh được bằng sysctl. (Hay bị nhầm với `tcp_fin_timeout`, vốn là timeout của một trạng thái khác.) ([tcp.h][tcph], [ip-sysctl][ipsysctl])
Dải port tạm mặc định của Linux là 32768-60999, tức 28.232 port. Mở rồi đóng kết nối mới liên tục tới **cùng** một đích thì trần là khoảng 28.232 / 60 ≈ **470 kết nối mới mỗi giây**.

<!-- FIGURE: het-port-theo-dich
Người đọc: dev đã học bài 03-04. Chế độ explainer.
Câu bước 1: Người đọc THẤY bảng port của NAT như một dãy ô: 5 ô 40000-40004 đều đã bị chiếm bởi 5 kết nối tới 203.0.113.80:80, nên kết nối thứ 6 tới cùng đích không có ô và bị vứt (timeout 5 s, insert_failed=5), trong khi kết nối tới 203.0.113.80:443 dùng lại được chính ô 40003 vì bộ 4 khác.
Dữ kiện thật: luật "MASQUERADE --to-ports 40000-40004"; conntrack 5 dòng ESTABLISHED dport=80 ánh xạ dport=40000..40004; curl thứ 6 "Connection timed out after 5002 milliseconds"; kết nối :443 được ánh xạ "dport=40003"; "tổng insert_failed: 5". AWS: 55,000 kết nối mỗi IPv4 tới mỗi đích duy nhất; metric ErrorPortAllocation.
Loại hình gợi ý: cells (03-byte-cells) hai hàng "đích :80" và "đích :443" trên cùng dãy port 40000-40004; ô bị chiếm tô màu; kết nối thứ 6 bị từ chối.
-->
<picture>
  <source media="(prefers-color-scheme: dark)" srcset="figures/het-port-theo-dich-dark.png">
  <img src="figures/het-port-theo-dich-light.png" alt="Dãy port 40000-40004 của NAT: đủ 5 kết nối tới cổng 80 thì kết nối thứ 6 bị vứt, nhưng kết nối tới cổng 443 vẫn dùng lại được port 40003" width="666">
</picture>

## Thực hành

### Phần A: NAT gateway hết port

Biến router thành một "NAT gateway tí hon" chỉ có 5 port cho TCP:

```bash
./netlab sh router
iptables -t nat -F POSTROUTING
iptables -t nat -A POSTROUTING -s 10.10.1.0/24 ! -d 10.10.1.0/24 -p tcp -j MASQUERADE --to-ports 40000-40004
iptables -t nat -A POSTROUTING -s 10.10.1.0/24 ! -d 10.10.1.0/24 -j MASQUERADE
```

(Luật thứ hai cho UDP/ICMP, để DNS và ping vẫn chạy.) Ở client, mở 5 kết nối **chậm**: `--limit-rate 1` tải 1 byte mỗi giây, nên mỗi kết nối sống hơn 2 phút, giống 5 request đang chờ một API chậm:

```bash
./netlab sh client
for i in 1 2 3 4 5; do curl -s -o /dev/null --limit-rate 1 http://203.0.113.80/ & done
```

Trên router, xem sổ:

```bash
conntrack -L -p tcp --dport 80
```

```
tcp  6 431997 ESTABLISHED src=10.10.1.10 dst=203.0.113.80 sport=45974 dport=80 src=203.0.113.80 dst=203.0.113.10 sport=80 dport=40001 [ASSURED] ...
tcp  6 431997 ESTABLISHED src=10.10.1.10 dst=203.0.113.80 sport=45998 dport=80 src=203.0.113.80 dst=203.0.113.10 sport=80 dport=40003 [ASSURED] ...
tcp  6 431997 ESTABLISHED src=10.10.1.10 dst=203.0.113.80 sport=45970 dport=80 src=203.0.113.80 dst=203.0.113.10 sport=80 dport=40000 [ASSURED] ...
tcp  6 431997 ESTABLISHED src=10.10.1.10 dst=203.0.113.80 sport=46012 dport=80 src=203.0.113.80 dst=203.0.113.10 sport=80 dport=40004 [ASSURED] ...
tcp  6 431997 ESTABLISHED src=10.10.1.10 dst=203.0.113.80 sport=45988 dport=80 src=203.0.113.80 dst=203.0.113.10 sport=80 dport=40002 [ASSURED] ...
```

Nhìn nửa sau của mỗi dòng: `dport=40000` ... `40004`. Năm port đã có chủ. Giờ là kết nối thứ 6, trong client:

```bash
time curl -sS -m5 http://203.0.113.80/
```

```
curl: (28) Connection timed out after 5002 milliseconds
real	0m 5.00s
```

Không có thông báo "hết port" nào cả, chỉ có **timeout**. Router không cấp được port nên lặng lẽ vứt gói SYN. Bằng chứng duy nhất nằm ở router:

```bash
conntrack -S | grep -oE 'insert_failed=[0-9]+' | grep -v '=0'
```

```
insert_failed=5
```

Đây chính là thứ mà `ErrorPortAllocation` của AWS đếm. Nếu không biết nhìn vào đó, bạn sẽ đi tìm lỗi ở API đích.

**Dự đoán rồi thử:** cùng lúc đó, gọi tới **cổng khác** của cùng máy:

```bash
curl -sS -m5 --cacert /pki/ca.crt -o /dev/null -w "%{http_code}\n" https://shop.lab/
```

```
200
```

Trên router, `conntrack -L -p tcp --dport 443`:

```
tcp  6 119 TIME_WAIT src=10.10.1.10 dst=203.0.113.80 sport=48750 dport=443 src=203.0.113.80 dst=203.0.113.10 sport=443 dport=40003 [ASSURED] ...
```

Port `40003` **dùng lại được**, vì bộ 4 `(203.0.113.10:40003 → 203.0.113.80:443)` khác hẳn kết nối tới cổng 80. Giới hạn là theo từng đích.

Dọn dẹp: `./netlab reset`.

### Phần B: client tự làm cạn port của mình

Dựng lại client với chỉ **10** port tạm (bình thường là 28.232):

```bash
./netlab do client-ports "40000 40009"
./netlab sh client
```

Gọi API 12 lần, mỗi lần một kết nối mới. Đây là cách mà rất nhiều code "gọi HTTP đơn giản" đang làm:

```bash
for i in $(seq 1 12); do curl -s -o /dev/null -w "%{http_code} " http://203.0.113.80/; done; echo
```

```
200 200 200 200 200 200 200 200 200 000 000 000
```

```bash
ss -tan state time-wait
curl -v -s -o /dev/null http://203.0.113.80/ 2>&1 | grep -i 'not avail'
```

```
Recv-Q Send-Q Local Address:Port  Peer Address:Port
0      0         10.10.1.10:40000 203.0.113.80:80
0      0         10.10.1.10:40001 203.0.113.80:80
0      0         10.10.1.10:40002 203.0.113.80:80
...
* Immediate connect fail for 203.0.113.80: Address not available
```

Không có kết nối nào **đang mở**, nhưng mọi port đều đang `TIME_WAIT`: curl đóng kết nối trước, nên giữ chúng thêm 60 giây.
`Address not available` (EADDRNOTAVAIL) là lỗi kernel trả khi `connect()` không còn port nào. Nếu code gọi `bind()` trước `connect()`, lỗi sẽ là `Address already in use`, như trong log của Bluesky.

(Số lần thành công có thể lệch một chút so với số port trong dải, tuỳ cách kernel chọn port. Điểm chính: với 10 port, hết sau khoảng 10 request.)

### Phần C: chữa bằng cách dùng lại kết nối

Đợi 60 giây cho `TIME_WAIT` hết (vẫn với 10 port), rồi gửi **20** request trong **một** lệnh curl. curl tự giữ kết nối (keep-alive) giữa các request:

```bash
curl -s -o /dev/null -w "%{num_connects}" "http://203.0.113.80/?lan=[1-20]"; echo
ss -tan state time-wait | tail -n +2 | wc -l
```

```
10000000000000000000
1
```

`num_connects` của request đầu là 1, của 19 request sau là 0. Hai mươi request, **một** kết nối, chỉ một port nằm lại trong `TIME_WAIT`.
Đó là toàn bộ ý nghĩa của **connection pool** trong code của bạn (`requests.Session`, `http.Agent({keepAlive: true})`, `HttpClient` dùng chung...).

Dọn dẹp: `./netlab reset`.

## Phá thử

- Ở Phần A, thay vì 5 kết nối chậm, mở 5 kết nối **nhanh** liên tục (`for i in $(seq 1 20); do curl -s -o /dev/null http://203.0.113.80/; done`). Có hỏng không? Xem `conntrack -L` để giải thích. (Gợi ý: phía nào đóng kết nối trước? conntrack giữ dòng `TIME_WAIT` bao lâu?)
- Ở Phần A, thêm một IP thứ hai cho router là cách AWS khuyên ("mỗi IP thêm 55.000 kết nối"). Đọc `man iptables-extensions`, mục SNAT `--to-source`, và nghĩ xem lab cần đổi gì để thử điều này.

## Áp vào hệ thống của bạn

- Service gọi ra ngoài qua NAT gateway: theo dõi `ErrorPortAllocation` (AWS) hoặc SNAT connection count (Azure) **trước khi** có sự cố. Triệu chứng của cạn port là *timeout*, không phải lỗi rõ ràng.
- Mọi HTTP client trong code phải dùng **pool dùng chung** và tái sử dụng, không tạo client mới cho mỗi request. Đặt giới hạn số kết nối tối đa của pool.
- Giới hạn concurrency ở mọi endpoint có fan-out (một request sinh ra nhiều kết nối). Bluesky sập vì đúng một endpoint thiếu giới hạn này.
- Kết nối idle trong pool phải được đóng **trước** khi NAT/LB cắt nó (350 giây với AWS NAT Gateway), hoặc bật TCP keepalive ngắn hơn. Đây là chủ đề của bài 11.

## Tự kiểm tra

<details><summary>1. 10 service sau một NAT gateway (1 IP) cùng gọi <code>api.stripe.com:443</code>. Tổng cộng mở đồng thời tối đa bao nhiêu kết nối? Nếu một nửa gọi tới <code>api.github.com:443</code> thì sao?</summary>

Với AWS: tối đa 55.000 kết nối đồng thời tới mỗi đích duy nhất (IP + port + giao thức) cho mỗi IP của NAT. Mười service chia nhau 55.000 nếu cùng tới một IP đích. Đích khác có hạn mức riêng. (Lưu ý: một domain có thể có nhiều IP, mỗi IP là một đích riêng.)
</details>

<details><summary>2. Vì sao cạn port thường biểu hiện là timeout chứ không phải lỗi rõ ràng?</summary>

NAT không có cách nào báo "hết port" cho client. Nó chỉ vứt gói SYN, client không nhận được gì nên chờ tới timeout. Chỉ ở phía client, khi chính kernel của bạn hết port tạm, bạn mới nhận lỗi rõ ràng (`Address not available`).
</details>

<details><summary>3. Đóng kết nối nhanh hơn có giúp tiết kiệm port không?</summary>

Không hẳn. Bên đóng trước giữ port trong `TIME_WAIT` thêm 60 giây. Mở rồi đóng liên tục mới chính là cách cạn port nhanh nhất. Giải pháp là **dùng lại** kết nối, không phải đóng nhanh.
</details>

<details><summary>4. Bằng lời của bạn: connection pool giải quyết những vấn đề nào ở tầng network?</summary>

Bớt bắt tay TCP/TLS (nhanh hơn), bớt port bị chiếm và bớt `TIME_WAIT` (không cạn port ở client lẫn NAT), bớt dòng conntrack. Cái giá là phải quản lý kết nối idle cho khéo (bài 11).
</details>

## Thuật ngữ

| Thuật ngữ | Nghĩa trong bài này |
|---|---|
| SNAT port | Port nguồn mà NAT dùng thay cho port gốc của client |
| Unique destination | Bộ (IP đích, port đích, giao thức), đơn vị tính giới hạn port của NAT |
| `ErrorPortAllocation` | Metric AWS: số lần NAT gateway không cấp được port |
| Ephemeral port | Port tạm phía client, Linux mặc định 32768-60999 |
| `TIME_WAIT` | Trạng thái giữ port 60 giây sau khi bên mình đóng kết nối trước |
| `EADDRNOTAVAIL` | "Address not available": `connect()` hết port tạm |
| Connection pool | Giữ và dùng lại kết nối cho nhiều request |

## Nguồn

- [aws-nat]: AWS, *NAT gateway basics*. https://docs.aws.amazon.com/vpc/latest/userguide/nat-gateway-basics.html
- [aws-metric]: AWS, *CloudWatch metrics for NAT gateways*. https://docs.aws.amazon.com/vpc/latest/userguide/metrics-dimensions-nat-gateway.html
- [aws-ts]: AWS, *Troubleshoot NAT gateways*. https://docs.aws.amazon.com/vpc/latest/userguide/nat-gateway-troubleshooting.html
- [azure-lb]: Microsoft, *Source NAT for outbound connections*. https://learn.microsoft.com/en-us/azure/load-balancer/load-balancer-outbound-connections
- [azure-app]: Microsoft, *Troubleshoot intermittent outbound connection errors in Azure App Service*. https://learn.microsoft.com/en-us/azure/app-service/troubleshoot-intermittent-outbound-connection-errors
- [bsky]: Jim Calabro, *April 2026 outage post-mortem* (Bluesky). https://pckt.blog/b/jcalabro/april-2026-outage-post-mortem-219ebg2
- [heroku]: Heroku, *Sockets in a bind*. https://www.heroku.com/blog/sockets-in-a-bind/
- [k8s]: kubernetes/kubernetes#71261. https://github.com/kubernetes/kubernetes/issues/71261
- [tcph]: Linux `include/net/tcp.h` (`TCP_TIMEWAIT_LEN`). https://github.com/torvalds/linux/blob/master/include/net/tcp.h
- [ipsysctl]: Linux kernel docs, *IP Sysctl*. https://docs.kernel.org/networking/ip-sysctl.html

[aws-nat]: https://docs.aws.amazon.com/vpc/latest/userguide/nat-gateway-basics.html
[aws-metric]: https://docs.aws.amazon.com/vpc/latest/userguide/metrics-dimensions-nat-gateway.html
[aws-ts]: https://docs.aws.amazon.com/vpc/latest/userguide/nat-gateway-troubleshooting.html
[azure-lb]: https://learn.microsoft.com/en-us/azure/load-balancer/load-balancer-outbound-connections
[azure-app]: https://learn.microsoft.com/en-us/azure/app-service/troubleshoot-intermittent-outbound-connection-errors
[bsky]: https://pckt.blog/b/jcalabro/april-2026-outage-post-mortem-219ebg2
[heroku]: https://www.heroku.com/blog/sockets-in-a-bind/
[k8s]: https://github.com/kubernetes/kubernetes/issues/71261
[tcph]: https://github.com/torvalds/linux/blob/master/include/net/tcp.h
[ipsysctl]: https://docs.kernel.org/networking/ip-sysctl.html

Bài trước: [← 09 · DNS đầy đủ](../09-dns-aws/README.md) · Bài tiếp: [11 · Keep-alive và 502 →](../11-keep-alive/README.md)
