# shellcheck shell=bash disable=SC2154
# 由 bootstrap.sh 在 Ubuntu / Kubuntu 及其他 Debian 系发行版上加载。没有完整测试，仅作示范（见 distros/README.md）。
install_available_apt() {
  local label="$1"; shift
  local avail=() skipped=() pkg
  for pkg in "$@"; do
    if apt-cache show "$pkg" >/dev/null 2>&1; then
      avail+=("$pkg")
    else
      skipped+=("$pkg")
    fi
  done
  echo "==> 安装软件包组 [$label]（可用 ${#avail[@]} 个）"
  if (( ${#skipped[@]} )); then
    echo "    当前发行版源中未找到、已自动跳过：${skipped[*]}"
  fi
  if (( ${#avail[@]} )); then
    run_cmd sudo env DEBIAN_FRONTEND=noninteractive apt-get install -y "${avail[@]}"
  fi
}

install_wetypex() {
  if dpkg -s fcitx5-wetypex >/dev/null 2>&1; then
    echo "==> 微信输入法 (fcitx5-wetypex) 已安装"
    return
  fi
  [[ "$(dpkg --print-architecture)" == "amd64" ]] || return 0
  echo "==> 拉取并安装微信输入法 (panxuc/fcitx5-wetypex) ..."
  if (( DRY_RUN )); then
    echo "[dry-run] download & install latest fcitx5-wetypex amd64.deb"
    return
  fi
  local url tmp_deb
  url="$(curl -fsSL --connect-timeout 15 https://api.github.com/repos/panxuc/fcitx5-wetypex/releases/latest 2>/dev/null \
    | jq -r '.assets[]?.browser_download_url | select(test("amd64\\.deb$"))' | head -n1 || true)"
  if [[ -z "$url" || "$url" != https://github.com/panxuc/fcitx5-wetypex/releases/download/* ]]; then
    echo "警告：未能获取合法的 fcitx5-wetypex 下载地址，将自动使用雾凇拼音作为默认输入法" >&2
    return
  fi
  tmp_deb="$(mktemp --suffix=.deb)"
  chmod 644 "$tmp_deb"
  if curl -fL --connect-timeout 15 --max-time 180 -o "$tmp_deb" "$url"; then
    sudo env DEBIAN_FRONTEND=noninteractive apt-get install -y "$tmp_deb" || true
  fi
  rm -f "$tmp_deb"
}

install_flatpaks() {
  local apps=()
  mapfile -t apps < <(cfg_get packages.flatpak | awk 'NF')
  (( ${#apps[@]} )) || return 0
  install_available_apt "Flatpak" flatpak
  command -v flatpak >/dev/null 2>&1 || (( DRY_RUN )) || return 0
  echo "==> 配置 Flathub 并安装 ohmylinux.toml 里的 Flatpak 应用"
  run_cmd flatpak remote-add --user --if-not-exists flathub https://dl.flathub.org/repo/flathub.flatpakrepo || true
  local fp
  for fp in "${apps[@]}"; do
    flatpak info "$fp" >/dev/null 2>&1 && continue
    run_cmd flatpak install --user -y --noninteractive flathub "$fp" || true
  done
}

setup_wake_on_lan() {
  echo "==> 开启所有有线网卡的局域网唤醒 (Wake-on-LAN: MagicPacket)"
  install_available_apt "Wake-on-LAN" ethtool
  if (( DRY_RUN )); then
    echo "[dry-run] write /etc/udev/rules.d/81-wol.rules & /etc/NetworkManager/conf.d/90-wake-on-lan.conf"
    return
  fi
  printf 'ACTION=="add", SUBSYSTEM=="net", KERNEL=="en*|eth*", RUN+="/usr/sbin/ethtool -s %%k wol g"\n' \
    | sudo tee /etc/udev/rules.d/81-wol.rules >/dev/null
  sudo chmod 644 /etc/udev/rules.d/81-wol.rules
  sudo mkdir -p /etc/NetworkManager/conf.d
  sudo tee /etc/NetworkManager/conf.d/90-wake-on-lan.conf >/dev/null <<'EOF'
[connection-wol]
match-device=type:ethernet
ethernet.wake-on-lan=64
EOF
  sudo chmod 644 /etc/NetworkManager/conf.d/90-wake-on-lan.conf
  if command -v nmcli >/dev/null 2>&1; then
    { nmcli -t -f UUID,TYPE con show 2>/dev/null || true; } | awk -F: '$2=="802-3-ethernet"{print $1}' | while read -r uuid; do
      [[ -n "$uuid" ]] && sudo nmcli con mod "$uuid" 802-3-ethernet.wake-on-lan magic 2>/dev/null || true
    done
    sudo systemctl reload NetworkManager 2>/dev/null || true
  fi
  local nic_path
  for nic_path in /sys/class/net/en* /sys/class/net/eth*; do
    [[ -e "$nic_path" ]] || continue
    sudo /usr/sbin/ethtool -s "$(basename "$nic_path")" wol g 2>/dev/null || true
  done
}

setup_ssh_server() {
  local had_sshd=0
  dpkg -s openssh-server >/dev/null 2>&1 && had_sshd=1
  install_available_apt "SSH 服务端" openssh-server
  # 仅当当前用户已配置公钥时才写入禁用密码登录的加固，防止新机器尚未传密钥时锁死 SSH
  # OpenSSH 采用 first-match-wins，前缀 10- 确保优先于 50-cloud-init.conf 等系统默认文件
  if [[ -s "$HOME/.ssh/authorized_keys" ]]; then
    run_cmd sudo install -D -m 644 "$REPO/system/etc/ssh/sshd_config.d/10-ohmylinux-hardening.conf" /etc/ssh/sshd_config.d/10-ohmylinux-hardening.conf
    run_cmd sudo rm -f /etc/ssh/sshd_config.d/99-hardening.conf
    run_cmd sudo install -d -m 755 /run/sshd
    run_cmd sudo sshd -t
    run_cmd sudo systemctl enable --now ssh.socket
    if systemctl is-active --quiet ssh.service; then run_cmd sudo systemctl reload ssh.service; fi
  elif (( ! had_sshd )); then
    # 本次才装上 sshd 且还没有公钥：不能写禁用密码的加固，那就先别让它以密码登录方式对外开着
    echo "==> 尚未配置 ~/.ssh/authorized_keys：暂不启用 SSH 服务"
    echo "    放好公钥后重跑 ./bootstrap.sh"
    run_cmd sudo systemctl disable --now ssh.socket ssh.service
  fi
}

# 本仓库的 Hyprland 配置是 Lua 版，需要 Hyprland ≥ 0.56，也就是 Ubuntu 26.10 起
check_ubuntu_version() {
  local id ver
  # shellcheck source=/dev/null
  id="$(. /etc/os-release && echo "${ID:-}")"
  # shellcheck source=/dev/null
  ver="$(. /etc/os-release && echo "${VERSION_ID:-0}")"
  [[ "$id" == ubuntu ]] || return 0
  if [[ "$(printf '%s\n26.10\n' "$ver" | sort -V | head -n1)" != "26.10" ]]; then
    echo "当前是 Ubuntu $ver。本仓库的 Hyprland 配置需要 Hyprland 0.56 以上，也就是 Ubuntu 26.10 或更新的版本。" >&2
    echo "请先升级系统（或重装 26.10+）；确实要继续就设 OHMYLINUX_SKIP_VERSION_CHECK=1。" >&2
    exit 1
  fi
}

# NVIDIA 显卡：没装驱动时用 Ubuntu 自带的 ubuntu-drivers 装推荐版本（装完需要重启）
install_nvidia_driver() {
  grep -qs 0x10de /sys/class/drm/card*/device/vendor || return 0
  if command -v nvidia-smi >/dev/null 2>&1 || dpkg -l 'nvidia-driver-*' 2>/dev/null | grep -q '^ii'; then
    echo "==> NVIDIA 驱动已安装"
    return 0
  fi
  echo "==> 检测到 NVIDIA 显卡且未装驱动：安装 ubuntu-drivers 推荐的驱动（完成后需要重启）"
  install_available_apt "驱动工具" ubuntu-drivers-common
  run_cmd sudo ubuntu-drivers install || echo "警告：NVIDIA 驱动安装失败，可稍后手动运行 sudo ubuntu-drivers install" >&2
}

bootstrap_distro() {
  [[ $EUID -ne 0 ]] || { echo "请直接以普通用户运行 $0（需要提权处脚本内部会调用 sudo）" >&2; exit 1; }
  [[ "${OHMYLINUX_SKIP_VERSION_CHECK:-0}" == 1 ]] || check_ubuntu_version

  echo "=== [1/6] 更新软件源索引 ==="
  if command -v add-apt-repository >/dev/null 2>&1; then
    run_cmd sudo add-apt-repository -y -n universe >/dev/null 2>&1 || true
  fi
  run_cmd sudo apt-get update

  echo
  echo "=== [2/6] 安装桌面环境必需的软件包 ==="
  # 只装本仓库的 Hyprland 配置、面板脚本和 zsh 配置实际用到的东西
  local PKGS_DESKTOP=(
    hyprland xdg-desktop-portal-hyprland hypridle hyprlock hyprpicker hyprsunset hyprpolkitagent
    waybar sway-notification-center fuzzel wofi swayosd swaybg swappy
    grim slurp wl-clipboard cliphist nwg-displays ddcutil
    pavucontrol pulsemixer wireplumber pulseaudio-utils playerctl blueman network-manager-gnome
    qdbus-qt6 libnotify-bin x11-utils socat jq python3-gi gir1.2-gtklayershell-0.1
    kwalletmanager dconf-cli
  )
  local PKGS_SHELL=(zsh git curl wget unzip fzf zoxide btop lazygit systemd-zram-generator)
  local PKGS_FONTS=(
    fonts-noto-cjk fonts-noto-color-emoji fonts-jetbrains-mono fonts-font-awesome
  )
  local PKGS_IME=(fcitx5 fcitx5-chinese-addons fcitx5-frontend-gtk3 fcitx5-frontend-qt6)
  cfg_true input.rime && PKGS_IME+=(fcitx5-rime librime-plugin-lua librime-plugin-octagram)
  cfg_true input.mozc && PKGS_IME+=(fcitx5-mozc)

  install_available_apt "Hyprland 桌面与面板" "${PKGS_DESKTOP[@]}"
  install_available_apt "终端与 shell" "${PKGS_SHELL[@]}"
  install_available_apt "中文与图标字体" "${PKGS_FONTS[@]}"
  install_available_apt "输入法" "${PKGS_IME[@]}"
  install_nvidia_driver

  # ohmylinux.toml 里选的默认终端如果正好是一个包名，就顺手装上
  local term
  term="$(cfg_get desktop.terminal)"
  [[ -n "$term" && "$term" =~ ^[a-z0-9.+-]+$ ]] && install_available_apt "默认终端" "$term"

  (( WITH_GAMING )) && install_available_apt "Steam Gaming Mode" steam-installer gamescope mangohud mangoapp
  cfg_true features.virtualisation && install_available_apt "虚拟化" podman distrobox virt-manager

  echo
  echo "=== [3/6] ohmylinux.toml 里的额外软件 ==="
  local extra=()
  mapfile -t extra < <(cfg_get packages.apt | awk 'NF')
  if (( ${#extra[@]} )); then
    install_available_apt "packages.apt" "${extra[@]}"
  else
    echo "（packages.apt 为空，跳过）"
  fi
  install_flatpaks
  cfg_true input.wetype && install_wetypex
  if cfg_true features.tailscale || [[ -n "$(cfg_get features.zerotier_networks)" ]]; then
    echo "提示：Tailscale / ZeroTier 不在 Ubuntu 官方源里，请按官方文档添加软件源安装："
    echo "  https://tailscale.com/download/linux    https://www.zerotier.com/download/"
  fi

  echo
  echo "=== [4/6] 硬件无关的系统优化 ==="
  run_cmd sudo install -D -m 644 "$REPO/system/etc/systemd/zram-generator.conf" /etc/systemd/zram-generator.conf
  run_cmd sudo install -D -m 644 "$REPO/system/etc/sysctl.d/99-zram-swappiness.conf" /etc/sysctl.d/99-zram-swappiness.conf
  # 允许 ~/.local/opt 下的绿色版 Electron 应用正常启用 Chromium 命名空间沙盒
  run_cmd sudo install -D -m 644 "$REPO/distros/ubuntu/etc/sysctl.d/20-apparmor.conf" /etc/sysctl.d/20-apparmor.conf
  run_cmd sudo sysctl --system >/dev/null 2>&1 || true

  # 确保加载 i2c-dev 内核模块，供 ddcutil 控制外接显示器硬件亮度与输入源（Hyprland 里 Super+Alt+D）
  if [[ ! -f /etc/modules-load.d/i2c-dev.conf ]]; then
    if (( DRY_RUN )); then
      echo "[dry-run] write /etc/modules-load.d/i2c-dev.conf && modprobe i2c-dev"
    else
      printf 'i2c-dev\n' | sudo tee /etc/modules-load.d/i2c-dev.conf >/dev/null
      sudo modprobe i2c-dev 2>/dev/null || true
    fi
  fi
  if [[ -e /sys/class/powercap/intel-rapl:0 ]]; then
    run_cmd sudo install -D -m 644 "$REPO/system/etc/udev/rules.d/99-powercap.rules" /etc/udev/rules.d/99-powercap.rules
  fi

  run_cmd ./session-switch/install.sh
  # swayosd 音量 / 亮度硬件按键后端
  if systemctl list-unit-files swayosd-libinput-backend.service >/dev/null 2>&1; then
    run_cmd sudo systemctl enable --now swayosd-libinput-backend.service 2>/dev/null || true
  fi

  echo
  echo "=== [5/6] ohmylinux.toml 里开启的可选模块 ==="
  cfg_true features.mouse_buttons && run_cmd ./mouse-buttons/install.sh
  cfg_true features.wake_on_lan && setup_wake_on_lan
  cfg_true features.ssh_server && setup_ssh_server
  (( WITH_GAMING )) && run_cmd ./gaming-mode/install.sh
  run_cmd sudo udevadm control --reload-rules || true

  echo
  echo "=== [6/6] 部署用户级软链接与配置 ==="
  run_cmd ./install-user.sh

  echo
  echo "============================================================"
  echo "ohMyLinux 安装完成！注销后在 SDDM 选择 Hyprland 或 Plasma 即可使用。"
  echo "  改了 ohmylinux.toml 之后：重跑 ./bootstrap.sh（幂等）"
  echo "  仅刷新用户级软链接：      ./install-user.sh"
  echo "============================================================"
}
