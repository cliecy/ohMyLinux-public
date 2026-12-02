# ohMyLinux

一套 **Hyprland + KDE Plasma 6 双桌面共存** 的 Linux 桌面配置，同时支持 **Kubuntu / Ubuntu** 和 **NixOS**，两者功能对等，脚本运行时自动识别系统。

- **默认只装桌面本身**：Hyprland + Waybar + 通知中心 + 弹出面板 + 快捷键脚本、zsh + powerlevel10k、中文字体和 fcitx5 中文输入法。不预装任何第三方应用。
- **其余都由你选**：浏览器、终端、输入法引擎、游戏模式、额外软件……写在一份本地配置 `ohmylinux.toml` 里，不进 Git。
- **硬件自适应**：用户名、主机名、CPU、显卡拓扑（AMD / NVIDIA / Intel / 双显卡）、侧键鼠标都在安装时自动探测，显示器默认自动排布，不写死任何机器信息。

## 安装

### 推荐：让 AI Agent 带你装

在仓库目录里打开 Claude Code、Codex 等 AI 编程助手，对它说「帮我用这个仓库配置电脑」。它会按 [`AGENTS.md`](AGENTS.md) 的流程先探测硬件，再逐项问你的选择，生成 `ohmylinux.toml` 给你确认，然后执行安装。

**还没装 Linux？** 在你现在用的电脑（Windows / macOS 都行）上克隆或下载本仓库，在仓库目录里打开 AI 助手，说「我要从零装 Linux」。它会带你选系统、做启动 U 盘、装好基础系统，再到新电脑上接着配置。需要 **Kubuntu 26.10+ 或 NixOS 26.11+**。

AI 助手会把这台机器的特殊情况和手动调整记在本机笔记 `ohmylinux.notes.md` 里（不进 Git，模板见 `ohmylinux.notes.example.md`），重装或换个助手时可以接着用。

### 手动安装

```bash
sudo apt install -y git     # Kubuntu 新系统可能没带 git；NixOS 用 nix-shell -p git
git clone https://github.com/cliecy/ohMyLinux-public.git ~/ohMyLinux
cd ~/ohMyLinux
cp ohmylinux.example.toml ohmylinux.toml   # 按注释修改；不建这个文件就按默认值做最小安装
./bootstrap.sh --dry-run                   # 先看计划
./bootstrap.sh
```

装完注销，在登录界面选 Hyprland 或 Plasma。NixOS 从 Live ISO 全新安装见 [nixos/INSTALL.md](nixos/INSTALL.md)。

## `ohmylinux.toml` 能选什么

完整说明见 [`ohmylinux.example.toml`](ohmylinux.example.toml) 里的注释。

| 分组 | 内容 |
|---|---|
| `[system]` | 时区、界面语言（仅 NixOS；Kubuntu 沿用装系统时的设置） |
| `[desktop]` | Hyprland 快捷键打开的终端、浏览器、文件管理器、编辑器（留空自动选） |
| `[input]` | 雾凇拼音 rime-ice、微信输入法 WeTypeX、日语 Mozc、万象语言模型 |
| `[features]` | Steam 游戏模式、鼠标侧键、局域网唤醒、SSH 服务端、Tailscale、ZeroTier、Podman/libvirt |
| `[packages]` | 额外软件：`nix`（nixpkgs 属性名）、`apt`（Ubuntu 包名）、`flatpak`（Flathub ID） |

改完重跑 `./bootstrap.sh`（幂等）即可生效，NixOS 上也可以直接用 `ohmylinux-rebuild`。

## 日常命令

| 操作 | 命令 |
|---|---|
| 只刷新用户层软链接与配置（不需要 sudo） | `./install-user.sh` |
| 按 `[input]` 重新生成输入法组 | `./install-user.sh --refresh-fcitx5` |
| 提交前自检 | `./check.sh`（`--install-hook` 装成 pre-commit 钩子） |
| 升级已装的自更新 CLI | `user-apps-up` |
| （NixOS）应用系统配置 / 切换显卡档位 | `ohmylinux-rebuild`、`ohmylinux-gpu status` |
| （NixOS）只求值、看构建计划，不切换系统 | `ohmylinux-rebuild dry-build` |

## 目录

- [`hyprland/`](hyprland/README.md)：Hyprland（Lua 配置）、Waybar、Swaync、GTK3 弹出面板、快捷键脚本、看门狗。配置以软链接指回仓库，笔记本、单屏、多屏都能自适应。
- [`zsh/`](zsh/README.md)：zsh + oh-my-zsh + powerlevel10k。
- [`kde/`](kde/README.md)：KDE Plasma 6 的用户层配置：Fcitx 5 输入法、鼠标侧键在 KDE 里的功能、Plasma 启动时清掉 Hyprland 残留的环境变量；`./kde/install.sh --check` 自检。
- [`screen-share/`](screen-share/README.md)：让 Chrome、Zoom 等程序在 Hyprland 和 KDE 里都能稳定共享屏幕的用户层修补；`./screen-share/install.sh --check` 自检。
- [`session-switch/`](session-switch/README.md)：从 Hyprland 一键免密切换到 KDE Plasma 或 Steam 游戏模式。
- [`gaming-mode/`](gaming-mode/README.md)：Steam 游戏模式登录会话（gamescope），对应 `features.gaming`。
- [`mouse-buttons/`](mouse-buttons/README.md)：带侧键鼠标的通用映射（前侧键 Super+Tab，后侧键按住即 Super），自动识别鼠标，对应 `features.mouse_buttons`。
- [`user-apps/`](user-apps/README.md)：`portable-install`（把绿色软件归位到 `~/.local/opt`）与 `user-apps-up`。
- [`nixos/`](nixos/INSTALL.md)：NixOS 系统模块。
- `templates/`：终端、输入法和系统优化的模板文件。
- `extras/`：可选脚本，安装不依赖它们。`backup.sh` 把本机配置和软件清单备份到仓库外的目录（默认 `~/ohmylinux-backup`）；`pack-usb.sh` 把仓库连同 `ohmylinux.toml` 和本机笔记打成离线包，方便拷进 U 盘。

## 想把它变成自己的配置仓库

Fork 一份后照常修改即可。你的选择都在 `ohmylinux.toml` 里（不会提交），备份也写在仓库外，所以仓库里只有你主动改动的东西。推到公开仓库前，照常用 `git diff --cached` 检查一遍。

`./check.sh` 只做静态检查，不验证 NixOS 求值。改动 `nixos/` 后提交前建议求值一遍：在本仓库装好的机器上 `ohmylinux-rebuild dry-build` 即可；在没装过的机器上，flake 需要靠 `--impure` 读本机文件（不带 `--impure` 的纯求值会被 `hardware-auto.nix` 的断言故意拦下，防止悄悄构建出用不到的根分区），这时把 `OHMYLINUX_HOST_NIX`（机器档案 attrset）、`OHMYLINUX_HW_NIX`（hardware-configuration.nix）、`OHMYLINUX_CONFIG`（toml）指向合成文件再运行
`nix eval --impure --raw .#nixosConfigurations.default.config.system.build.toplevel.drvPath`，
例如把 `ohmylinux.example.toml` 所有功能打开、显卡档位分别按 `hybrid` 和 `nvidia` 各试一次。

## 许可

MIT（见 [LICENSE](LICENSE)）。`gaming-mode/` 里来自 ChimeraOS `gamescope-session-plus` 的上游脚本沿用其 MIT 许可，原文在 [`gaming-mode/licenses/`](gaming-mode/licenses/)。
