# 一键切换会话

在 Hyprland 里按快捷键，直接进入 KDE 或 Steam Gaming Mode，不经过登录界面；
Gaming Mode 里 Steam 的「切换到桌面」直接回到 Hyprland。

| 从 | 操作 | 到 |
|---|---|---|
| Hyprland | `Super+Ctrl+Alt+Shift+K` | KDE Plasma |
| Hyprland | `Super+Ctrl+Alt+Shift+G` | Steam Gaming Mode |
| Gaming Mode | Steam 菜单 →「切换到桌面」 | Hyprland |

快捷键故意用四个修饰键，平时不会误按。按下后不再确认，没保存的东西会直接丢掉。

## 怎么保证会话干净

`/usr/local/sbin/ohmylinux-session-switch` 以 root 身份运行（脚本本身由 `systemd-run` 托管，
不会跟着会话一起被结束）：

1. 写一个一次性的 SDDM 自动登录配置 `/etc/sddm.conf.d/zz-ohmylinux-oneshot.conf`
2. 停掉 SDDM，`loginctl terminate-user` 结束这个用户的**全部**会话
   （包括之前切换残留的、SSH 登录的、tmux 里的进程）
3. 等 `user@<uid>.service` 也退出。这一步很关键：systemd 用户管理器不退出的话，
   上一个桌面导入的 `WAYLAND_DISPLAY` 等变量会带进下一个会话（Gaming Mode 进不去就是这个原因）
4. 重新启动 SDDM，按一次性配置自动登录到目标会话；登录成功后删掉那个配置

所以下次正常开机、注销后，登录界面还是原来的样子，要输密码。

## 安装

`./bootstrap.sh` 会自动安装（NixOS 上由 `nixos/modules/gaming-and-sessions.nix` 提供）。在其他发行版上也可以单独运行：

```bash
./session-switch/install.sh
```

它会做三件事（需要 sudo）：

- 安装上面的脚本，以及 Steam「切换到桌面」会调用的 `/usr/lib/os-session-select`
- 写 `/etc/sudoers.d/ohmylinux-session-switch`：只允许当前用户免密码运行
  `ohmylinux-session-switch hyprland|kde|gaming` 这三条命令
- 注释掉 `/etc/sddm.conf` 里 `[Autologin]` 下的 `Session=` 行（原文件备份为 `.ohmylinux-bak`）。
  `/etc/sddm.conf` 优先级高于 `sddm.conf.d/`，不注释的话一次性配置里的会话会被盖成 plasma；
  Kubuntu 的 `20-kubuntu.conf` 里本来就有同样的默认值，所以不影响原有行为

Hyprland 那边的快捷键和 `hypr-session-switch` 由 `hyprland/install.sh` 负责。

卸载：`./install.sh --uninstall`

## 注意

- 自动登录不输密码，KWallet 不会在登录时自动解锁，进 KDE 后第一次用到钱包时会要密码。
- 没装好时按快捷键只会弹一个通知，不会注销；Steam 的「切换到桌面」退回老办法，回到登录界面。
