# 14 · Chứng chỉ trong đời thực: hết hạn, thiếu mắt xích, và ngày root của Let's Encrypt hết hạn

> **Phần 2 · Đào sâu qua sự cố thật.** Lab chính (`./netlab up`)
> Cần biết trước: [05 · HTTP và TLS](../05-http-tls/README.md)

Bài 05 dùng một chuỗi chứng chỉ gọn nhất có thể: CA gốc ký thẳng cho `shop.lab`. Ngoài đời chuỗi dài hơn, có hạn sử dụng ở **mọi** mắt xích, và mỗi client mang một danh sách CA tin cậy **khác nhau**.
Phần lớn sự cố chứng chỉ không đến từ hacker, mà đến từ ba thứ rất đời thường: **quên gia hạn**, **cấu hình thiếu mắt xích**, và **client quá cũ**.

**Sau bài này bạn trả lời được:**
- Vì sao một website "chạy trên Chrome" nhưng app của bạn, curl, hay Python lại báo lỗi chứng chỉ?
- Chuỗi chứng chỉ (leaf → intermediate → root) được kiểm như thế nào? Server phải gửi những gì?
- Chuyện gì đã xảy ra ngày 30/9/2021 khi root cũ của Let's Encrypt hết hạn, và vì sao chỉ một số client hỏng?

## Câu chuyện thật

- **Let's Encrypt, 30/9/2021.** Chứng chỉ gốc cũ *DST Root CA X3* hết hạn lúc 14:01:15 UTC. Từ trước đó một ngày, intermediate *R3* cũ đã hết hạn (29/9, 19:21:40 UTC). Hỏng gồm: thiết bị chưa bao giờ được cập nhật root mới *ISRG Root X1*; và client dùng **OpenSSL 1.0.x**, vì *"a quirk in certificate verification means that even clients that trust ISRG Root X1 will fail"*: OpenSSL 1.0.2 *"always prefers the untrusted chain"* mà server gửi, nên đi theo bản cross-sign lên root cũ đã hết hạn. Scott Helme liệt kê sự cố ở các sản phẩm và dịch vụ của Fortinet, Cisco Umbrella, Palo Alto, Shopify, Heroku, Netlify, Cloudflare, AWS... ([Let's Encrypt][le], [OpenSSL][ossl], [Scott Helme][helme])
- **Ericsson / O2 UK, 6/12/2018.** Node lõi SGSN-MME của Ericsson chạy hai phiên bản phần mềm có **một chứng chỉ hết hạn** bên trong. Theo The Register, khoảng 32 triệu người ở Anh mất sóng di động, cùng các nhà mạng ảo dùng chung hạ tầng (giffgaff, Sky Mobile, Tesco Mobile...). ([Ericsson][eric], [The Register][reg])
- **Microsoft Teams, 3/2/2020.** Trang trạng thái Microsoft 365 viết: *"an authentication certificate has expired causing users to have issues using the service."* Báo chí ghi nhận sự cố kéo dài khoảng 3 giờ. (Không có postmortem chính thức, chỉ có nguồn báo chí.) ([TechCrunch][tc])
- **"Chạy trên trình duyệt mà curl lỗi".** Khi server quên gửi intermediate, các trình duyệt tự tìm mắt xích còn thiếu: Chrome, Safari, Edge tải về theo địa chỉ ghi trong chứng chỉ (AIA fetching); Firefox thì nạp sẵn danh sách intermediate đã biết. OpenSSL, curl và phần lớn thư viện HTTP **không** làm vậy. ([Mozilla][moz], [curl][curl])

## Đoán trước

1. Chứng chỉ của shop hết hạn **hôm qua**. Có client nào vẫn chạy được không?
2. Server chỉ gửi chứng chỉ `shop.lab`, không gửi intermediate. Trình duyệt chạy, curl có chạy không?
3. Hai client cùng gọi một server: một client có root **mới** trong danh sách tin cậy, client kia chỉ có root **cũ** (đã hết hạn). Server gửi cùng một chuỗi. Kết quả có giống nhau không?

