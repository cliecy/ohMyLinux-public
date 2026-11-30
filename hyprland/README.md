# Hyprland（与 KDE Plasma 共存）

登录界面可以选 Hyprland 或 Plasma，两边互不干扰。这里是 Hyprland 那一侧的全部用户级配置。

```bash
./install.sh     # 不需要 sudo，可重复运行
```

安装脚本把配置**软链接**回这个仓库，所以平时直接改 `~/.config/hypr` 等处就行，改完在仓库里提交。
被替换掉的原有文件会挪到 `~/.local/state/ohMyLinux/backup-<时间>/`。Kubuntu 下缺包会列出 `apt install` 命令；NixOS 下系统依赖与面板 Python 环境由 `nixos/modules/desktop.nix` 提供。

## Lua 配置

Hyprland 配置是 Lua 写的（Hyprland 0.56 起有 `hyprland.lua` 就优先读它，0.57 起只认 Lua），需要 Ubuntu 26.10 / NixOS 26.11 及以后。
`hyprland.lua` 依次 `require` 了 `conf/` 下的各个模块，改哪个文件 Hyprland 都会自动重载。`hypridle.conf`、`hyprlock.conf` 是那两个程序自己的配置，仍是原来的写法。

- 检查语法和选项：`Hyprland --verify-config -c ~/.config/hypr/hyprland.lua`
- `exec-once` 换成了 `conf/autostart.lua` 里的 `hl.on("hyprland.start", ...)`，重载配置不会重复启动。
- 脚本里调 Hyprland：`hyprctl dispatch` 后面要写 Lua 表达式，比如 `hyprctl dispatch 'hl.dsp.focus({ workspace = 3 })'`；`hyprctl keyword` 没有了，改用 `hyprctl eval '<Lua 代码>'`。
- `~/.local/state/hypr/` 下的本机状态：`gpu.lua`（显卡环境变量，NixOS 上链到 `/etc/ohmylinux/hypr-gpu.lua`）、`host-monitors.lua`（本机光标设置）由 `install.sh` / `gpu.nix` 生成；`monitor-layout.conf`（nwg-displays 写的）和 `monitor-solo.conf`（单屏模式）仍是 `monitor = ...` 行，由 `conf/lib.lua` 解析。都可以没有；内容有错时跳过出错的那部分（`monitor =` 行按行跳过），启动或重载后弹通知说明是哪个文件出错。

## 内容

| 仓库里 | 装到 | 用途 |
|---|---|---|
| `config/hypr` | `~/.config/hypr` | 主配置（Lua：`hyprland.lua`），按功能拆在 `conf/*.lua` 下；显示器默认自动排布，想固定就在 `conf/monitors.lua` 里按示例写，图形化调整存在 `~/.local/state/hypr/monitor-layout.conf` |
| `config/waybar` `swaync` `fuzzel` `wofi` | `~/.config/…` | 状态栏、通知中心、启动器 |
| `bin/hypr-*-panel` + `lib/hyprpanel.py` | `~/.local/bin`（lib 留在仓库里，按软链接找到） | 弹出面板：控制中心、显示器、电源、日历（GTK3 + layer-shell，共用配色和开关逻辑） |
| `bin/hypr-*` | `~/.local/bin` | 快捷键调用的脚本：启动器、截图、快捷键速查、保持唤醒和夜间模式开关、工作区切换（`hypr-workspace-go`、`hypr-workspace-cycle`）、顶栏「另一块屏上的工作区」（`hypr-waybar-other-ws`）、单屏模式（`hypr-monitor-solo`）、显示器 DDC 控制（`hypr-ddc`）、跨显卡补救（`hypr-mgpu-kick`）、显示器排布（`hypr-display-layout`，包装 nwg-displays）、直接切到 KDE / Gaming Mode（`hypr-session-switch`，见 `session-switch/`）、从 Gaming Mode 回来后清掉残留的 HDR 信号（`hypr-reset-hdr`）、把掉到屏幕外的浮动窗口拉回来、开机自启动设置（`hypr-autostart`）、看门狗（`hypr-watchdog`） |
| `bin/notify-dispatch` + `dbus-1/services/org.freedesktop.Notifications.service` | `~/.local/bin`、`~/.local/share/dbus-1/services` | 通知服务按会话分流：Hyprland 用 swaync，Plasma 用自带的 |
| `bin/kwallet-display-fallback` + `dbus-1/services/org.freedesktop.secrets.service` | 同上 | 密码服务交给 KWallet，并修复只用 SSH 登录时 ksecretd 崩溃（见 TROUBLESHOOTING.md） |
| `dconf/hyprland.profile` + `hyprland.ini` | `~/.config/dconf` | Hyprland 专用的 GTK 设置层（深色主题等），没设的项再读 KDE 共用的那份 |

