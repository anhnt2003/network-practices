# 07 · Phá và sửa: "Hỏng ở chặng nào?"

> Cả [bản đồ](../00-ban-do/README.md). Đây là bài kiểm tra thật sự: không có hướng dẫn từng bước, chỉ có triệu chứng.

Ngoài đời, không ai báo bạn "router mất luật NAT". Người ta báo: *"web không vào được"*.
Bài này có 6 sự cố bí ẩn. Mỗi sự cố, bạn chỉ được biết đúng điều người dùng thấy, việc còn lại là của bạn.

## Phương pháp: đi theo bản đồ

Đừng đoán mò. Đi lần lượt từng chặng, mỗi chặng một câu hỏi có/không, dừng ở chặng **đầu tiên** trả lời "không":

| Chặng | Câu hỏi | Lệnh trả lời |
|---|---|---|
| ① | Máy có đường ra ngoài không? | `ip route`, `ping 10.10.1.1` |
| ② | Tên ra đúng IP chưa? | `dig shop.lab`, so với `dig @203.0.113.54 shop.lab` |
| ③ | Cổng có mở không? Refused hay timeout? | `nc -zv -w3 203.0.113.80 443`, `time curl ...` |
| ④ | Gói đi ra có được đổi địa chỉ không? Có quay về không? | `tcpdump` trên client, router, lb |
| ⑤ | TLS có qua không? HTTP trả mã gì? | `curl -v` |
| ⑥ | lb có gọi được phía sau không? | `./netlab logs lb`, `curl` từ lb tới web |

Còn thông báo lỗi của curl là manh mối đầu tiên, và rất đáng tin nếu bạn biết đọc:

<!-- FIGURE: doc-thong-bao-loi
Người đọc: dev đã học bài 01-06. Chế độ compact.
Câu bước 1: Người đọc THẤY mỗi thông báo lỗi của curl chỉ thẳng vào một chặng trên bản đồ, và lỗi ngay lập tức (có ai đó trả lời "không") khác lỗi phải chờ (không ai trả lời).
Dữ kiện thật (thông báo curl thật trong lab):
 "Could not resolve host: shop.lab (Could not contact DNS servers)" -> ① route hoặc ② DNS (ngay lập tức nếu không có route)
 "Resolving timed out after 6003 milliseconds" -> DNS không có hồi âm (vd mất NAT)
 "Failed to connect ... after 0 ms: Could not connect to server" -> ③ RST/refused hoặc không có route
 "Connection timed out after 3003 milliseconds" -> ③/④ gói bị vứt, không ai trả lời
 "SSL certificate ... unable to get local issuer certificate" / "no alternative certificate subject name matches" -> ⑤ TLS
 "502 Bad Gateway" / "504 Gateway Time-out" (lb trả về trang HTML) -> ⑥ phía sau lb
Loại hình gợi ý: decision tree (10-decision-tree) hoặc bảng 2 cột: thông báo -> chặng, chia nhóm "lỗi ngay" vs "lỗi sau khi chờ".
-->
<picture>
  <source media="(prefers-color-scheme: dark)" srcset="figures/doc-thong-bao-loi-dark.png">
  <img src="figures/doc-thong-bao-loi-light.png" alt="Bảng tra: mỗi thông báo lỗi của curl chỉ vào một chặng trên bản đồ, chia hai cột lỗi ngay lập tức và lỗi sau khi chờ" width="666">
</picture>

Hai quy tắc vàng:
- **Lỗi ngay lập tức** = có ai đó (kernel của bạn, máy đích, firewall REJECT) đã trả lời "không". Tìm xem ai.
- **Lỗi sau khi chờ** = không ai trả lời. Gói bị vứt ở đâu đó: bắt `tcpdump` ở từng chặng, chỗ gói biến mất là chỗ hỏng.

## Cách chơi

```bash
./netlab break 1          # gây sự cố số 1, in ra triệu chứng
./netlab sh client        # bắt đầu điều tra từ máy người dùng
./netlab sh router        # ... và bất kỳ máy nào khác
./netlab reset            # xong (hoặc bỏ cuộc), đưa lab về trạng thái sạch
```

Luật chơi:
- **Không mở** `lab/scenarios/`: đó là đáp án.
- Viết ra **giả thuyết** trước mỗi lệnh: "tôi nghĩ hỏng ở X, lệnh này sẽ cho thấy Y". Sai giả thuyết cũng là tiến bộ.
- Gợi ý có hai tầng. Mở tầng 1 trước, kẹt hẳn mới mở tầng 2.
- `./netlab check` là "bật đèn": nó chỉ thẳng chặng hỏng. Chỉ dùng **sau khi** đã có câu trả lời, để kiểm tra.

Khi tìm ra nguyên nhân, viết một câu theo mẫu: *"Hỏng ở chặng __, vì __, bằng chứng là __."* rồi mới mở đáp án.