## Ý chính

### Chuỗi tin cậy có nhiều mắt xích

```
   shop.lab (leaf)  ──ký bởi──►  Intermediate CA  ──ký bởi──►  Root CA (có sẵn trong máy client)
   90 ngày                        vài năm                       10-25 năm
```

- **Root** nằm trong trust store của hệ điều hành/trình duyệt/runtime. Root gần như không bao giờ ký trực tiếp cho website, vì khoá của nó quá quý.
- **Intermediate** là CA trung gian, do root ký. Khoá của nó dùng hằng ngày; lộ thì thu hồi intermediate, root vẫn an toàn.
- Server phải gửi **leaf + intermediate**. Client tự có root.
- Client kiểm từng mắt xích: chữ ký đúng không, **còn hạn không**, tên khớp không (bài 05). Một mắt xích hỏng là cả chuỗi hỏng.

### Cross-sign: cây cầu giữa root cũ và root mới

Một root mới cần nhiều năm để có mặt trong mọi thiết bị. Trong thời gian đó, CA nhờ root cũ **ký chéo** (cross-sign) cho root mới: cùng khoá, cùng tên, nhưng có thêm một bản do root cũ ký.
Thiết bị cũ (chỉ biết root cũ) đi theo cầu: leaf → intermediate → root mới (bản cross-sign) → root cũ. Thiết bị mới dừng ngay ở root mới.
Khi **root cũ hết hạn**, cây cầu sập, và chỉ những thiết bị đi qua cầu bị ảnh hưởng. Đó là ngày 30/9/2021.

<!-- FIGURE: chuoi-va-cau
Người đọc: dev đã học bài 05. Chế độ explainer.
Câu bước 1: Người đọc THẤY lb gửi cùng một chuỗi 3 chứng chỉ (shop.lab <- NetLab R4 <- NetLab Root X2 bản do NetLab Old Root ký); client mới có Root X2 trong trust store nên dừng ở Root X2 và thành công; client cũ chỉ có Old Root nên đi tiếp lên Old Root đã hết hạn 1/1/2025 và báo "certificate has expired"; giống Let's Encrypt 30/9/2021 (ISRG Root X1 / DST Root CA X3).
Dữ kiện thật: openssl s_client khi root-doi: "0 s:CN=shop.lab i:CN=NetLab R4", "1 s:CN=NetLab R4 i:CN=NetLab Root X2", "2 s:CN=NetLab Root X2 i:CN=NetLab Old Root"; client mới (--cacert /pki/alt/root-moi.crt): "Xin chào từ web1 (10.20.0.11)"; client cũ (--cacert /pki/alt/root-cu.crt): "curl: (60) SSL certificate OpenSSL verify result: certificate has expired (10)"; NetLab Old Root notAfter=Jan 1 00:00:00 2025 GMT. LE: DST Root CA X3 hết hạn 30/9/2021 14:01:15 UTC.
Loại hình gợi ý: two views (07-two-views): cùng chuỗi 3 ô ở giữa, hai client hai bên với trust store khác nhau, đường kiểm tra của mỗi client tô màu (node / err).
-->
<picture>
  <source media="(prefers-color-scheme: dark)" srcset="figures/chuoi-va-cau-dark.png">
  <img src="figures/chuoi-va-cau-light.png" alt="Cùng một chuỗi chứng chỉ: client có root mới dừng ở root mới và thành công; client chỉ có root cũ đi lên root cũ đã hết hạn và thất bại" width="666">
</picture>

## Thực hành

Công cụ `pki-lab` (chạy trong lb, xem `lab/bin/pki-lab`) đổi bộ chứng chỉ mà lb gửi cho client.

```bash
./netlab sh lb       # terminal 1: đổi chứng chỉ
./netlab sh client   # terminal 2: kiểm tra
```

Lệnh kiểm tra dùng xuyên bài (trong client), in chuỗi chứng chỉ server gửi và kết luận của OpenSSL:

```bash
echo | openssl s_client -connect shop.lab:443 -servername shop.lab -CAfile /pki/ca.crt 2>/dev/null \
  | grep -E '^ *[0-9] s:|^ *i:|^Verify return code'
```

