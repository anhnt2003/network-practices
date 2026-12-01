# 03 · TCP và port: "Bên kia có nghe máy không?"

> Chặng ③ trên [bản đồ](../00-ban-do/README.md): `client` ↔ `lb` (cổng 80 / 443)

Đã có IP `203.0.113.80`, đã biết đường đi. Nhưng một máy chủ chạy nhiều chương trình cùng lúc: nginx, SSH, database...
Gói tin tới máy rồi thì giao cho **chương trình nào**? Đó là việc của **port**.
Và trước khi gửi dữ liệu, hai bên phải **bắt tay** để chắc chắn bên kia đang nghe: đó là TCP.

**Sau bài này bạn trả lời được:**
- Một kết nối TCP được xác định bởi những gì?
- Bắt tay 3 bước trông thế nào trên dây mạng thật?
- Vì sao "Connection refused" báo lỗi ngay, còn "Connection timed out" bắt bạn chờ, và mỗi cái nói lên điều gì?

## Đoán trước

`lb` đang nghe ở cổng 80 và 443, **không** nghe ở cổng 8080.

1. `curl http://shop.lab:8080` sẽ lỗi sau bao lâu: ngay lập tức, vài giây, hay treo mãi?
2. Cổng của **phía client** trong kết nối là bao nhiêu? Ai chọn số đó?

## Ý chính

**Port** là số 0-65535 gắn với một chương trình trên máy. Chương trình máy chủ **nghe** (listen) ở cổng cố định, quen thuộc: 80 cho HTTP, 443 cho HTTPS, 53 cho DNS, 22 cho SSH.
Phía client thì hệ điều hành **tự chọn** một cổng ngẫu nhiên, cổng tạm (ephemeral port), cho mỗi kết nối.

Một kết nối TCP là duy nhất nhờ **4 thứ**: `IP nguồn : port nguồn → IP đích : port đích`.
Ví dụ: `10.10.1.10:52026 → 203.0.113.80:80`. Hai tab trình duyệt tới cùng một trang là hai kết nối khác nhau, vì port nguồn khác nhau.

**Bắt tay 3 bước** (three-way handshake):
1. Client → `SYN`: "tôi muốn nói chuyện, số thứ tự của tôi bắt đầu từ X"
2. Server → `SYN-ACK`: "được, tôi nhận X; số của tôi bắt đầu từ Y"
3. Client → `ACK`: "tôi nhận Y". Từ đây mới gửi dữ liệu.

<!-- FIGURE: bat-tay-tcp
Người đọc: dev. Chế độ explainer.
Câu bước 1: Người đọc THẤY 3 gói SYN, SYN-ACK, ACK với số seq/ack thật, trước khi gói đầu tiên chở dữ liệu (GET /, 72 byte) được gửi, và 3 gói đóng kết nối (FIN, FIN+ACK, ACK).
Dữ kiện thật (tcpdump từ client, rút gọn):
 10.10.1.10.52026 > 203.0.113.80.80: Flags [S], seq 1036785825
 203.0.113.80.80 > 10.10.1.10.52026: Flags [S.], seq 4193806968, ack 1036785826
 10.10.1.10.52026 > 203.0.113.80.80: Flags [.], ack 1
 10.10.1.10.52026 > 203.0.113.80.80: Flags [P.], seq 1:73, length 72: HTTP: GET / HTTP/1.1
 203.0.113.80.80 > 10.10.1.10.52026: Flags [P.], seq 1:326, length 325: HTTP: HTTP/1.1 200 OK
 rồi [F.] hai chiều.
 Ghi chú: tcpdump in seq tương đối (ack 1, seq 1:73) sau gói đầu. ack = seq bên kia + 1.
Loại hình gợi ý: sequence (11-sequence) 2 actor client 10.10.1.10:52026 và lb 203.0.113.80:80.
-->
<picture>
  <source media="(prefers-color-scheme: dark)" srcset="figures/bat-tay-tcp-dark.png">
  <img src="figures/bat-tay-tcp-light.png" alt="Bắt tay TCP 3 bước SYN, SYN-ACK, ACK với số seq thật, sau đó GET / và 200 OK, rồi FIN hai chiều đóng kết nối" width="666">
