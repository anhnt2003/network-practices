# Postmortem và giới hạn production: dữ kiện đã xác minh

Thu thập ngày 2026-11-30. Mọi dữ kiện dưới đây đều lấy từ trang đã thực sự mở (WebFetch/curl) trong phiên research này.

Quy ước:
- `[n]` trỏ tới URL ở mục "Nguồn" của từng topic.
- Trích dẫn tiếng Anh trong ngoặc kép là nguyên văn (có thể bị cắt ngắn).
- **(tính toán)** = con số tự suy ra từ dữ kiện của nguồn, nguồn không ghi trực tiếp.
- **(suy luận)** = nhận định dùng cho thiết kế lab, không phải dữ kiện của nguồn.
- **(nguồn phụ)** = báo chí hoặc blog bên thứ ba, không phải postmortem hay tài liệu chính thức.
- Những gì không xác minh được nằm ở mục **"Không xác minh được"** cuối file.

---

## 1. Facebook mất khỏi Internet: 4/10/2021

**Cơ chế**: lệnh bảo trì cắt toàn bộ backbone. Các DNS server ở site nhỏ có quy tắc an toàn: không thấy data center thì tự rút quảng bá BGP. Vì vậy chúng tự xoá mình khỏi Internet dù vẫn đang chạy.

- Trong một job bảo trì thường lệ, một lệnh được chạy "with the intention to assess the availability of global backbone capacity". Lệnh này vô tình cắt mọi kết nối backbone, làm các data center của Facebook mất kết nối với nhau trên toàn cầu [1].
- Công cụ audit lẽ ra phải chặn lệnh đó: "a bug in that audit tool prevented it from properly stopping the command." [1]
- Backbone gồm "tens of thousands of miles of fiber-optic cables crossing the globe and linking all our data centers." [1]
- Vì sao DNS rút BGP: "One of the jobs performed by our smaller facilities is to respond to DNS queries." Các DNS server này tự tắt quảng bá BGP khi chính chúng không nói chuyện được với data center, vì đó là dấu hiệu mạng không khỏe. Khi backbone mất, chúng "declare themselves unhealthy and withdraw those BGP advertisements." Kết quả: "our DNS servers became unreachable even though they were still operational." [1]
- Công cụ nội bộ hỏng theo: "the total loss of DNS broke many of the internal tools we'd normally use to investigate and resolve outages like this." [1] Bài ngày 4/10 viết rằng sự cố "impacted many of the internal tools and systems we use in our day-to-day operations" [2].
- Khôi phục chậm:
  - "Our primary and out-of-band network access was down, so we sent engineers onsite." [1]
  - Phần cứng được thiết kế "to be difficult to modify even when you have physical access to them" [1].
  - Bật lại phải làm từ từ, vì tải điện có thể dao động hàng "tens of megawatts". Facebook đã tập các "storm" drill cho tình huống này [1].
- Nguyên nhân gốc theo Facebook: "a faulty configuration change on our end". Facebook không có bằng chứng dữ liệu người dùng bị lộ [2].
- Timeline từ phía Cloudflare (UTC) [3]:
  - ~15:40: đỉnh thay đổi routing từ Facebook (AS32934).
  - 15:50: facebook.com ngừng phân giải được trên 1.1.1.1.
  - 15:58: "Facebook had stopped announcing the routes to their DNS prefixes".
  - ~21:00: BGP hoạt động trở lại, đỉnh lúc 21:17.
  - 21:20: phân giải lại được trên 1.1.1.1.
  - 21:28: Facebook kết nối lại với Internet, DNS hoạt động lại.
  - Tổng cộng khoảng **5 giờ 48 phút** (tính toán, 15:40–21:28 UTC).
- Prefix: Cloudflare chạy route-views cho `185.89.218.0/23` và `129.134.30.0/23`, cả hai trả "% Network not in table". Khối `129.134.0.0/17` vẫn được route, nhưng không dùng được vì không có DNS [3].
- Hiệu ứng lên resolver toàn cầu [3]:
  - 1.1.1.1, 8.8.8.8 và các resolver lớn khác "started issuing (and caching) SERVFAIL responses".
  - Ứng dụng "won't accept an error for an answer and start retrying, sometimes aggressively", nên resolver phải gánh "30x more queries than usual".
  - Đây là ví dụ retry storm phụ.
- Ý cho lab (suy luận): mô phỏng anycast DNS + health-check withdraw. Khi một "safety rule" cục bộ gặp sự cố toàn cục, nó biến thành tự sát.

Nguồn:
1. https://engineering.fb.com/2021/10/05/networking-traffic/outage-details/ (Santosh Janardhan, 5/10/2021)
2. https://engineering.fb.com/2021/10/04/networking-traffic/outage/
3. https://blog.cloudflare.com/october-2021-facebook-outage/ ("Understanding how Facebook disappeared from the Internet", Celso Martinho & Tom Strickx, 4/10/2021)
4. (nguồn phụ, về badge) https://sfist.com/2021/10/04/facebook-employee-id-badges-werent-even-working-so-they-couldnt-get-in-to-fix-the-outage

---

## 2. AWS us-east-1: DynamoDB DNS, 19–20/10/2025

Tiêu đề bài: "Summary of the Amazon DynamoDB Service Disruption in the Northern Virginia (US-EAST-1) Region" [1].

**Cơ chế**: race condition giữa hai DNS Enactor. Một Enactor bị chậm ghi đè plan mới bằng plan cũ, rồi tiến trình clean-up xoá chính plan cũ đó. Kết quả là record DNS của endpoint vùng bị **rỗng**.

- Cửa sổ ảnh hưởng: **11:48 PM PDT 19/10 → 2:20 PM PDT 20/10**, khoảng 14 giờ 32 phút (tính toán). Có 3 giai đoạn [1]:
  - DynamoDB: 11:48 PM → 2:40 AM.
  - NLB: 5:30 AM → 2:09 PM.
  - EC2 launch: 2:25 AM → 10:36 AM. Lỗi kết nối của một số instance mới hết hẳn lúc 1:50 PM.
- Root cause: "a latent race condition in the DynamoDB DNS management system". Nó tạo ra "an incorrect empty DNS record for the service's regional endpoint (dynamodb.us-east-1.amazonaws.com) that the automation failed to repair." [1]
- Kiến trúc [1]:
  - **DNS Planner** theo dõi sức khoẻ và capacity của các load balancer, rồi sinh "DNS plan" (tập LB + trọng số).
  - **DNS Enactor** áp plan bằng transaction lên Route 53. Có 3 Enactor, chạy "redundantly and fully independently in three different Availability Zones".
