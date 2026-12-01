# ĐÁP ÁN - đừng đọc trước khi tự điều tra.
# Sự cố 6: cả web1 và web2 đều tắt máy. Mạng thông hoàn toàn tới lb, TLS vẫn bắt tay được,
# nhưng lb gọi ra phía sau thì không ai trả lời trong 2 giây (proxy_connect_timeout)
# -> lb tự trả về 504 Gateway Time-out. Hai backend bị đánh dấu hỏng (max_fails=1), nên trong
# 10 giây sau lb trả 502 ngay ("no live upstreams").
SYMPTOM="Trang shop.lab hiện '504 Gateway Time-out' sau vài giây chờ. Tải lại thì báo ngay '502 Bad Gateway'."
dc stop web1 web2 >/dev/null 2>&1
