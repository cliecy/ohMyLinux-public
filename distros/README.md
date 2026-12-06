# distros — FHS 发行版系统层适配

NixOS 通过仓库根目录的 `flake.nix` + `nixos/` 声明式管理整个系统，是本仓库主要支持、实际在用的系统。
主流 FHS 发行版只需要在此目录下提供一个同名子目录，读取同一份 `ohmylinux.toml` 并复用 `system/` 与全部用户层模块即可。

> **没有完整测试，仅作示范。** 下面三个适配是平级的兼容层，彼此没有主次。脚本按各发行版的包名装包、源里找不到的包自动跳过，但没有在真机上从头装过一遍。用之前先跑 `./bootstrap.sh --dry-run` 看清要做什么。

## 已内置适配

| 目录 | 覆盖发行版（按 `/etc/os-release` `ID` / `ID_LIKE`） | 说明 |
|---|---|---|
| `ubuntu/` | Ubuntu / Kubuntu / Debian 系 | APT 装包、NVIDIA 驱动探测、AppArmor 沙盒放行 |
| `arch/` | Arch Linux / CachyOS / EndeavourOS / Manjaro 等 | `pacman` 官方源装包，读取 `packages.pacman` 与 `packages.flatpak` |
| `fedora/` | Fedora / Nobara / Ultramarine 等 | `dnf` 装包 + 启用 COPR：Hyprland 用 `sdegler/hyprland`（官方源没有 Hyprland），SwayOSD 用 `erikreider/swayosd`，nwg-displays 用 `yselkowitz/nwg-shell`，按需启用 keyd、Ghostty；读取 `packages.dnf` 与 `packages.flatpak` |

各发行版共享 `distros/common.sh`。

## 最小适配约定

新增一个发行版（例如 `distros/opensuse/`）时，只需提供 `distros/<id>/bootstrap.sh`（`<id>` 匹配 `/etc/os-release` 中的 `ID` 或 `ID_LIKE`），并定义 `bootstrap_distro()` 函数：

1. **安装系统软件包**：对照 `nixos/modules/{desktop,apps,peripherals}.nix` 安装核心桌面、终端、字体、输入法，并读取 `ohmylinux.toml` 的 `[features]`、`[input]`、`[packages]`。
2. **部署通用系统规则**：按需安装 `system/etc/` 下的 zram、sysctl、udev、sshd 加固等硬件无关规则，以及本发行版特有的修补。
3. **调用通用系统模块与用户层**：依次调用 `./session-switch/install.sh`、按需的 `./mouse-buttons/install.sh` / `./gaming-mode/install.sh`，以及 `./install-user.sh`。

尚未编写系统层适配的发行版，装好基础系统包后仍可直接运行 `./install-user.sh` 复用全部用户层配置。
