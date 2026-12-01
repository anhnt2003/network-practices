# 08 · BGP và anycast: ngày Facebook tự xoá mình khỏi Internet

> **Phần 2 · Đào sâu qua sự cố thật.** Cảnh riêng: `./netlab scene bgp`
> Cần biết trước: [01 · IP, gateway, routing](../01-ip-subnet-gateway/README.md), [02 · DNS](../02-dns/README.md)

Ở Phần 1, router của bạn có một dòng `default via ...` và mọi thứ "cứ thế mà tới". Nhưng router của nhà mạng không có "default" nào cả.
Nó phải **biết** đường tới từng dải IP trên Internet, và nó học điều đó qua một giao thức tên là **BGP**.
Bài này dựng một Internet thu nhỏ có hai "hệ thống tự trị" (AS) nói BGP với nhau, rồi tái hiện đúng cơ chế đã làm Facebook, Instagram, WhatsApp biến mất gần 6 tiếng ngày 4/10/2021.

**Sau bài này bạn trả lời được:**
- Router trên Internet biết đường tới IP của bạn bằng cách nào? "Quảng bá" và "rút" một dải IP nghĩa là gì?
- Anycast là gì, và vì sao DNS lớn nào cũng dùng nó?
- Vì sao một máy chủ DNS **đang chạy bình thường** vẫn có thể biến mất khỏi Internet?

## Câu chuyện thật: Facebook, 4/10/2021

- Trong một đợt bảo trì thường lệ, một lệnh được chạy để *đánh giá dung lượng backbone*. Lệnh đó vô tình **cắt toàn bộ backbone**, tức hệ thống cáp nối các datacenter của Facebook với nhau. Công cụ audit lẽ ra phải chặn lệnh, nhưng có bug nên không chặn. ([Facebook Engineering, 5/10/2021][fb2])
- Các máy chủ DNS của Facebook đặt ở những điểm biên nhỏ có sẵn một **quy tắc an toàn**: không nói chuyện được với datacenter thì tự coi mình "không khoẻ" và **rút quảng bá BGP**, để traffic đi chỗ khác. Khi backbone mất, *tất cả* đều cùng lúc thấy mình không khoẻ và cùng rút. Facebook viết: *"our DNS servers became unreachable even though they were still operational."* ([fb2])
- Từ phía Cloudflare: lúc 15:58 UTC Facebook *"had stopped announcing the routes to their DNS prefixes"*. Các resolver lớn như 1.1.1.1 và 8.8.8.8 bắt đầu trả và cache `SERVFAIL`. Ứng dụng không chịu nhận lỗi và retry liên tục, nên resolver phải gánh **gấp 30 lần** lượng truy vấn bình thường. Facebook nối lại Internet lúc 21:28 UTC. Tính từ đợt thay đổi routing đầu tiên (khoảng 15:40 UTC) là gần 6 tiếng (5 giờ 48 phút). Facebook không công bố con số này; nó được tính từ timeline của Cloudflare. ([Cloudflare][cf])
- Mất DNS cũng làm hỏng phần lớn công cụ nội bộ dùng để điều tra. Truy cập từ xa cũng mất, nên kỹ sư phải tới tận datacenter. ([fb2])

Điều đáng sợ nằm ở chỗ: một quy tắc **đúng** ở cấp một máy ("mình hỏng thì rút lui") lại trở thành thảm hoạ khi **mọi máy cùng hỏng một lúc vì cùng một nguyên nhân**.

## Đoán trước

1. Shop có hai điểm biên (edge1, edge2), cả hai cùng chạy DNS ở **cùng một IP** `198.51.100.53`. Rút dây một edge thì người dùng có thấy gì không?
2. Rút dây cả hai. Datacenter vẫn chạy. Người dùng `curl http://shop.lab` thì thấy gì, **ngay lập tức** và **30 giây sau**?

## Ý chính

### BGP: các mạng tự giới thiệu mình với nhau

