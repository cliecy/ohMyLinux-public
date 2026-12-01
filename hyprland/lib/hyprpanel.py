"""hypr-*-panel 共用的部分：配色、弹出浮层、单实例开关、后台命令。

浮层是一个铺满当前屏幕的透明 layer-shell 窗口，面板卡片放在某个角上：
  - 点卡片外面 = 关闭（像弹出菜单一样）
  - Esc = 关闭
  - 再执行一次同一个命令 = 关闭（快捷键、顶栏图标都是开关）
不挡顶栏：透明层遵守 waybar 的独占区，点顶栏图标照常响应。
"""
import fcntl
import os
import signal
import subprocess
import sys
import threading

# NixOS：系统默认 python3 不带全局 GI_TYPELIB_PATH，自动转交由 desktop.nix 生成的专用运行时
if os.path.exists("/etc/ohmylinux/hyprpanel-python") and not os.environ.get("_HYPRPANEL_WRAPPED"):
    os.execv("/etc/ohmylinux/hyprpanel-python", ["/etc/ohmylinux/hyprpanel-python", *sys.argv])

import gi  # noqa: E402

gi.require_version("Gtk", "3.0")
gi.require_version("Gdk", "3.0")
gi.require_version("GtkLayerShell", "0.1")
from gi.repository import GLib, Gdk, Gtk, GtkLayerShell  # noqa: E402

# NixOS 的 /etc/ohmylinux/hyprpanel-python 为了加载 GtkLayerShell 临时设了 LD_LIBRARY_PATH；
# GI 模块加载完后立即还原，避免从面板启动的 KDE / Qt 程序继承 GTK3 库路径。
if "_HYPRPANEL_ORIG_LD" in os.environ:
    _orig_ld = os.environ.pop("_HYPRPANEL_ORIG_LD")
    if _orig_ld == "__UNSET__":
        os.environ.pop("LD_LIBRARY_PATH", None)
    else:
        os.environ["LD_LIBRARY_PATH"] = _orig_ld

BIN = os.path.expanduser("~/.local/bin")
_LOCK_FILE = None

# Tokyo Night，和 waybar / swaync 一致
CSS = """
@define-color fg     #c0caf5;
@define-color bg     #1a1b26;
@define-color card   #24283b;
@define-color line   #3b4261;
@define-color accent #7aa2f7;
@define-color soft   #a9b1d6;
@define-color muted  #737aa2;
@define-color red    #f7768e;
@define-color green  #9ece6a;
@define-color yellow #e0af68;

* { font-family: "Noto Sans CJK SC", "JetBrains Mono", "Font Awesome 6 Free Solid", "Font Awesome 7 Free Solid"; font-size: 13px; }
window { background: transparent; }
.panel {
  background: alpha(@bg, 0.97);
  border: 1px solid @line;
  border-radius: 14px;
  padding: 14px;
  color: @fg;
}
.title { font-size: 15px; font-weight: bold; }
.subtle { color: @muted; font-size: 12px; }
.section { color: @soft; font-weight: bold; font-size: 12px; }
.card {
  background: @card;
  border-radius: 10px;
  padding: 12px 12px 10px 12px;
}
.monname { font-size: 14px; font-weight: bold; }
.chip { border-radius: 9px; padding: 1px 8px; font-size: 11px; }
.chip.on  { background: alpha(@green, 0.18); color: @green; }
.chip.off { background: alpha(@muted, 0.25); color: @soft; }
.rowlabel { color: @soft; min-width: 44px; }
.value { color: @fg; min-width: 30px; font-family: "JetBrains Mono"; }

button {
  background: alpha(@line, 0.55);
  color: @soft;
  border: none;
  border-radius: 7px;
  padding: 4px 10px;
  box-shadow: none;
  text-shadow: none;
  -gtk-icon-shadow: none;
  min-height: 0;
}
button:hover { background: @line; color: @fg; }
button.active { background: @accent; color: @bg; font-weight: bold; }
button.danger:hover { background: alpha(@red, 0.25); color: @red; }
button.flat { background: transparent; padding: 2px 6px; color: @muted; }
button.flat:hover { color: @fg; background: alpha(@line, 0.5); }
button.icon { min-width: 30px; padding: 4px 6px; }
button.icon.active { background: alpha(@red, 0.25); color: @red; }

/* 快捷开关方块 */
button.tile {
  background: @card;
  border-radius: 10px;
  padding: 9px 10px;
}
button.tile:hover { background: @line; }
button.tile.on { background: @accent; }
button.tile .tileicon { font-size: 15px; color: @soft; min-width: 22px; }
button.tile .tilename { color: @fg; font-weight: bold; }
button.tile .tilesub { color: @muted; font-size: 11px; }
button.tile.on .tileicon, button.tile.on .tilename { color: @bg; }
button.tile.on .tilesub { color: alpha(@bg, 0.75); }

/* 列表行（输出设备、Wi-Fi、蓝牙设备） */
button.listrow {
  background: transparent;
  border-radius: 7px;
  padding: 5px 8px;
}
button.listrow:hover { background: @line; }
button.listrow.current { background: alpha(@accent, 0.18); }
button.listrow.current label { color: @accent; }
button.listrow label { color: @fg; }
button.listrow .subtle { color: @muted; }

scale { padding: 0; margin: 0; }
scale trough { background: @line; border-radius: 4px; min-height: 6px; border: none; }
scale highlight { background: @accent; border-radius: 4px; border: none; }
scale slider {
  background: @fg; border: none; border-radius: 9px;
  min-width: 16px; min-height: 16px; margin: -6px; box-shadow: none;
}
scale:disabled highlight { background: @muted; }

switch { background: @line; border: none; border-radius: 11px; min-width: 40px; min-height: 22px; padding: 0; }
switch:checked { background: @accent; }
switch slider { background: @fg; border: 2px solid transparent; border-radius: 11px; min-width: 18px; min-height: 18px; margin: 0; box-shadow: none; }

/* 电源面板的大按钮 */
button.power {
  background: alpha(@card, 0.95);
  border: 1px solid @line;
  border-radius: 18px;
  padding: 22px 26px;
  min-width: 96px;
}
button.power:hover, button.power:focus { background: @line; border-color: @accent; }
button.power .powericon { font-size: 34px; color: @soft; }
button.power .powername { font-size: 14px; color: @fg; font-weight: bold; }
button.power .powerkey { font-size: 11px; color: @muted; }
button.power.danger:hover, button.power.danger:focus { border-color: @red; }
button.power.danger:hover .powericon, button.power.danger:focus .powericon { color: @red; }

calendar {
  background: transparent;
  color: @fg;
  border: none;
  padding: 4px;
  font-size: 13px;
}
calendar.header { background: transparent; border: none; color: @fg; }
calendar.button { color: @soft; background: transparent; }
calendar.button:hover { color: @fg; }
calendar:selected { background: @accent; color: @bg; border-radius: 6px; }
calendar.highlight { color: @accent; font-weight: bold; }
calendar:indeterminate { color: alpha(@muted, 0.6); }
"""


