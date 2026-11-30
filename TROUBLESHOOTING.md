# Troubleshooting

这份笔记记录的是 Ubuntu 26.10 工作站（Hyprland + KDE Plasma，Wayland）上遇到过的问题和修复方法。
文中的路径是在 2026-11-05 对照本机核实过的。

## 输入法与桌面

### Hyprland 会话坏掉：鼠标巨卡、输入法起不来（2026-11-20）

- **现象**：光标拖着走、点击延迟，键盘快捷键正常；换一只鼠标、关掉窗口、换工作区都还卡。随后 fcitx5 挂掉，重启也起不来。登出后连 SDDM 登录界面都卡，只能重启机器。
- **当时的现场**（Hyprland 0.56.2，内核 7.3，Mesa 26.2.4，AMD 显卡）：
  - Hyprland 主线程空闲时也占 50% CPU，常驻内存 3.1GB。
  - 日志里先出现鼠标 `SYN_DROPPED`、`event processing lagging behind by NNms`，后来出现上百条 `eglDupNativeFenceFDANDROID ... EGL_BAD_PARAMETER`。
  - 没有 Xwayland 进程，但 `/tmp/.X11-unix/X0` 还被 Hyprland 占着。任何 X11 客户端（`xdpyinfo`、启动时要连 X11 的 fcitx5）连上去都会一直挂着。不让 fcitx5 连 X11，它的 Wayland 连接又会被断开。
  - 内核日志里没有 amdgpu ring timeout 之类的报错。
- **不是原因的**：鼠标回报率（MCHOSE 开着 8K 会放大丢事件，但降到 1000Hz、换鼠标后照样卡）、Claude 桌面版窗口（它显示时 Hyprland CPU 更高，但关掉后照样卡）。
- **处理**：重启机器才恢复。网上有人在 AMD + Hyprland 上报过同样的 EGL 报错（aquamarine #272、Arch 论坛），目前没有确定的修复。
- **注意**：Hyprland 的日志在 `$XDG_RUNTIME_DIR/hypr/` 下，那是内存盘，重启就没了。现在由看门狗 `hypr-watchdog` 盯着：卡死自动重启，其余情况弹通知问，重启前都会把日志存到 `~/.local/state/hypr-watchdog/`（见 `hyprland/README.md`）。
- 顺带：迈从鼠标的回报率已降到 1000Hz。`/etc/udev/rules.d/70-mchose.rules` 改成按厂商 ID `3837` 放行全部 hidraw（之前只放行产品 ID 1018，插线模式下是 4031，网页驱动会连不上）。网页驱动在 https://www.mchose.com.cn ，要用 Chrome 打开。

### 当前输入法组合：英文 / 微信输入法 / 雾凇拼音 / Mozc 日语（2026-11-20 起）

- `./install-user.sh` 默认生成的输入法组依次是 `keyboard-us`、`wetypex`（微信输入法，默认）、`rime`（雾凇拼音，断网或未拉取微信输入法运行时时的离线保底）、`mozc`（日语）。Ctrl+Space 按顺序循环切换。
- 如果在某台机器上嫌切换多按一档，可在 fcitx5 配置工具里把「Rime」从组里移出（`fcitx5-rime` 和 `~/.local/share/fcitx5/rime/` 仍保留在系统中）。
- Mozc 设置在 `~/.config/fcitx5/conf/mozc.conf`：默认平假名、竖排候选。词典和按键风格用 `/usr/lib/mozc/mozc_tool --mode=config_dialog` 调整。
- **注意**：fcitx5 运行时直接改 `profile` 不会生效（`fcitx5-remote -r` 不会重读输入法组），退出时还会被内存里的旧组覆盖。应当用配置工具，或者用 DBus 的 `SetInputMethodGroupInfo` 修改，再调用 `Save`。

### 想用雾凇拼音（rime-ice），但系统默认装的是朙月拼音

