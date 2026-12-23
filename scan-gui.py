#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""网络扫描小工具 v2.0 —— 极简图形界面

- 两个按钮：单面扫描（scan 1）、双面扫描（scan 2）
- 一个勾选框：删除末页（仅双面扫描，传给 scan.sh 的 -s；不做任何自动检测）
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
    import tkinter.font as tkfont
    from tkinter import scrolledtext, messagebox
except ImportError:
    sys.stderr.write("缺少 Tkinter，请先运行安装脚本或安装 python3-tk。\n")
    sys.exit(1)

HERE = os.path.dirname(os.path.realpath(__file__))
SCAN_SH = os.path.join(HERE, "scan.sh")
BG = "#f0f0f0"


class CheckBox(tk.Frame):
    """自绘勾选框：未选中为空心方框，选中显示对勾（不依赖额外软件包）。"""

    def __init__(self, parent, text, font, bg=BG):
        tk.Frame.__init__(self, parent, bg=bg)
        self.var = tk.BooleanVar(value=False)
        self._enabled = True
        self.canvas = tk.Canvas(self, width=32, height=32, bg=bg, highlightthickness=0, cursor="hand2")
        self.canvas.pack(side=tk.LEFT, padx=8)
        self.label = tk.Label(self, text=text, font=font, bg=bg, cursor="hand2")
        self.label.pack(side=tk.LEFT)
        self.canvas.bind("<Button-1>", self._toggle)
        self.label.bind("<Button-1>", self._toggle)
        self._draw()

    def _draw(self):
        self.canvas.delete("all")
        self.canvas.create_rectangle(4, 4, 28, 28, outline="#333333", width=2, fill="#ffffff")
        if self.var.get():
            self.canvas.create_line(9, 16, 14, 22, 24, 9, fill="#1a73e8", width=4,
                                    capstyle=tk.ROUND, joinstyle=tk.ROUND)

    def _toggle(self, _event=None):
        if not self._enabled:
            return
        self.var.set(not self.var.get())
        self._draw()

    def get(self):
        return bool(self.var.get())

    def set_enabled(self, enabled):
        self._enabled = bool(enabled)
        cursor = "hand2" if enabled else "arrow"
        self.canvas.configure(cursor=cursor)
        self.label.configure(cursor=cursor, fg="#000000" if enabled else "#999999")


class ScanApp(object):
    def __init__(self, root):
        self.root = root
        self.running = False
        self.proc = None
        self.q = queue.Queue()
        self.last_saved = None

        root.title("网络扫描小工具 v2.0")
        root.geometry("1120x780")
        root.minsize(900, 640)
        root.configure(bg=BG)
        root.protocol("WM_DELETE_WINDOW", self.on_close)

        base_font = tkfont.nametofont("TkDefaultFont")
        self.font_main = base_font.copy()
        self.font_main.configure(size=15)
        self.font_btn = base_font.copy()
        self.font_btn.configure(size=19, weight="bold")
        self.font_small = base_font.copy()
        self.font_small.configure(size=11)
        self.font_log = base_font.copy()
        self.font_log.configure(size=10)

        top = tk.Frame(root, bg=BG)
        top.pack(fill=tk.X, padx=24, pady=16)
        tk.Label(top, text="保存位置：桌面 / PDF网络扫描", font=self.font_main, bg=BG).pack(anchor=tk.W)

        btns = tk.Frame(root, bg=BG)
        btns.pack(fill=tk.X, padx=24, pady=12)
        self.btn_simplex = tk.Button(
            btns, text="单面扫描", font=self.font_btn, command=lambda: self.start("1"),
            padx=46, pady=16, cursor="hand2", relief=tk.RAISED, bd=2,
            activebackground="#cfdff5", disabledforeground="#999999",
        )
        self.btn_simplex.pack(side=tk.LEFT, padx=12)
        self.btn_duplex = tk.Button(
            btns, text="双面扫描", font=self.font_btn, command=lambda: self.start("2"),
            padx=46, pady=16, cursor="hand2", relief=tk.RAISED, bd=2,
            activebackground="#cfdff5", disabledforeground="#999999",
        )
        self.btn_duplex.pack(side=tk.LEFT, padx=12)

        chk_area = tk.Frame(root, bg=BG)
        chk_area.pack(fill=tk.X, padx=24, pady=8)
        self.chk_drop = CheckBox(chk_area, text="删除末页（仅双面扫描）", font=self.font_main, bg=BG)
        self.chk_drop.pack(anchor=tk.W)
        tk.Label(
            chk_area,
            text="双面扫描中，若最后一张纸的反面为空白页，勾选此选项可以在生成的pdf中将末页自动删除。",
            font=self.font_small,
            fg="#555555",
            bg=BG,
            justify=tk.LEFT,
            anchor=tk.W,
            wraplength=1020,
        ).pack(anchor=tk.W, padx=42, pady=4)

        logf = tk.Frame(root, bg=BG)
        logf.pack(fill=tk.BOTH, expand=True, padx=24, pady=8)
        self.logbox = scrolledtext.ScrolledText(
            logf, state=tk.DISABLED, wrap=tk.WORD, height=10, font=self.font_log
        )
        self.logbox.pack(fill=tk.BOTH, expand=True)

        self.status = tk.StringVar(value="就绪")
        tk.Label(root, textvariable=self.status, font=self.font_small, bg=BG, anchor=tk.W,
                 padx=24, pady=10).pack(fill=tk.X)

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
        self.chk_drop.set_enabled(not busy)
        self.status.set("正在扫描，请稍候…" if busy else "就绪")

    def start(self, mode):
        if self.running:
            return
        if not (os.path.isfile(SCAN_SH) and os.access(SCAN_SH, os.X_OK)):
            messagebox.showerror("无法扫描", "找不到可执行的扫描脚本：\n%s" % SCAN_SH)
            return
        args = [SCAN_SH, mode]
        if mode == "2" and self.chk_drop.get():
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