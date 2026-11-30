# shellcheck shell=bash disable=SC2154
# 由 bootstrap.sh 在 Kubuntu / Ubuntu 上加载。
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

setup_third_party_apt() {
  local codename
  # shellcheck source=/dev/null
  codename="$(. /etc/os-release && echo "${VERSION_CODENAME:-}")"
  local kr_src="$REPO/snapshot/etc/apt/keyrings"
  local list_src="$REPO/snapshot/etc/apt/sources.list.d"

  if [[ -d "$kr_src" ]]; then
    echo "==> 安装第三方 APT 验签公钥环"
    for f in "$kr_src"/*; do
      [[ -f "$f" ]] || continue
      run_cmd sudo install -D -m 644 "$f" "/usr/share/keyrings/$(basename "$f")"
    done
  fi

  if [[ -d "$list_src" ]]; then
    echo "==> 配置第三方 APT 软件源（自动适配发行版代号: ${codename:-unknown}）"
    for f in "$list_src"/*; do
      [[ -f "$f" ]] || continue
      local base
      base="$(basename "$f")"
      [[ "$base" == ubuntu.* ]] && continue
      [[ -e "/etc/apt/sources.list.d/$base" ]] && continue
      if (( DRY_RUN )); then
        echo "[dry-run] install /etc/apt/sources.list.d/$base"
      else
        local tmp
        tmp="$(mktemp)"
        if [[ -n "$codename" ]]; then
          sed "s/\bstonking\b/$codename/g" "$f" > "$tmp"
        else
          cp "$f" "$tmp"
        fi
        sudo install -m 644 "$tmp" "/etc/apt/sources.list.d/$base"
        rm -f "$tmp"
      fi
    done
  fi

  if (( ! DRY_RUN )); then
    # 若某个第三方源暂未支持当前 Ubuntu 新代号导致 apt update 报错，自动隔离报错源并重试
    local err_log
    err_log="$(mktemp)"
    if ! sudo apt-get update 2>"$err_log"; then
      echo "警告：部分第三方源在当前发行版代号下不可用，正在自动跳过故障源..." >&2
      for f in /etc/apt/sources.list.d/*; do
        [[ -f "$f" && "$(basename "$f")" != ubuntu.* ]] || continue
        local uri
        uri="$(grep -Eo 'https?://[^[:space:]"]+' "$f" | head -n1 || true)"
        if [[ -n "$uri" ]] && grep -qF "$uri" "$err_log"; then
          echo "    已停用不可用源: $(basename "$f") ($uri)" >&2
          sudo mv "$f" "${f}.disabled"
        fi
      done
      sudo apt-get update
    fi
    rm -f "$err_log"
  else
    echo "[dry-run] sudo apt-get update"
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
  if [[ -z "$url" ]]; then
    echo "警告：未能获取 fcitx5-wetypex 下载地址，将自动使用雾凇拼音作为默认输入法" >&2
    return
  fi
  tmp_deb="$(mktemp --suffix=.deb)"
  if curl -fL --connect-timeout 15 -o "$tmp_deb" "$url"; then
    sudo env DEBIAN_FRONTEND=noninteractive apt-get install -y "$tmp_deb" || true
  fi
  rm -f "$tmp_deb"
}

bootstrap_kubuntu() {
  [[ $EUID -ne 0 ]] || { echo "请直接以普通用户运行 $0（需要提权处脚本内部会调用 sudo）" >&2; exit 1; }

  echo "=== [1/6] 配置软件源与更新索引 ==="
  if command -v add-apt-repository >/dev/null 2>&1; then
    run_cmd sudo add-apt-repository -y -n universe >/dev/null 2>&1 || true
    run_cmd sudo add-apt-repository -y -n multiverse >/dev/null 2>&1 || true
  fi
  if (( CORE_ONLY )); then
    run_cmd sudo apt-get update
  else
    setup_third_party_apt
  fi

  echo
  echo "=== [2/6] 分级安装 APT 软件包 ==="
  local had_sshd=0
  dpkg -s openssh-server >/dev/null 2>&1 && had_sshd=1
  PKGS_DESKTOP=(
    hyprland xdg-desktop-portal-hyprland hypridle hyprlock hyprpicker hyprsunset hyprpolkitagent
    waybar sway-notification-center fuzzel wofi swayosd swaybg swappy
    grim slurp wl-clipboard cliphist nwg-displays ddcutil
    pavucontrol pulsemixer wireplumber pulseaudio-utils playerctl blueman network-manager-gnome
    qdbus-qt6 libnotify-bin x11-utils socat jq python3-gi gir1.2-gtklayershell-0.1
    kwalletmanager dconf-cli
  )
  PKGS_IME=(
    fcitx5 fcitx5-chinese-addons fcitx5-frontend-gtk2 fcitx5-rime fcitx5-mozc
    librime-plugin-lua librime-plugin-octagram
  )
  # 注：yazi / zellij / typst 在 Ubuntu 源内暂无，由后续 user-apps/install.sh 从上游静态包自动补齐
  PKGS_CLI=(
    zsh zoxide fzf ripgrep fd-find lazygit gh git git-lfs gnupg neovim direnv shellcheck
    smartmontools stress-ng memtester iotop nvme-cli ethtool efibootmgr
    btrfs-progs xfsprogs xdelta3
    btop fastfetch nvtop tree curl wget rsync lzip bc unzip p7zip-full
    build-essential cmake ninja-build clang pkg-config libgtk-3-dev
    python3-venv golang-go dotnet-sdk-10.0
    systemd-zram-generator keyd ratbagd piper solaar alacritty ghostty
  )
  PKGS_FONTS=(
    fonts-noto-cjk-extra fonts-jetbrains-mono fonts-wqy-zenhei
    fonts-arphic-ukai fonts-arphic-uming fonts-dejavu fonts-font-awesome
  )

  install_available_apt "核心桌面与面板" "${PKGS_DESKTOP[@]}"
  install_available_apt "输入法框架与引擎" "${PKGS_IME[@]}"
  install_available_apt "终端与开发工具" "${PKGS_CLI[@]}"
  install_available_apt "中英日与图标字体" "${PKGS_FONTS[@]}"

  if (( ! CORE_ONLY )); then
    PKGS_APPS=(
      google-chrome-stable code chatgpt claude-desktop microsoft-edge-stable
      tailscale termius-app zerotier-one
      vlc mpv pandoc flatpak bazaar distrobox podman virt-manager seahorse heroic
      default-jre openssh-server
      texlive-latex-extra texlive-science texlive-xetex texlive-fonts-recommended texlive-bibtex-extra
      latexmk biber
    )
    install_available_apt "日常桌面应用" "${PKGS_APPS[@]}"
  fi

  if (( WITH_GAMING )); then
    install_available_apt "Steam Gaming Mode" steam-installer gamescope mangohud mangoapp
  fi
  if (( WITH_ARKNIGHTS )); then
    install_available_apt "Waydroid 与安卓工具" waydroid adb lzip bc
  fi

  echo
  echo "=== [3/6] 补齐非源内常用工具（微信输入法 / uv / Flatpak）==="
  install_wetypex

  if ! command -v uv >/dev/null 2>&1 && [[ ! -x "$HOME/.local/bin/uv" ]]; then
    echo "==> 安装 uv -> ~/.local/bin/uv"
    if (( DRY_RUN )); then
      echo "[dry-run] curl -LsSf https://astral.sh/uv/install.sh | sh"
    else
      curl -LsSf https://astral.sh/uv/install.sh | env UV_NO_MODIFY_PATH=1 sh || true
    fi
  fi

  if (( ! CORE_ONLY )) && command -v flatpak >/dev/null 2>&1; then
    echo "==> 配置 Flathub 与常用 Flatpak 应用"
    run_cmd flatpak remote-add --user --if-not-exists flathub https://dl.flathub.org/repo/flathub.flatpakrepo || true
    FLATPAK_APPS=(
      com.vysp3r.ProtonPlus
      io.missioncenter.MissionCenter
      it.mijorus.gearlever
      org.zotero.Zotero
      com.slack.Slack
      io.github.ryubing.Ryujinx
    )
    for fp in "${FLATPAK_APPS[@]}"; do
      flatpak info "$fp" >/dev/null 2>&1 && continue
      run_cmd flatpak install --user -y --noninteractive flathub "$fp" || true
    done
  fi

  echo
  echo "=== [4/6] 部署硬件无关的系统级优化与外设规则 ==="
  [[ -f "$REPO/snapshot/etc/systemd/zram-generator.conf" ]] \
    && run_cmd sudo install -D -m 644 "$REPO/snapshot/etc/systemd/zram-generator.conf" /etc/systemd/zram-generator.conf
  [[ -f "$REPO/snapshot/etc/sysctl.d/99-zram-swappiness.conf" ]] \
    && run_cmd sudo install -D -m 644 "$REPO/snapshot/etc/sysctl.d/99-zram-swappiness.conf" /etc/sysctl.d/99-zram-swappiness.conf
  # 允许 ~/.local/opt 下的绿色版 Electron 应用（如 Antigravity）正常启用 Chromium 命名空间沙盒
  [[ -f "$REPO/snapshot/etc/sysctl.d/20-apparmor.conf" ]] \
    && run_cmd sudo install -D -m 644 "$REPO/snapshot/etc/sysctl.d/20-apparmor.conf" /etc/sysctl.d/20-apparmor.conf

  # 关闭 Ubuntu apport 反复弹出的历史崩溃提醒（保留 systemd-coredump 供 coredumpctl 查询）
  if [[ -f /etc/default/apport ]]; then
    run_cmd sudo sed -i 's/^enabled=1/enabled=0/' /etc/default/apport
    run_cmd sudo systemctl disable --now apport-autoreport.path apport-autoreport.timer apport-forward.socket whoopsie.path 2>/dev/null || true
  fi

  # 确保加载 i2c-dev 内核模块，供 ddcutil 控制外接显示器硬件亮度与输入源
  if [[ ! -f /etc/modules-load.d/i2c-dev.conf ]]; then
    if (( DRY_RUN )); then
      echo "[dry-run] write /etc/modules-load.d/i2c-dev.conf && modprobe i2c-dev"
    else
      printf 'i2c-dev\n' | sudo tee /etc/modules-load.d/i2c-dev.conf >/dev/null
      sudo modprobe i2c-dev 2>/dev/null || true
    fi
  fi

  # 外设与有线网卡 Wake-on-LAN 规则（绝不拷贝旧机 fstab / hostname / 99-hide-ntfs.rules）
  [[ -f "$REPO/snapshot/etc/udev/rules.d/70-mchose.rules" ]] \
    && run_cmd sudo install -D -m 644 "$REPO/snapshot/etc/udev/rules.d/70-mchose.rules" /etc/udev/rules.d/70-mchose.rules
  if [[ -e /sys/class/powercap/intel-rapl:0 && -f "$REPO/snapshot/etc/udev/rules.d/99-powercap.rules" ]]; then
    run_cmd sudo install -D -m 644 "$REPO/snapshot/etc/udev/rules.d/99-powercap.rules" /etc/udev/rules.d/99-powercap.rules
  fi

  echo "==> 开启所有有线网卡的局域网唤醒 (Wake-on-LAN: MagicPacket)"
  if (( DRY_RUN )); then
    echo "[dry-run] write /etc/udev/rules.d/81-wol.rules & /etc/NetworkManager/conf.d/90-wake-on-lan.conf"
  else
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
      nmcli -t -f UUID,TYPE con show 2>/dev/null | awk -F: '$2=="802-3-ethernet"{print $1}' | while read -r uuid; do
        [[ -n "$uuid" ]] && nmcli con mod "$uuid" 802-3-ethernet.wake-on-lan magic 2>/dev/null || true
      done
      sudo systemctl reload NetworkManager 2>/dev/null || true
    fi
    for nic_path in /sys/class/net/en* /sys/class/net/eth*; do
      [[ -e "$nic_path" ]] || continue
      sudo /usr/sbin/ethtool -s "$(basename "$nic_path")" wol g 2>/dev/null || true
    done
  fi
  run_cmd sudo udevadm control --reload-rules || true

  echo "==> 安装鼠标侧键映射 (mouse-buttons) 与一键会话切换 (session-switch)"
  run_cmd ./mouse-buttons/install.sh
  run_cmd ./session-switch/install.sh

  # 启用已安装的系统后台服务（如 swayosd 音量/亮度硬件按键后端、组网守护进程）
  for svc in swayosd-libinput-backend.service tailscaled.service zerotier-one.service; do
    if systemctl list-unit-files "$svc" >/dev/null 2>&1; then
      run_cmd sudo systemctl enable --now "$svc" 2>/dev/null || true
    fi
  done

  # 仅当当前用户已配置公钥时才写入 SSH 禁用密码登录加固，防止新机器尚未传密钥时锁死 SSH
  if [[ -s "$HOME/.ssh/authorized_keys" && -f "$REPO/snapshot/etc/ssh/sshd_config.d/99-hardening.conf" ]]; then
    run_cmd sudo install -D -m 644 "$REPO/snapshot/etc/ssh/sshd_config.d/99-hardening.conf" /etc/ssh/sshd_config.d/99-hardening.conf
  elif (( ! had_sshd )) && dpkg -s openssh-server >/dev/null 2>&1; then
    # 本次才装上 sshd 且还没有公钥：不能写禁用密码的加固，那就先别让它以密码登录方式对外开着
    echo "==> 尚未配置 ~/.ssh/authorized_keys：暂不启用 SSH 服务"
    echo "    放好公钥后重跑 ./bootstrap.sh，或手动执行 sudo systemctl enable --now ssh.socket"
    run_cmd sudo systemctl disable --now ssh.socket ssh.service 2>/dev/null || true
  fi

  echo
  echo "=== [5/6] 可选系统级模块 ==="
  if (( WITH_GAMING )); then
    run_cmd ./gaming-mode/install.sh
  fi
  if (( WITH_ARKNIGHTS )); then
    run_cmd ./arknights/install.sh
  fi

  echo
  echo "=== [6/6] 部署全部用户级软链接与配置 ==="
  run_cmd ./install-user.sh "${user_flags[@]}"

  echo
  echo "============================================================"
  echo "ohMyLinux 从头恢复完成！注销后在 SDDM 选择 Hyprland 或 Plasma 即可使用。"
  echo "  日常备份当前机器状态：./backup.sh"
  echo "  仅刷新用户级软链接：  ./install-user.sh"
  echo "============================================================"
}
