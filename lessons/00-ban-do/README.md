# 00 · Bản đồ: chuyện gì xảy ra khi bạn gõ `curl https://shop.lab`

Bạn đã gọi API cả nghìn lần. Một dòng `fetch()` hay `curl`, và vài mili giây sau dữ liệu về.
Lab này mở chiếc hộp đen đó ra: **một request duy nhất**, đi qua **sáu chặng**, mỗi chặng do một máy khác nhau xử lý.
Mỗi bài học zoom vào đúng một chặng, trên cùng một "mini internet" chạy bằng Docker ngay trên máy bạn.

<!-- FIGURE: hanh-trinh -->
<picture>
  <source media="(prefers-color-scheme: dark)" srcset="figures/hanh-trinh-dark.png">
  <img src="figures/hanh-trinh-light.png" alt="Bản đồ lab: request curl https://shop.lab đi từ client qua router, hỏi DNS, tới lb rồi tới web1/web2, đánh số 6 chặng" width="666">
</picture>

## Đoán trước

Trước khi đọc tiếp, thử tự trả lời. Sai không sao: mục đích là để lát nữa bạn **thấy** mình đã đoán lệch ở đâu.

1. Khi gõ `curl https://shop.lab`, máy bạn có biết `shop.lab` ở đâu không? Nếu không thì nó hỏi ai?
2. Máy chủ của shop nhìn thấy IP của bạn là gì: IP trong mạng nhà (`10.10.1.10`) hay một IP khác?
3. Ai giải mã HTTPS: máy chủ ứng dụng (`web1`) hay một máy khác?

Ghi câu trả lời ra đâu đó. Cuối bài 06 quay lại xem.

## Sáu chặng của một request

| # | Bài | Câu hỏi của chặng | Máy xử lý |
|---|---|---|---|
| ① | [01 · IP, subnet, gateway](../01-ip-subnet-gateway/README.md) | Gói tin này gửi cho ai? | `client` → `router` |
| ② | [02 · DNS](../02-dns/README.md) | `shop.lab` là IP nào? | `dns-resolver`, `dns-auth` |
| ③ | [03 · TCP và port](../03-tcp/README.md) | Bên kia có nghe máy không? | `client` ↔ `lb` |
| ④ | [04 · NAT](../04-nat/README.md) | Vì sao internet trả lời được về mạng nhà? | `router` |
| ⑤ | [05 · HTTP và TLS](../05-http-tls/README.md) | Nói gì, và ai nghe lén được? | `client` ↔ `lb` |
| ⑥ | [06 · Reverse proxy và load balancer](../06-load-balancer/README.md) | Ai thật sự trả lời? | `lb` → `web1` / `web2` |
| ✦ | [07 · Phá và sửa](../07-pha-va-sua/README.md) | Hỏng ở chặng nào? | cả lab |

Thứ tự bài là thứ tự **hiểu**, không hẳn là thứ tự gói tin đi: NAT (④) thật ra xảy ra ngay từ gói DNS đầu tiên, nhưng phải hiểu port (③) trước thì mới thấy NAT làm gì.