安装脚本还会屏蔽 waybar、swaync、hypridle 等自带的 systemd 用户服务：它们都由 `conf/autostart.lua` 启动、随 Hyprland 退出，
不屏蔽的话在 KDE 会话里也会被拉起来。gnome-keyring 也屏蔽了，两个桌面统一用 KWallet。

## 日常用法

Super+K 列出全部快捷键。下面是自己写的、和常见配置不一样的部分。

### 工作区（两块屏通用一套 1–10）

工作区不固定属于哪块屏，Super+数字永远在焦点所在的屏上打开：

| 按键 | 作用 |
|---|---|
| Super+数字 | 在焦点所在的屏上显示这个工作区：藏在另一块屏后面就连同窗口搬过来；正显示在另一块屏上就两屏对调；焦点不离开当前屏 |
| Super+Ctrl+数字 | 不搬工作区，焦点和鼠标跳到它所在的屏 |
| Super+Shift+数字 | 把当前窗口送到这个工作区 |
| Super+Tab / Super+Shift+Tab / Super+滚轮 | 只在当前屏有窗口的工作区之间轮流切，跳过空的 |
| Super+O | 两块屏当前显示的工作区对调 |
| Super+S / Super+Alt+S | 弹出或收起暂存区 / 把当前窗口收进暂存区 |

- 顶栏左边按屏分组：先列**本屏**上有的工作区（实心蓝底是焦点所在的，淡蓝底是这块屏正在显示的），竖线后面是**另一块屏**上的，箭头指向那块屏在左边还是右边，它正显示的那个带下划线。每个编号后面跟着里面窗口的图标；哪边都没出现的编号就是空的。鼠标停在另一块屏那组上能看到每个工作区里的窗口标题，点一下焦点移过去。窗口图标规则在 `config/waybar/ws-icons.json`（自带模块和 `hypr-waybar-other-ws` 共用），新程序显示成默认的窗口图标，往里加一行 `class<(类名)>` 就行，类名用 `hyprctl clients` 查。
- 两块屏都是横屏，都用默认的螺旋切分布局。以后把某块屏竖过来，`conf/monitors.lua` 里有按屏幕设置主从布局的现成规则，取消注释即可。
- Hyprland 里**不要**给工作区加 `persistent:true`：没绑显示器的常驻工作区每次 `hyprctl reload` 都会被挪回同一块屏。

### 面板

都是弹出式：再按一次同一个快捷键、Esc 或点面板外面就关。配色和顶栏一致（Tokyo Night）。

| 面板 | 打开方式 | 内容 |
|---|---|---|
| 控制中心 `hypr-quick-panel` | Super+A，点顶栏的网络 / 蓝牙 / 音量图标 | Wi-Fi、蓝牙、勿扰、夜间模式、保持唤醒、麦克风六个开关；音量、麦克风、声音输出设备（含显卡 HDMI/DP 几路）；Wi-Fi 列表（已保存的点一下就连，新网络转到 KDE 网络设置输密码）；已配对蓝牙设备点一下连接 / 断开；右上角 KDE 系统设置和电源 |
| 通知中心 swaync | Super+N，点顶栏铃铛 | 历史通知、勿扰开关、正在播放的媒体。右键铃铛切勿扰，Super+, 关最新一条，Super+Shift+, 全关 |
| 显示器 `hypr-ddc-panel` | Super+Alt+D，点顶栏显示器图标 | 见下面「显示器硬件控制」 |
| 电源 `hypr-power-panel` | Super+Esc，点顶栏电源图标 | 全屏变暗、一排大按钮：锁屏 L、睡眠 S、注销 E、重启 R、关机 P，切到 KDE K、Gaming Mode G、重启 Hyprland H。注销、重启、关机、切会话要按两次 |
| 日历 `hypr-calendar-panel` | 点顶栏时钟 | 月历（中文、周一开头、带周数），PgUp/PgDn 翻月，Home 回今天 |
| 显示器排布 `hypr-display-layout` | 控制中心 / 显示器面板里的「排布」 | nwg-displays，拖动摆位置、改分辨率 / 缩放 / 旋转。按显示器型号（`desc:`）保存到单独文件，不改手写的 `conf/monitors.lua`；`hypr-display-layout --reset` 回到手写的排布 |

