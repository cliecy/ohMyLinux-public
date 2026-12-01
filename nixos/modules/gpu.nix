# 多硬件显卡自适应与切换模块（支持 "amd" | "nvidia" | "intel" | "hybrid"）。
# 同步负责：内核选择、驱动与微架构加速库、Hyprland 显卡环境变量（/etc/ohmylinux/hypr-gpu.lua）、
# 以及日常免脏工作区的 `ohmylinux-rebuild` / `ohmylinux-gpu` 命令。
{
  config,
  lib,
  pkgs,
  profile,
  settings,
  username,
  ...
}:
let
  gpu = profile.gpu or "amd";
  cpuVendor = profile.cpuVendor or "intel";
  isAmd = gpu == "amd";
  isNvidia = gpu == "nvidia";
  isIntel = gpu == "intel";
  isHybrid = gpu == "hybrid";
  hasNvidia = isNvidia || isHybrid;
  hasIntelIgpu = isIntel || (isHybrid && cpuVendor != "amd");

  # 仅在纯 NVIDIA 独显直连时注入全局 GLX/VA-API 变量；
  # AMD / Intel 核显以及核显+独显混合笔记本（hybrid）均保持空文件，防止 Wayland 合成器黑屏。
  # 由 hyprland/config/hypr/conf/env.lua 经 ~/.local/state/hypr/gpu.lua 读入（Hyprland Lua 配置）
  hyprGpuLua =
    if isNvidia then
      pkgs.writeText "hypr-gpu-nvidia.lua" ''
        -- Managed by nixos/modules/gpu.nix (gpu = "nvidia")
        hl.env("LIBVA_DRIVER_NAME", "nvidia")
        hl.env("__GLX_VENDOR_LIBRARY_NAME", "nvidia")
        hl.env("NVD_BACKEND", "direct")
      ''
    else
      pkgs.writeText "hypr-gpu-${gpu}.lua" ''
        -- Managed by nixos/modules/gpu.nix (gpu = "${gpu}")
      '';

  # 仓库位置由 bootstrap.sh 写进 host.nix（repoPath），可以克隆在任何目录
  repoPath = profile.repoPath or "/home/${username}/ohMyLinux";

  rebuildCli = pkgs.writeShellScriptBin "ohmylinux-rebuild" ''
    set -euo pipefail
    REPO=${lib.escapeShellArg repoPath}
    action="''${1:-switch}"
    shift || true
    exec sudo nixos-rebuild "$action" --impure --flake "$REPO#default" "$@"
  '';

  # Wayland 双显卡混合笔记本按需独显启动器（无需填写 X11 PCI BusID，不触发 NixOS prime 断言）
  nvidiaOffloadCli = pkgs.writeShellScriptBin "nvidia-offload" ''
    export __NV_PRIME_RENDER_OFFLOAD=1
    export __NV_PRIME_RENDER_OFFLOAD_PROVIDER=NVIDIA-G0
    export __GLX_VENDOR_LIBRARY_NAME=nvidia
    export __VK_LAYER_NV_optimus=NVIDIA_only
    exec "$@"
  '';

  gpuSwitchCli = pkgs.writeShellScriptBin "ohmylinux-gpu" ''
    set -euo pipefail
    REPO=${lib.escapeShellArg repoPath}
    HOST_FILE="/etc/ohmylinux/host.nix"

    usage() {
      cat <<'EOF'
    用法：
      ohmylinux-gpu [status]                          查看当前显卡档位与驱动状态
      ohmylinux-gpu amd|nvidia|intel|hybrid [--switch] 切换显卡档位（默认 nixos-rebuild boot，下次重启生效）
    EOF
    }

    status() {
      echo "生效档位 (/etc/ohmylinux/gpu-vendor): $(cat /etc/ohmylinux/gpu-vendor 2>/dev/null || echo unknown)"
      if [[ -f "$HOST_FILE" ]]; then
        echo "本机配置 ($HOST_FILE):        $(sed -nE 's/^[[:space:]]*gpu[[:space:]]*=[[:space:]]*"([^"]+)".*/\1/p' "$HOST_FILE")"
      fi
      echo "当前内核: $(uname -r)"
      echo "PCI 显卡:"
      ${pkgs.pciutils}/bin/lspci | grep -iE 'VGA|3D|Display' | sed 's/^/  /' || true
    }

    case "''${1:-status}" in
      status)
        status
        ;;
      amd|nvidia|intel|hybrid)
        target="$1"
        action="boot"
        [[ "''${2:-}" == "--switch" ]] && action="switch"
        if [[ ! -f "$HOST_FILE" ]]; then
          echo "没有 $HOST_FILE，请先在仓库里运行 ./bootstrap.sh" >&2
          exit 1
        fi
        backup="$(mktemp)"
        trap 'rm -f "$backup"' EXIT
        cp -p "$HOST_FILE" "$backup"
        sudo sed -i -E "s/^([[:space:]]*gpu[[:space:]]*=[[:space:]]*\")[^\"]+(\";)/\1$target\2/" "$HOST_FILE"
        if ! grep -qE "^[[:space:]]*gpu[[:space:]]*=[[:space:]]*\"$target\";" "$HOST_FILE"; then
          sudo cp "$backup" "$HOST_FILE"
          echo "错误：$HOST_FILE 中未找到 gpu = \"...\"; 字段，已回滚。" >&2
          exit 1
        fi
        echo "==> 已更新本机 $HOST_FILE: gpu = \"$target\"（Git 工作区保持干净）"
        echo "==> 执行 sudo nixos-rebuild $action --impure --flake $REPO#default"
        if ! sudo nixos-rebuild "$action" --impure --flake "$REPO#default"; then
          echo "==> nixos-rebuild 失败，回滚 $HOST_FILE" >&2
          sudo cp "$backup" "$HOST_FILE"
          exit 1
        fi
        if [[ "$action" == "boot" ]]; then
          echo "==> 已写入下次启动项。关机换卡或 reboot 后生效。"
        fi
        ;;
      -h|--help|help)
        usage
        ;;
      *)
        usage >&2
        exit 2
        ;;
    esac
  '';
