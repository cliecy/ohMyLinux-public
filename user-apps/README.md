# user-apps — 不受系统包管理器控制的用户态软件层

Linux 上有大量软件**不适合或无法交给 `apt` / `nixpkgs` 管理**：
- 按天迭代、自带原位热更新的单行脚本 CLI（如 `claude`、`opencode`、`agy`、`bun`、`uv`）；
- 运行时自管的全局工具（`bun add -g`、`uv tool install`）；
- 官网只发绿色目录、`.tar.gz` 或 `.AppImage` 的桌面软件（如 `Antigravity-x64`）。

本模块将它们统一收口在用户目录（`~/.local/bin`、`~/.local/opt`、`~/.bun/bin`、`~/.opencode/bin`），**无需 `sudo`、不锁死 `/nix/store` 只读权限、自带热更新原位生效，且在 Kubuntu 与 NixOS 上完全通用**（NixOS 下依托 `nix-ld` 与 `steam-run` 直接运行）。

## 日常命令

```bash
# 1. 初始化/恢复全部用户态直装软件（由 ./install-user.sh 和 ./bootstrap.sh 自动调用）
./user-apps/install.sh

# 2. 收口安装任意刚下载的绿色目录 / .tar.gz / .zip / .AppImage 到 ~/.local/opt/<app>
#    （自动抽图标生成 .desktop 菜单项 + 挂 ~/.local/bin/<app> 命令 + 记入备份清单）
portable-install ./Antigravity-x64
portable-install --move ~/Downloads/SomeApp-linux-x64.tar.gz

# 3. 多进程并行把所有用户态 CLI 与全局包一键升到最新版
user-apps-up
```

## 对称备份与从头恢复

- **`./backup.sh` 自动记录清单**（只记名字与更新源，不把几百 MB 二进制塞进 Git）：
  - `snapshot/packages/bun-global.txt`（`bun` 全局包）
  - `snapshot/packages/uv-tools.txt`（`uv` 全局工具）
  - `snapshot/packages/portable-apps.txt`（`~/.local/opt/manifest.tsv` 中登记的绿色软件）
  - `snapshot/packages/appimages.txt`（`~/Applications/` 下的 AppImage 列表）
- **新机器跑 `./bootstrap.sh` 时**：
  - 自动重装 `bun`、`uv`、`claude`、`opencode`、`hermes`、`agy`、`pi`、`omp`、`pixi`、`magpie`、`yazi`、`zellij`、`typst`（NixOS 下系统已带的后三项自动跳过）及全部 `bun-global.txt` / `uv-tools.txt` 工具；
  - 有公开更新页的绿色应用（如 `Antigravity`）自动拉取最新版装入 `~/.local/opt/`；其余无公开直链的散装包在末尾给出清晰提醒，下载后跑一条 `portable-install <包>` 即可归位。

## Arch distrobox（宿主源内缺失或过旧的软件）

nixpkgs 里没有、版本落后、或要往 SDK 目录里写东西（与只读 `/nix/store` 冲突）的软件，装进 Arch distrobox（普通包进 `arch`；标 `nv` 且本机有 NVIDIA CDI 时进挂载独显的 `arch-nv`），再用 `distrobox-export` 把菜单项和命令导出到宿主。若宿主（如 Ubuntu 工作站）已通过原生 `.deb` 或本地目录装好同名应用/命令，则自动跳过不覆盖：

- 清单：`user-apps/arch-packages.txt`（一行一个包，可选 `app:<名字>` / `bin:<路径>` / `nixos-only` / `nv` 标记；官方仓库与 AUR 包都走 `yay`）
- 安装/补齐：`./user-apps/distrobox-arch.sh`（`./user-apps/install.sh` 会自动调用）
- 升级容器内全部包：`./user-apps/distrobox-arch.sh --update`（`./user-apps/install.sh --update` 会自动调用）
- 进容器：`distrobox enter arch`（或 `distrobox enter arch-nv`）

NixOS 由本仓库 flake 提供微信、Qoder、Kazumi、Flutter 和 Dart。Ubuntu 的容器后备清单包括 Kazumi 和 Flutter 工具链。
