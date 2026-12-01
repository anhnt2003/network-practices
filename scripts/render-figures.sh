#!/usr/bin/env bash
# Render lại hình minh hoạ từ spec JSON bằng drawing-excalidraw-figures.
#   ./netlab figures                       -> mọi hình trong lessons/*/figures/
#   ./netlab figures lessons/02-dns        -> chỉ hình của một bài
# Mỗi spec <ten>.json sinh ra: <ten>.excalidraw, <ten>.svg, <ten>-light.png, <ten>-dark.png
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
VE="$ROOT/tools/drawing-excalidraw-figures/scripts/ve.py"
PY="${PYTHON:-$ROOT/.venv/bin/python}"

if [ ! -f "$VE" ]; then
  echo "Chưa có tools/drawing-excalidraw-figures. Chạy: git submodule update --init"; exit 1
fi
if [ ! -x "$PY" ]; then
  echo "Chưa có Python 3.11+ trong .venv. Xem README, mục 'Vẽ thêm hình'."; exit 1
fi

target="${1:-$ROOT/lessons}"
specs=()
while IFS= read -r f; do specs+=("$f"); done < <(find "$target" -path '*/figures/*.json' ! -name '*.labels.json' | sort)
[ "${#specs[@]}" -gt 0 ] || { echo "Không tìm thấy spec nào trong $target"; exit 0; }

"$PY" "$VE" "${specs[@]}"
