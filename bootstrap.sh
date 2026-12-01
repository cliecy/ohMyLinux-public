#!/usr/bin/env bash
# ohMyLinux 一键从头恢复入口（Kubuntu / Ubuntu 与 NixOS 通用）。
# 用法见 ./bootstrap.sh --help。
set -euo pipefail
if [[ -n "${OHMYLINUX_CONFIG:-}" ]] && command -v realpath >/dev/null 2>&1; then
  OHMYLINUX_CONFIG="$(realpath -m "$OHMYLINUX_CONFIG")"
  export OHMYLINUX_CONFIG
fi
cd "$(dirname "$0")"
REPO="$PWD"

DRY_RUN=0
NIXOS_ROOT=""
INSTALL_DISK=""
TARGET_USER_OPT=""
REDETECT_GPU=0

usage() {
  cat <<'EOF'
用法：./bootstrap.sh [选项]

装什么由仓库根目录的 ohmylinux.toml 决定（模板见 ohmylinux.example.toml；没有该文件时按模板默认值做最小安装）。

通用选项：
  --dry-run           仅打印将要执行的步骤，不实际修改系统

NixOS 专用选项（已装好 NixOS 直接运行 ./bootstrap.sh 即可，无需任何参数）：
  --root <路径>       在 Live ISO 下对已挂载的目标根分区（如 /mnt）自动生成硬件配置并执行 nixos-install
  --install-disk <盘> 在 Live ISO 下对指定整盘（如 /dev/nvme0n1）自动 GPT 分区、生成硬件配置并安装系统
  --user <用户名>     指定新系统的登录用户名（Live ISO 下配合 --root / --install-disk 时必填）
  --redetect-gpu      重新探测显卡拓扑并覆盖 /etc/ohmylinux/host.nix 里已有的 gpu 档位
EOF
}

while (($#)); do
  case "$1" in
    --dry-run)         DRY_RUN=1 ;;
    --root)            NIXOS_ROOT="${2:?缺少路径}"; shift ;;
    --install-disk)    INSTALL_DISK="${2:?缺少磁盘设备}"; shift ;;
    --user)            TARGET_USER_OPT="${2:?缺少用户名}"; shift ;;
    --redetect-gpu)    REDETECT_GPU=1 ;;
    -h|--help)         usage; exit 0 ;;
    *) echo "未知选项: $1" >&2; usage >&2; exit 2 ;;
  esac
  shift
done

# shellcheck source=scripts/config.sh
source "$REPO/scripts/config.sh"
if cfg_has_user_file; then
  echo "==> 使用配置文件 $OHMYLINUX_CONFIG"
else
  echo "==> 没有找到 $OHMYLINUX_CONFIG，按 ohmylinux.example.toml 的默认值做最小安装"
  echo "    （要自定义：cp ohmylinux.example.toml ohmylinux.toml 后修改，或让 AI Agent 按 AGENTS.md 引导你生成）"
fi
WITH_GAMING=0
cfg_true features.gaming && WITH_GAMING=1

run_cmd() {
  if (( DRY_RUN )); then
    echo "[dry-run] $*"
  else
    "$@"
  fi
}


# ==============================================================================
# NixOS 自动探测与一键恢复（无需手动覆盖 hardware-configuration.nix）
# ==============================================================================
detect_cpu_vendor() {
  if grep -qi 'AuthenticAMD' /proc/cpuinfo 2>/dev/null; then
    echo "amd"
  else
    echo "intel"
  fi
}

# 只看 sysfs 的 PCI vendor ID（lspci 文本里的 "Corporation" 会被不区分大小写的 ATI 误匹配）。
detect_gpu_mode() {
  local has_nvidia=0 has_amd=0 has_intel=0 igpu_connected=0
  local card vend conn
  for card in /sys/class/drm/card[0-9]*; do
    [[ "${card##*/}" =~ ^card[0-9]+$ && -r "$card/device/vendor" ]] || continue
    vend="$(cat "$card/device/vendor")"
    case "$vend" in
      0x10de) has_nvidia=1 ;;
      0x1002) has_amd=1 ;;
      0x8086) has_intel=1 ;;
    esac
    # 台式机 CPU 常带核显但显示器插在独显上：只有核显上真有 connected 的接口（如笔记本 eDP）才算双显卡
    if [[ "$vend" == "0x8086" || "$vend" == "0x1002" ]]; then
      for conn in "$card"-*/status; do
        [[ -r "$conn" && "$(cat "$conn")" == "connected" ]] && igpu_connected=1
      done
    fi
  done

  if (( has_nvidia && (has_amd || has_intel) )); then
    if (( igpu_connected )); then
      echo "hybrid"
    else
      echo "nvidia"
    fi
  elif (( has_nvidia )); then
    echo "nvidia"
  elif (( has_amd )); then
    echo "amd"
  elif (( has_intel )); then
    echo "intel"
  else
    echo "amd"
  fi
}

