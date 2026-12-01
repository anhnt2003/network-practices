# 09 · DNS đầy đủ: delegation, cache, và ngày một bản ghi rỗng làm sập us-east-1

> **Phần 2 · Đào sâu qua sự cố thật.** Cảnh riêng: `./netlab scene dns`
> Cần biết trước: [02 · DNS](../02-dns/README.md)

Bài 02 có một chỗ giản lược: resolver "hỏi thẳng" máy chủ của shop. Thật ra không resolver nào biết sẵn điều đó.
Bài này dựng một Internet thu nhỏ có đủ **root**, **TLD** `.lab` và máy chủ của `shop.lab`, cộng một resolver đệ quy thật (unbound) chỉ biết đúng **một** điều: IP của root.
Rồi bạn sẽ tái hiện cơ chế của sự cố AWS us-east-1 ngày 20/10/2025: bản ghi DNS của một endpoint bị **rỗng**, và vì sao sửa xong rồi mà client vẫn chưa hồi phục ngay.

**Sau bài này bạn trả lời được:**
- Resolver tìm ra IP của `api.shop.lab` qua những bước nào? Delegation và glue là gì?
- "Negative cache" là gì, và TTL của câu trả lời "không có" lấy từ đâu?
- Vì sao "đã sửa DNS" chưa có nghĩa là "người dùng đã hết lỗi"?

## Câu chuyện thật: AWS us-east-1, 19-20/10/2025

- DynamoDB quản lý DNS của endpoint `dynamodb.us-east-1.amazonaws.com` bằng hai thành phần tự động. **DNS Planner** tính ra "kế hoạch" (danh sách load balancer + trọng số). **DNS Enactor** áp kế hoạch vào Route 53. Có 3 Enactor chạy độc lập ở 3 Availability Zone. ([AWS post-event summary][aws])
- Một Enactor bị chậm bất thường, áp một kế hoạch **cũ** đè lên kế hoạch mới. Bước kiểm tra "kế hoạch có mới hơn không" chỉ chạy một lần lúc bắt đầu nên đã lỗi thời. Ngay sau đó, tiến trình dọn dẹp của Enactor khác xoá đúng kế hoạch cũ ấy. Kết quả: endpoint vùng có **bản ghi DNS rỗng**, và tự động hoá không tự sửa được. ([aws])
- Sự cố bắt đầu 11:48 PM PDT ngày 19/10. AWS khôi phục toàn bộ thông tin DNS lúc 2:25 AM, nhưng khách hàng chỉ kết nối lại được *"as cached DNS records expired"*, rải rác tới 2:40 AM. ([aws])
- Hiệu ứng dây chuyền kéo dài tới 2:20 PM: hệ thống quản lý máy chủ vật lý của EC2 phụ thuộc DynamoDB, khi DynamoDB hồi phục thì nó rơi vào *"congestive collapse"*; health check của NLB chập chờn... Tổng cộng khoảng 14,5 giờ. (Phần dây chuyền này là chủ đề của [bài 12](../12-timeout-retry/README.md).) ([aws])

Một ví dụ khác về cache làm chậm phục hồi: sự cố DNSSEC của Slack ngày 30/9/2021. Câu trả lời phủ định sai đã nằm trong cache của các resolver công cộng, và một bản ghi DS được phép cache **24 giờ**. Slack phải nhờ 8.8.8.8 và 1.1.1.1 xoá cache. ([Slack Engineering][slack])

## Đoán trước

1. Resolver chỉ biết IP của root. Để trả lời `api.shop.lab`, nó phải hỏi **bao nhiêu** máy chủ?
2. Bản ghi `api.shop.lab` bị xoá, rồi được thêm lại 10 giây sau. Client hỏi qua resolver ngay sau khi thêm lại. Có được không?

## Ý chính

### Delegation: mỗi tầng chỉ biết tầng ngay dưới

