# 默认回退档位（公共仓库的示例值，不是任何真实机器的配置）。
# 在任何新电脑上运行 ./bootstrap.sh 时，会自动生成本机专属的 /etc/ohmylinux/host.nix 覆盖这里的项，
# 无需手改本文件，也不会污染 Git 工作区。
{
  username = "user";
  hostName = "workstation";
  cpuVendor = "intel";
  gpu = "amd"; # "amd" | "nvidia" | "intel" | "hybrid"
  enableExtraApps = true;
  linger = false; # true：全部会话断开后仍保留 systemd --user（SSH 长任务用）
}
