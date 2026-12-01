# 01 · IP, subnet, gateway: "Gói tin này gửi cho ai?"

> Chặng ① trên [bản đồ](../00-ban-do/README.md): `client` → `router`

Trước khi hỏi DNS, trước khi bắt tay TCP, máy bạn phải trả lời một câu rất cơ bản cho **mọi** gói tin:
*gửi thẳng cho người nhận, hay gửi cho router nhờ chuyển?*
Câu trả lời nằm trong ba con số: IP của mình, subnet mask, và gateway.

**Sau bài này bạn trả lời được:**
- `10.10.1.10/24` nghĩa là gì, và `/24` dùng để làm gì?
- Vì sao máy bạn nói chuyện thẳng được với `10.10.1.1` nhưng phải nhờ router để tới `203.0.113.80`?
- "Network unreachable" và "timeout" khác nhau thế nào?

## Đoán trước

Máy `client` có IP `10.10.1.10/24` và gateway `10.10.1.1`.
Với mỗi địa chỉ dưới đây, client **gửi thẳng** hay **gửi qua router**?

| Đích | Bạn đoán |
|---|---|
| `10.10.1.1` | ? |
| `10.10.1.200` | ? |
| `10.10.2.5` | ? |
| `203.0.113.80` | ? |

Giữ câu trả lời, phần thực hành sẽ cho máy tự trả lời để bạn so.

## Ý chính

### IP và subnet: địa chỉ nhà và tên khu phố

Một địa chỉ IPv4 là 4 số (mỗi số 0-255, tức 1 byte). Phần `/24` nói **bao nhiêu bit đầu là "tên khu phố"** (network), phần còn lại là "số nhà" (host).

`/24` = 24 bit = 3 số đầu. Vậy `10.10.1.10/24` nghĩa là: *khu phố `10.10.1`, nhà số `10`*.
Mọi máy có 3 số đầu là `10.10.1` đều là **hàng xóm**: nói chuyện trực tiếp được, không cần ai chuyển.

<!-- FIGURE: ip-va-subnet
Người đọc: dev, chưa hiểu subnet. Chế độ explainer.
Câu bước 1: Người đọc THẤY 10.10.1.10/24 tách thành 3 ô "khu phố" (10.10.1) và 1 ô "số nhà" (10), và 10.10.1.1 cùng khu phố còn 203.0.113.80 thì khác.
Loại hình gợi ý: byte cells (03-byte-cells), 4 ô một hàng, /24 là span phủ 3 ô đầu; dưới đó 2 hàng so sánh: 10.10.1.1 (3 ô đầu trùng -> hàng xóm) và 203.0.113.80 (khác -> phải nhờ router).
-->
<picture>
  <source media="(prefers-color-scheme: dark)" srcset="figures/ip-va-subnet-dark.png">
  <img src="figures/ip-va-subnet-light.png" alt="10.10.1.10/24: ba ô đầu là phần mạng, ô cuối là phần máy; so sánh với 10.10.1.1 và 203.0.113.80" width="666">
</picture>

Trong thực tế mask không phải lúc nào cũng tròn 8 bit (`/20`, `/26`...), nhưng ý tưởng giữ nguyên: so **N bit đầu**.

### Gateway: bưu cục của khu phố

Gửi cho hàng xóm thì tự đi bộ sang. Gửi đi khu phố khác thì đưa cho **bưu cục**, bưu cục lo phần còn lại.
Bưu cục đó là **default gateway**, chính là router.

Máy quyết định bằng **bảng định tuyến** (routing table): tìm dòng khớp nhất với IP đích, rồi làm theo dòng đó.

<!-- FIGURE: gui-cho-ai
Người đọc: dev. Chế độ explainer.
Câu bước 1: Người đọc THẤY kernel tra bảng route 2 dòng cho 2 đích thật: 10.10.1.1 khớp dòng 10.10.1.0/24 -> gửi thẳng qua eth0; 203.0.113.80 chỉ khớp default -> gửi cho 10.10.1.1.
Dữ kiện thật: output `ip route` (2 dòng: "default via 10.10.1.1 dev eth0", "10.10.1.0/24 dev eth0 proto kernel scope link src 10.10.1.10"); `ip route get 10.10.1.1` -> "10.10.1.1 dev eth0 src 10.10.1.10"; `ip route get 203.0.113.80` -> "203.0.113.80 via 10.10.1.1 dev eth0 src 10.10.1.10".
Loại hình gợi ý: code block bảng route + 2 câu hỏi/2 đường đi (decision), hoặc explained flow.
-->
<picture>
  <source media="(prefers-color-scheme: dark)" srcset="figures/gui-cho-ai-dark.png">
  <img src="figures/gui-cho-ai-light.png" alt="Bảng định tuyến của client: đích cùng mạng gửi thẳng, đích khác mạng gửi cho gateway 10.10.1.1" width="666">
