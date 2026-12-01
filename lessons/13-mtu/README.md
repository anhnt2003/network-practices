# 13 · MTU blackhole: request nhỏ chạy, response lớn treo

> **Phần 2 · Đào sâu qua sự cố thật.** Lab chính (`./netlab up`)
> Cần biết trước: [03 · TCP](../03-tcp/README.md), [04 · NAT](../04-nat/README.md)

Đây có lẽ là sự cố mạng "ma quái" nhất mà một dev từng gặp: API health check trả 200, trang nhỏ tải được, SSH vào được, nhưng tải file lớn hay gọi API trả JSON dài thì **treo**, không lỗi, không timeout rõ ràng.
Thủ phạm là **MTU**, kích thước gói tin lớn nhất mà một đoạn đường cho đi qua, cộng với một firewall chặn đúng loại ICMP cần thiết để hai đầu tự phát hiện điều đó.

**Sau bài này bạn trả lời được:**
- MTU và MSS là gì? Vì sao gói nhỏ đi được mà gói lớn thì không?
- Path MTU Discovery hoạt động thế nào, và vì sao chặn "toàn bộ ICMP cho an toàn" lại làm hỏng nó?
- MSS clamping sửa vấn đề này ra sao? Ở đâu ngoài đời bạn gặp MTU nhỏ (VPN, Kubernetes overlay, cloud)?

## Câu chuyện thật

- **AWS EC2:** trong VPC, mọi instance thế hệ hiện tại hỗ trợ jumbo frame **9001** byte. Nhưng traffic qua internet gateway, VPN, hay giữa các Region (không qua transit gateway) bị giới hạn **1500**. AWS viết: *"If packets are over their MTU limit, they are fragmented, or they are dropped if the `Don't Fragment` flag is set"*. Path MTU Discovery dùng ICMP *"Fragmentation Needed"* (type 3, code 4), và **network ACL chặn ICMP sẽ làm hỏng PMTUD** dù security group cho phép. ([AWS EC2 MTU][aws-mtu])
- **Kubernetes overlay:** VXLAN bọc thêm **50 byte** quanh mỗi gói (IPv4), nên mạng 1500 chỉ còn 1450 cho pod. WireGuard tốn 60 byte, IP-in-IP 20 byte. Calico tự dò MTU; Flannel đặt MTU thiết bị VXLAN = MTU card trừ 50. Cấu hình sai một con số là có đúng triệu chứng của bài này. ([Calico MTU][calico], [Flannel][flannel])
- **Cloudflare (2015):** gọi đây là *"ICMP black hole: a situation when a router drops packets but for some reason can't deliver relevant ICMP messages"*. Ở Cloudflare, ECMP băm TCP theo 4-tuple nhưng băm ICMP chỉ theo cặp IP, nên gói "Packet Too Big" có thể tới **nhầm máy chủ**, và người dùng IPv6 qua tunnel bị ảnh hưởng. Giải pháp của họ là một daemon phát lại ICMP này tới mọi máy chủ. ([Cloudflare][cf])

## Đoán trước

Router giữa bạn và shop có một chân chỉ cho gói tối đa **1400** byte, như một đường hầm VPN. lb vẫn nghĩ đường đi là 1500.

1. `curl http://shop.lab/` (133 byte) có chạy không? `curl http://shop.lab/big.bin` (300 KB) thì sao?
2. Nếu router được phép báo lại cho lb "gói to quá, tối đa 1400 thôi", chuyện gì xảy ra?

## Ý chính

