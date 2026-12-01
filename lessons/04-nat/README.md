# 04 · NAT: "Vì sao internet trả lời được về mạng nhà?"

> Chặng ④ trên [bản đồ](../00-ban-do/README.md): `router` (chân trong `10.10.1.1`, chân ngoài `203.0.113.10`)

Bạn có thể đã để ý hai điều lạ ở các bài trước:
- Log của DNS resolver ghi người hỏi là `203.0.113.10`, không phải `10.10.1.10`.
- Trang web trả về `X-Forwarded-For: 203.0.113.10`.

`203.0.113.10` là ai? Đó là **router**. Bài này giải thích vì sao máy chủ ngoài internet không bao giờ thấy IP thật của bạn.

**Sau bài này bạn trả lời được:**
- IP private là gì, và vì sao internet không gửi được gói tin tới `10.10.1.10`?
- Router đổi những gì trong gói tin, và làm sao nó biết trả gói trả lời về cho ai?
- Thiếu NAT thì triệu chứng trông như thế nào?

## Đoán trước

1. Cả nhà bạn có 5 thiết bị, nhà mạng cấp **một** IP công cộng. Năm máy cùng mở `shop.lab` một lúc. Gói trả lời của shop về tới đúng từng máy bằng cách nào?
2. Nếu router **không** đổi IP nguồn, gói `SYN` có tới được lb không? Gói trả lời có về được không?

## Ý chính

Có những dải IP được dành riêng cho **mạng nội bộ** (RFC 1918): `10.0.0.0/8`, `172.16.0.0/12`, `192.168.0.0/16`.
Hàng triệu gia đình và công ty cùng dùng `192.168.1.x` hay `10.x.x.x`, nên trên internet các địa chỉ này **không có nghĩa**: không router nào ngoài kia biết đường tới "`10.10.1.10`".

Vì vậy router nhà bạn làm **NAT** (Network Address Translation), cụ thể là kiểu "masquerade":
- **Đi ra:** đổi IP nguồn `10.10.1.10` thành IP công cộng của nó `203.0.113.10`, và **ghi vào sổ** (bảng conntrack).
- **Đi về:** gói trả lời tới `203.0.113.10:port`, router tra sổ, đổi đích ngược lại thành `10.10.1.10:port`, chuyển vào trong.

Port là thứ giúp router phân biệt 5 máy cùng dùng chung một IP: mỗi kết nối một dòng trong sổ, khoá bằng port.

<!-- FIGURE: nat-doi-dia-chi
Người đọc: dev. Chế độ explainer.
Câu bước 1: Người đọc THẤY cùng một gói SYN trước và sau khi qua router: chỉ ô IP nguồn đổi từ 10.10.1.10 thành 203.0.113.10 (port 54238 giữ nguyên), router ghi dòng conntrack, và gói trả lời đi ngược lại được đổi đích về 10.10.1.10.
Dữ kiện thật (tcpdump -i any trên router):
 eth1 In  IP 10.10.1.10.54238 > 203.0.113.80.80: Flags [S]
 eth0 Out IP 203.0.113.10.54238 > 203.0.113.80.80: Flags [S]
 eth0 In  IP 203.0.113.80.80 > 203.0.113.10.54238: Flags [S.]
 eth1 Out IP 203.0.113.80.80 > 10.10.1.10.54238: Flags [S.]
 conntrack: src=10.10.1.10 dst=203.0.113.80 sport=54238 dport=80 src=203.0.113.80 dst=203.0.113.10 sport=80 dport=54238
 eth1 = chân trong 10.10.1.1 (lan), eth0 = chân ngoài 203.0.113.10 (internet).
Loại hình gợi ý: byte cells trước/sau (06-before-after + 03-byte-cells): mỗi gói là 4 ô [IP nguồn | port nguồn | IP đích | port đích], ô đổi tô màu; ở giữa là router với dòng conntrack.
-->
<picture>
  <source media="(prefers-color-scheme: dark)" srcset="figures/nat-doi-dia-chi-dark.png">
  <img src="figures/nat-doi-dia-chi-light.png" alt="Gói SYN trước và sau router: IP nguồn đổi từ 10.10.1.10 sang 203.0.113.10, router ghi vào bảng conntrack, gói trả lời được đổi ngược lại" width="666">