设置类的细活交给 KDE 的设置模块（`kcmshell6 kcm_networkmanagement`、`kcm_bluetooth`、`kcm_pulseaudio`），面板里只放常用的。
勿扰模式下，看门狗的通知照样会弹出（带 `SWAYNC_BYPASS_DND`）；其他脚本的提示只进通知中心。

### 单屏模式

显示器切到别的输入源（另一台电脑）时用。Super+Alt+← 只留左屏，Super+Alt+→ 只留右屏，再按一次恢复两块。
关掉哪块写在 `~/.local/state/hypr/monitor-solo.conf`，`conf/monitors.lua` 会读它，所以重新加载配置也不会把关掉的屏打开。

### 显示器硬件控制（DDC/CI）

`hypr-ddc` 通过 DDC/CI 直接给显示器发指令（思路来自 monitor_block），不用按屏幕背后的按键。

- Super+Alt+D 或点顶栏的显示器图标打开面板（`hypr-ddc-panel`）：每台屏的输入源、亮度、音量、静音、在本机关闭，还能两台亮度联动。再按一次、Esc 或点面板外面关闭。顶栏图标上滚轮调两台亮度。
- `hypr-ddc` 不带参数是 fuzzel 版的简易菜单。
- Super+Alt+↑ / ↓：两台一起调亮度 ±10，可以按住连调。
- 切给别的电脑时会顺手调用单屏模式，把那台在 Hyprland 里软关闭；切回本机时恢复。
- 命令行：`hypr-ddc input left usbc`、`hypr-ddc bright right 60`、`hypr-ddc volume both -5`、`hypr-ddc mute left`。
- 每台屏都自动探测（当前输入源当作「本机口」、能力串里有哪些输入口），结果记在 `~/.local/state/hypr/ddc-caps`，面板只显示这台屏真有的口。换了线或接口后跑一次 `hypr-ddc probe`。
- 厂商专有输入码：个别厂商的屏（如部分 LG 机型）读不回当前输入源、只认专有码（I2C 地址 0x50、VCP 0xF4）再补标准 MCCS 0x60。脚本默认只发标准 MCCS 0x60，如果你的屏需要专有码，在 `hypr-ddc` 的 `send_input` 里给自己的显示器补上那段序列即可。
- 不回应 DDC/CI 的屏会被标成不可控：亮度 / 音量 / 输入源跳过它，面板里只留「在本机关闭」。实测过的例子：一台 EIZO EV3895 走 HDMI 时 DDC 地址只回全零，换 DP 也一样；Dell U2718Q 则正常（HDMI 1 / DP / DP 2，没有喇叭，音量滑块无效）。
- 显示器自身设置的原则：**亮度能拉满就拉满，其他全用出厂默认**（对比度、色彩模式、色温都不动）。对比度拉到 100 亮部会发白丢细节。这些设置按输入口分开记，换了接口后画面发暗或发白，先去 OSD 把新口的模式恢复默认。
- 「切回本机」不管 DDC 成不成功都会把屏在 Hyprland 里重新打开，不会出现关掉后再也打不开的情况。
- 需要 `ddcutil`，而且当前用户要能读写 `/dev/i2c-*`（这台机器已经可以）。NVIDIA 的接口在 sysfs 里查不到 I2C 总线，脚本会用 `ddcutil detect` 对一次。

### 跨显卡（显示器分接在两张显卡上）