# 读取已有 host.nix 里的某个键（带不带引号都行），没有则输出空
host_nix_get() {  # 文件 键
  [[ -r "$1" ]] || return 0
  sed -nE "s/^[[:space:]]*$2[[:space:]]*=[[:space:]]*\"?([^\";]*)\"?;.*$/\1/p" "$1" | head -n1
}

nix_str() {
  local v="$1"
  v="${v//\\/\\\\}"
  v="${v//\"/\\\"}"
  v="${v//\$\{/\\\$\{}"
  printf '"%s"' "$v"
}

bootstrap_nixos() {
  if [[ ! -f "$REPO/flake.nix" ]]; then
    echo "仓库里没有 flake.nix（检出的是合并前的旧版本）。请先更新到最新 main：" >&2
    echo "  git checkout main && git pull && ./bootstrap.sh" >&2
    exit 1
  fi

  local target_user="${TARGET_USER_OPT:-${SUDO_USER:-$(id -un)}}"
  if [[ -n "$NIXOS_ROOT$INSTALL_DISK" && -z "$TARGET_USER_OPT" ]]; then
    # Live ISO 的默认用户是 nixos / root，照抄会装出一个叫 nixos 的用户
    echo "Live ISO 安装模式请用 --user <用户名> 指定新系统的登录用户名" >&2
    exit 2
  fi
  if [[ "$target_user" == "root" || ! "$target_user" =~ ^[a-z_][a-z0-9_-]*$ ]]; then
    echo "用户名不合法或为 root：$target_user（请用 --user <用户名> 指定）" >&2
    exit 2
  fi
  local target_host
  target_host="$(cat /etc/hostname 2>/dev/null || hostname 2>/dev/null || true)"
  if [[ -z "$target_host" || "$target_host" == "localhost" || ! "$target_host" =~ ^[a-zA-Z0-9]([a-zA-Z0-9-]{0,61}[a-zA-Z0-9])?$ ]]; then
    target_host="nixos"
  fi

  local cpu_vendor gpu_mode linger=false
  # 仅在启用 features.gaming 时附带 Chaotic-Nyx 二进制缓存（首次构建时 nix.conf 尚未生效，用于拉取 proton-cachyos）
  local nyx_cache=()
  if cfg_true features.gaming; then
    nyx_cache=(
      --option extra-substituters "https://nyx-cache.chaotic.cx/"
      --option extra-trusted-public-keys "nyx-cache.chaotic.cx:dJxTrgMC3V3cFfyIiBQDQorG6k1LsqurH/srpMSq7qk="
    )
  fi
  cpu_vendor="$(detect_cpu_vendor)"
  gpu_mode="$(detect_gpu_mode)"

  # 已装好的系统上重跑：沿用 host.nix 里之前选定的值，只有显式传了参数才改，
  # 否则不带参数重跑会把 ohmylinux-gpu 选的档位冲掉。
  if [[ -z "$NIXOS_ROOT$INSTALL_DISK" && -r /etc/ohmylinux/host.nix ]]; then
    local old
    old="$(host_nix_get /etc/ohmylinux/host.nix gpu)"
    if [[ "$old" =~ ^(amd|nvidia|intel|hybrid)$ && "$old" != "$gpu_mode" ]] && (( ! REDETECT_GPU )); then
      echo "==> 沿用 host.nix 已有的 gpu=$old（本次探测为 $gpu_mode；要改用探测结果请加 --redetect-gpu）"
      gpu_mode="$old"
    fi
    old="$(host_nix_get /etc/ohmylinux/host.nix linger)"
    [[ "$old" == "true" ]] && linger=true
  fi

  if [[ "${OHMYLINUX_FORCE_NVIDIA_EXTRAS:-0}" != "1" ]] && (( WITH_GAMING )) && [[ "$gpu_mode" == nvidia ]]; then
    echo "==> 检测到纯 NVIDIA 显卡：跳过 Steam Gaming Mode（仅保留桌面 Steam）"
    WITH_GAMING=0
  fi
  export OHMYLINUX_WITH_GAMING="$WITH_GAMING"

  if [[ -n "$INSTALL_DISK" ]]; then
    if [[ ! -d /sys/firmware/efi/efivars ]]; then
      echo "错误：当前未以 UEFI 模式启动，--install-disk 仅支持 UEFI + systemd-boot。" >&2
      exit 1
    fi
    INSTALL_DISK="$(readlink -f "$INSTALL_DISK")"
    if [[ ! -b "$INSTALL_DISK" ]] || [[ "$(lsblk -ndo TYPE "$INSTALL_DISK" 2>/dev/null || true)" != "disk" ]]; then
      echo "错误：$INSTALL_DISK 不是整块磁盘设备（不能是分区或普通文件）。" >&2
      exit 2
    fi
    if mountpoint -q /mnt 2>/dev/null; then
      echo "错误：/mnt 已处于挂载状态，请先卸载后再使用 --install-disk。" >&2
      exit 1
    fi
    NIXOS_ROOT="/mnt"
    echo "==> 准备在整盘 $INSTALL_DISK 上自动创建 GPT 分区（512MiB EFI + 剩余空间 ext4）"
    if (( ! DRY_RUN )); then
      read -r -p "警告：$INSTALL_DISK 上的所有数据将被清空！输入 YES 确认继续: " confirm
      [[ "$confirm" == "YES" ]] || { echo "已取消。"; exit 1; }
      sudo wipefs -af "$INSTALL_DISK"
      sudo parted -s "$INSTALL_DISK" -- mklabel gpt \
        mkpart ESP fat32 1MiB 513MiB \
        set 1 esp on \
        mkpart primary ext4 513MiB 100%
      local p1 p2
      if [[ "$INSTALL_DISK" =~ [0-9]$ ]]; then p1="${INSTALL_DISK}p1"; p2="${INSTALL_DISK}p2"
      else p1="${INSTALL_DISK}1"; p2="${INSTALL_DISK}2"; fi
      sudo udevadm settle
      if [[ ! -b "$p1" || ! -b "$p2" ]]; then
        echo "错误：分区设备 $p1 或 $p2 未出现，请检查内核分区表。" >&2
        exit 1
      fi
      sudo mkfs.fat -F 32 -n BOOT "$p1"
      sudo mkfs.ext4 -F -L nixos "$p2"
      sudo mount "$p2" /mnt
      sudo mkdir -p /mnt/boot
      sudo mount -o umask=0077 "$p1" /mnt/boot
    fi
  fi

  if [[ -n "$NIXOS_ROOT" ]] && command -v realpath >/dev/null 2>&1; then
    NIXOS_ROOT="$(realpath -m "$NIXOS_ROOT")"
  fi
  local etc_prefix=""
  if [[ -n "$NIXOS_ROOT" ]]; then
    etc_prefix="$NIXOS_ROOT"
    echo "==> 在 $NIXOS_ROOT/etc/nixos 自动生成硬件配置（不污染 Git 仓库）"
    run_cmd sudo nixos-generate-config --root "$NIXOS_ROOT"
  else
    [[ $EUID -ne 0 ]] || { echo "已安装的 NixOS 上请直接以普通用户运行 ./bootstrap.sh" >&2; exit 1; }
    if [[ ! -f /etc/nixos/hardware-configuration.nix ]]; then
      echo "==> 未找到 /etc/nixos/hardware-configuration.nix，正在自动生成..."
      run_cmd sudo nixos-generate-config
    fi
  fi

  local host_nix="${etc_prefix}/etc/ohmylinux/host.nix"
  # 新系统里仓库的位置：Live ISO 安装时拷到目标用户家目录，否则就是当前目录
  local repo_path="$REPO"
  [[ -n "$NIXOS_ROOT" ]] && repo_path="/home/$target_user/ohMyLinux"
  # 用户配置跟着仓库走（ohmylinux.toml 不进 Git，nixos-install 拷贝仓库时一并带过去）
  local config_path="$OHMYLINUX_CONFIG"
  [[ -n "$NIXOS_ROOT" ]] && config_path="$repo_path/ohmylinux.toml"
  local hw_path="/etc/nixos/hardware-configuration.nix"
  [[ -n "$NIXOS_ROOT" ]] && hw_path="$NIXOS_ROOT/etc/nixos/hardware-configuration.nix"

  echo "==> 写入本机硬件特征 $host_nix (user=$target_user, host=$target_host, cpu=$cpu_vendor, gpu=$gpu_mode)"
  if (( DRY_RUN )); then
    echo "[dry-run] write $host_nix"
  else
    sudo mkdir -p "$(dirname "$host_nix")"
    sudo tee "$host_nix" >/dev/null <<EOF
# Auto-generated by ohMyLinux/bootstrap.sh — machine-local settings (not tracked in Git).
{
  username = $(nix_str "$target_user");
  hostName = $(nix_str "$target_host");
  cpuVendor = $(nix_str "$cpu_vendor");
  gpu = $(nix_str "$gpu_mode");
  linger = $linger;
  hardwareConfigPath = "/etc/nixos/hardware-configuration.nix";
  repoPath = $(nix_str "$repo_path");
  configPath = $(nix_str "$config_path");
}
EOF
  fi

  if [[ -n "$NIXOS_ROOT" ]]; then
    local dst_repo="$NIXOS_ROOT/home/$target_user/ohMyLinux"
    echo "==> 同步仓库到目标系统 $dst_repo 并执行 nixos-install"
    local install_cmd=(sudo env OHMYLINUX_HOST_NIX="$host_nix" OHMYLINUX_HW_NIX="$hw_path"
      OHMYLINUX_LOCAL_NIX="$NIXOS_ROOT/etc/ohmylinux/local.nix" OHMYLINUX_CONFIG="$OHMYLINUX_CONFIG"
      nixos-install --root "$NIXOS_ROOT" --impure "${nyx_cache[@]}" --flake "$dst_repo#default")
    if (( ! DRY_RUN )); then
      sudo mkdir -p "$(dirname "$dst_repo")"
      # 目标已存在时 cp -a 会嵌套成 ohMyLinux/ohMyLinux，只在首次拷贝
      [[ "$REPO" == "$dst_repo" || -e "$dst_repo" ]] || sudo cp -a "$REPO" "$dst_repo"
      # 配置文件放在仓库外（设了 OHMYLINUX_CONFIG）时也带进新系统
      if [[ -f "$OHMYLINUX_CONFIG" && "$OHMYLINUX_CONFIG" != "$dst_repo/ohmylinux.toml" ]]; then
        sudo install -m 644 "$OHMYLINUX_CONFIG" "$dst_repo/ohmylinux.toml"
      fi
      [[ -f "$dst_repo/flake.lock" ]] || sudo nix --extra-experimental-features "nix-command flakes" flake update --flake "$dst_repo"
      "${install_cmd[@]}"
      sudo nixos-enter --root "$NIXOS_ROOT" -c "chown -R $target_user:users /home/$target_user/ohMyLinux"
      # 配置里没有给用户设初始密码，不设的话重启后 SDDM 登不进去
      echo "==> 为新系统用户 $target_user 设置登录密码"
      sudo nixos-enter --root "$NIXOS_ROOT" -c "passwd $target_user" \
        || echo "警告：密码未设置成功，重启前请手动执行：sudo nixos-enter --root $NIXOS_ROOT -c 'passwd $target_user'" >&2
      echo "系统安装完成！重启进入新系统后运行 ~/ohMyLinux/install-user.sh 即可挂好全部用户软链接。"
    else
      run_cmd "${install_cmd[@]}"
    fi
    return
  fi

  # 已安装 NixOS：一步完成系统构建 + 用户层软链接
  if [[ ! -f "$REPO/flake.lock" ]]; then
    echo "==> 首次生成 flake.lock ..."
    run_cmd nix --extra-experimental-features "nix-command flakes" flake update --flake "$REPO"
  fi

  echo "==> 应用 NixOS 系统配置（原位使用 /etc/nixos/hardware-configuration.nix）"
  run_cmd sudo nixos-rebuild switch --impure "${nyx_cache[@]}" --flake "$REPO#default"

  # 刚完成首次 nixos-rebuild 时当前终端尚未重登，立即加载 /etc/set-environment 使 NIX_LD 与新装系统包当场生效
  if (( ! DRY_RUN )) && [[ -r /etc/set-environment ]]; then
    set +eu
    # shellcheck source=/dev/null
    . /etc/set-environment
    set -eu
  fi

  if cfg_true features.mouse_buttons; then
    run_cmd ./mouse-buttons/install.sh
  fi

  echo "==> 部署用户层配置与软链接"
  run_cmd ./install-user.sh

  if [[ ! -s "$HOME/.ssh/authorized_keys" ]]; then
    echo "提示：尚未检测到 ~/.ssh/authorized_keys（sshd 默认禁用密码登录，如需远程 SSH 请先写入公钥）。"
  fi
}

if [[ -e /etc/NIXOS ]]; then
  bootstrap_nixos
elif [[ -f /etc/debian_version ]]; then
  # 纯 NVIDIA 独显直连时 gamescope 会话不正常，跳过 Steam Gaming Mode（hybrid 由核显出画面，不受影响）。
  # 确实要装就设 OHMYLINUX_FORCE_NVIDIA_EXTRAS=1
  if [[ "${OHMYLINUX_FORCE_NVIDIA_EXTRAS:-0}" != "1" ]] && (( WITH_GAMING )) && [[ "$(detect_gpu_mode)" == nvidia ]]; then
    echo "==> 检测到纯 NVIDIA 显卡：跳过 Steam Gaming Mode（features.gaming 已忽略）"
    WITH_GAMING=0
  fi
  export OHMYLINUX_WITH_GAMING="$WITH_GAMING"
  # shellcheck source=scripts/bootstrap-kubuntu.sh
  source "$REPO/scripts/bootstrap-kubuntu.sh"
  bootstrap_kubuntu
else
  echo "不支持的发行版（仅支持 Kubuntu/Ubuntu 与 NixOS）。用户层配置可尝试运行 ./install-user.sh" >&2
  exit 1
fi