- **Root** (`.`) không biết `shop.lab`. Nó chỉ biết: "vùng `lab.` do `ns1.nic.lab` giữ, IP là 10.50.0.3".
- **TLD** (`lab.`) không biết `api.shop.lab`. Nó chỉ biết: "vùng `shop.lab.` do `ns1.shop.lab` giữ, IP là 10.50.0.4".
- **Authoritative** (`shop.lab.`) mới có câu trả lời thật.

Mỗi câu "do X giữ" là một **delegation** (bản ghi `NS`). IP đi kèm gọi là **glue**: không có nó thì để hỏi `ns1.shop.lab` bạn lại phải phân giải `ns1.shop.lab`, tức là vòng lặp.
Resolver đi từ root xuống, rồi **cache mọi thứ** theo TTL. Lần sau, nó bỏ qua root và TLD (TTL 86400 giây = 1 ngày), chỉ hỏi tầng cuối khi bản ghi cuối hết hạn.

### Câu trả lời "không có" cũng được cache

Khi tên không tồn tại (`NXDOMAIN`) hoặc tồn tại nhưng không có bản ghi loại được hỏi (`NODATA`), máy chủ trả kèm bản ghi **SOA** của vùng.
Theo RFC 2308, resolver được nhớ câu trả lời phủ định trong **min(TTL của SOA, trường cuối của SOA)**. Trường cuối đó, tên cũ là "minimum", nay chính thức là negative TTL. RFC khuyên 1-3 giờ, và cảnh báo giá trị trên 1 ngày dễ gây rắc rối. ([RFC 2308][rfc2308])

<!-- FIGURE: ba-lop-cache
Người đọc: dev đã học bài 02. Chế độ explainer.
Câu bước 1: Người đọc THẤY trên một trục thời gian: bản ghi api.shop.lab bị xoá ở nguồn nhưng resolver vẫn trả IP cũ tới khi cache dương (TTL 60) hết; sau đó NXDOMAIN được cache 120 giây (negative TTL từ SOA); bản ghi được khôi phục ở nguồn nhưng client vẫn lỗi cho tới khi negative cache hết, trừ khi flush.
Dữ kiện thật: SOA "shop.lab. 120 IN SOA ns1.shop.lab. hostmaster.shop.lab. 2026113001 3600 600 86400 120"; bản ghi "api.shop.lab. 60 IN A 10.50.0.80"; sau khi xoá ở nguồn: resolver vẫn trả "api.shop.lab. 49 IN A 10.50.0.80"; sau đó "status: NXDOMAIN" kèm SOA TTL đếm ngược 109, 108, 78; curl "Could not resolve host: api.shop.lab (Domain name not found)"; khôi phục ở nguồn: "dig @10.50.0.4" trả 10.50.0.80 ngay, resolver vẫn NXDOMAIN; "unbound-control flush api.shop.lab" xoá ngay. AWS: DNS khôi phục 2:25 AM PDT, client hồi phục khi cache hết hạn tới 2:40 AM.
Loại hình gợi ý: timeline (04-timeline) hai làn: "nguồn (auth)" và "resolver trả lời gì", độ dài = thời gian cache.
-->
<picture>
  <source media="(prefers-color-scheme: dark)" srcset="figures/ba-lop-cache-dark.png">
  <img src="figures/ba-lop-cache-light.png" alt="Trục thời gian: nguồn xoá bản ghi nhưng resolver vẫn trả IP cũ tới hết TTL; sau đó NXDOMAIN được cache 120 giây; nguồn khôi phục nhưng client vẫn lỗi tới khi negative cache hết" width="666">
</picture>

## Thực hành

```bash
./netlab scene dns up
./netlab scene dns sh client
```

```
   client 10.50.0.10 ──► resolver 10.50.0.53 (unbound, chỉ biết IP của root)
                            ├─► root  10.50.0.2   vùng "."
                            ├─► tld   10.50.0.3   vùng "lab."
                            └─► auth  10.50.0.4   vùng "shop.lab."      api 10.50.0.80
```

