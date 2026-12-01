# 05 · HTTP và TLS: "Nói gì, và ai nghe lén được?"

> Chặng ⑤ trên [bản đồ](../00-ban-do/README.md): `client` ↔ `lb` (cổng 80 và 443)

Kết nối TCP đã mở (bài 03). Giờ hai bên mới thật sự **nói**: HTTP là nội dung câu chuyện, TLS là cái phong bì dán kín bọc ngoài.
Bài này cho bạn ngồi ở vị trí của **router**, kẻ đứng giữa mọi gói tin, và xem nó đọc được gì.

**Sau bài này bạn trả lời được:**
- Một HTTP request trông thế nào khi là byte trên dây mạng?
- Với HTTPS, người đứng giữa (router, wifi quán cà phê, nhà mạng) còn thấy được gì?
- Chứng chỉ chứng minh điều gì, và lỗi `unable to get local issuer certificate` nghĩa là gì?

## Đoán trước

1. Wifi quán cà phê bắt được gói tin của bạn khi vào `https://shop.lab/gio-hang`. Họ thấy được tên `shop.lab` không? Thấy được `/gio-hang` không?
2. Ai cũng tạo được chứng chỉ ghi "tôi là shop.lab". Vậy làm sao curl biết chứng chỉ nào là thật?

## Ý chính

**HTTP** là văn bản: một dòng lệnh, các dòng header, một dòng trống, rồi phần thân. Gửi qua cổng 80 thì nó đi trên dây y như vậy, ai đứng giữa cũng đọc được.

**HTTPS** = HTTP bên trong **TLS**. TLS làm hai việc:
1. **Mã hoá:** người đứng giữa chỉ thấy byte vô nghĩa.
2. **Xác thực:** chứng minh bên kia đúng là `shop.lab`, không phải kẻ giả mạo, bằng **chứng chỉ** (certificate).

Chứng chỉ của `shop.lab` được **ký** bởi một **CA** (Certificate Authority). Máy bạn có sẵn danh sách CA mình tin (trust store).
Chứng chỉ hợp lệ khi: (a) được ký bởi một CA trong danh sách, (b) tên trong chứng chỉ khớp tên bạn gọi, (c) còn hạn.

<!-- FIGURE: router-nhin-thay-gi
Người đọc: dev. Chế độ explainer.
Câu bước 1: Người đọc THẤY cùng một request GET / tới shop.lab nhìn từ router: qua cổng 80 router đọc được trọn "GET / HTTP/1.1", "Host: shop.lab", "User-Agent: curl/8.23.0"; qua cổng 443 router chỉ đọc được đúng chữ "shop.lab" (SNI trong Client Hello), mọi thứ khác là byte mã hoá.
Dữ kiện thật: tcpdump -A trên router cổng 80 in ra: "GET / HTTP/1.1 / Host: shop.lab / User-Agent: curl/8.23.0 / Accept: */*". Lọc chuỗi đọc được trên cổng 443: chỉ "shop.lab" xuất hiện 1 lần; "GET /", "HTTP/1.1", "Xin" không xuất hiện. Kết nối TLS: TLSv1.3 / TLS_AES_256_GCM_SHA384.
Loại hình gợi ý: two views (07-two-views) hoặc before/after: hai khối code cạnh nhau "router thấy ở cổng 80" vs "router thấy ở cổng 443", tô SNI.
-->
<picture>
  <source media="(prefers-color-scheme: dark)" srcset="figures/router-nhin-thay-gi-dark.png">
  <img src="figures/router-nhin-thay-gi-light.png" alt="Router nhìn thấy gì: HTTP cổng 80 đọc được toàn bộ request và response; HTTPS cổng 443 chỉ còn đọc được tên shop.lab trong Client Hello (SNI) và IP đích, phần còn lại là byte mã hoá" width="666">
</picture>