- Diễn biến race [1]:
  1. Enactor A bị chậm bất thường khi retry cập nhật endpoint.
  2. Planner tiếp tục sinh plan mới. Enactor B áp plan mới nhất rất nhanh, rồi chạy clean-up xoá các plan "much older" so với plan nó vừa áp.
  3. Cùng lúc đó, A áp plan cũ của nó và ghi đè plan mới. Bước kiểm tra "plan có mới hơn không" chỉ chạy một lần lúc A bắt đầu, nên lúc này nó "was stale by this time due to the unusually high delays in Enactor processing".
  4. Clean-up của B xoá plan cũ đó, nên mọi IP của endpoint vùng bị gỡ. Hệ thống rơi vào trạng thái không nhất quán và phải có người can thiệp tay.
- Khắc phục DNS (PDT, 20/10) [1]:
  - 12:38 AM: xác định DNS là nguồn gốc.
  - 1:15 AM: mitigation tạm.
  - 2:25 AM: khôi phục toàn bộ thông tin DNS.
  - 2:32 AM: global tables bắt kịp.
  - Khách hàng chỉ kết nối lại được "as cached DNS records expired" trong khoảng 2:25–2:40 AM. Đây là ví dụ cache làm chậm phục hồi (xem topic 3).
- EC2: DropletWorkflow Manager (DWFM) quản lý server vật lý ("droplet") bằng lease. Việc kiểm tra trạng thái của nó phụ thuộc DynamoDB [1]:
  - Từ 11:48 PM, lease lần lượt hết hạn.
  - 2:25 AM, DynamoDB hồi phục và DWFM cố lập lại lease hàng loạt. Các lần thử bị timeout và DWFM "had entered a state of congestive collapse".
  - Từ 4:14 AM, kỹ sư throttle và restart host DWFM. Đến 5:28 AM mọi lease được lập lại.
  - Sau đó Network Manager bị backlog, nên instance mới launch nhưng chưa có mạng. Lan truyền trở lại bình thường lúc 10:36 AM.
  - Lỗi launch là "insufficient capacity" và "request limit exceeded". Throttle được nới từ 11:23 AM, mọi thứ bình thường lúc 1:50 PM.
- NLB [1]:
  - Instance mới được đưa vào phục vụ trước khi network state lan truyền xong, nên health check chập chờn và node bị rút/thêm vào DNS liên tục (phát hiện 6:52 AM).
  - Health check subsystem quá tải kích hoạt failover DNS theo AZ, làm mất capacity.
  - 9:36 AM tắt automatic health-check failover của NLB, 2:09 PM bật lại.
- Dịch vụ khác bị ảnh hưởng: Lambda, ECS/EKS/Fargate, Connect, STS, IAM sign-in, Redshift (một số cluster đến 4:05 AM 21/10), Support Center [1].
- Hành động sửa [1]:
  - Tắt automation DNS Planner/Enactor của DynamoDB trên toàn thế giới cho đến khi sửa xong race và thêm bảo vệ.
  - NLB: thêm "velocity control" giới hạn capacity bị rút khi failover.
  - DWFM: thêm test suite cho luồng recovery, throttle theo độ dài hàng đợi.
- Ý cho lab (suy luận):
  - Record rỗng (NODATA) được cache ở client/resolver.
  - Health-check flapping.
  - Congestive collapse khi mọi client cùng retry lúc dependency vừa hồi phục (xem topic 8).

Nguồn:
1. https://aws.amazon.com/message/101925/

---

## 3. DNS negative caching

**RFC 2308** (tháng 3/1998, Standards Track, cập nhật RFC 1034/1035) [1]:
- Negative caching là "the storage of knowledge that something does not exist."
- NXDOMAIN là tên khác của RCODE "Name Error". NODATA là "pseudo RCODE": tên tồn tại nhưng không có record cho type được hỏi.
- TTL của câu trả lời phủ định:
  - Server phải đưa SOA của zone vào authority section.
  - TTL được "taken from the minimum of the SOA.MINIMUM field and SOA's TTL".
- Trường SOA MINIMUM: nghĩa cũ ("TTL tối thiểu của zone") "is hereby deprecated". Nghĩa mới chính thức là TTL cho câu trả lời phủ định.
- Khuyến nghị: "Values of one to three hours have been found to work well and would make sensible a default." Còn "Values exceeding one day have been found to be problematic."
  - RFC **không** đặt trần cứng "3 giờ". Nó chỉ nói giới hạn "should not be greater than that applied to positive answers and preferably be tunable".
- SERVFAIL (mục 7.1, tuỳ chọn): resolver "MUST NOT cache it for longer than five (5) minutes". Server "dead" cũng không được đánh dấu quá 5 phút (7.2).

**CoreDNS `cache` plugin** (mặc định trong Kubernetes) [2]:
- TTL tối đa mặc định là 3600 s cho NOERROR và 1800 s cho "denial of existence".
- TTL tối thiểu mặc định 5 s. Lỗi (`error`) không bao giờ được cache.
- Có `serve_stale`, mặc định 1h.

**Sự cố thật có cache làm chậm phục hồi:**
- **Slack DNSSEC, 30/9/2021** [3]:
  - Ảnh hưởng "less than 1% of our online user base", kéo dài "24 hours".
  - Bug ở Route 53: với wildcard record, response NSEC đã ký thiếu thông tin bổ sung.
  - Hệ quả: một resolver công cộng (ví dụ 8.8.8.8) nhận NSEC "không có AAAA" và hiểu thành "tên này không có record nào", nên client không hỏi A nữa. "This NSEC response is cached", tức resolver bị "đầu độc" cho tới khi hết TTL.
  - Sau khi rollback DNSSEC, DS record vẫn còn trong cache: zone `.com` bảo resolver "cache the slack.com DS record for 24h by default". 8.8.8.8 có trần "6h TTL on DS records".
  - Slack phải nhờ resolver công cộng (8.8.8.8, 1.1.1.1) flush cache.
  - Zone thử nghiệm trong bài có SOA minimum 86400.
- **AWS 10/2025**: DNS đã sửa lúc 2:25 AM PDT, nhưng client chỉ hồi phục "as cached DNS records expired" (2:25–2:40 AM) [4].
- **Facebook 2021**: resolver công cộng "issuing (and caching) SERVFAIL responses" [5].

Nguồn:
1. https://www.rfc-editor.org/rfc/rfc2308
2. https://coredns.io/plugins/cache/
3. https://slack.engineering/what-happened-during-slacks-dnssec-rollout/
4. https://aws.amazon.com/message/101925/
5. https://blog.cloudflare.com/october-2021-facebook-outage/

---

## 4. Giới hạn NAT: AWS NAT Gateway và Azure SNAT

