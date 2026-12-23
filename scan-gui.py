#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""东芝 e-STUDIO 2010AC 网络扫描 —— 极简图形界面 (v2.0)

- 两个按钮：单面扫描（scan 1）、双面扫描（scan 2）
- 一个勾选框：删除末页（仅双面扫描生效，传给 scan.sh 的 -s；不做任何自动检测）
- 保存位置硬性锁定：桌面/PDF网络扫描（由 scan.sh 决定，界面不提供修改）
- 日志框实时显示扫描脚本输出

兼容 Python 3.5（麒麟 V10 自带）。
"""
import os
import queue
import signal
import subprocess
import sys
import threading
import time

try:
    import tkinter as tk
    from tkinter import ttk, scrolledtext, messagebox
except ImportError:
    sys.stderr.write("缺少 Tkinter，请先运行安装脚本或安装 python3-tk。\n")
    sys.exit(1)

HERE = os.path.dirname(os.path.realpath(__file__))
SCAN_SH = os.path.join(HERE, "scan.sh")


class ScanApp(object):
    def __init__(self, root):
        self.root = root
        self.running = False
        self.proc = None
        self.q = queue.Queue()
        self.last_saved = None

        root.title("东芝网络扫描")
        root.geometry("660x460")
        root.minsize(560, 380)
        root.protocol("WM_DELETE_WINDOW", self.on_close)

        top = ttk.Frame(root, padding=(12, 10, 12, 4))
        top.pack(fill=tk.X)
        ttk.Label(top, text="保存位置：桌面 / PDF网络扫描（自动按时间命名，只追加不覆盖）").pack(anchor=tk.W)

        btns = ttk.Frame(root, padding=(12, 8, 12, 4))
        btns.pack(fill=tk.X)
        self.btn_simplex = ttk.Button(btns, text="单面扫描", command=lambda: self.start("1"))
        self.btn_simplex.pack(side=tk.LEFT, ipadx=18, ipady=10, padx=(0, 10))
        self.btn_duplex = ttk.Button(btns, text="双面扫描", command=lambda: self.start("2"))
        self.btn_duplex.pack(side=tk.LEFT, ipadx=18, ipady=10, padx=(0, 16))

        self.drop_var = tk.BooleanVar(value=False)
        self.chk_drop = ttk.Checkbutton(btns, text="删除末页（仅双面扫描）", variable=self.drop_var)
        self.chk_drop.pack(side=tk.LEFT)

        hint = ttk.Frame(root, padding=(12, 0, 12, 4))
        hint.pack(fill=tk.X)
        ttk.Label(
            hint,
            text="进纸器会吃完所有纸：放几张就扫几张。删除末页仅在人工确认后勾选，脚本不会自动识别空白页。",
            foreground="#555555",
            wraplength=620,
        ).pack(anchor=tk.W)

        logf = ttk.Frame(root, padding=(12, 4, 12, 10))
        logf.pack(fill=tk.BOTH, expand=True)
        self.logbox = scrolledtext.ScrolledText(logf, state=tk.DISABLED, wrap=tk.WORD, height=16)
        self.logbox.pack(fill=tk.BOTH, expand=True)

        self.status = tk.StringVar(value="就绪")
        ttk.Label(root, textvariable=self.status, padding=(12, 0, 12, 8)).pack(anchor=tk.W)

        self.log("就绪。请选择「单面扫描」或「双面扫描」。")
        if not os.path.isfile(SCAN_SH) or not os.access(SCAN_SH, os.X_OK):
            self.log("✗ 找不到可执行的扫描脚本：%s" % SCAN_SH)

    def log(self, text):
        stamp = time.strftime("%H:%M:%S")
        self.logbox.configure(state=tk.NORMAL)
        for line in str(text).splitlines() or [""]:
            self.logbox.insert(tk.END, "[%s] %s\n" % (stamp, line))
        self.logbox.see(tk.END)
        self.logbox.configure(state=tk.DISABLED)

    def set_busy(self, busy):
        state = tk.DISABLED if busy else tk.NORMAL
        self.btn_simplex.configure(state=state)
        self.btn_duplex.configure(state=state)
        self.chk_drop.configure(state=state)
        self.status.set("正在扫描，请稍候…" if busy else "就绪")

    def start(self, mode):
        if self.running:
            return
        if not (os.path.isfile(SCAN_SH) and os.access(SCAN_SH, os.X_OK)):
            messagebox.showerror("无法扫描", "找不到可执行的扫描脚本：\n%s" % SCAN_SH)
            return
        args = [SCAN_SH, mode]
        if mode == "2" and self.drop_var.get():
            args.append("-s")
        self.running = True
        self.last_saved = None
        self.set_busy(True)
        self.log("—" * 50)
        t = threading.Thread(target=self._worker, args=(args,))
        t.daemon = True
        t.start()
        self.root.after(100, self._poll)

    def _worker(self, args):
        env = os.environ.copy()
        env["PYTHONUNBUFFERED"] = "1"
        try:
            p = subprocess.Popen(
                args,
                stdout=subprocess.PIPE,
                stderr=subprocess.STDOUT,
                stdin=subprocess.DEVNULL,
                universal_newlines=True,
                bufsize=1,
                preexec_fn=os.setsid,
                env=env,
            )
            self.proc = p
            for line in iter(p.stdout.readline, ""):
                self.q.put(("line", line.rstrip("\n")))
            rc = p.wait()
            self.q.put(("done", rc))
        except Exception as e:  # noqa: BLE001
            self.q.put(("line", "✗ 启动扫描脚本失败：%s" % e))
            self.q.put(("done", -1))

    def _poll(self):
        try:
            while True:
                kind, val = self.q.get_nowait()
                if kind == "line":
                    if val.startswith("✓ 已保存："):
                        self.last_saved = val
                    self.log(val)
                elif kind == "done":
                    self._finish(val)
                    return
        except queue.Empty:
            pass
        if self.running:
            self.root.after(100, self._poll)

    def _finish(self, rc):
        self.running = False
        self.proc = None
        self.set_busy(False)
        if rc == 0:
            self.status.set("扫描完成")
            msg = "扫描完成。"
            if self.last_saved:
                msg += "\n\n" + self.last_saved.replace("✓ 已保存：", "已保存：", 1)
            messagebox.showinfo("扫描完成", msg)
        else:
            self.status.set("扫描失败（退出码 %s）" % rc)
            tips = {
                2: "进纸器里没有纸，或没有扫描到任何页面。\n请检查：①进纸器放纸 ②纸放到位 ③打印机是否被占用。",
                4: "要删除的最后一页不小于扫描到的页数，拒绝生成空 PDF。",
                5: "PDF 生成失败。",
            }
            detail = tips.get(rc, "请查看日志框中的输出。")
            messagebox.showerror("扫描失败", "扫描未完成（退出码 %s）。\n\n%s" % (rc, detail))

    def _kill_proc(self):
        p = self.proc
        if p is not None and p.poll() is None:
            try:
                os.killpg(os.getpgid(p.pid), signal.SIGTERM)
            except Exception:  # noqa: BLE001
                try:
                    p.terminate()
                except Exception:  # noqa: BLE001
                    pass

    def on_close(self):
        if self.running:
            if not messagebox.askyesno("正在扫描", "扫描尚未完成，确定中止并退出吗？"):
                return
            self._kill_proc()
        self.root.destroy()


def main():
    if len(sys.argv) > 1 and sys.argv[1] in ("-h", "--help"):
        print("用法：scan-gui  （打开图形界面；命令行扫描请用 scan 1 / scan 2 / scan 2 -s）")
        return 0
    try:
        root = tk.Tk()
    except tk.TclError as e:
        sys.stderr.write("无法打开图形界面（没有可用显示？）：%s\n" % e)
        return 1
    ScanApp(root)
    root.mainloop()
    return 0


if __name__ == "__main__":
    sys.exit(main())