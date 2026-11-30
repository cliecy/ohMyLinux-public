-- ===== 平铺 / 浮动 默认行为 =====
-- Hyprland 默认: 所有窗口平铺; 只有对话框、子窗口、固定大小的窗口会被自动浮动.
-- Super+T 随时切换当前窗口的平铺/浮动.
--
-- 想要"默认全部浮动", 取消下一行注释:
-- hl.window_rule({ match = { class = ".*" }, float = true })

-- QQ / 微信: 默认浮动居中 (包括图片查看等子窗口)
hl.window_rule({ match = { class = "^(QQ|qq|wechat)$" }, float = true, center = true })

-- Floating utility windows
hl.window_rule({
  match = { class = "^(org.pulseaudio.pavucontrol|pavucontrol|blueman-manager|nm-connection-editor|org.kde.kwalletmanager5|org.kde.kwalletmanager|xdg-desktop-portal-gtk|org.kde.polkit-kde-authentication-agent-1|hyprpolkitagent|nwg-displays|kcmshell6|org.kde.kcmshell6)$" },
  float = true,
})
hl.window_rule({
  match = { class = "^(org.pulseaudio.pavucontrol|pavucontrol|blueman-manager|nm-connection-editor|org.kde.kwalletmanager5|org.kde.kwalletmanager|nwg-displays|kcmshell6|org.kde.kcmshell6)$" },
  center = true,
})
hl.window_rule({
  match = { class = "^(org.pulseaudio.pavucontrol|pavucontrol|blueman-manager|nm-connection-editor|kcmshell6|org.kde.kcmshell6)$" },
  size = "900 600",
})
hl.window_rule({ match = { class = "^(nwg-displays)$" }, size = "1100 720" })
hl.window_rule({ match = { title = "^(Picture-in-Picture|画中画)$" }, float = true, pin = true })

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

-- Waydroid（明日方舟）: 固定 16:9 浮动窗口, 平铺会把画面拉变形
hl.window_rule({ match = { class = "^(Waydroid)$" }, float = true, size = "640 360", center = true })