</picture>

Router cũng chỉ là một máy có bảng định tuyến, nhưng có **hai chân** (hai card mạng) cắm vào hai mạng, và được bật chế độ chuyển gói (`ip_forward=1`).

## Thực hành

Mở shell trong client:

```bash
./netlab sh client
```

### Bước 1: máy biết gì về chính nó?

```bash
ip -br addr
```

```
lo               UNKNOWN        127.0.0.1/8 ::1/128
eth0@if233       UP             10.10.1.10/24
```

`eth0` là card mạng duy nhất (con số sau `@if` khác nhau trên mỗi máy, bỏ qua). IP `10.10.1.10`, mask `/24`.

### Bước 2: bảng định tuyến

```bash
ip route
```

```
default via 10.10.1.1 dev eth0
10.10.1.0/24 dev eth0 proto kernel scope link src 10.10.1.10
```

Đọc từng dòng:
- `10.10.1.0/24 dev eth0`: đích thuộc khu phố `10.10.1.x`? Gửi **thẳng** ra `eth0`.
- `default via 10.10.1.1`: mọi đích khác? Gửi cho **`10.10.1.1`** (gateway).

`ip route` in dòng `default` lên đầu, nhưng kernel **không** đọc từ trên xuống. Nó chọn dòng **cụ thể nhất** khớp với đích (mask dài nhất). `default` nghĩa là `0.0.0.0/0`: khớp mọi đích nhưng kém cụ thể nhất, nên chỉ được dùng khi không còn dòng nào khác khớp.

### Bước 3: hỏi kernel "gửi cái này đi đâu?"

Giờ kiểm tra bảng "Đoán trước" của bạn. `ip route get` cho kernel trả lời thay bạn:

```bash
ip route get 10.10.1.1
ip route get 203.0.113.80
```

```
10.10.1.1 dev eth0 src 10.10.1.10 uid 0
    cache
203.0.113.80 via 10.10.1.1 dev eth0 src 10.10.1.10 uid 0
    cache
```

Câu trả lời thứ hai có chữ `via 10.10.1.1`: **gửi qua router**. Câu đầu không có `via`: gửi thẳng. (`uid 0` và `cache` là chi tiết phụ, bỏ qua.)
Tự chạy tiếp với `10.10.1.200` và `10.10.2.5`. Khớp với bạn đoán không?

<details><summary>Đáp án bảng "Đoán trước"</summary>

| Đích | Kết quả | Vì sao |
|---|---|---|
| `10.10.1.1` | gửi thẳng | cùng `10.10.1.x` |
| `10.10.1.200` | gửi thẳng | cùng `10.10.1.x` (dù chưa có máy nào ở đó) |
| `10.10.2.5` | qua router | số thứ 3 khác: khu phố khác, dù "trông gần" |
| `203.0.113.80` | qua router | khác hẳn |

`10.10.2.5` là cái bẫy: con người thấy nó "gần" `10.10.1.10`, nhưng máy chỉ so 24 bit đầu, khác một bit cũng là khác mạng.
</details>

### Bước 4: "gửi thẳng" thật ra là gửi cho địa chỉ MAC

Trong cùng mạng, gói tin được gửi tới **địa chỉ MAC** (địa chỉ phần cứng của card mạng), không phải IP.
Máy hỏi cả mạng "ai là `10.10.1.1`?" bằng giao thức **ARP**, rồi nhớ câu trả lời:

```bash
ping -c 2 10.10.1.1
ip neigh
```

```
10.10.1.1 dev eth0 lladdr 06:07:10:56:c7:68 DELAY
```

`lladdr` là MAC của router (giá trị trên máy bạn sẽ khác).
Để ý: kể cả khi gửi tới `203.0.113.80`, gói tin vẫn được gửi tới **MAC của router**, chỉ có IP đích là `203.0.113.80`.
IP nói "đích cuối cùng là ai", MAC nói "chặng kế tiếp là ai".

### Bước 5: đếm số router trên đường đi

```bash
traceroute -n 203.0.113.80
```

```
traceroute to 203.0.113.80 (203.0.113.80), 30 hops max, 46 byte packets
 1  10.10.1.1  0.008 ms  0.002 ms  0.002 ms
 2  203.0.113.80  0.001 ms  0.003 ms  0.002 ms
```

