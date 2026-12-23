# toshiba-adf-scan

东芝 **e-STUDIO 2010AC** 网络复合机「进纸器(ADF) 扫描 → PDF」命令行脚本（麒麟 V10 / aarch64 实测可用）。

全部由人工显式控制：**不做任何空白页 / 墨迹检测，绝不自动删页**。

---

## ✨ 功能

| 命令 | 作用 |
|---|---|
| `scan 1` | **单页**：进纸器只吃最上面 1 张 → 单页 PDF |
| `scan 单面` | **多页单面**：一摞连续进纸（扫描仪 `--source ADF`）→ 多页 PDF |
| `scan 双面` | **多页双面**：一摞双面进纸（扫描仪 `--source "ADF Duplex"`）→ 多页 PDF，背面自动比正面多转 180° 摆正 |

- 输出文件按扫描时间命名：`~/扫描PDF/扫描_YYYYMMDD_HHMMSS.pdf`（A4 竖版，默认 300 dpi 彩色）
- 也接受英文子命令：`scan single` / `scan simplex` / `scan duplex`

## 📦 运行依赖（麒麟机上已具备）

| 组件 | 用途 |
|---|---|
| `sane-utils`（`scanimage` 1.0.27） | 调 SANE 扫描 |
| `sane-airscan` 0.99.26 | eSCL / AirScan 无驱后端 |
| `imagemagick`（`convert` / `identify`） | 旋转页面、转 JPEG、取图像尺寸 |
| `poppler-utils`（`pdfinfo`） | 打印 PDF 页数 / 页面尺寸 |
| `python3`（3.5+，仅标准库） | 把 JPEG 页拼成 PDF（DCTDecode） |

### 前置：一劳永逸的扫描仪配置

`/etc/sane.d/airscan.conf` 中需有（一次配置即可）：

```ini
[options]
discovery = disable

[devices]
"TOSHIBA e-STUDIO2010AC" = https://10.156.196.77:40443/eSCL, eSCL
```

> ⚠️ 必须用 **https + 40443** 端口。该机器在 `http://…:80/eSCL` 上返回的 Location 头是
> `http://10.156.196.77:/eSCL/ScanJobs/…`（IP 后多一个冒号、端口为空），`sane-airscan`
> 会因此报 `Error during device I/O`；mDNS 广播的正式入口（40080）会跳转到 40443 的 HTTPS，
> 那里的 Location 正常。
>
> 机器实际型号是 **e-STUDIO 2010AC**（CUPS 队列名里的 "2500c" 是历史误标，与扫描无关）。

## 🚀 安装 / 入口

- 仓库位置：`/home/user/project/toshiba-adf-scan/`
- `~/bin/scan.sh` 只有一行启动命令（与其他脚本约定一致）：

```bash
#!/bin/bash
exec /home/user/project/toshiba-adf-scan/scan.sh "$@"
```

- 全局命令：`/usr/local/bin/scan -> /home/user/bin/scan.sh`

## 🛠 用法

```
scan 1 | 单面 | 双面  [可选项]

可选项：
  -d, --dir DIR        本次输出到指定目录（默认 ~/扫描PDF）
  -r, --dpi N          分辨率 100/150/200/300/600（默认 300）
  --gray               灰度（黑白文字文档体积更小）；默认彩色
  --drop-last[=N]      丢弃扫描结果的最后 N 页（默认 1），再合成 PDF
  -h, --help           显示帮助
```

**示例**

```bash
scan 1                                  # 单页 → ~/扫描PDF/扫描_时间.pdf
scan 双面                               # 整摞双面
scan 双面 --drop-last                   # 整摞双面，并丢弃最后一页（双面文档奇数页时末尾那张空白背页）
scan 双面 --drop-last=2 --dir ~/Desktop # 丢弃最后 2 页，输出到桌面
scan 单面 --gray -r 600                 # 灰度 600dpi
```

可用环境变量覆盖默认配置：`SCAN_OUT_DIR`、`SCAN_DPI`、`SCAN_MODE`（Color/Gray）、
`SCAN_DEVICE`、`SCAN_W_MM`、`SCAN_H_MM`、`SCAN_JPEG_QUALITY`、`SCAN_ROT_FRONT`、`SCAN_ROT_BACK`。

