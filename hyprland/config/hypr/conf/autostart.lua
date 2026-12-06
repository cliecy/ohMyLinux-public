-- 只在 Hyprland 启动时运行一次（相当于旧配置的 exec-once）；hyprctl reload 不会重复启动它们。

-- 跨显卡机器用软件光标（host-monitors.lua）时，SDDM / 上一个会话留在显卡光标层上的箭头
-- Hyprland 不会去清，会一直钉在屏幕上；启动后临时开一下硬件光标再关掉，把那一层清空
local function clear_stale_hw_cursor()
  if hl.get_config("cursor.no_hardware_cursors") ~= 1 then
    return
  end
  hl.config({ cursor = { no_hardware_cursors = 0 } })
  hl.timer(function()
    hl.config({ cursor = { no_hardware_cursors = 1 } })
  end, { timeout = 1000, type = "oneshot" })
end

local START = {
  -- Push session env to systemd/D-Bus first, so D-Bus-activated services
  -- (notifications, secrets, portals) and systemd --user units (e.g. nix-ld binaries) get full session env.
  "dbus-update-activation-environment --systemd PATH NIX_LD NIX_LD_LIBRARY_PATH WAYLAND_DISPLAY DISPLAY XDG_CURRENT_DESKTOP XDG_SESSION_TYPE XDG_SESSION_DESKTOP KDE_SESSION_VERSION XDG_MENU_PREFIX DCONF_PROFILE SSH_AUTH_SOCK HYPRLAND_INSTANCE_SIGNATURE XMODIFIERS QT_IM_MODULE",

  -- KWallet: hand the SDDM login password (pam_kwallet5) to kwalletd so the wallet unlocks itself.
  -- KDE runs this via XDG autostart; Hyprland doesn't, so do it here.
  [[sh -c 'for x in /run/current-system/sw/libexec/pam_kwallet_init /usr/share/libpam-kwallet-common/pam_kwallet_init; do [ -x "$x" ] && exec "$x"; done']],

  [[sh -c 'for x in /run/current-system/sw/libexec/hyprpolkitagent /usr/libexec/hyprpolkitagent /usr/lib/hyprpolkitagent/hyprpolkitagent; do [ -x "$x" ] && exec "$x"; done']],
  "fcitx5 -d --replace",
  [[wl-paste --type text --watch sh -c 'wl-paste --list-types 2>/dev/null | grep -qxF x-kde-passwordManagerHint || cliphist store']],
  "wl-paste --type image --watch cliphist store",
  "swayosd-server",
  "hypridle",
  -- waybar 偶发在 GTK3/Wayland 事件处理中段错误，崩溃后自动拉起；
  -- 循环条件检查当前 Hyprland 实例 Socket，普通注销退出后循环立即结束，不会残留进 SDDM / KDE。
  [[sh -c 'sock="${XDG_RUNTIME_DIR:-/run/user/$(id -u)}/hypr/${HYPRLAND_INSTANCE_SIGNATURE}/.socket.sock"; while [ -S "$sock" ]; do waybar; sleep 1; done']],
  -- 通知中心（右上角铃铛 / Super+N）
  "swaync",
  -- 显示器排布变化或配置重载后，把掉到屏幕外的浮动窗口拉回来
  "~/.local/bin/hypr-rescue-windows --watch",
  -- 跨显卡机器：副显卡上的屏关掉再打开后不出帧，自动换一次分辨率救回来（单显卡机器立即退出，见脚本开头）
  "~/.local/bin/hypr-mgpu-kick --watch",
  -- 刚从 Gaming Mode 回来时清掉 gamescope 留下的 HDR 信号（平时什么都不做）
  "~/.local/bin/hypr-reset-hdr",
  "swaybg -c '#1a1b26'",
  "sh -c 'command -v snap >/dev/null && exec snap userd --autostart'",
  "sh -c 'command -v kdeconnectd >/dev/null && exec kdeconnectd; [ -x /run/current-system/sw/libexec/kdeconnectd ] && exec /run/current-system/sw/libexec/kdeconnectd'",
  -- 用户自己加的自启动程序（~/.config/autostart，和 KDE 共用；Super+Ctrl+A 设置）
  "~/.local/bin/hypr-autostart run",
  -- 看门狗：Hyprland 卡死时自动重启，慢性变坏时弹通知问（见 hypr-watchdog 开头的说明）
  "~/.local/bin/hypr-watchdog",

  -- kded6 也会在 Hyprland 里被 D-Bus 拉起，卸载 notificationhelper 模块避免跨会话崩溃弹窗；Plasma 不受影响。
  [[sh -c 'sleep 8; q=$(command -v qdbus6 || command -v qdbus-qt6 || command -v qdbus) && [ -n "$q" ] && "$q" org.kde.kded6 /kded org.kde.kded6.unloadModule kded_notificationhelper 2>/dev/null || true']],
}

hl.on("hyprland.start", function()
  for _, cmd in ipairs(START) do
    hl.exec_cmd(cmd)
  end
  hl.timer(clear_stale_hw_cursor, { timeout = 2000, type = "oneshot" })
end)
