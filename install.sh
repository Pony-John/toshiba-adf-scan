#!/bin/bash
# =====================================================================
# install.sh — 东芝 e-STUDIO 2010AC 网络扫描 一键安装 / 卸载 (v2.0)
#
# 用法：
#   sudo bash install.sh                 安装（或重复执行以更新）
#   sudo bash install.sh --user 用户名   以 root 身份运行时，指定桌面图标所属用户
#   sudo bash install.sh --uninstall     卸载程序（保留扫描 PDF 与 airscan.conf 备份）
#
# 说明：
#   - 只从麒麟官方 apt 源补齐缺失组件，不访问 GitHub / PyPI 等外部网络
#   - 安装缺失包时使用 --no-install-recommends --no-upgrade，并先模拟检查：
#     若会导致任何已装包被升级或卸载，立即中止
#   - 不删除桌面/PDF网络扫描 目录中已有的任何文件
# =====================================================================
set -u

APP_NAME="toshiba-adf-scan"
INSTALL_DIR="/opt/${APP_NAME}"
BIN_SCAN="/usr/local/bin/scan"
BIN_GUI="/usr/local/bin/scan-gui"
MENU_FILE="/usr/share/applications/${APP_NAME}.desktop"
CONF="/etc/sane.d/airscan.conf"
PRINTER_KEY="TOSHIBA e-STUDIO2010AC"
PRINTER_URL="https://10.156.196.77:40443/eSCL"

SRC_DIR="$(cd "$(dirname "$0")" && pwd)"
TARGET_USER_ARG=""
DO_UNINSTALL=0

usage() {
  sed -n '2,14p' "$0" | sed 's/^# \{0,1\}//'
}

while [ $# -gt 0 ]; do
  case "$1" in
    --user) TARGET_USER_ARG="${2:-}"; shift ;;
    --uninstall) DO_UNINSTALL=1 ;;
    -h|--help) usage; exit 0 ;;
    *) echo "未知参数：$1（用 --help 看帮助）"; exit 1 ;;
  esac
  shift
done

[ "$(id -u)" -eq 0 ] || { echo "✗ 请用 root 运行：sudo bash install.sh"; exit 1; }

# ---------------------- 确定桌面用户 ----------------------
TARGET_USER="$TARGET_USER_ARG"
if [ -z "$TARGET_USER" ]; then
  if [ -n "${SUDO_USER:-}" ] && [ "$SUDO_USER" != "root" ]; then
    TARGET_USER="$SUDO_USER"
  else
    TARGET_USER="$(logname 2>/dev/null || true)"
    if [ -z "$TARGET_USER" ] || [ "$TARGET_USER" = "root" ]; then
      TARGET_USER="$(awk -F: '$3>=1000 && $3<65534 && $6 ~ /^\/home\// {print $1; exit}' /etc/passwd)"
    fi
  fi
fi
TARGET_HOME=""
TARGET_GROUP=""
if [ -n "$TARGET_USER" ] && id "$TARGET_USER" >/dev/null 2>&1; then
  TARGET_HOME="$(getent passwd "$TARGET_USER" | cut -d: -f6)"
  TARGET_GROUP="$(id -gn "$TARGET_USER")"
fi

run_as_user() {
  local u="$1"; shift
  if command -v runuser >/dev/null 2>&1; then
    runuser -u "$u" -- "$@"
  else
    su -s /bin/sh "$u" -c "$(printf '%q ' "$@")"
  fi
}

resolve_desktop() {
  local h="$1" u="$2" d=""
  if [ -n "$u" ] && id "$u" >/dev/null 2>&1; then
    d="$(run_as_user "$u" env HOME="$h" xdg-user-dir DESKTOP 2>/dev/null || true)"
  fi
  if [ -z "$d" ] || [ "$d" = "$h" ] || [ "$d" = "/" ] || [ "${d#/}" = "$d" ] || [ ! -d "$d" ]; then
    if [ -d "$h/桌面" ]; then
      d="$h/桌面"
    elif [ -d "$h/Desktop" ]; then
      d="$h/Desktop"
    elif [ -z "$d" ] || [ "$d" = "$h" ] || [ "$d" = "/" ] || [ "${d#/}" = "$d" ]; then
      d="$h/桌面"
    fi
  fi
  printf '%s\n' "$d"
}

DESKTOP_DIR=""
if [ -n "$TARGET_HOME" ]; then
  DESKTOP_DIR="$(resolve_desktop "$TARGET_HOME" "$TARGET_USER")"