Các file vùng nằm ở `lab/scenes/dns/zones/`: ba file ngắn, có chú thích. Nên mở ra đọc.

### Bước 1: đi theo đường của resolver

`dig +trace` tự làm đúng việc của resolver: hỏi root, đi theo từng delegation xuống dưới.

```bash
dig +trace +nodnssec api.shop.lab
```

```
.			86400	IN	NS	ns1.root-servers.lab.
;; Received 77 bytes from 10.50.0.53#53(10.50.0.53) in 0 ms
lab.			86400	IN	NS	ns1.nic.lab.
;; Received 79 bytes from 10.50.0.2#53(ns1.root-servers.lab) in 0 ms
shop.lab.		86400	IN	NS	ns1.shop.lab.
;; Received 75 bytes from 10.50.0.3#53(ns1.nic.lab) in 0 ms
api.shop.lab.		60	IN	A	10.50.0.80
shop.lab.		60	IN	NS	ns1.shop.lab.
;; Received 91 bytes from 10.50.0.4#53(ns1.shop.lab) in 1 ms
```

Đọc từng khối: *ai trả lời* (`from ...`) và *họ nói gì*. Root chỉ chỉ tiếp sang `lab.`, TLD chỉ tiếp sang `shop.lab.`, chỉ máy cuối có `A`.

### Bước 2: hỏi thẳng root

```bash
dig @10.50.0.2 api.shop.lab
```

```
;; ->>HEADER<<- opcode: QUERY, status: NOERROR, id: 7140
;; flags: qr rd; QUERY: 1, ANSWER: 0, AUTHORITY: 1, ADDITIONAL: 2
;; AUTHORITY SECTION:
lab.			86400	IN	NS	ns1.nic.lab.
;; ADDITIONAL SECTION:
ns1.nic.lab.		86400	IN	A	10.50.0.3
```

`ANSWER: 0` nhưng `NOERROR`: đây là một **referral** ("không phải việc của tôi, hỏi người này"). `ADDITIONAL` chứa **glue**: IP của `ns1.nic.lab`. Không có `aa`, vì root không có thẩm quyền với tên này.

### Bước 3: cache của resolver

```bash
dig api.shop.lab | grep -E 'flags:|^api'
dig api.shop.lab | grep -E 'flags:|^api'
```

```
;; flags: qr rd ra; QUERY: 1, ANSWER: 1, AUTHORITY: 0, ADDITIONAL: 1
api.shop.lab.		60	IN	A	10.50.0.80
;; flags: qr rd ra; QUERY: 1, ANSWER: 1, AUTHORITY: 0, ADDITIONAL: 1
api.shop.lab.		59	IN	A	10.50.0.80
```

TTL đếm ngược. (unbound không đặt cờ `aa` khi trả lời client, kể cả lần đầu. Đây là hành vi của resolver thật, khác dnsmasq ở bài 02.)
Xem SOA của vùng, nhất là con số cuối cùng:

```bash
dig shop.lab SOA +noall +answer
```

```
shop.lab.		120	IN	SOA	ns1.shop.lab. hostmaster.shop.lab. 2026113001 3600 600 86400 120
```

Negative TTL = min(120, 120) = **120 giây**.

### Bước 4: tái hiện "bản ghi rỗng"

Mở thêm một terminal. **Dự đoán trước**: ngay sau khi xoá ở nguồn, client hỏi qua resolver thì thấy gì?

```bash
./netlab scene dns do xoa-ban-ghi
```

Trong client, hỏi nguồn rồi hỏi resolver:

```bash
dig @10.50.0.4 api.shop.lab | grep -E 'status|flags:'
dig +noall +answer api.shop.lab
```

```
;; ->>HEADER<<- opcode: QUERY, status: NXDOMAIN, id: 482
;; flags: qr aa rd; QUERY: 1, ANSWER: 0, AUTHORITY: 1, ADDITIONAL: 1
api.shop.lab.		49	IN	A	10.50.0.80
```