### Bước 1: chứng chỉ hết hạn

Trong lb: `pki-lab het-han`. Trong client:

```bash
curl -sS --cacert /pki/ca.crt https://shop.lab
```

```
curl: (60) SSL certificate OpenSSL verify result: certificate has expired (10)
```

Cách theo dõi trước khi chuyện này xảy ra: lấy chứng chỉ server đang gửi và hỏi "còn hạn ít nhất 30 ngày nữa không?" (2592000 giây):

```bash
echo | openssl s_client -connect shop.lab:443 -servername shop.lab 2>/dev/null \
  | openssl x509 -noout -subject -enddate -checkend 2592000; echo "exit=$?"
```

```
subject=CN=shop.lab
notAfter=Jan  1 00:00:00 2025 GMT
Certificate will expire
exit=1
```

Mã thoát `1`: đưa thẳng lệnh này vào cron hay hệ thống giám sát. Với chứng chỉ chuẩn của lab (`pki-lab chuan`), lệnh trả `Certificate will not expire`, `exit=0`.

### Bước 2: thiếu mắt xích

Trong lb: `pki-lab thieu-trung-gian`. lb giờ dùng chuỗi Root → Intermediate → shop.lab, nhưng **chỉ gửi** chứng chỉ shop.lab.

```bash
curl -sS --cacert /pki/ca.crt https://shop.lab
```

```
curl: (60) SSL certificate OpenSSL verify result: unable to get local issuer certificate (20)
```

Lệnh kiểm tra chuỗi:

```
 0 s:CN=shop.lab
   i:CN=NetLab Intermediate CA
Verify return code: 21 (unable to verify the first certificate)
```

Server gửi **một** chứng chỉ, do `NetLab Intermediate CA` ký (`i:`). Client tin `NetLab Root CA` nhưng không có intermediate, nên không nối được chuỗi.
Đây chính là lỗi "Chrome chạy, app lỗi". Python cũng không cứu được:

```
python: [SSL: CERTIFICATE_VERIFY_FAILED] certificate verify failed: unable to get local issuer certificate (_ssl.c:1085)
```

Trong lb: `pki-lab du-chuoi` (gửi leaf + intermediate). Kiểm tra lại:

```
 0 s:CN=shop.lab
   i:CN=NetLab Intermediate CA
 1 s:CN=NetLab Intermediate CA
   i:CN=NetLab Root CA
Verify return code: 0 (ok)
```

Hai chứng chỉ, mỗi cái do cái tiếp theo ký, cái cuối do root mà client tin ký. Đây là cấu hình đúng: file `fullchain.pem` của certbot, hay "certificate chain" khi upload lên load balancer, chứa chính phần này.

### Bước 3: root cũ hết hạn, kiểu Let's Encrypt 2021

Trong lb: `pki-lab root-doi`. Lab dựng lại đúng cấu trúc năm 2021:

| Trong lab | Let's Encrypt 2021 |
|---|---|
| `NetLab Old Root` (hết hạn 1/1/2025) | DST Root CA X3 |
| `NetLab Root X2` (root mới, tự ký) | ISRG Root X1 |
| `NetLab Root X2` bản do Old Root ký (cross-sign) | ISRG Root X1 cross-signed by DST Root CA X3 |
| `NetLab R4` | R3 |

lb gửi leaf + R4 + bản cross-sign. Xem chuỗi:

```bash
echo | openssl s_client -connect shop.lab:443 -servername shop.lab -CAfile /pki/alt/root-cu.crt 2>/dev/null \
  | grep -E '^ *[0-9] s:|^ *i:|^Verify return code'
```

```
 0 s:CN=shop.lab
   i:CN=NetLab R4
 1 s:CN=NetLab R4
   i:CN=NetLab Root X2
 2 s:CN=NetLab Root X2
   i:CN=NetLab Old Root
Verify return code: 10 (certificate has expired)
```

Giờ hai client, **cùng server, cùng chuỗi**, chỉ khác trust store:

