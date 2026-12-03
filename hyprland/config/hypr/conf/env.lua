local lib = require("conf.lib")

hl.env("XCURSOR_SIZE", "24")
hl.env("HYPRCURSOR_SIZE", "24")
hl.env("QT_QPA_PLATFORM", "wayland;xcb")
hl.env("QT_QPA_PLATFORMTHEME", "kde")
hl.env("QT_WAYLAND_DISABLE_WINDOWDECORATION", "1")
hl.env("GDK_BACKEND", "wayland,x11,*")
hl.env("SDL_VIDEODRIVER", "wayland,x11")
hl.env("MOZ_ENABLE_WAYLAND", "1")
hl.env("ELECTRON_OZONE_PLATFORM_HINT", "auto")

-- Let Chromium/Electron apps (Claude, Slack, Termius, Chrome, VSCode...) detect "KDE"
-- and use KWallet, the same secret store as the KDE session. "Hyprland" stays first,
-- so portals still read hyprland-portals.conf.
hl.env("XDG_CURRENT_DESKTOP", "Hyprland:KDE")
hl.env("KDE_SESSION_VERSION", "6")
-- KDE 的菜单文件叫 plasma-applications.menu；不设前缀时 kded6 / Dolphin 找不到菜单，
-- 「打开方式」列表和应用菜单是空的
hl.env("XDG_MENU_PREFIX", "plasma-")

-- fcitx5 (Chinese / Japanese input)
hl.env("XMODIFIERS", "@im=fcitx")
hl.env("QT_IM_MODULE", "fcitx")
hl.env("SDL_IM_MODULE", "fcitx")

hl.config({
  xwayland = {
    force_zero_scaling = true,
  },
  ecosystem = {
    no_update_news = true,
    no_donation_nag = true,
  },
})

-- Hyprland-only GTK settings layer: writes go to ~/.config/dconf/hyprland,
-- anything unset falls through to the shared (KDE) database.
-- Holds dark theme / icons / color-scheme so KDE stays as it is.
hl.env("DCONF_PROFILE", (os.getenv("XDG_CONFIG_HOME") or (lib.home .. "/.config")) .. "/dconf/hyprland.profile")

-- SSH agent: same gcr-ssh-agent socket the KDE session uses
hl.env("SSH_AUTH_SOCK", lib.runtime .. "/gcr/ssh")

-- 显卡专用环境变量（NixOS 下由 gpu.nix 软链接到 /etc/ohmylinux/hypr-gpu.lua，Kubuntu 下由 install.sh 生成：
-- 纯 NVIDIA 独显直连时写入 LIBVA_DRIVER_NAME / __GLX_VENDOR_LIBRARY_NAME / NVD_BACKEND，其他情况为空）
lib.load_lua(lib.state .. "/gpu.lua")
