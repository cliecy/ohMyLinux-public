# 新电脑安装 NixOS 配置

适用于以 UEFI 启动的 Intel / AMD 64 位电脑。推荐用官方 NixOS 26.11 图形安装器装好基础系统，重启后以普通用户打开终端。

```bash
nix-shell -p git --run 'git clone https://github.com/cliecy/ohMyLinux-public.git ~/ohMyLinux'
cd ~/ohMyLinux
./bootstrap.sh
```

脚本读取本机硬件配置，探测 CPU 和显卡，构建系统并链接用户配置。保留 `~/ohMyLinux` 目录，注销后即可在登录界面选择 Hyprland 或 Plasma。只装核心环境时，最后一行改为 `./bootstrap.sh --core`。其他参数见 `./bootstrap.sh --help`。

## 从 Live ISO 安装

在 Live ISO 终端执行上面的克隆和 `cd` 命令，然后按磁盘状态运行以下一种命令。把 `alice` 换成目标用户名。

- 已分区并将根分区挂到 `/mnt`、EFI 分区挂到 `/mnt/boot`：`./bootstrap.sh --root /mnt --user alice`。
- 整盘安装会清空所选磁盘。用 `lsblk` 核对盘符后，将示例设备替换为目标盘：`./bootstrap.sh --install-disk /dev/nvme0n1 --user alice`。

按提示设置登录密码。重启后以该用户运行 `~/ohMyLinux/install-user.sh`，完成桌面和终端配置。
