# Network Lab: hành trình của một request

Bạn gọi API mỗi ngày. Lab này mở chiếc hộp đen bên dưới, theo ba tầng:

- **Phần 1 · Nền tảng:** một lệnh `curl https://shop.lab` đi qua **sáu chặng** trên một "mini internet" bảy máy chạy bằng Docker ngay trên laptop của bạn. Mỗi bài zoom vào một chặng.
- **Phần 2 · Đào sâu qua sự cố thật:** mỗi bài đào sâu một cơ chế (BGP, DNS đầy đủ, NAT, keep-alive, retry, MTU, chứng chỉ) bằng cách **tái hiện trong lab** một sự cố có thật ở Facebook, AWS, Cloudflare, Slack, Let's Encrypt...
- **Phần 3 · Bên dưới container:** tự làm lại bằng tay những gì Docker và Kubernetes làm với mạng, rồi tái hiện những cái bẫy có thật mà chúng để lại.

Bài nào cũng có hình vẽ tay giải thích, lệnh thật để gõ, output thật lấy từ lab, và một thứ để **phá thử**.

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="lessons/00-ban-do/figures/hanh-trinh-dark.png">
  <img src="lessons/00-ban-do/figures/hanh-trinh-light.png" alt="Bản đồ lab: request đi từ client qua router, hỏi DNS, tới lb rồi tới web1/web2, đánh số 6 chặng" width="666">
</picture>

**Dành cho:** dev dùng HTTP hằng ngày nhưng chưa thật sự hiểu bên dưới, và muốn đi tới mức đọc hiểu được postmortem của các hệ thống lớn. Không cần biết trước gì về mạng, chỉ cần quen dùng terminal.

## Bắt đầu trong 3 lệnh