</picture>

Khi gõ cửa một cổng, có **ba** khả năng, và mỗi khả năng để lại một dấu vết riêng về **thời gian**:

<!-- FIGURE: ba-kieu-go-cua
Người đọc: dev. Chế độ explainer.
Câu bước 1: Người đọc THẤY cùng một gói SYN cho ba kết quả khác nhau theo thời gian: cổng mở trả SYN-ACK ngay; cổng đóng trả RST ngay (curl lỗi sau 0 ms: "Could not connect to server"); cổng bị firewall chặn không ai trả lời, client gửi lại SYN và curl chờ tới hết giờ (timeout 3 s: "Connection timed out after 3003 milliseconds").
Dữ kiện thật: mở = 203.0.113.80:80 trả [S.]; đóng = 203.0.113.80:8080 trả [R.] ("Failed to connect to shop.lab:8080 after 0 ms"); bị chặn = firewall DROP trên router, SYN gửi lại sau ~1s, ~2s; "Connection timed out after 3003 milliseconds" với --connect-timeout 3.
Loại hình gợi ý: timeline (04-timeline): 3 làn, trục thời gian 0-3s, độ dài = thời gian chờ.
-->
<picture>
  <source media="(prefers-color-scheme: dark)" srcset="figures/ba-kieu-go-cua-dark.png">
  <img src="figures/ba-kieu-go-cua-light.png" alt="Ba kết quả khi gửi SYN: cổng mở trả SYN-ACK, cổng đóng trả RST ngay, cổng bị chặn không trả lời tới timeout" width="666">
</picture>

| Bạn thấy | Trên dây mạng | Nghĩa là |
|---|---|---|
| Kết nối được | `SYN` → `SYN-ACK` | Có chương trình đang nghe |
| `Connection refused`, **ngay lập tức** (curl ghi `Could not connect to server ... after 0 ms`) | `SYN` → `RST` | Máy đích **sống**, nhưng không ai nghe cổng đó |
| `Connection timed out`, **sau vài giây** | `SYN` → (im lặng) → `SYN` gửi lại → ... | Gói bị vứt ở đâu đó: firewall, IP sai, máy tắt, không có đường về |

Refused là một **câu trả lời**. Timeout là **không có câu trả lời**. Hai thông báo này chỉ về hai hướng điều tra rất khác nhau.

## Thực hành

### Bước 1: ai đang nghe trên lb?

```bash
./netlab sh lb
ss -tln
```

```
State  Recv-Q Send-Q Local Address:Port  Peer Address:Port
LISTEN 0      4096      127.0.0.11:43193      0.0.0.0:*
LISTEN 0      511          0.0.0.0:80         0.0.0.0:*
LISTEN 0      511          0.0.0.0:443        0.0.0.0:*
```

`-t` TCP, `-l` đang nghe, `-n` in số thay vì tên. nginx nghe cổng `80` và `443` trên mọi IP (`0.0.0.0`).
Dòng `127.0.0.11` là DNS nội bộ của Docker, bỏ qua.

### Bước 2: tự mở một cổng và nói chuyện

Vẫn trong lb, mở cổng 9000 bằng `nc` (netcat):

```bash
nc -l -p 9000
```

Terminal khác, vào client:

```bash
./netlab sh client
nc 203.0.113.80 9000
```

Gõ gì đó ở client, Enter. Chữ hiện bên lb. Gõ ở lb, hiện bên client.
Đó là một kết nối TCP trần trụi: không HTTP, không gì cả, chỉ là hai chương trình gửi byte cho nhau. Ctrl+C để thoát.

### Bước 3: xem bắt tay thật

Trong client:

```bash
tcpdump -i eth0 -nn 'tcp port 80' &
curl -s -o /dev/null http://shop.lab
kill %1
```

