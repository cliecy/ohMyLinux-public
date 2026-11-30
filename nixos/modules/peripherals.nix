# 外设与硬件规则：直接复用 mouse-buttons/ 的 keyd 侧键映射，并同步迈从网页驱动与 RAPL 权限规则。
{ pkgs, ... }:
{
  # compx MpandaMouse PRO 侧键映射（配置文件单一真源仍在 mouse-buttons/）
  services.keyd.enable = true;
  environment.etc."keyd/mpanda.conf".source = ../../mouse-buttons/system/etc/keyd/mpanda.conf;
  # 配置文件是手动放进 /etc 的，NixOS 不知道要重启 keyd；内容一变就让 nixos-rebuild switch 重启它
  systemd.services.keyd.restartTriggers = [ ../../mouse-buttons/system/etc/keyd/mpanda.conf ];

  # 鼠标网页驱动与功耗计数器权限（对应原 Ubuntu snapshot/etc/udev/rules.d/）
  services.udev.extraRules = ''
    # 迈从鼠标（无线 1018 / 有线 4031，厂商 ID 3837）放行 hidraw，供 Chrome 打开网页驱动
    SUBSYSTEM=="hidraw", ATTRS{idVendor}=="3837", TAG+="uaccess"

    # 允许普通用户读取 Intel RAPL 能耗计数（btop / 功耗监控）
    SUBSYSTEM=="powercap", KERNEL=="intel-rapl*", RUN+="${pkgs.coreutils}/bin/chmod a+r /sys/%p/energy_uj"

    # 所有物理有线网卡（en* / eth*）自动开启局域网唤醒（Wake-on: g / MagicPacket）
    ACTION=="add", SUBSYSTEM=="net", KERNEL=="en*|eth*", RUN+="${pkgs.ethtool}/bin/ethtool -s %k wol g"
  '';

  # NetworkManager 默认对所有有线网卡开启 MagicPacket 局域网唤醒（64 = magic），避免激活连接时覆盖上面 udev 的 ethtool 设置
  environment.etc."NetworkManager/conf.d/90-wake-on-lan.conf".text = ''
    [connection-wol]
    match-device=type:ethernet
    ethernet.wake-on-lan=64
  '';

  # MediaTek MT7927（Filogic 380）的蓝牙部分（MT6639，本机 USB 0489:e110）：驱动 7.1 起已进主线，
  # 但固件还停在 linux-firmware 的 MR !946 没合并，缺固件时每次开机都加载失败，
  # 失败多了蓝牙的 USB 功能会整个消失（lsusb 里看不到），只有拔电源冷启动才能恢复。
  # 合并进 nixpkgs 的 linux-firmware 后删掉这段。
  hardware.firmware = [
    (pkgs.runCommand "mt7927-bt-firmware"
      {
        src = pkgs.fetchurl {
          url = "https://gitlab.com/jetm/linux-firmware/-/raw/77ad2a92acf2ac3e5ea47432b43d925ff99db909/mediatek/mt7927/BT_RAM_CODE_MT6639_2_1_hdr.bin";
          hash = "sha256-ZpxcmaDFnIXBKF09G4sxkVwtMTQaIkT07dy/1g/7vHY=";
        };
      }
      ''
        install -Dm644 $src $out/lib/firmware/mediatek/mt7927/BT_RAM_CODE_MT6639_2_1_hdr.bin
      ''
    )
  ];

  services.ratbagd.enable = true;
  environment.systemPackages = with pkgs; [
    ethtool
    keyd # services.keyd 只装服务，排查侧键要用 keyd monitor
    piper
    solaar
  ];
}
