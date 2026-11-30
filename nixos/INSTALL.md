# 在 NixOS 上安装

适用于以 UEFI 启动的 Intel / AMD 64 位电脑。推荐先用官方 NixOS 26.11 图形安装器装好基础系统，重启后以普通用户打开终端。

```bash
nix-shell -p git --run 'git clone https://github.com/cliecy/ohMyLinux-public.git ~/ohMyLinux'
cd ~/ohMyLinux
cp ohmylinux.example.toml ohmylinux.toml   # 按注释改成你要的；也可以让 AI Agent 按 AGENTS.md 问你后生成
./bootstrap.sh
```

脚本会读取本机硬件配置，探测 CPU 和显卡，按 `ohmylinux.toml` 构建系统并链接用户配置。仓库可以克隆在任意目录，路径会记进 `/etc/ohmylinux/host.nix`，之后不要移动它。完成后注销，在登录界面选择 Hyprland 或 Plasma。

日常使用：

| 操作 | 命令 |
|---|---|
| 改了 `ohmylinux.toml` 后应用 | `ohmylinux-rebuild` |
| 更新软件源并应用 | `nix flake update --flake <仓库路径> && ohmylinux-rebuild` |
| 查看或切换显卡档位 | `ohmylinux-gpu status`、`ohmylinux-gpu amd` |

`packages.nix` 里只能写 nixpkgs 的属性名（在 https://search.nixos.org/packages 查）。更复杂的定制，比如额外服务、内核参数、固件，写进 `/etc/ohmylinux/local.nix`。这是一个普通的 NixOS 模块，存在就会被自动导入：

```nix
{ pkgs, ... }:
{
  services.printing.enable = true;
  environment.systemPackages = [ pkgs.firefox ];
}
```

## 从 Live ISO 安装

在 Live ISO 终端里执行上面的克隆、`cd` 和生成配置的命令，再根据磁盘情况选一种运行。把 `alice` 换成目标用户名。

- 已经分好区，根分区挂在 `/mnt`、EFI 分区挂在 `/mnt/boot`：`./bootstrap.sh --root /mnt --user alice`
- 整盘安装：会清空所选磁盘。先用 `lsblk` 核对盘符，再把示例设备换成目标盘：`./bootstrap.sh --install-disk /dev/nvme0n1 --user alice`

按提示设置登录密码。重启后以该用户运行 `~/ohMyLinux/install-user.sh`，完成桌面和终端配置。