fi
OUT_DIR=""
[ -n "$DESKTOP_DIR" ] && OUT_DIR="$DESKTOP_DIR/PDF网络扫描"

# ---------------------- 卸载 ----------------------
if [ "$DO_UNINSTALL" = 1 ]; then
  echo "▶ 卸载 ${APP_NAME} ..."
  rm -rf "$INSTALL_DIR"
  for l in "$BIN_SCAN" "$BIN_GUI"; do
    if [ -L "$l" ] && [ "$(readlink "$l" 2>/dev/null)" = "$INSTALL_DIR/$(basename "$l" | sed 's/^scan$/scan.sh/; s/^scan-gui$/scan-gui.py/')" ]; then
      rm -f "$l"
    fi
  done
  rm -f "$MENU_FILE"
  if [ -n "$DESKTOP_DIR" ] && [ -f "$DESKTOP_DIR/${APP_NAME}.desktop" ]; then
    rm -f "$DESKTOP_DIR/${APP_NAME}.desktop"
  fi
  echo "✓ 已卸载程序与快捷方式。"
  echo "  已保留：扫描 PDF、桌面/PDF网络扫描 目录、/etc/sane.d/airscan.conf 及其备份。"
  exit 0
fi

# ---------------------- 1. 预检 ----------------------
echo "▶ [1/6] 环境预检..."
echo "  系统：$(uname -srm)"
echo "  安装源：$SRC_DIR"
echo "  桌面用户：${TARGET_USER:-（未识别）}  桌面目录：${DESKTOP_DIR:-（未识别）}"

if command -v curl >/dev/null 2>&1; then
  code="$(curl -k -s -o /dev/null -w '%{http_code}' --max-time 5 "$PRINTER_URL" 2>/dev/null || true)"
  if [ -n "$code" ] && [ "$code" != "000" ]; then
    echo "  ✓ 打印机 eSCL 端点可达（HTTP $code）"
  else
    echo "  ⚠ 暂时无法连接打印机 $PRINTER_URL —— 请确认与打印机在同一网络；安装仍会继续"
  fi
fi

# ---------------------- 2. 检查/安装依赖 ----------------------
echo "▶ [2/6] 检查依赖..."
MISSING=""
command -v scanimage >/dev/null 2>&1 || MISSING="$MISSING sane-utils"
dpkg -s sane-airscan >/dev/null 2>&1 || MISSING="$MISSING sane-airscan"
{ command -v convert >/dev/null 2>&1 && command -v identify >/dev/null 2>&1; } || MISSING="$MISSING imagemagick"
command -v python3 >/dev/null 2>&1 || MISSING="$MISSING python3"
python3 -c 'import tkinter' >/dev/null 2>&1 || MISSING="$MISSING python3-tk"

if [ -z "$MISSING" ]; then
  echo "  ✓ 所需依赖均已安装"
else
  echo "  缺失组件（将安装）：$MISSING"
  export DEBIAN_FRONTEND=noninteractive
  APT_OPTS="--no-install-recommends --no-upgrade"

  simulate() {
    LC_ALL=C apt-get -s install $APT_OPTS $MISSING 2>&1
  }
  SIM="$(simulate || true)"
  if ! echo "$SIM" | grep -q '^Inst '; then
    echo "  → 软件源索引里没有找到候选包，执行 apt-get update 后重试..."
    apt-get update || { echo "✗ apt-get update 失败：请检查网络或麒麟软件源"; exit 1; }
    SIM="$(simulate || true)"
  fi
  if ! echo "$SIM" | grep -q '^Inst '; then
    echo "✗ 无法解析依赖，安装中止。apt 模拟输出："
    echo "$SIM" | tail -n 20
    exit 1
  fi
  if echo "$SIM" | grep -qE '[1-9][0-9]* upgraded|[1-9][0-9]* to remove'; then
    echo "✗ 安全中止：安装缺失组件会导致已有软件包被升级或卸载，拒绝继续。"
    echo "$SIM" | tail -n 20
    exit 1
  fi
  echo "  ✓ 模拟检查通过：不会升级或卸载任何已装软件包（仅新增缺失组件）"
  LC_ALL=C apt-get install -y $APT_OPTS $MISSING || { echo "✗ 依赖安装失败"; exit 1; }
fi

if ! python3 -c 'import tkinter' >/dev/null 2>&1; then
  echo "✗ tkinter 仍不可用，GUI 无法启动"; exit 1