---

### Sự cố 1

> *"curl https://shop.lab báo 'Could not resolve host'. Ping router 10.10.1.1 vẫn được."*

<details><summary>Gợi ý 1</summary>
Thông báo nói về DNS. Nhưng gói DNS có rời khỏi máy được không? Thử ping thẳng resolver <code>203.0.113.53</code>, rồi đọc kỹ thông báo lỗi.
</details>
<details><summary>Gợi ý 2</summary>
Bài 01, phần "Phá thử". Lỗi trả về <b>ngay lập tức</b>.
</details>
<details><summary>Đáp án</summary>

Chặng ①: client mất dòng `default via 10.10.1.1`. `ip route` chỉ còn dòng `10.10.1.0/24`, ping `203.0.113.53` báo `Network unreachable`.
Bẫy: curl báo lỗi DNS vì **bước đầu tiên** của nó là hỏi DNS, và bước đó đã hỏng do không có đường tới resolver. Thông báo lỗi chỉ ra bước nào thất bại, không chỉ ra nguyên nhân gốc.
Sửa: `ip route add default via 10.10.1.1`.
</details>

### Sự cố 2

> *"curl https://shop.lab đứng vài giây rồi báo 'Failed to connect'. Hôm qua vẫn chạy."*

<details><summary>Gợi ý 1</summary>
Request đang đi tới IP nào? Đó có đúng là IP của shop không?
</details>
<details><summary>Gợi ý 2</summary>
So câu trả lời của resolver với câu trả lời của máy chủ có thẩm quyền. Rồi ping thử IP đó.
</details>
<details><summary>Đáp án</summary>

Chặng ②: bản ghi DNS bị khai sai, `dig shop.lab` trả `203.0.113.81` (không có máy nào ở đó). `dig @203.0.113.54 shop.lab` cũng ra `.81`, vậy lỗi nằm ở **nguồn**, không phải cache.
Vì sao "đứng vài giây": router không tìm được MAC cho `203.0.113.81` (ARP không ai trả lời), sau khoảng 3 giây báo về "host unreachable".
Bài học: khi một hệ thống "hôm qua còn chạy", việc đầu tiên là kiểm tra những thứ **có thể đã bị đổi**, và DNS là một trong những thứ hay bị đổi nhất.
</details>

### Sự cố 3

> *"https://shop.lab treo rồi timeout, nhưng http://shop.lab vẫn vào được."*

<details><summary>Gợi ý 1</summary>
HTTP chạy nghĩa là chặng ①②④ và lb đều ổn. Khác biệt duy nhất là cổng. Timeout nghĩa là gì (bài 03)?
</details>
<details><summary>Gợi ý 2</summary>
Bắt <code>tcpdump -i any -nn 'tcp port 443'</code> trên router, rồi trên lb. Gói SYN biến mất ở đâu?
</details>
<details><summary>Đáp án</summary>

Chặng ③: router có luật firewall vứt (DROP) mọi gói tới cổng 443. Router thấy `SYN` đi vào ở chân trong nhưng không có gì đi ra chân ngoài, còn lb không thấy gì cả.
Xem bằng `iptables -L FORWARD -n -v` trên router, gỡ bằng `iptables -D FORWARD -p tcp --dport 443 -j DROP`.
Ngoài đời đây là security group / firewall thiếu luật cho cổng 443.
</details>

### Sự cố 4

> *"Không vào được gì cả, kể cả DNS. Ping router 10.10.1.1 vẫn được."*

<details><summary>Gợi ý 1</summary>
Ping thẳng <code>203.0.113.53</code> thì sao? Gói đi tới đâu? Bắt tcpdump trên dns-resolver.
</details>
<details><summary>Gợi ý 2</summary>
Gói đến dns-resolver với IP nguồn nào? Máy đó có biết đường về IP đó không (bài 04)?
</details>
<details><summary>Đáp án</summary>

Chặng ④: router mất luật NAT. tcpdump trên dns-resolver (hoặc lb) thấy gói đến từ `10.10.1.10`, một IP private. Máy chủ không có đường về đó, nên không bao giờ trả lời.
Kiểm tra `iptables -t nat -S POSTROUTING` trên router: không còn dòng `MASQUERADE`. Sửa: thêm lại luật (xem bài 04) hoặc `./netlab reset`.
Dấu hiệu nhận biết: **mọi thứ** ra ngoài đều timeout, nhưng mạng trong nhà vẫn tốt.
</details>

### Sự cố 5

> *"https://shop.lab báo lỗi ngay lập tức, không chờ. http://shop.lab vẫn vào được."*

