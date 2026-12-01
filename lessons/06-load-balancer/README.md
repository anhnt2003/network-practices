# 06 · Reverse proxy và load balancer: "Ai thật sự trả lời?"

> Chặng ⑥ trên [bản đồ](../00-ban-do/README.md): `lb` → `web1` / `web2`

`shop.lab` trỏ tới `203.0.113.80`. Nhưng câu trả lời lại ghi `Xin chào từ web1 (10.20.0.11)`, một máy mà client **không gọi tới được** (thử ở bài 01).
Ở giữa là `lb`: một reverse proxy kiêm load balancer, thứ đứng trước gần như mọi website lớn.

**Sau bài này bạn trả lời được:**
- Một request qua lb là **một** kết nối hay **hai** kết nối?
- Vì sao máy chủ ứng dụng thấy IP của lb chứ không thấy IP của người dùng, và `X-Forwarded-For` sinh ra để làm gì?
- Khi một máy chủ phía sau chết, người dùng thấy gì?

## Đoán trước

Quay lại ba dòng bạn nhận được ở bài 00:

```
Xin chào từ web1 (10.20.0.11)
Kết nối TCP tới tôi đến từ: 10.20.0.2
X-Forwarded-For (người gọi lb): 203.0.113.10
```

1. `10.20.0.2` là máy nào? `203.0.113.10` là máy nào?
2. Gọi `https://shop.lab` 4 lần liên tiếp. Bao nhiêu lần web1 trả lời?

## Ý chính

Reverse proxy **không chuyển tiếp gói tin** như router. Nó **kết thúc** kết nối của bạn, đọc request HTTP, rồi **tự mở một kết nối mới** tới máy chủ phía sau và gửi lại request đó.

Vì vậy một request đi qua **hai kết nối TCP riêng biệt**:

| | Kết nối 1 | Kết nối 2 |
|---|---|---|
| Hai đầu | `203.0.113.10` (bạn, sau NAT) → `203.0.113.80:443` | `10.20.0.2` (lb) → `10.20.0.11:80` |
| Mã hoá | TLS (HTTPS) | HTTP thường, trong mạng nội bộ |
| Ai giữ chứng chỉ | lb | (không cần) |

Hệ quả: web1 thấy kết nối đến từ **lb**. Muốn biết người dùng thật là ai, lb phải **ghi vào header**: `X-Forwarded-For: 203.0.113.10`.

<!-- FIGURE: hai-ket-noi
Người đọc: dev. Chế độ explainer.
Câu bước 1: Người đọc THẤY một request qua lb là hai kết nối TCP riêng: kết nối 1 (TLS) 203.0.113.10 -> 203.0.113.80:443 kết thúc ở lb, kết nối 2 (HTTP thường) 10.20.0.2 -> 10.20.0.11:80; web1 thấy remote_addr = 10.20.0.2 và chỉ biết người dùng thật qua header X-Forwarded-For: 203.0.113.10.
Dữ kiện thật: log lb: '203.0.113.10:44288 "GET / HTTP/1.1" 200 -> 10.20.0.11:80'; log web1: '10.20.0.2:49832 "GET / HTTP/1.1" 200 xff=203.0.113.10'; nginx lb: proxy_set_header X-Forwarded-For $remote_addr; upstream web1 10.20.0.11:80, web2 10.20.0.12:80 (round-robin).
Loại hình gợi ý: request flow có hai đoạn kết nối tách rời (16-layer-lanes hoặc 25-system-two-flows), mỗi đoạn ghi bộ 4 IP:port và "TLS"/"HTTP", kèm 2 khối log nhỏ trỏ vào lb và web1.
-->
<picture>
  <source media="(prefers-color-scheme: dark)" srcset="figures/hai-ket-noi-dark.png">
  <img src="figures/hai-ket-noi-light.png" alt="Một request qua lb là hai kết nối: TLS từ 203.0.113.10 tới lb, HTTP từ lb 10.20.0.2 tới web1; web1 biết người dùng thật qua X-Forwarded-For" width="666">
