# Steam Gaming Mode 登录会话

在 SDDM 登录界面多一个 **Steam Gaming Mode**：gamescope 直接接管显示器，里面只跑 Steam 手柄界面，
和 Hyprland / KDE 平行、互不影响。

基于 ChimeraOS 的两个项目（MIT 许可证，见 `licenses/`）：

| 来源 | 版本 | 取用的文件 |
|---|---|---|
| [gamescope-session](https://github.com/ChimeraOS/gamescope-session) | `73d2da8`（2026-01-06） | 启动脚本、systemd 用户服务 |
| [gamescope-session-steam](https://github.com/ChimeraOS/gamescope-session-steam) | `1a3fdb7`（2024-12-05） | Steam 会话配置、`steamos-session-select`、`steamos-update` |

## 为什么不直接照网上的教程装

常见教程是「`cp -r usr/* /usr/`，再写一行 `CLIENTCMD=...`」，在 Ubuntu 26.10 上会失败：

1. **`/usr/bin/gamescope-session-plus` 开头是 `#!/bin/sh`，但里面用了 `declare`。** Ubuntu 的
   `/bin/sh` 是 dash，不认识 `declare`，会话名变量变成空的，一登录就退回 SDDM。
   这里已改成 `#!/bin/bash`。
2. **找不到 gamescope。** 上游默认找 `/usr/bin/gamescope`，Ubuntu 装在 `/usr/games/gamescope`。
   由 `/etc/gamescope-session-plus/sessions.d/steam` 设置 `GAMESCOPE_BIN` 解决。
3. **只写一行 `CLIENTCMD` 不够。** 上游的 Steam 配置还会打开 VRR、HDR、帧率限制、缩放等 Steam 菜单项。
   这里直接用 gamescope-session-steam 的完整配置。
4. **没有「切换到桌面」。** Steam 里的「切换到桌面」会调用 `steamos-session-select`，没有它按了没反应。
   这里装的版本会让 Steam 退出，回到 SDDM，再选 Hyprland / KDE 即可。
   装了 `session-switch/` 之后改为直接回到 Hyprland。
5. **从 Hyprland 注销后再进 Gaming Mode 会失败。** systemd 用户管理器不随桌面会话退出，Hyprland 导入的
   `WAYLAND_DISPLAY` 一直留在里面，gamescope 读到后会去连一个已经不存在的合成器
   （日志里是 `Failed to connect to wayland socket`），20 秒后判定启动失败。
   `/usr/bin/gamescope-session-plus` 现在启动前会清掉 `WAYLAND_DISPLAY` 等变量。
6. 等 gamescope 就绪的时间从 5 秒放宽到 20 秒。冷启动可能超过 10 秒，5 秒会被当成启动失败。

另外不建议把分辨率写进 `~/.config/environment.d/`：那个目录在**所有**会话里都会生效（包括 Hyprland）。
本机设置放在 `~/.config/gamescope-session-plus/sessions.d/steam`，只有 Gaming Mode 会读取。

## 安装

推荐在 `ohmylinux.toml` 里设 `features.gaming = true` 后重跑 `./bootstrap.sh`，Steam 和会话会一起装好。以下是 Kubuntu 上的手动步骤。

1. 确认 Steam 已在桌面里登录过。Ubuntu 的 Steam 数据在 `~/.steam/debian-installation`
   （不是 `~/.local/share/Steam`）。
2. 可选，先在桌面里试一下窗口版：

   ```bash
   gamescope -W 3840 -H 2160 -- steam -gamepadui
   ```

3. 安装：

   ```bash
   <仓库路径>/gaming-mode/install.sh
   ```

4. 注销，在 SDDM 左下角的会话列表里选 **Steam Gaming Mode**。

## 本机设置

`user/gamescope-session-plus/sessions.d/steam`（装好后在 `~/.config/gamescope-session-plus/sessions.d/steam`）：

- 自动选择已连接且未被单屏模式软关闭的输出接口（双显卡机器优先选 AMD/Intel 核显接口），分辨率用该接口的首选模式；想固定接口或分辨率，直接在文件里写死 `OUTPUT_CONNECTOR` / `SCREEN_WIDTH` / `SCREEN_HEIGHT`
- 打开 VRR（显示器不支持也不报错）
- 不设内部渲染分辨率，交给 Steam 按游戏调
- HDR 先关着，确认画面、手柄、声音、游戏都正常后再取消注释那两行

- 每次进 Gaming Mode 都会留一个标记文件 `~/.local/state/hypr/reset-hdr`：gamescope 退出后显示器可能停在 HDR，
  下次登录 Hyprland 时 `hypr-reset-hdr` 看到标记，会把亮着的屏临时切到 HDR 再切回 sRGB，强制清掉残留信号（屏幕会闪一下）

改完这个文件不用重装，下次进 Gaming Mode 就生效。

## 出问题时

- 进去后黑屏或马上退回登录界面：从 Hyprland/KDE 看日志

  ```bash
  journalctl --user -b -u gamescope-session-plus@steam.service --no-pager | tail -80
  ```

- 启动器 `/usr/bin/gamescope-session-plus` 自带兜底（日志标签 `ohmylinux-gaming`）：
  1. 启动前等显示器（最多 30 秒）。开机太快时显示器还没唤醒，所有接口都是未连接，
     gamescope 会报 `cannot find any connected connector` 后段错误崩溃；
  2. gamescope / Steam 异常退出就重试；
  3. 连续 2 次在 60 秒内失败，就在同一个会话里直接换成 Hyprland（不经过登录界面，不用密码）。
     Hyprland 没有显示器也能启动，接上后自动点亮。

  ```bash
  journalctl -b -t ohmylinux-gaming --no-pager
  ```

  可用环境变量调整：`OHMYLINUX_GAMING_DISPLAY_TIMEOUT`、`OHMYLINUX_GAMING_SHORT_SESSION`、
  `OHMYLINUX_GAMING_MAX_FAILURES`。正常退出和「切换到桌面」不会触发重试。
- 卸载：

  ```bash
  <仓库路径>/gaming-mode/install.sh --uninstall
  ```

## 开机直接进 Gaming Mode

```bash
<仓库路径>/gaming-mode/boot-default.sh gaming    # 开机自动登录 Gaming Mode
<仓库路径>/gaming-mode/boot-default.sh desktop   # 恢复开机停在登录界面
<仓库路径>/gaming-mode/boot-default.sh status
```

- 开机不经过登录界面，直接进 Steam 手柄界面（不输密码，KWallet 不会自动解锁）
- 想用桌面：Steam 菜单 →「切换到桌面」直接进 Hyprland（需要装 `session-switch/`）；下次开机又回到 Gaming Mode
- 画面卡住、手柄没反应时，可以从别的电脑 SSH 登录后切走（需开启 `features.ssh_server`；同一用户，不用 sudo 密码）：

  ```bash
  ohmylinux-session-switch hyprland   # 或 kde
  ```

- 在 Hyprland 里按 `Super+Ctrl+Alt+Shift+G` 随时回 Gaming Mode
- 开机时显示器没就绪会等它；Gaming Mode 反复起不来会自动进 Hyprland（见上面「出问题时」）
- 从桌面注销、或在 Steam 里正常退出时回到登录界面，不会被反复拉回 Gaming Mode
- 配置写在 `/etc/sddm.conf.d/zz-ohmylinux-autologin.conf`，Kubuntu 和 NixOS 一样。
  NixOS 上不要改用 `services.displayManager.autoLogin`：它写进 `/etc/sddm.conf`，会盖掉
  session-switch 的一次性配置，「切换到桌面」就回不去了
