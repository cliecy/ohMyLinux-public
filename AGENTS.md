# AGENTS.md — 给 AI 助手的安装与维护指南

ohMyLinux 是一套 Hyprland + KDE Plasma 6 双桌面共存的配置，采用**三层解耦架构**：以 **NixOS** 为第一公民标杆，所有用户层配置与通用系统规则发行版无关，主流 FHS 发行版通过 `distros/<id>/` 适配层对齐（内置平级的 `ubuntu/`、`arch/`、`fedora/`），脚本运行时自动识别系统。**NixOS 以外的三个适配没有完整测试，仅作示范**：在这些系统上安装前要先告诉用户这一点，并先跑 `./bootstrap.sh --dry-run`。用户通常只有一台电脑，也可能是第一次装 Linux。

**把本仓库当参考实现，而不是必须照搬的流程。** 脚本覆盖常见情况；遇到脚本没考虑到的硬件或需求，按用户的实际情况调整，并把做过的事记进本机笔记（见下文）。

装什么由仓库根目录的 **`ohmylinux.toml`** 决定（模板和每一项的说明见 `ohmylinux.example.toml`）。仓库本身只带桌面、终端、字体和中文输入法，不预装任何第三方应用。

## 本机笔记 `ohmylinux.notes.md`

仓库根目录的 `ohmylinux.notes.md` 是这台机器的笔记，不进 Git，模板见 `ohmylinux.notes.example.md`。

- **每次开始工作前先读它**（不存在就从模板复制一份）。
- 记下脚本以外的东西：硬件特殊情况（网卡要装的驱动、显示器怎么排、哪个功能在这台机器上不好用）、用户的偏好、手动做过的修改和原因、遇到的问题和解决办法。
- 记的是「为什么」和「怎么复现」，让以后重装或换一个 Agent 时能照着恢复。不要记密码、Token 等机密。
- `extras/pack-usb.sh` 和 `extras/backup.sh` 都会把它带上。

## 用户要装 Linux / 用这个仓库配电脑时

先判断处在哪个阶段：**目标电脑上已经有 NixOS（或 Ubuntu / Kubuntu、Arch、Fedora）并能打开终端**，就直接从「阶段 1」开始；否则从「阶段 0」开始。

### 阶段 0：从裸机开始（在用户现在用的电脑上指导）

这时目标电脑上还跑不了你，你运行在用户现有的电脑上（Windows / macOS / 其他 Linux），一步步指导用户操作。每一步都等用户反馈结果再继续。

1. **选系统**：推荐 **NixOS 26.11 或更新的版本**（本仓库主要支持的系统，整套可声明、可回滚，有图形安装器）。用户想用别的发行版时，可以选 **Kubuntu / Ubuntu 26.10+**、**Arch** 或 **Fedora**，但要说明这三个适配没有完整测试、仅作示范。**不能用 Ubuntu 26.04 LTS 或更老的版本**：里面的 Hyprland 低于 0.56，本仓库的 Lua 配置用不了；Fedora 官方源没有 Hyprland，要用 `sdegler/hyprland` COPR（`bootstrap.sh` 会启用）。
2. **确认目标电脑**：型号、是否要保留 Windows（双系统）、硬盘上有没有要备份的数据、显卡是不是 NVIDIA。要保留数据的，先让用户备份，再继续。
3. **下载 ISO**：NixOS 从 https://nixos.org/download/ 下载 Graphical ISO；其他发行版从各自官网下载（Kubuntu：https://kubuntu.org/getkubuntu/ ，Arch：https://archlinux.org/download/ ，Fedora：https://fedoraproject.org/ ）。让用户按官网说明核对 SHA256。
4. **做启动 U 盘**（U 盘会被清空）：Windows 用 Rufus 或 Ventoy，macOS 用 balenaEtcher，Linux 用 Ventoy 或 GNOME Disks。用 `dd` 时务必和用户反复核对盘符。
5. **从 U 盘启动**：开机按启动菜单键（常见的有 F12、F11、F8、Esc，各品牌不同，可以按机型帮用户查）。进不去时，到 BIOS 里关闭 Fast Boot；暂时关闭 Secure Boot 能少很多麻烦，尤其是 NVIDIA 显卡。
6. **安装基础系统**：
   - NixOS：用图形安装器装好最小系统，或者在 Live 环境里用 `./bootstrap.sh --install-disk`（见 `nixos/INSTALL.md`，会清空整块盘）。
   - 其他发行版：按各自的安装器装好带 KDE Plasma 的系统（Kubuntu 勾选「安装第三方驱动 / 媒体解码器」；Arch 可用 `archinstall` 选 KDE Plasma；Fedora 用 KDE Plasma 版）。双系统、整盘清除前都先确认用户没有要保留的数据。
