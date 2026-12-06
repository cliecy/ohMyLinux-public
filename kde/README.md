# kde

KDE Plasma 6 的用户层配置（NixOS 与各 FHS 发行版通用，免 sudo）。`./install-user.sh` 第 6 步会调用它；只改 KDE 时单独跑：

```bash
./kde/install.sh          # 写入，KDE 正在运行时立即生效
./kde/install.sh --check  # 只检查，不改；有问题退出码为 1
```

系统层（SDDM、Plasma 6、KWallet PAM、KDE 应用）在 `nixos/modules/desktop.nix`；其他发行版用各自的 Plasma 6 软件包（如 Kubuntu 的 `kubuntu-desktop`）。

## 管哪些东西

| 项目 | 写到哪里 | 说明 |
|---|---|---|
| Wayland 输入法 = Fcitx 5 | `kwinrc` `[Wayland] InputMethod` | KDE Wayland 下 fcitx5 必须由 KWin 拉起；NixOS 上指向 `/run/current-system/sw/share/applications/` |
| XWayland 程序的输入法 | `~/.config/environment.d/90-fcitx5.conf` | 只设 `XMODIFIERS`。`GTK_IM_MODULE` / `QT_IM_MODULE` 在 KDE Wayland 下应留空 |
| 鼠标前侧键（`Super+Tab`，需开启 `features.mouse_buttons`）| `kglobalshortcutsrc` `[kwin] Overview` | 桌面总览，再按一次关掉；`Super+Tab` 从「遍历窗口」上摘掉，遍历窗口留给 `Alt+Tab` |
| 鼠标后侧键（按住 `Super`，需开启 `features.mouse_buttons`）| `kwinrc` `[MouseBindings]` | 按住 + 左键拖动 = 移动窗口，按住 + 右键拖动 = 调整大小（Plasma 6 默认值，写死防止被改）；单按 = 应用启动器（KWin 内置） |
| Hyprland 残留环境变量与门户服务 | `~/.config/plasma-workspace/env/ohmylinux-drop-hyprland-env.sh` | 见下 |

侧键本身由 keyd 在系统层改成 `Super+Tab` / `Super`（`mouse-buttons/`），这里只决定 KDE 怎么响应这两个组合。没开 `features.mouse_buttons` 时不动 KDE 的快捷键。

## 为什么要清 Hyprland 的环境变量

Hyprland 启动时把 `HYPRLAND_INSTANCE_SIGNATURE`、`DCONF_PROFILE`、`QT_IM_MODULE` 推进 systemd 用户环境。开了 linger（`host.nix` 里 `linger = true`）或者还有 SSH 会话时，Hyprland 注销后 `user@` 不会结束，这些变量就留了下来；Plasma 6 的 `startplasma` 又会把 systemd 用户环境里除 `XDG_*`、`DISPLAY`、`WAYLAND_*` 之外的变量全部导入 KDE 会话。结果是 KDE 里的 GTK 程序读写 Hyprland 专用的 dconf 层，Qt 程序绕开 Wayland 输入法协议，脚本以为自己在 Hyprland 里。

`plasma-env/` 里的脚本在那次导入之前执行，把它们删掉。门户服务（`xdg-desktop-portal` 及其后端）也一样会带着 Hyprland 的环境留下来，进 KDE 后屏幕共享会交给 Hyprland 的后端而失败（见 `screen-share/`），所以同一个脚本也把它们停掉，之后由 D-Bus 按 KDE 的环境重新拉起。用 `hypr-session-switch` 切会话不受影响（它会把 `user@` 一起停掉）。

## 注意

- KDE 运行时 kglobalaccel 在 `kwin_wayland` 进程里，直接改 `kglobalshortcutsrc` 会被它写回覆盖。脚本在 KDE 运行时走 kglobalaccel 的 D-Bus 接口，不在运行时才直接改文件。
- 不要整份拷贝 KDE 的 rc 文件到新机器（里面混着屏幕 UUID 等硬件强绑定的内容），要固定的设置加到 `install.sh` 里，并在 `--check` 里加对应检查。
