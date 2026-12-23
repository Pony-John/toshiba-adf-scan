#!/bin/bash
# =====================================================================
# scan.sh — 东芝 e-STUDIO 2010AC 进纸器(ADF) 扫描 → PDF
#
# 设计原则：全部由人工显式控制。脚本不做任何空白页/墨迹识别，绝不自动删页。
#
# 用法：
#   scan 1                 单页：进纸器只吃最上面 1 张 → 单页 PDF
#   scan 单面              多页单面：一摞连续进纸（扫描仪 ADF 单面模式）→ 多页 PDF
#   scan 双面              多页双面：一摞双面进纸（扫描仪 ADF 双面模式）→ 多页 PDF
#   （也接受英文：scan single | scan simplex | scan duplex）
#   双面模式约定：奇数页=正面，偶数页=背面；背面会自动比正面多转 180° 摆正
#
# 可选项：
#   -d, --dir DIR          本次输出到指定目录（默认见下面 OUT_DIR）
#   -r, --dpi N            分辨率 100/150/200/300/600（默认 300）
#   --gray                 灰度（默认彩色）
#   --drop-last[=N]        丢弃扫描结果的最后 N 页（默认 N=1），再合成 PDF。
#                          用途：双面文档电子页码为奇数时，末尾那张背面空白页——
#                          你人工确认后加这个参数，等同"用 PDF 工具删末页"。
#                          不接受自动判断，删不删完全由你决定。
#   -h, --help             显示本帮助
#
# 可用环境变量覆盖默认值：
#   SCAN_OUT_DIR  SCAN_DPI  SCAN_MODE  SCAN_JPEG_QUALITY
#   SCAN_DEVICE   SCAN_W_MM  SCAN_H_MM
# =====================================================================

# ------------------------- 默认配置（按需修改这里） -------------------------
OUT_DIR="${SCAN_OUT_DIR:-$HOME/扫描PDF}"          # 输出目录
DPI="${SCAN_DPI:-300}"                            # 分辨率
COLOR_MODE="${SCAN_MODE:-Color}"                  # Color 或 Gray
DEVICE="${SCAN_DEVICE:-airscan:e0:TOSHIBA e-STUDIO2010AC}"
SCAN_W_MM="${SCAN_W_MM:-297}"                     # ADF 进纸方向宽 297mm（A4 横放）
SCAN_H_MM="${SCAN_H_MM:-210}"                     # ADF 进纸方向高 210mm
JPEG_Q="${SCAN_JPEG_QUALITY:-88}"                 # PDF 内嵌 JPEG 质量
ROT_FRONT="${SCAN_ROT_FRONT:--90}"                # 正面（及单面/单页）旋转角度：-90=逆时针90°
ROT_BACK="${SCAN_ROT_BACK:-90}"                   # 双面模式背面：-90 基础上再转 180° 摆正（=顺时针90°）
# ---------------------------------------------------------------------------

usage() { sed -n '2,26p' "$0" | sed 's/^# \{0,1\}//'; }

shopt -s nullglob
MODE=""; DROP_LAST=0
while [ $# -gt 0 ]; do
  case "$1" in
    1|single|单页|--single)   MODE=single ;;
    单面|simplex|s|--simplex) MODE=simplex ;;
    双面|duplex|d|--duplex)   MODE=duplex ;;
    -d|--dir)                 OUT_DIR="$2"; shift ;;
    -r|--dpi)                 DPI="$2"; shift ;;
    --gray)                   COLOR_MODE=Gray ;;
    --color)                  COLOR_MODE=Color ;;
    --drop-last)              DROP_LAST=1 ;;
    --drop-last=*)            DROP_LAST="${1#*=}" ;;
    去末页|--去末页)          DROP_LAST=1 ;;
    去末页=*|--去末页=*)      DROP_LAST="${1#*=}" ;;
    -h|--help)                usage; exit 0 ;;
    *) echo "未知参数：$1（用 -h 看帮助）"; exit 1 ;;
  esac
  shift
done
[ -z "$MODE" ] && { usage; exit 1; }
case "$DROP_LAST" in ''|*[!0-9]*) echo "✗ --drop-last 的 N 必须是非负整数，当前：$DROP_LAST"; exit 1 ;; esac

TMP=$(mktemp -d "${TMPDIR:-/tmp}/scan.XXXXXX")
trap 'rm -rf "$TMP"' EXIT

# ---------------------------- 1. 进纸器扫描 ----------------------------
# 单面/双面 = 直接告诉扫描仪用哪个进纸来源（eSCL InputSource）
SRC="ADF"; BATCH_COUNT=""
case "$MODE" in
  single)  SRC="ADF";        BATCH_COUNT="--batch-count=1" ;;
  simplex) SRC="ADF" ;;
  duplex)  SRC="ADF Duplex" ;;
esac

echo "▶ 开始扫描（模式=$MODE  来源=$SRC  ${DPI}dpi  $COLOR_MODE）…"
scanimage -d "$DEVICE" --source "$SRC" --resolution "$DPI" --mode "$COLOR_MODE" \
          -l 0 -t 0 -x "$SCAN_W_MM" -y "$SCAN_H_MM" \
          --format=png --batch="$TMP/raw-%03d.png" $BATCH_COUNT >"$TMP/scan.log" 2>&1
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
# 只按 --drop-last 参数显式丢弃末尾页；不做任何内容判断
if [ "$DROP_LAST" -gt 0 ]; then
  if [ "$DROP_LAST" -ge "$n" ]; then
    echo "✗ --drop-last=$DROP_LAST 不小于扫描页数 $n，拒绝生成空 PDF"
    exit 4
  fi
  echo "  ↳ 按 --drop-last=$DROP_LAST 丢弃最后 $DROP_LAST 页（原第 $((n-DROP_LAST+1))–$n 页），保留前 $((n-DROP_LAST)) 页"
  pages=( "${pages[@]:0:$((n-DROP_LAST))}" )
  n=$((n-DROP_LAST))
fi

# ------------------- 3. 逐页 旋正(A4竖版) + 转 JPEG -------------------
# ADF 出图是横版：正面逆时针转 90° 摆正；双面模式的背面（偶数页）在此基础上再转 180°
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
ts=$(date +%Y%m%d_%H%M%S)
OUT="$OUT_DIR/扫描_${ts}.pdf"
[ -e "$OUT" ] && OUT="$OUT_DIR/扫描_${ts}_$$.pdf"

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
pdfinfo "$OUT" 2>/dev/null | grep -E '^Pages|^Page size' | sed 's/^/  /'