### AWS NAT Gateway
- "Each IPv4 address can support up to 55,000 simultaneous connections to each unique destination." [1]
  - "Unique destination" là tổ hợp (IP đích, port đích, protocol).
  - Có thể gắn tối đa 8 IPv4 (1 primary + 7 secondary), tức tối đa 440.000 kết nối đồng thời tới cùng một đích (tính toán).
  - Mặc định chỉ được gắn 2 Elastic IP cho public NAT GW, muốn hơn phải xin tăng quota [1].
- Băng thông 5 Gbps, tự scale tới 100 Gbps. Xử lý 1 triệu pps, tự scale tới 10 triệu pps; "Beyond this limit, a NAT gateway will drop packets." NAT GW dùng port 1024–65535 [1].
- Metric `ErrorPortAllocation`: "The number of times the NAT gateway could not allocate a source port." Giá trị > 0 nghĩa là "too many concurrent connections are open through the NAT gateway" [2].
- Idle timeout [3]:
  - "If a connection that's using a NAT gateway is idle for 350 seconds or more, the connection times out."
  - Sau đó NAT GW "returns an RST packet to any resources behind the NAT gateway that attempt to continue the connection (it does not send a FIN packet)".
  - Cách tránh: gửi thêm traffic, hoặc bật TCP keepalive với chu kỳ < 350 s.
- Metric `IdleTimeoutCount` đếm kết nối chuyển sang idle sau 350 s. Nếu tăng, có thể client "are re-using stale connections" [2].
- Khi không mở thêm được kết nối, AWS khuyên [3]:
  - Thêm NAT GW theo AZ.
  - Giới hạn số kết nối của client.
  - Đóng kết nối idle.
  - Thêm IP phụ ("Each new IPv4 address can support up to 55,000 concurrent connections").
- Các điểm khác [1][3]:
  - NAT GW hỗ trợ MTU 8500, có PMTUD (FRAG_NEEDED / PTB) và MSS clamping.
  - Không hỗ trợ IP fragmentation cho TCP/ICMP.
  - Cảnh báo `tcp_tw_recycle` bật ở server đích sẽ làm hỏng kết nối từ sau NAT.

### Azure Load Balancer SNAT
- Mỗi frontend IP có 64.000 port dùng được cho SNAT [4].
- Bảng cấp phát port mặc định cho 1 frontend IP, theo kích thước backend pool [4]:

  | Số VM | Port SNAT/VM |
  |---|---|
  | 1–50 | 1.024 |
  | 51–100 | 512 |
  | 101–200 | 256 |
  | 201–400 | 128 |
  | 401–800 | 64 |
  | 801–1.000 | 32 |

  - Thêm frontend IP thì tăng port, nhưng trần là 1.024 port/VM.
  - Microsoft: "Don't use default port allocation for production workloads".
- Cấp tay bằng outbound rules: port/instance = số frontend IP × 64K / số backend instance [4].
- Khi cạn port: "New outbound connections to a destination IP fail when port exhaustion occurs." Hướng dẫn là dùng "connection reuse" [4].
- Tái dùng port [4]:
  - TCP: cùng một port SNAT dùng được cho nhiều kết nối tới đích khác nhau (khác IP đích hoặc port đích).
  - UDP: kiểu "port-restricted cone NAT", tốn 1 port cho mỗi IP đích, bất kể port đích.
- Kết nối idle được nhả port sau 4–120 phút, cấu hình qua outbound rules [4].
- Thứ tự khuyến nghị: NAT Gateway ("Best") > IP public trên VM > outbound rules > LB không có outbound rules / default outbound access ("Worst"). Từ 31/3/2026, VNet mới mặc định dùng private subnet [4].
- **App Service** [5]:
  - Mỗi instance được cấp sẵn **128** port SNAT. Load balancer chỉ thu hồi port của kết nối đã đóng "after waiting for four minutes".
  - Triệu chứng: response chậm, 5xx/"Bad Gateway" chập chờn, timeout.
  - Khuyến nghị: connection pool, private/service endpoint, NAT Gateway, giữ dưới 100 kết nối outbound mỗi remote endpoint mỗi instance.
- **Azure NAT Gateway** [6]:
  - 64.512 port SNAT mỗi public IP, tối đa 16 IP (hơn 1 triệu port), cấp phát động.
  - Port đóng bằng FIN phải "cool down" 65 s trước khi tái dùng tới cùng đích.

Nguồn:
1. https://docs.aws.amazon.com/vpc/latest/userguide/nat-gateway-basics.html
2. https://docs.aws.amazon.com/vpc/latest/userguide/metrics-dimensions-nat-gateway.html
3. https://docs.aws.amazon.com/vpc/latest/userguide/nat-gateway-troubleshooting.html
4. https://learn.microsoft.com/en-us/azure/load-balancer/load-balancer-outbound-connections
5. https://learn.microsoft.com/en-us/azure/app-service/troubleshoot-intermittent-outbound-connection-errors
6. https://learn.microsoft.com/en-us/azure/nat-gateway/nat-gateway-snat

---

## 5. Conntrack đầy, và DNS trễ 5 giây trong Kubernetes

### Bảng conntrack (kernel docs) [1]
- `nf_conntrack_buckets` mặc định = tổng RAM / 16384, nhưng không dưới 1024 và không quá 262144 bucket.
- `nf_conntrack_max` mặc định = `nf_conntrack_buckets`. Mỗi entry được chèn hai lần (chiều đi và chiều về).
- Timeout mặc định:

  | sysctl | Mặc định |
  |---|---|
  | `nf_conntrack_tcp_timeout_established` | 432000 s (5 ngày) |
  | `nf_conntrack_tcp_timeout_time_wait` | 120 s |
  | `nf_conntrack_udp_timeout` | 30 s |
  | `nf_conntrack_udp_timeout_stream` | 120 s |

- kube-proxy tự đặt lại các giá trị này [2]:

  | Flag | Mặc định |
  |---|---|
  | `--conntrack-max-per-core` | 32768 |
  | `--conntrack-min` | 131072 |
  | `--conntrack-tcp-timeout-established` | 24h |
  | `--conntrack-tcp-timeout-close-wait` | 1h |

### Báo cáo thật: kubernetes/kubernetes#71261 (mở 20/11/2018) [3]
- Môi trường: K8s 1.12.2, CentOS 7.2, kernel 3.10.
- `dmesg -T` lặp lại `nf_conntrack: table full, dropping packet`.
- Log kube-proxy: "Setting nf_conntrack_max to 786432". Một contributor suy ra con số này tương ứng máy 24 core × 32768 (32×1024) port mỗi core.
- Hậu quả: HTTP health check của pod fail, pod restart liên tục, `ingress-nginx-controller` không dùng được.
- Xử lý: nâng lên 1048576. Khi dùng config file thì phải đặt `conntrack.maxPerCore`, vì flag không có tác dụng.

