{
  config,
  lib,
  pkgs,
  username,
  hostName,
  profile,
  settings,
  ...
}:
let
  f = settings.features;
  zerotierNetworks = f.zerotier_networks or [ ];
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
    # 容器 / KDE 文件监控避免 inotify 耗尽
    "fs.inotify.max_user_instances" = 1024;
  };

  # ── 硬件（固件、I2C；CPU 微码见 hardware-auto.nix，显卡栈见 gpu.nix）──
  hardware.enableRedistributableFirmware = true;
  hardware.i2c.enable = true; # ddcutil 读写 /dev/i2c-*（显示器 DDC/CI）

  # 内存的 50%（最多 32GB）做 zstd zram，与 Kubuntu 侧 templates/etc/systemd/zram-generator.conf 一致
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

  # ── 时区与语言（ohmylinux.toml 的 [system]）─────────────
  time.timeZone = settings.system.timezone;
  time.hardwareClockInLocalTime = false;

  i18n.defaultLocale = settings.system.locale;
  i18n.supportedLocales = map (l: "${l}/UTF-8") (
    lib.unique ([ settings.system.locale ] ++ (settings.system.extra_locales or [ ]))
  );

  # ── 网络与远程访问（有线网卡 Wake-on-LAN 见 peripherals.nix）──
  networking.networkmanager.enable = true;
  networking.firewall = {
    enable = true;
    # 放行 Tailscale（有自己的 ACL）
    trustedInterfaces = lib.optional f.tailscale "tailscale0";
    # ZeroTier 网络里的任何成员都能直连本机，不整体信任，只按端口放行
    interfaces."zt+".allowedTCPPorts = lib.optional (zerotierNetworks != [ ] && f.ssh_server) 22;
  };

  services.openssh = {
    enable = f.ssh_server;
    # 默认允许局域网访问；若只想通过 Tailscale / ZeroTier 连入，可在 /etc/ohmylinux/local.nix 中设 openFirewall = false
    openFirewall = lib.mkDefault true;
    settings = {
      PasswordAuthentication = false;
      KbdInteractiveAuthentication = false;
      PermitRootLogin = "no";
    };
  };

  services.tailscale = {
    enable = f.tailscale;
    openFirewall = f.tailscale;
  };
  services.zerotierone = lib.mkIf (zerotierNetworks != [ ]) {
    enable = true;
    joinNetworks = zerotierNetworks;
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
    # 默认 linger = false：桌面机上最后一个会话结束时 user@<uid>.service 随之退出，状态最干净。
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
    ]
    ++ lib.optional f.virtualisation "libvirtd";
  };

  # ── Nix、动态二进制兼容层与虚拟化 ─────────────────────────
  nix.settings = {
    experimental-features = [
      "nix-command"
      "flakes"
    ];
    auto-optimise-store = true;
    # 不把普通用户放进 trusted-users（等价于免密 root）；日常重建统一走 sudo nixos-rebuild
    trusted-users = [ "root" ];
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

  # 为 portable-install 安装在 ~/.local/opt/ 下的绿色桌面软件提供通用 FHS 运行环境
  # 原版 steam-run 的 FHS 不含 nss/nspr，Electron 包（Antigravity 等）会报 libnspr4.so 找不到；
  # 26.11 的 Steam 又把 GTK3、atk/at-spi（at-spi2-core）、libXcomposite、libXtst 从 FHS 里删了，
  # Electron 启动报 libatk-1.0.so.0 找不到，一并补回
  environment.systemPackages = [
    (pkgs.steam.override {
      extraPkgs = p: [
        p.nss
        p.nspr
        p.at-spi2-core
        p.gtk3
        p.libxcomposite
        p.libxtst
      ];
    }).run
  ]
  ++ lib.optional f.virtualisation pkgs.distrobox;

  # 让上游直装的预编译二进制（官方 curl | sh 安装的 CLI、pip/uv wheel 等）在 NixOS 上直接运行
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
      fontconfig
      # PySide6 / Qt 的 wheel：QtGui 要 freetype，QtNetwork 要 brotli 和 gssapi（krb5），
      # xcb 平台插件（XWayland 下）要 xcb-util 系列
      freetype
      brotli
      krb5
      libxcb-cursor
      libxcb-wm
      libxcb-image
      libxcb-keysyms
      libxcb-render-util
      libxcb-util
    ];
  };

  # python-build-standalone（uv 管理的 Python 等）这类自带 OpenSSL 的预编译程序
  # 默认只认 /etc/ssl/cert.pem 或按哈希命名的 /etc/ssl/certs，NixOS 两样都没有，HTTPS 一律证书校验失败
  environment.etc."ssl/cert.pem".source = config.security.pki.caBundle;

  # ── 可选：features.virtualisation ─────────────────────────
  virtualisation.podman = lib.mkIf f.virtualisation {
    enable = true;
    defaultNetwork.settings.dns_enabled = true;
  };
  virtualisation.libvirtd.enable = f.virtualisation;
  programs.virt-manager.enable = f.virtualisation;

  system.stateVersion = "26.05";
}