</picture>

## Thực hành

### Bước 1: luật NAT trên router

```bash
./netlab sh router
ip -br addr
iptables -t nat -S POSTROUTING
```

```
eth0@if67        UP             203.0.113.10/24
eth1@if71        UP             10.10.1.1/24
-A POSTROUTING -s 10.10.1.0/24 ! -d 10.10.1.0/24 -j MASQUERADE
```

(Tên `eth0`/`eth1` có thể đảo trên máy bạn, nhìn IP để biết chân nào là chân nào.)
Đọc luật: gói **từ** `10.10.1.0/24`, **không** đi tới chính mạng đó, ngay trước khi rời router (`POSTROUTING`): **masquerade**, tức là đổi IP nguồn thành IP của chân mà gói đi ra.

### Bước 2: bắt gói ở cả hai chân cùng lúc

Trong router:

```bash
tcpdump -i any -nn 'tcp port 80 and tcp[tcpflags] & tcp-syn != 0'
```

(Bộ lọc này chỉ lấy gói có cờ SYN, cho gọn.) Terminal khác, ở client: `curl -s -o /dev/null http://shop.lab`

```
eth1  In  IP 10.10.1.10.54238 > 203.0.113.80.80: Flags [S], seq 2055128771, ...
eth0  Out IP 203.0.113.10.54238 > 203.0.113.80.80: Flags [S], seq 2055128771, ...
eth0  In  IP 203.0.113.80.80 > 203.0.113.10.54238: Flags [S.], seq 3259504285, ...
eth1  Out IP 203.0.113.80.80 > 10.10.1.10.54238: Flags [S.], seq 3259504285, ...
```

<details><summary>So dòng 1 với dòng 2. Cái gì đổi, cái gì giữ nguyên?</summary>

Chỉ IP nguồn đổi: `10.10.1.10` → `203.0.113.10`. Port `54238`, đích `203.0.113.80:80`, số `seq` giữ nguyên.
Dòng 3 và 4 là chiều về: đích `203.0.113.10` được đổi ngược lại thành `10.10.1.10`.
(Router chỉ đổi port nguồn khi hai máy trong nhà tình cờ chọn cùng một port; ở đây không trùng nên giữ nguyên.)
</details>

### Bước 3: cuốn sổ của router

```bash
conntrack -L -p tcp --dport 80
```

```
tcp  6 119 TIME_WAIT src=10.10.1.10 dst=203.0.113.80 sport=54238 dport=80 src=203.0.113.80 dst=203.0.113.10 sport=80 dport=54238 [ASSURED] ...
```

Mỗi dòng có **hai nửa**:
- Nửa đầu: gói đi ra trông thế nào lúc **vào** router (`10.10.1.10:54238 → 203.0.113.80:80`).
- Nửa sau: gói trả lời **sẽ** trông thế nào (`203.0.113.80:80 → 203.0.113.10:54238`).

Gói về khớp nửa sau → router biết phải đổi thành nửa đầu. `119` là số giây dòng này còn sống.

### Bước 4: máy chủ thấy gì

```bash
./netlab logs lb
```

```
203.0.113.10:44288 "GET / HTTP/1.1" 200 -> 10.20.0.11:80
```

lb chỉ thấy `203.0.113.10`. Đây là lý do khi bạn tra "what is my IP" trên Google, kết quả không phải IP trong `ipconfig`/`ifconfig` của bạn.

## Phá thử: tắt NAT

**Dự đoán:** xoá luật NAT. Gói `SYN` có tới lb không? Curl báo gì?

Trong router:

```bash
iptables -t nat -D POSTROUTING -s 10.10.1.0/24 ! -d 10.10.1.0/24 -j MASQUERADE
conntrack -F        # xoá sổ cũ để không còn dòng nào dùng lại được
```

Mở tcpdump trên lb (terminal khác): `./netlab sh lb` rồi `tcpdump -i any -nn 'tcp port 80'`. Ở client:

```bash
curl -m 3 http://203.0.113.80
```

<details><summary>Kết quả</summary>

Trên lb:

