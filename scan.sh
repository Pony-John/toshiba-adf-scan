#!/bin/bash
# =====================================================================
# scan.sh — 东芝 e-STUDIO 2010AC 进纸器(ADF) 扫描 → PDF   v2.0
#
# 设计原则：全部由人工显式控制。脚本不做任何空白页/墨迹识别，绝不自动删页。
# 输出目录硬性锁定：桌面/PDF网络扫描（不支持修改，已有文件只追加不删除）
#
# 用法：
#   scan 1            单面扫描：进纸器整摞走纸（扫描仪 ADF 单面模式）→ 多页 PDF
#   scan 2            双面扫描：进纸器整摞走纸（扫描仪 ADF Duplex 模式）→ 多页 PDF
#   scan 2 -s         双面扫描，并删除 PDF 的最后一页（人工确认后使用，等同删末页）
#   （也接受中文：scan 单面 / scan 双面）
#
# 说明：
#   - 没有“单页”模式：进纸器总是把纸吃完，单页文件就是只放 1 张纸的整摞。
#   - 单面纸误用双面扫描会得到“字、空、字、空”；双面文档奇数页时末尾多一张空白背页，
#     人工确认后加 -s 删除最后一页。脚本不做任何内容检测、绝不自动删页。
#   - 双面模式奇数页=正面，偶数页=背面；背面自动比正面多转 180° 摆正。
#   - 临时可选项：-r N（100/150/200/300/600，默认 300）、--gray（灰度，默认彩色）
# =====================================================================

usage() {
  cat <<'EOF'
scan.sh — 东芝 e-STUDIO 2010AC 进纸器(ADF) 扫描 → PDF

用法：
  scan 1            单面扫描：进纸器整摞走纸（单面模式）→ 多页 PDF
  scan 2            双面扫描：进纸器整摞走纸（双面模式）→ 多页 PDF
  scan 2 -s         双面扫描，并删除 PDF 最后一页（人工确认后使用）

说明：
  - 没有单页/多页的软件模式：进纸器会吃完所有纸，放几张就扫几张。
  - 脚本不做任何空白页/墨迹检测，绝不自动删页；-s 只按你的指令删最后 1 页。
  - 单面纸误用双面扫描会得到“字、空、字、空”，请改用 scan 1 重扫。
  - 双面文档电子页码为奇数时，末尾空白背页可在人工确认后用 scan 2 -s 删除。
  - 输出目录固定为：桌面/PDF网络扫描（按时间命名，已有文件只追加不覆盖）。

可选：
  -r, --dpi N       分辨率 100/150/200/300/600（默认 300）
  --gray            灰度扫描（默认彩色）
  -h, --help        显示本帮助
EOF
}

# ------------------------- 默认配置 -------------------------
DPI="${SCAN_DPI:-300}"                            # 分辨率
COLOR_MODE="${SCAN_MODE:-Color}"                  # Color 或 Gray
JPEG_Q="${SCAN_JPEG_QUALITY:-88}"                 # PDF 内嵌 JPEG 质量
SCAN_W_MM="${SCAN_W_MM:-297}"                     # ADF 进纸方向宽 297mm（A4 横放）
SCAN_H_MM="${SCAN_H_MM:-210}"                     # ADF 进纸方向高 210mm
ROT_FRONT="${SCAN_ROT_FRONT:--90}"                # 正面（及单面）旋转角度：-90=逆时针90°
ROT_BACK="${SCAN_ROT_BACK:-90}"                   # 双面背面：-90 基础上再转 180° 摆正（=顺时针90°）
DEVICE="${SCAN_DEVICE:-}"                         # 留空则自动识别 TOSHIBA e-STUDIO2010AC
# -----------------------------------------------------------

# ------------------- 输出目录：硬性锁定 -------------------
# 位置固定为：桌面/PDF网络扫描。不提供任何参数/环境变量修改入口。
_resolve_desktop() {
  local d=""
  if command -v xdg-user-dir >/dev/null 2>&1; then
    d="$(xdg-user-dir DESKTOP 2>/dev/null)"
  fi
  if [ -z "$d" ] || [ "$d" = "$HOME" ] || [ "$d" = "/" ] || [ "${d#/}" = "$d" ] || [ ! -d "$d" ]; then
    if [ -d "$HOME/桌面" ]; then
      d="$HOME/桌面"
    elif [ -d "$HOME/Desktop" ]; then
      d="$HOME/Desktop"
    elif [ -z "$d" ] || [ "$d" = "$HOME" ] || [ "$d" = "/" ] || [ "${d#/}" = "$d" ]; then
      d="$HOME/桌面"
    fi
  fi
  printf '%s\n' "$d"
}
DESKTOP_DIR="$(_resolve_desktop)"
OUT_DIR="$DESKTOP_DIR/PDF网络扫描"
# -----------------------------------------------------------

