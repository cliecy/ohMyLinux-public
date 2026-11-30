#!/usr/bin/env bash
# ohMyLinux 一键从头恢复入口（Kubuntu / Ubuntu 与 NixOS 通用）。
# 用法见 ./bootstrap.sh --help。
set -euo pipefail
cd "$(dirname "$0")"
REPO="$PWD"

CORE_ONLY=0
WITH_GAMING=0
WITH_ARKNIGHTS=0
WITH_VSCODE_EXT=0
WITH_RIME_GRAM=0
DRY_RUN=0
NIXOS_ROOT=""
INSTALL_DISK=""
TARGET_USER_OPT=""
REDETECT_GPU=0

usage() {
  cat <<'EOF'
用法：./bootstrap.sh [选项]

通用选项：
  --core              仅安装核心桌面（Hyprland+KDE 共存）、终端、字体与输入法，跳过第三方扩展应用
  --with-gaming       额外安装并配置 Steam Gaming Mode 会话
  --with-arknights    额外初始化 Waydroid + libhoudini + MAA
  --with-vscode-ext   批量恢复 snapshot/packages/vscode-extensions.txt 中的 VS Code 插件
  --with-rime-gram    下载 386MB 万象语言模型 wanxiang-lts-zh-hans.gram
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
    --core)            CORE_ONLY=1 ;;
    --with-gaming)     WITH_GAMING=1 ;;
    --with-arknights)  WITH_ARKNIGHTS=1 ;;
    --with-vscode-ext) WITH_VSCODE_EXT=1 ;;
    --with-rime-gram)  WITH_RIME_GRAM=1 ;;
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
  target_host="$(cat /etc/hostname 2>/dev/null || hostname)"
  [[ -z "$target_host" || "$target_host" == "nixos" || "$target_host" == "localhost" ]] && target_host="nixos"

  local cpu_vendor gpu_mode extra_apps=true linger=false
  # 首次构建时目标机的 nix.conf 里还没有 Chaotic-Nyx 的二进制缓存（它由本配置写入，切换之后才生效），
  # 不显式带上的话 Chaotic-Nyx 提供的 proton-cachyos 在新电脑上取不到预编译产物
  local nyx_cache=(
    --option extra-substituters "https://nyx-cache.chaotic.cx/"
    --option extra-trusted-public-keys "nyx-cache.chaotic.cx:dJxTrgMC3V3cFfyIiBQDQorG6k1LsqurH/srpMSq7qk="
  )
  cpu_vendor="$(detect_cpu_vendor)"
  gpu_mode="$(detect_gpu_mode)"
  (( CORE_ONLY )) && extra_apps=false

  # 已装好的系统上重跑：沿用 host.nix 里之前选定的值，只有显式传了参数才改，
  # 否则不带参数重跑会把 --core / ohmylinux-gpu 选的档位冲掉。
  if [[ -z "$NIXOS_ROOT$INSTALL_DISK" && -r /etc/ohmylinux/host.nix ]]; then
    local old
    old="$(host_nix_get /etc/ohmylinux/host.nix gpu)"
    if [[ "$old" =~ ^(amd|nvidia|intel|hybrid)$ && "$old" != "$gpu_mode" ]] && (( ! REDETECT_GPU )); then
      echo "==> 沿用 host.nix 已有的 gpu=$old（本次探测为 $gpu_mode；要改用探测结果请加 --redetect-gpu）"
      gpu_mode="$old"
    fi
    old="$(host_nix_get /etc/ohmylinux/host.nix enableExtraApps)"
    if (( ! CORE_ONLY )) && [[ "$old" == "false" ]]; then
      echo "==> 沿用 host.nix 已有的 enableExtraApps=false（要装回扩展应用请把它改成 true 后重跑）"
      extra_apps=false
    fi
    old="$(host_nix_get /etc/ohmylinux/host.nix linger)"
    [[ "$old" == "true" ]] && linger=true
  fi

  if [[ -n "$INSTALL_DISK" ]]; then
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
      sudo mkfs.fat -F 32 -n BOOT "$p1"
      sudo mkfs.ext4 -F -L nixos "$p2"
      sudo mount "$p2" /mnt
      sudo mkdir -p /mnt/boot
      sudo mount -o umask=0077 "$p1" /mnt/boot
    fi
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
  username = "$target_user";
  hostName = "$target_host";
  cpuVendor = "$cpu_vendor";
  gpu = "$gpu_mode";
  enableExtraApps = $extra_apps;
  linger = $linger;
  hardwareConfigPath = "/etc/nixos/hardware-configuration.nix";
}
EOF
  fi

  if [[ -n "$NIXOS_ROOT" ]]; then
    local dst_repo="$NIXOS_ROOT/home/$target_user/ohMyLinux"
    echo "==> 同步仓库到目标系统 $dst_repo 并执行 nixos-install"
    local install_cmd=(sudo env OHMYLINUX_HOST_NIX="$host_nix" OHMYLINUX_HW_NIX="$hw_path"
      nixos-install --root "$NIXOS_ROOT" --impure "${nyx_cache[@]}" --flake "$dst_repo#default")
    if (( ! DRY_RUN )); then
      sudo mkdir -p "$(dirname "$dst_repo")"
      # 目标已存在时 cp -a 会嵌套成 ohMyLinux/ohMyLinux，只在首次拷贝
      [[ "$REPO" == "$dst_repo" || -e "$dst_repo" ]] || sudo cp -a "$REPO" "$dst_repo"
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
    # shellcheck source=/dev/null
    . /etc/set-environment
  fi

  if (( WITH_ARKNIGHTS )); then
    run_cmd ./arknights/install.sh
  fi

  echo "==> 部署用户层配置与软链接"
  run_cmd ./install-user.sh "${user_flags[@]}"

  if [[ ! -s "$HOME/.ssh/authorized_keys" ]]; then
    echo "提示：尚未检测到 ~/.ssh/authorized_keys（sshd 默认禁用密码登录，如需远程 SSH 请先写入公钥）。"
  fi
}

