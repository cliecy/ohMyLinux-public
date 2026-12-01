# 外设与硬件规则，全部按 ohmylinux.toml 的 [features] 开关。
{
  lib,
  pkgs,
  settings,
  ...
}:
let
  f = settings.features;
in
{
  # 允许管理员组（wheel）读取 Intel RAPL 能耗计数（btop 功耗监控），避免对所有非特权/沙盒账户开放（CVE-2020-8694）
  services.udev.extraRules = ''
    ACTION=="add|change", SUBSYSTEM=="powercap", KERNEL=="intel-rapl*", TEST=="energy_uj", RUN+="${pkgs.coreutils}/bin/chgrp wheel /sys%p/energy_uj", RUN+="${pkgs.coreutils}/bin/chmod 0440 /sys%p/energy_uj"
  ''
  + lib.optionalString f.wake_on_lan ''
    # 所有物理有线网卡（en* / eth*）自动开启局域网唤醒（Wake-on: g / MagicPacket）
    ACTION=="add", SUBSYSTEM=="net", KERNEL=="en*|eth*", RUN+="${pkgs.ethtool}/bin/ethtool -s %k wol g"
  '';

  # features.mouse_buttons：只启用 keyd 服务；具体映射由 mouse-buttons/install.sh 按当前接着的鼠标
  # 写进 /etc/keyd/ohmylinux-side-buttons.conf（bootstrap.sh 会自动调用，换鼠标后重跑）
  services.keyd.enable = f.mouse_buttons;

  # features.wake_on_lan：NetworkManager 激活连接时别把上面 udev 设的 WoL 关掉（64 = magic）
  environment.etc."NetworkManager/conf.d/90-wake-on-lan.conf" = lib.mkIf f.wake_on_lan {
    text = ''
      [connection-wol]
      match-device=type:ethernet
      ethernet.wake-on-lan=64
    '';
  };

  environment.systemPackages = lib.optionals f.mouse_buttons [ pkgs.keyd ] ++ lib.optionals f.wake_on_lan [ pkgs.ethtool ];
}
