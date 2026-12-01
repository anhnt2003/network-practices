# ĐÁP ÁN - đừng đọc trước khi tự điều tra.
# Sự cố 5: lb có firewall CHỦ ĐỘNG TỪ CHỐI (REJECT, trả về RST) cổng 443.
# So với sự cố 3: lần này lỗi đến ngay lập tức - có ai đó đã trả lời "không".
SYMPTOM="https://shop.lab báo lỗi ngay lập tức, không chờ. http://shop.lab vẫn vào được."
ex lb iptables -I INPUT -p tcp --dport 443 -j REJECT --reject-with tcp-reset
