-- Omarchy 风格的 Hyprland 配置（Lua 版）。Hyprland 0.56 起有 hyprland.lua 就优先读它，0.57 起只认 Lua。
-- 和 Hyprland 绑定的伴生进程都由 conf/autostart.lua 启动、随 Hyprland 退出；
-- 这里没有全局 systemd 服务，KDE 会话不受影响。
-- 模块按 require("conf.xxx") 找 ~/.config/hypr/conf/xxx.lua，改哪个文件 Hyprland 就自动重载。
require("conf.env")
require("conf.monitors")
require("conf.input")
require("conf.looknfeel")
require("conf.autostart")
require("conf.bindings")
require("conf.windows")

require("conf.lib").flush_problems()