</picture>

Load balancing là phần thứ hai: lb có **danh sách** máy phía sau (upstream) và chia request cho chúng. Mặc định của nginx là lần lượt từng máy (round-robin).

## Thực hành

### Bước 1: xem cấu hình lb

```bash
./netlab sh lb
cat /etc/nginx/nginx.conf
```

Ba đoạn quan trọng:

```nginx
upstream shop_backend {
  server 10.20.0.11:80 max_fails=1 fail_timeout=10s;   # web1
  server 10.20.0.12:80 max_fails=1 fail_timeout=10s;   # web2
}
...
listen 443 ssl;
ssl_certificate     /run/tls/cert.pem;    # bản sao của /pki/shop.lab.crt
...
proxy_pass http://shop_backend;
proxy_set_header X-Forwarded-For $remote_addr;
```

(File thật còn một khối `location /api/` và `upstream app_backend`: dùng ở Phần 2, tạm bỏ qua.)

`listen 443 ssl` + `ssl_certificate`: lb là nơi TLS kết thúc. `proxy_pass http://...`: phía sau là HTTP thường. `$remote_addr`: IP của bên đang nối tới lb.

### Bước 2: đếm ai trả lời

```bash
./netlab sh client
for i in 1 2 3 4; do curl -s -o /dev/null -w '%{http_code} served-by=%header{x-served-by}\n' --cacert /pki/ca.crt https://shop.lab; done
```

```
200 served-by=10.20.0.11:80
200 served-by=10.20.0.12:80
200 served-by=10.20.0.11:80
200 served-by=10.20.0.12:80
```

Lần lượt từng máy: round-robin.

### Bước 3: cùng một request, nhìn từ hai phía

Mở hai terminal: `./netlab logs lb` và `./netlab logs web1`. Gửi vài request từ client.

```
# lb
203.0.113.10:44288 "GET / HTTP/1.1" 200 -> 10.20.0.11:80

# web1
10.20.0.2:49832 "GET / HTTP/1.1" 200 xff=203.0.113.10
```

<details><summary>Đếm số IP:port khác nhau trong hai dòng log. Có mấy kết nối?</summary>

Hai. lb thấy `203.0.113.10:44288` (bạn, sau NAT) nối tới nó. web1 thấy `10.20.0.2:49832` (lb) nối tới nó. Port nguồn khác, IP nguồn khác: hai kết nối TCP riêng.
web1 chỉ biết về `203.0.113.10` nhờ `xff=`, tức header `X-Forwarded-For` mà lb thêm vào.
</details>

### Bước 4: client không với tới được web1

```bash
curl -m 3 http://10.20.0.11
```

```
curl: (7) Failed to connect to 10.20.0.11:80 after 0 ms: Could not connect to server
```

Mạng `dc` chỉ có lb cắm vào. Đây là thiết kế phổ biến: máy chủ ứng dụng ở mạng riêng, chỉ lb (và có thể bastion/VPN) đứng ở cửa.

## Phá thử: một máy chủ chết

**Dự đoán:** tắt web2. Người dùng có thấy lỗi không? Request nào bị chậm?

Trên máy của bạn (không phải trong container):

```bash
./netlab stop web2
```

Ở client, gửi 3 request và đo thời gian:

```bash
for i in 1 2 3; do curl -s -o /dev/null -w '%{http_code} %{time_total}s served-by=%header{x-served-by}\n' --cacert /pki/ca.crt https://shop.lab; done
```

<details><summary>Kết quả</summary>

```
200 0.008466s served-by=10.20.0.11:80
200 2.014851s served-by=10.20.0.12:80, 10.20.0.11:80
200 0.008725s served-by=10.20.0.11:80
```

