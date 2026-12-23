# toshiba-adf-scan

东芝 **e-STUDIO 2010AC** 网络复合机「进纸器(ADF) 扫描 → PDF」工具（麒麟 V10 / aarch64 实测可用）。

- **v2.0**：只保留「单面扫描 / 双面扫描」两类入口；输出固定到 **桌面/PDF网络扫描**；新增极简 GUI 与一键安装脚本。
- **设计红线**：不做任何空白页 / 墨迹检测，绝不自动删页。删末页只能由人工显式勾选/传 `-s`。

---

## ✨ 功能

| 命令 | 作用 |
|---|---|
| `scan 1` | **单面扫描**：进纸器整摞走纸（扫描仪 `ADF` 单面模式）→ 多页 PDF |
| `scan 2` | **双面扫描**：进纸器整摞走纸（扫描仪 `ADF Duplex` 双面模式）→ 多页 PDF，背面自动比正面多转 180° 摆正 |
| `scan 2 -s` | 双面扫描，并**删除 PDF 最后一页**（人工确认后使用，等同用 PDF 工具删末页） |

- 没有“单页/多页”的软件模式：进纸器会一直吃到无纸，**放几张就扫几张**。
- 输出位置**硬性锁定**：`桌面/PDF网络扫描`（不能配置、不能修改；已有文件只追加，不删除、不覆盖）。
- 命名：`单面扫描件_共3页_2026.12.23_15.32.58.pdf`（双面模式为 `双面扫描件_共N页_…`，N 为最终 PDF 页数）。
- 也接受中文模式别名：`scan 单面`、`scan 双面`。

## 📦 运行依赖与网络要求

| 组件 | 用例 | 是否必需 | 来源 |
|---|---|---|---|
| `sane-airscan` 0.99.26 | eSCL 网络扫描后端 | 必需 | 麒麟官方源（97KB，1 个包） |
| `sane-utils`（`scanimage`） | 调用 SANE 扫描 | 必需 | 麒麟系统预装 |
| `imagemagick`（`convert` / `identify`） | 旋转页面、转 JPEG、取图像尺寸 | 必需 | 麒麟系统预装 |
| `python3`（3.5+，只用标准库） | 把 JPEG 页拼成 PDF | 必需 | 麒麟系统预装 |
| `poppler-utils`（`pdfinfo`） | 打印 PDF 页数/尺寸（仅显示用） | 可选 | 麒麟系统预装 |
| `python3-tk` | 图形界面 Tkinter | GUI 必需 | 麒麟官方源（新增 3 个小包） |

- **不需要特殊网络**：安装脚本只访问麒麟官方 apt 源 `archive.kylinos.cn` / `archive2.kylinos.cn`（国内）以及局域网内的打印机 `10.156.196.77:40443`；不访问 GitHub、PyPI、npm 等外部源。
- **不影响已有软件版本**：安装缺失包时使用 `apt-get install --no-install-recommends --no-upgrade`，并在真正安装前先 `apt-get -s` 模拟；若模拟结果显示会升级或卸载任何已装包，安装脚本直接中止。不执行 `apt upgrade`、不装 pip 包、不添加第三方源。

### 扫描仪固定配置

`/etc/sane.d/airscan.conf`（安装脚本会先备份再合并写入）：

```ini
[options]
discovery = disable

[devices]
"TOSHIBA e-STUDIO2010AC" = https://10.156.196.77:40443/eSCL, eSCL
```

> ⚠️ 必须用 **https + 40443** 端口：该机器在 `http://…:80/eSCL` 返回的 Location 头端口为空，`sane-airscan` 会报 `Error during device I/O`；40443 正常。
> 机器实际型号是 **e-STUDIO 2010AC**（CUPS 队列名里的 “2500c” 是历史误标，与扫描无关）。

## 🚀 安装 / 入口

### 一键安装（推荐给同事）

在仓库目录执行（需要 root 密码）：

```bash
sudo bash install.sh
```

脚本会依次完成：

1. 预检系统并只读探测打印机 eSCL 端点；
2. 检查并补齐缺失依赖（模拟检查无升级/卸载后才安装）；
3. 备份并合并 `/etc/sane.d/airscan.conf`；
4. 部署程序到 `/opt/toshiba-adf-scan/`，创建 `/usr/local/bin/scan`、`/usr/local/bin/scan-gui`；
5. 创建开始菜单与桌面快捷方式，创建 `桌面/PDF网络扫描`（已存在则保持原样，不删任何文件）；
6. 只读自检 `scanimage -L` 与 Tkinter（**不会触发扫描、不会吃纸**）。

卸载：`sudo bash install.sh --uninstall`（保留扫描 PDF、输出目录和 airscan.conf 备份）。

### 本机开发目录

- 仓库：`/home/user/project/toshiba-adf-scan/`
- `~/bin/scan.sh` 只有一行启动命令：

```bash
#!/bin/bash
exec /home/user/project/toshiba-adf-scan/scan.sh "$@"
```

## 🖥 图形界面（scan-gui）