```bash
echo "client mới:"; curl -sS --cacert /pki/alt/root-moi.crt https://shop.lab | head -1
echo "client cũ:";  curl -sS --cacert /pki/alt/root-cu.crt  https://shop.lab | head -1
```

```
client mới:
Xin chào từ web1 (10.20.0.11)
client cũ:
curl: (60) SSL certificate OpenSSL verify result: certificate has expired (10)
```

Client mới gặp `NetLab Root X2` (mắt xích 2), thấy nó **có sẵn** trong trust store, dừng ở đó: thành công. Client cũ không biết Root X2, đi tiếp theo cầu lên `NetLab Old Root`, gặp root đã hết hạn: thất bại.

> Lab không tái hiện được lỗi riêng của OpenSSL 1.0.2 (có cả root mới mà vẫn hỏng): OpenSSL hiện đại ưu tiên root trong trust store trước (`trusted first`). Nếu hệ thống của bạn còn OpenSSL 1.0.x, image Docker hay runtime lâu không cập nhật, hoặc thiết bị nhúng không bao giờ được vá, hãy coi chúng là "client cũ" của bài này. (Android cũ là trường hợp đặc biệt: Android bỏ qua ngày hết hạn của root, nên năm 2021 Let's Encrypt cố ý giữ cầu cross-sign tới 2024 cho Android trước 7.1.1. ([Let's Encrypt][le-android]))

Dọn dẹp, trong lb: `pki-lab chuan`.

## Phá thử

- Bật `pki-lab het-han` rồi gọi bằng `curl -k`. "Chạy" rồi đấy, nhưng bạn vừa tắt cái gì (bài 05)? Tìm trong codebase của mình xem có `verify=False`, `rejectUnauthorized: false`, `InsecureSkipVerify` nào không.
- Ở bước 2, thêm intermediate vào phía **client** thay vì server: `cat /pki/ca.crt /pki/alt/intermediate.crt > /tmp/ca+inter.crt` rồi `curl --cacert /tmp/ca+inter.crt https://shop.lab`. Chạy không? Vì sao đây là cách "sửa" tệ khi bạn là chủ server?

## Áp vào hệ thống của bạn

- **Giám sát ngày hết hạn của mọi chứng chỉ** bạn phụ thuộc, kể cả những chứng chỉ "không phải của website": mTLS giữa các service, chứng chỉ ký token, chứng chỉ trong thiết bị/phần mềm của bên thứ ba (Ericsson, Teams). `openssl x509 -checkend` là đủ để bắt đầu.
- **Tự động gia hạn** (ACME/certbot, cert-manager, ACM) và **giám sát cả việc gia hạn**. Tự động hoá hỏng âm thầm còn nguy hiểm hơn làm tay.
- **Luôn gửi fullchain.** Kiểm tra bằng `openssl s_client`, không kiểm bằng trình duyệt: trình duyệt che lỗi thiếu intermediate.
- **Biết trust store của client:** image Docker cũ, JVM cũ, thiết bị IoT. Một ngày nào đó root của CA bạn dùng sẽ đổi.

## Tự kiểm tra

<details><summary>1. Website chạy trên Chrome nhưng service Python của bạn báo <code>unable to get local issuer certificate</code>. Nghi gì đầu tiên?</summary>

Server không gửi intermediate. Chrome tự tải mắt xích còn thiếu (AIA), Python/OpenSSL thì không. Kiểm bằng `openssl s_client -connect ... -servername ...` xem server gửi mấy chứng chỉ. Sửa ở server: gửi fullchain.
</details>

<details><summary>2. Vì sao root CA hết hạn lại chỉ làm hỏng một phần client?</summary>

Mỗi client có trust store riêng. Client đã có root mới thì dừng ở root mới, không cần tới root cũ. Chỉ client **chỉ** biết root cũ (hoặc có cách dựng chuỗi đặc biệt như OpenSSL 1.0.2) mới đi lên root cũ đã hết hạn.
</details>