in
{
  assertions = [
    {
      assertion = isAmd || isNvidia || isIntel || isHybrid;
      message = ''gpu 档位必须是 "amd"、"nvidia"、"intel" 或 "hybrid"（当前为 "${gpu}"）。'';
    }
  ];

  # ── 公共图形基础 ─────────────────────────────────────────
  hardware.graphics = {
    enable = true;
    enable32Bit = true; # Steam / Proton 必需
    extraPackages =
      lib.optionals hasNvidia [ pkgs.nvidia-vaapi-driver ]
      ++ lib.optionals hasIntelIgpu [
        pkgs.intel-media-driver
        pkgs.vpl-gpu-rt
      ];
  };

  environment.etc."ohmylinux/gpu-vendor".text = "${gpu}\n";
  environment.etc."ohmylinux/hypr-gpu.lua".source = hyprGpuLua;

  systemd.user.tmpfiles.rules = [
    "d %h/.local/state/hypr 0755 - - -"
    "L+ %h/.local/state/hypr/gpu.lua - - - - /etc/ohmylinux/hypr-gpu.lua"
    # 旧版 hyprlang 配置用的链接，指向的 /etc/ohmylinux/hypr-gpu.conf 已经不再生成
    "r %h/.local/state/hypr/gpu.conf"
  ];

  # ── 内核与驱动分支 ───────────────────────────────────────
  # 内核用 7.3 系列（与 Ubuntu 26.10 同代，nixpkgs 官方构建，有二进制缓存）。
  # 不用 linuxPackages（6.18 LTS，太旧），也不要换成 CachyOS 等第三方内核：实际用下来不稳定。
  # 7.3 停止维护后 nixpkgs 会删掉这个属性，届时退到当时的最新稳定内核
  boot.kernelPackages = lib.mkDefault (pkgs.linuxPackages_7_3 or pkgs.linuxPackages_latest);

  services.xserver.videoDrivers =
    if isNvidia then
      [ "nvidia" ]
    else if isHybrid then
      (
        if cpuVendor == "amd" then
          [
            "amdgpu"
            "nvidia"
          ]
        else
          [
            "modesetting"
            "nvidia"
          ]
      )
    else if isIntel then
      [ "modesetting" ]
    else
      [ "amdgpu" ];

  boot.kernelParams = lib.mkIf isNvidia [
    "nvidia-drm.fbdev=1"
  ];

  hardware.nvidia = lib.mkIf hasNvidia {
    modesetting.enable = true;
    powerManagement.enable = true;
    powerManagement.finegrained = false;
    # With TemporaryFilePath empty, suspend saves VRAM into RAM; on the 32G
    # RTX 5090 that hit NV_ERR_NO_MEMORY and resume left Hyprland stuck
    # retrying a 640x480 modeset at 100% CPU. Save VRAM to disk instead.
    moduleParams.nvidia.NVreg_TemporaryFilePath = "/var/tmp";
    # Turing 及以上使用开源内核模块；Pascal/Maxwell 老卡可在 /etc/ohmylinux/local.nix 设为 false
    open = lib.mkDefault true;
    nvidiaSettings = true;
    package = config.boot.kernelPackages.nvidiaPackages.stable;
  };

  hardware.nvidia-container-toolkit.enable = hasNvidia && settings.features.virtualisation;

  environment.systemPackages = [
    rebuildCli
    gpuSwitchCli
    pkgs.vulkan-tools
  ]
  ++ lib.optional isHybrid nvidiaOffloadCli
  ++ lib.optionals isAmd [
    pkgs.nvtopPackages.amd
    pkgs.amdgpu_top
  ]
  ++ lib.optionals isNvidia [
    pkgs.nvtopPackages.nvidia
  ]
  ++ lib.optionals isIntel [
    pkgs.nvtopPackages.intel
  ]
  ++ lib.optionals isHybrid [
    pkgs.nvtopPackages.full
  ];
}