<details><summary>Gợi ý 1</summary>
So với sự cố 3: cùng cổng, nhưng lần này lỗi ngay lập tức. Theo bài 03, điều đó nghĩa là gì?
</details>
<details><summary>Gợi ý 2</summary>
<code>tcpdump</code> ở client: gói trả về cho SYN tới cổng 443 có cờ gì? Rồi xem <code>ss -tln</code> và <code>iptables -L INPUT -n</code> trên lb.
</details>
<details><summary>Đáp án</summary>

Chặng ③: lb có luật firewall **REJECT** cổng 443, trả về `RST` ngay. nginx vẫn nghe 443 (`ss -tln` vẫn thấy), nhưng gói bị từ chối trước khi tới nginx.
Bài học: "refused" không phải lúc nào cũng có nghĩa "chương trình không chạy". Firewall cũng có thể trả lời "không" thay cho chương trình.
So sánh: sự cố 3 (DROP: im lặng, timeout) và sự cố 5 (REJECT: trả lời "không", lỗi ngay).
</details>

### Sự cố 6

> *"Trang shop.lab hiện '504 Gateway Time-out' sau vài giây chờ. Tải lại thì báo ngay '502 Bad Gateway'."*

<details><summary>Gợi ý 1</summary>
Ai đã viết ra trang "504"? Nếu có người viết được trang HTML gửi cho bạn, thì chặng ①-⑤ thế nào?
</details>
<details><summary>Gợi ý 2</summary>
<code>./netlab logs lb</code>. Rồi vào lb, thử <code>curl -m 3 http://10.20.0.11</code>.
</details>
<details><summary>Đáp án</summary>

Chặng ⑥: cả web1 và web2 đều tắt. lb nhận request bình thường (TLS ổn, HTTP ổn), nhưng nối ra phía sau thì không ai trả lời. Request đầu tiên: lb thử web1, chờ 2 giây (`proxy_connect_timeout`), thử web2, chờ thêm 2 giây, rồi tự viết trang **504** (khoảng 4 giây). Hai backend bị đánh dấu hỏng (`max_fails=1`), nên trong 10 giây sau (`fail_timeout`) lb không thử nữa mà trả **502** ngay lập tức ("no live upstreams").
Bằng chứng: log lb có `upstream timed out ... while connecting to upstream`, rồi `no live upstreams`; `./netlab map` cho thấy web1, web2 không chạy.
Mấu chốt: mã 5xx từ proxy nghĩa là **mạng giữa bạn và proxy hoàn toàn tốt**. Đừng mất thời gian kiểm tra DNS hay firewall phía bạn.
</details>

---

## Sau khi giải xong cả 6

Trả lời bằng lời của bạn, không xem lại bài:

1. Với mỗi sự cố, thông báo lỗi có chỉ **đúng** chặng hỏng không? Sự cố nào dễ đánh lừa nhất, vì sao?
2. Lỗi ngay lập tức và lỗi sau khi chờ: hãy kể ra ít nhất 2 nguyên nhân cho mỗi loại.
3. Nếu chỉ được dùng **một** công cụ để điều tra mọi sự cố, bạn chọn gì? (Gợi ý: công cụ nào cho bạn thấy gói tin biến mất ở đâu?)

Nếu trả lời trôi chảy, bạn đã có đủ bản đồ để debug phần lớn sự cố mạng mà một dev gặp hằng ngày.

## Đi tiếp từ đây

Bạn đã có bản đồ. **Phần 2** đi sâu vào từng cơ chế qua những sự cố có thật ở các hệ thống lớn, mỗi bài tái hiện được trong lab:

| Bài | Cơ chế | Sự cố thật |
|---|---|---|
| [08](../08-bgp-facebook/README.md) | BGP, anycast, health check rút quảng bá | Facebook biến mất khỏi Internet, 10/2021 |
| [09](../09-dns-aws/README.md) | DNS đầy đủ: root, TLD, delegation, negative cache | AWS us-east-1: bản ghi DynamoDB rỗng, 10/2025 |
| [10](../10-nat-port/README.md) | NAT hết port, conntrack, TIME_WAIT | AWS NAT Gateway, Azure SNAT, Bluesky 2026 |
| [11](../11-keep-alive/README.md) | Keep-alive idle timeout lệch nhau | 502 chập chờn: ALB + Node.js |
| [12](../12-timeout-retry/README.md) | Timeout, retry storm, load shedding | AWS 12/2021, metastable failure |
| [13](../13-mtu/README.md) | MTU, PMTUD, MSS clamping | VPN, Kubernetes overlay, AWS jumbo frame |
| [14](../14-chung-chi/README.md) | Chuỗi chứng chỉ, cross-sign | Let's Encrypt 2021, Ericsson/O2 2018 |

Bài tiếp: [08 · BGP và anycast →](../08-bgp-facebook/README.md)

Bài trước: [← 06 · Reverse proxy và load balancer](../06-load-balancer/README.md) · Về [bản đồ](../00-ban-do/README.md)
