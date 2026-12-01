#!/usr/bin/env bash
# Hàm dùng chung cho các máy trong lab.

# Docker cho mọi container một default route về máy host (địa chỉ .254 của mỗi mạng),
# và máy host lại biết đường tới MỌI mạng trong lab - kể cả mạng nhà 10.10.1.0/24.
# Internet thật không như vậy: không router nào ngoài kia biết đường tới IP private.
# Gỡ default route để máy này chỉ nói chuyện được với các mạng nó cắm trực tiếp vào.
isolate() {
  ip route del default 2>/dev/null || true
}