Nguồn đã nói "không có" (`NXDOMAIN`, có `aa`), nhưng resolver vẫn trả IP cũ: **cache dương che giấu sự cố** thêm 49 giây.
Ngoài đời, đây là lý do một sự cố DNS "lan" dần ra: mỗi resolver phát hiện ở một thời điểm khác nhau.

Đợi hết TTL (hoặc ép bằng `./netlab scene dns sh resolver` rồi `unbound-control flush api.shop.lab`), rồi hỏi lại trong client:

```bash
dig api.shop.lab | grep -E 'status|SOA'
curl -sS -m3 http://api.shop.lab
```

```
;; ->>HEADER<<- opcode: QUERY, status: NXDOMAIN, id: 17397
shop.lab.		109	IN	SOA	ns1.shop.lab. hostmaster.shop.lab. 2026113001 3600 600 86400 120
curl: (6) Could not resolve host: api.shop.lab (Domain name not found)
```

Mọi service gọi `api.shop.lab` giờ đều hỏng, dù máy `api` vẫn chạy bình thường ở 10.50.0.80.
Để ý dòng SOA: TTL `109` đang đếm ngược từ 120. Đó là thời gian resolver còn **nhớ câu "không có"**.

### Bước 5: sửa xong mà vẫn hỏng

```bash
./netlab scene dns do khoi-phuc
```

Trong client:

```bash
dig +short @10.50.0.4 api.shop.lab     # hỏi nguồn
dig api.shop.lab | grep -E 'status|SOA'   # hỏi resolver
```

```
10.50.0.80
;; ->>HEADER<<- opcode: QUERY, status: NXDOMAIN, id: 53819
shop.lab.		108	IN	SOA	ns1.shop.lab. hostmaster.shop.lab. 2026113001 3600 600 86400 120
```

Nguồn đã đúng, resolver vẫn sai. 30 giây sau, vẫn sai (`78`). Đây chính là quãng *"as cached DNS records expired"* trong báo cáo của AWS.
Có hai cách thoát: chờ, hoặc nhờ **người vận hành resolver** xoá cache:

```bash
./netlab scene dns sh resolver
unbound-control flush api.shop.lab
```

Ngoài đời bạn không vận hành 8.8.8.8, nên chỉ có thể chờ, như Slack năm 2021.

## Phá thử

- **Hạ TTL trước khi thay đổi lớn:** sửa `lab/scenes/dns/zones/shop.lab.zone`, đặt `$TTL 10` và số cuối của SOA thành `10`, `./netlab scene dns reset`, rồi lặp lại bước 4-5. Thời gian hỏng sau khi sửa còn bao lâu? Cái giá phải trả là gì? (Gợi ý: số truy vấn tới máy chủ có thẩm quyền.)
- **Mất máy chủ có thẩm quyền:** `./netlab scene dns sh auth` rồi `pkill nsd` (container sẽ tự khởi động lại sau vài giây, nên làm nhanh). Resolver trả gì: `NXDOMAIN` hay `SERVFAIL`? Hai cái khác nhau thế nào khi debug?
- **Đếm bước:** sau bước 1, chạy `./netlab scene dns logs resolver` trong lúc hỏi một tên mới, vd `dig www.shop.lab`. Resolver có hỏi lại root không? Vì sao?

## Áp vào hệ thống của bạn

- Ghi lại TTL và negative TTL (số cuối của SOA) của các domain quan trọng. Giá trị 86400 nghĩa là một lỗi cấu hình có thể "dính" trong cache người dùng tới 1 ngày.
- Trước khi đổi IP, đổi nhà cung cấp DNS, hay bật DNSSEC: **hạ TTL vài ngày trước**, đổi, kiểm tra, rồi mới nâng lại.
- Tự động hoá ghi DNS nên chặn trạng thái "rỗng": một kế hoạch xoá **mọi** IP của một endpoint gần như chắc chắn là bug. Sau sự cố, AWS tắt hệ thống tự động này trên toàn thế giới cho tới khi sửa xong race condition và thêm cơ chế bảo vệ.
- Trong code: cache DNS ở tầng ứng dụng (JVM, connection pool) có TTL riêng, đôi khi là **vĩnh viễn**. Biết nó là bao nhiêu.