```
eth1  In  IP 10.10.1.10.54546 > 203.0.113.80.80: Flags [S], seq 2422874327, ...
eth1  In  IP 10.10.1.10.54546 > 203.0.113.80.80: Flags [S], seq 2422874327, ...
eth1  In  IP 10.10.1.10.54546 > 203.0.113.80.80: Flags [S], seq 2422874327, ...
```

Ở client: `curl: (28) Connection timed out after 3003 milliseconds`

Gói **tới được** lb, mang IP nguồn private `10.10.1.10`. lb muốn trả lời nhưng không biết đường tới `10.10.1.10`:

```bash
ip route get 10.10.1.10      # chạy trong lb
```

```
RTNETLINK answers: Network unreachable
```

Nên lb im lặng. Client gửi `SYN` 3 lần (1 lần đầu, 2 lần gửi lại) rồi hết 3 giây chờ. Đi được mà không về được.
(Ở lệnh trên mình gọi thẳng IP `203.0.113.80` thay vì `shop.lab`. Thử `curl -m 3 http://shop.lab` xem: DNS cũng hỏng luôn, vì gói DNS cũng phải đi qua NAT.)
</details>

Sửa: `./netlab reset`.

## Ngoài đời

NAT trên cloud có giới hạn cụ thể: AWS NAT Gateway mở tối đa 55.000 kết nối đồng thời tới **mỗi đích** trên mỗi IP, và có metric `ErrorPortAllocation` đếm số lần hết port. Kết nối idle quá 350 giây bị cắt bằng RST. Azure App Service chỉ có 128 port SNAT cho mỗi instance. Cạn port biểu hiện là **timeout**, không phải lỗi rõ ràng. Tái hiện trong [bài 10](../10-nat-port/README.md) và [bài 11](../11-keep-alive/README.md).

## Tự kiểm tra

<details><summary>1. Vì sao từ internet không gọi thẳng vào được laptop ở nhà (vd mở web server cổng 8000 trên laptop)?</summary>

Bảng conntrack chỉ có dòng cho kết nối **từ trong đi ra**. Một gói `SYN` lạ từ ngoài tới `203.0.113.10:8000` không khớp dòng nào, router không biết chuyển cho máy nào trong nhà. Muốn mở thì phải cấu hình **port forwarding** (một dòng cố định "cổng 8000 → laptop").
</details>

<details><summary>2. Đồng nghiệp ngồi cùng văn phòng gọi API của bạn. Log API ghi cùng một IP cho cả hai người. Có lạ không?</summary>

Không lạ: cả văn phòng đi ra internet qua cùng một NAT, nên máy chủ thấy cùng một IP công cộng. Đây là lý do không nên rate-limit chỉ theo IP mà không nghĩ tới văn phòng hay mạng di động (CGNAT).
</details>

<details><summary>3. Bảng conntrack đầy (quá nhiều kết nối cùng lúc) thì chuyện gì xảy ra?</summary>

Kết nối mới không có chỗ ghi sổ, router vứt gói, người dùng thấy timeout ngẫu nhiên. Đây là sự cố có thật trên các NAT gateway bận rộn.
</details>

<details><summary>4. Bằng lời của bạn: NAT đổi gì, và nhớ gì?</summary>

Đổi IP nguồn private thành IP công cộng của router khi đi ra (và đổi ngược lại đích khi đi về). Nhớ từng kết nối (IP, port hai đầu) trong bảng conntrack để biết gói trả lời thuộc về máy nào.
</details>

## Thuật ngữ

| Thuật ngữ | Nghĩa trong bài này |
|---|---|
| IP private | Dải dành cho mạng nội bộ, vd `10.10.1.10`. Internet không định tuyến tới được |
| IP public | Địa chỉ có nghĩa trên internet, vd `203.0.113.10` của router |
| NAT / masquerade | Đổi IP nguồn thành IP của router khi đi ra |
| conntrack | Bảng router ghi nhớ từng kết nối để đổi ngược gói trả lời |
| Port forwarding | Luật cố định cho phép kết nối từ ngoài vào một máy trong nhà |

Bài trước: [← 03 · TCP và port](../03-tcp/README.md) · Bài tiếp: [05 · HTTP và TLS →](../05-http-tls/README.md)
