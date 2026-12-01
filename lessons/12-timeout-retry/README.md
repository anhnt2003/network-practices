# 12 · Timeout và retry: khi "thử lại cho chắc" làm sập cả hệ thống

> **Phần 2 · Đào sâu qua sự cố thật.** Lab chính (`./netlab up`)
> Cần biết trước: [06 · Load balancer](../06-load-balancer/README.md), [11 · Keep-alive](../11-keep-alive/README.md)

Ở bài 07 bạn đã thấy "timeout" là triệu chứng của mạng. Bài này nhìn timeout từ phía **code**: mỗi HTTP client đều có timeout và thường có retry. Riêng lẻ thì đó là thói quen tốt.
Nhưng khi hàng nghìn client cùng retry vào một hệ thống đang quá tải, chúng tạo ra một trạng thái kỳ lạ: **nguyên nhân ban đầu đã hết mà hệ thống vẫn không tự hồi phục.** Người ta gọi đó là *metastable failure*.

**Sau bài này bạn trả lời được:**
- Khi client timeout, server có dừng làm việc không? "Công cốc" (wasted work) là gì?
- Vì sao retry có thể giữ hệ thống sập mãi sau khi đợt tăng tải đã qua?
- Backoff, jitter, retry budget và load shedding, mỗi cái giải quyết phần nào?

## Câu chuyện thật

- **AWS Builders' Library** (*Timeouts, retries, and backoff with jitter*) gọi retry là *"selfish"*. Retry có thể *"delay recovery by keeping the load high long after the original issue is resolved"*. Một ví dụ trong bài: nếu mỗi tầng trong 5 tầng tự retry 3 lần, tải ở tầng database có thể tăng *"243x, making it unlikely to ever recover."* (3⁵ = 243.) Lời khuyên: retry ở **một** chỗ trong stack, giới hạn retry bằng token bucket, exponential backoff có trần **cộng jitter**, và chỉ retry API có idempotency. ([Builders' Library][bl])
- **AWS us-east-1, 7/12/2021:** một hoạt động tự động scale trong mạng nội bộ AWS gây ra *"a large surge of connection activity that overwhelmed the networking devices"*. Latency và lỗi tăng lên, kéo theo *"even more connection attempts and retries"*. Các client này có cơ chế backoff đã được test, nhưng một lỗi tiềm ẩn đã **ngăn** chúng lùi lại: *"a latent issue prevented these clients from adequately backing off during this event"*. Mạng chỉ hồi phục hoàn toàn sau khoảng 7 giờ. ([AWS 12/2021][aws21])
- **AWS us-east-1, 10/2025** (tiếp theo [bài 09](../09-dns-aws/README.md)): khi DynamoDB hồi phục, hệ thống quản lý máy chủ vật lý của EC2 đồng loạt lập lại hàng loạt lease. Các lần thử bị timeout, và hệ thống *"had entered a state of congestive collapse"*. Kỹ sư phải chủ động **throttle** và restart. ([AWS 10/2025][aws25])
- **Facebook 2021** (bài 08): ứng dụng *"won't accept an error for an answer and start retrying, sometimes aggressively"*, nên resolver DNS toàn cầu phải gánh gấp 30 lần lượng truy vấn bình thường. ([Cloudflare][cf])

## Đoán trước

App trong lab xử lý được khoảng **26 request/giây**: 2 máy × 4 worker, mỗi request 300 ms. Client timeout sau 2 giây.
Tải đang 20 req/s, rồi tăng lên 35 req/s **trong 10 giây**, rồi trở lại 20 req/s.

1. Không retry: sau khi tải về lại 20 req/s, mất bao lâu để hết lỗi?
2. Retry 3 lần ngay lập tức: sau khi tải về lại 20 req/s thì sao?

## Ý chính

### Timeout của client không dừng được server

Client chờ 2 giây rồi bỏ đi. Nhưng request của nó vẫn nằm trong **hàng đợi** của server, và tới lượt thì server vẫn làm. Làm xong mới phát hiện người gọi đã đi mất: **công cốc**.
Khi hàng đợi dài hơn timeout của client, server dành phần lớn thời gian làm những việc không ai nhận kết quả. Năng lực có ích (goodput) tụt về gần 0, dù server bận 100%.

### Retry biến quá tải tạm thời thành quá tải vĩnh viễn