## Tự kiểm tra

<details><summary>1. Root server có biết IP của <code>api.shop.lab</code> không? Vậy vì sao nói "mọi truy vấn DNS bắt đầu từ root"?</summary>

Không. Root chỉ biết ai giữ từng TLD. "Bắt đầu từ root" đúng với lần đầu tiên; sau đó resolver cache delegation của root và TLD (thường 1-2 ngày), nên hầu như không hỏi lại root.
</details>

<details><summary>2. Glue record giải quyết vấn đề gì?</summary>

Vòng lặp: để hỏi `ns1.shop.lab` (máy giữ `shop.lab`), bạn cần IP của nó, mà IP đó lại nằm trong chính vùng `shop.lab`. Vùng cha gửi kèm IP (glue) để cắt vòng lặp.
</details>

<details><summary>3. Bạn sửa bản ghi lúc 10:00. Bản ghi cũ có TTL 300, SOA của vùng có TTL 3600 và số cuối 900. Có người hỏi lúc 9:59 và nhận NXDOMAIN. Họ thấy bản ghi đúng muộn nhất lúc nào?</summary>

Negative TTL = min(3600, 900) = 900 giây. NXDOMAIN nhận lúc 9:59 được nhớ tới 10:14. (TTL 300 là của câu trả lời dương, không áp dụng ở đây.)
</details>

<details><summary>4. Bằng lời của bạn: vì sao "đã sửa DNS" ≠ "người dùng hết lỗi"?</summary>

Vì giữa nguồn và người dùng có các tầng cache (resolver, hệ điều hành, ứng dụng), mỗi tầng nhớ câu trả lời cũ, kể cả câu "không có", theo TTL. Sửa nguồn chỉ có tác dụng khi các cache đó hết hạn hoặc bị xoá.
</details>

## Thuật ngữ

| Thuật ngữ | Nghĩa trong bài này |
|---|---|
| Root, TLD, authoritative | Ba tầng máy chủ DNS: `.`, `lab.`, `shop.lab.` |
| Delegation (`NS`) | "Vùng con này do máy chủ kia giữ" |
| Referral | Câu trả lời "hỏi người khác", không có ANSWER |
| Glue | IP của máy chủ được uỷ quyền, gửi kèm delegation |
| Recursive resolver | Máy đi hỏi lần lượt các tầng thay client, có cache |
| `NXDOMAIN` / `NODATA` | Tên không tồn tại / tên có nhưng không có loại bản ghi được hỏi |
| Negative TTL | Thời gian được nhớ câu trả lời phủ định, = min(TTL SOA, số cuối SOA) |

## Nguồn

- [aws]: AWS, *Summary of the Amazon DynamoDB Service Disruption in the Northern Virginia (US-EAST-1) Region*. https://aws.amazon.com/message/101925/
- [rfc2308]: RFC 2308, *Negative Caching of DNS Queries (DNS NCACHE)*. https://www.rfc-editor.org/rfc/rfc2308
- [slack]: Slack Engineering, *What happened during Slack's DNSSEC rollout*. https://slack.engineering/what-happened-during-slacks-dnssec-rollout/

[aws]: https://aws.amazon.com/message/101925/
[rfc2308]: https://www.rfc-editor.org/rfc/rfc2308
[slack]: https://slack.engineering/what-happened-during-slacks-dnssec-rollout/

Bài trước: [← 08 · BGP và anycast](../08-bgp-facebook/README.md) · Bài tiếp: [10 · NAT và port →](../10-nat-port/README.md)
