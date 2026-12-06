# screen-share

让 Chrome、Zoom 等程序在 Hyprland 和 KDE Plasma 里都能稳定共享屏幕（NixOS 与各 FHS 发行版通用）。`./install-user.sh` 第 6 步会调用它；共享屏幕出问题时先跑检查：

```bash
./screen-share/install.sh          # 链接配置，免 sudo
./screen-share/install.sh --check  # 检查配置和当前会话里的整条链路；有问题退出码为 1，并给出处理命令
```

## 共享屏幕经过哪些环节

程序（Chrome 的 `getDisplayMedia`、Zoom）→ `xdg-desktop-portal` → 当前桌面的后端（Hyprland：`xdg-desktop-portal-hyprland`，弹 `hyprland-share-picker` 选屏幕 / 窗口；KDE：`xdg-desktop-portal-kde`，由 KWin 出画面）→ PipeWire 视频流 → 程序。任何一环连错桌面或和 PipeWire 断开，共享就会失败，而且多半没有报错提示。

## 修了哪些问题，各在哪里

| 问题 | 后果 | 处理 | 位置 |
|---|---|---|---|
| PipeWire 加载 X11 提示音模块，注销时 XWayland 一退出它就段错误崩溃 | PipeWire 自动重启后，已经连着它的共享后端连不回来 | 关掉这个模块 | `pipewire/10-ohmylinux-no-x11-bell.conf` → `~/.config/pipewire/pipewire.conf.d/` |
| `xdg-desktop-portal-hyprland` 只在启动时连一次 PipeWire | PipeWire 重启后 Hyprland 里共享一直失败 | 绑到 `pipewire.service`，跟着重启 / 停止 | `systemd/xdg-desktop-portal-hyprland-pipewire.conf` → `~/.config/systemd/user/xdg-desktop-portal-hyprland.service.d/` |
| Hyprland 退出后 `user@` 不结束（有 SSH 会话或开了 linger），门户带着 Hyprland 的环境留到 KDE | KDE 里共享交给 Hyprland 的后端，必然失败 | Plasma 启动时停掉旧门户 | `kde/plasma-env/ohmylinux-drop-hyprland-env.sh` |
| Hyprland 里远程控制（RemoteDesktop）会退回 KDE 后端，而它离开 KWin 用不了 | 走这条路共享的程序卡住或失败 | 在 Hyprland 里关掉 RemoteDesktop / Clipboard，程序改走 ScreenCast | `hyprland/config/xdg-desktop-portal/hyprland-portals.conf` |
| NixOS 上直接装 `pkgs.zoom-us`，Zoom 的 FHS 环境里没有门户后端 | Zoom 判断不了能否用 PipeWire 共享 | `ohmylinux.toml` 的 `packages.nix` 里写 `"zoom-us"` 时自动改用 `programs.zoom-us`，按本机桌面自动带上 KDE / Hyprland 后端 | `nixos/modules/apps.nix` |

用 `hypr-session-switch` 切会话不受上面「残留」类问题影响（它会把 `user@` 一起停掉）。

## 使用提示

- **Hyprland**：点共享后先在程序自己的窗口里选，再在 `hyprland-share-picker` 里选屏幕或窗口。
- **Zoom**：共享失败时到 设置 → 共享屏幕 → 高级 → 屏幕捕获模式，改成 PipeWire（默认「自动」在 Wayland 下也会用 PipeWire）。
- **摄像头**：Iriun 这类 v4l2loopback 虚拟摄像头（`exclusive_caps=1`）只在手机推流时才出现在设备列表里。先连上手机，再打开会议软件的设置；否则重开一次设置页。
- 手动重启 PipeWire（`systemctl --user restart pipewire`）后，Hyprland 的共享后端会自动跟着重启，但之前通过门户注册的全局快捷键要重开对应程序才会恢复。KDE 里重启 PipeWire 后若共享失败，重新登录一次。
