# Hyprland + KDE Plasma 6 双桌面共存（系统层支持）。
# 用户级配置继续由 ./hyprland/install.sh 软链接回仓库（改 ~/.config/hypr 即改仓库）。
{
  lib,
  pkgs,
  inputs,
  ...
}:
let
  # 供 hypr-*-panel（GTK3 + GtkLayerShell 弹出面板）使用的独立 Python 运行时，
  # 避免把 GI_TYPELIB_PATH 污染到全局环境影响 GTK4 / KDE 应用。
  hyprpanelPython =
    let
      py = pkgs.python3.withPackages (ps: [
        ps.pygobject3
        ps.pycairo
      ]);
      typelibPath = lib.makeSearchPath "lib/girepository-1.0" [
        pkgs.glib.out
        pkgs.gobject-introspection
        pkgs.gdk-pixbuf
        pkgs.pango.out
        pkgs.atk
        pkgs.harfbuzz
        pkgs.gtk3
        pkgs.gtk-layer-shell
      ];
      libPath = lib.makeLibraryPath [
        pkgs.gtk3
        pkgs.gtk-layer-shell
      ];
    in
    pkgs.writeShellScript "hyprpanel-python" ''
      export _HYPRPANEL_WRAPPED=1
      export _HYPRPANEL_ORIG_LD="''${LD_LIBRARY_PATH-__UNSET__}"
      export GI_TYPELIB_PATH="${typelibPath}''${GI_TYPELIB_PATH:+:$GI_TYPELIB_PATH}"
      export LD_LIBRARY_PATH="${libPath}''${LD_LIBRARY_PATH:+:$LD_LIBRARY_PATH}"
      exec "${py}/bin/python3" "$@"
    '';

  # conf/env.lua 里设的是 XDG_CURRENT_DESKTOP=Hyprland:KDE，因此用 HYPRLAND_INSTANCE_SIGNATURE 判断是否在 Hyprland 会话中
  onlyInHyprland = {
    unitConfig.ConditionEnvironment = "HYPRLAND_INSTANCE_SIGNATURE";
  };
