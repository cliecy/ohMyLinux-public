local lib = require("conf.lib")

-- 默认排布：什么都没写死，交给 Hyprland 自动配置（首选模式、自动排布）。
-- 图形化调整出来的排布（hypr-display-layout，包装 nwg-displays）
-- 写到 ~/.local/state/hypr/monitor-layout.conf，在下面读进来；--reset 回到这里。
-- 想固定多台屏的排布 / 缩放：仿照下面的示例，用 desc: 描述匹配（不认接口名：
-- 换线、换接口（DP / HDMI）后左右也不会对调），取消注释并填进自己显示器的描述。
--
-- 示例（两台 27" 4K 横屏，统一 2 倍缩放，逻辑尺寸 1920x1080，顶端对齐并排）：
--   local mainMon = "desc:厂商名 型号名 序列号"        -- 用 hyprctl monitors 查 description
--   local sideMon  = "desc:另一台 型号名 序列号"
--
--   想把某台竖过来：在它那条规则里加 transform = 1（顺时针 90°，方向反了改成 3），
--   再按需调 position 让两台垂直居中，并给它加一条主从布局规则（见下面「竖屏布局」）。
--
--   hl.monitor({ output = mainMon, mode = "3840x2160@60", position = "0x0", scale = "2" })
--
-- AMD 显卡接 HDMI 4K 屏的提示：HDMI 默认用电视标准时序（VIC 97，594MHz），amdgpu 会改发
-- 有限范围 RGB（16-235），显示器按全范围解读，画面发灰发白。改用 CVT-RB 电脑时序即可全范围：
--   hl.monitor({ output = mainMon,
--     mode = "modeline 533.25 3840 3888 3920 4000 2160 2163 2168 2222 +hsync -vsync",
--     position = "0x0", scale = "2" })
-- 显示器不认这个时序时改回 "3840x2160@60"。

-- 接进任何显示器都用它的首选模式自动配置（单屏、多屏、临时接投影都直接能亮）
hl.monitor({ output = "", mode = "preferred", position = "auto", scale = "auto" })

-- 图形化调出来的排布（hypr-display-layout）；空文件或没有 = 用上面的自动配置。
-- 读的是 nwg-displays 写的 hyprlang 版 monitor= 行：Ubuntu 上的旧版只会写这种格式。
lib.load_monitor_rules(lib.state .. "/monitor-layout.conf")

-- 单屏模式（hypr-monitor-solo，Super+Alt+←/→）关掉的那台写在这里；放在上面几条之后才能覆盖。
-- 平时是空的。格式保持 "monitor = desc:..., disable"，Gaming Mode 的会话脚本也按这行找被关掉的屏。
lib.load_monitor_rules(lib.state .. "/monitor-solo.conf")

-- 本机专属光标设置（由 install.sh 写入；其他机器为空）：显示器分接在不同显卡上时关硬件光标
-- （否则光标离开的那块屏会残留一个不动的光标），加了绑定后也可指定默认主屏。换了接线方式后重跑 install.sh
lib.load_lua(lib.state .. "/host-monitors.lua")

-- ===== 工作区不固定到显示器 =====
-- 工作区没有「归属」：Super+数字总在焦点所在的屏上显示它，在别的屏上就搬过来
-- （正显示着就两屏对调，见 bin/hypr-workspace-go）。单屏、双屏同一套逻辑。
-- 这里不设 persistent：没绑显示器的常驻工作区每次 hyprctl reload 都会被挪回同一块屏。
-- 顶栏按屏分组显示各屏上有哪些工作区（waybar 的 hyprland/workspaces + custom/ws-other）。

-- 竖屏布局：两台都横着时不用。哪天把副屏竖过来，取消下一段注释，
-- 那块屏上的工作区就用主从布局（主窗口在上，其余在下面排成一排）。
-- hl.workspace_rule({ workspace = "m[desc:副屏描述]", layout = "master", layout_opts = { orientation = "top" } })