Mỗi request thất bại được gửi lại tối đa 3 lần, tức tải thật có thể tăng tới 4 lần. Hàng đợi dài hơn, nên timeout nhiều hơn, nên retry nhiều hơn... Vòng lặp tự nuôi nó.
Khi tải người dùng đã về bình thường, **lượng retry vẫn đủ giữ server quá tải**. Đó là trạng thái metastable: một trạng thái hỏng "ổn định", tự duy trì.

<!-- FIGURE: vong-retry
Người đọc: dev đã học bài 06, 11. Chế độ explainer.
Câu bước 1: Người đọc THẤY cùng một đợt tăng tải 10 giây (20 -> 35 -> 20 req/s, năng lực ~26 req/s) cho ba kết cục: không retry thì tự hồi phục sau khoảng 10 giây; retry ngay 3 lần thì tải thật gấp 4 lần và tỉ lệ OK ở 0-2% tới hết bài đo dù tải người dùng đã về 20 req/s; load shedding + retry budget thì giữ 75-80% trong đợt tăng và hồi phục ngay.
Dữ kiện thật (loadgen, cửa sổ 5 giây, tỉ lệ OK theo thời gian):
 A không retry: 100,100,100,39,2,43,100,100 (%) ở các mốc 0-5 ... 35-40s; server: nhận 475, xong 335, bỏ dở 140 (mỗi máy).
 B retry 3 ngay: 100,100,100,100,3,0,0,2 ; lần gọi thật x5.2, x4.2, x4.0, x4.0 sau giây 20; server: nhận 1320, xong 198, bỏ dở ~404.
 E shed + budget 10% + backoff: 100,100,80,75,98,100,100,100 ; lần gọi thật x1.2, x1.1; server: bỏ dở 0, tu_choi_503 67.
 Pha tải: 0-10s 20/s, 10-20s 35/s, 20-40s 20/s.
Loại hình gợi ý: curve/plot (19-curve) tỉ lệ OK theo thời gian cho ba đường A, B, E trên cùng trục, vùng 10-20s tô "đợt tăng"; hoặc causal loop (26-causal-loop) cho vòng timeout -> retry -> tải -> hàng đợi.
-->
<picture>
  <source media="(prefers-color-scheme: dark)" srcset="figures/vong-retry-dark.png">
  <img src="figures/vong-retry-light.png" alt="Tỉ lệ thành công theo thời gian với cùng một đợt tăng tải: không retry thì tự hồi phục, retry ngay thì kẹt ở 0-3%, load shedding thì giữ được và hồi phục ngay" width="666">
</picture>

## Thực hành

Hai công cụ:
- `loadgen` (trong client) tạo traffic **vòng hở** như người dùng thật: request mới cứ đến theo lịch, không chờ server rảnh.
- `/api/stats` (trên web1, web2) đếm: `nhan` (nhận), `xong` (làm xong và trả được), `bo_do` (làm xong nhưng người gọi đã bỏ đi: công cốc).

Cách đọc một dòng của `loadgen`: *yêu cầu mới* là số người dùng mới tới trong cửa sổ 5 giây; *lần gọi thật* tính cả retry; *thành công/thất bại* là số yêu cầu **kết thúc** trong cửa sổ đó (có thể được tạo từ cửa sổ trước); *tỉ lệ OK* = thành công / (thành công + thất bại).

Trước **mỗi** thí nghiệm, khởi động lại hai web để xoá hàng đợi tồn đọng (thứ này sống lâu hơn bạn nghĩ):

```bash
./netlab restart web1 && ./netlab restart web2
```

### A. Không retry

```bash
./netlab sh client
loadgen --schedule 20x10,35x10,20x20 --retries 0
```

```
   0-5  s | tải   20/s | yêu cầu mới  100 | lần gọi thật  100 (x1.0) | thành công   94 | thất bại    0 | tỉ lệ OK 100%
   5-10 s | tải   20/s | yêu cầu mới  100 | lần gọi thật  100 (x1.0) | thành công  100 | thất bại    0 | tỉ lệ OK 100%
  10-15 s | tải   35/s | yêu cầu mới  175 | lần gọi thật  175 (x1.0) | thành công  132 | thất bại    0 | tỉ lệ OK 100%
  15-20 s | tải   35/s | yêu cầu mới  175 | lần gọi thật  175 (x1.0) | thành công   60 | thất bại   94 | tỉ lệ OK  39%
  20-25 s | tải   20/s | yêu cầu mới  100 | lần gọi thật  100 (x1.0) | thành công    2 | thất bại  128 | tỉ lệ OK   2%
  25-30 s | tải   20/s | yêu cầu mới  100 | lần gọi thật  100 (x1.0) | thành công   48 | thất bại   64 | tỉ lệ OK  43%
  30-35 s | tải   20/s | yêu cầu mới  100 | lần gọi thật  100 (x1.0) | thành công  122 | thất bại    0 | tỉ lệ OK 100%
  35-40 s | tải   20/s | yêu cầu mới  100 | lần gọi thật  100 (x1.0) | thành công  100 | thất bại    0 | tỉ lệ OK 100%
```

