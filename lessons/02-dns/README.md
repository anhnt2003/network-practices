# 02 · DNS: "`shop.lab` là IP nào?"

> Chặng ② trên [bản đồ](../00-ban-do/README.md): `client` → `dns-resolver` → `dns-auth`

Bài 01 cho thấy máy chỉ gửi được gói tin tới một **IP**. Nhưng bạn gõ **tên**: `shop.lab`.
Trước khi gửi bất kỳ byte HTTP nào, máy phải đổi tên thành IP. Đó là việc của DNS.

**Sau bài này bạn trả lời được:**
- Máy bạn hỏi ai, và người đó lấy câu trả lời từ đâu?
- TTL là gì, và vì sao đổi IP của domain xong mà "có người vẫn vào IP cũ"?
- Đọc được output của `dig`: `ANSWER`, `aa`, `NXDOMAIN`, `Query time`.

## Đoán trước

1. Máy bạn hỏi `shop.lab` hai lần liên tiếp cách nhau 5 giây. Lần hai có nhanh hơn không? Ai trả lời lần hai?
2. Chủ shop đổi `shop.lab` sang IP mới. Bao lâu sau thì mọi người thấy IP mới?

## Ý chính

Có **hai loại** máy chủ DNS, và nhầm hai loại này là nguồn gốc của rất nhiều hiểu lầm:

| | Resolver (đệ quy) | Authoritative (có thẩm quyền) |
|---|---|---|
| Trong lab | `dns-resolver` 203.0.113.53 | `dns-auth` 203.0.113.54 |
| Ngoài đời | DNS nhà mạng, `8.8.8.8`, `1.1.1.1` | Nơi bạn khai báo domain: Route 53, Cloudflare DNS... |
| Biết gì? | Không biết gì, **đi hỏi dùm** và **nhớ** (cache) | **Là nguồn gốc** của bản ghi |
| Ai hỏi nó? | Máy của người dùng | Các resolver |

Mỗi câu trả lời kèm **TTL** (time to live, tính bằng giây): "được phép nhớ câu này trong bao lâu".
Resolver nhớ đúng chừng đó, hết hạn mới hỏi lại.

<!-- FIGURE: dns-hai-lan-hoi
Người đọc: dev. Chế độ explainer.
Câu bước 1: Người đọc THẤY lần hỏi đầu đi 2 chặng (client -> resolver -> auth) và nhận TTL 60 có cờ aa; lần hỏi thứ hai 5 giây sau chỉ đi 1 chặng, resolver trả từ cache với TTL 55 và không có aa.
Dữ kiện thật: client 10.10.1.10 (resolver log thấy người hỏi là 203.0.113.10 vì NAT, có thể bỏ qua chi tiết này); resolver 203.0.113.53; auth 203.0.113.54; câu hỏi "A? shop.lab"; trả lời "shop.lab 60 IN A 203.0.113.80" flags qr aa rd ra; lần 2: "shop.lab 55 IN A 203.0.113.80" flags qr rd ra; log resolver: "forwarded shop.lab to 203.0.113.54" rồi "cached shop.lab is 203.0.113.80".
Loại hình gợi ý: sequence (21-sequence-frames) có divider "5 giây sau".
-->
<picture>
  <source media="(prefers-color-scheme: dark)" srcset="figures/dns-hai-lan-hoi-dark.png">
  <img src="figures/dns-hai-lan-hoi-light.png" alt="Sequence DNS: lần 1 client hỏi resolver, resolver hỏi dns-auth, TTL 60 có cờ aa; lần 2 resolver trả từ cache, TTL 55" width="666">
</picture>

> Giản lược của lab: resolver thật không biết sẵn ai giữ `.lab`. Nó hỏi lần lượt **root** (`.`) → máy chủ của **TLD** (`.lab`, `.com`, `.vn`) → máy chủ có thẩm quyền của domain. Trong lab, resolver được cấu hình hỏi thẳng `dns-auth` để bạn dễ quan sát. Cơ chế cache và TTL thì y hệt.

## Thực hành

```bash
./netlab sh client
```

### Bước 1: máy bạn hỏi ai?

```bash
cat /etc/resolv.conf
```

```
nameserver 203.0.113.53
```

Đây là "số điện thoại tổng đài" duy nhất mà client biết. (Trên máy thật, DHCP của router wifi thường điền dòng này cho bạn.)

### Bước 2: hỏi lần đầu

Trong một terminal khác, mở log của resolver để xem nó làm gì:

```bash
./netlab logs dns-resolver
```

Quay lại client:

```bash
dig shop.lab
```

```
;; ->>HEADER<<- opcode: QUERY, status: NOERROR, id: 49381
;; flags: qr aa rd ra; QUERY: 1, ANSWER: 1, AUTHORITY: 1, ADDITIONAL: 1

;; QUESTION SECTION:
;shop.lab.			IN	A

;; ANSWER SECTION:
shop.lab.		60	IN	A	203.0.113.80

;; Query time: 0 msec
;; SERVER: 203.0.113.53#53(203.0.113.53) (UDP)
```

Đọc từ trên xuống:
- `status: NOERROR`: tìm thấy. (Không có thì là `NXDOMAIN`.)
- `flags: ... aa ...`: **a**uthoritative **a**nswer, câu trả lời vừa được lấy mới từ máy chủ có thẩm quyền, không phải từ cache. (Đây là cách resolver của lab, dnsmasq, giữ nguyên cờ khi chuyển tiếp. Resolver công cộng như `8.8.8.8` hay `1.1.1.1` thường **không** đặt `aa`, kể cả ở lần hỏi đầu, nên ngoài đời đừng dựa vào cờ này. Dấu hiệu cache đáng tin hơn là TTL đếm ngược ở bước 3.)
- `shop.lab. 60 IN A 203.0.113.80`: tên, **TTL 60 giây**, loại bản ghi `A` (IPv4), giá trị.
- `SERVER: 203.0.113.53`: ai trả lời bạn, chính là resolver trong `resolv.conf`. Giao thức **UDP**, cổng **53**.

Log resolver:

```
dnsmasq[6]: query[A] shop.lab from 203.0.113.10
dnsmasq[6]: forwarded shop.lab to 203.0.113.54
dnsmasq[6]: reply shop.lab is 203.0.113.80
```

Resolver không biết, nên **chuyển câu hỏi** cho `dns-auth`. (Để ý `from 203.0.113.10`: resolver không thấy IP `10.10.1.10` của bạn. Vì sao? Bài 04.)

### Bước 3: hỏi lần hai, trong vòng 60 giây

```bash
dig shop.lab | grep -E 'flags:|^shop'
```

```
;; flags: qr rd ra; QUERY: 1, ANSWER: 1, AUTHORITY: 0, ADDITIONAL: 1
shop.lab.		55	IN	A	203.0.113.80
```

<details><summary>Hai thứ đã thay đổi. Bạn thấy chưa? Nghĩa là gì?</summary>

- TTL giảm từ `60` xuống `55`: đây là **thời gian còn lại** trong cache của resolver, đã trôi 5 giây.
- Mất cờ `aa`: câu trả lời đến từ **bộ nhớ** của resolver, không phải từ nguồn gốc.

Log resolver xác nhận: `cached shop.lab is 203.0.113.80`, không có dòng `forwarded` nào.
</details>

Chạy `dig shop.lab` vài lần cách nhau, nhìn TTL đếm ngược. Khi về 0, lần hỏi tiếp theo resolver lại phải đi hỏi `dns-auth`.

### Bước 4: hỏi thẳng máy chủ có thẩm quyền

```bash
dig @203.0.113.54 shop.lab | grep -E 'flags:|^shop'
```

```
;; flags: qr aa rd; QUERY: 1, ANSWER: 1, AUTHORITY: 1, ADDITIONAL: 1
shop.lab.		60	IN	A	203.0.113.80
```

Luôn `aa`, TTL luôn tròn `60`: nguồn gốc không có cache để đếm ngược. Thiếu cờ `ra` (recursion available): máy này **không** đi hỏi dùm ai.
Mẹo debug: nghi DNS sai thì **hỏi cả hai** và so. Khác nhau = resolver đang giữ cache cũ.

### Bước 5: thêm vài loại câu trả lời

```bash
dig +noall +answer www.shop.lab
dig nope.shop.lab | grep status
dig +short shop.lab
```

```
www.shop.lab.		60	IN	CNAME	shop.lab.
shop.lab.		60	IN	A	203.0.113.80

;; ->>HEADER<<- opcode: QUERY, status: NXDOMAIN, id: 9345

203.0.113.80
```

- `CNAME`: "tên này là bí danh của tên kia", resolver đi tiếp để lấy IP.
- `NXDOMAIN`: tên không tồn tại. Đây là **câu trả lời hợp lệ**, không phải lỗi mạng.
- `+short`: chỉ in IP, tiện dùng trong script.

### Bước 6: nhìn tận mắt gói DNS

