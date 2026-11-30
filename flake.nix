{
  description = "ohMyLinux (NixOS branch) — Hyprland + KDE Plasma + Steam Gaming Mode (auto hardware & multi-GPU)";

  inputs = {
    # 锚定稳定发行版（类似跟着一个 Ubuntu 版本走），不追 nixos-unstable。
    # 26.11：Hyprland 0.57.2（只认 Lua 配置 hyprland/config/hypr/hyprland.lua；Ubuntu 26.10 工作站的 0.56 也优先读它）、
    # Plasma 6.8、Mesa 26.3；内核另在 gpu.nix 里指定为 7.3。
    # 换到下一个发行版之前，先用那一版的 Hyprland 检查配置：
    #   nix build --impure --no-link --print-out-paths .#nixosConfigurations.default.pkgs.hyprland
    #   <输出路径>/bin/Hyprland --verify-config -c ~/.config/hypr/hyprland.lua
    nixpkgs.url = "github:NixOS/nixpkgs/nixos-26.11";

    # Chaotic-Nyx：只用它的 proton-cachyos（内核一律用 nixpkgs 自带的，不用 CachyOS 内核）
    chaotic.url = "github:chaotic-cx/nyx/nyxpkgs-unstable";

    # 声明式管理 Flatpak 应用
    nix-flatpak.url = "github:gmodena/nix-flatpak/?ref=v0.7.0";

    # 微信输入法 Fcitx5 适配层（WeTypeX）：跟随系统 nixpkgs 以匹配 Fcitx5 插件 ABI；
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
      baseProfile = import ./nixos/profile.nix;

      # --impure 模式下自动读取本机的 /etc/ohmylinux/host.nix 与 /etc/nixos/hardware-configuration.nix；
      # 纯评估模式（如 nix flake show）下自动回退为安全占位，不报错。
      isImpure = builtins ? currentSystem;

      envHostNix = builtins.getEnv "OHMYLINUX_HOST_NIX";
      hostNixStr = if envHostNix != "" then envHostNix else "/etc/ohmylinux/host.nix";
      localHostCfg = if isImpure && builtins.pathExists hostNixStr then import (/. + hostNixStr) else { };

      mergedBase = baseProfile // localHostCfg;

      envHwNix = builtins.getEnv "OHMYLINUX_HW_NIX";
      hwCandidateStr =
        if envHwNix != "" then
          envHwNix
        else if mergedBase ? hardwareConfigPath then
          toString mergedBase.hardwareConfigPath
        else
          "/etc/nixos/hardware-configuration.nix";

      hasRealHwConfig = isImpure && builtins.pathExists hwCandidateStr;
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

      pkgs = import nixpkgs {
        inherit system;
        config.allowUnfree = true;
      };

      aiClients = import ./nixos/pkgs/ai-desktop.nix { inherit pkgs; };
      nipaplay = pkgs.callPackage ./nixos/pkgs/nipaplay.nix { };
      douyin = pkgs.callPackage ./nixos/pkgs/douyin { };
      qq = import ./nixos/pkgs/qq.nix { inherit pkgs; };
      desktopTools = import ./nixos/pkgs/desktop-tools.nix { inherit pkgs; };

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
              aiClients
              nipaplay
              douyin
              qq
              desktopTools
              hwModule
              hasRealHwConfig
              ;
            username = effectiveUser;
            hostName = effectiveHost;
            profile = effectiveProfile;
          };
          modules = [
            chaotic.nixosModules.default
            nix-flatpak.nixosModules.nix-flatpak

            ./nixos/modules/hardware-auto.nix
            ./nixos/configuration.nix
            ./nixos/modules/gpu.nix
            ./nixos/modules/desktop.nix
            ./nixos/modules/gaming-and-sessions.nix
            ./nixos/modules/peripherals.nix
            ./nixos/modules/apps.nix
          ];
        };
    in
    {
      nixosConfigurations = {
        # 通用默认入口：任何电脑跑 `./bootstrap.sh` 或 `ohmylinux-rebuild` 均直接构建此 target
        default = mkSystem { };
      };

      packages.${system} = {
        inherit (aiClients) chatgpt claude-desktop;
        inherit nipaplay qq;
        inherit (desktopTools) wechat qoder kazumi flutter dart;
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

        # 供 ./arknights/build-maacore-gpu.sh 编译带 WebGPU (Vulkan) 后端的 MaaCore 使用
        maacore = pkgs.mkShell {
          packages = with pkgs; [
            cmake
            ninja
            pkg-config
            python3
            git
            gh
            vulkan-headers
            vulkan-loader
          ];
          shellHook = ''
            export LD_LIBRARY_PATH="${
              nixpkgs.lib.makeLibraryPath (
                with pkgs;
                [
                  stdenv.cc.cc
                  zlib
                  vulkan-loader
                ]
              )
            }''${LD_LIBRARY_PATH:+:$LD_LIBRARY_PATH}"
          '';
        };
      };

      formatter.${system} = pkgs.nixfmt;
    };
}
