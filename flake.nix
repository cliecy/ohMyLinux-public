{
  description = "ohMyLinux — Hyprland + KDE Plasma desktop for NixOS (auto hardware & multi-GPU, configured by ohmylinux.toml)";

  inputs = {
    # 锚定稳定发行版（类似跟着一个 Ubuntu 版本走），不追 nixos-unstable。
    # 26.11：Hyprland 0.57.2（只认 Lua 配置 hyprland/config/hypr/hyprland.lua；Ubuntu 26.10 工作站的 0.56 也优先读它）、
    # Plasma 6.8、Mesa 26.3；内核另在 gpu.nix 里指定为 7.3。
    # 换到下一个发行版之前，先用那一版的 Hyprland 检查配置：
    #   nix build --impure --no-link --print-out-paths .#nixosConfigurations.default.pkgs.hyprland
    #   <输出路径>/bin/Hyprland --verify-config -c ~/.config/hypr/hyprland.lua
    nixpkgs.url = "github:NixOS/nixpkgs/nixos-26.11";

    # Chaotic-Nyx：只在 features.gaming = true 时用它的 proton-cachyos（内核一律用 nixpkgs 自带的）
    chaotic.url = "github:chaotic-cx/nyx/nyxpkgs-unstable";

    # 声明式管理 Flatpak 应用（ohmylinux.toml 的 packages.flatpak）
    nix-flatpak.url = "github:gmodena/nix-flatpak/?ref=v0.7.0";

    # 微信输入法 Fcitx5 适配层（WeTypeX，input.wetype = true 时才装）：跟随系统 nixpkgs 以匹配 Fcitx5 插件 ABI；
    # 原版运行时首次使用前由 fcitx5-wetypex-setup 下载到用户目录
    wetypex = {
      url = "github:panxuc/fcitx5-wetypex";
      inputs.nixpkgs.follows = "nixpkgs";
    };
  };

  outputs =
    {
      self,
      nixpkgs,
      chaotic,
      nix-flatpak,
      ...
    }@inputs:
    let
      system = "x86_64-linux";
      # host.nix 缺失时的回退值（纯评估 / CI 用，不代表任何真实机器）
      baseProfile = {
        username = "user";
        hostName = "workstation";
        cpuVendor = "intel";
        gpu = "amd"; # "amd" | "nvidia" | "intel" | "hybrid"
        linger = false;
      };

      # --impure 模式下自动读取本机的 /etc/ohmylinux/host.nix 与 /etc/nixos/hardware-configuration.nix；
      # 纯评估模式（如 nix flake show）下自动回退为安全占位，不报错。
      isImpure = builtins ? currentSystem;
      hasAbsPath = s: nixpkgs.lib.hasPrefix "/" s && builtins.pathExists s;

      envHostNix = builtins.getEnv "OHMYLINUX_HOST_NIX";
      hostNixStr = if envHostNix != "" then envHostNix else "/etc/ohmylinux/host.nix";
      localHostCfg = if isImpure && hasAbsPath hostNixStr then import (/. + hostNixStr) else { };

      mergedBase = baseProfile // localHostCfg;

      envHwNix = builtins.getEnv "OHMYLINUX_HW_NIX";
      hwCandidateStr =
        if envHwNix != "" then
          envHwNix
        else if mergedBase ? hardwareConfigPath then
          toString mergedBase.hardwareConfigPath
        else
          "/etc/nixos/hardware-configuration.nix";

      hasRealHwConfig = isImpure && hasAbsPath hwCandidateStr;
      hwModule =
        if hasRealHwConfig then
          import (/. + hwCandidateStr)
        else
          (
            { lib, ... }:
            {
              fileSystems."/" = lib.mkDefault {
                device = "/dev/disk/by-label/nixos";
                fsType = "ext4";
              };
            }
          );

      # 用户配置 ohmylinux.toml（不进 Git，所以用 --impure 按绝对路径读）：缺省键取仓库里 ohmylinux.example.toml 的默认值
      envConfig = builtins.getEnv "OHMYLINUX_CONFIG";
      configStr =
        if envConfig != "" then envConfig else toString (mergedBase.configPath or "/etc/ohmylinux/ohmylinux.toml");
      userConfig =
        if isImpure && hasAbsPath configStr then
          builtins.fromTOML (builtins.readFile (/. + configStr))
        else
          { };
      settings = nixpkgs.lib.recursiveUpdate (builtins.fromTOML (builtins.readFile ./ohmylinux.example.toml)) userConfig;

      # 进一步的 NixOS 定制：/etc/ohmylinux/local.nix 是普通 NixOS 模块，存在就导入（不进 Git）；
      # --root /mnt 安装时可通过 OHMYLINUX_LOCAL_NIX 指定目标路径，避免误读宿主机配置
      envLocalNix = builtins.getEnv "OHMYLINUX_LOCAL_NIX";
      localNixStr = if envLocalNix != "" then envLocalNix else "/etc/ohmylinux/local.nix";
      localModule =
        if isImpure && hasAbsPath localNixStr then [ (/. + localNixStr) ] else [ ];

      pkgs = import nixpkgs {
        inherit system;
        config.allowUnfree = true;
      };

      mkSystem =
        {
          hostName ? null,
          profileOverride ? { },
        }:
        let
          effectiveProfile = mergedBase // profileOverride;
          effectiveUser = effectiveProfile.username or "user";
          effectiveHost =
            if hostName != null then hostName else (effectiveProfile.hostName or "workstation");
        in
        nixpkgs.lib.nixosSystem {
          inherit system;
          specialArgs = {
            inherit
              inputs
              settings
              hwModule
              hasRealHwConfig
              ;
            username = effectiveUser;
            hostName = effectiveHost;
            profile = effectiveProfile;
          };
          modules =
            nixpkgs.lib.optionals (settings.features.gaming or false) [
              chaotic.nixosModules.default
            ]
            ++ [
              nix-flatpak.nixosModules.nix-flatpak

              ./nixos/modules/hardware-auto.nix
              ./nixos/configuration.nix
              ./nixos/modules/gpu.nix
              ./nixos/modules/desktop.nix
              ./nixos/modules/gaming-and-sessions.nix
              ./nixos/modules/peripherals.nix
              ./nixos/modules/apps.nix
            ]
            ++ localModule;
        };
    in
    {
      nixosConfigurations = {
        # 通用默认入口：任何电脑跑 `./bootstrap.sh` 或 `ohmylinux-rebuild` 均直接构建此 target
        default = mkSystem { };
      };

      devShells.${system} = {
        default = pkgs.mkShell {
          packages = with pkgs; [
            nixfmt
            nixd
            statix
            shellcheck
            python3
          ];
        };
      };

      formatter.${system} = pkgs.nixfmt;
    };
}