Xong 7 bài này, **[Phần 2 · Đào sâu qua sự cố thật](../07-pha-va-sua/README.md#đi-tiếp-từ-đây)** đi sâu vào từng cơ chế (BGP, DNS đầy đủ, NAT gateway, keep-alive, retry, MTU, chứng chỉ). Mỗi bài tái hiện một sự cố có thật ở Facebook, AWS, Let's Encrypt...
Rồi **[Phần 3 · Bên dưới container](../15-container-tay/README.md)** tự làm lại bằng tay những gì Docker làm với mạng cho chính lab này.

## Mini internet trong lab

Ba mạng, bảy máy. Mọi IP dưới đây là IP thật trong lab, bạn sẽ gõ chúng nhiều lần.

```
   mạng nhà (lan)            "internet"                         datacenter của shop (dc)
   10.10.1.0/24              203.0.113.0/24                     10.20.0.0/24

   client 10.10.1.10         dns-resolver 203.0.113.53          web1 10.20.0.11
     │                       dns-auth     203.0.113.54          web2 10.20.0.12
     │                       lb           203.0.113.80 ──────── lb   10.20.0.2
   router 10.10.1.1 ──────── router       203.0.113.10
```

| Máy | Vai trong đời thật |
|---|---|
| `client` | Laptop của bạn |
| `router` | Modem/router wifi ở nhà: cửa ngõ ra internet, làm NAT |
| `dns-resolver` | DNS của nhà mạng (hoặc `8.8.8.8`, `1.1.1.1`) |
| `dns-auth` | Máy chủ DNS nơi chủ shop khai báo tên miền |
| `lb` | Load balancer / reverse proxy của shop (nginx, AWS ALB, Cloudflare...) |
| `web1`, `web2` | Máy chủ ứng dụng thật của shop |

`203.0.113.0/24` là dải IP dành riêng cho tài liệu (RFC 5737), nên không trùng với bất kỳ máy thật nào ngoài internet.

## Chuẩn bị (5 phút)

Cần: Docker (Docker Desktop, OrbStack hoặc Colima).

```bash
./netlab up        # lần đầu build image ~1 phút, sau đó chạy kiểm tra
```

Kết quả mong đợi:

```
Hành trình của: curl https://shop.lab (chạy từ client)
  ✓ 01 client có default route qua router         default via 10.10.1.1 dev eth0
  ✓ 01 ping được router (cùng mạng lan)           10.10.1.1 trả lời
  ✓ 02 DNS: shop.lab -> IP                        shop.lab = 203.0.113.80
  ✓ 03 TCP: mở được kết nối tới cổng 443          203.0.113.80:443 mở
  ✓ 04 NAT: router đổi IP nguồn ra ngoài          MASQUERADE 10.10.1.0/24
  ✓ 05 TLS + HTTP: tải được trang                 Xin chào từ web1 (10.20.0.11)
  ✓ 06 lb: cả web1 và web2 đều sống               web1, web2 OK

Mọi chặng đều thông.
```

Vào "laptop" của bạn trong lab và gửi request đầu tiên:

```bash
./netlab sh client
curl --cacert /pki/ca.crt https://shop.lab
```

```
Xin chào từ web1 (10.20.0.11)
Kết nối TCP tới tôi đến từ: 10.20.0.2
X-Forwarded-For (người gọi lb): 203.0.113.10
```

Ba dòng này chứa câu trả lời cho cả ba câu hỏi "Đoán trước" ở trên, nhưng lúc này có thể bạn chưa đọc ra được.
Đến cuối bài 06, mỗi con số trong đó sẽ có nghĩa. (`--cacert` là gì thì bài 05 giải thích.)

## Cách học hiệu quả với lab này

- **Đoán trước khi chạy.** Mỗi bài có câu hỏi dự đoán. Đoán sai rồi tự thấy sai nhớ lâu hơn nhiều so với đọc đáp án.
- **Gõ lệnh, đừng copy cả khối.** Chậm hơn nhưng tay nhớ được.
- **Phá thử.** Mỗi bài có phần "Phá thử": làm hỏng một thứ, đoán triệu chứng, rồi kiểm chứng. Hỏng gì cũng sửa được bằng `./netlab reset`.
- **Giải thích lại.** Cuối mỗi bài, thử kể lại cho một người khác (hoặc cho con vịt cao su) bằng lời của bạn. Chỗ nào kể bị vấp là chỗ chưa hiểu.

## Các lệnh của lab

| Lệnh | Làm gì |
|---|---|
| `./netlab up` / `down` | Bật / tắt lab |
| `./netlab sh [máy]` | Mở shell trong một máy (mặc định `client`) |
| `./netlab map` | In bản đồ và IP thực tế |
| `./netlab check` | Kiểm tra nhanh từng chặng |
| `./netlab logs <máy>` | Xem log của `dns-resolver`, `dns-auth`, `lb`, `web1`... |
| `./netlab reset` | Đưa lab về trạng thái sạch |
| `./netlab break <1-6>` | Gây sự cố bí ẩn (bài 07) |

Sang bài tiếp: [01 · IP, subnet, gateway →](../01-ip-subnet-gateway/README.md)