- 两个按钮：**单面扫描**、**双面扫描**；
- 一个勾选框：**删除末页（仅双面扫描）**，默认不勾；勾选后等同于 `scan 2 -s`，只删最后 1 页，不做任何自动识别；
- 日志框实时显示扫描进度与保存路径；
- 保存位置固定显示为「桌面 / PDF网络扫描」，没有修改入口。

启动：双击桌面「网络扫描小工具 v2.0」快捷方式，或终端运行 `scan-gui`。窗口标题为「网络扫描小工具 v2.0」。

## 🛠 命令行用法

```bash
scan 1                  # 单面扫描（整摞）
scan 2                  # 双面扫描（整摞）
scan 2 -s               # 双面扫描并删除最后一页
scan 1 --gray -r 600    # 临时选项：灰度、600dpi（默认 300dpi 彩色）
```

可选参数：

| 参数 | 说明 |
|---|---|
| `-s` | 仅双面模式可用：删除扫描结果最后 1 页（人工确认后使用） |
| `-r, --dpi N` | 分辨率 100/150/200/300/600，默认 300 |
| `--gray` / `--color` | 灰度 / 彩色，默认彩色 |
| `-h, --help` | 显示帮助 |

## 📄 关于空白页（重要约定）

**脚本不对页面做任何内容检测 / 自动删除**，避免误删造成严重问题。

| 情况 | 现象 | 操作 |
|---|---|---|
| 单面打印的文档用「双面」模式扫 | 每张纸背面空白 → PDF 呈“字、空、字、空” | 自己确认后改用 `scan 1` 重扫 |
| 双面打印文档电子页码是奇数 | 最后一张纸背面空白 → PDF 末尾多一页空白 | 人工确认后加 `-s`（或 GUI 勾选“删除末页”）重新扫描 |
| 只放 1 张单面纸，却用双面扫描并 `-s` | 扫到正面+背面空白 2 页，删末页后剩 1 页 | 结果与 `scan 1` 放同一张纸相同 |

- `-s` 只丢弃**扫描结果的最后一页**，不做任何判断；若总页数为 1 再删会报错并拒绝生成空 PDF。

## 🖼 处理流程（原理）

```
scanimage --source ADF / "ADF Duplex" --resolution 300 --mode Color
          -l 0 -t 0 -x 297 -y 210 --format=png --batch=raw-%03d.png
   │  （ADF 出图横版；单面/双面都会吃完进纸器里所有纸）
   ▼
逐页旋转：单面所有页 -rotate -90
          双面 奇数页=正面 -rotate -90；偶数页=背面 -rotate 90（=-90 后再转 180°）
   ▼
（若传 -s）丢弃最后 1 页
   ▼
convert → JPEG（质量 88）→ python3 拼 PDF（/Filter /DCTDecode，A4 竖版）
   ▼
桌面/PDF网络扫描/单面扫描件_共N页_YYYY.MM.DD_HH.MM.SS.pdf
```

> 双面背面的旋转由实测确定：eSCL Duplex 背面相对正面倒 180°。
> 如遇装纸方向变化，可用环境变量临时调整：`SCAN_ROT_BACK=-90 scan 2`。

## ❓ 常见问题

- **只扫了玻璃板、不吃纸**：扫描来源默认是平板；本脚本已显式指定 `ADF` / `ADF Duplex`。
- **报 `No scanners were identified`**：检查 `/etc/sane.d/airscan.conf` 是否为 `https://10.156.196.77:40443/eSCL`。
- **报「没有扫到任何页面」**：检查进纸器是否放纸、纸是否到位、设备是否被占用。
- **`scanimage: invalid option -- 'o'`**：1.0.27 版 scanimage 不支持 `-o`，本脚本内部已用重定向处理。
- **输出目录在哪里**：固定为 `桌面/PDF网络扫描`（由 `xdg-user-dir DESKTOP` 识别桌面，中文系统通常是 `~/桌面/PDF网络扫描`），不能通过参数或环境变量修改。

## 🧪 测试

- 离线 mock：把脚本中 `TMP=$(mktemp …)` 一行替换为预置 `raw-*.png` 目录、`scanimage` 替换为 `true`，不碰设备即可验证旋转 / `-s` / PDF 合成 / 命名。
- 已验证：`scan 1` 放 1 张单面原图，与 `scan 2 -s` 用「正面原图+空白背面原图」生成的 PDF 内容逐字节一致；4 页双面 `-s` → 3 页；1 页再 `-s` 拒绝生成空 PDF。

## 📁 目录结构

```
toshiba-adf-scan/
├── README.md
├── scan.sh        # 核心命令行脚本
├── scan-gui.py    # Tkinter 极简图形界面
└── install.sh     # 一键安装 / 卸载脚本
```

## 🏷 版本

| 版本 | 日期 | 说明 |
|---|---|---|
| v1.0 | 2026-12-23 | 首个版本：单页/单面/双面进纸器扫描 → 时间命名 PDF；手动删末页；背面 180° 旋转 |
| v2.0 | 2026-12-23 | 仅保留单面(`scan 1`)/双面(`scan 2`，`-s` 删末页)入口；输出硬锁桌面/PDF网络扫描；中文可读命名；新增 GUI 与一键安装脚本 |