- **原因**：fcitx5-rime 默认的方案是朙月拼音（luna_pinyin）。
- **处理**：从备份恢复了雾凇配置，并更新到最新版。
  - 配置目录：`~/.local/share/fcitx5/rime/`
  - 启用的方案：`default.custom.yaml` 里写的是 `schema_list: [rime_ice]`
  - 词频记录（用户词库）：`rime_ice.userdb/`
  - 万象语言模型：`wanxiang-lts-zh-hans.gram`
- **验证**：修改配置后在 fcitx5 托盘里点「重新部署」，然后切换方案，应该能看到「雾凇拼音」。
- **备份**：`backup.sh` 会把这个目录备份到 `snapshot/rime/`，其中词频的文本导出在 `sync/*/rime_ice.userdb.txt`。
  - 不备份的内容：`build/`（重新部署时会自动生成）、`.git`（上游 rime-ice 的仓库），以及 386MB 的 `.gram` 语言模型（超过 GitHub 的单文件上限）。
  - 恢复：把 `snapshot/rime/` 复制回 `~/.local/share/fcitx5/rime/`，重新下载万象 `.gram` 模型（版本见 `snapshot/rime/BACKUP-NOTE.txt`），然后在 fcitx5 里「重新部署」，再执行一次「同步」以合并词频。

### KDE 下 fcitx5 功能不完整

- **现象**：在部分程序（尤其是走 XWayland 的程序）里打不出字，或者候选框不出现。
- **原因**：KWin 没有把 fcitx5 设为 Wayland 输入法，而且 XWayland 程序缺少 `XMODIFIERS` 环境变量。
- **处理**：
  - `~/.config/kwinrc`：
    ```ini
    [Wayland]
    InputMethod=/usr/share/applications/org.fcitx.Fcitx5.desktop
    ```
    也可以在 系统设置 → 键盘 → 虚拟键盘 里选择 Fcitx 5。
  - 新建 `~/.config/environment.d/90-fcitx5.conf`：
    ```
    XMODIFIERS=@im=fcitx
    ```
- **生效**：注销后重新登录。

### ChatGPT 桌面版无法复制

- **原因**：它在 Wayland 原生模式（Ozone Wayland）下，剪贴板和文字选择都不正常。
- **处理**：改为走 XWayland（X11 模式），即启动时加上 `--ozone-platform=x11` 参数。

### ChatGPT 无法输入中文

- **原因**：X11 模式下的 Chromium/Electron 需要通过 GTK 输入法模块接入输入法，只设置 `XMODIFIERS` 不够。
- **处理**：只给 ChatGPT 单独加上 `GTK_IM_MODULE=fcitx`，不做全局设置，以免影响其他 Wayland 原生程序。
- 最终的启动项在 `~/.local/share/applications/chatgpt.desktop`，它会覆盖系统自带的 `/usr/share/applications/chatgpt.desktop`：
  ```
  Exec=env GTK_IM_MODULE=fcitx XMODIFIERS=@im=fcitx chatgpt --ozone-platform=x11 %U
  ```

### ChatGPT 的候选框位置偏移

- **原因**：强制 2 倍缩放（`--force-device-scale-factor=2`）之后，程序报给输入法的光标坐标只有实际坐标的一半，所以候选框会偏向左上方。
- **处理**：去掉强制缩放参数，改为在 ChatGPT 里按需调整页面缩放（Ctrl + `+` / Ctrl + `0`）。
- **注意：不同桌面下页面缩放不一样**
  - **Hyprland**：系统不替 X11 程序放大，页面缩放要设为 200%。
  - **KDE**：`~/.config/kwinrc` 里 `[Xwayland] Scale=2`，系统已经让 X11 程序放大 2 倍（`Xft.dpi` 为 192）。这时页面缩放要用 100%（Ctrl + `0`），否则会叠成 4 倍，字大得离谱。
  - 在两个桌面之间切换后，记得在 ChatGPT 里重新调一下。