fi
command -v scanimage >/dev/null 2>&1 || { echo "✗ scanimage 不可用"; exit 1; }
command -v convert >/dev/null 2>&1 || { echo "✗ ImageMagick convert 不可用"; exit 1; }
echo "  ✓ 依赖就绪"

# ---------------------- 3. 配置 sane-airscan ----------------------
echo "▶ [3/6] 配置扫描仪（$CONF）..."
mkdir -p /etc/sane.d
if [ -f "$CONF" ]; then
  BAK="${CONF}.bak.$(date +%Y%m%d-%H%M%S)"
  cp -a "$CONF" "$BAK"
  echo "  已备份原配置：$BAK"
fi

python3 - "$CONF" "$PRINTER_KEY" "$PRINTER_URL" <<'PYEOF'
# -*- coding: utf-8 -*-
import io, re, sys
path, key, url = sys.argv[1], sys.argv[2], sys.argv[3]
dev_line = '"%s" = %s, eSCL' % (key, url)

try:
    with io.open(path, 'r', encoding='utf-8', errors='replace') as f:
        lines = f.read().splitlines()
except IOError:
    lines = []

section_re = re.compile(r'^\s*\[([^\]]+)\]\s*$')
blocks = []
cur = {'name': None, 'header': None, 'lines': []}
blocks.append(cur)
for ln in lines:
    m = section_re.match(ln)
    if m:
        cur = {'name': m.group(1).strip().lower(), 'header': ln, 'lines': []}
        blocks.append(cur)
    else:
        cur['lines'].append(ln)

def is_active(ln):
    s = ln.strip()
    return bool(s) and not s.startswith('#') and not s.startswith(';')

def is_discovery(ln):
    return is_active(ln) and re.match(r'^\s*discovery\s*=', ln, re.I) is not None

def is_dev_line(ln):
    if not is_active(ln) or '=' not in ln:
        return False
    lhs = ln.split('=', 1)[0].strip().strip('"').strip("'")
    return lhs == key

# [options] discovery = disable
opt_blocks = [b for b in blocks if b['name'] == 'options']
if opt_blocks:
    first = opt_blocks[0]
    seen = False
    new = []
    for ln in first['lines']:
        if is_discovery(ln):
            if not seen:
                new.append('discovery = disable')
                seen = True
            else:
                new.append('# duplicate disabled by installer: ' + ln.strip())
        else:
            new.append(ln)
    if not seen:
        new.insert(0, 'discovery = disable')
    first['lines'] = new
    for b in opt_blocks[1:]:
        b['lines'] = [('# duplicate disabled by installer: ' + ln.strip()) if is_discovery(ln) else ln for ln in b['lines']]
else:
    blocks.append({'name': 'options', 'header': '[options]', 'lines': ['discovery = disable']})

# [devices] 我们的扫描仪条目
dev_blocks = [b for b in blocks if b['name'] == 'devices']
if dev_blocks:
    replaced = False
    for b in dev_blocks:
        new = []
        for ln in b['lines']:
            if is_dev_line(ln):
                if not replaced:
                    new.append(dev_line)
                    replaced = True
                else:
                    new.append('# duplicate disabled by installer: ' + ln.strip())
            else:
                new.append(ln)
        b['lines'] = new
    if not replaced:
        dev_blocks[0]['lines'].append(dev_line)
else:
    blocks.append({'name': 'devices', 'header': '[devices]', 'lines': [dev_line]})

out = []
for b in blocks:
    if b['header'] is not None:
        out.append(b['header'])
    out.extend(b['lines'])
text = '\n'.join(out).rstrip('\n') + '\n'
with io.open(path, 'w', encoding='utf-8') as f:
    f.write(text)
PYEOF

if [ ! -f /etc/sane.d/dll.d/airscan ]; then
  mkdir -p /etc/sane.d/dll.d
  printf 'airscan\n' > /etc/sane.d/dll.d/airscan
fi
echo "  ✓ airscan.conf 已写入（discovery=disable，设备地址 https + 40443）"

# ---------------------- 4. 部署程序 ----------------------
echo "▶ [4/6] 部署程序到 $INSTALL_DIR ..."
install -d -m 755 "$INSTALL_DIR"
if [ "$(readlink -f "$SRC_DIR")" != "$(readlink -f "$INSTALL_DIR")" ]; then
  install -m 755 "$SRC_DIR/scan.sh" "$INSTALL_DIR/scan.sh"
  install -m 755 "$SRC_DIR/scan-gui.py" "$INSTALL_DIR/scan-gui.py"
  install -m 644 "$SRC_DIR/README.md" "$INSTALL_DIR/README.md"
