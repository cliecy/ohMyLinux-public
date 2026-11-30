# ohMyLinux

个人 Linux 工作站配置与对称备份/恢复仓库（Hyprland + KDE Plasma 6 双桌面共存），开源供同样想要「一键把新装机调回自己常用状态」的人参考与复用。**一条 `main` 分支同时服务两套系统**，脚本运行时自动识别：

- **Kubuntu / Ubuntu**（主力工作站，第一公民）：模块化配置 + 系统快照 + 一键从头恢复。
- **NixOS**：`flake.nix` + `nixos/` 声明式系统配置（原位读取本机硬件配置，AMD / NVIDIA / 核显 / 双显卡自适应），软件以 Ubuntu 工作站为准对齐。

这是**通用模板**，不绑定任何具体机器：根分区、硬件拓扑、用户名、主机名都在安装时自动探测（NixOS 写入不进 Git 的 `/etc/ohmylinux/host.nix`），显示器排布默认自动适应。拿去用之前建议 `fork` 一份，用 `./backup.sh` 把 `snapshot/` 换成你自己的清单，它就是你的个人环境仓库了。

---

## 核心三命令（备份 ⇄ 从头恢复）

在任何新装好的 Kubuntu 或 NixOS 上：

```bash
git clone https://github.com/cliecy/ohMyLinux-public.git ~/ohMyLinux
cd ~/ohMyLinux

# 1. 新电脑从头一键恢复（自动识别 Kubuntu 或 NixOS：装包 + 系统规则 + 用户配置软链接）
./bootstrap.sh

# 2. 仅部署/刷新用户级软链接与配置（不需要 sudo，幂等可重复运行）
./install-user.sh

# 3. 日常把当前机器状态备份回 ./snapshot/（自动剔除密钥与隐私历史）
./backup.sh
```

NixOS 从 Live ISO 装机与核心环境选项见[安装指南](nixos/INSTALL.md)。

### `./bootstrap.sh` 常用可选参数

| 参数 | 作用 |
|---|---|
| *(无参数)* | 默认全套：核心桌面 + 终端 + 双中文输入法（微信输入法 + 雾凇拼音 + Mozc）+ 常用第三方应用 + 系统优化 |
| `--core` | 仅安装核心桌面、终端、字体与输入法，跳过第三方扩展应用 |
| `--with-gaming` | 额外安装并配置 Steam Gaming Mode 登录会话（纯 NVIDIA 机器自动跳过） |
| `--with-arknights` | 额外初始化 Waydroid + `libhoudini` + MAA 明日方舟自动化（有 NVIDIA 显卡的机器自动跳过） |
| `--with-vscode-ext` | 按 `snapshot/packages/vscode-extensions.txt` 批量恢复 VS Code 插件 |
| `--with-rime-gram` | 自动下载 386MB 万象语言模型 `wanxiang-lts-zh-hans.gram` |
| `--dry-run` | 仅打印执行计划，不修改系统 |

## 日常命令

| 操作 | 命令 |
|---|---|
| 提交前自检 | `./check.sh`；`./check.sh --install-hook` 装成 pre-commit 钩子 |
| 升级用户态 CLI（claude / opencode / hermes …） | `user-apps-up` |
| （NixOS）应用系统配置 | `ohmylinux-rebuild` |
| （NixOS）更新锁定的软件源并应用 | `nix flake update --flake ~/ohMyLinux && ohmylinux-rebuild` |
| （NixOS）查看或切换显卡档位 | `ohmylinux-gpu status`、`ohmylinux-gpu amd`、`ohmylinux-gpu nvidia` |
| （NixOS）对照 Ubuntu 工作站查缺的软件 | `./parity.sh <参考机的 ssh 主机名>`（已知不用对齐的项写进 `parity-ignore.txt`） |
| （NixOS）打包到 U 盘使用 | `./pack-usb.sh` |

---

## 模块目录说明