显示器分接在两张显卡上（如一台接独显、一台接核显）的机器，Hyprland 0.55.4 在这种接法下有个问题：副显卡（不是 Hyprland 主渲染的那张）上唯一的屏被关掉再打开后不再出帧，画面定格，Hyprland 主线程 100% CPU，但 `hyprctl` 还能用。单屏模式恢复、DDC 切回本机都会碰到；熄屏唤醒不会。
`hypr-mgpu-kick --watch`（`conf/autostart.lua` 启动，单显卡机器立即退出）在这种屏重新出现时自动把分辨率换一下再换回来，屏幕会多闪一次。手动补救：`hypr-mgpu-kick`；查看哪张是主显卡：`hypr-mgpu-kick --status`。

### 锁屏、熄屏和睡眠

`hypridle.conf`：10 分钟锁屏，11 分钟关显示器，2 小时睡眠。
Super+Ctrl+I 或点顶栏的咖啡杯切换「保持唤醒」：用 `systemd-inhibit --what=idle` 挡住这三条，杯子变蓝；重新登录后恢复正常。
hypridle 一直运行，所以保持唤醒时手动睡眠（电源面板）前照样锁屏。`systemd-inhibit --list` 能看到这个锁。

### 开机自启动程序

Super+Ctrl+A 打开菜单：● 是开、○ 是关，回车切换；也可以从已安装的程序里添加，或者移除。
用的是 `~/.config/autostart/*.desktop`，和 KDE「系统设置 → 自动启动」是同一套文件，两边改的互通。
Hyprland 本身不读这个目录，所以登录时由 `hypr-autostart run` 启动已开启的项（会按 `OnlyShowIn`/`NotShowIn` 过滤）。`hypr-autostart list` 在终端里列出全部。
改了下次登录生效。

### 看门狗和重启 Hyprland

`hypr-watchdog` 登录 1 分钟后开始每 10 秒检查一次，分级处理：

| 情况 | 处理 |
|---|---|
| hyprctl 连续约 40 秒没响应（Hyprland 卡死） | 保存日志，自动重启 Hyprland（锁屏中或 10 分钟内已自动重启 2 次时退回 SDDM 登录界面，避免绕过锁屏或死循环） |
| X11 连接卡住（XWayland 没了但 socket 还在） | 弹通知问 |
| 常驻内存超过 1.5GB、显卡同步报错 5 分钟内新增 20 条、主线程连续 5 分钟 CPU 超过 40% | 弹通知问 |
| fcitx5 没了或不响应（X11 正常时） | 自动重启 fcitx5 |

- 弹出的通知：点通知正文会再弹一个确认菜单，确认后才重启；点 × 是关掉，30 分钟内不再问。勿扰模式下也会显示。
- 「重启」前会先给程序 10 秒自己收尾（`GRACE`）：
  - 第 0 秒：弹倒计时通知，像点关闭按钮一样请每个窗口关闭，程序可以自己保存或弹「是否保存」。
  - 第 6 秒：还没退的（比如关窗口只是缩到托盘的微信、QQ）发 SIGTERM，大多数程序会正常保存后退出。
  - 第 10 秒：不再等，用 `session-switch` 结束整个用户会话再自动登录回 Hyprland，还没退的最后被强制结束。今天这种登出时卡住的情况它也能处理。没装 `session-switch` 时退回 `hyprctl dispatch exit`。
  - Hyprland 已经卡死时发不了关窗口请求，就对上一轮记下的窗口进程直接发 SIGTERM，同样等 10 秒。
- 不会用 `hyprctl reload`：它修不了这类问题，还会冲掉单屏模式之类的临时状态。
- 手动重启：Super+Ctrl+Alt+Shift+H，或在终端运行 `hypr-watchdog restart`。`hypr-watchdog status` 打印当前各项指标。
- 每次重启或询问前，都会把 Hyprland 日志复制到 `~/.local/state/hypr-watchdog/`（只留最近 10 份）。原日志在内存盘里，重启就没了。看门狗自己的记录在同目录的 `watchdog.log`。

## 备注

- `dconf/hyprland.ini` 是那个二进制数据库导出的文本。`backup.sh` 每次运行都会重新导出；安装时只有本机还没有这个数据库才会导入，不会覆盖本机的改动。
- D-Bus 服务文件需要写绝对路径，所以仓库里用 `@BIN@` 占位，安装时替换成 `~/.local/bin`，是复制过去的，不是链接。