# 有 N 卡的机器即使传了参数也跳过下面两块。确实要装就设 OHMYLINUX_FORCE_NVIDIA_EXTRAS=1
#   - Waydroid/MAA：NVIDIA 驱动下没有硬件加速基本没法用，nvidia 与 hybrid 都跳过（与 configuration.nix 的 enableWaydroid 一致）
#   - Steam Gaming Mode：只有纯 NVIDIA 直连时 gamescope 会话不正常；hybrid 由核显出画面，不受影响
if [[ "${OHMYLINUX_FORCE_NVIDIA_EXTRAS:-0}" != "1" ]] && (( WITH_GAMING || WITH_ARKNIGHTS )); then
  gpu_mode_now="$(detect_gpu_mode)"
  if (( WITH_ARKNIGHTS )) && [[ "$gpu_mode_now" == nvidia || "$gpu_mode_now" == hybrid ]]; then
    echo "==> 检测到 NVIDIA 显卡（$gpu_mode_now）：跳过 Waydroid/MAA（--with-arknights 已忽略）"
    WITH_ARKNIGHTS=0
  fi
  if (( WITH_GAMING )) && [[ "$gpu_mode_now" == nvidia ]]; then
    echo "==> 检测到纯 NVIDIA 显卡：跳过 Steam Gaming Mode（--with-gaming 已忽略）"
    WITH_GAMING=0
  fi
fi

user_flags=()
(( WITH_GAMING ))     && user_flags+=(--with-gaming)
(( WITH_ARKNIGHTS ))  && user_flags+=(--with-arknights)
(( WITH_VSCODE_EXT )) && user_flags+=(--with-vscode-ext)
(( WITH_RIME_GRAM ))  && user_flags+=(--with-rime-gram)

if [[ -e /etc/NIXOS ]]; then
  bootstrap_nixos
elif [[ -f /etc/debian_version ]]; then
  source "$REPO/scripts/bootstrap-kubuntu.sh"
  bootstrap_kubuntu
else
  echo "不支持的发行版（仅支持 Kubuntu/Ubuntu 与 NixOS）。用户层配置可尝试运行 ./install-user.sh" >&2
  exit 1
fi