- **MTU** (Maximum Transmission Unit): gói IP lớn nhất được phép đi trên một đường truyền. Ethernet thường là 1500 byte.
- **MSS** (Maximum Segment Size): phần dữ liệu TCP lớn nhất trong một gói = MTU - 20 (IP header) - 20 (TCP header). Với 1500 là 1460. Mỗi bên báo MSS của mình trong gói `SYN` (bài 03: `options [mss 1460, ...]`).
- TCP trên Linux đặt cờ **DF** (Don't Fragment) cho mọi gói: router **không** được cắt nhỏ, gặp đường hẹp hơn thì phải vứt gói và gửi ICMP *"Fragmentation Needed, MTU = 1400"* về cho người gửi.
- Người gửi nhận ICMP đó, nhớ "đường tới IP này chỉ 1400", rồi gửi gói nhỏ hơn. Đó là **Path MTU Discovery** (PMTUD).

Vấn đề: rất nhiều firewall, ACL, security group **chặn ICMP** vì "ping là nguy hiểm". Khi đó gói lớn bị vứt **trong im lặng**, người gửi không biết vì sao, cứ gửi lại đúng gói đó... Đó là **blackhole**.
Gói nhỏ (bắt tay TCP, request ngắn, response ngắn) vẫn lọt, nên mọi kiểm tra đơn giản đều xanh.

<!-- FIGURE: mtu-blackhole
Người đọc: dev đã học bài 03-04. Chế độ explainer.
Câu bước 1: Người đọc THẤY cùng một đường client - router (chân lan MTU 1400) - lb: gói 1500 byte của lb tới router thì bị vứt; nếu ICMP "fragmentation needed" về được lb thì lb nhớ mtu 1400 và gửi gói nhỏ (PMTUD chạy, file 300 KB tải xong); nếu firewall chặn ICMP thì lb cứ gửi lại cùng gói to (0.2s, 0.4s, 0.8s, 1.7s), curl nhận 0 byte; MSS clamping sửa SYN từ mss 1460 thành 1360 để gói chưa bao giờ to quá.
Dữ kiện thật: client eth0 mtu 1500; router chân lan 10.10.1.1 đặt mtu 1400; iptables OUTPUT DROP icmptype 3 code 4 đếm 17 gói; curl big.bin "000 0B 8.006841s" khi blackhole, "200 300000B" khi bình thường/clamp; trang nhỏ "200 133B" vẫn chạy; lb sau PMTUD: "203.0.113.10 dev eth1 ... cache expires 599sec mtu 1400"; tcpdump trên router: gói to của lb gửi lại lúc 25.47, 25.68, 26.09, 26.92, 28.58; MSS clamp: SYN tới lb "options [mss 1360", SYN-ACK của lb "mss 1460".
Loại hình gợi ý: before/after (06-before-after) ba làn: PMTUD chạy / blackhole / MSS clamp, mỗi làn client-router-lb với gói to và ICMP.
-->
<picture>
  <source media="(prefers-color-scheme: dark)" srcset="figures/mtu-blackhole-dark.png">
  <img src="figures/mtu-blackhole-light.png" alt="Ba trường hợp: PMTUD chạy nhờ ICMP; ICMP bị chặn nên gói to bị vứt mãi; MSS clamping hạ MSS trong SYN nên gói không bao giờ quá to" width="666">
</picture>

## Thực hành

### Bước 1: mọi thứ bình thường

```bash
./netlab sh client
ip link show eth0 | head -1
curl -s -o /dev/null -w "%{http_code} %{size_download}B %{time_total}s\n" http://shop.lab/big.bin
```

```
2: eth0@if675: <BROADCAST,MULTICAST,UP,LOWER_UP> mtu 1500 qdisc noqueue state UP ...
200 300000B 0.000653s
```

### Bước 2: thu hẹp một đoạn đường, chặn ICMP

Trong router, đặt chân lan xuống 1400 (giống một đường hầm VPN), và chặn ICMP "fragmentation needed" mà router sẽ gửi đi:

```bash
./netlab sh router
ip link set $(iface-of 10.10.1.1) mtu 1400
iptables -A OUTPUT -p icmp --icmp-type fragmentation-needed -j DROP
```

(`iface-of` là lệnh nhỏ của lab, in tên card mạng đang giữ một IP: tên `eth0`/`eth1` có thể đổi mỗi lần dựng lab.)

> **Quan trọng:** phải chặn ICMP **trước** lần tải đầu tiên. Nếu PMTUD đã kịp chạy một lần, lb nhớ "đường này 1400" trong 10 phút và bạn sẽ không thấy blackhole. Lỡ rồi thì `./netlab reset` và làm lại bước 2.

Trong client:

```bash
curl -s -o /dev/null -m8 -w "big:   %{http_code} %{size_download}B %{time_total}s\n" http://shop.lab/big.bin
curl -s -o /dev/null -m5 -w "small: %{http_code} %{size_download}B\n" http://shop.lab/
```

```
big:   000 0B 8.006841s
small: 200 133B
```

Trang nhỏ chạy. File lớn: kết nối mở được, request gửi được, rồi **không nhận được byte nào** cho tới khi curl bỏ cuộc.

### Bước 3: nhìn gói bị vứt

Trên router, bắt các gói lb gửi về **lớn hơn 1400 byte**:

```bash
tcpdump -l -i any -nn 'tcp src port 80 and greater 1400'
```

Client chạy lại `curl -s -o /dev/null -m3 http://shop.lab/big.bin`. Rút gọn còn thời gian:

```
08:56:25.469413 eth0 In IP 203.0.113.80.80 > 203.0.113.10.52010: ...
08:56:25.680476 eth0 In IP 203.0.113.80.80 > 203.0.113.10.52010: ...
08:56:26.088463 eth0 In IP 203.0.113.80.80 > 203.0.113.10.52010: ...
08:56:26.919793 eth0 In IP 203.0.113.80.80 > 203.0.113.10.52010: ...
08:56:28.584679 eth0 In IP 203.0.113.80.80 > 203.0.113.10.52010: ...
```

Gói to tới router (`In`) nhưng không bao giờ đi ra phía client. lb gửi lại sau 0,2 → 0,4 → 0,8 → 1,7 giây: thời gian chờ **nhân đôi** mỗi lần. Đây là retransmission timeout của TCP, và lb không hề biết vì sao gói mất. Bằng chứng duy nhất:

```bash
iptables -L OUTPUT -n -v | tail -1
```

```
   17  9792 DROP       icmp --  *      *       0.0.0.0/0            0.0.0.0/0            icmptype 3 code 4
```

17 lần router cố báo "gói to quá", và 17 lần bị chính firewall của nó chặn.

### Bước 4: để PMTUD làm việc

Gỡ luật chặn ICMP (vẫn giữ MTU 1400):

```bash
iptables -D OUTPUT -p icmp --icmp-type fragmentation-needed -j DROP
```

Client tải lại: `200 300000B`. Xem lb đã học được gì:

```bash
./netlab sh lb
ip route get 203.0.113.10
```

```
203.0.113.10 dev eth1 src 203.0.113.80 uid 0
    cache expires 599sec mtu 1400
```

`mtu 1400`, nhớ trong 600 giây. lb đã nhận ICMP và tự gửi gói nhỏ hơn. Đây là lý do bạn **không bao giờ** nên chặn ICMP type 3 (Destination Unreachable).

### Bước 5: MSS clamping, cách các router và cloud tự vệ

Nhiều khi bạn không kiểm soát được firewall ở giữa. Cách phổ biến: router ở chỗ đường hẹp **sửa MSS trong gói SYN** để hai đầu không bao giờ gửi gói quá to.
`./netlab reset`, lặp lại bước 2 (MTU 1400 + chặn ICMP), rồi thêm trên router:

```bash
iptables -t mangle -A FORWARD -p tcp --tcp-flags SYN,RST SYN -j TCPMSS --clamp-mss-to-pmtu
```

Client tải lại: `200 300000B`, dù ICMP **vẫn bị chặn**. Bắt gói SYN trên lb để thấy vì sao:

```bash
tcpdump -l -i any -nn 'tcp port 80 and tcp[tcpflags] & tcp-syn != 0'
```

```
IP 203.0.113.10.56598 > 203.0.113.80.80: Flags [S], seq 575716315, win 64240, options [mss 1360, ...
IP 203.0.113.80.80 > 203.0.113.10.56598: Flags [S.], seq 3672560208, ack 575716316, win 65160, options [mss 1460, ...
```

Client gửi `mss 1460`, router sửa thành `mss 1360` (1400 - 40) trên đường đi. lb tin client, nên không bao giờ gửi đoạn dữ liệu lớn hơn 1360. AWS NAT Gateway, router gia đình chạy PPPoE, và hầu hết VPN đều làm việc này.

Dọn dẹp: `./netlab reset`.

## Phá thử

- Đặt MTU của **client** xuống 1400 thay vì router (`ip link set eth0 mtu 1400` trong client, bỏ mọi luật khác). Có treo không? Xem MSS trong SYN của client. Vì sao sửa ở đầu này lại giải quyết được cho cả hai chiều?
- Thay vì 1400, thử 1280 rồi 576. Trang nhỏ còn chạy không? `ping -s 1372 -M do 203.0.113.80` từ client cho biết gì? (`-M do` = đặt cờ DF, `-s` = kích thước dữ liệu.)

## Áp vào hệ thống của bạn

- **Không chặn ICMP type 3** (IPv4) và **type 2** (IPv6 "Packet Too Big") ở security group, network ACL, firewall. Chặn ping (type 8) nếu muốn, nhưng không chặn những loại này.
- Kubernetes: biết overlay của cluster (VXLAN, IP-in-IP, WireGuard) và MTU của pod. Triệu chứng kinh điển: pod gọi ra ngoài qua VPN thì request nhỏ chạy, response lớn treo.
- Cloud: instance có MTU 9001 nói chuyện với Internet hay VPN (1500) dựa hoàn toàn vào PMTUD. Đọc trang MTU của nhà cung cấp.
- Debug: `ping -M do -s <kích thước>` để dò MTU của đường đi, `tcpdump` xem MSS trong SYN, và đếm gói bị gửi lại.

## Tự kiểm tra

<details><summary>1. Vì sao bắt tay TCP và trang nhỏ vẫn chạy khi có MTU blackhole?</summary>

Gói SYN, ACK, request ngắn và response ngắn đều nhỏ hơn 1400 byte nên lọt qua. Chỉ khi một bên gửi đoạn dữ liệu đầy cỡ (1460 byte + header) thì gói mới vượt MTU và bị vứt.
</details>

<details><summary>2. Pod Kubernetes dùng VXLAN trên mạng 1500 nhưng MTU của pod để 1500. Chuyện gì xảy ra?</summary>

Gói đầy cỡ của pod cộng 50 byte VXLAN thành 1550 byte, vượt MTU 1500 của card thật. Gói to bị vứt (hoặc phải phân mảnh nếu không có DF). Nếu ICMP không về được tới đúng pod, đó là blackhole: request nhỏ chạy, response lớn treo. MTU của pod phải là 1450.
</details>

<details><summary>3. MSS clamping khác PMTUD thế nào? Có nhược điểm gì?</summary>

PMTUD: người gửi phát hiện sau khi đã gửi gói to, nhờ ICMP. MSS clamping: router sửa trước, ngay trong SYN, nên không cần ICMP. Nhược điểm: chỉ áp dụng cho TCP (UDP, QUIC thì không), và router phải thấy được gói SYN.
</details>

<details><summary>4. Bằng lời của bạn: MTU blackhole là gì?</summary>

Là khi có một đoạn đường hẹp hơn kích thước gói mà người gửi đang dùng, gói to bị vứt, còn thông báo "gói to quá" (ICMP) bị chặn trên đường về. Người gửi không bao giờ biết nên cứ gửi lại gói to: kết nối không lỗi, chỉ treo.
</details>

## Thuật ngữ

| Thuật ngữ | Nghĩa trong bài này |
|---|---|
| MTU | Kích thước gói IP lớn nhất một đường truyền cho đi qua |
| MSS | Phần dữ liệu TCP lớn nhất trong một gói, báo trong SYN |
| DF (Don't Fragment) | Cờ cấm router cắt nhỏ gói |
| PMTUD | Path MTU Discovery: dò MTU của cả đường đi nhờ ICMP |
| ICMP type 3 code 4 | "Fragmentation Needed": gói to quá, kèm MTU cho phép |
| Blackhole | Gói bị vứt mà người gửi không nhận được thông báo nào |
| MSS clamping | Router sửa MSS trong SYN để gói không bao giờ quá to |
| Overlay (VXLAN...) | Mạng ảo bọc gói trong gói khác, tốn thêm byte header |

## Nguồn

- [aws-mtu]: AWS, *Network maximum transmission unit (MTU) for your EC2 instance*. https://docs.aws.amazon.com/AWSEC2/latest/UserGuide/network_mtu.html
- [calico]: Tigera, *Configure MTU to maximize network performance* (Calico). https://docs.tigera.io/calico/latest/networking/configuring/mtu
- [flannel]: flannel-io, `pkg/backend/vxlan/device.go`. https://github.com/flannel-io/flannel/blob/master/pkg/backend/vxlan/device.go
- [cf]: Cloudflare, *Path MTU discovery in practice* (2015). https://blog.cloudflare.com/path-mtu-discovery-in-practice/

[aws-mtu]: https://docs.aws.amazon.com/AWSEC2/latest/UserGuide/network_mtu.html
[calico]: https://docs.tigera.io/calico/latest/networking/configuring/mtu
[flannel]: https://github.com/flannel-io/flannel/blob/master/pkg/backend/vxlan/device.go
[cf]: https://blog.cloudflare.com/path-mtu-discovery-in-practice/

Bài trước: [← 12 · Timeout và retry](../12-timeout-retry/README.md) · Bài tiếp: [14 · Chứng chỉ trong đời thực →](../14-chung-chi/README.md)
