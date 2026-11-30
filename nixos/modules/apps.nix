# 日常桌面应用、科研/开发工具链与声明式 Flatpak。
{
  lib,
  pkgs,
  profile,
  aiClients,
  nipaplay,
  douyin,
  qq,
  desktopTools,
  ...
}:
let
  enableExtra = profile.enableExtraApps or true;
in
{
  programs.direnv = {
    enable = true;
    nix-direnv.enable = true;
  };

  # gnupg（Ubuntu apt）：gpg + gpg-agent，KDE 下用 Qt 版 pinentry 弹密码框
  programs.gnupg.agent = {
    enable = true;
    pinentryPackage = pkgs.pinentry-qt;
  };

  services.flatpak = lib.mkIf enableExtra {
    enable = true;
    packages = [
      "com.vysp3r.ProtonPlus"
      "io.missioncenter.MissionCenter"
      "it.mijorus.gearlever"
      # nixpkgs 的 zotero 依赖已停止维护、被标为不安全的 Firefox ESR 140，会让整个系统求值失败；改走 Flathub 官方包
      "org.zotero.Zotero"
      # 与 Ubuntu 工作站 snapshot/packages/flatpak.txt 对齐
      "com.slack.Slack"
      "io.github.ryubing.Ryujinx"
    ];
    update.auto = {
      enable = true;
      onCalendar = "weekly";
    };
  };

  environment.systemPackages =
    (with pkgs; [
      bubblewrap # Codex Linux 沙箱使用 bwrap
      # ── 核心浏览器与开发工具（--core 模式亦保留）──
      google-chrome
      firefox
      vscode-fhs
      neovim
      git
      git-lfs
      gh
      lazygit
      ripgrep
      fd
      fzf
      zoxide
      yazi
      zellij
      typst
      shellcheck
      nixfmt
      nixd
      statix
      tree
      wget
      curl
      rsync

      # ── C/C++ 构建工具链（对应 Ubuntu build-essential / clang / cmake / ninja-build）──
      (lib.hiPrio gcc) # gcc 与 clang 都提供 cc / c++，默认指向 gcc，与 Ubuntu 一致
      gnumake
      clang
      cmake
      ninja

      # ── 语言与轻量运行时 ──
      python3
      uv
      bun
      nodejs
      rustup
      go
      gopls # Ubuntu 上是 go install 装在 ~/go/bin
      dotnet-sdk_10 # 对应 Ubuntu dotnet-sdk-10.0
      distrobox

      # ── 系统监控与外设/安卓辅助 ──
      btop
      htop
      fastfetch
      pciutils
      usbutils
      nvme-cli
      iotop
      efibootmgr
      btrfs-progs
      xfsprogs
      xdelta
      smartmontools
      stress-ng
      memtester
      p7zip
      unrar
      unzip
      bc
      lzip
      android-tools
    ])
    # 注意：不受系统包管理器控制的用户态软件（claude / opencode / codex 等高频 CLI 及 ~/.local/opt 绿色包）
    # 严禁走滞后的 nixpkgs，统一由 `./user-apps/install.sh`（配合 portable-install 与 user-apps-up）管理。
    ++ lib.optionals enableExtra (
      with pkgs;
      [
        # ── 扩展桌面应用（./bootstrap.sh 默认全装，--core 跳过）──
        aiClients.chatgpt
        aiClients.claude-desktop
        lmstudio
        thunderbird
        qq # nixos/pkgs/qq.nix：修复 26.05 自带版本下载 404
        desktopTools.wechat
        desktopTools.qoder
        desktopTools.kazumi
        desktopTools.flutter
        desktopTools.dart
        telegram-desktop
        discord
        zoom-us
        zed-editor
        termius
        obsidian
        pandoc
        libreoffice-qt
        vlc
        mpv
        # kazumi：nixpkgs 没有，由 arch-nv distrobox 的 kazumi-bin 提供（user-apps/arch-packages.txt）
        nipaplay
        douyin # nixos/pkgs/douyin：抖音 deb 换用 nixpkgs electron 运行并加固（对齐 Ubuntu 的 com.douyin.otohime）

        # ── 与 Ubuntu 工作站 apt-manual / snap 清单对齐 ──
        microsoft-edge
        element-desktop
        krita
        heroic
        bazaar # Flathub 应用商店前端
        seahorse
        jre # default-jre
        # texlive-latex-extra / science / xetex / fonts-recommended / bibtex-extra + latexmk + biber
        (texliveMedium.withPackages (
          ps: with ps; [
            collection-latexextra
            collection-mathscience
            collection-xetex
            collection-fontsrecommended
            collection-bibtexextra
            latexmk
            biber
          ]
        ))
      ]
    );
}