fi
chmod 755 "$INSTALL_DIR/scan.sh" "$INSTALL_DIR/scan-gui.py"

link_bin() {
  local target="$1" link="$2" cur=""
  if [ -e "$link" ] || [ -L "$link" ]; then
    cur="$(readlink -f "$link" 2>/dev/null || true)"
    if [ "$cur" = "$target" ]; then
      return 0
    fi
    local bak="${link}.bak.$(date +%Y%m%d-%H%M%S)"
    mv "$link" "$bak"
    echo "  已备份原有入口：$bak"
  fi
  ln -s "$target" "$link"
}
link_bin "$INSTALL_DIR/scan.sh" "$BIN_SCAN"
link_bin "$INSTALL_DIR/scan-gui.py" "$BIN_GUI"
echo "  ✓ 已创建命令：$BIN_SCAN、$BIN_GUI"

# ---------------------- 5. 桌面/菜单快捷方式 + 固定输出目录 ----------------------
echo "▶ [5/6] 创建桌面快捷方式与固定输出目录..."
mkdir -p /usr/share/applications
cat > "$MENU_FILE" <<EOF
[Desktop Entry]
Type=Application
Name=网络扫描小工具 v2.0
Comment=东芝 e-STUDIO 2010AC 进纸器扫描到 PDF
Exec=${BIN_GUI}
Icon=scanner
Terminal=false
Categories=Office;Graphics;
StartupNotify=false
EOF
chmod 644 "$MENU_FILE"

if [ -n "$DESKTOP_DIR" ] && [ -d "$DESKTOP_DIR" ]; then
  cp "$MENU_FILE" "$DESKTOP_DIR/${APP_NAME}.desktop"
  chown "$TARGET_USER:$TARGET_GROUP" "$DESKTOP_DIR/${APP_NAME}.desktop"
  chmod 755 "$DESKTOP_DIR/${APP_NAME}.desktop"
  if command -v gio >/dev/null 2>&1; then
    run_as_user "$TARGET_USER" gio set "$DESKTOP_DIR/${APP_NAME}.desktop" metadata::trusted true >/dev/null 2>&1 || true
  fi
  echo "  ✓ 桌面快捷方式：$DESKTOP_DIR/${APP_NAME}.desktop"
else
  echo "  ⚠ 未识别桌面目录，跳过桌面图标（开始菜单入口已创建）"
fi

OUT_DIR=""
[ -n "$DESKTOP_DIR" ] && OUT_DIR="$DESKTOP_DIR/PDF网络扫描"
if [ -n "$OUT_DIR" ]; then
  if [ ! -d "$OUT_DIR" ]; then
    mkdir -p "$OUT_DIR"
    chown "$TARGET_USER:$TARGET_GROUP" "$OUT_DIR"
    echo "  ✓ 已创建输出目录：$OUT_DIR"
  else
    echo "  ✓ 输出目录已存在，保持原样（不删除已有文件）：$OUT_DIR"
  fi
fi

# ---------------------- 6. 自检（不会触发扫描） ----------------------
echo "▶ [6/6] 自检（只读，不会吃纸）..."
SELF_OK=1
LINE="$(timeout 15 scanimage -L 2>/dev/null | grep -F "$PRINTER_KEY" | head -n 1 || true)"
if [ -n "$LINE" ]; then
  echo "  ✓ 已识别扫描仪：$LINE"
else
  echo "  ⚠ 暂未列出 $PRINTER_KEY（可能打印机未开机/网络不通）；检查 $CONF 与网络后运行 scanimage -L"
  SELF_OK=0
fi
if python3 -c 'import tkinter' >/dev/null 2>&1; then
  echo "  ✓ Python Tkinter 可用"
else
  echo "  ✗ Python Tkinter 不可用"; SELF_OK=0
fi
if [ -x "$INSTALL_DIR/scan.sh" ] && [ -x "$INSTALL_DIR/scan-gui.py" ]; then
  echo "  ✓ 程序文件就绪"
else
  echo "  ✗ 程序文件缺失"; SELF_OK=0
fi

echo ""
if [ "$SELF_OK" = 1 ]; then
  echo "✅ 安装完成。"
else
  echo "⚠ 安装基本完成，但以上有检查项未通过，请按提示排查。"
fi
echo "  命令行：scan 1（单面） | scan 2（双面） | scan 2 -s（双面并删除末页）"
echo "  图形界面：双击桌面「${APP_NAME}.desktop」或运行 scan-gui"
echo "  输出位置：桌面/PDF网络扫描（固定，不能修改）"