Đọc kỹ: đợt tăng dừng ở giây 20, nhưng giây 20-25 lại là lúc **tệ nhất** (2%). Hàng đợi tích từ đợt tăng vẫn còn đó, toàn những request mà client đã bỏ.
Trên web1: `curl -s localhost:8080/api/stats`

```
{"nhan": 475, "xong": 335, "bo_do": 140, ...}
```

140 request được làm xong mà không ai nhận. Dù vậy, hệ thống **tự hồi phục** sau khoảng 10 giây.

### B. Retry 3 lần, thử lại ngay

```bash
loadgen --schedule 20x10,35x10,20x20 --retries 3
```

(Ba cửa sổ đầu giống hệt A nên được lược bớt.)

```
  15-20 s | tải   35/s | yêu cầu mới  175 | lần gọi thật  297 (x1.7) | thành công   59 | thất bại    0 | tỉ lệ OK 100%
  20-25 s | tải   20/s | yêu cầu mới  100 | lần gọi thật  518 (x5.2) | thành công    2 | thất bại   60 | tỉ lệ OK   3%
  25-30 s | tải   20/s | yêu cầu mới  100 | lần gọi thật  415 (x4.2) | thành công    0 | thất bại  144 | tỉ lệ OK   0%
  30-35 s | tải   20/s | yêu cầu mới  100 | lần gọi thật  400 (x4.0) | thành công    0 | thất bại  100 | tỉ lệ OK   0%
  35-40 s | tải   20/s | yêu cầu mới  100 | lần gọi thật  398 (x4.0) | thành công    2 | thất bại   99 | tỉ lệ OK   2%
```

Tải người dùng đã về 20 req/s từ giây 20, nhưng server nhận **400 lần gọi mỗi 5 giây**, gấp 4 lần. Tỉ lệ OK nằm ở 0-3% tới hết bài đo. Không có gì kéo nó ra khỏi trạng thái này.
`/api/stats` trên web1: `{"nhan": 1320, "xong": 198, "bo_do": 404, ...}`. Gấp đôi số việc công cốc so với việc có ích.

<details><summary>Lưu ý: ở giây 15-20, retry trông như "cứu" được (100%) so với A (39%). Vì sao đó là ảo giác?</summary>

Retry chuyển thất bại của **hiện tại** thành tải của **tương lai**. Trong 15-20s, các request được thử lại và một phần thành công, nhưng mỗi lần thử lại là thêm một chỗ trong hàng đợi. Hoá đơn tới ngay sau đó: từ giây 20, gần như không gì thành công nữa.
</details>

### C. Thêm backoff + jitter

```bash
loadgen --schedule 20x10,35x10,20x20 --retries 3 --backoff expo
```

```
  20-25 s | tải   20/s | yêu cầu mới  100 | lần gọi thật  496 (x5.0) | thành công    2 | thất bại   34 | tỉ lệ OK   6%
  25-30 s | tải   20/s | yêu cầu mới  100 | lần gọi thật  423 (x4.2) | thành công    3 | thất bại  152 | tỉ lệ OK   2%
  30-35 s | tải   20/s | yêu cầu mới  100 | lần gọi thật  393 (x3.9) | thành công    2 | thất bại  101 | tỉ lệ OK   2%
```

Gần như không đổi. Ở đây backoff chỉ chờ thêm 0-0,2 / 0-0,4 / 0-0,8 giây. Nó **giãn** retry ra theo thời gian nhưng không **bớt** retry. Backoff + jitter tránh việc mọi client cùng retry vào đúng một khoảnh khắc. Nó không giải quyết được việc tổng lượng retry vượt năng lực.

### D. Thêm retry budget

```bash
loadgen --schedule 20x10,35x10,20x20 --retries 3 --backoff expo --budget 0.1
```

`--budget 0.1`: tổng số lần thử lại không vượt 10% số yêu cầu (một token bucket đơn giản).