Cần [Docker](https://docs.docker.com/get-docker/) (Docker Desktop, OrbStack hoặc Colima).

```bash
git clone --recurse-submodules <repo-url> network-practices && cd network-practices
./netlab up              # build image lần đầu ~1 phút, rồi tự kiểm tra cả 6 chặng
./netlab sh client       # vào "laptop" trong lab
```

Trong client:

```bash
curl --cacert /pki/ca.crt https://shop.lab
```

Thấy `Xin chào từ web1 (10.20.0.11)` là lab đã sẵn sàng. Mở [bài 00](lessons/00-ban-do/README.md) để bắt đầu.

Muốn đọc bài trên giao diện web (có tìm kiếm, sáng/tối tự động): `./netlab docs` rồi mở http://localhost:8000.

## Phần 1 · Nền tảng: hành trình của một request

| # | Bài | Bạn sẽ làm gì | Thời gian |
|---|---|---|---|
| 00 | [Bản đồ](lessons/00-ban-do/README.md) | Dựng lab, gửi request đầu tiên, đoán trước 3 câu hỏi | 15' |
| 01 | [IP, subnet, gateway](lessons/01-ip-subnet-gateway/README.md) | Hỏi kernel "gửi gói này cho ai", đếm router bằng TTL, xoá default route | 30' |
| 02 | [DNS](lessons/02-dns/README.md) | Nhìn resolver cache đếm ngược TTL, đổi bản ghi và xem "propagation" thật sự là gì | 30' |
| 03 | [TCP và port](lessons/03-tcp/README.md) | Bắt bắt tay 3 bước bằng tcpdump, phân biệt refused và timeout | 40' |
| 04 | [NAT](lessons/04-nat/README.md) | Xem router đổi IP nguồn ở hai chân, đọc bảng conntrack, tắt NAT | 30' |
| 05 | [HTTP và TLS](lessons/05-http-tls/README.md) | Nghe lén HTTP từ router, xem HTTPS che gì và lộ gì, tự tin một CA | 40' |
| 06 | [Reverse proxy, load balancer](lessons/06-load-balancer/README.md) | Đếm hai kết nối TCP trong một request, tắt một backend | 30' |
| 07 | [Phá và sửa](lessons/07-pha-va-sua/README.md) | 6 sự cố bí ẩn, chỉ có triệu chứng, tự tìm chặng hỏng | 60' |

## Phần 2 · Đào sâu qua sự cố thật

| # | Bài | Cơ chế đào sâu | Sự cố thật được tái hiện | Thời gian |
|---|---|---|---|---|
| 08 | [BGP và anycast](lessons/08-bgp-facebook/README.md) | AS, quảng bá/rút prefix, anycast, health check | Facebook tự xoá mình khỏi Internet, 10/2021 | 50' |
| 09 | [DNS đầy đủ](lessons/09-dns-aws/README.md) | root → TLD → authoritative, glue, negative cache | AWS us-east-1: bản ghi DynamoDB rỗng, 10/2025 | 50' |
| 10 | [Hết port](lessons/10-nat-port/README.md) | SNAT port theo từng đích, conntrack, TIME_WAIT | AWS NAT Gateway, Azure SNAT, Bluesky 2026 | 45' |
| 11 | [Keep-alive lệch nhau](lessons/11-keep-alive/README.md) | Hai đồng hồ idle của một kết nối, FIN/RST, idempotency | 502 chập chờn: ALB + Node.js | 40' |
| 12 | [Timeout và retry](lessons/12-timeout-retry/README.md) | Công cốc, retry amplification, metastable failure, load shedding | AWS 12/2021, AWS 10/2025 | 60' |
| 13 | [MTU blackhole](lessons/13-mtu/README.md) | MTU, MSS, PMTUD, ICMP, MSS clamping | VPN, Kubernetes overlay, AWS jumbo frame | 40' |
| 14 | [Chứng chỉ trong đời thực](lessons/14-chung-chi/README.md) | Chuỗi leaf → intermediate → root, cross-sign, trust store | Let's Encrypt 2021, Ericsson/O2 2018, Teams 2020 | 45' |

## Phần 3 · Bên dưới container

| # | Bài | Cơ chế đào sâu | Sự cố thật được tái hiện | Thời gian |
|---|---|---|---|---|
| 15 | [Tự dựng mạng container](lessons/15-container-tay/README.md) | Network namespace, veth, bridge, `ip_forward`, MASQUERADE, DNAT, thứ tự các chuỗi iptables | Cổng publish lọt qua ufw; Docker trước 28 để LAN gọi cả cổng không publish | 60' |

Bài 08, 09 và 15 chạy trên **cảnh riêng** (`./netlab scene bgp`, `./netlab scene dns`, `./netlab scene container`); các bài còn lại dùng lab chính. Mọi dữ kiện về sự cố đều có nguồn (postmortem gốc, tài liệu chính thức) ở cuối mỗi bài; ghi chú nghiên cứu đầy đủ nằm ở [`lessons/_research/postmortems.md`](lessons/_research/postmortems.md).

Mỗi bài theo cùng một nhịp:

1. **Đoán trước**: vài câu hỏi trước khi đọc. Đoán sai không sao, đó là cách nhớ lâu.
2. **Ý chính**: ngắn, có hình.
3. **Thực hành**: lệnh thật, output thật lấy từ chính lab này.
4. **Phá thử**: làm hỏng một thứ, đoán triệu chứng, kiểm chứng.
5. **Tự kiểm tra**: câu hỏi có đáp án gập lại. Câu cuối luôn là "giải thích lại bằng lời của bạn".

Bài Phần 2 và 3 thêm hai mục: **Câu chuyện thật** (tóm tắt postmortem, có trích nguồn) ở đầu, và **Áp vào hệ thống của bạn** (checklist mang về production) ở cuối.

## Mini internet trong lab

```
   mạng nhà (lan)            "internet"                         datacenter của shop (dc)
   10.10.1.0/24              203.0.113.0/24                     10.20.0.0/24

   client 10.10.1.10         dns-resolver 203.0.113.53          web1 10.20.0.11
     │                       dns-auth     203.0.113.54          web2 10.20.0.12
     │                       lb           203.0.113.80 ──────── lb   10.20.0.2
   router 10.10.1.1 ──────── router       203.0.113.10
```

Mọi máy dùng chung một image Alpine có sẵn `ip`, `dig`, `curl`, `tcpdump`, `iptables`, `conntrack`, `nc`, `openssl`, cộng FRR (BGP), unbound và NSD (DNS), Python (app giả lập) cho Phần 2.
Mỗi máy chạy một script nhỏ trong [`lab/nodes/`](lab/nodes/) để đóng đúng vai của nó; script có chú thích tiếng Việt, đọc được như một phần của bài học.

## Lệnh `./netlab`

| Lệnh | Làm gì |
|---|---|
| `./netlab up` / `down` | Bật / tắt lab |
| `./netlab sh [máy]` | Mở shell trong một máy (mặc định `client`) |
| `./netlab map` | In bản đồ và IP thực tế |
| `./netlab check` | Kiểm tra nhanh từng chặng của `curl https://shop.lab` |
| `./netlab logs <máy>` | Xem log của `dns-resolver`, `dns-auth`, `lb`, `web1`... |
| `./netlab stop` / `start <máy>` | Tắt / bật một máy |
| `./netlab break <1-6>` | Gây sự cố bí ẩn (bài 07) |
| `./netlab reset` | Đưa lab về trạng thái sạch |
| `./netlab restart <máy>` | Khởi động lại một máy (xoá hàng đợi, bộ đếm của app) |
| `./netlab do <việc>` | Việc dựng sẵn cho Phần 2, vd `./netlab do client-ports "40000 40009"` |
| `./netlab scene <cảnh> up\|down\|sh [máy]\|logs\|do <việc>\|reset` | Cảnh riêng: `bgp` (bài 08), `dns` (bài 09), `container` (bài 15) |
| `./netlab docs` | Mở trang bài học ở http://localhost:8000 |
| `./netlab figures` | Render lại hình minh hoạ |

## Dùng để dạy người khác

- **Tự học:** Phần 1 khoảng 4-5 giờ, Phần 2 khoảng 5-6 giờ, chia nhiều buổi được. Phần 2 làm theo thứ tự nào cũng được sau khi xong Phần 1.
- **Workshop:** Phần 1 gói trong 2 buổi × 90 phút (00-03, 04-07). Phần 2 hợp với dạng "một sự cố mỗi tuần": cả nhóm đọc phần *Câu chuyện thật*, đoán cơ chế, rồi mới tái hiện trong lab.
- **Phần "Đoán trước" là để hỏi cả phòng**, trước khi ai chạy lệnh. Ghi lại các đáp án khác nhau lên bảng, lát nữa lab sẽ phân xử.
- **Bài 07 chơi theo cặp:** một người `./netlab break N` trên máy người kia mà không nói số, người kia điều tra.
- **Đưa lên web:** repo này là một site [docsify](https://docsify.js.org) sẵn, bật GitHub Pages (hoặc GitLab Pages) ở thư mục gốc là có trang đọc online, không cần build.

## Hình minh hoạ

Mọi hình được vẽ bằng [drawing-excalidraw-figures](https://github.com/nv-minh/drawing-excalidraw-figures) (MIT), nằm ở [`tools/drawing-excalidraw-figures`](tools/drawing-excalidraw-figures) dưới dạng git submodule.
Mỗi hình có một spec JSON ngắn trong `lessons/*/figures/`, render ra bốn file:

| File | Dùng cho |
|---|---|
| `<tên>-light.png`, `<tên>-dark.png` | Hiển thị trong bài (tự đổi theo chế độ sáng/tối) |
| `<tên>.svg` | Nhúng vào trang web khác |
| `<tên>.excalidraw` | Kéo vào [excalidraw.com](https://excalidraw.com) để sửa tay |

Spec có trường `"caption"` là câu "Nhìn hình này, người đọc THẤY ..." và `"source"` trỏ về bài học: tool tự báo nếu hình có con số mà bài học không có.

### Vẽ thêm hình

Cài một lần (cần Node 18+, Python 3.11+, Chrome):

```bash
git submodule update --init
(cd tools/drawing-excalidraw-figures && npm install && npm run bundle)
uv venv --python 3.12 .venv && uv pip install --python .venv/bin/python playwright
#   không có uv: python3.12 -m venv .venv && .venv/bin/pip install playwright
.venv/bin/python tools/drawing-excalidraw-figures/scripts/ve.py --check
```

Rồi:

```bash
./netlab figures                       # render lại mọi hình
./netlab figures lessons/02-dns        # chỉ hình của một bài
```

Quy trình vẽ một hình mới: đọc [`tools/drawing-excalidraw-figures/SKILL.md`](tools/drawing-excalidraw-figures/SKILL.md) (6 bước: xác định người đọc, viết câu "người đọc THẤY...", liệt kê dữ kiện thật, chọn loại hình, chép template trong `examples/`, render và soi cả hai PNG).
Dùng Claude Code hoặc agent khác thì chỉ cần nói: *"đọc tools/drawing-excalidraw-figures/SKILL.md rồi vẽ hình cho ..."*.

## Đóng góp một bài mới

1. Tạo `lessons/NN-ten-bai/README.md` theo nhịp của các bài có sẵn: Đoán trước → Ý chính → Thực hành → Phá thử → Tự kiểm tra → Thuật ngữ.
2. **Chạy thật mọi lệnh trong lab** và dán output thật. Không viết output theo trí nhớ.
3. Nếu cần máy hoặc cấu hình mới, sửa `lab/docker-compose.yml` và `lab/nodes/`, rồi chạy `./netlab reset && ./netlab check`.
4. Hình: thêm spec vào `lessons/NN-ten-bai/figures/`, `./netlab figures lessons/NN-ten-bai`.
5. Thêm bài vào `_sidebar.md` và bảng "Các bài" ở trên.

## Lộ trình tiếp theo

Những chủ đề lab chưa có, theo thứ tự nên học sau Phần 3. Hạ tầng của lab (FRR, unbound, nginx có HTTP/3, Python) đã đủ cho phần lớn chúng:

- **Conntrack trong Kubernetes** (nối tiếp bài 15): Service là DNAT, và DNS qua UDP có race condition trong conntrack làm request trễ đúng 5 giây; NodeLocal DNSCache.
- **TCP dưới độ trễ và mất gói:** `tc netem`, cửa sổ trượt, congestion control, bandwidth-delay product: vì sao tải file qua đường xa lại chậm dù băng thông lớn.
- **HTTP/2 và HTTP/3 (QUIC):** multiplexing, head-of-line blocking, và vì sao HTTP/3 chạy trên UDP.
- **IPv6:** cùng ý tưởng, gần như không cần NAT, và "Packet Too Big" thay cho fragmentation.

## Gặp sự cố khi dựng lab

<details><summary><code>error getting credentials</code> / <code>User canceled the operation</code> khi build (macOS)</summary>

Docker đang hỏi Keychain để lấy thông tin đăng nhập Docker Hub và hộp thoại bị huỷ. Chạy `docker pull alpine:3.24` trong terminal và bấm "Allow" khi macOS hỏi, rồi `./netlab up` lại.
</details>

<details><summary><code>WARNING: ca-cert-orbstack-root.pem ...</code> khi chạy <code>update-ca-certificates</code></summary>

OrbStack tự thêm chứng chỉ của nó vào container. Cảnh báo vô hại, bỏ qua.
</details>

<details><summary>Lab chạy lạ sau khi nghịch nhiều</summary>

`./netlab reset` dựng lại mọi máy từ đầu (giữ nguyên chứng chỉ). Muốn xoá sạch cả chứng chỉ: `cd lab && docker compose down -v`, rồi `./netlab up`.
</details>

<details><summary>Cổng 8000 đã bị dùng khi chạy <code>./netlab docs</code></summary>

Chạy thủ công ở cổng khác: `python3 -m http.server 8001`, mở http://localhost:8001.
</details>

## Cấu trúc repo

```
netlab                     CLI điều khiển lab
lab/
  docker-compose.yml       lab chính: 3 mạng, 7 máy
  Dockerfile               image chung có đủ công cụ mạng
  nodes/*.sh               script đóng vai từng máy (có chú thích)
  bin/                     công cụ Phần 2-3: app.py, loadgen, pool-client, pki-lab, iface-of, app-mode, mini-web, tao-ctr
  scenarios/case-*.sh      6 sự cố của bài 07 (đáp án, đừng đọc trước)
  actions/, overrides/     việc dựng sẵn cho Phần 2 (./netlab do ...)
  scenes/bgp/              cảnh BGP + anycast (bài 08)
  scenes/dns/              cảnh DNS có root, TLD, authoritative (bài 09)
  scenes/container/        cảnh tự dựng mạng container: host privileged + hang-xom (bài 15)
lessons/NN-*/README.md     bài học (00-07 Phần 1, 08-14 Phần 2, 15 Phần 3)
lessons/_research/         ghi chú nghiên cứu postmortem, có nguồn
lessons/NN-*/figures/      spec JSON + hình đã render
index.html, _sidebar.md    trang web docsify
scripts/render-figures.sh  render lại hình
tools/drawing-excalidraw-figures   công cụ vẽ hình (submodule)
```

Dải `203.0.113.0/24` là dải IP dành cho tài liệu (RFC 5737), nên lab không bao giờ trùng với máy thật nào ngoài internet.
