# ohMyLinux

一套 **Hyprland + KDE Plasma 6 双桌面共存** 的 Linux 桌面配置，采用**三层解耦架构**（NixOS 声明式系统层作为第一公民标杆 + 发行版无关的用户层与通用系统规则 + 可插拔 FHS 发行版适配层 `distros/`，内置平级的 `ubuntu`、`arch`、`fedora`），脚本运行时自动识别系统。

> NixOS 以外的 Ubuntu / Kubuntu、Arch、Fedora 三个适配是平级的兼容层，**没有完整测试，仅作示范**（见 [`distros/README.md`](distros/README.md)），用之前先跑 `./bootstrap.sh --dry-run`。

- **默认只装桌面本身**：Hyprland + Waybar + 通知中心 + 弹出面板 + 快捷键脚本、zsh + powerlevel10k、中文字体和 fcitx5 中文输入法。不预装任何第三方应用。
- **其余都由你选**：浏览器、终端、输入法引擎、游戏模式、额外软件……写在一份本地配置 `ohmylinux.toml` 里，不进 Git。
- **硬件自适应**：用户名、主机名、CPU、显卡拓扑（AMD / NVIDIA / Intel / 双显卡）、侧键鼠标都在安装时自动探测，显示器默认自动排布，不写死任何机器信息。

<!-- 截图：放到 docs/ 下后取消注释
![Hyprland 桌面](docs/screenshot-hyprland.png)
-->

> **English:** A dual-desktop (Hyprland + KDE Plasma 6) Linux setup. NixOS is the primary target; Ubuntu 26.10+, Arch and Fedora adapters are experimental. Install: clone, optionally `cp ohmylinux.example.toml ohmylinux.toml`, run `./bootstrap.sh --dry-run`, then `./bootstrap.sh`. Or open an AI coding agent in the repo and ask it to set up your machine (it follows [`AGENTS.md`](AGENTS.md)). Docs are in Chinese.

**三分钟了解：** 看下面「安装」→ 装完读「第一次进入 Hyprland」→ 日常改动查「`oml`」。

## 安装

### 推荐：让 AI Agent 带你装

在仓库目录里打开 Claude Code、Codex 等 AI 编程助手，对它说「帮我用这个仓库配置电脑」。它会按 [`AGENTS.md`](AGENTS.md) 的流程先探测硬件，再逐项问你的选择，生成 `ohmylinux.toml` 给你确认，然后执行安装。

**还没装 Linux？** 在你现在用的电脑（Windows / macOS 都行）上克隆或下载本仓库，在仓库目录里打开 AI 助手，说「我要从零装 Linux」。它会带你选系统、做启动 U 盘、装好基础系统，再到新电脑上接着配置。推荐 **NixOS 26.11+**；也可以用 Kubuntu / Ubuntu 26.10+、Arch 或 Fedora（示范性质）。

AI 助手会把这台机器的特殊情况和手动调整记在本机笔记 `ohmylinux.notes.md` 里（不进 Git，模板见 `ohmylinux.notes.example.md`），重装或换个助手时可以接着用。

### 手动安装

```bash
# 先装好 git：NixOS 用 nix-shell -p git；Ubuntu 用 sudo apt install git；Arch 用 sudo pacman -S git；Fedora 用 sudo dnf install git
git clone https://github.com/cliecy/ohMyLinux-public.git ~/ohMyLinux
cd ~/ohMyLinux
cp ohmylinux.example.toml ohmylinux.toml   # 按注释修改；不建这个文件就按默认值做最小安装
./bootstrap.sh --dry-run                   # 先看计划
./bootstrap.sh
```

`bootstrap.sh` 要以**普通用户**运行（需要提权的地方脚本自己调用 sudo），可以重复运行，已完成的步骤会跳过。

装完注销，在登录界面选 Hyprland 或 Plasma（装了 NVIDIA 驱动的先重启）。NixOS 从 Live ISO 全新安装见 [nixos/INSTALL.md](nixos/INSTALL.md)。出问题先跑 `./oml doctor` 看哪项检查不过。

## 第一次进入 Hyprland

Hyprland 是平铺式桌面，没有开始菜单，靠快捷键操作。Super 就是 Windows 键。记住下面几个就能用起来，其余的按 **Super+K** 随时查：