```
  15-20 s | tải   35/s | yêu cầu mới  175 | lần gọi thật  230 (x1.3) | thành công   61 | thất bại   52 | tỉ lệ OK  54%
  20-25 s | tải   20/s | yêu cầu mới  100 | lần gọi thật  110 (x1.1) | thành công    0 | thất bại  166 | tỉ lệ OK   0%
  25-30 s | tải   20/s | yêu cầu mới  100 | lần gọi thật  110 (x1.1) | thành công    0 | thất bại  100 | tỉ lệ OK   0%
  30-35 s | tải   20/s | yêu cầu mới  100 | lần gọi thật  110 (x1.1) | thành công    1 | thất bại   98 | tỉ lệ OK   1%
```

Khuếch đại đã bị chặn (x1.1), nhưng hệ thống **vẫn kẹt**. Vì sao? Với 22 req/s, chỉ dưới năng lực một chút, server vẫn phải làm hết hàng đợi công cốc tồn từ đợt tăng trước khi tới được request mới. Mà request mới, tới lượt thì cũng đã quá 2 giây.
Bài học: **chữa ở phía client là chưa đủ.** Server phải tự bảo vệ.

### E. Server từ chối sớm (load shedding)

Bật chế độ `shed` cho app: hàng đợi đã dài hơn số worker thì trả `503` **ngay**, thay vì nhận vào rồi bắt người gọi chờ:

```bash
./netlab restart web1 && ./netlab restart web2
./netlab sh web1   # rồi: app-mode shed   (làm tương tự với web2)
```

Trong client:

```bash
loadgen --schedule 20x10,35x10,20x20 --retries 3 --backoff expo --budget 0.1
```

```
   0-5  s | tải   20/s | yêu cầu mới  100 | lần gọi thật  100 (x1.0) | thành công   94 | thất bại    0 | tỉ lệ OK 100%
   5-10 s | tải   20/s | yêu cầu mới  100 | lần gọi thật  100 (x1.0) | thành công  100 | thất bại    0 | tỉ lệ OK 100%
  10-15 s | tải   35/s | yêu cầu mới  175 | lần gọi thật  213 (x1.2) | thành công  131 | thất bại   33 | tỉ lệ OK  80%
  15-20 s | tải   35/s | yêu cầu mới  175 | lần gọi thật  192 (x1.1) | thành công  132 | thất bại   43 | tỉ lệ OK  75%
  20-25 s | tải   20/s | yêu cầu mới  100 | lần gọi thật  101 (x1.0) | thành công  109 | thất bại    2 | tỉ lệ OK  98%
  25-30 s | tải   20/s | yêu cầu mới  100 | lần gọi thật  100 (x1.0) | thành công  100 | thất bại    0 | tỉ lệ OK 100%
  30-35 s | tải   20/s | yêu cầu mới  100 | lần gọi thật  100 (x1.0) | thành công  100 | thất bại    0 | tỉ lệ OK 100%
  35-40 s | tải   20/s | yêu cầu mới  100 | lần gọi thật  100 (x1.0) | thành công  100 | thất bại    0 | tỉ lệ OK 100%
```

`/api/stats` trên web1: `{"nhan": 503, "xong": 436, "bo_do": 0, ..., "tu_choi_503": 67}`.
**Không** còn việc công cốc. Server từ chối nhanh phần vượt năng lực, nên phần nó nhận đều được phục vụ kịp. Trong đợt tăng vẫn giữ được 75-80%, và hồi phục **ngay lập tức**.

Dọn dẹp: `app-mode ok` trên web1, web2 (hoặc `./netlab reset`).

## Phá thử

- **Một backend hỏng trong số N:** `app-mode error` chỉ trên web2. Gọi `curl -s -o /dev/null -w "%{http_code} %header{x-served-by}\n" --cacert /pki/ca.crt https://shop.lab/api/` vài lần. lb có loại web2 ra không? (Gợi ý: mặc định nginx chỉ coi lỗi kết nối và timeout là "hỏng". Một backend trả 500 rất nhanh vẫn được coi là "khoẻ". Với thuật toán kiểu "ít kết nối nhất", nó còn hút **nhiều** traffic hơn, vì trả lời nhanh nên luôn rảnh.)
- **Timeout xếp tầng:** client timeout 2 giây, nhưng lb chờ backend tới 60 giây (`proxy_read_timeout` mặc định). Dùng `app-mode slow` và `curl -m 2 .../api/slow` để thấy request vẫn chạy trên server sau khi client đã bỏ đi. Timeout của tầng sau nên **ngắn hơn** tầng trước (deadline propagation).
- Thử `--timeout 0.5` ở kịch bản A. Timeout quá ngắn có làm tình hình tốt hơn không?

## Áp vào hệ thống của bạn