### Hyprland 顶栏（waybar）崩溃

- **原因**：GTK3 在处理 Wayland 事件时出错，通常发生在显示器休眠或输出变化（插拔、唤醒）的时候。
- **处理**：手动重启即可：
  ```bash
  pkill waybar; hyprctl dispatch 'hl.dsp.exec_cmd("waybar")'
  ```
- **现状**：`conf/autostart.lua` 里用 `while [ -S "$sock" ]; do waybar; sleep 1; done` 启动 waybar，崩溃后一秒内自动拉起，注销退出 Hyprland 后循环自动结束。用户级的 `waybar.service` 仍处于 masked（禁用）状态，免得 KDE 会话里也启动它。

### 在 KDE 下 hyprsunset.service 不停弹通知（2026-11-05）

- **原因**：`hyprsunset.service` 挂在 `graphical-session.target` 上，KDE 会话里也会被启动。KDE 不支持 `hyprland-ctm-control-v1`，hyprsunset 一启动就退出，systemd 按 `Restart=on-failure` 反复重启，直到触发 `start-limit-hit`，每次失败都弹通知。
- **现状**：`hyprland/install.sh` 直接执行 `systemctl --user mask hyprsunset.service`（NixOS 下 `desktop.nix` 亦声明了 `ConditionEnvironment = "HYPRLAND_INSTANCE_SIGNATURE"` 兜底），夜间模式改由 `hypr-toggle-nightlight` 按需直接启停进程，两个桌面下都不会再误触发 systemd 服务。

## 显卡驱动与系统崩溃

### 内核 7.3.0-10 下显卡驱动崩溃（2026-11-05）

- **现象**：
  - 桌面突然崩溃，被重新登录；之后微信、QQ 打不开文件选择窗口。
  - 重启时又发生内核崩溃（kernel panic），卡了约 6 分钟才重新开机。
- **原因**：显卡驱动（amdgpu）管理显存的记录被写坏，前后两次读到损坏的地址：
  1. 20:53：KDE 文件窗口后端（`xdg-desktop-portal-kde`）退出、释放显卡资源时出错（`drm_gem_object_release_handle`）。这个进程从此卡死在内核里，强制结束也没用。
  2. 关机时：驱动清理显存时再次出错（`ttm_resource_manager_next`，调用来自 `amdgpu_pci_shutdown`）。出错的是负责关机的头号进程，于是整个内核崩溃。
- **嫌疑**（都还没确认）：
  - **内核自带的新 NTFS 驱动**：20:48 把 NTFS 从 ntfs-3g 换成了内核驱动（见下面"NTFS 硬盘开机挂不上"），5 分钟后就出了第一次崩溃；第二次崩溃也紧跟在卸载 NTFS 分区之后。之前同一个内核配 ntfs-3g 时没出过事。驱动写坏的内存可能落在任何地方，不一定是它自己的。
  - **内核 `7.3.0-10-generic`**：当天 17:35 刚装，两次崩溃都在它上面；之前的 `7.3.0-9` 从没出过这种错，Mesa 也没有变。
  - 第一次崩溃前半分钟刚启动了 Steam，不确定是否有关。
- **处理**：
  - 先换回 ntfs-3g（见下一节），一次只改一个变量。还崩的话，再换旧内核。
  - 换旧内核：开机时在启动菜单选"Ubuntu 的高级选项"，选 `7.3.0-9`。看不到菜单时，开机时按住 Shift 或连按 Esc。
  - 旧内核一直正常，就等 Ubuntu 推送修复后的内核再换回来，或者去 Ubuntu 报告问题。
- **怎么查崩溃记录**：
  - 当次开机的崩溃：`journalctl -k -b | grep -iE 'oops|call trace'`
  - 上一次开机的崩溃：把 `-b` 换成 `-b -1`
  - 关机或死机时的崩溃不会进日志，但会存进主板固件，开机后保存在 `/var/lib/systemd/pstore/`，要用管理员权限读：
    ```bash
    sudo grep -haE 'Oops|RIP|Comm:|Call Trace|\+0x' /var/lib/systemd/pstore/*/00*/dmesg.txt
    ```

