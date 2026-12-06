# shellcheck shell=bash disable=SC2154
# 由 bootstrap.sh 在 Fedora 及衍生发行版上加载。按 ohmylinux.toml 决定装什么。没有完整测试，仅作示范（见 distros/README.md）。

# shellcheck source=../common.sh
source "$REPO/distros/common.sh"

install_available_dnf() {
  local label="$1"; shift
  local avail=() skipped=() pkg found
  found="$(dnf -q repoquery --qf '%{name}\n' "$@" 2>/dev/null | sort -u || true)"
  for pkg in "$@"; do
    if grep -qxF "$pkg" <<< "$found"; then
      avail+=("$pkg")
    else
      skipped+=("$pkg")
    fi
  done
  echo "==> 安装软件包组 [$label]（可用 ${#avail[@]} 个）"
  if (( ${#skipped[@]} )); then
    echo "    当前 dnf 源中未找到、已自动跳过：${skipped[*]}"
  fi
  if (( ${#avail[@]} )); then
    run_cmd sudo dnf install -y --skip-unavailable "${avail[@]}"
  fi
}

install_wetypex() {
  if rpm -q fcitx5-wetypex >/dev/null 2>&1; then
    echo "==> 微信输入法 (fcitx5-wetypex) 已安装"
    return
  fi
  install_wetypex_release '/fcitx5-wetypex-[^/]*[.]x86_64[.]rpm$' sudo dnf install -y
}

bootstrap_distro() {
  [[ $EUID -ne 0 ]] || { echo "请直接以普通用户运行 $0（需要提权处脚本内部会调用 sudo）" >&2; exit 1; }

  echo "=== [1/6] 准备 Fedora 软件源与 COPR ==="
  run_cmd sudo dnf install -y dnf5-plugins || true
  # Fedora 官方源没有 Hyprland；solopasha/hyprland 停在 0.49（只到 Fedora 41），改用仍在维护的 sdegler/hyprland
  # swayosd 和 nwg-displays 也不在官方源：分别用上游作者和 Fedora 打包者维护的 COPR
  local -a coprs=(sdegler/hyprland erikreider/swayosd yselkowitz/nwg-shell)
  cfg_true features.mouse_buttons && coprs+=(alternateved/keyd)
  [[ "$(cfg_get desktop.terminal)" == "ghostty" ]] && coprs+=(scottames/ghostty)
  local copr
  for copr in "${coprs[@]}"; do
    run_cmd sudo dnf copr enable -y "$copr" || echo "警告：启用 COPR $copr 失败，将跳过对应包" >&2
  done
  run_cmd sudo dnf makecache

  echo
  echo "=== [2/6] 安装桌面环境必需的软件包 ==="
  local PKGS_DESKTOP=(
    hyprland xdg-desktop-portal-hyprland hypridle hyprlock hyprpicker hyprsunset hyprpolkitagent
    waybar SwayNotificationCenter fuzzel wofi swayosd swaybg swappy
    grim slurp wl-clipboard cliphist nwg-displays ddcutil
    pavucontrol wireplumber pulseaudio-utils playerctl blueman network-manager-applet
    qt6-qttools libnotify xdpyinfo socat jq python3-gobject gtk-layer-shell
    kwalletmanager5 dconf
    zsh zoxide git curl rsync zram-generator
    google-noto-sans-cjk-fonts google-noto-serif-cjk-fonts jetbrains-mono-fonts dejavu-sans-fonts fontawesome-fonts-all
  )
  local term
  term="$(cfg_get desktop.terminal)"
  case "$term" in
    alacritty|ghostty|kitty|foot|konsole) PKGS_DESKTOP+=("$term") ;;
    "") PKGS_DESKTOP+=(alacritty) ;;
  esac
  install_available_dnf "桌面与必需工具" "${PKGS_DESKTOP[@]}"

  local PKGS_IME=(fcitx5 fcitx5-chinese-addons fcitx5-gtk fcitx5-qt fcitx5-configtool)
  cfg_true input.rime && PKGS_IME+=(fcitx5-rime)
  cfg_true input.mozc && PKGS_IME+=(fcitx5-mozc)
  install_available_dnf "输入法" "${PKGS_IME[@]}"
  cfg_true input.wetype && install_wetypex

  echo
  echo "=== [3/6] 安装 ohmylinux.toml 勾选的功能与额外软件 ==="
  local -a extra=()
  cfg_true features.wake_on_lan && extra+=(ethtool)
  cfg_true features.mouse_buttons && extra+=(keyd)
  cfg_true features.virtualisation && extra+=(podman distrobox virt-manager)
  cfg_true features.tailscale && extra+=(tailscale)
  [[ -n "$(cfg_get features.zerotier_networks)" ]] && extra+=(zerotier-one)
  (( WITH_GAMING )) && extra+=(steam gamescope mangohud)
  [[ -n "$(cfg_get packages.flatpak)" ]] && extra+=(flatpak)

  local -a user_dnf=()
  mapfile -t user_dnf < <(cfg_get packages.dnf | awk 'NF')
  (( ${#user_dnf[@]} )) && extra+=("${user_dnf[@]}")
  (( ${#extra[@]} )) && install_available_dnf "可选功能与额外软件" "${extra[@]}"

  if cfg_true features.ssh_server; then
    install_available_dnf "SSH 服务端" openssh-server
    setup_ssh_hardening_common sshd.service
  fi

  install_flatpaks_from_config

  echo
  echo "=== [4/6] 硬件无关的系统优化 ==="
  apply_common_system_rules wheel

  finish_public_fhs_bootstrap
}