- **Retry ở một tầng duy nhất.** Nếu gateway, service A và SDK gọi service B đều retry 3 lần, một lỗi ở B thành 27 lần gọi.
- **Retry budget/token bucket** trong mọi client tự viết. Nhiều thư viện có sẵn (gRPC retry throttling, Envoy retry budget, Finagle...).
- **Exponential backoff có trần + jitter**, để client không đồng loạt quay lại cùng lúc khi dependency vừa hồi phục, như EC2 ở AWS 2025.
- **Server tự bảo vệ:** hàng đợi có giới hạn, từ chối nhanh (`503`, `429` kèm `Retry-After`), bỏ request đã quá deadline của người gọi thay vì vẫn làm.
- **Timeout có chủ đích:** chọn theo percentile latency của tầng dưới (Builders' Library gợi ý kiểu p99.9), và giảm dần theo chiều sâu của call chain.

## Tự kiểm tra

<details><summary>1. Vì sao trong kịch bản A, giây 20-25 lại tệ hơn giây 15-20, dù tải đã giảm?</summary>

Vì hàng đợi tích lại từ đợt tăng vẫn còn. Request mới phải xếp sau hàng trăm request cũ, mà phần lớn request cũ là công cốc (client đã timeout), nên request mới cũng quá hạn trước khi tới lượt.
</details>

<details><summary>2. Backoff + jitter giải quyết vấn đề gì, và không giải quyết vấn đề gì?</summary>

Giải quyết: retry đồng loạt cùng một khoảnh khắc (thundering herd). Không giải quyết: tổng lượng retry. Với 3 retry, tải vẫn có thể gấp 4 lần, chỉ là rải đều hơn.
</details>

<details><summary>3. Vì sao trả 503 ngay lại giúp nhiều người dùng thành công hơn so với "cố nhận hết"?</summary>

Nhận hết thì hàng đợi dài hơn timeout, nên phần lớn công sức thành công cốc và gần như không ai thành công. Từ chối phần vượt năng lực thì phần được nhận đều xong trong hạn: một phần người dùng thất bại nhanh, thay vì gần như tất cả thất bại chậm.
</details>

<details><summary>4. Bằng lời của bạn: metastable failure là gì?</summary>

Là trạng thái hỏng tự duy trì: một cú hích tạm thời (đợt tăng tải, dependency chập chờn) đẩy hệ thống vào trạng thái mà chính phản ứng của hệ thống (retry, hàng đợi, công cốc) giữ nó ở đó, kể cả khi cú hích ban đầu đã hết.
</details>

## Thuật ngữ

| Thuật ngữ | Nghĩa trong bài này |
|---|---|
| Open-loop load | Tải mà người dùng mới cứ đến, không chờ server rảnh |
| Goodput | Phần việc làm xong mà người gọi nhận được |
| Wasted work (công cốc) | Server làm xong nhưng người gọi đã bỏ đi |
| Retry amplification | Retry làm số lần gọi thật lớn hơn số yêu cầu |
| Backoff + jitter | Chờ tăng dần, cộng ngẫu nhiên, trước khi thử lại |
| Retry budget | Giới hạn tổng số retry theo tỉ lệ số request |
| Load shedding | Server chủ động từ chối nhanh phần vượt năng lực |
| Metastable failure | Trạng thái hỏng tự duy trì sau khi nguyên nhân ban đầu đã hết |

## Nguồn

- [bl]: AWS Builders' Library, *Timeouts, retries, and backoff with jitter*. https://aws.amazon.com/builders-library/timeouts-retries-and-backoff-with-jitter/
- [aws21]: AWS, *Summary of the AWS Service Event in the Northern Virginia (US-EAST-1) Region* (12/2021). https://aws.amazon.com/message/12721/
- [aws25]: AWS, *Summary of the Amazon DynamoDB Service Disruption in the Northern Virginia (US-EAST-1) Region* (10/2025). https://aws.amazon.com/message/101925/
- [cf]: Cloudflare, *Understanding how Facebook disappeared from the Internet*. https://blog.cloudflare.com/october-2021-facebook-outage/

[bl]: https://aws.amazon.com/builders-library/timeouts-retries-and-backoff-with-jitter/
[aws21]: https://aws.amazon.com/message/12721/
[aws25]: https://aws.amazon.com/message/101925/
[cf]: https://blog.cloudflare.com/october-2021-facebook-outage/

Bài trước: [← 11 · Keep-alive](../11-keep-alive/README.md) · Bài tiếp: [13 · MTU blackhole →](../13-mtu/README.md)