### NTFS 硬盘开机挂不上（/data、/win）

- **现象**：开机后 `/data`、`/win` 是空的，`systemctl --failed` 里有 `data.mount`、`win.mount`；内核日志有 `ntfs: Unknown parameter 'prealloc'`。
- **原因**：2026-11-05 20:48 执行过 `sudo dpkg-divert --local --rename --add /usr/sbin/mount.ntfs`，把 ntfs-3g 的挂载程序挪开了，于是 `-t ntfs` 改由内核自带的 NTFS 驱动处理。但 `/etc/fstab` 里还留着 `prealloc`，这是 ntfs-3g 才认的参数，内核驱动不认，挂载直接失败。当时是手动挂载的（没带 `prealloc`），所以那次没发现，重启后才暴露。
- **处理（二选一）**：
  - **换回 ntfs-3g（推荐，先排除它和显卡崩溃的关系）**：
    ```bash
    sudo dpkg-divert --local --rename --remove /usr/sbin/mount.ntfs
    sudo mount -a
    ```
  - **继续用内核驱动**：把 `/etc/fstab` 里两行的 `,prealloc` 删掉，再 `sudo systemctl daemon-reload && sudo mount -a`。同时记得更新 `snapshot/etc/fstab`。
- **检查**：`findmnt /data /win`，`FSTYPE` 一栏是 `fuseblk` 就是 ntfs-3g，是 `ntfs` 就是内核驱动。

### 显卡驱动崩溃后，文件选择窗口失灵

- **现象**：微信、QQ 等程序点"选择文件"没反应。
- **原因**：KDE 文件窗口后端卡死在内核里，却仍占着自己在系统消息总线上的名字。门户主服务（`xdg-desktop-portal`）启动时会等它回应，一直等到超时，于是所有程序都弹不出文件窗口。
- **检查**：
  ```bash
  systemctl --user is-active xdg-desktop-portal
  busctl --user list | grep desktop.kde
  ```
  第一条显示 `activating`（一直停在启动中），并且第二条里对应的进程是僵死状态（`ps -o stat -p <进程号>` 显示 `Z`），就是这种情况。
- **处理**：
  - 最好直接重启电脑，卡死的进程只能靠重启清掉。
  - 暂时不能重启的话，可以新建 `~/.config/xdg-desktop-portal/kde-portals.conf`，把所有门户功能指向 `gtk`（GTK 不支持的功能，如截图、屏幕共享，就设为 `none`），然后执行 `systemctl --user restart xdg-desktop-portal`。注意新版门户会合并系统自带的配置，所以要逐个功能写明，不能只写 `default=gtk`。**重启电脑后要删掉这个文件**，否则会一直用 GTK 的窗口。
- **另一个相关问题**：从 Hyprland 注销后再登录 KDE，门户主服务会沿用 Hyprland 时的环境（`XDG_CURRENT_DESKTOP=Hyprland:KDE`）。在两个桌面之间切换后，执行一次 `systemctl --user restart xdg-desktop-portal`。

### Hyprland 里老是弹"程序崩溃"提醒

- **现象**：在 Hyprland 下时不时弹出崩溃提醒，多数是注销时缩略图进程（`kioworker`）、waybar、hyprpaper 之类的退出崩溃，并无实际影响。
- **原因**：Ubuntu 的 apport 把每次崩溃写进 `/var/crash`；kded6 会在 Hyprland 里被系统消息总线自动拉起，它的 `kded_notificationhelper` 模块盯着这个目录，有文件就弹提醒。旧文件不清理就会反复提醒。
- **处理**：
  - `~/.config/hypr/conf/autostart.lua` 里在登录后卸载这个模块（只影响 Hyprland，Plasma 照常）。
  - 关掉 apport 并清空旧报告（崩溃记录仍可用 `coredumpctl list` 查看）：
    ```bash
    sudo sed -i 's/^enabled=1/enabled=0/' /etc/default/apport
    sudo systemctl disable --now apport-autoreport.path apport-autoreport.timer apport-forward.socket whoopsie.path
    sudo rm -f /var/crash/*
    ```
