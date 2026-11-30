# AGENTS.md — AI 助手环境复现与维护指南

当用户在一台新的 Kubuntu / Ubuntu 或 NixOS 电脑上要求「用本仓库复现环境 / 恢复配置」时，**请直接调用本仓库现成的幂等入口脚本，不要手工逐个挑 `snapshot/` 文件硬拷**。

## 1. 入口对照（Kubuntu 与 NixOS 共用 `main` 一条分支，脚本运行时自动识别系统）

| 目标系统 | 从头一键恢复（含系统层+装包+用户层） | 仅刷用户层软链接与配置（免 sudo） | 日常备份回仓库 |
|---|---|---|---|
| **Kubuntu / Ubuntu** | `./bootstrap.sh` | `./install-user.sh` | `./backup.sh` |
| **NixOS** | `./bootstrap.sh` | `./install-user.sh` | `./backup.sh` |

- **Ubuntu 工作站是第一公民**：如果要同时维护 Kubuntu 与 NixOS 两台机器，NixOS 上的软件以 Ubuntu 工作站为准对齐，Ubuntu 有而 NixOS 缺的才算问题，反之无所谓。用 `./parity.sh <参考机的 ssh 主机名>` 检查（不需要对齐的项写在 `parity-ignore.txt`）。
- 旧的 `nixos` 分支已并入 `main`，不要再往 `nixos` 分支提交。
- 可选开关：`--core`（仅核心桌面+终端+输入法）、`--with-gaming`（Steam Gaming Mode）、`--with-arknights`（Waydroid + MAA）、`--with-vscode-ext`、`--with-rime-gram`、`--dry-run`。

## 2. `snapshot/` 的内容与硬件强绑定文件的处理

`snapshot/` 里是参考机器的配置快照模板（终端/输入法配置、个人软件清单、APT 源与密钥环、系统层优化文件）。两点约定：

- **硬件/机器强绑定的文件不进仓库**（磁盘分区 UUID、主机名、旧机 fstab、屏幕排布等）。你在本机跑 `./backup.sh` 时会重新生成它们，但 `.gitignore` 已把它们排除在提交之外——**绝不要自己解开这个限制**，否则会把当前机器的磁盘信息提交进仓库，在别的电脑上直接覆盖还会导致无法开机。
- 其余个人配置（KDE `*rc`、`home/` 点文件、Rime 自定义短语与个人清单）**按设计会随备份入库**：这是配置仓库的意义，但 push 到公开 fork 前请先 `git diff` 自查，确认没有混入不想公开的路径、短语或账号信息。
- `./bootstrap.sh` / `./install-user.sh` **从不**把 `snapshot/` 下的机器强绑定文件复制回系统；从系统层恢复只取硬件无关的优化文件（zram、sysctl、udev 通则、SSH 加固、APT 源）。
- `snapshot/packages/apt-manual.txt`：含特定内核/库 ABI 包名，不要整份喂给 `apt install`；`./bootstrap.sh` 安装时已做 `apt-cache show` 可用性过滤。

## 3. 多硬件与 NixOS 自适应约定

1. **NixOS 禁止要求用户手动覆盖 `hardware-configuration.nix`**：
   - NixOS 上的 `./bootstrap.sh` 会原位引用目标机自身的 `/etc/nixos/hardware-configuration.nix`，并自动探测当前用户名、主机名、Intel/AMD CPU、显卡拓扑（`amd` / `nvidia` / `intel` / `hybrid`）写入本机 `/etc/ohmylinux/host.nix`（不纳入 Git 追踪，保持工作区干净）。
   - 日常在 NixOS 上重建系统使用 `ohmylinux-rebuild`（或 `sudo nixos-rebuild switch --impure --flake ~/ohMyLinux#default`）。
2. **显示器与双显卡自适应**：
   - `hyprland/install.sh` 在检测到显示器跨多张显卡连接时写入 `no_hardware_cursors = 1` 到 `~/.local/state/hypr/host-monitors.lua`；其他机器留空自适应，不写死任何 EDID / 序列号。`conf/monitors.lua` 默认交给 Hyprland 自动排布，想固定多屏排布就在里面按注释示例填自己显示器的 `desc:` 描述。
   - 核显接口连有显示器的双显卡机器（`hybrid` 混合笔记本或跨卡台式机）上 `~/.local/state/hypr/gpu.lua` 保持为空（不强注全局 NVIDIA GLX 变量防合成器黑屏），仅纯 NVIDIA 独显直连台式机（`nvidia`）才注入全局 NVIDIA GLX/VA-API 环境变量。
3. **修改配置的原则**：
   - Hyprland 配置是 **Lua 版**（`hyprland/config/hypr/hyprland.lua` + `conf/*.lua`），需要 Hyprland ≥ 0.56（Ubuntu 26.10、NixOS 26.11 起）；0.57 起已不认 `hyprland.conf`，不要再加 hyprlang 写法的 Hyprland 配置。脚本里 `hyprctl dispatch` 要写 Lua 表达式（如 `hyprctl dispatch 'hl.dsp.focus({ workspace = 3 })'`），`hyprctl keyword` 已不存在，改用 `hyprctl eval '<Lua>'`。`hypridle.conf` / `hyprlock.conf` 仍是 hyprlang。改完用 `Hyprland --verify-config -c ~/.config/hypr/hyprland.lua` 检查。
   - `~/.config/{hypr,waybar,swaync,fuzzel,wofi}`、`~/.local/bin/hypr-*`、`~/.zshrc`、`~/.p10k.zsh` 均为指向本仓库的软链接，直接编辑仓库对应模块即可。
   - **脱离包管理器的软件统一走 `user-apps/`（`./user-apps/install.sh` / `portable-install` / `user-apps-up`）**：**严禁**把高频迭代且自带自更新的 CLI（`claude`、`opencode`、`codex`、`agy` 等）或绿色解压软件（如 `Antigravity`）塞进滞后的 `nixos/modules/*.nix` 或旧版 `apt` 包；绿色目录/压缩包统一用 `portable-install` 装入 `~/.local/opt/`。
   - 运行 `fcitx5` 期间不要直接手改 `~/.config/fcitx5/profile`（进程退出时会回写覆盖），请使用 `./install-user.sh --refresh-fcitx5` 或先停掉 `fcitx5` 再改。
