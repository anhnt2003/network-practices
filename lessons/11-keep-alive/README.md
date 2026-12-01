# 11 · Keep-alive lệch nhau: 502 chập chờn và "Remote end closed connection"

> **Phần 2 · Đào sâu qua sự cố thật.** Lab chính (`./netlab up`)
> Cần biết trước: [03 · TCP](../03-tcp/README.md), [06 · Load balancer](../06-load-balancer/README.md), [10 · Hết port](../10-nat-port/README.md)

Bài 10 kết luận: hãy **dùng lại** kết nối. Nhưng một kết nối được giữ để dùng lại có **hai đầu**, và mỗi đầu có đồng hồ "idle bao lâu thì đóng" của riêng mình.
Khi hai đồng hồ lệch nhau theo chiều sai, bạn có một trong những lỗi production khó chịu nhất: **thỉnh thoảng** một request lỗi 502, hoặc `ECONNRESET` / `socket hang up` / `NoHttpResponseException`, rồi request ngay sau lại chạy bình thường.

**Sau bài này bạn trả lời được:**
- Khi một kết nối keep-alive bị đóng, ai đóng, và bên kia biết lúc nào?
- Vì sao quy tắc là *"server phải giữ kết nối lâu hơn load balancer/client"*?
- Vì sao lỗi này hay rơi vào POST hơn GET?

## Câu chuyện thật

