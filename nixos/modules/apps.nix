# 软件选择：仓库只放桌面配置真正依赖的少量工具，其余全部来自 ohmylinux.toml。
#   packages.nix      nixpkgs 属性名列表，如 [ "firefox" "kdePackages.kate" ]
#   packages.flatpak  Flathub 应用 ID 列表，非空才启用 Flatpak
# 更复杂的定制写进 /etc/ohmylinux/local.nix（普通 NixOS 模块，flake 会自动导入）。
{
  lib,
  pkgs,
  settings,
  ...
}:
let
  # "kdePackages.kate" → pkgs.kdePackages.kate；拼错时给出明确报错而不是神秘的求值失败
  resolve =
    name:
    lib.attrByPath (lib.splitString "." name) (throw ''
      ohmylinux.toml 的 packages.nix 里有 "${name}"，但 nixpkgs 中没有这个属性。
      到 https://search.nixos.org/packages 搜索正确的属性名。
    '') pkgs;

  # 默认终端如果正好是 nixpkgs 里的包名，就一并装上（用 isDerivation 防护非包属性）
  terminal = settings.desktop.terminal or "";
  terminalPkg = lib.optional (terminal != "" && lib.isDerivation (pkgs.${terminal} or null)) pkgs.${terminal};

  flatpaks = settings.packages.flatpak or [ ];
in
{
  programs.direnv = {
    enable = true;
    nix-direnv.enable = true;
  };

  programs.gnupg.agent = {
    enable = true;
    pinentryPackage = pkgs.pinentry-qt;
  };

  services.flatpak = lib.mkIf (flatpaks != [ ]) {
    enable = true;
    packages = flatpaks;
    update.auto = {
      enable = true;
      onCalendar = "weekly";
    };
  };

  environment.systemPackages =
    (with pkgs; [
      # 本仓库脚本与快捷键用到的命令（Super+Shift+T 开 btop、Super+Shift+G 开 lazygit、zsh 配置里的 fzf / zoxide）
      git
      curl
      wget
      rsync
      unzip
      p7zip
      tree
      btop
      lazygit
      fzf
      zoxide
      python3 # install-user.sh 读 ohmylinux.toml
      pciutils
      usbutils
    ])
    ++ terminalPkg
    ++ map resolve (settings.packages.nix or [ ]);
}