```
10.10.1.10.52026 > 203.0.113.80.80: Flags [S], seq 1036785825, win 64240, ...
203.0.113.80.80 > 10.10.1.10.52026: Flags [S.], seq 4193806968, ack 1036785826, ...
10.10.1.10.52026 > 203.0.113.80.80: Flags [.], ack 1, ...
10.10.1.10.52026 > 203.0.113.80.80: Flags [P.], seq 1:73, ack 1, ... length 72: HTTP: GET / HTTP/1.1
203.0.113.80.80 > 10.10.1.10.52026: Flags [.], ack 73, ...
203.0.113.80.80 > 10.10.1.10.52026: Flags [P.], seq 1:326, ack 73, ... length 325: HTTP: HTTP/1.1 200 OK
10.10.1.10.52026 > 203.0.113.80.80: Flags [.], ack 326, ...
10.10.1.10.52026 > 203.0.113.80.80: Flags [F.], seq 73, ack 326, ...
203.0.113.80.80 > 10.10.1.10.52026: Flags [F.], seq 326, ack 74, ...
10.10.1.10.52026 > 203.0.113.80.80: Flags [.], ack 327, ...
```

(Đã bỏ cột giờ, chữ `IP` ở đầu dòng và phần `options [...]` cho gọn.)
Cách đọc cờ: `S` = SYN, `.` = ACK, `P` = push (có dữ liệu), `F` = FIN (đóng), `R` = RST (từ chối/huỷ).

<details><summary>Câu hỏi: dòng nào là dữ liệu đầu tiên? Trước nó có bao nhiêu gói?</summary>

Dòng 4 (`length 72: GET /`). Trước nó là 3 gói bắt tay. Tức là mỗi kết nối TCP mới tốn **một vòng đi-về** trước khi gửi được byte đầu tiên. Đó là lý do HTTP giữ kết nối sống (`keep-alive`) để dùng lại.
</details>

Để ý `ack 1036785826` = `seq 1036785825` + 1: "tôi đã nhận tới đây, gửi tiếp từ số kế".
Sau đó tcpdump in số **tương đối** (`ack 1`, `seq 1:73`) cho dễ đọc. 72 byte request nên bên kia `ack 73`.

### Bước 4: xem kết nối đang mở

```bash
curl -s -o /dev/null --limit-rate 1 http://shop.lab &
ss -tn
kill %1
```

```
State Recv-Q Send-Q Local Address:Port  Peer Address:Port
ESTAB 132    0         10.10.1.10:37260 203.0.113.80:80
```

Đây là bộ 4 của kết nối: client `10.10.1.10:37260` (cổng tạm do kernel chọn) ↔ lb `203.0.113.80:80`. Chạy lại vài lần: cổng phía client đổi mỗi lần.

### Bước 5: cổng đóng

```bash
time curl http://shop.lab:8080
```

```
curl: (7) Failed to connect to shop.lab:8080 after 0 ms: Could not connect to server
real	0m 0.00s
```

Có tcpdump chạy song song thì thấy:

```
10.10.1.10.38330 > 203.0.113.80.8080: Flags [S], seq 1854761717, ...
203.0.113.80.8080 > 10.10.1.10.38330: Flags [R.], seq 0, ack 1854761718, ...
```

`RST` về ngay: máy lb sống, chỉ là không có ai nghe 8080.

## Phá thử: biến "refused" thành "timeout"

**Dự đoán:** nếu router **lặng lẽ vứt** mọi gói tới cổng 443, curl sẽ báo gì, sau bao lâu? Còn `http://` (cổng 80)?

Terminal khác:

```bash
./netlab sh router
iptables -I FORWARD -p tcp --dport 443 -j DROP
```

Ở client:

```bash
time curl --connect-timeout 3 --cacert /pki/ca.crt https://shop.lab
curl -s http://shop.lab | head -1
```

<details><summary>Kết quả</summary>

```
curl: (28) Connection timed out after 3003 milliseconds
real	0m 3.01s
Xin chào từ web1 (10.20.0.11)
```