| 按键 | 作用 |
|---|---|
| Super+K | 列出全部快捷键（可搜索） |
| Super+Space | 打开应用启动器 |
| Super+Return | 打开终端 |
| Super+W | 关闭当前窗口 |
| Super+数字 / Super+Shift+数字 | 切换工作区 / 把窗口送到该工作区 |
| Super+T / Super+F | 当前窗口切换浮动 / 全屏 |
| Super+A | 控制中心：Wi-Fi、蓝牙、音量 |
| Super+Esc | 电源面板：锁屏、注销、关机，以及切到 KDE |
| Print | 框选截图 |

不习惯平铺桌面的话，注销后在登录界面选 Plasma 就是普通的 KDE 桌面，两个桌面共用同一套输入法和终端配置。更多用法（多屏工作区、面板、显示器控制）见 [`hyprland/README.md`](hyprland/README.md)。

## `ohmylinux.toml` 能选什么

完整说明见 [`ohmylinux.example.toml`](ohmylinux.example.toml) 里的注释。

| 分组 | 内容 |
|---|---|
| `[system]` | 时区、界面语言（仅 NixOS；其他发行版沿用装系统时的设置） |
| `[desktop]` | Hyprland 快捷键打开的终端、浏览器、文件管理器、编辑器（留空自动选） |
| `[input]` | 雾凇拼音 rime-ice、微信输入法 WeTypeX、日语 Mozc、万象语言模型 |
| `[features]` | Steam 游戏模式、鼠标侧键、局域网唤醒、SSH 服务端、Tailscale、ZeroTier、Podman/libvirt |
| `[packages]` | 额外软件：`nix`（nixpkgs 属性名）、`apt`（Ubuntu 包名）、`pacman`（Arch 包名）、`dnf`（Fedora 包名）、`flatpak`（Flathub ID，所有系统通用） |

改完重跑 `./bootstrap.sh`（幂等）即可生效，NixOS 上也可以直接用 `ohmylinux-rebuild`。

## 日常命令：`oml`

仓库根目录的 `oml` 是所有脚本的统一入口（`./install-user.sh` 会把它链接到 `~/.local/bin/oml`；装好之前在仓库目录里用 `./oml` 代替 `oml`）。运行 `oml` 看全部命令，`oml help <命令>` 看详细说明。它只做分发，各模块脚本照样可以直接跑。

| 操作 | 命令 |
|---|---|
| 从头一键安装（NixOS 与各发行版通用） | `oml bootstrap`（参数同 `./bootstrap.sh`，加 sudo） |
| 只刷新用户层软链接与配置（免 sudo） | `oml user` |
| 按 `[input]` 重新生成输入法组 | `oml user --refresh-fcitx5` |
| 单独装一个模块 | `oml install <模块>`，如 `oml install kde --check`；`oml install` 列出全部 |
| 所有只读检查一次跑完 | `oml doctor` |
| 提交前自检 | `oml check`（`--install-hook` 装成 pre-commit 钩子） |
| 升级已装的自更新 CLI 与绿色软件 | `oml update` |
| 备份本机配置到仓库外 | `oml backup` |
| 把仓库连同配置打包到 U 盘 | `oml pack-usb` |
| 开机默认进 Gaming Mode 还是 SDDM | `oml boot gaming` / `oml boot desktop`；`oml boot` 看当前 |
| 立刻切换会话 | `oml session hyprland\|kde\|gaming` |
| Hyprland 显示器排布 | `oml layout`（图形界面）、`oml layout --reset`（回到手写默认） |
| 鼠标侧键 | `oml mouse`（安装 / 更新）、`oml mouse status` |
| （NixOS）应用系统配置 / 切换显卡档位 | `oml rebuild`、`oml gpu`（`oml gpu amd`、`oml gpu nvidia --switch`……） |
| （NixOS）更新锁定的软件源并应用 | `nix flake update --flake <仓库路径> && oml rebuild` |
| （NixOS）只求值、看构建计划，不切换系统 | `oml rebuild dry-build` |

## 目录