Hai chặng: router, rồi tới đích. Thêm một bằng chứng nữa:

```bash
ping -c 3 203.0.113.80
```

```
64 bytes from 203.0.113.80: icmp_seq=1 ttl=63 time=0.112 ms
```

`ttl=63`. Linux gửi gói với TTL = 64, **mỗi router trừ đi 1** trước khi chuyển tiếp. 64 - 63 = 1 router ở giữa.
(TTL tồn tại để gói tin đi lạc vòng vòng không sống mãi: về 0 là bị huỷ. `traceroute` lợi dụng chính điều này.)

## Phá thử

**Dự đoán trước:** nếu xoá dòng `default`, chuyện gì xảy ra khi ping `10.10.1.1`? Còn ping `203.0.113.80`?

```bash
ip route del default
ping -c 1 10.10.1.1
ping -c 1 203.0.113.80
```

<details><summary>Kết quả</summary>

```
ping: connect: Network unreachable
```

Ping router vẫn được (dòng `10.10.1.0/24` vẫn còn). Ping `203.0.113.80` lỗi **ngay lập tức**: kernel không tìm thấy dòng nào khớp nên từ chối gửi luôn, gói tin không hề rời máy.
"Network unreachable" ngay lập tức = vấn đề **bảng định tuyến trên chính máy bạn**. Khác hẳn timeout (gói đã đi nhưng không ai trả lời), bài 03 sẽ thấy.
</details>

Sửa lại:

```bash
ip route add default via 10.10.1.1
```

Thử thêm: từ client gọi thẳng vào máy chủ ứng dụng `curl -m3 http://10.20.0.11`. Được không? Vì sao? (Gợi ý: router có route tới `10.20.0.0/24` không? Xem `./netlab sh router` rồi `ip route`.)

## Ngoài đời

Router nhà bạn có một dòng `default` và thế là đủ. Router của nhà mạng thì **không có** "default" nào: nó phải biết đường tới từng dải IP trên Internet, và học những đường đó qua giao thức **BGP**. Khi một công ty ngừng quảng bá dải IP của mình qua BGP, dải đó biến mất khỏi bảng định tuyến của cả thế giới. Đó chính là chuyện đã xảy ra với Facebook ngày 4/10/2021. Tái hiện trong [bài 08](../08-bgp-facebook/README.md).

## Tự kiểm tra

<details><summary>1. Máy A <code>192.168.1.20/24</code> và máy B <code>192.168.2.20/24</code> cắm chung một switch. Ping nhau được không?</summary>

Không trực tiếp. A thấy B khác mạng (`192.168.1` ≠ `192.168.2`) nên gửi cho gateway. Cắm chung dây không đủ: hai máy phải **nghĩ** mình cùng mạng.
</details>

<details><summary>2. Gói tin từ client tới <code>203.0.113.80</code>: IP đích và MAC đích là gì khi nó rời client?</summary>

IP đích `203.0.113.80` (đích cuối), MAC đích là MAC của router `10.10.1.1` (chặng kế tiếp).
</details>

<details><summary>3. Ping ra ngoài thấy <code>ttl=57</code>. Đi qua bao nhiêu router?</summary>

Nếu máy đích là Linux (TTL gốc 64): 64 - 57 = 7 router. (Windows dùng 128, một số thiết bị dùng 255, nên đây là ước lượng.)
</details>

<details><summary>4. Bằng lời của bạn: default gateway dùng để làm gì?</summary>

Là nơi máy gửi mọi gói tin có đích không thuộc mạng của mình. Không có nó, máy chỉ nói chuyện được với hàng xóm cùng subnet.
</details>

## Thuật ngữ

| Thuật ngữ | Nghĩa trong bài này |
|---|---|
| IP address | Địa chỉ của máy trong mạng, vd `10.10.1.10` |
| Subnet mask, `/24` | Bao nhiêu bit đầu của IP là phần "mạng" |
| Default gateway | Router nhận mọi gói tin đi ra ngoài mạng |
| Routing table | Bảng "đích nào thì gửi cho ai", xem bằng `ip route` |
| MAC address | Địa chỉ phần cứng, dùng để giao gói trong cùng một mạng |
| ARP | Hỏi "IP này là MAC nào?" trong cùng mạng |
| TTL | Số chặng còn được đi, mỗi router trừ 1 |

Bài trước: [← 00 · Bản đồ](../00-ban-do/README.md) · Bài tiếp: [02 · DNS →](../02-dns/README.md)