- **AWS Application Load Balancer** mặc định đóng kết nối idle sau **60 giây**. AWS khuyên: *"configure the idle timeout of your application to be larger than the idle timeout configured for the load balancer"*. Nếu không, ALB có thể gửi request vào đúng kết nối mà app vừa đóng, và *"the load balancer sends an HTTP 502 Bad Gateway error to the client."* Trang troubleshooting của ALB ghi nguyên nhân 502: target đóng kết nối bằng RST hoặc FIN trong lúc ALB đang có request chờ, nên *"Check whether the keep-alive duration of the target is shorter than the idle timeout value of the load balancer."* ([ALB attributes][alb-attr], [ALB troubleshooting][alb-ts])
- **Node.js** có `server.keepAliveTimeout` mặc định **5 giây** (tới Node 26). Node chạy sau ALB, 5 < 60: đúng chiều sai. Bản Node 27 (đang ở giai đoạn alpha lúc viết bài) đổi mặc định lên 65 giây, cao hơn 60 của ALB. ([Node.js docs][node], [PR #62782][node-pr])
- Ivan Velichko (iximiuz) kể hai sự cố production cùng một gốc: một app Node.js sau AWS ALB, và một app Python uWSGI sau Traefik. Cơ chế: *"the proxy starts writing a request into a connection that is being closed by the upstream"*. ([iximiuz][ixi])
- **nginx 1.29.7 (3/2026)** bắt đầu **bật keep-alive tới upstream theo mặc định**. Trước đó nginx mặc định đóng kết nối tới backend sau mỗi request, nên không dính lỗi này nếu không tự cấu hình. Lab đang chạy nginx 1.30.8, nên lb của bạn đã âm thầm giữ kết nối tới web1/web2 ngay từ Phần 1. ([nginx CHANGES][nginx])
- Middlebox cũng có đồng hồ: **AWS NAT Gateway** cắt kết nối idle sau **350 giây**, và gói tiếp theo nhận **RST**. ([AWS NAT troubleshooting][nat])

## Đoán trước

App trên web1 đóng kết nối idle sau **5 giây**. Một connection pool giữ kết nối tới **60 giây**.

1. Gửi request, nghỉ 2 giây, gửi tiếp. Có lỗi không?
2. Gửi request, nghỉ 7 giây, gửi tiếp qua **cùng** kết nối đó. Pool có biết kết nối đã chết không, và request thứ hai gặp gì?

## Ý chính

Một kết nối keep-alive idle là một sợi dây mà **cả hai đầu** đều có thể cắt bất cứ lúc nào:

- **Server** đóng sau `keepAliveTimeout` giây idle: gửi `FIN` ("tôi xong rồi").
- **Client/LB/pool** đóng sau `idle timeout` của nó.

`FIN` đi qua mạng mất một khoảng thời gian, và phía client chỉ "biết" khi nó đọc socket. Pool chỉ đọc khi có request mới. Nếu pool **lấy kết nối ra dùng đúng lúc** server vừa đóng (hoặc đã đóng mà pool chưa để ý), request rơi vào một socket chết: server trả `RST`, client thấy lỗi.

Quy tắc rút ra: **bên dùng lại kết nối phải bỏ kết nối trước bên đóng kết nối.**
Với chuỗi `client → LB → app`: app giữ lâu hơn LB, LB giữ lâu hơn client.

<!-- FIGURE: hai-dong-ho-keep-alive
Người đọc: dev đã học bài 03, 06. Chế độ explainer.
Câu bước 1: Người đọc THẤY trên một trục thời gian của MỘT kết nối: request 1 lúc 0s, server tự đóng (FIN) lúc 5.00s vì keep-alive 5s, pool vẫn coi kết nối còn sống (idle 60s) và gửi request 2 lúc 7.00s, server trả RST và client nhận "RemoteDisconnected"; còn khi pool bỏ kết nối sau 4s thì request 2 mở kết nối mới và thành công.
Dữ kiện thật (tcpdump trên web1, pool chạy trên lb 10.20.0.2 tới 10.20.0.11:8080):
 0.00s [S] [S.] [.] [P.] ... (request 1, 200)
 5.00s Out 10.20.0.11.8080 > 10.20.0.2.45468: [F.]
 5.05s In  10.20.0.2.45468 > 10.20.0.11.8080: [.]
 7.00s In  10.20.0.2.45468 > 10.20.0.11.8080: [P.]
 7.00s Out 10.20.0.11.8080 > 10.20.0.2.45468: [R]
 pool-client: "#2 GET /api/ qua cổng 47926 (DÙNG LẠI, đã idle 7.0s) -> LỖI RemoteDisconnected: Remote end closed connection without response"
 Với --pool-idle 4: "(pool bỏ kết nối cũ vì idle 6.0s > 4s)-> 200".
 ALB mặc định idle 60s; Node.js keepAliveTimeout mặc định 5s (tới v26).
Loại hình gợi ý: timeline (04-timeline) hai làn "pool (client/LB)" và "app (server)", hai đồng hồ idle 60s và 5s là hai thanh, gói FIN/RST là mũi tên; hoặc sequence có delay.
-->
<picture>
  <source media="(prefers-color-scheme: dark)" srcset="figures/hai-dong-ho-keep-alive-dark.png">
  <img src="figures/hai-dong-ho-keep-alive-light.png" alt="Một kết nối, hai đồng hồ: server đóng sau 5 giây idle, pool vẫn giữ và gửi request lúc 7 giây, server trả RST; khi pool bỏ kết nối idle sau 4 giây, request 2 đi trên kết nối mới và nhận 200" width="666">
</picture>

## Thực hành

App giả lập trên web1/web2 (cổng 8080, `lab/bin/app.py`) đóng kết nối idle sau 5 giây, giống Node.js. Công cụ `pool-client` (`lab/bin/pool-client`) giả lập connection pool trong code của bạn: mở một kết nối, giữ, dùng lại.
Chạy nó trên **lb**, vì đó chính là vị trí của ALB trong câu chuyện:

```bash
./netlab sh lb
```

### Bước 1: dùng lại khi chưa quá hạn

```bash
pool-client --requests 3 --gap 2 --pool-idle 60
```

```
#1 GET /api/ qua cổng 42462 (kết nối MỚI) -> 200 Xin chào từ app trên web1 (keep-alive 5s, 4 worker)
#2 GET /api/ qua cổng 42462 (DÙNG LẠI, đã idle 2.0s) -> 200 Xin chào từ app trên web1 (keep-alive 5s, 4 worker)
#3 GET /api/ qua cổng 42462 (DÙNG LẠI, đã idle 2.0s) -> 200 Xin chào từ app trên web1 (keep-alive 5s, 4 worker)
```

Cùng cổng `42462`: một kết nối, ba request. Đây là điều bạn muốn.

### Bước 2: nghỉ lâu hơn keep-alive của server

```bash
pool-client --requests 3 --gap 6 --pool-idle 60
```

```
#1 GET /api/ qua cổng 40226 (kết nối MỚI) -> 200 Xin chào từ app trên web1 (keep-alive 5s, 4 worker)
#2 GET /api/ qua cổng 40226 (DÙNG LẠI, đã idle 6.0s) -> LỖI RemoteDisconnected: Remote end closed connection without response
#3 GET /api/ qua cổng 42396 (kết nối MỚI) -> 200 Xin chào từ app trên web1 (keep-alive 5s, 4 worker)
```

Request 2 lỗi, request 3 lại chạy: đúng kiểu "chập chờn" ngoài đời. Ở Python lỗi tên là `RemoteDisconnected`; ở Node là `ECONNRESET` / `socket hang up`; ở Java Apache HttpClient là `NoHttpResponseException`; còn ALB thì trả **502** cho người dùng.

### Bước 3: nhìn tận mắt hai đồng hồ

Terminal thứ hai, bắt gói trên web1:

```bash
./netlab sh web1
tcpdump -l -i any -nn 'tcp port 8080 and host 10.20.0.2'
```

Trong lb: `pool-client --requests 2 --gap 7 --pool-idle 60`. Rút gọn chỉ còn thời gian và cờ:

```
  0.00s  In   10.20.0.2.45468 > 10.20.0.11.8080: [S]
  0.00s  Out  10.20.0.11.8080 > 10.20.0.2.45468: [S.]
  0.00s  In   10.20.0.2.45468 > 10.20.0.11.8080: [.]
  0.00s  In   10.20.0.2.45468 > 10.20.0.11.8080: [P.]     ← request 1
  0.00s  Out  10.20.0.11.8080 > 10.20.0.2.45468: [P.]     ← 200 OK
  ...
  5.00s  Out  10.20.0.11.8080 > 10.20.0.2.45468: [F.]     ← app: idle 5 giây, tôi đóng
  5.05s  In   10.20.0.2.45468 > 10.20.0.11.8080: [.]      ← kernel bên lb xác nhận FIN
  7.00s  In   10.20.0.2.45468 > 10.20.0.11.8080: [P.]     ← pool: gửi request 2 vào kết nối này
  7.00s  Out  10.20.0.11.8080 > 10.20.0.2.45468: [R]      ← app: kết nối này đã đóng (RST)
```

<details><summary>Nếu kernel bên lb đã nhận FIN lúc 5.05s, sao pool vẫn gửi request?</summary>

Kernel biết, nhưng **chương trình** chưa hỏi. FIN chỉ đánh dấu "bên kia sẽ không gửi thêm". Socket vẫn ghi được, và pool không đọc socket cho tới khi có request mới. Pool tốt sẽ kiểm tra kết nối trước khi dùng lại (nginx làm điều này: nó theo dõi kết nối idle và bỏ ngay khi thấy FIN). Pool "ngây thơ" thì không.
Kể cả pool tốt cũng không thoát hoàn toàn: nếu request được gửi **trong vài mili-giây** trước khi FIN tới, đó là một race condition thật sự. Dưới tải cao, nó xảy ra vài lần mỗi ngày. Cách duy nhất để loại bỏ nó là để bên dùng lại kết nối đóng trước.
</details>

### Bước 4: sửa đúng chiều

Cho pool bỏ kết nối idle **trước** server (4 < 5):

```bash
pool-client --requests 3 --gap 6 --pool-idle 4
```

```
#1 GET /api/ qua cổng 42398 (kết nối MỚI) -> 200 Xin chào từ app trên web1 (keep-alive 5s, 4 worker)
#2 GET /api/ qua cổng 34560 (kết nối MỚI) (pool bỏ kết nối cũ vì idle 6.0s > 4s)-> 200 Xin chào từ app trên web1 (keep-alive 5s, 4 worker)
#3 GET /api/ qua cổng 42452 (kết nối MỚI) (pool bỏ kết nối cũ vì idle 6.0s > 4s)-> 200 Xin chào từ app trên web1 (keep-alive 5s, 4 worker)
```

Không còn lỗi. Ngoài đời, cách sửa phổ biến hơn là tăng keep-alive của **server** lên trên idle timeout của LB: Node `server.keepAliveTimeout = 65000` sau ALB 60 giây, hoặc nâng `keepalive_timeout` của nginx/uWSGI/gunicorn.

### Bước 5: vì sao POST đau hơn GET

```bash
pool-client --requests 2 --gap 6 --pool-idle 60 --method POST
```

```
#1 POST /api/order qua cổng 39222 (kết nối MỚI) -> 201 web1: đã tạo đơn
#2 POST /api/order qua cổng 39222 (DÙNG LẠI, đã idle 6.0s) -> LỖI BrokenPipeError: [Errno 32] Broken pipe
```

Với GET, nhiều client và proxy tự **thử lại** trên kết nối mới khi gặp lỗi này, nên lỗi bị che đi. Với POST thì không được. nginx từ 1.9.13 không chuyển POST sang upstream khác sau khi đã gửi request đi, vì không biết đơn hàng đã được tạo hay chưa. ([nginx proxy_next_upstream][ngx-proxy])
Vì vậy dấu hiệu kinh điển của lỗi keep-alive lệch nhau là: **502 lác đác, gần như toàn là POST/PUT**.

### Bước 6: nginx làm thế nào

lb đã có pool tới app (`location /api/` trong `/etc/nginx/nginx.conf` của lb, `keepalive 16`). Gửi POST qua lb mỗi 5 giây, trong client:

```bash
for i in $(seq 1 8); do curl -s -o /dev/null -w "%{http_code} " --cacert /pki/ca.crt -X POST -d x=1 https://shop.lab/api/order; sleep 5; done; echo
```

```
201 201 201 201 201 201 201 201
```

nginx theo dõi kết nối idle và bỏ ngay khi nhận FIN, nên trong lab không bắt được race này. Dưới tải thật, cửa sổ vài mili-giây vẫn còn, và theo tài liệu của AWS, ALB không tránh được nó.

## Phá thử

- Chạy `pool-client --gap 5 --requests 10 --pool-idle 60` vài lần. Gap **bằng đúng** keep-alive: lúc chạy, lúc lỗi. Đây là race ở dạng thuần nhất.
- Đổi keep-alive của app: trong `lab/nodes/web.sh`, đổi `python3 /lab/bin/app.py &` thành `KEEPALIVE=65 python3 /lab/bin/app.py &`, chạy `./netlab restart web1`, rồi lặp lại bước 2. Đây chính là hướng mà Node 27 chọn.

## Áp vào hệ thống của bạn

Vẽ chuỗi kết nối của service, ghi idle timeout ở **từng** chặng, kiểm tra rằng mỗi chặng phía sau giữ lâu hơn chặng phía trước:

| Chặng | Ví dụ giá trị mặc định | Kiểm tra |
|---|---|---|
| Client pool → LB | client tự đặt | < idle của LB |
| LB → app | ALB 60 s; nginx upstream `keepalive_timeout` 60 s | < keep-alive của app |
| App server | Node ≤26: 5 s; Node 27: 65 s | > idle của LB |
| App → ra ngoài qua NAT | AWS NAT Gateway 350 s | pool idle < 350 s, hoặc TCP keepalive |

- Log của LB phân biệt 502 do target đóng kết nối và 502 do target trả lỗi. Lỗi keep-alive gần như luôn là loại đầu tiên.
- Chỉ retry tự động những request **idempotent**. Muốn retry POST an toàn thì API phải hỗ trợ idempotency key.

## Tự kiểm tra

<details><summary>1. Node.js (keep-alive 5 s) sau ALB (idle 60 s). Ai đóng kết nối idle trước? Hậu quả là gì?</summary>

Node đóng trước, sau 5 giây. ALB vẫn coi kết nối còn dùng được tới 60 giây, nên thỉnh thoảng gửi request vào kết nối Node vừa đóng và trả 502 cho người dùng.
</details>

<details><summary>2. Vì sao lỗi này "chập chờn" chứ không xảy ra mọi lúc?</summary>

Chỉ hỏng khi một kết nối idle quá keep-alive của server **và** được lấy ra dùng lại **đúng lúc** đó (hoặc trước khi pool phát hiện FIN). Tải đều thì kết nối hiếm khi idle lâu, tải thưa thì hay gặp hơn, nên lỗi phụ thuộc vào nhịp traffic.
</details>

<details><summary>3. Tăng retry ở LB có phải cách sửa tốt không?</summary>

Chỉ che được lỗi với request idempotent, và vẫn tốn một vòng gửi thừa. Với POST thì không retry được. Sửa đúng là để server giữ kết nối lâu hơn bên dùng lại.
</details>

<details><summary>4. Bằng lời của bạn: phát biểu quy tắc idle timeout cho một chuỗi client → LB → app → database.</summary>

Mỗi bên dùng lại kết nối phải bỏ kết nối idle trước bên kia đóng nó: idle của client < idle của LB < keep-alive của app; pool của app tới database < timeout idle của database (và < timeout của mọi NAT/firewall ở giữa).
</details>

## Thuật ngữ

| Thuật ngữ | Nghĩa trong bài này |
|---|---|
| Keep-alive (HTTP) | Giữ kết nối TCP để gửi nhiều request |
| Idle timeout | Kết nối không có request bao lâu thì đóng |
| `keepAliveTimeout` | Idle timeout phía server của Node.js |
| Stale connection | Kết nối trong pool mà bên kia đã đóng |
| `FIN` / `RST` | Đóng lịch sự / từ chối, huỷ kết nối |
| Idempotent | Gửi lại nhiều lần cũng cho cùng kết quả (GET, PUT đúng chuẩn); POST thường không |

## Nguồn

- [alb-attr]: AWS, *Edit attributes for your Application Load Balancer* (idle timeout). https://docs.aws.amazon.com/elasticloadbalancing/latest/application/edit-load-balancer-attributes.html
- [alb-ts]: AWS, *Troubleshoot your Application Load Balancers* (HTTP 502). https://docs.aws.amazon.com/elasticloadbalancing/latest/application/load-balancer-troubleshooting.html
- [node]: Node.js, *HTTP*, `server.keepAliveTimeout`. https://nodejs.org/api/http.html
- [node-pr]: nodejs/node#62782, *http: increase keepAliveTimeout default to 65 seconds*. https://github.com/nodejs/node/pull/62782
- [ixi]: Ivan Velichko, *Reverse proxy, HTTP keep-alive timeout, and sporadic HTTP 502s*. https://iximiuz.com/en/posts/reverse-proxy-http-keep-alive-and-502s/
- [nginx]: nginx, *CHANGES* (1.29.7). https://nginx.org/en/CHANGES
- [ngx-proxy]: nginx, *ngx_http_proxy_module* (`proxy_next_upstream`). https://nginx.org/en/docs/http/ngx_http_proxy_module.html
- [nat]: AWS, *Troubleshoot NAT gateways*. https://docs.aws.amazon.com/vpc/latest/userguide/nat-gateway-troubleshooting.html

[alb-attr]: https://docs.aws.amazon.com/elasticloadbalancing/latest/application/edit-load-balancer-attributes.html
[alb-ts]: https://docs.aws.amazon.com/elasticloadbalancing/latest/application/load-balancer-troubleshooting.html
[node]: https://nodejs.org/api/http.html
[node-pr]: https://github.com/nodejs/node/pull/62782
[ixi]: https://iximiuz.com/en/posts/reverse-proxy-http-keep-alive-and-502s/
[nginx]: https://nginx.org/en/CHANGES
[ngx-proxy]: https://nginx.org/en/docs/http/ngx_http_proxy_module.html
[nat]: https://docs.aws.amazon.com/vpc/latest/userguide/nat-gateway-troubleshooting.html

Bài trước: [← 10 · Hết port](../10-nat-port/README.md) · Bài tiếp: [12 · Timeout và retry →](../12-timeout-retry/README.md)
