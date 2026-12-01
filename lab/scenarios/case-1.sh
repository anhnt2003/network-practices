# ĐÁP ÁN - đừng đọc trước khi tự điều tra.
# Sự cố 1: client mất default route. Mọi thứ ngoài mạng lan đều "Network unreachable".
# Bẫy: curl báo "Could not resolve host" nên trông như lỗi DNS, nhưng gói DNS còn chưa rời được máy.
SYMPTOM="curl https://shop.lab báo 'Could not resolve host'. Ping router 10.10.1.1 vẫn được."
ex client ip route del default