Không ai thấy lỗi, nhưng một request mất **2 giây**: lb thử web2, chờ hết `proxy_connect_timeout 2s`, rồi chuyển sang web1 (`served-by` ghi cả hai). Log lb:

```
upstream timed out (110: Operation timed out) while connecting to upstream ... upstream: "http://10.20.0.12:80/"
```

Sau lần hỏng đó (`max_fails=1`), lb bỏ qua web2 trong 10 giây (`fail_timeout=10s`), nên các request sau lại nhanh.
Load balancer thật còn chủ động **health check** (tự gọi định kỳ) để loại máy chết trước khi người dùng phải chờ.
</details>

Tắt nốt web1 thì sao? Đó là sự cố số 6 ở bài 07. Bật lại: `./netlab start web2`.

## Ngoài đời

lb giữ sẵn kết nối tới backend để dùng lại (keep-alive). nginx bật điều này mặc định từ bản 1.29.7. Nếu backend đóng kết nối idle **sớm hơn** load balancer (Node.js mặc định 5 giây, AWS ALB mặc định 60 giây), thỉnh thoảng LB gửi request vào đúng kết nối vừa bị đóng và trả 502 cho người dùng. AWS ghi rõ nguyên nhân này trong tài liệu troubleshooting của ALB. Tái hiện trong [bài 11](../11-keep-alive/README.md).

## Tự kiểm tra

<details><summary>1. Sau khi đưa app ra sau load balancer, log app ghi mọi request đến từ cùng một IP. Vì sao, và sửa thế nào?</summary>

App thấy IP của lb (kết nối thứ hai). Đọc IP thật từ `X-Forwarded-For` và cấu hình framework chỉ tin header đó khi request đến từ IP của lb (nếu không, ai cũng tự đặt header giả được).
</details>

<details><summary>2. Chứng chỉ TLS cài ở lb hay ở web1, web2? Hệ quả là gì?</summary>

Ở lb (TLS termination). web1/web2 nhận HTTP thường, không phải quản lý chứng chỉ. Hệ quả: đoạn lb → web không mã hoá, chỉ chấp nhận được khi mạng nội bộ đáng tin; nếu không phải mã hoá lại.
</details>

<details><summary>3. Người dùng thấy <code>502 Bad Gateway</code> hoặc <code>504 Gateway Time-out</code>. Lỗi nằm ở đoạn nào?</summary>

Ở **kết nối thứ hai** (lb → backend). Kết nối 1 vẫn tốt: bằng chứng là lb đã trả lời được bạn một trang HTTP. 502 = backend trả lời sai hoặc từ chối; 504 = backend không trả lời kịp.
</details>

<details><summary>4. Quay lại ba câu "Đoán trước" của bài 00. Giờ trả lời được chưa?</summary>

1. Máy không biết `shop.lab`; nó hỏi DNS resolver `203.0.113.53` (bài 02).
2. Máy chủ thấy `203.0.113.10`, IP của router sau NAT (bài 04).
3. lb giải mã HTTPS, không phải web1 (bài 05, 06).
</details>

## Thuật ngữ

| Thuật ngữ | Nghĩa trong bài này |
|---|---|
| Reverse proxy | Máy đứng trước server, nhận request thay và gọi tiếp ra phía sau |
| Load balancer | Reverse proxy chia request cho nhiều máy |
| Upstream / backend | Các máy phía sau lb: `web1`, `web2` |
| Round-robin | Chia lần lượt từng máy |
| TLS termination | lb giải mã HTTPS, phía sau dùng HTTP |
| `X-Forwarded-For` | Header lb thêm vào để báo IP người gọi thật |
| 502 / 504 | lb không nhận được câu trả lời tử tế / kịp thời từ backend |

Bài trước: [← 05 · HTTP và TLS](../05-http-tls/README.md) · Bài tiếp: [07 · Phá và sửa →](../07-pha-va-sua/README.md)