<!-- FIGURE: chuoi-tin-cay
Người đọc: dev. Chế độ explainer.
Câu bước 1: Người đọc THẤY curl kiểm chứng chỉ shop.lab bằng cách lần ngược lên người ký là "NetLab Root CA": có CA đó trong danh sách tin cậy (--cacert /pki/ca.crt) thì OK, không có thì lỗi 60 "unable to get local issuer certificate"; và gọi bằng IP 203.0.113.80 thì sai tên dù CA đúng.
Dữ kiện thật: chứng chỉ subject=CN=shop.lab, issuer=CN=NetLab Root CA, SAN: DNS:shop.lab, DNS:www.shop.lab, hạn tới Mar 4 2029. Lỗi không có CA: "curl: (60) SSL certificate OpenSSL verify result: unable to get local issuer certificate (20)". Lỗi sai tên: "curl: (60) SSL: no alternative certificate subject name matches target IPv4 address '203.0.113.80'". Thành công: "subjectAltName: "shop.lab" matches cert's "shop.lab"", "SSL certificate verified via OpenSSL."
Loại hình gợi ý: explained flow (30-explained-flow) 3 bước kiểm tra (ai ký? có tin người ký không? tên có khớp?) hoặc decision tree với 3 kết quả thật.
-->
<picture>
  <source media="(prefers-color-scheme: dark)" srcset="figures/chuoi-tin-cay-dark.png">
  <img src="figures/chuoi-tin-cay-light.png" alt="Curl kiểm chứng chỉ: người ký có trong danh sách tin cậy không, tên có khớp không, và lỗi tương ứng" width="666">
</picture>

## Thực hành

### Bước 1: HTTP trần

```bash
./netlab sh client
curl -v http://shop.lab
```

```
* Established connection to shop.lab (203.0.113.80 port 80) from 10.10.1.10 port 43484
> GET / HTTP/1.1
> Host: shop.lab
> User-Agent: curl/8.23.0
> Accept: */*
>
< HTTP/1.1 200 OK
< Server: nginx/1.30.8
< Content-Type: text/plain; charset=utf-8
< Content-Length: 133
< Connection: keep-alive
< X-Served-By: 10.20.0.12:80
<
Xin chào từ web2 (10.20.0.12)
```

`>` là những gì curl gửi, `<` là những gì nhận về. Request là 4 dòng chữ + 1 dòng trống. Response: dòng trạng thái `200 OK`, header, dòng trống, thân.
`Host: shop.lab` quan trọng hơn vẻ ngoài: nhờ nó, một IP có thể phục vụ nhiều website khác nhau.

### Bước 2: ngồi ở ghế router, nghe lén HTTP

Terminal khác:

```bash
./netlab sh router
tcpdump -i any -nn -A 'tcp port 80'
```

`-A` in nội dung gói dưới dạng chữ. Ở client chạy lại `curl -s http://shop.lab`. Trong đống ký tự, bạn sẽ thấy:

```
GET / HTTP/1.1
Host: shop.lab
User-Agent: curl/8.23.0
Accept: */*
```

Và cả câu trả lời `Xin chào từ web...`. Mọi chặng trung gian đều đọc được, và cũng **sửa** được.

### Bước 3: HTTPS, và lỗi đầu tiên

```bash
curl https://shop.lab
```

```
curl: (60) SSL certificate OpenSSL verify result: unable to get local issuer certificate (20)
```

<details><summary>Vì sao lỗi? Kết nối TCP có thành công không?</summary>

TCP thành công, bắt tay TLS bắt đầu, lb gửi chứng chỉ. curl thấy chứng chỉ được ký bởi `NetLab Root CA`, mà CA này **không có** trong danh sách tin cậy của client, nên curl dừng lại trước khi gửi bất kỳ dữ liệu HTTP nào.
Đây là curl đang **bảo vệ** bạn: nó không thể phân biệt lb thật với một kẻ giả mạo tự ký.
</details>

### Bước 4: xem chứng chỉ

```bash
openssl x509 -in /pki/shop.lab.crt -noout -subject -issuer -dates -ext subjectAltName
```

```
subject=CN=shop.lab
issuer=CN=NetLab Root CA
notBefore=Nov 30 07:02:14 2026 GMT
notAfter=Mar  4 07:02:14 2029 GMT
X509v3 Subject Alternative Name:
    DNS:shop.lab, DNS:www.shop.lab
```

`subject` = chứng chỉ này của ai. `issuer` = ai ký. `Subject Alternative Name` = những tên mà chứng chỉ có hiệu lực (trình duyệt hiện đại chỉ xem trường này). Ngày tháng trên máy bạn sẽ khác.

Lab tạo CA riêng lúc khởi động và để ở `/pki/ca.crt`. Ngoài đời, các CA như Let's Encrypt, DigiCert đã có sẵn trong hệ điều hành của bạn.