7. **首次进系统**：连上网络（Wi-Fi 连不上就记进笔记、按网卡型号排查），然后安装 git 和一个 AI 编程助手（例如 Claude Code 官方安装：`curl -fsSL https://claude.ai/install.sh | bash`）：
   ```bash
   nix-shell -p git                 # NixOS；Ubuntu 用 sudo apt install git curl，Arch 用 sudo pacman -S git，Fedora 用 sudo dnf install git
   git clone https://github.com/cliecy/ohMyLinux-public.git ~/ohMyLinux
   ```
   让用户在新电脑上 `cd ~/ohMyLinux` 后打开 AI 助手，继续阶段 1。用户如果有 `extras/pack-usb.sh` 打的离线包，解压后得到的也是同一个仓库，`ohmylinux.toml` 和笔记会一起带过来。

### 阶段 1：只读探测（不改系统）
- 读 `ohmylinux.notes.md` 和已有的 `ohmylinux.toml`（有的话，询问时只问用户想改哪些）
- 系统：看 `/etc/os-release`，存在 `/etc/NIXOS` 就是 NixOS。Ubuntu 版本低于 26.10 时停下，告诉用户原因（见阶段 0 第 1 步）
- 显卡：`lspci | grep -iE 'VGA|3D|Display'`。NVIDIA 显卡在 Ubuntu 上由 `bootstrap.sh` 自动安装推荐的驱动，其他发行版按 `bootstrap.sh` 的提示处理；游戏模式在纯 NVIDIA 独显直连的机器上会被跳过
- 鼠标：`./mouse-buttons/install.sh --list` 列出接着的带侧键鼠标
- 时区：`timedatectl show -p Timezone --value`，作为建议值

### 阶段 2：分组询问用户
有提问工具（如 AskUserQuestion）就用；没有就在对话里逐组问。每组给出建议默认值，用户说「默认」就用默认。**不要替用户做选择。**

1. **语言与时区**（只对 NixOS 生效）：界面语言（`zh_CN.UTF-8` / `en_US.UTF-8` / ……）、时区（探测值）
2. **输入法**：雾凇拼音 rime-ice（默认开）、微信输入法 WeTypeX（非官方适配，默认关；开启后用户要自己运行 `fcitx5-wetypex-setup --download --accept-upstream-license` 准备原版运行时，再 `./fcitx5/install.sh --refresh-fcitx5`）、日语 Mozc（默认关），以及要不要下载约 386MB 的万象语言模型
3. **默认程序**：终端（alacritty / ghostty / kitty / konsole）、浏览器、文件管理器、编辑器。选了浏览器或编辑器的话，**把对应的软件包也加进第 5 组**（命令名和包名可能不同，比如 Ubuntu 上的 `google-chrome-stable` 需要第三方源，要先告诉用户）
4. **可选功能**（默认全关，逐个说清楚是干什么的）：`gaming` Steam 游戏模式、`mouse_buttons` 鼠标侧键（前侧键 = Super+Tab，后侧键按住 = Super；识别到带侧键的鼠标时推荐开启）、`wake_on_lan`、`ssh_server`、`tailscale`、`zerotier_networks`、`virtualisation`
5. **额外软件**：问用户还想装哪些应用。NixOS 写进 `packages.nix`，名字必须是 nixpkgs 属性名，没把握时到 search.nixos.org 核实；Ubuntu / Arch / Fedora 分别写进 `packages.apt` / `packages.pacman` / `packages.dnf`；Flathub 应用写进 `packages.flatpak`（所有系统都支持）

### 阶段 3：生成配置并确认
- 从 `ohmylinux.example.toml` 复制出 `ohmylinux.toml`，只改用户选过的项
- 把完整的 `ohmylinux.toml` 给用户看，请用户确认
- 运行 `./bootstrap.sh --dry-run`，把计划要执行的步骤摘要给用户

### 阶段 4：执行
- 用户确认后运行 `./bootstrap.sh`。脚本内部会调用 sudo；如果需要用户输入密码，请用户在自己的终端里运行（Claude Code 里可以输入 `! ./bootstrap.sh`）
- 出错时先读输出排查，能在 `ohmylinux.toml`、`/etc/ohmylinux/local.nix` 或本机层面解决的就别改仓库代码；解决后记进笔记
- 装完提示用户注销，在登录界面选 Hyprland 或 Plasma；装了 NVIDIA 驱动的要先重启。Secure Boot 开着时，重启后可能要在蓝色的 MOK 界面里登记密钥

### 之后要改选择
改 `ohmylinux.toml`，然后重跑 `./bootstrap.sh`（幂等）。只改了 `[desktop]` 的话重跑 `./install-user.sh` 就够；改了 `[input]` 要运行 `./install-user.sh --refresh-fcitx5`。