### DNS trễ 5 giây
- Issue kubernetes#56903 "DNS intermittent delays of 5s", mở 6/12/2017 [4].
  - Người báo thấy lỗi trên K8s 1.6/1.7, không thấy trên 1.5.
  - thockin: "5s is pretty much ALWAYS indicating a DNS timeout, meaning some packet got dropped somewhere."
- Vì sao đúng 5 s: glibc resolver có `timeout` mặc định `RES_TIMEOUT` = 5 giây, `attempts` = 2 [5].
- glibc gửi truy vấn A và AAAA song song "since glibc 2.9", trên cùng một socket [5]. Các option liên quan:
  - `single-request` (glibc 2.10): gửi tuần tự.
  - `single-request-reopen` (glibc 2.9): mở socket mới cho truy vấn thứ hai.
  - `use-vc` (glibc 2.14): ép dùng TCP.
- Race trong conntrack (Ubuntu SRU, Launchpad #1836816) [6]: "There are a number of races in nf_conntrack when multiple packets are sent from the same origin to the same destination". Ví dụ điển hình là A + AAAA gửi cùng lúc từ một socket; gói bị drop dẫn tới timeout 5 s.
  - **Race 1**: hai gói cùng tạo conntrack chưa confirm với tuple giống nhau, gói thứ hai bị drop khi confirm. Sửa bằng commit "netfilter: nf_conntrack: resolve clash for matching conntracks", vào upstream **4.19**.
  - **Race 2**: một entry đã confirm trước khi gói kia gọi `get_unique_tuple()`, nên gói kia nhận reply tuple khác (bị đổi source port). Sửa bằng commit "netfilter: nf_nat: skip nat clash resolution for same-origin entries", vào **5.0**.
- Workaround trong issue #56903 [4]: `dnsPolicy: Default`, NodeLocal DNSCache, giảm `ndots`.
- Tài liệu NodeLocal DNSCache [7]:
  - "Skipping iptables DNAT and connection tracking will help reduce conntrack races and avoid UDP DNS entries filling up conntrack table."
  - Kết nối từ cache lên CoreDNS có thể dùng TCP, nhờ đó tránh "DNS timeouts usually up to 30s (3 retries + 10s timeout)".
- Race SNAT liên quan, với TCP (bài XING): PR Flannel #1001 trích bài XING, mô tả "a race condition in linux which can lead to packages being dropped" [8].
  - Bản sửa được merge là PR #1040 "Use --random-fully when creating MASQ rules" (25/9/2018), cần iptables 1.6.2.

Nguồn:
1. https://docs.kernel.org/networking/nf_conntrack-sysctl.html
2. https://kubernetes.io/docs/reference/command-line-tools-reference/kube-proxy/
3. https://github.com/kubernetes/kubernetes/issues/71261
4. https://github.com/kubernetes/kubernetes/issues/56903
5. https://man7.org/linux/man-pages/man5/resolv.conf.5.html
6. https://bugs.launchpad.net/ubuntu/+source/linux/+bug/1836816
7. https://kubernetes.io/docs/tasks/administer-cluster/nodelocaldns/
8. https://github.com/flannel-io/flannel/pull/1001

---

## 6. Cạn ephemeral port và TIME_WAIT

- `ip_local_port_range` mặc định là "32768 and 60999" [1], tức 28.232 port ("60999+1-32768=28232" theo Cloudflare [3]).
- TIME_WAIT trên Linux là hằng số biên dịch, **không phải sysctl** [2]:
  - `#define TCP_TIMEWAIT_LEN (60*HZ) /* how long to wait to destroy TIME-WAIT state, about 60 seconds */`
  - **Hay nhầm**: `tcp_fin_timeout` (60 s) là timeout của **FIN_WAIT_2**, không phải TIME_WAIT [1].
- `tcp_tw_reuse` có các giá trị 0 = tắt, 1 = bật toàn cục, 2 = chỉ loopback. Mặc định hiện tại là **2** [1]. Có thêm `tcp_tw_reuse_delay` mặc định 1000 ms [1].
- `tcp_tw_recycle` không còn trong tài liệu sysctl hiện tại [1] (đã kiểm tra toàn văn bằng grep). AWS vẫn cảnh báo nó làm hỏng kết nối đi qua NAT [6].
- `ip_local_port_range`: kernel khuyên hai đầu mút nên khác tính chẵn lẻ, "one even and one odd value" [1].
- Tốc độ tối đa ước tính (tính toán, gần đúng): 28.232 port / 60 s ≈ **470 kết nối mới/giây** bền vững tới cùng (IP đích, port đích) từ một IP nguồn. Điều này chỉ đúng khi phía client là bên đóng trước (giữ TIME_WAIT) và không có `tw_reuse`.
- **Cloudflare, "How to stop running out of ephemeral ports…"** (Marek Majkowski, 2/2/2022) [3]:
  - `connect()` trả `EADDRNOTAVAIL` khi hết ephemeral port. Ví dụ trong bài: SSH vào localhost báo "Cannot assign requested address".
  - Kết nối được định danh bằng 4-tuple. `bind()` trước `connect()` thì kernel phải giữ riêng cặp (IP nguồn, port nguồn), vì nó chưa biết socket sẽ `listen()` hay không.
  - Khuyến nghị: dùng `IP_BIND_ADDRESS_NO_PORT` khi buộc phải bind-before-connect, và ưu tiên kết nối sống lâu.
  - Tác giả gọi việc diệt socket TIME_WAIT là "generally a bad idea".
- **Heroku incident #930** (11/8/2016, latency routing EU; bài của Lex Neva & Fred Hebert) [4]:
  - Erlang VM gọi `bind()` tới 0.0.0.0:0 trước `connect()`, nên router nhận `EADDRINUSE` ngay cả khi chưa mở tới 65536 kết nối. TIME_WAIT giữ thêm port "for only a minute or two".
  - Sửa: đặt `SO_REUSEADDR` trước `bind()` (`{reuseaddr, true}` trong Erlang), vá trong thư viện proxy Vegur.
- **Bluesky, outage tháng 4/2026** (Jim Calabro, bài 10/4/2026) [5]:
  - Endpoint `GetPostRecord` thiếu giới hạn concurrency, là "the only endpoint in the entire system that was missing it".
  - Một service nội bộ mới gửi dưới 3 request/giây, nhưng mỗi request có thể chứa "15-20 _thousand_ URIs". Mỗi URI dial memcached trên loopback, nên socket đóng dồn vào TIME_WAIT và "exhaust all available ports".
  - Log mẫu trong bài: `dial tcp 127.32.0.1:0->127.0.0.1:11211: bind: address already in use`.
  - Vòng xoáy kéo theo:
    - Log hàng triệu dòng/giây.
    - Số OS thread của Go tăng từ 150 lên 1500.
    - GC pause dài và OOM.
    - Khi restart, service không mở được kết nối mới vì port vẫn kẹt TIME_WAIT.
  - Ảnh hưởng: "~1/2 our users for about 8 hours", chập chờn.
  - Sửa tạm: dialer bind vào một IP loopback ngẫu nhiên (127.x.x.x) để nới không gian 4-tuple. Sửa gốc: `group.SetLimit(50)`.
- Lưu ý cho lab (suy luận): `connect()` thuần khi hết port trả `EADDRNOTAVAIL` ("Cannot assign requested address"). Bind-before-connect thì thường trả `EADDRINUSE` ("Address already in use"), như ở Heroku và Bluesky.

Nguồn:
1. https://docs.kernel.org/networking/ip-sysctl.html
2. https://raw.githubusercontent.com/torvalds/linux/master/include/net/tcp.h
3. https://blog.cloudflare.com/how-to-stop-running-out-of-ephemeral-ports-and-start-to-love-long-lived-connections/
4. https://www.heroku.com/blog/sockets-in-a-bind/
5. https://pckt.blog/b/jcalabro/april-2026-outage-post-mortem-219ebg2
6. https://docs.aws.amazon.com/vpc/latest/userguide/nat-gateway-troubleshooting.html

---

## 7. Lệch keep-alive idle timeout gây 502 chập chờn

- **AWS ALB** [1]:
  - Idle timeout mặc định **60 s**, dải 1–4000 s.
  - AWS khuyến nghị: "configure the idle timeout of your application to be larger than the idle timeout configured for the load balancer". Nếu không, khi app đóng TCP "ungracefully", ALB có thể gửi request trước khi nhận được gói báo đóng, "then the load balancer sends an HTTP 502 Bad Gateway error to the client."
  - Riêng "HTTP client keepalive duration" (phía client) mặc định 3600 s, dải 60–604800 s.
- Trang troubleshooting của ALB, mục 502 [2]:
  - "The target closed the connection with a TCP RST or a TCP FIN while the load balancer had an outstanding request to the target. Check whether the keep-alive duration of the target is shorter than the idle timeout value of the load balancer."
  - 504 xảy ra khi không kết nối được tới target trong 10 s, hoặc target không trả lời trước khi hết idle timeout.
- **Node.js `server.keepAliveTimeout`**:
  - Có từ v8.0.0. Mặc định **5000 ms** ở các bản phát hành tới v26 [3].
  - Socket timeout thực tế = `keepAliveTimeout` + `keepAliveTimeoutBuffer`. `keepAliveTimeoutBuffer` có từ v24.6.0/v22.19.0, mặc định 1000 ms, nhằm giảm `ECONNRESET` [3].
  - **Thay đổi mới**: PR nodejs/node#62782 "http: increase keepAliveTimeout default to 65 seconds" (Tim Perry), merge 26/4/2026, nhãn semver-major. Thay đổi nằm trong changelog **Node.js 27.0.0-alpha** (2026-10-29) [4][5].
    - `doc/api/http.md` trên nhánh main đã ghi `Default: 65000` [5].
    - Trang nodejs.org/api hiện tại đang mâu thuẫn: mục property ghi 5000, còn mục `createServer` options ghi 65000 [3].
  - Các mặc định liên quan [3]:
    - `headersTimeout` = min(`requestTimeout`, 60000).
    - `requestTimeout` = 300000 (từ v18).
    - `http.globalAgent` bật keep-alive với timeout 5 s từ v19.
- **Blog kỹ thuật**: Ivan Velichko (iximiuz), "Reverse proxy, HTTP keep-alive timeout, and sporadic HTTP 502s" (30/9/2021, cập nhật 5/5/2024) [6]:
  - Cơ chế: "the proxy starts writing a request into a connection that is being closed by the upstream".
  - Bài kể hai sự cố production: app Node.js sau AWS ALB, và app Python uWSGI sau Traefik.
  - Cách sửa: "Make sure the upstream (application) idle connection timeout is longer than the downstream (proxy) connection timeout."
- **nginx đã đổi mặc định từ 1.29.7 (24/3/2026)** [7][8]:
  - Upstream `keepalive` "enabled by default", tối đa 32 kết nối idle mỗi worker.
  - `proxy_http_version` mặc định thành 1.1, và header "Connection" "is not sent by default anymore".
  - Upstream `keepalive_timeout` mặc định 60 s.
  - Trước 1.29.7 mặc định là HTTP/1.0 + `Connection: close`, nên không tái dùng kết nối tới upstream nếu không cấu hình.
  - Lưu ý: trang `ngx_http_proxy_module` vẫn liệt kê mặc định `proxy_set_header Connection close;`, mâu thuẫn với CHANGES.
  - Ý cho lab (suy luận): nginx ≥1.29.7 đứng trước Node ≤26 (5 s) tái hiện được race này mà không cần cấu hình gì thêm.

Nguồn:
1. https://docs.aws.amazon.com/elasticloadbalancing/latest/application/edit-load-balancer-attributes.html
2. https://docs.aws.amazon.com/elasticloadbalancing/latest/application/load-balancer-troubleshooting.html
3. https://nodejs.org/api/http.html
4. https://github.com/nodejs/node/pull/62782
5. https://raw.githubusercontent.com/nodejs/node/main/doc/api/http.md (và commit log của file này trên GitHub API)
6. https://iximiuz.com/en/posts/reverse-proxy-http-keep-alive-and-502s/
7. https://nginx.org/en/CHANGES
8. https://nginx.org/en/docs/http/ngx_http_upstream_module.html

---

## 8. Timeout và retry storm

- **AWS Builders' Library, "Timeouts, retries, and backoff with jitter"** [1]. Trang hiện chuyển hướng sang builder.aws.com, chỉ ghi tác giả là "Marc", ngày 5/12/2019.
  - Chọn timeout: chấp nhận một tỉ lệ timeout nhầm (ví dụ 0.1%) rồi lấy percentile latency tương ứng của downstream (ví dụ p99.9).
  - "Retries are “selfish.”" Retry có thể "delay recovery by keeping the load high long after the original issue is resolved."
  - "If each layer retries independently, the load on the database will increase 243x, making it unlikely to ever recover." Ví dụ trong bài có 5 tầng; 243 = 3^5 (tính toán).
  - Khuyến nghị:
    - Retry tại "a single point in the stack".
    - Giới hạn retry cục bộ bằng token bucket.
    - Exponential backoff có trần, cộng jitter.
    - "APIs with side effects aren't safe to retry unless they provide idempotency."
    - Circuit breaker "introduce modal behavior into systems that can be difficult to test".
- **AWS us-east-1, 7/12/2021** (bài 10/12/2021) [2]:
  - 7:30 AM PST, một hoạt động tự động scale capacity của một dịch vụ trong mạng AWS chính kích hoạt hành vi bất thường ở rất nhiều client trong mạng nội bộ.
  - Kết quả là "a large surge of connection activity that overwhelmed the networking devices" giữa hai mạng. Latency và lỗi tăng, dẫn tới "even more connection attempts and retries".
  - Các client này vốn có backoff đã được test kỹ, nhưng "a latent issue prevented these clients from adequately backing off during this event".
  - Monitoring nội bộ cũng mất.
  - Mốc thời gian: DNS nội bộ hết lỗi lúc 9:28 AM; 1:34 PM congestion "significantly improved"; 2:22 PM "all network devices fully recovered".
  - Sửa: tắt hoạt động scale gây ra sự cố, sửa lỗi backoff (dự kiến trong khoảng 2 tuần).
- **AWS EBS us-east-1, 21/4/2011** [3]:
  - 12:47 AM PDT, một thay đổi mạng chuyển nhầm traffic sang mạng dự phòng dung lượng thấp.
  - Các node EBS mất replica và đồng loạt tìm chỗ re-mirror, gây ra "re-mirroring storm".
  - Control plane bị "thread starvation". Khoảng 13% volume trong AZ bị "stuck", và 0.07% không khôi phục được ở trạng thái nhất quán.
- Ví dụ khác đã có ở trên:
  - DWFM "congestive collapse" (AWS 2025, topic 2).
  - Resolver gánh "30x more queries than usual" vì app retry (Facebook 2021, topic 1).
- **nginx `ngx_http_proxy_module`** [4]:
  - `proxy_connect_timeout 60s`: "this timeout cannot usually exceed 75 seconds".
  - `proxy_read_timeout 60s` và `proxy_send_timeout 60s` tính giữa **hai lần đọc/ghi liên tiếp**, không phải cho toàn bộ response/request.
  - `proxy_next_upstream` mặc định là `error timeout`. Với `non_idempotent`: "normally, requests with a non-idempotent method (POST, LOCK, PATCH) are not passed to the next server if a request has been sent to an upstream server (1.9.13)". Muốn retry các request này phải bật rõ option.
  - "passing a request to the next server is only possible if nothing has been sent to a client yet."
  - `proxy_next_upstream_tries 0` và `proxy_next_upstream_timeout 0` (từ 1.7.5) có nghĩa là **không giới hạn**.
  - Suy luận cho lab: với mặc định này, một GET bị timeout có thể được thử lần lượt trên mọi upstream, mỗi lần tối đa 60 s.

Nguồn:
1. https://aws.amazon.com/builders-library/timeouts-retries-and-backoff-with-jitter/ (chuyển hướng tới https://builder.aws.com/content/3EumjoZascWd1oZiEgL8ORlv3qE/timeouts-retries-and-backoff-with-jitter)
2. https://aws.amazon.com/message/12721/
3. https://aws.amazon.com/message/65648/
4. https://nginx.org/en/docs/http/ngx_http_proxy_module.html

---

## 9. MTU và PMTUD blackhole

- **AWS EC2** [1]:
  - "All EC2 instance types support 1500 MTU." Mọi instance type thế hệ hiện tại hỗ trợ jumbo frame **9001**.
  - Giới hạn 1500 byte áp cho: traffic qua internet gateway, qua VPN, và giữa các Region nếu không qua transit gateway.
  - Giới hạn 8500 byte áp cho traffic qua inter-region VPC peering.
  - "If packets are over their MTU limit, they are fragmented, or they are dropped if the `Don't Fragment` flag is set".
  - "An internet gateway in your VPC will forward packets up to 1500 bytes only."
- PMTUD trên AWS [1]:
  - IPv4 dùng ICMP "Destination Unreachable: Fragmentation Needed and Don't Fragment was Set" (Type 3, Code 4). IPv6 dùng "Packet Too Big" (Type 2).
  - Chỉ nhận được ICMP này khi kết nối được tracked, hoặc untracked, hoặc security group cho phép ICMP inbound.
  - Network ACL chặn ICMP vẫn làm hỏng PMTUD dù security group cho phép.
- NAT Gateway: MTU 8500, hỗ trợ PMTUD, ép MSS clamping. Instance ra Internet qua NAT GW không nên để MTU > 1500 [2].
- **Overhead overlay của Calico** [3]:

  | Encapsulation | Header |
  |---|---|
  | IP-in-IP | 20 byte |
  | VXLAN IPv4 | 50 byte |
  | VXLAN IPv6 | 70 byte |
  | WireGuard IPv4 | 60 byte |
  | WireGuard IPv6 | 80 byte |

  - Mạng 1500 cho VXLAN IPv4 = 1450. Mạng 9001 (AWS jumbo) cho VXLAN IPv4 = 8951.
  - Calico tự dò MTU theo mặc định.
- **Flannel VXLAN**: code tạo thiết bị VXLAN đặt `MTU: devAttrs.MTU - 50` [4]. Ví dụ `subnet.env` trong tài liệu: `FLANNEL_MTU=1450` [5].
- **Cloudflare, "Path MTU discovery in practice"** (Marek Majkowski, 4/2/2015) [6]:
  - ICMP black hole là "A situation when a router drops packets but for some reason can't deliver relevant ICMP messages."
  - Ở Cloudflare, ECMP hash TCP theo 4-tuple, nhưng với ICMP chỉ "hashes only (src ip, dst ip)". Vì vậy gói "Packet Too Big" có thể tới nhầm server, và người dùng IPv6 qua tunnel bị ảnh hưởng.
  - Giải pháp: daemon `pmtud` "broadcast ICMP MTU messages to all servers".
  - Tạm thời: hạ MTU IPv6 xuống 1280 và bật PMTUD kiểu RFC 4821 cho IPv4.

Nguồn:
1. https://docs.aws.amazon.com/AWSEC2/latest/UserGuide/network_mtu.html
2. https://docs.aws.amazon.com/vpc/latest/userguide/nat-gateway-basics.html
3. https://docs.tigera.io/calico/latest/networking/configuring/mtu
4. https://raw.githubusercontent.com/flannel-io/flannel/master/pkg/backend/vxlan/device.go
5. https://raw.githubusercontent.com/flannel-io/flannel/master/Documentation/configuration.md
6. https://blog.cloudflare.com/path-mtu-discovery-in-practice/

---

## 10. Sự cố chứng chỉ

### Let's Encrypt: DST Root CA X3 hết hạn (30/9/2021)
- "DST Root CA X3 will expire on September 30, 2021." [1]
  - Scott Helme ghi giờ hết hạn: "Sep 30 14:01:15 2021 UTC" [2].
  - Sự cố bắt đầu từ sớm hơn: intermediate **R3** hết hạn lúc "29 September 2021 19:21:40 UTC" [2].
- Client nào hỏng và vì sao:
  - Thiết bị không có ISRG Root X1 trong trust store (không được cập nhật, ví dụ iPhone 4, HTC Dream) [1].
  - **OpenSSL 1.0.x**: "a quirk in certificate verification means that even clients that trust ISRG Root X1 will fail" [1].
    - OpenSSL giải thích: 1.0.2 "always prefers the untrusted chain". Nó đi theo nhánh do server gửi (ISRG Root X1 bản cross-sign) lên DST Root CA X3 đã hết hạn, thay vì dùng ISRG Root X1 tự ký có sẵn trong trust store [3].
    - Workaround [3]:
      - Xoá DST Root CA X3 khỏi trust store.
      - Dùng `-trusted_first` / `X509_V_FLAG_TRUSTED_FIRST`.
      - Cho server phục vụ chuỗi "alternate" không có cross-sign. Cái giá là một số Android cũ không tin chuỗi này.
  - Android: "Android has intentionally chosen not to use the notAfter field of trust anchors". Let's Encrypt vì thế dùng cross-sign ISRG Root X1 ← DST Root CA X3 kéo dài tới "early 2024" cho Android "prior to 7.1.1" [4].
    - Sau đó cross-sign hết hạn ngày 30/9/2024. Let's Encrypt ngừng phục vụ nó mặc định từ 8/2/2024, khi đó "93.9% of the population is running Android 7.1 or above" [5].
- Danh sách sản phẩm bị báo hỏng (Helme) [2]:
  - Sau khi R3 hết hạn: Fortinet, Cisco Umbrella, Catchpoint, BlueCoat, Palo Alto, Guardian Firewall, Monday.com, OPNsense.
  - Sau khi root hết hạn: OVH, Shopify, Heroku, Netlify, Cloudflare, AWS, DigitalOcean và nhiều sản phẩm khác.
  - IIS vẫn tiếp tục gửi R3 đã hết hạn, restart server thì hết.

### Microsoft Teams, 3/2/2020 (chỉ có nguồn phụ)
- Microsoft 365 Status (được báo chí trích): "We've determined that an authentication certificate has expired causing, users to have issues using the service." Sau đó: "We've initiated the deployment of the updated certificate and are monitoring service health as the fix progresses." [6][7]
- Bắt đầu khoảng 8:30 AM ET theo TechCrunch [6]. SiliconANGLE viết "around three hours" [8].

### Ericsson / O2 UK, 6/12/2018
- Thông cáo Ericsson (6/12/2018) [9]:
  - Sự cố nằm ở node lõi **SGSN-MME**, "two specific software versions" (bài không nêu tên phiên bản).
  - "An initial root cause analysis indicates that the main issue was an expired certificate in the software versions installed with these customers."
  - Phần lớn khách hàng được khôi phục trong ngày 6/12.
  - CEO Börje Ekholm: phần mềm lỗi "is being decommissioned".
- The Register (nguồn phụ) [10]:
  - Khoảng "32 million people were without cellular service".
  - Các MVNO dùng mạng O2 cũng bị: GiffGaff, Sky Mobile, Lyca, Tesco Mobile.
  - O2 dự kiến khôi phục 4G trước 3 giờ sáng thứ Sáu.

### Thiếu intermediate: vì sao browser chạy mà curl/openssl lỗi
- Mozilla [11]: khi website cấu hình sai, các browser khác "connects to the CA" ngay lúc đó để tải intermediate. Cách này "delays the connection and reveals the website the user is connecting to". Firefox thay vào đó **preload** toàn bộ intermediate CA đã biết [12].
- Python docs list (2017) [13]:
  - "Browsers universally support AIA chasing/fetching, as do a number of underlying OS libraries, such as Secure Transport (macOS) and schannel (Windows)."
  - "OpenSSL leaves it up to the applications themselves to perform chasing."
  - Lưu ý: câu "universally" không đúng với Firefox, vì Firefox preload chứ không fetch.
- curl (Daniel Stenberg, được trích trên curl-users 2018) [14]: browser cache intermediate còn curl thì không. AIA cho browser biết nơi tải chứng chỉ còn thiếu, và curl không hỗ trợ cơ chế này.

Nguồn:
1. https://letsencrypt.org/docs/dst-root-ca-x3-expiration-september-2021/
2. https://scotthelme.co.uk/lets-encrypt-root-expiration-post-mortem/ (8/10/2021)
3. https://mirror.openssl-library.org/post/2021-09-13-letsencryptrootcertexpire/ (blog OpenSSL 13/9/2021; URL gốc openssl.org đã chuyển hướng và trả 404)
4. https://letsencrypt.org/2020/12/21/extending-android-compatibility/
5. https://letsencrypt.org/2023/07/10/cross-sign-expiration/
6. https://techcrunch.com/2020/02/03/microsoft-teams-has-been-down-this-morning/amp/ (nguồn phụ)
7. https://www.theregister.com/2020/02/03/teams_down/ (nguồn phụ)
8. https://siliconangle.com/2020/02/03/microsoft-teams-went-offline-3-hours-morning/ (nguồn phụ)
9. https://www.ericsson.com/en/press-releases/2018/12/update-on-software-issue-impacting-certain-customers
10. https://www.theregister.com/2018/12/06/ericsson_o2_telefonica_uk_outage/ (nguồn phụ)
11. https://wiki.mozilla.org/Security/CryptoEngineering/Intermediate_Preloading
12. https://blog.mozilla.org/security/2020/11/13/preloading-intermediate-ca-certificates-into-firefox/
13. https://mail.python.org/pipermail/docs/2017-May/031522.html
14. https://curl.se/mail/archive-2018-12/0005.html

---

## 11. Mạng container: cổng publish và firewall (bài 15)

- **Docker Engine v28** (blog Docker, 28/2/2025, tác giả Tim Welsh) [1]:
  - Điều kiện trước bản 28: `net.ipv4.ip_forward` bật, chuỗi `FORWARD` toàn hệ thống để `ACCEPT`, và "Another machine on the same LAN (or an attached subnet) routed traffic to the container's IP address."
  - Ví dụ trong bài: kẻ tấn công 10.0.0.2, máy Docker 10.0.0.3, container 172.17.0.2; `ip route add 172.17.0.2/32 via 10.0.0.3` rồi `nc 172.17.0.2 3306`.
  - Phạm vi: chỉ cùng link hoặc có route tới dải RFC1918, "did not affect machines across the public internet". "Docker Desktop is **not** affected."
  - Thay đổi: Docker "explicitly drop[s] unsolicited inbound traffic to each container's internal IP unless that port was explicitly published." Bài blog không nêu tên bảng/chuỗi, không có dòng luật.
  - Cách quay lại hành vi cũ: `"ip-forward-no-drop": true` trong daemon.json, hoặc mạng có `com.docker.network.bridge.gateway_mode_ipv4=nat-unprotected`.
- **moby/moby#45610** [2]: "Publishing ports explicitly to private networks should not be accessible from LAN hosts", mở 25/5/2023, nhãn kind/bug, area/networking, area/security, milestone 28.0.0, đã đóng. Repro: `docker run --rm -d -p 127.0.0.1:8081:80 traefik/whoami`, máy cùng LAN thêm route tới 172.17.0.0/16 và 127.0.0.1 qua máy Docker, bật `route_localnet`, rồi curl được. Trang không ghi ngày đóng.
- **Docker docs, packet filtering and firewalls** [3]: "Docker routes container traffic in the `nat` table, which means that packets are diverted before it reaches the `INPUT` and `OUTPUT` chains that ufw uses", "effectively ignoring your firewall configuration".
- **Docker docs, iptables** [4]:
  - Chuỗi bảng filter: `DOCKER-USER`, `DOCKER-FORWARD`, `DOCKER`, `DOCKER-BRIDGE`, `DOCKER-INTERNAL`, `DOCKER-CT`, `DOCKER-INGRESS`; bảng nat có `DOCKER`.
  - "When packets arrive to the `DOCKER-USER` chain, they have already passed through a Destination Network Address Translation (DNAT) filter."
  - Khớp theo đích gốc: `iptables -I DOCKER-USER -p tcp -m conntrack --ctorigdst 198.51.100.2 --ctorigdstport 80 -j ACCEPT`.
  - Gói gọi thẳng IP container: "dropped by a rule in the `raw` table's `PREROUTING` chain, which is processed before the `filter` table".
  - Khi Docker tự bật IP forwarding thì đặt policy `FORWARD` của bảng filter thành `DROP`.
- **Quan sát trên máy dựng lab** (OrbStack, Docker Engine 29.4.0, `./netlab scene container do soi-docker`): mỗi bridge có `-A DOCKER ! -i br-X -o br-X -j DROP` sau các luật `ACCEPT` cho cổng đã publish, `DOCKER-CT` cho gói trả lời, và `MASQUERADE -s <subnet> ! -o br-X`. Bảng raw trống. `DOCKER-USER` có `-j ACCEPT` (không phải luật Docker tự thêm; nhiều khả năng do OrbStack, chưa xác minh).

Nguồn:
1. https://www.docker.com/blog/docker-engine-28-hardening-container-networking-by-default/
2. https://github.com/moby/moby/issues/45610
3. https://docs.docker.com/engine/network/packet-filtering-firewalls/
4. https://docs.docker.com/engine/network/firewall-iptables/

---

## Không xác minh được

1. **Facebook: nhân viên không vào được toà nhà vì badge hỏng.** Chỉ có SFist, trích tweet của Sheera Frenkel (NYT). Facebook không xác nhận, và có post khác nói badge vẫn chạy. Hai postmortem của Facebook không nhắc tới badge. Nếu dùng trong bài thì ghi là "báo chí đưa tin".
2. **Bài blog Weave "Racy conntrack and DNS lookup timeouts"**: không mở được. Domain weave.works chuyển hướng tới một domain lạ nên đã không theo; web.archive.org bị chặn. Phần race được xác minh qua Launchpad #1836816 thay thế. Vẫn chưa xác minh:
   - "Race thứ 3" (DNAT tới hai pod kube-dns khác nhau).
   - Bộ đếm `insert_failed` trong `conntrack -S`.
3. **Bài XING "A reason for unexplained connection timeouts on Kubernetes/Docker"**: không mở được (tech.xing.com bị chặn, bản PDF mirror không đọc được). Chỉ xác minh được gián tiếp qua PR Flannel #1001 và #1040.
4. **NodeLocal DNSCache dùng IP 169.254.20.10**: không thấy trong phần trang đã đọc. Trang chỉ khuyên dùng dải link-local.
5. **Microsoft Teams**: không có PIR chính thức của Microsoft. Thời lượng (2–3 giờ) và giờ bắt đầu chỉ có từ báo chí, và các báo không khớp nhau. The Register ghi "around 1pm", có lẽ theo giờ UK.
6. **Ericsson**: tên hai phiên bản phần mềm; chi tiết SoftBank Nhật Bản (chỉ thấy trong snippet tìm kiếm, chưa mở trang); con số "32 triệu" chỉ từ The Register.
7. **Let's Encrypt**: ngưỡng trust store cụ thể của Apple (macOS/iOS), Windows và Java đối với ISRG Root X1. Trang Let's Encrypt đã đọc không nêu.
8. **Android không làm AIA fetching**: chỉ thấy ở snippet của thesslstore.com (trang trả 403).
9. **Thông báo lỗi chính xác của `openssl s_client`/curl khi thiếu intermediate** (ví dụ "unable to get local issuer certificate"): chưa lấy từ nguồn nào trong phiên này. Lab sẽ tự tái hiện.
10. **Azure Load Balancer/NAT Gateway: "idle timeout mặc định 4 phút"**: trang đã đọc chỉ ghi port được nhả "after 4 to 120 minutes" (LB) và App Service thu hồi port sau 4 phút. Chưa xác minh con số mặc định của TCP idle timeout trên NAT Gateway.
11. **Lý do kỹ thuật của việc Node.js đổi `keepAliveTimeout` lên 65 s** (cho khớp với LB 60 s): trang PR đã đọc không nêu. Bản Node.js stable đầu tiên mang thay đổi này (27.0.0) cũng chưa xác minh, mới thấy trong changelog alpha.
12. **Bluesky**: con số "từ ~65.000 lên hàng triệu" chỉ có ở tóm tắt của ilert, bài gốc không có. Câu "Cannot assign requested address" không xuất hiện trong bài gốc, bài chỉ có `bind: address already in use`.
13. **AWS Builders' Library**: họ tên tác giả (thường được biết là Marc Brooker). Trang builder.aws.com chỉ hiện "Marc".
14. **Dòng `-A DOCKER-USER -j ACCEPT` trên OrbStack**: thấy trên máy dựng lab, không phải hành vi mặc định Docker mô tả. Chưa tìm được tài liệu OrbStack xác nhận ai thêm và vì sao.
15. **Sự cố cụ thể "database lộ ra Internet vì Docker bỏ qua ufw"**: chỉ có bài viết cá nhân và hướng dẫn của bên thứ ba, không có postmortem chính thức. Bài 15 chỉ trích tài liệu Docker và mô tả đây là kịch bản điển hình.
