# ĐÁP ÁN - đừng đọc trước khi tự điều tra.
# Sự cố 2: chủ shop khai báo sai bản ghi DNS: shop.lab -> 203.0.113.81 (không có máy nào).
# Resolver hỏi lại máy chủ có thẩm quyền (cache đã xoá) nên client nhận IP sai.
SYMPTOM="curl https://shop.lab đứng vài giây rồi báo 'Failed to connect'. Hôm qua vẫn chạy."
ex dns-auth sh -c 'echo "203.0.113.81 shop.lab" > /etc/lab-zone.hosts && pkill -HUP dnsmasq'
ex dns-resolver pkill -HUP dnsmasq