Internet là hàng chục nghìn **AS** (Autonomous System): mạng của một nhà mạng, một công ty lớn, một cloud. Mỗi AS có một số hiệu (Facebook là AS32934).
Các AS nối với nhau và nói **BGP** (Border Gateway Protocol): *"tôi là AS 64510, đi qua tôi sẽ tới được 198.51.100.0/24"*. Câu đó gọi là **quảng bá** (announce) một prefix.
Router nghe được quảng bá thì ghi vào bảng định tuyến. Khi bên kia **rút** (withdraw) quảng bá, dòng đó biến mất, và với router này, dải IP đó **không còn tồn tại**.

### Anycast: cùng một IP ở nhiều nơi

Nếu hai nơi cùng quảng bá **một** prefix, router chọn đường "tốt nhất" (hoặc chia đều nếu ngang nhau). Đó là **anycast**: một IP, nhiều máy thật ở nhiều nơi.
Ưu điểm: gần người dùng hơn, và một nơi hỏng thì nơi khác gánh. 1.1.1.1, 8.8.8.8, các root DNS server đều dùng anycast.

<!-- FIGURE: anycast-va-rut-quang-ba
Người đọc: dev đã học Phần 1 (biết IP, route, DNS resolver), chưa biết BGP. Chế độ explainer.
Câu bước 1: Người đọc THẤY cùng một prefix 198.51.100.0/24 được hai edge quảng bá cho isp; rút một edge thì isp vẫn còn đường qua edge kia (anycast cứu), rút cả hai thì bảng định tuyến của isp không còn dòng nào cho shop, dù dc vẫn chạy.
Dữ kiện thật: isp AS 64500 (10.255.1.1 / 10.255.2.1), edge1 10.255.1.2 và edge2 10.255.2.2 cùng AS 64510, cả hai có 198.51.100.53 (anycast DNS), quảng bá 198.51.100.0/24 và 192.0.2.0/24; dc web 192.0.2.80 nối với edge qua bb1 10.40.1.0/24, bb2 10.40.2.0/24. Health check: ping dc 3 lần hỏng -> rút. Trạng thái: bình thường "*> ... 10.255.1.2" và "*= ... 10.255.2.2"; mất bb1: PfxRcd edge1 = 0, còn via 10.255.2.2; mất cả hai: bảng chỉ còn 10.30.1.0/24.
Loại hình gợi ý: before/after hoặc progressive 3 trạng thái (bình thường / mất 1 / mất cả 2) trên cùng một topology nhỏ; bảng BGP của isp bên dưới mỗi trạng thái.
-->
<picture>
  <source media="(prefers-color-scheme: dark)" srcset="figures/anycast-va-rut-quang-ba-dark.png">
  <img src="figures/anycast-va-rut-quang-ba-light.png" alt="Ba trạng thái: hai edge cùng quảng bá; một edge rút, isp đi qua edge còn lại; cả hai rút, isp không còn đường tới shop dù datacenter vẫn chạy" width="666">
</picture>

### Rút quảng bá theo health check

Một edge nhận traffic DNS nhưng không với tới datacenter thì trả lời sai hoặc chậm. Vì vậy thiết kế hợp lý là: *không khoẻ thì rút quảng bá*, để anycast đưa người dùng sang edge khác.
Trong lab, mỗi edge ping datacenter mỗi giây. Hỏng 3 lần liền thì rút, khoẻ lại thì quảng bá lại (xem `lab/scenes/bgp/nodes/edge.sh`).
Thiết kế này tốt khi **một** edge hỏng. Nó thành thảm hoạ khi **mọi** edge cùng mất datacenter vì cùng một nguyên nhân.

## Thực hành

```bash
./netlab scene bgp up
```

Cảnh này độc lập với lab chính (khác dải IP), chạy song song được. Đợi khoảng 10 giây cho BGP bắt tay.

```
   client ── lan 10.30.1.0/24 ── isp (AS 64500, resolver)
                                  │ 10.255.1.0/29        │ 10.255.2.0/29
                                edge1 (AS 64510)       edge2 (AS 64510)    ← cả hai có 198.51.100.53
                                  │ bb1 10.40.1.0/24      │ bb2 10.40.2.0/24
                                  └──────────── dc (web 192.0.2.80) ──────┘
```

### Bước 1: phiên BGP và những gì isp học được

```bash
./netlab scene bgp sh isp
vtysh -c 'show ip bgp summary'
```