- **检查**：`qdbus6 org.kde.kded6 /kded org.kde.kded6.loadedModules | grep notificationhelper` 没有输出即已卸载。

### 只用 SSH 登录时，ksecretd 连续崩溃好几次（2026-11-08）

- **现象**：`coredumpctl list` 里同一秒出现 5～6 条 `ksecretd` 的 SIGABRT；之后登录 KDE，会弹出一串崩溃提醒。
- **原因**：`~/.local/share/dbus-1/services/org.freedesktop.secrets.service` 把系统的密码服务交给了 KWallet 的 `ksecretd`。只通过 SSH 登录、还没有图形会话时，有命令行程序要读密码，D-Bus 就会拉起 `ksecretd`。它是 Qt 图形程序，连不上显示器（`qt.qpa.xcb: could not connect to display`）就直接中止，systemd 还会反复重试。
- **处理**：这个服务文件的 `Exec` 改为指向 `~/.local/bin/kwallet-display-fallback`。这个脚本把 `QT_QPA_PLATFORM` 设成 `wayland;xcb;offscreen` 再启动 `ksecretd`，所以连不上显示器时会退到 offscreen，不再中止。代价是 SSH 下钱包仍然锁着，请求密码的程序只会收到一个错误。
  - 这两个文件现在放在 `hyprland/` 模块里（`bin/kwallet-display-fallback` 和 `dbus-1/services/org.freedesktop.secrets.service`），重装后运行 `hyprland/install.sh` 就会装回去。
- **检查**：在没有图形环境的条件下手动跑一次，不应再出现 `已中止（核心已转储）`：
  ```bash
  env -u DISPLAY -u WAYLAND_DISPLAY -u XDG_SESSION_TYPE timeout 4 ~/.local/bin/kwallet-display-fallback; echo $?
  ```
  输出 `124`（运行到超时）说明正常。如果系统里已经有一个 `ksecretd` 在跑，这次会因为服务名被占用而提前退出，也属于正常。

### Slack（snap 版）的显卡进程连续崩溃（2026-11-08）

- **现象**：`coredumpctl list` 里一次出现 3 条 `/snap/slack/.../slack` 的 SIGSEGV，堆栈都在 `libgallium`（Mesa）里。进程参数带 `--type=gpu-process --gpu-recent-crash-count=N`。
- **原因**：snap 版 Slack 用的是 `mesa-2404` snap 里给 Ubuntu 24.04 编译的 Mesa 25.2，而本机是 Ubuntu 26.10 + 内核 7.3，它的显卡驱动在这台机器上不稳定。显卡进程崩溃 3 次后，Chromium 会自动改用软件渲染，所以 Slack 本身还能用，只是每次启动都会先崩几次。
- **处理**：已卸载 snap 版 Slack（`sudo snap remove slack`），改由 Flathub 版 `com.slack.Slack`（或网页版 app.slack.com）替代，不再依赖旧版 `mesa-2404` snap。
  - 如果以后还要装回桌面版，记得关掉硬件加速：在「偏好设置 → 高级 → 停用硬件加速」里关；或者先完全退出 Slack（托盘图标 → 退出），再把 `~/snap/slack/current/.config/Slack/local-settings.json` 里的 `"useHwAcceleration"` 改成 `false`。Slack 运行时改这个文件会被它覆盖。
  - 装回后检查：`pgrep -a slack | grep gpu-recent-crash-count` 不应再出现递增的计数，`coredumpctl list slack` 也不再新增。
