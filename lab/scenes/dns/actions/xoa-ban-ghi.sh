# Xoá bản ghi api.shop.lab khỏi vùng shop.lab (giống "automation" ghi đè thành bản ghi rỗng)
ex auth sh -c 'sed -i "/^api.shop.lab/d" /var/lib/nsd/shop.lab.zone && pkill -HUP nsd'
echo "Đã xoá bản ghi api.shop.lab trên máy chủ có thẩm quyền (auth 10.50.0.4)."