- [`user-apps/`](user-apps/README.md)：**不受系统包管理器控制的用户态软件层**（单行 `curl | sh` 的 CLI、GitHub 静态预编译 CLI、`bun`/`uv` 全局包、归位到 `~/.local/opt/` 的绿色桌面包如 Antigravity，以及按需补充的 Arch distrobox）。附带 `portable-install` 归位工具与 `user-apps-up` 并行升级命令。
- [`hyprland/`](hyprland/README.md)：Hyprland + Waybar + Swaync + GTK3 弹出面板、快捷键脚本、D-Bus 按会话分流服务与看门狗。配置全部通过软链接指回本仓库（改 `~/.config/hypr` 即改仓库），任意笔记本 / 单屏 / 多屏机器自适应。
- [`zsh/`](zsh/README.md)：zsh + oh-my-zsh + powerlevel10k，`~/.zshrc` 与 `~/.p10k.zsh` 软链接回仓库。
- [`session-switch/`](session-switch/README.md)：从 Hyprland 一键免密直切 KDE Plasma 或 Steam Gaming Mode（彻底清理旧会话残留环境变量）。
- [`mouse-buttons/`](mouse-buttons/README.md)：通过 `keyd` 映射 compx MpandaMouse PRO 侧键（前侧键 `Super+Tab`，后侧键 `Super`）。
- [`gaming-mode/`](gaming-mode/README.md)：适配 Ubuntu 与 NixOS 的 Steam Gaming Mode（`gamescope` + Steam 手柄界面）。
- [`arknights/`](arknights/README.md)：Waydroid + `libhoudini` + Vulkan WebGPU 加速版 MAA。
- [`nixos/`](nixos/INSTALL.md)：NixOS 专属的系统模块与自打包软件（Ubuntu 上不会用到）。
- [`TROUBLESHOOTING.md`](TROUBLESHOOTING.md)：桌面、输入法、显卡驱动与门户服务已知问题排查记录。

密钥（SSH 私钥、Token、KWallet 钱包）、浏览器个人数据与缓存均被 `backup.sh` 刻意排除，不会进入仓库。

---

## 关于这份开源版本

本仓库从作者的私人备份仓库精简导出，方便任何人在自己的机器上复用同样的桌面环境。与私人版相比这里：

- **不含任何硬件强绑定内容**：没有磁盘分区 UUID、fstab、主机名、显示器 EDID 序列号或型号的写死配置。显示器排布、显卡拓扑、CPU、用户名、主机名全部自动探测自适应，想固定就在 `conf/monitors.lua` 的注释示例处填自己的描述。
- **不含个人隐私数据**：没有密钥（仓库自始至终不收密钥）、没有词频库与系统库存清单（lsblk/lspci 等）、没有个人文件路径（模板里用 `@HOME@` / `$USER` 占位，恢复时自动换成本机路径）、私人仓库历史不入库（全新历史，单一起始提交）。
- `snapshot/` 只保留可通过脚本恢复的部分（终端与输入法配置、软件清单、APT 源、系统层优化文件）与你自己的 `backup.sh` 会重建的部分。

**Fork 后自己用的话，注意备份边界**：`backup.sh` 重写 `snapshot/` 反映你自己的机器，磁盘/主机名/屏幕排布/dconf 状态等强绑定文件已被 `.gitignore` 挡住不可提交；但 **KDE `*rc`、`home/` 点文件、Rime 自定义短语等按设计就是会入库的个人配置**——push 到你自己的公开 fork 前，先把打算提交的改动 `git add` 进暂存区，用 `git diff --cached --name-status` 逐个看清每一个新增/修改的路径，再 `git diff --cached` 过一遍内容（普通 `git diff` 看不到新生成的文件），确认没有你不想公开的路径、短语或账号信息。

**验证情况**（见提交信息）：静态自检（shellcheck / Python / Nix 语法、断链、密钥扫描）通过；用户层安装脚本在隔离沙盒 HOME 下重复部署验证。系统级 `bootstrap.sh` 的完整装机、图形登录与硬件行为需在真机上自行验证（脚本有 `--dry-run` 可先看计划）。

## 许可

本仓库代码与配置以 MIT 许可发布（见 [LICENSE](LICENSE)）；`gaming-mode/` 内搬运的 ChimeraOS `gamescope-session-plus` 等上游脚本遵循其原 MIT 许可（原文保留在 [`gaming-mode/licenses/`](gaming-mode/licenses/)）。任何被我改动过的部分同样按 MIT 提供。