<details><summary>3. Trong một chuỗi leaf → intermediate → root, mắt xích nào hết hạn thì gây lỗi?</summary>

Bất kỳ mắt xích nào trên đường kiểm tra mà client dùng. Let's Encrypt 2021 có cả hai: R3 cũ (intermediate) hết hạn ngày 29/9, DST Root CA X3 (root) hết hạn ngày 30/9.
</details>

<details><summary>4. Bằng lời của bạn: server cần gửi gì, client cần có gì, để kiểm chứng chỉ thành công?</summary>

Server gửi chứng chỉ của nó cộng mọi intermediate cần thiết. Client có sẵn root đã ký mắt xích trên cùng. Mọi mắt xích phải còn hạn, chữ ký đúng, và tên trong leaf khớp tên client gọi.
</details>

## Thuật ngữ

| Thuật ngữ | Nghĩa trong bài này |
|---|---|
| Leaf certificate | Chứng chỉ của chính website (`shop.lab`) |
| Intermediate CA | CA trung gian do root ký, ký cho leaf |
| Trust store | Danh sách root mà client tin, khác nhau giữa các hệ điều hành và runtime |
| Fullchain | Leaf + mọi intermediate, thứ server phải gửi |
| Cross-sign | Một CA ký cho CA khác, làm cầu nối cho client chưa biết root mới |
| AIA fetching | Trình duyệt tự tải intermediate còn thiếu, thư viện thường không làm |
| `-checkend N` | Hỏi OpenSSL: chứng chỉ có hết hạn trong N giây tới không? |

## Nguồn

- [le]: Let's Encrypt, *DST Root CA X3 Expiration (September 2021)*. https://letsencrypt.org/docs/dst-root-ca-x3-expiration-september-2021/
- [ossl]: OpenSSL blog, *Old Let's Encrypt Root Certificate Expiry and OpenSSL 1.0.2* (13/9/2021). https://mirror.openssl-library.org/post/2021-09-13-letsencryptrootcertexpire/
- [helme]: Scott Helme, *Let's Encrypt root expiration post-mortem*. https://scotthelme.co.uk/lets-encrypt-root-expiration-post-mortem/
- [eric]: Ericsson, *Update on software issue impacting certain customers* (6/12/2018). https://www.ericsson.com/en/press-releases/2018/12/update-on-software-issue-impacting-certain-customers
- [reg]: The Register (báo chí), O2 outage, 6/12/2018. https://www.theregister.com/2018/12/06/ericsson_o2_telefonica_uk_outage/
- [tc]: TechCrunch (báo chí), *Microsoft Teams has been down this morning*, 3/2/2020. https://techcrunch.com/2020/02/03/microsoft-teams-has-been-down-this-morning/
- [moz]: Mozilla, *Intermediate CA Preloading*. https://wiki.mozilla.org/Security/CryptoEngineering/Intermediate_Preloading
- [curl]: curl-users mailing list, 12/2018. https://curl.se/mail/archive-2018-12/0005.html

[le]: https://letsencrypt.org/docs/dst-root-ca-x3-expiration-september-2021/
[le-android]: https://letsencrypt.org/2020/12/21/extending-android-compatibility/
[ossl]: https://mirror.openssl-library.org/post/2021-09-13-letsencryptrootcertexpire/
[helme]: https://scotthelme.co.uk/lets-encrypt-root-expiration-post-mortem/
[eric]: https://www.ericsson.com/en/press-releases/2018/12/update-on-software-issue-impacting-certain-customers
[reg]: https://www.theregister.com/2018/12/06/ericsson_o2_telefonica_uk_outage/
[tc]: https://techcrunch.com/2020/02/03/microsoft-teams-has-been-down-this-morning/
[moz]: https://wiki.mozilla.org/Security/CryptoEngineering/Intermediate_Preloading
[curl]: https://curl.se/mail/archive-2018-12/0005.html

Bài trước: [← 13 · MTU blackhole](../13-mtu/README.md) · Về [bản đồ](../00-ban-do/README.md) · Tiếp theo: [15 · Tự dựng mạng container →](../15-container-tay/README.md)
