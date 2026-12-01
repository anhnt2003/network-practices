# ĐÁP ÁN - đừng đọc trước khi tự điều tra.
# Sự cố 4: router mất luật NAT. Gói tin đi ra internet vẫn mang IP nguồn 10.10.1.10,
# máy chủ nhận được, trả lời về 10.10.1.10 - một IP private mà internet không biết đường tới.
SYMPTOM="Không vào được gì cả, kể cả DNS. Ping router 10.10.1.1 vẫn được."
ex router iptables -t nat -F POSTROUTING
ex router conntrack -F >/dev/null 2>&1 || true
