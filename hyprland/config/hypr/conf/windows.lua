-- ===== 平铺 / 浮动 默认行为 =====
-- Hyprland 默认: 所有窗口平铺; 只有对话框、子窗口、固定大小的窗口会被自动浮动.
-- Super+T 随时切换当前窗口的平铺/浮动.
--
-- 想要"默认全部浮动", 取消下一行注释:
-- hl.window_rule({ match = { class = ".*" }, float = true })

-- QQ / 微信: 默认浮动居中 (包括图片查看等子窗口)
hl.window_rule({ match = { class = "^(QQ|qq|wechat)$" }, float = true, center = true })

-- Zoom Workplace（走 XWayland，类名 zoom）：主窗口、会议窗口，以及会议里的参会者、聊天、设置、
-- 各种提示框都是独立的普通窗口，平铺会把它们全挤进布局里。全部浮动
hl.window_rule({ match = { class = "^(zoom)$" }, float = true })
-- 主窗口（"Zoom Workplace - 免费账户"）和会议窗口：Zoom 记住的大小按物理像素算，
-- 在开了缩放的屏上会超出屏幕，打开时按屏幕大小给一个初始尺寸并居中。标题含英文和简体中文界面两种
hl.window_rule({
  match = { class = "^(zoom)$", title = "^(Zoom Workplace.*|Zoom Meeting|Zoom会议|Meeting|会议)$" },
  size = "monitor_w*0.65 monitor_h*0.8",
  center = true,
})
-- 共享屏幕时的悬浮工具条、悬浮视频小窗、消息提醒（Zoom 程序里写死的窗口名）：切工作区也跟着，不抢焦点
hl.window_rule({
  match = { class = "^(zoom)$", title = "^(as_toolbar|zoom_linux_float_video_window|zoom_linux_float_message_reminder)$" },
  pin = true,
  no_initial_focus = true,
})

-- Steam（类名 steam）：好友列表、设置、游戏属性、下载等都是单独窗口，只让标题正好是 "Steam" 的主窗口平铺
hl.window_rule({ match = { class = "^(steam)$", title = "negative:^(Steam)$" }, float = true })
-- 右下角的好友上线 / 成就提示
hl.window_rule({ match = { class = "^(steam)$", title = "^(notificationtoasts_.*_desktop)$" }, no_initial_focus = true })

-- 浏览器网页共享屏幕时弹的提示条（Chrome / Edge 的「xxx 正在共享您的屏幕。」、Firefox 的共享指示器）：
-- 平铺会占掉半个屏幕；放到屏幕底部居中，切工作区也跟着，不抢焦点
hl.window_rule({
  match = {
    class = "^(google-chrome|microsoft-edge|chromium|chromium-browser|firefox)$",
    title = "^(.* is sharing (your screen|a window|a Chrome tab|a Microsoft Edge tab).*|.*正在(共享|分享)(您的屏幕|窗口| ?Chrome 标签页| ?Microsoft Edge 标签页).*|Firefox — (Sharing Indicator|共享指示器))$",
  },
  float = true,
  pin = true,
  no_initial_focus = true,
  move = "(monitor_w-window_w)*0.5 monitor_h-window_h-24",
})

-- Telegram 看图 / 看视频窗口（标题随界面语言，这是默认英文界面的；装了中文语言包要把译名加进来）
hl.window_rule({
  match = { class = "^(org.telegram.desktop|TelegramDesktop)$", title = "^(Media viewer)$" },
  float = true,
  center = true,
})

-- Floating utility windows
hl.window_rule({
  match = { class = "^(org.pulseaudio.pavucontrol|pavucontrol|blueman-manager|blueman-adapters|nm-connection-editor|org.kde.kwalletmanager5|org.kde.kwalletmanager|xdg-desktop-portal-gtk|org.freedesktop.impl.portal.desktop.kde|org.kde.polkit-kde-authentication-agent-1|hyprpolkitagent|nwg-displays|kcmshell6|org.kde.kcmshell6|nvidia-settings|solaar|io.github.pwr_solaar.solaar|piper|org.freedesktop.Piper|swappy|virt-manager|.virt-manager-wrapped)$" },
  float = true,
})
hl.window_rule({
  match = { class = "^(org.pulseaudio.pavucontrol|pavucontrol|blueman-manager|blueman-adapters|nm-connection-editor|org.kde.kwalletmanager5|org.kde.kwalletmanager|nwg-displays|kcmshell6|org.kde.kcmshell6|nvidia-settings|solaar|io.github.pwr_solaar.solaar|piper|org.freedesktop.Piper|swappy|virt-manager|.virt-manager-wrapped)$" },
  center = true,
})
hl.window_rule({
  match = { class = "^(org.pulseaudio.pavucontrol|pavucontrol|blueman-manager|nm-connection-editor|kcmshell6|org.kde.kcmshell6)$" },
  size = "900 600",
})
hl.window_rule({ match = { class = "^(nwg-displays)$" }, size = "1100 720" })
-- 画中画：Firefox 叫 Picture-in-Picture，Chrome / Edge 叫 Picture in picture，中文界面都是"画中画"
hl.window_rule({ match = { title = "^(Picture-in-Picture|Picture in picture|画中画)$" }, float = true, pin = true })

-- Gwenview（KDE 看图）: 默认浮动居中
-- 它会恢复上次的"最大化"状态, 屏蔽掉以免浮动窗口一打开就被撑满
hl.window_rule({
  match = { class = "^(org.kde.gwenview)$" },
  suppress_event = "maximize",
  float = true,
  size = "1200 800",
  center = true,
})

-- Slight transparency on unfocused terminals, like Omarchy
hl.window_rule({ match = { class = "^(Alacritty)$" }, opacity = "0.97 0.9" })

-- Don't let XWayland drag ghosts steal focus
hl.window_rule({
  match = { class = "^$", title = "^$", xwayland = true, float = true, fullscreen = false, pin = false },
  no_focus = true,
})

-- Blur behind bar / launcher / notifications
hl.layer_rule({ match = { namespace = "waybar" }, blur = true })
hl.layer_rule({ match = { namespace = "launcher" }, blur = true })
-- swaync 的通知弹窗 / 通知中心（命名空间不是 notifications）；ignore_alpha 让铺满屏幕的透明底不被模糊
hl.layer_rule({ match = { namespace = "^(swaync-control-center|swaync-notification-window)$" }, blur = true, ignore_alpha = 0.3 })
hl.layer_rule({ match = { namespace = "wofi" }, blur = true })
hl.layer_rule({ match = { namespace = "hypr-ddc-panel" }, blur = true })

