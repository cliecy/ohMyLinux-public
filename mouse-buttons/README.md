# mouse-buttons

推荐用带两个侧键的鼠标。开启后，侧键在 Hyprland、KDE 和游戏模式里都一样生效：

| 侧键 | 按键码 | 映射成 | Hyprland 里 | KDE 里（`kde/install.sh` 配置） |
|---|---|---|---|---|
| 前侧键 | `BTN_EXTRA` | Super+Tab | 切到下一个非空工作区 | 桌面总览（再按一次关掉） |
| 后侧键 | `BTN_SIDE` | 按住就等于按住 Super | 按住 + 左键拖动窗口，或配合其他键用快捷键 | 按住 + 左键拖动 = 移动窗口，按住 + 右键拖动 = 调整大小，单按 = 应用启动器 |

不限鼠标型号：`install.sh` 会从 `/proc/bus/input/devices` 里找出当前接着的、同时有这两个侧键的鼠标，把它们的 ID 写进 `/etc/keyd/ohmylinux-side-buttons.conf`，再交给 [keyd](https://github.com/rvaiya/keyd) 在系统层面改键。

在 `ohmylinux.toml` 里设 `features.mouse_buttons = true`，再运行 `./bootstrap.sh` 即可启用。**换了鼠标要重跑一次**：

```bash
./install.sh --list       # 只看识别到了哪些鼠标，不改系统
./install.sh              # 识别并写入映射（需要 sudo；keyd 由 `./bootstrap.sh` 按发行版装好）
./install.sh --uninstall  # 删掉映射（keyd 保留）
```

- 侧键已经被鼠标自带驱动改成别的按键的（比如用厂商软件写过板载宏），keyd 就收不到 `BTN_SIDE` / `BTN_EXTRA`。先在厂商软件或 [Piper](https://github.com/libratbag/piper) 里把侧键恢复成默认。
- keyd 里 `mouse1` 是后侧键，`mouse2` 是前侧键。想换映射就改 `install.sh` 末尾生成配置的那几行。
- keyd 的鼠标支持官方标注为实验性质。装完如果光标异常，先运行 `./install.sh --uninstall`。
- 排查：`sudo journalctl -eu keyd`；Ubuntu 包里的命令叫 `keyd.rvaiya`，服务名还是 `keyd`。