def run(args, timeout=5):
    """运行命令返回 stdout；失败返回空字符串。"""
    try:
        return subprocess.run(args, capture_output=True, text=True, timeout=timeout,
                              env={**os.environ, "LANG": "C.UTF-8", "LC_ALL": "C.UTF-8"}).stdout
    except Exception:
        return ""


def spawn(args):
    """后台启动，不等结果（打开设置程序等）。"""
    subprocess.Popen(args, start_new_session=True,
                     stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)


def bg(work, then=None):
    """在线程里跑 work()，结果交回主线程的 then(result)。"""
    def wrap():
        r = work()
        if then:
            GLib.idle_add(lambda: (then(r), False)[1])
    threading.Thread(target=wrap, daemon=True).start()


def label(text, *classes, xalign=0.0, **kw):
    lab = Gtk.Label(label=text, xalign=xalign, **kw)
    for c in classes:
        lab.get_style_context().add_class(c)
    return lab


def set_class(widget, cls, on):
    ctx = widget.get_style_context()
    (ctx.add_class if on else ctx.remove_class)(cls)


def _lockpath(name):
    runtime_dir = os.environ.get("XDG_RUNTIME_DIR") or f"/run/user/{os.getuid()}"
    return os.path.join(runtime_dir, f"{name}.lock")


def acquire_or_toggle(name):
    """用 flock 保证单实例：已有实例持锁就发 SIGTERM 关掉它并返回 False；否则持锁返回 True。"""
    global _LOCK_FILE
    path = _lockpath(name)
    f = open(path, "a+")
    try:
        fcntl.flock(f.fileno(), fcntl.LOCK_EX | fcntl.LOCK_NB)
    except BlockingIOError:
        try:
            f.seek(0)
            pid = int(f.read().strip())
            with open(f"/proc/{pid}/cmdline", "rb") as cf:
                if name.encode() in cf.read():
                    os.kill(pid, signal.SIGTERM)
        except (OSError, ValueError):
            pass
        f.close()
        return False
    f.seek(0)
    f.truncate()
    f.write(f"{os.getpid()}\n")
    f.flush()
    _LOCK_FILE = f
    return True