Lab dùng chuỗi chỉ một tầng: CA gốc ký thẳng cho `shop.lab`. Ngoài đời gần như luôn có **CA trung gian** ở giữa: `Root CA → Intermediate CA → shop.lab`. Máy chủ gửi kèm chứng chỉ trung gian, curl lần ngược từng tầng cho tới khi gặp một CA gốc mà nó tin. Quên cấu hình chứng chỉ trung gian trên server là nguyên nhân rất hay gặp của lỗi `unable to get local issuer certificate` ở một số client.

### Bước 5: tin CA của lab

Cách 1, tin cho một lệnh. `--cacert` **thay** danh sách CA mặc định bằng đúng file bạn đưa, chỉ trong lệnh đó:

```bash
curl -v --cacert /pki/ca.crt https://shop.lab 2>&1 | grep -E 'TLSv1.3 \(|SSL connection|subject:|issuer:|matches|verified|^< HTTP'
```

```
* TLSv1.3 (OUT), TLS handshake, Client hello (1):
* TLSv1.3 (IN), TLS handshake, Server hello (2):
* TLSv1.3 (IN), TLS change cipher, Change cipher spec (1):
* TLSv1.3 (IN), TLS handshake, Encrypted Extensions (8):
* TLSv1.3 (IN), TLS handshake, Certificate (11):
* TLSv1.3 (IN), TLS handshake, CERT verify (15):
* TLSv1.3 (IN), TLS handshake, Finished (20):
* TLSv1.3 (OUT), TLS change cipher, Change cipher spec (1):
* TLSv1.3 (OUT), TLS handshake, Finished (20):
* SSL connection using TLSv1.3 / TLS_AES_256_GCM_SHA384 / X25519MLKEM768 / RSASSA-PSS
*   subject: CN=shop.lab
*   issuer: CN=NetLab Root CA
*   subjectAltName: "shop.lab" matches cert's "shop.lab"
* SSL certificate verified via OpenSSL.
* TLSv1.3 (IN), TLS handshake, Newsession Ticket (4):
* TLSv1.3 (IN), TLS handshake, Newsession Ticket (4):
< HTTP/1.1 200 OK
```

Đọc theo thứ tự: chào nhau (`Client hello`, `Server hello`), lb gửi chứng chỉ (`Certificate`), chứng minh nó giữ khoá bí mật ứng với chứng chỉ đó (`CERT verify`), xong (`Finished`). Chỉ sau đó request `GET` mới được gửi, bên trong đường hầm mã hoá. (`OUT` = curl gửi đi, `IN` = nhận về. `Newsession Ticket` là "vé" để lần sau nối lại nhanh hơn.)

Cách 2, tin vĩnh viễn trên máy client (giống cài CA của công ty vào laptop):

```bash
cp /pki/ca.crt /usr/local/share/ca-certificates/netlab.crt
update-ca-certificates 2>/dev/null
curl https://shop.lab
```

Giờ không cần `--cacert` nữa. (Trạng thái này mất khi `./netlab reset`.)

### Bước 6: router còn thấy gì với HTTPS?

Ở router:

```bash
tcpdump -i any -nn -A 'tcp port 443'
```

Client chạy `curl -s https://shop.lab`. Lật tìm trong đống ký tự: không có `GET`, không có `Host:`, không có `Xin chào`.
IP và port thì vẫn thấy (chúng nằm ở phần đầu gói tin, router cần chúng để chuyển gói). Còn trong phần nội dung, chỉ có **một** chữ đọc được: `shop.lab`.

<details><summary>Vì sao tên miền vẫn lộ?</summary>

Đó là **SNI** (Server Name Indication), nằm trong gói `Client Hello`, gói đầu tiên của TLS, gửi **trước khi** có khoá mã hoá. Client phải nói "tôi muốn nói chuyện với shop.lab" để máy chủ biết đưa ra chứng chỉ nào (một IP có thể phục vụ nhiều domain).
Vậy với HTTPS, người đứng giữa vẫn biết bạn vào **trang nào** (IP và tên miền), nhưng không biết **đường dẫn**, header, cookie, nội dung.
</details>

## Phá thử

**Dự đoán:** gọi `https://203.0.113.80` (cùng máy, cùng chứng chỉ, có `--cacert` đúng) thì sao?

```bash
curl --cacert /pki/ca.crt https://203.0.113.80
```

<details><summary>Kết quả</summary>