```
Neighbor        V         AS   MsgRcvd   MsgSent   TblVer  InQ OutQ  Up/Down State/PfxRcd   PfxSnt Desc
10.255.1.2      4      64510         8         8        3    0    0 00:00:11            2        3 edge1
10.255.2.2      4      64510         8         9        3    0    0 00:00:11            2        3 edge2
```

Hai phiên BGP với hai edge, mỗi bên gửi sang **2 prefix** (`PfxRcd`). Xem đó là những prefix nào:

```bash
vtysh -c 'show ip bgp'
```

```
     Network          Next Hop            Metric LocPrf Weight Path
 *>  10.30.1.0/24     0.0.0.0                  0         32768 i
 *>  192.0.2.0/24     10.255.1.2               0             0 64510 i
 *=                   10.255.2.2               0             0 64510 i
 *>  198.51.100.0/24  10.255.1.2               0             0 64510 i
 *=                   10.255.2.2               0             0 64510 i
```

- `*` hợp lệ, `>` đường tốt nhất, `=` đường ngang hàng được dùng song song (multipath).
- `Path 64510`: đi qua AS 64510 để tới prefix này. Trên Internet thật, cột này dài hơn nhiều (`3356 1299 32934`...), mỗi số là một AS phải đi qua.
- `10.30.1.0/24` là mạng của khách hàng, chính isp quảng bá cho shop, để shop biết đường trả lời.

Bảng định tuyến của kernel nhận các dòng này từ BGP:

```bash
ip route
```

```
192.0.2.0/24 nhid 10 proto bgp metric 20
	nexthop via 10.255.1.2 dev eth1 weight 1
	nexthop via 10.255.2.2 dev eth2 weight 1
198.51.100.0/24 nhid 10 proto bgp metric 20
	nexthop via 10.255.1.2 dev eth1 weight 1
	nexthop via 10.255.2.2 dev eth2 weight 1
```

`proto bgp`: dòng này **học được**, không ai gõ tay. Hai `nexthop`: anycast, chia tải cho cả hai edge.
(Tên `eth0`/`eth1`/`eth2` có thể khác trên máy bạn và đổi sau mỗi lần dựng lại cảnh. Hãy nhìn IP, đừng nhìn tên card.)

### Bước 2: một IP, hai máy

```bash
./netlab scene bgp sh edge1
ip -br addr
```

```
eth0@if548       UP             10.40.1.2/24
eth1@if550       UP             10.255.1.2/29
anycast0         UNKNOWN        198.51.100.53/32
```

Làm tương tự với edge2: cũng có `198.51.100.53`. Từ client:

```bash
./netlab scene bgp sh client
dig shop.lab | grep -E 'status|^shop|SERVER'
curl http://shop.lab
```

```
;; ->>HEADER<<- opcode: QUERY, status: NOERROR, id: 13653
shop.lab.		30	IN	A	192.0.2.80
;; SERVER: 10.30.1.1#53(10.30.1.1) (UDP)
shop.lab: datacenter vẫn chạy bình thường (192.0.2.80)
```

Resolver trên isp đã hỏi `198.51.100.53`, và một trong hai edge trả lời. TTL của bản ghi là **30 giây**, hãy nhớ con số này.

### Bước 3: một edge mất datacenter

**Dự đoán trước**, rồi chạy (từ máy của bạn):

```bash
./netlab scene bgp do cat-bb1
./netlab scene bgp logs edge1
```

```
edge1: mất dc 3 lần liền -> RÚT quảng bá 198.51.100.0/24, 192.0.2.0/24
```

Trên isp:

```bash
vtysh -c 'show ip bgp summary'
ip route | grep -A2 198.51
```

```
10.255.1.2      4      64510        11        10        5    0    0 00:00:18            0        3 edge1
10.255.2.2      4      64510        10        11        5    0    0 00:00:18            2        3 edge2

198.51.100.0/24 nhid 12 via 10.255.2.2 dev eth1 proto bgp metric 20
```

Phiên BGP với edge1 **vẫn sống** (`Up/Down` vẫn đếm), nhưng edge1 không còn quảng bá gì (`PfxRcd` = 0). Mọi traffic đi qua edge2:

```bash
traceroute -n 192.0.2.80     # trong client
```

```
 1  10.30.1.1  0.004 ms
 2  10.255.2.2  0.001 ms
 3  192.0.2.80  0.001 ms
```

Người dùng không thấy gì. Anycast làm đúng việc của nó.

### Bước 4: mọi edge cùng mất datacenter

```bash
./netlab scene bgp do cat-het
```

Trên isp:

```bash
vtysh -c 'show ip bgp'
ip route
```

```
     Network          Next Hop            Metric LocPrf Weight Path
 *>  10.30.1.0/24     0.0.0.0                  0         32768 i

10.30.1.0/24 dev eth2 proto kernel scope link src 10.30.1.1
10.255.1.0/29 dev eth0 proto kernel scope link src 10.255.1.1
10.255.2.0/29 dev eth1 proto kernel scope link src 10.255.2.1
```

Với isp, và với cả Internet, `198.51.100.0/24` và `192.0.2.0/24` **không còn tồn tại**. Trong client, chạy **ngay**:

```bash
dig shop.lab | grep -E 'status|^shop'
curl -sS -m5 http://shop.lab
```

```
;; ->>HEADER<<- opcode: QUERY, status: NOERROR, id: 22846
shop.lab.		9	IN	A	192.0.2.80
curl: (7) Failed to connect to shop.lab:80 after 0 ms: Could not connect to server
```

DNS vẫn "trả lời", từ **cache** của resolver (TTL còn 9 giây). Nhưng không còn đường tới IP đó. Đợi 30 giây rồi chạy lại:

```
;; ->>HEADER<<- opcode: QUERY, status: SERVFAIL, id: 38805
curl: (6) Could not resolve host: shop.lab (DNS server returned general failure)
```

Giờ thì chính DNS cũng chết: resolver không còn đường tới máy chủ có thẩm quyền.
Cuối cùng, kiểm tra datacenter:

```bash
./netlab scene bgp sh dc
curl http://192.0.2.80
```

```
shop.lab: datacenter vẫn chạy bình thường (192.0.2.80)
```

<details><summary>Ba điều bạn vừa thấy, đúng như Facebook 2021</summary>

1. **Mọi máy chủ vẫn chạy.** DNS server vẫn chạy, web vẫn chạy. Chỉ có quảng bá BGP biến mất.
2. **Sự cố lộ ra theo từng lớp.** Kết nối hỏng ngay; DNS hỏng khi cache hết hạn. Ngoài đời, người dùng ở các resolver khác nhau thấy sự cố vào những thời điểm khác nhau.
3. **Quy tắc an toàn cục bộ thành thảm hoạ toàn cục.** Mỗi edge làm đúng việc của nó. Thiết kế không tính tới chuyện *mọi* edge cùng "không khoẻ" vì một lý do chung.
</details>

Khôi phục:

```bash
./netlab scene bgp do noi-lai
```

Sau vài giây, edge quảng bá lại và mọi thứ chạy như cũ. Facebook mất gần 6 tiếng cho bước này, vì công cụ để "nối lại" cũng nằm sau chính DNS và mạng vừa mất.

## Phá thử

- **Dự đoán rồi thử:** chỉ cắt bb2 (tự làm trong dc: `ip link set $(iface-of 10.40.2.1) down`). Người dùng có thấy gì không?
- **Thiết kế lại:** sửa `lab/scenes/bgp/nodes/edge.sh` sao cho edge **không** rút quảng bá nếu nó là edge cuối cùng còn khoẻ. Gợi ý: edge cần biết tình trạng của edge kia. Đây chính là bài toán khó: thông tin "toàn cục" phải đi qua chính cái mạng đang hỏng.
- **Giảm thiệt hại ở resolver:** trong `lab/scenes/bgp/nodes/isp.sh`, đổi `serve-expired: no` thành `serve-expired: yes`, chạy `./netlab scene bgp reset`, rồi lặp lại bước 4. Lần này, sau khi hết TTL, DNS trả lời gì? Đây là kỹ thuật "serve stale" (RFC 8767). Ở đây nó không cứu được kết nối, vì đường tới IP cũng mất. Nhưng nếu chỉ máy chủ DNS mất mà web vẫn còn đường thì sao?

