# shellcheck shell=bash disable=SC2154
# 由 bootstrap.sh 在 Arch Linux 及衍生发行版上加载。按 ohmylinux.toml 决定装什么。没有完整测试，仅作示范（见 distros/README.md）。

# shellcheck source=../common.sh
source "$REPO/distros/common.sh"

install_available_pacman() {
  local label="$1"; shift
  local avail=() skipped=() pkg
  for pkg in "$@"; do
    if pacman -Si "$pkg" >/dev/null 2>&1; then
      avail+=("$pkg")
    else
      skipped+=("$pkg")
    fi
  done
  echo "==> 安装软件包组 [$label]（可用 ${#avail[@]} 个）"
  if (( ${#skipped[@]} )); then
    echo "    当前 pacman 源中未找到、已自动跳过：${skipped[*]}"
  fi
  if (( ${#avail[@]} )); then
    run_cmd sudo pacman -S --needed --noconfirm "${avail[@]}"
  fi
}

install_wetypex() {
  if pacman -Q fcitx5-wetypex >/dev/null 2>&1; then
    echo "==> 微信输入法 (fcitx5-wetypex) 已安装"
    return
  fi
  install_wetypex_release '/fcitx5-wetypex-[^/]*-x86_64[.]pkg[.]tar[.]zst$' sudo pacman -U --needed --noconfirm
}

bootstrap_distro() {
  [[ $EUID -ne 0 ]] || { echo "请直接以普通用户运行 $0（需要提权处脚本内部会调用 sudo）" >&2; exit 1; }

  echo "=== [1/6] 同步 pacman 软件包数据库并升级系统 ==="
  # Arch 不支持部分升级：只 -Sy 刷新数据库再 -S 装包，新包可能依赖比本机更新的库而装坏系统
  run_cmd sudo pacman -Syu --noconfirm

  echo
  echo "=== [2/6] 安装桌面环境必需的软件包 ==="
  local PKGS_DESKTOP=(
    hyprland xdg-desktop-portal-hyprland hypridle hyprlock hyprpicker hyprsunset hyprpolkitagent
    waybar swaync fuzzel wofi swayosd swaybg swappy
    grim slurp wl-clipboard cliphist nwg-displays ddcutil
    pavucontrol wireplumber libpulse playerctl blueman network-manager-applet
    qt6-tools libnotify xorg-xdpyinfo socat jq python-gobject gtk-layer-shell
    kwalletmanager dconf
    zsh zoxide git curl rsync zram-generator
    noto-fonts-cjk ttf-jetbrains-mono ttf-dejavu otf-font-awesome ttf-0xproto-nerd
  )
  local term
  term="$(cfg_get desktop.terminal)"
  case "$term" in
    alacritty|ghostty|kitty|foot|konsole) PKGS_DESKTOP+=("$term") ;;
    "") PKGS_DESKTOP+=(alacritty) ;;
  esac
  install_available_pacman "桌面与必需工具" "${PKGS_DESKTOP[@]}"

  local PKGS_IME=(fcitx5 fcitx5-chinese-addons fcitx5-gtk fcitx5-qt fcitx5-configtool)
  cfg_true input.rime && PKGS_IME+=(fcitx5-rime librime)
  cfg_true input.mozc && PKGS_IME+=(fcitx5-mozc)
  install_available_pacman "输入法" "${PKGS_IME[@]}"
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

  local -a user_pacman=()
  mapfile -t user_pacman < <(cfg_get packages.pacman | awk 'NF')
  (( ${#user_pacman[@]} )) && extra+=("${user_pacman[@]}")
  (( ${#extra[@]} )) && install_available_pacman "可选功能与额外软件" "${extra[@]}"

  if cfg_true features.ssh_server; then
    install_available_pacman "SSH 服务端" openssh
    setup_ssh_hardening_common sshd.service
  fi

  install_flatpaks_from_config

  echo
  echo "=== [4/6] 硬件无关的系统优化 ==="
  apply_common_system_rules wheel

  finish_public_fhs_bootstrap
}