```
curl: (60) SSL: no alternative certificate subject name matches target IPv4 address '203.0.113.80'
```

Người ký đáng tin, nhưng chứng chỉ chỉ có hiệu lực cho `shop.lab` và `www.shop.lab`. Bạn gọi tên khác (ở đây là một IP), nên curl từ chối. Chứng chỉ gắn với **tên**, không gắn với máy.
</details>

Không bao giờ "sửa" lỗi chứng chỉ bằng `curl -k` / `verify=False` trong code thật: đó là tắt đúng cái khoá chống giả mạo.

## Ngoài đời

Chuỗi chứng chỉ thật có thêm mắt xích trung gian, và mắt xích nào cũng có ngày hết hạn. Ngày 30/9/2021 root cũ của Let's Encrypt hết hạn, và nhiều thiết bị, sản phẩm, dịch vụ đồng loạt báo lỗi. Năm 2018, một chứng chỉ hết hạn trong phần mềm lõi của Ericsson làm khoảng 32 triệu thuê bao O2 ở Anh mất sóng (theo The Register). Còn lỗi "Chrome chạy mà curl báo lỗi" gần như luôn do server không gửi chứng chỉ trung gian. Tái hiện cả ba trong [bài 14](../14-chung-chi/README.md).

## Tự kiểm tra

<details><summary>1. Dùng HTTPS rồi, vậy ai vẫn biết bạn đang vào shop.lab?</summary>

Mọi chặng trên đường (router, nhà mạng): thấy IP đích và SNI `shop.lab`. Resolver DNS cũng biết (bạn đã hỏi nó). Họ không thấy đường dẫn, header, nội dung.
</details>

<details><summary>2. Một service nội bộ gọi API khác báo <code>unable to get local issuer certificate</code>. Hướng sửa đúng?</summary>

Thêm CA đã ký chứng chỉ của API đó (CA nội bộ của công ty) vào trust store của service, hoặc trỏ client tới file CA đó. Không tắt kiểm tra.
</details>

<details><summary>3. Router thấy trọn các gói bắt tay TLS. Sao nó không tự tính ra khoá mã hoá?</summary>

Khoá được tạo bằng **trao đổi khoá** (ở đây là `X25519MLKEM768`, họ hàng của Diffie-Hellman): mỗi bên tự sinh một số bí mật và **không bao giờ gửi nó đi**, chỉ gửi một "phần công khai" tính từ số đó. Hai bên ghép phần công khai của bên kia với bí mật của mình và ra cùng một khoá. Người đứng giữa có cả hai phần công khai nhưng không có bí mật nào, và về mặt toán học không tính ngược ra được.
Chứng chỉ thì đảm bảo phần công khai kia đúng là của `shop.lab`, không phải của kẻ đứng giữa đang giả danh.
</details>

<details><summary>4. Vì sao HTTPS kết nối lần đầu chậm hơn HTTP?</summary>

Sau bắt tay TCP còn bắt tay TLS (thêm ít nhất một vòng đi-về), cộng thời gian ký/kiểm chứng. Keep-alive và TLS session resumption giúp giảm chi phí này ở các lần sau.
</details>

<details><summary>4. Bằng lời của bạn: chứng chỉ chứng minh điều gì?</summary>

Rằng máy chủ này giữ khoá bí mật ứng với tên `shop.lab`, và một CA mà bạn tin đã xác nhận điều đó. Nó không chứng minh website "an toàn" hay "tử tế".
</details>

## Thuật ngữ

| Thuật ngữ | Nghĩa trong bài này |
|---|---|
| HTTP request / response | Văn bản: dòng lệnh/trạng thái, header, dòng trống, thân |
| `Host` header | Tên website muốn gọi, cho phép nhiều site chung một IP |
| TLS | Lớp mã hoá + xác thực bọc ngoài HTTP |
| Certificate | Giấy chứng nhận "khoá này thuộc về tên này", có chữ ký của CA |
| CA, trust store | Người ký chứng chỉ; danh sách CA máy bạn tin |
| SAN | Danh sách tên mà chứng chỉ có hiệu lực |
| SNI | Tên miền client gửi không mã hoá ở đầu bắt tay TLS |

Bài trước: [← 04 · NAT](../04-nat/README.md) · Bài tiếp: [06 · Reverse proxy và load balancer →](../06-load-balancer/README.md)