class LayerPanel(Gtk.Window):
    """铺满当前屏幕的透明浮层，卡片放在 halign/valign 指定的位置。"""

    def __init__(self, name, halign=Gtk.Align.END, valign=Gtk.Align.START,
                 margins=(6, 8, 8, 8), dim=False, width=400):
        super().__init__()
        self.name = name
        GtkLayerShell.init_for_window(self)
        GtkLayerShell.set_namespace(self, name)
        GtkLayerShell.set_layer(self, GtkLayerShell.Layer.OVERLAY)
        for edge in (GtkLayerShell.Edge.TOP, GtkLayerShell.Edge.BOTTOM,
                     GtkLayerShell.Edge.LEFT, GtkLayerShell.Edge.RIGHT):
            GtkLayerShell.set_anchor(self, edge, True)
        GtkLayerShell.set_keyboard_mode(self, GtkLayerShell.KeyboardMode.EXCLUSIVE)
        if dim:
            GtkLayerShell.set_exclusive_zone(self, -1)  # 盖住整个屏幕，包括顶栏

        screen = Gdk.Screen.get_default()
        visual = screen.get_rgba_visual()
        if visual:
            self.set_visual(visual)  # 有 RGBA 视觉后 CSS 的透明 / 半透明背景才生效

        prov = Gtk.CssProvider()
        prov.load_from_data(CSS.encode())
        Gtk.StyleContext.add_provider_for_screen(screen, prov, Gtk.STYLE_PROVIDER_PRIORITY_APPLICATION)

        self.catcher = Gtk.EventBox()
        self.catcher.set_visible_window(False)
        if dim:  # 全屏变暗：GTK 自己画窗口背景时会用透明覆盖掉，所以接管背景、用 cairo 画
            self.set_app_paintable(True)
            self.connect("draw", self._draw_dim)
        self.catcher.connect("button-press-event", self._on_outside)
        self.add(self.catcher)

        # 内层 EventBox 包裹面板卡片并截断点击冒泡，避免带独立 GdkWindow 的子控件（按钮、滑块、日历）
        # 因事件坐标相对于子控件自身而误触发外层 _on_outside 关闭面板。
        self.card_box = Gtk.EventBox()
        self.card_box.set_visible_window(False)
        self.card_box.set_halign(halign)
        self.card_box.set_valign(valign)
        top, right, bottom, left = margins
        self.card_box.set_margin_top(top)
        self.card_box.set_margin_end(right)
        self.card_box.set_margin_bottom(bottom)
        self.card_box.set_margin_start(left)
        self.card_box.connect("button-press-event", lambda *_: True)

        self.card = Gtk.Box(orientation=Gtk.Orientation.VERTICAL, spacing=10)
        self.card.get_style_context().add_class("panel")
        if width:
            self.card.set_size_request(width, -1)
        self.card_box.add(self.card)
        self.catcher.add(self.card_box)

        self.connect("key-press-event", self._on_key)
        self.connect("destroy", lambda *_: self.quit())

    @staticmethod
    def _draw_dim(_w, cr):
        cr.set_source_rgba(0, 0, 0, 0.5)
        cr.set_operator(1)  # cairo.OPERATOR_SOURCE
        cr.paint()
        cr.set_operator(2)  # 恢复 OVER，子控件照常画
        return False

    def header(self, text, *extra_buttons):
        head = Gtk.Box(spacing=4)
        head.pack_start(label(text, "title"), False, False, 0)
        close = Gtk.Button(label="")
        close.get_style_context().add_class("flat")
        close.set_tooltip_text("关闭 (Esc)")
        close.connect("clicked", lambda *_: self.quit())
        head.pack_end(close, False, False, 0)
        for b in reversed(extra_buttons):
            head.pack_end(b, False, False, 0)
        self.card.pack_start(head, False, False, 0)
        return head

    def flat_button(self, text, tooltip, callback):
        b = Gtk.Button(label=text)
        b.get_style_context().add_class("flat")
        b.set_tooltip_text(tooltip)
        b.connect("clicked", lambda *_: callback())
        return b

    def launch(self, args):
        """打开别的程序并关掉面板。"""
        spawn(args)
        self.quit()

    def _on_outside(self, _w, _ev):
        self.quit()
        return True

    def on_key(self, ev):
        """子类可覆盖：返回 True 表示已处理。"""
        return False

    def _on_key(self, _w, ev):
        if ev.keyval == Gdk.KEY_Escape:
            self.quit()
            return True
        return self.on_key(ev)

    def quit(self):
        # 进程退出时内核会自动释放 _LOCK_FILE 上的 flock，不删除锁文件避免与新实例竞态
        Gtk.main_quit()


def main(name, factory):
    """单实例入口：已开着就关掉，否则建面板。"""
    if not acquire_or_toggle(name):
        return 0
    win = factory()
    GLib.unix_signal_add(GLib.PRIORITY_DEFAULT, signal.SIGTERM, lambda: (win.quit(), False)[1])
    GLib.unix_signal_add(GLib.PRIORITY_DEFAULT, signal.SIGINT, lambda: (win.quit(), False)[1])
    win.show_all()
    Gtk.main()
    return 0
