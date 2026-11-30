# 本机硬件配置原位加载模块（彻底免除手动复制/覆盖 hardware-configuration.nix）。
#
# 工作方式：
# 1. 新装好的 NixOS 本身已有 /etc/nixos/hardware-configuration.nix；
#    配合 `./bootstrap.sh` 或 `ohmylinux-rebuild`（自动携带 --impure），本模块直接原位引用它，
#    仓库里不保存任何旧机器的分区 UUID，Git 工作区永远干净。
# 2. CPU 微码与 KVM 模块按 host.nix 自动探测的 cpuVendor ("intel" | "amd") 启用。
{
  lib,
  modulesPath,
  profile,
  hwModule,
  hasRealHwConfig,
  ...
}:
let
  cpuVendor = profile.cpuVendor or "intel";
in
{
  imports = [
    (modulesPath + "/installer/scan/not-detected.nix")
    hwModule
  ];

  assertions = [
    {
      # 不能再用「有没有定义 /」兜底：flake.nix 的占位硬件模块自己就定义了 /，那样断言恒真，
      # 漏了 --impure（例如直接跑 nixos-rebuild 而没走 ohmylinux-rebuild）会悄悄构建出根分区指向 by-label/nixos 的系统，重启后才起不来
      assertion = hasRealHwConfig;
      message = ''
        未读取到本机的 /etc/nixos/hardware-configuration.nix（多半是求值时没带 --impure）。
        请直接运行 ./bootstrap.sh（首次恢复）或 ohmylinux-rebuild（日常更新，自动附带 --impure 原位读取本机硬件配置，无需手动复制文件）。
      '';
    }
  ];

  boot.kernelModules = lib.mkAfter [
    (if cpuVendor == "amd" then "kvm-amd" else "kvm-intel")
  ];

  hardware.cpu.intel.updateMicrocode = lib.mkDefault (cpuVendor == "intel");
  hardware.cpu.amd.updateMicrocode = lib.mkDefault (cpuVendor == "amd");
  nixpkgs.hostPlatform = lib.mkDefault "x86_64-linux";

  # 需要挂额外数据盘时，在本机自己的 /etc/nixos/hardware-configuration.nix 里加 fileSystems 条目，
  # 或在 /etc/ohmylinux/host.nix 覆盖 profile 时自己声明（查看 nixos/INSTALL.md）。
}