## 维护约定

- 仓库根目录的 `oml` 是各脚本的统一入口（`oml` 看全部命令，`oml help <命令>` 看说明），由 `install-user.sh` 链接到 `~/.local/bin/oml`。**新增入口脚本或给脚本加了新参数时，同步在 `oml` 里加分发和 help**；改成不是人人适用的（和一些机器绑定的）命令时不要进公仓的 `oml`。
- **不要把个人选择写进仓库文件。** 某个用户想要的软件或功能写进 `ohmylinux.toml`。NixOS 上更复杂的定制写进 `/etc/ohmylinux/local.nix`（普通 NixOS 模块，flake 会自动导入），不要改 `nixos/modules/*.nix` 来塞个人软件。
- **新加的可选功能**：在 `ohmylinux.example.toml` 里加一个默认关闭的开关并写好注释，NixOS（`nixos/modules/*.nix`，通过 `settings`）一定要实现；FHS 发行版能共用的写进 `distros/common.sh`，要按包名区分的写进每个 `distros/<id>/bootstrap.sh`（三个发行版一视同仁），再加进阶段 2 的询问清单。
- **硬件强绑定的文件绝不进仓库**：磁盘 UUID、fstab、主机名、显示器排布、具体硬件 ID 等。需要硬件信息的功能在安装时探测（参考 `bootstrap.sh` 的显卡探测、`mouse-buttons/install.sh` 的鼠标识别）。
- `system/` 放硬件无关的通用 `/etc` 规则（供各 FHS 发行版复用），`distros/<id>/` 放对应发行版的装包与专属修补（见 `distros/README.md`）。`extras/` 里是可选脚本（`backup.sh` 备份到仓库外、`pack-usb.sh` 打离线包），安装流程不依赖它们，用户没要求时不要运行。
- **NixOS**：不要让用户手动覆盖 `hardware-configuration.nix`。`bootstrap.sh` 会原位引用 `/etc/nixos/hardware-configuration.nix`，并把探测到的用户名、主机名、CPU、显卡档位（`amd` / `nvidia` / `intel` / `hybrid`）、仓库路径写进 `/etc/ohmylinux/detected.nix`，`host.nix` 保留个人覆盖（不进 Git）。日常重建用 `ohmylinux-rebuild`。新建的 `.nix` 文件要先 `git add`，否则 flake 看不到。
- **Hyprland 配置是 Lua 版**（`hyprland/config/hypr/hyprland.lua` + `conf/*.lua`，需要 Hyprland ≥ 0.56）。不要再写 hyprlang 格式的 Hyprland 配置；脚本里用 `hyprctl dispatch '<Lua 表达式>'` 和 `hyprctl eval '<Lua>'`（`hyprctl keyword` 已不存在）。`hypridle.conf` / `hyprlock.conf` 仍是 hyprlang。改完运行 `Hyprland --verify-config -c ~/.config/hypr/hyprland.lua` 检查。本机状态（显卡变量、显示器、默认程序）放在 `~/.local/state/hypr/`，不进 Git。
- `~/.config/{hypr,waybar,swaync,fuzzel,wofi,alacritty,ghostty}`、`~/.local/bin/hypr-*`、`~/.zshrc`、`~/.p10k.zsh` 都是指向本仓库的软链接，直接编辑仓库里对应的文件即可。
- 自带自动更新的 CLI 和绿色软件不要塞进 nixpkgs 或 apt，用 `portable-install` 装进 `~/.local/opt/`，用 `user-apps-up` 升级（见 `user-apps/README.md`）。
- **KDE 用户层配置统一走 `kde/install.sh`**（输入法、鼠标侧键在 KDE 里的功能、Plasma 启动时清掉 Hyprland 残留的环境变量）：要固定的 KDE 设置用 `kwriteconfig6` / kglobalaccel D-Bus 加到这里，并在 `--check` 里加对应检查；改完运行 `./kde/install.sh --check`。不要整份拷贝 KDE 的 rc 文件。
- **屏幕共享（xdg-desktop-portal / PipeWire）相关的修补统一记在 `screen-share/`**（README 里有各环节和对应文件的对照表）；改了门户配置、PipeWire 或会话切换逻辑后跑 `./screen-share/install.sh --check`。
- `fcitx5` 运行时不要直接改 `~/.config/fcitx5/profile`，它退出时会把旧内容写回去。要改就运行 `./install-user.sh --refresh-fcitx5`。
- **通用模块里不要写死某个包管理器**（`apt` / `pacman` / `dnf`）：缺依赖时说清缺什么，提示运行 `./bootstrap.sh`，由各发行版适配按自己的包名去装。
- 提交前运行 `./check.sh`。