HTTPS chờ đủ 3 giây rồi bỏ cuộc. HTTP vẫn chạy. Nếu chạy tcpdump ở client, bạn thấy `SYN` được gửi lại nhiều lần mà không có gì quay về.
Không có `--connect-timeout` thì sao? Trong lab, curl chờ tới **134 giây** mới bỏ cuộc:

```
curl: (28) Failed to connect to shop.lab:443 after 134132 ms: ...
```

Suốt thời gian đó kernel gửi lại `SYN`: mỗi giây một lần trong 5 giây đầu, sau đó giãn dần gấp đôi (2, 4, 8, 16, 32 giây). Số lần gửi lại do `sysctl net.ipv4.tcp_syn_retries` quyết định (mặc định 6), cách giãn do `net.ipv4.tcp_syn_linear_timeouts` (kernel mới, mặc định 4 lần đầu cách đều). Đây là lý do mọi HTTP client trong code thật đều nên đặt **connect timeout** ngắn.
</details>

Gỡ luật: `iptables -D FORWARD -p tcp --dport 443 -j DROP` (hoặc `./netlab reset`).

## Ngoài đời

- Timeout của client **không** dừng được server: request vẫn nằm trong hàng đợi và vẫn được xử lý sau khi bạn đã bỏ đi. Cộng với retry, đó là công thức của những sự cố "tự duy trì" như AWS us-east-1 tháng 12/2021. Xem [bài 12](../12-timeout-retry/README.md).
- Gói SYN mang `mss 1460`. Khi một đoạn đường trên đường đi nhỏ hơn (VPN, overlay Kubernetes) và ICMP bị chặn, bắt tay vẫn thành công nhưng tải dữ liệu lớn thì treo. Xem [bài 13](../13-mtu/README.md).

## Tự kiểm tra

<details><summary>1. App báo "connection refused" khi gọi <code>db:5432</code>. Bạn nghĩ tới những nguyên nhân nào trước?</summary>

Máy `db` sống và đường đi thông (vì có RST trả về). Nghi: Postgres chưa chạy, đang nghe sai cổng, hoặc chỉ nghe `127.0.0.1` chứ không nghe IP mạng. Kiểm tra `ss -tln` trên máy db.
</details>

<details><summary>2. App báo timeout khi gọi cùng địa chỉ đó. Hướng điều tra khác gì?</summary>

Gói tin không có hồi âm: firewall/security group chặn, IP sai (không có máy nào), máy tắt, hoặc đường về bị hỏng. Kiểm tra đường đi, firewall, chứ đừng mở log Postgres vội.
</details>

<details><summary>3. Hai tab trình duyệt cùng mở https://shop.lab. Hai kết nối giống và khác nhau ở đâu?</summary>

Giống IP nguồn, IP đích, port đích (443). Khác **port nguồn** (mỗi kết nối kernel chọn một cổng tạm khác).
</details>

<details><summary>4. Bằng lời của bạn: vì sao kết nối mới "đắt" và keep-alive giúp gì?</summary>

Mỗi kết nối mới tốn một vòng đi-về bắt tay (với HTTPS còn thêm bắt tay TLS, bài 05) trước byte dữ liệu đầu tiên. Giữ kết nối để gửi nhiều request thì chỉ trả chi phí đó một lần.
</details>

## Thuật ngữ

| Thuật ngữ | Nghĩa trong bài này |
|---|---|
| Port | Số 0-65535 chỉ chương trình nào trên máy nhận gói tin |
| Listen | Chương trình chờ kết nối ở một cổng, xem bằng `ss -tln` |
| Ephemeral port | Cổng tạm phía client, kernel tự chọn |
| `SYN` / `ACK` / `FIN` / `RST` | Mở / xác nhận / đóng / từ chối kết nối |
| Connection refused | Có `RST` trả về: không ai nghe cổng đó |
| Timeout | Không có gì trả về trong thời gian chờ |

Bài trước: [← 02 · DNS](../02-dns/README.md) · Bài tiếp: [04 · NAT →](../04-nat/README.md)