in
{
  # ── 登录管理器（SDDM Wayland）与 KDE Plasma 6 ─────────────
  # 注意：不要在 services.displayManager 里设 defaultSession 或 autoLogin，
  # 否则 NixOS 写进 /etc/sddm.conf 的 [Autologin] 会盖掉 session-switch 的
  # /etc/sddm.conf.d/zz-ohmylinux-oneshot.conf（SDDM 中 /etc/sddm.conf 优先级最高）。
  services.displayManager.sddm = {
    enable = true;
    wayland.enable = true;
  };

  environment.etc."sddm.conf.d/10-ohmylinux-defaults.conf".text = ''
    [Theme]
    CursorTheme=breeze_cursors
    CursorSize=30
  '';

  services.desktopManager.plasma6.enable = true;
  security.pam.services.sddm.enableKwallet = true;
  programs.kdeconnect.enable = true;
  programs.partition-manager.enable = true;

  # ── Hyprland（不用 UWSM：所有伴生进程由 conf/autostart.lua 启动并随 Hyprland 退出）──
  programs.hyprland = {
    enable = true;
    xwayland.enable = true;
    withUWSM = false;
  };
  # NixOS 下必须显式声明 hyprlock 的 PAM 服务，否则锁屏后无法验证密码解锁
  security.pam.services.hyprlock = { };

  programs.dconf.enable = true;
  security.polkit.enable = true;
  services.gvfs.enable = true;

  # 两个桌面统一用 KWallet 管理密码，SSH Agent 用 gcr-ssh-agent（与 conf/env.lua 中 SSH_AUTH_SOCK 一致）
  services.gnome.gnome-keyring.enable = lib.mkForce false;
  services.gnome.gcr-ssh-agent.enable = true;
  programs.ssh.startAgent = false;

  # 暴露 /run/current-system/sw/libexec/{hyprpolkitagent,pam_kwallet_init,kdeconnectd}
  environment.pathsToLink = [
    "/libexec"
    "/share/xdg-desktop-portal"
    "/share/applications"
  ];

  environment.etc."ohmylinux/hyprpanel-python".source = hyprpanelPython;

  # swayosd 音量 / 亮度按键后端服务
  services.udev.packages = [ pkgs.swayosd ];
  systemd.packages = [ pkgs.swayosd ];
  systemd.services.swayosd-libinput-backend.wantedBy = [ "graphical.target" ];

  # 即使尚未运行 ./hyprland/install.sh 做 mask，也阻止 Hyprland 组件在 KDE 会话里自启
  systemd.user.services = {
    waybar = onlyInHyprland;
    swaync = onlyInHyprland;
    mako = onlyInHyprland;
    hypridle = onlyInHyprland;
    hyprpaper = onlyInHyprland;
    hyprpolkitagent = onlyInHyprland;
    hyprsunset = onlyInHyprland;
  };

  environment.sessionVariables = {
    NIXOS_OZONE_WL = "1";
  };

  # ── 输入法：fcitx5（微信输入法 WeTypeX + 雾凇拼音 rime-ice + 万象语法模型 + 中文拼音 + 日语 Mozc）──
  i18n.inputMethod = {
    enable = true;
    type = "fcitx5";
    fcitx5 = {
      waylandFrontend = true;
      ignoreUserConfig = false;
      addons = with pkgs; [
        inputs.wetypex.packages.${pkgs.stdenv.hostPlatform.system}.fcitx5-wetypex
        (fcitx5-rime.override {
          librime = pkgs.librime.override {
            plugins = [
              pkgs.librime-lua
              pkgs.librime-octagram
            ];
          };
          rimeDataPkgs = [
            pkgs.rime-ice
            pkgs.rime-data
          ];
        })
        qt6Packages.fcitx5-chinese-addons
        fcitx5-mozc
        fcitx5-gtk
        kdePackages.fcitx5-qt
      ];
    };
  };

  # ── 字体（对齐 waybar / hyprpanel / alacritty / ghostty / Steam）──
  fonts = {
    enableDefaultPackages = false; # 避开 VF 版 noto-fonts-cjk，保证 Steam FHS 内正常显示中文
    packages = with pkgs; [
      noto-fonts
      noto-fonts-cjk-sans-static
      noto-fonts-cjk-serif-static
      noto-fonts-color-emoji
      sarasa-gothic
      wqy_zenhei
      arphic-ukai # fonts-arphic-ukai / uming（Ubuntu 工作站同款楷体 / 明体）
      arphic-uming
      dejavu_fonts
      jetbrains-mono
      nerd-fonts.jetbrains-mono
      nerd-fonts._0xproto # alacritty / ghostty 默认字体
      font-awesome # waybar 与 hypr-*-panel 图标字体（nixpkgs 现为 Font Awesome 7，CSS 里 6/7 两个名字都写）
    ];
    fontconfig.defaultFonts = {
      sansSerif = [
        "Noto Sans CJK SC"
        "Noto Sans CJK JP"
        "Noto Sans"
      ];
      serif = [
        "Noto Serif CJK SC"
        "Noto Serif CJK JP"
        "Noto Serif"
      ];
      monospace = [
        "0xProto Nerd Font"
        "JetBrainsMono Nerd Font"
        "Sarasa Mono SC"
      ];
    };
  };

  # ── Hyprland 与 KDE 共用桌面工具包 ─────────────────────────
  environment.systemPackages = with pkgs; [
    waybar
    swaynotificationcenter
    fuzzel
    wofi
    swayosd
    swaybg
    swappy
    hypridle
    hyprlock
    hyprsunset
    hyprpicker
    hyprpolkitagent
    grim
    slurp
    wl-clipboard
    cliphist
    nwg-displays
    jq
    socat
    libnotify
    ddcutil
    pavucontrol
    pulsemixer
    wireplumber # wpctl（控制中心音量调节）
    pulseaudio # pactl（hypr-audio-output 声卡路由切换）
    playerctl
    networkmanagerapplet
    blueman
    xdpyinfo
    xdg-user-dirs

    alacritty
    ghostty

    kdePackages.qttools # qdbus / qdbus6
    kdePackages.kwallet
    kdePackages.kwallet-pam
    kdePackages.kwalletmanager
    kdePackages.gwenview
    kdePackages.dolphin
    kdePackages.ark
    kdePackages.okular

    # ── 与 Ubuntu 工作站 kubuntu-desktop 自带的 KDE 应用对齐 ──
    kdePackages.kcalc
    kdePackages.kcharselect
    kdePackages.ksystemlog
    kdePackages.kjournald
    kdePackages.skanpage
    kdePackages.kmahjongg
    kdePackages.kmines
    kdePackages.kpat
    kdePackages.ksudoku
    haruna
    remmina
    vim
  ];
}