- [`hyprland/`](hyprland/README.md)：Hyprland（Lua 配置）、Waybar、Swaync、GTK3 弹出面板、快捷键脚本、看门狗。配置以软链接指回仓库，笔记本、单屏、多屏都能自适应。
- [`terminal/`](terminal/README.md)：Alacritty、Ghostty 与 btop 配置（纯静态配置软链回仓库，`btop.conf` 首次拷贝防污染工作区）。
- [`fcitx5/`](fcitx5/README.md)：Fcitx5 与 Rime 用户层配置（按 `ohmylinux.toml` `[input]` 自动生成输入法组）。
- [`zsh/`](zsh/README.md)：zsh + oh-my-zsh + powerlevel10k。
- [`git-auth/`](git-auth/README.md)：可选模块，配置 git 通过 `gh` 取 GitHub 凭据，并防止 SSH 下被锁着的 KWallet 卡住；`./git-auth/install.sh --check` 自检。
- [`kde/`](kde/README.md)：KDE Plasma 6 的用户层配置：Fcitx 5 输入法、鼠标侧键在 KDE 里的功能、Plasma 启动时清掉 Hyprland 残留的环境变量；`./kde/install.sh --check` 自检。
- [`screen-share/`](screen-share/README.md)：让 Chrome、Zoom 等程序在 Hyprland 和 KDE 里都能稳定共享屏幕的用户层修补；`./screen-share/install.sh --check` 自检。
- [`session-switch/`](session-switch/README.md)：从 Hyprland 一键免密切换到 KDE Plasma 或 Steam 游戏模式。
- [`gaming-mode/`](gaming-mode/README.md)：Steam 游戏模式登录会话（gamescope），对应 `features.gaming`。
- [`mouse-buttons/`](mouse-buttons/README.md)：带侧键鼠标的通用映射（前侧键 Super+Tab，后侧键按住即 Super），自动识别鼠标，对应 `features.mouse_buttons`。
- [`user-apps/`](user-apps/README.md)：`portable-install`（把绿色软件归位到 `~/.local/opt`）与 `user-apps-up`。
- [`nixos/`](nixos/INSTALL.md)：NixOS 声明式系统模块（第一公民 / 功能上限标杆）。
- [`distros/`](distros/README.md)：可插拔 FHS 发行版系统层适配（已内置 `ubuntu/`、`arch/`、`fedora/`）。
- `system/`：硬件无关的通用 `/etc` 规则（zram、sysctl、powercap udev、sshd 加固），供各 FHS 发行版复用。
- `scripts/`、`tests/`：安装脚本内部调用的辅助程序和维护用的回归测试，使用时不用管。
- `extras/`：可选脚本，安装不依赖它们。`backup.sh` 把本机配置和软件清单备份到仓库外的目录（默认 `~/ohmylinux-backup`）；`pack-usb.sh` 把仓库连同 `ohmylinux.toml` 和本机笔记打成离线包，方便拷进 U 盘。

## 想把它变成自己的配置仓库

Fork 一份后照常修改即可。你的选择都在 `ohmylinux.toml` 里（不会提交），备份也写在仓库外，所以仓库里只有你主动改动的东西。推到公开仓库前，照常用 `git diff --cached` 检查一遍。

`./check.sh` 只做静态检查，不验证 NixOS 求值。改动 `nixos/` 后提交前建议求值一遍：在本仓库装好的机器上 `ohmylinux-rebuild dry-build` 即可；在没装过的机器上，flake 需要靠 `--impure` 读本机文件（不带 `--impure` 的纯求值会被 `hardware-auto.nix` 的断言故意拦下，防止悄悄构建出用不到的根分区），这时把 `OHMYLINUX_HOST_NIX`（机器档案 attrset）、`OHMYLINUX_HW_NIX`（hardware-configuration.nix）、`OHMYLINUX_CONFIG`（toml）指向合成文件再运行
`nix eval --impure --raw .#nixosConfigurations.default.config.system.build.toplevel.drvPath`，
例如把 `ohmylinux.example.toml` 所有功能打开、显卡档位分别按 `hybrid` 和 `nvidia` 各试一次。

## 许可

MIT（见 [LICENSE](LICENSE)）。`gaming-mode/` 里来自 ChimeraOS `gamescope-session-plus` 的上游脚本沿用其 MIT 许可，原文在 [`gaming-mode/licenses/`](gaming-mode/licenses/)。