```bash
tcpdump -i eth0 -nn udp port 53 &
dig +short nope2.shop.lab
kill %1
```

```
IP 10.10.1.10.53190 > 203.0.113.53.53: 20744+ [1au] A? nope2.shop.lab. (55)
IP 203.0.113.53.53 > 10.10.1.10.53190: 20744 NXDomain* 0/1/1 (107)
```

Một gói hỏi, một gói trả lời, khoảng 100 byte, UDP. Không bắt tay, không kết nối. `20744` là ID để ghép câu trả lời với câu hỏi.

## Phá thử

**Dự đoán:** chủ shop đổi IP. Ai thấy IP mới trước, ai thấy sau?

Mở shell trong `dns-auth` (terminal khác) và đổi bản ghi:

```bash
./netlab sh dns-auth
echo "203.0.113.99 shop.lab" > /etc/lab-zone.hosts
pkill -HUP dnsmasq        # nạp lại bản ghi
```

Quay lại client, chạy ngay:

```bash
dig +short @203.0.113.54 shop.lab    # hỏi nguồn gốc
dig +short shop.lab                  # hỏi resolver
```

<details><summary>Kết quả và ý nghĩa</summary>

Nguồn gốc trả `203.0.113.99` ngay. Resolver vẫn trả `203.0.113.80` cho tới khi TTL trong cache hết, rồi mới thấy IP mới.
Ngoài đời đây chính là "DNS propagation": thật ra không có gì "lan truyền" cả, chỉ là hàng triệu resolver đang chờ cache của chúng hết hạn.
Vì vậy trước khi chuyển server, người ta **hạ TTL xuống thấp** (vd 60s) vài ngày trước, chuyển xong mới nâng lại.
</details>

Dọn dẹp: `./netlab reset`.

## Ngoài đời

TTL không chỉ áp dụng cho câu trả lời "có". Câu trả lời "không có" (`NXDOMAIN`) cũng được cache, theo một con số nằm trong bản ghi SOA. Ngày 20/10/2025, AWS sửa xong một bản ghi DNS bị rỗng của DynamoDB, nhưng khách hàng chỉ kết nối lại được khi cache hết hạn. Năm 2021, Slack phải nhờ Google và Cloudflare xoá cache sau một lần bật DNSSEC lỗi. Dựng đủ root, TLD và tái hiện trong [bài 09](../09-dns-aws/README.md).

## Tự kiểm tra

<details><summary>1. Bạn đổi bản ghi A, TTL cũ là 86400. Trường hợp xấu nhất, bao lâu sau mọi người mới thấy IP mới?</summary>

Tới 86400 giây = 24 giờ: một resolver vừa cache bản ghi cũ ngay trước khi bạn đổi sẽ giữ nó trọn 24 giờ.
</details>

<details><summary>2. <code>dig</code> trả <code>NXDOMAIN</code>. Mạng có vấn đề không?</summary>

Không. Có câu trả lời nghĩa là mạng thông và DNS hoạt động; câu trả lời là "tên này không tồn tại". Kiểm tra chính tả, hoặc bản ghi chưa được tạo.
</details>

<details><summary>3. Vì sao DNS dùng UDP chứ không phải TCP?</summary>

Một câu hỏi + một câu trả lời, mỗi bên vừa một gói nhỏ. Bắt tay TCP (bài 03) sẽ tốn thêm một vòng đi-về cho mỗi lần tra tên. (DNS vẫn dùng TCP khi câu trả lời quá lớn.)
</details>

<details><summary>4. Bằng lời của bạn: resolver và authoritative server khác nhau thế nào?</summary>

Authoritative là nơi bản ghi được khai báo: nguồn gốc. Resolver là người đi hỏi dùm và nhớ tạm theo TTL. Máy bạn chỉ nói chuyện với resolver.
</details>

## Thuật ngữ

| Thuật ngữ | Nghĩa trong bài này |
|---|---|
| Resolver | Máy chủ DNS hỏi dùm và cache, vd `203.0.113.53` |
| Authoritative server | Máy chủ giữ bản ghi gốc của domain, vd `203.0.113.54` |
| Bản ghi `A` | Tên → IPv4 |
| `CNAME` | Tên → tên khác (bí danh) |
| TTL | Số giây được phép cache câu trả lời |
| `aa` flag | Câu trả lời đến từ nguồn có thẩm quyền |
| `NXDOMAIN` | Tên không tồn tại |

Bài trước: [← 01 · IP, subnet, gateway](../01-ip-subnet-gateway/README.md) · Bài tiếp: [03 · TCP và port →](../03-tcp/README.md)
