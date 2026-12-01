# Khôi phục vùng shop.lab về bản gốc
ex auth sh -c 'cp /lab/zones/shop.lab.zone /var/lib/nsd/shop.lab.zone && pkill -HUP nsd'
echo "Đã khôi phục bản ghi trên auth. Resolver có thể vẫn nhớ câu trả lời 'không có' (negative cache)."