shopt -s nullglob
MODE=""; DROP_LAST=0
while [ $# -gt 0 ]; do
  case "$1" in
    1|单面|simplex|s)        MODE=simplex ;;
    2|双面|duplex|d)         MODE=duplex ;;
    -s|--drop-last|去末页)    DROP_LAST=1 ;;
    --drop-last=*)           DROP_LAST="${1#*=}" ;;
    -r|--dpi)                DPI="$2"; shift ;;
    --gray)                  COLOR_MODE=Gray ;;
    --color)                 COLOR_MODE=Color ;;
    -h|--help)               usage; exit 0 ;;
    *) echo "未知参数：$1（用 -h 看帮助）"; exit 1 ;;
  esac
  shift
done
[ -z "$MODE" ] && { usage; exit 1; }
case "$DROP_LAST" in ''|*[!0-9]*) echo "✗ 删除页数必须是非负整数，当前：$DROP_LAST"; exit 1 ;; esac
if [ "$MODE" != duplex ] && [ "$DROP_LAST" -gt 0 ]; then
  echo "✗ 只有双面扫描支持删除末页：请用 scan 2 -s"; exit 1
fi

# 自动识别设备名（airscan 枚举序号可能随机器变化）；失败则回退默认名
if [ -z "$DEVICE" ]; then
  DEVICE="$(timeout 15 scanimage -L 2>/dev/null | sed -n "s/.*device \`\(airscan:[^']*TOSHIBA e-STUDIO2010AC\)'.*/\1/p" | head -n 1)"
  [ -z "$DEVICE" ] && DEVICE="airscan:e0:TOSHIBA e-STUDIO2010AC"
fi

TMP=$(mktemp -d "${TMPDIR:-/tmp}/scan.XXXXXX")
trap 'rm -rf "$TMP"' EXIT

# ---------------------------- 1. 进纸器扫描 ----------------------------
# 单面/双面 = 直接告诉扫描仪用哪个进纸来源（eSCL InputSource）
SRC="ADF"
MODE_NAME="单面扫描件"
if [ "$MODE" = duplex ]; then SRC="ADF Duplex"; MODE_NAME="双面扫描件"; fi

echo "▶ 开始扫描（模式=$MODE  来源=$SRC  ${DPI}dpi  $COLOR_MODE）…"
scanimage -d "$DEVICE" --source "$SRC" --resolution "$DPI" --mode "$COLOR_MODE" \
          -l 0 -t 0 -x "$SCAN_W_MM" -y "$SCAN_H_MM" \
          --format=png --batch="$TMP/raw-%03d.png" >"$TMP/scan.log" 2>&1
rc=$?
pages=( "$TMP"/raw-*.png )
n=${#pages[@]}
if [ "$n" -eq 0 ]; then
  echo "✗ 没有扫到任何页面（scanimage 返回 $rc）"
  echo "  检查：① 进纸器里是否放了纸 ② 纸是否放到位 ③ 设备是否正被别的程序占用"
  echo "  ---- scanimage 输出 ----"; tail -n 8 "$TMP/scan.log"
  exit 2
fi
echo "  已采集 $n 页"

# ------------------------ 2. 可选的「人工指定删末页」 ------------------------
# 只按 -s / --drop-last 参数显式丢弃末尾页；不做任何内容判断
if [ "$DROP_LAST" -gt 0 ]; then
  if [ "$DROP_LAST" -ge "$n" ]; then
    echo "✗ 要删除的页数 $DROP_LAST 不小于扫描页数 $n，拒绝生成空 PDF"
    exit 4
  fi
  echo "  ↳ 按 -s 删除最后 $DROP_LAST 页（原第 $((n-DROP_LAST+1))–$n 页），保留前 $((n-DROP_LAST)) 页"
  pages=( "${pages[@]:0:$((n-DROP_LAST))}" )
  n=$((n-DROP_LAST))
fi

# ------------------- 3. 逐页 旋正(A4竖版) + 转 JPEG -------------------
# ADF 出图是横版：正面/单面逆时针转 90° 摆正；双面模式的背面（偶数页）在此基础上再转 180°
i=0
jpgs=()
for f in "${pages[@]}"; do
  i=$((i+1))
  out="$TMP/page-$(printf '%03d' $i).jpg"
  rot="$ROT_FRONT"
  if [ "$MODE" = duplex ] && [ $((i % 2)) -eq 0 ]; then rot="$ROT_BACK"; fi
  convert "$f" -rotate "$rot" -quality "$JPEG_Q" "$out" || { echo "✗ 第 $i 页图像处理失败"; exit 3; }
  jpgs+=( "$out" )
done

# ------------------------------ 4. 合成 PDF ------------------------------
mkdir -p "$OUT_DIR" || { echo "✗ 无法创建输出目录：$OUT_DIR"; exit 3; }
ts=$(date +%Y.%m.%d_%H.%M.%S)
base="${MODE_NAME}_共${n}页_${ts}"
OUT="$OUT_DIR/${base}.pdf"
k=2
while [ -e "$OUT" ]; do
  OUT="$OUT_DIR/${base}_${k}.pdf"
  k=$((k+1))
done

python3 - "$OUT" "$DPI" "${jpgs[@]}" <<'PYEOF'
import sys, subprocess
out_path = sys.argv[1]; dpi = float(sys.argv[2]); images = sys.argv[3:]
objs = [None, None]
def add(body):
    objs.append(body); return len(objs)
kids = []
for p in images:
    info = subprocess.check_output(['identify', '-format', '%w %h %[colorspace]', p]).decode('utf-8', 'replace').split()
    w, h = int(info[0]), int(info[1]); cs = info[2] if len(info) > 2 else 'sRGB'
    with open(p, 'rb') as fh: data = fh.read()
    csname = '/DeviceGray' if cs.lower().startswith('gray') else '/DeviceRGB'
    img_obj = add(('<< /Type /XObject /Subtype /Image /Width %d /Height %d /ColorSpace %s /BitsPerComponent 8 /Filter /DCTDecode /Length %d >>\nstream\n' % (w, h, csname, len(data))).encode('latin-1') + data + b'\nendstream')
    wpt = w * 72.0 / dpi; hpt = h * 72.0 / dpi
    content = ('q %.2f 0 0 %.2f 0 0 cm /Im0 Do Q\n' % (wpt, hpt)).encode('latin-1')
    cont_obj = add(('<< /Length %d >>\nstream\n' % len(content)).encode('latin-1') + content + b'endstream')
    kids.append(add(('<< /Type /Page /Parent 2 0 R /MediaBox [0 0 %.2f %.2f] /Resources << /XObject << /Im0 %d 0 R >> /ProcSet [/PDF /ImageC] >> /Contents %d 0 R >>' % (wpt, hpt, img_obj, cont_obj)).encode('latin-1')))
objs[0] = b'<< /Type /Catalog /Pages 2 0 R >>'
objs[1] = ('<< /Type /Pages /Kids [%s] /Count %d >>' % (' '.join('%d 0 R' % x for x in kids), len(kids))).encode('latin-1')
out = bytearray(b'%PDF-1.4\n%\xe2\xe3\xcf\xd3\n'); offs = {}
for i, body in enumerate(objs, 1):
    offs[i] = len(out); out += ('%d 0 obj\n' % i).encode('latin-1') + body + b'\nendobj\n'
xref = len(out)
out += ('xref\n0 %d\n0000000000 65535 f \n' % (len(objs) + 1)).encode('latin-1')
for i in range(1, len(objs) + 1):
    out += ('%010d 00000 n \n' % offs[i]).encode('latin-1')
out += ('trailer\n<< /Size %d /Root 1 0 R >>\nstartxref\n%d\n%%%%EOF\n' % (len(objs) + 1, xref)).encode('latin-1')
with open(out_path, 'wb') as fh: fh.write(out)
PYEOF
if [ $? -ne 0 ] || [ ! -s "$OUT" ]; then echo "✗ PDF 生成失败"; exit 5; fi

sz=$(du -h "$OUT" | cut -f1)
echo "✓ 已保存：$OUT （共 $n 页，$sz）"
if command -v pdfinfo >/dev/null 2>&1; then
  pdfinfo "$OUT" 2>/dev/null | grep -E '^Pages|^Page size' | sed 's/^/  /'
fi