## 📄 关于空白页（重要约定）

**脚本不对页面做任何内容检测 / 自动删除**，避免误删造成严重问题。双面扫描的空白页这样处理：

| 情况 | 现象 | 操作 |
|---|---|---|
| 单面打印的文档用「双面」模式扫 | 每张纸背面是空白 → PDF 呈"字、空、字、空" | 自己确认后改用 `scan 单面` 重扫（或删掉空白页） |
| 双面打印文档电子页码是奇数 | 最后一张纸的背面是空白 → PDF 末尾多一页空白 | 自己确认后加 `--drop-last` 重新生成，或事后用 PDF 工具删末页 |

- `--drop-last` 只丢弃**扫描结果的最后 N 页**（按扫描顺序），不做任何判断；若 N 不小于总页数会直接报错、拒绝生成空 PDF。
- 例：扫描到 4 页，其中第 4 页是你确认过的空白背页 → `scan 双面 --drop-last` 会打印
  `按 --drop-last=1 丢弃最后 1 页（原第 4–4 页），保留前 3 页`，输出 3 页 PDF。

## 🖼 处理流程（原理）

```
scanimage --source "ADF"/"ADF Duplex" --resolution 300 --mode Color
          -l 0 -t 0 -x 297 -y 210 --format=png --batch=raw-%03d.png
   │  （ADF 出图是横版 3508×2480，单页模式加 --batch-count=1）
   ▼
逐页旋转：单面/单页所有页  -rotate -90（逆时针 90°）
          双面模式 奇数页=正面 -rotate -90 ；偶数页=背面 -rotate 90（= -90 后再转 180°）
   ▼
convert → JPEG（质量 88）→ python3 拼 PDF（每页 A4 595×842pt，/Filter /DCTDecode）
   ▼
~/扫描PDF/扫描_YYYYMMDD_HHMMSS.pdf
```

> 双面背面的旋转由实测确定：eSCL Duplex 的背面图像相对正面倒 180°，需多转 180°。
> 如遇装纸方向变化，可用环境变量临时调整：`SCAN_ROT_BACK=-90 scan 双面`。

## ❓ 常见问题

- **只扫了玻璃板、不吃纸**：扫描来源默认是平板（`Flatbed`）。本脚本三种模式都显式指定了进纸器来源（`ADF` / `ADF Duplex`）。
- **报 `No scanners were identified`**：检查 `/etc/sane.d/airscan.conf` 的 `[devices]` 一行是否用了 `https://10.156.196.77:40443/eSCL`。
- **报「没有扫到任何页面」**：检查进纸器是否放纸/是否到位/是否被其他程序占用。
- **改默认输出目录**：改脚本顶部 `OUT_DIR=` 那行，或每次加 `--dir`。
- **`scanimage: invalid option -- 'o'`**：1.0.27 版 scanimage 没有 `-o`，本脚本已用内部重定向方式处理。

## 🧪 测试

- 离线 mock：把脚本中 `TMP=$(mktemp …)` 一行换成预置 `raw-*.png` 目录、`scanimage` 换成 `true`，即可不碰设备验证旋转 / `--drop-last` / PDF 合成逻辑（已通过：4 页 `--drop-last` → 3 页；`--drop-last=4` → 拒绝；正背面旋转相差 180°）。
- 实测：ADF 单页取纸扫描成功（约 20 秒/页 @300dpi 彩色）；单面 / 双面多页正常；背面旋转已修正为 180°。

## 📁 目录结构

```
toshiba-adf-scan/
├── README.md
└── scan.sh      # 主脚本（可执行）
```

## 🏷 版本

| 版本 | 日期 | 说明 |
|---|---|---|
| v1.0 | 2026-12-23 | 首个版本：单页 / 多页单面 / 多页双面进纸器扫描 → 按时间命名 PDF；`--drop-last[=N]` 手动删末页；双面背面 180° 旋转修正 |