## Áp vào hệ thống của bạn

- Có cơ chế "tự rút" nào (health check, circuit breaker, auto-scaling) có thể **cùng lúc** kích hoạt trên mọi node vì một nguyên nhân chung không? Nếu có, cần một ngưỡng kiểu "không bao giờ rút quá X%".
- Công cụ để sửa sự cố có phụ thuộc vào chính hệ thống có thể hỏng không (DNS nội bộ, SSO, VPN)? Có đường vào "out-of-band" không, và đã thử nó gần đây chưa?
- Client của bạn xử lý `SERVFAIL` thế nào? Retry dồn dập là một phần lý do resolver toàn cầu gánh gấp 30 lần tải.

## Tự kiểm tra

<details><summary>1. "Rút quảng bá" khác "phiên BGP bị đứt" thế nào? Trong lab bạn thấy cái nào?</summary>

Rút quảng bá: phiên vẫn sống, chỉ là không còn prefix nào được gửi (`PfxRcd` = 0). Phiên đứt: mất luôn kết nối BGP, mọi prefix học từ bên đó bị xoá. Lab tái hiện kiểu thứ nhất, giống Facebook.
</details>

<details><summary>2. Vì sao sau khi rút quảng bá, <code>dig</code> vẫn trả lời đúng trong vài giây?</summary>

Resolver còn câu trả lời trong cache (TTL 30 giây). Nó không cần hỏi lại máy chủ có thẩm quyền cho tới khi hết TTL. Sau đó resolver hỏi lại, không có đường, nên trả `SERVFAIL`.
</details>

<details><summary>3. Anycast giúp gì, và không giúp được gì?</summary>

Giúp: một điểm hỏng thì điểm khác gánh, người dùng đi tới điểm gần. Không giúp: khi mọi điểm cùng hỏng vì một nguyên nhân chung (cùng phụ thuộc backbone, cùng cấu hình sai, cùng bug).
</details>

<details><summary>4. Bằng lời của bạn: vì sao máy chủ DNS "đang chạy" mà vẫn biến mất khỏi Internet?</summary>

Vì để tới được một IP, các router trên đường phải có route tới prefix chứa IP đó. Route đó đến từ quảng bá BGP. Máy chủ còn chạy nhưng không ai quảng bá prefix của nó thì không gói tin nào tới được nó.
</details>

## Thuật ngữ

| Thuật ngữ | Nghĩa trong bài này |
|---|---|
| AS (Autonomous System) | Một mạng có chính sách định tuyến riêng, có số hiệu, vd AS 64500 (isp), AS 64510 (shop) |
| BGP | Giao thức các AS dùng để báo cho nhau "đi qua tôi thì tới prefix nào" |
| Announce / withdraw | Quảng bá / rút một prefix |
| Prefix | Một dải IP, vd `198.51.100.0/24` |
| Anycast | Nhiều máy ở nhiều nơi cùng dùng một IP, router chọn nơi gần/tốt nhất |
| Out-of-band | Đường vào quản trị không đi qua mạng chính (console, mạng riêng) |
| Serve stale | Resolver trả bản ghi đã hết hạn khi không hỏi được nguồn gốc (RFC 8767) |

## Nguồn

- [fb1]: Facebook Engineering, *Update about the October 4th outage*, 4/10/2021. https://engineering.fb.com/2021/10/04/networking-traffic/outage/
- [fb2]: Facebook Engineering, *More details about the October 4 outage*, 5/10/2021. https://engineering.fb.com/2021/10/05/networking-traffic/outage-details/
- [cf]: Cloudflare, *Understanding how Facebook disappeared from the Internet*, 4/10/2021. https://blog.cloudflare.com/october-2021-facebook-outage/

[fb2]: https://engineering.fb.com/2021/10/05/networking-traffic/outage-details/
[cf]: https://blog.cloudflare.com/october-2021-facebook-outage/

Bài trước: [← 07 · Phá và sửa](../07-pha-va-sua/README.md) · Bài tiếp: [09 · DNS đầy đủ →](../09-dns-aws/README.md)
