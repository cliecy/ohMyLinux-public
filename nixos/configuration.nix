{
  lib,
  pkgs,
  username,
  hostName,
  profile,
  ...
}:
let
  # NVIDIA 驱动不支持 Waydroid 的硬件加速（只能软渲染，基本没法用）。机器上只要有 N 卡（nvidia / hybrid）就默认不装，
  # 只有纯 AMD / Intel 显卡才装；从有改成无时，下次 rebuild 会自动卸掉（/var/lib/waydroid 的镜像数据保留）。
  # 要强制开/关，在 /etc/ohmylinux/host.nix 里写 enableWaydroid = true/false;
  enableWaydroid =
    profile.enableWaydroid or (builtins.elem (profile.gpu or "amd") [
      "amd"
      "intel"
    ]);
in
{
  networking.hostName = hostName;
  nixpkgs.config.allowUnfree = true;

  # ── 引导与内核 ──────────────────────────────────────────
  boot.loader = {
    systemd-boot = {
      enable = lib.mkDefault true;
      # 保留 20 代可回滚的启动项。内核 + initrd 相同的各代在 ESP 上共用同一份文件，只有内核或 initrd 变了才多占空间
      # （每份约 50–80M）。ESP 只有 200M–300M 的机器上重建时若报 No space left，把这个数调小即可
      configurationLimit = lib.mkDefault 20;
      editor = false;
    };
    efi.canTouchEfiVariables = lib.mkDefault true;
    timeout = lib.mkDefault 3;
  };

  # 内核与显卡驱动统一由 nixos/modules/gpu.nix 控制；CPU 微码由 hardware-auto.nix 自动适配

  boot.kernel.sysctl = {
    # zram 为主 swap 时积极换出冷页
    "vm.swappiness" = 120;
    # Waydroid / 容器 / KDE 文件监控避免 inotify 耗尽
    "fs.inotify.max_user_instances" = 1024;
  };

  # ── 硬件（固件、I2C；CPU 微码见 hardware-auto.nix，显卡栈见 gpu.nix）──
  hardware.enableRedistributableFirmware = true;
  hardware.i2c.enable = true; # ddcutil 读写 /dev/i2c-*（显示器 DDC/CI）

  # 64GB 内存配 50%（32GB）zstd zram，与原 Ubuntu zram-generator 配置一致
  zramSwap = {
    enable = true;
    algorithm = "zstd";
    memoryPercent = 50;
    memoryMax = 32 * 1024 * 1024 * 1024; # 与 zram-generator 的 min(ram / 2, 32768) 上限一致
  };

  systemd.sleep.settings.Sleep = {
    AllowHibernation = false;
    AllowHybridSleep = false;
    AllowSuspendThenHibernate = false;
  };

  # ── 时区与语言（双系统 UTC + 简中界面 + 日语支持）─────────
  time.timeZone = "Asia/Tokyo";
  time.hardwareClockInLocalTime = false;

  i18n.defaultLocale = "zh_CN.UTF-8";
  i18n.extraLocaleSettings.LANGUAGE = "zh_CN:zh:en_US:en";
  i18n.supportedLocales = [
    "en_US.UTF-8/UTF-8"
    "zh_CN.UTF-8/UTF-8"
    "ja_JP.UTF-8/UTF-8"
  ];

  # ── 网络与远程访问（有线网卡 Wake-on-LAN 统一见 peripherals.nix）──
  networking.networkmanager.enable = true;
  networking.firewall = {
    enable = true;
    # 放行 Tailscale（有自己的 ACL）。Waydroid 的网桥 waydroid0 在启用 Waydroid 时由它的模块自己加进来
    trustedInterfaces = [ "tailscale0" ];
    # ZeroTier 网络里的任何成员都能直连本机，不整体信任，只按端口放行；要多开端口加在这里
    interfaces."zt+".allowedTCPPorts = [ 22 ];
  };

  services.openssh = {
    enable = true;
    settings = {
      PasswordAuthentication = false;
      KbdInteractiveAuthentication = false;
      PermitRootLogin = "no";
    };
  };

  services.tailscale.enable = true;
  services.zerotierone = {
    enable = true;
    # 默认加入自己的网络；别的机器可在 /etc/ohmylinux/host.nix 里用 zerotierNetworks = [ ... ]; 覆盖（[] 即不加入）
    joinNetworks = profile.zerotierNetworks or [ "cf719fd540a19d95" ];
  };

  # ── 音频、蓝牙与基础系统服务 ─────────────────────────────
  security.rtkit.enable = true;
  services.pipewire = {
    enable = true;
    alsa.enable = true;
    alsa.support32Bit = true;
    pulse.enable = true;
    wireplumber.enable = true;
  };

  hardware.bluetooth = {
    enable = true;
    powerOnBoot = true;
  };

  services.power-profiles-daemon.enable = true;
  services.fwupd.enable = true;
  services.udisks2.enable = true;
  services.fstrim.enable = true;

  # 让 ~/.local/bin 在所有图形会话（SDDM / Hyprland / KDE）、systemd 用户服务与终端中都进 PATH
  environment.localBinInPath = true;

  # ── Shell 与用户 ─────────────────────────────────────────
  programs.zsh.enable = true;
  programs.fish.enable = true;

  users.users.${username} = {
    isNormalUser = true;
    uid = 1000;
    # 默认 linger = false：桌面机上最后一个会话结束时 user@1000.service 随之退出，状态最干净。
    # 主要靠 SSH 用、要让 systemd-run --user 任务在全部会话断开后继续跑的机器，
    # 在 /etc/ohmylinux/host.nix 里写 linger = true;（session-switch 会显式停掉 user@ 再切会话，
    # 所以切 Gaming Mode / 桌面时这些后台任务会被一并结束）。
    linger = profile.linger or false;
    shell = pkgs.zsh;
    extraGroups = [
      "wheel"
      "networkmanager"
      "i2c"
      "video"
      "render"
      "input"
      "libvirtd"
      "adbusers"
    ];
  };

  # ── Nix、动态二进制兼容层与虚拟化 ─────────────────────────
  nix.settings = {
    experimental-features = [
      "nix-command"
      "flakes"
    ];
    auto-optimise-store = true;
    trusted-users = [
      "root"
      username
    ];
  };

  nix.gc = {
    automatic = true;
    dates = "weekly";
    options = "--delete-older-than 14d";
  };

  programs.appimage = {
    enable = true;
    binfmt = true;
  };

  # 为 portable-install 安装在 ~/.local/opt/ 下的绿色桌面软件（如 Antigravity）提供通用 FHS 运行环境
  # 原版 steam-run 的 FHS 不含 nss/nspr，Electron 包（Antigravity 等）会报 libnspr4.so 找不到
  environment.systemPackages = [
    (pkgs.steam.override { extraPkgs = p: [ p.nss p.nspr ]; }).run
  ];

  # 供上游直装的原生 AI Agent 二进制（claude / opencode / codex / agy / pi / omp / magpie / pixi）、maa-gpu、uv wheel、bun 等零摩擦直接运行
  programs.nix-ld = {
    enable = true;
    libraries = with pkgs; [
      stdenv.cc.cc
      zlib
      zstd
      openssl
      curl
      expat
      glib
      dbus
      libsecret
      nss
      nspr
      libGL
      vulkan-loader
      libdrm
      alsa-lib
      libxkbcommon
      wayland
      libx11
      libxcb
      libxext
      libxrandr
      libxi
      xz
      bzip2
      icu
      libxml2
      # Magpie 桌面版（Wails）：GTK 3 + WebKitGTK 4.1
      gtk3
      webkitgtk_4_1
      libsoup_3
      pango
      cairo
      gdk-pixbuf
      harfbuzz
      at-spi2-atk
      fontconfig
    ];
  };

  virtualisation.podman = {
    enable = true;
    defaultNetwork.settings.dns_enabled = true;
  };
  virtualisation.libvirtd.enable = true;
  programs.virt-manager.enable = true;

  # 明日方舟 + MAA 所需的安卓容器（首次镜像初始化与 libhoudini 见 ./arknights/install.sh）
  virtualisation.waydroid.enable = enableWaydroid;

  system.stateVersion = "26.05";
}
