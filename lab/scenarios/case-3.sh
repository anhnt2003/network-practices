# ĐÁP ÁN - đừng đọc trước khi tự điều tra.
# Sự cố 3: firewall trên router lặng lẽ VỨT (DROP) mọi gói TCP tới cổng 443.
# HTTP (cổng 80) vẫn chạy. Gói SYN đi vào router rồi biến mất: không ai trả lời -> timeout.
SYMPTOM="https://shop.lab treo rồi timeout, nhưng http://shop.lab vẫn vào được."
ex router iptables -I FORWARD -p tcp --dport 443 -j DROP
