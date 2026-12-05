# shellcheck shell=bash disable=SC2154
# 各 FHS 发行版适配层共享的通用步骤（由 distros/<id>/bootstrap.sh 加载）。

setup_wake_on_lan_common() {
  echo "==> 开启所有有线网卡的局域网唤醒 (Wake-on-LAN: MagicPacket)"
  local ethtool_bin
  ethtool_bin="$(command -v ethtool 2>/dev/null || echo /usr/sbin/ethtool)"
  if (( DRY_RUN )); then
    echo "[dry-run] write /etc/udev/rules.d/81-wol.rules & /etc/NetworkManager/conf.d/90-wake-on-lan.conf"
    return
  fi
  printf 'ACTION=="add", SUBSYSTEM=="net", KERNEL=="en*|eth*", RUN+="%s -s %%k wol g"\n' "$ethtool_bin" \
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
  local nic_path
  for nic_path in /sys/class/net/en* /sys/class/net/eth*; do
    [[ -e "$nic_path" ]] || continue
    sudo "$ethtool_bin" -s "$(basename "$nic_path")" wol g 2>/dev/null || true
  done
}

install_flatpaks_from_config() {
  local -a flatpak_pkgs=()
  mapfile -t flatpak_pkgs < <(cfg_get packages.flatpak | awk 'NF')
  if (( ${#flatpak_pkgs[@]} )) && command -v flatpak >/dev/null 2>&1; then
    echo "==> 配置 Flathub 并安装 ohmylinux.toml 指定的 Flatpak 应用"
    run_cmd flatpak remote-add --user --if-not-exists flathub https://dl.flathub.org/repo/flathub.flatpakrepo || true
    local fp
    for fp in "${flatpak_pkgs[@]}"; do
      flatpak info "$fp" >/dev/null 2>&1 && continue
      run_cmd flatpak install --user -y --noninteractive flathub "$fp" || true
    done
  fi
}

apply_common_system_rules() {
  local admin_group="${1:-wheel}"
  run_cmd sudo install -D -m 644 "$REPO/system/etc/systemd/zram-generator.conf" /etc/systemd/zram-generator.conf
  run_cmd sudo install -D -m 644 "$REPO/system/etc/sysctl.d/99-zram-swappiness.conf" /etc/sysctl.d/99-zram-swappiness.conf
  run_cmd sudo sysctl --system >/dev/null 2>&1 || true

  if [[ ! -f /etc/modules-load.d/i2c-dev.conf ]]; then
    if (( DRY_RUN )); then
      echo "[dry-run] write /etc/modules-load.d/i2c-dev.conf && modprobe i2c-dev"
    else
      printf 'i2c-dev\n' | sudo tee /etc/modules-load.d/i2c-dev.conf >/dev/null
      sudo modprobe i2c-dev 2>/dev/null || true
    fi
  fi

  if [[ -e /sys/class/powercap/intel-rapl:0 ]]; then
    if (( DRY_RUN )); then
      echo "[dry-run] install /etc/udev/rules.d/99-powercap.rules (group=$admin_group)"
    else
      local tmp
      tmp="$(mktemp)"
      sed "s/chgrp sudo/chgrp $admin_group/g" "$REPO/system/etc/udev/rules.d/99-powercap.rules" > "$tmp"
      sudo install -D -m 644 "$tmp" /etc/udev/rules.d/99-powercap.rules
      rm -f "$tmp"
    fi
  fi

  run_cmd ./session-switch/install.sh
  if systemctl list-unit-files swayosd-libinput-backend.service >/dev/null 2>&1; then
    run_cmd sudo systemctl enable --now swayosd-libinput-backend.service 2>/dev/null || true
  fi
}

setup_ssh_hardening_common() {
  local ssh_unit="${1:-sshd.service}"
  if [[ -s "$HOME/.ssh/authorized_keys" ]]; then
    run_cmd sudo install -D -m 644 "$REPO/system/etc/ssh/sshd_config.d/10-ohmylinux-hardening.conf" /etc/ssh/sshd_config.d/10-ohmylinux-hardening.conf
    if command -v sshd >/dev/null 2>&1; then
      run_cmd sudo sshd -t
    fi
    run_cmd sudo systemctl enable --now "$ssh_unit" 2>/dev/null || true
    if systemctl is-active --quiet "$ssh_unit" 2>/dev/null; then
      run_cmd sudo systemctl reload "$ssh_unit" 2>/dev/null || true
    fi
  else
    echo "==> 尚未配置 ~/.ssh/authorized_keys：暂不启用 SSH 服务（放好公钥后重跑 ./bootstrap.sh）"
  fi
}

finish_public_fhs_bootstrap() {
  echo
  echo "=== [5/6] ohmylinux.toml 里开启的可选模块 ==="
  cfg_true features.mouse_buttons && run_cmd ./mouse-buttons/install.sh
  cfg_true features.wake_on_lan && setup_wake_on_lan_common
  if cfg_true features.tailscale && systemctl list-unit-files tailscaled.service >/dev/null 2>&1; then
    run_cmd sudo systemctl enable --now tailscaled.service 2>/dev/null || true
  fi
  if [[ -n "$(cfg_get features.zerotier_networks)" ]] && systemctl list-unit-files zerotier-one.service >/dev/null 2>&1; then
    run_cmd sudo systemctl enable --now zerotier-one.service 2>/dev/null || true
  fi
  (( WITH_GAMING )) && run_cmd ./gaming-mode/install.sh
  run_cmd sudo udevadm control --reload-rules 2>/dev/null || true

  echo
  echo "=== [6/6] 部署用户层配置与软链接 ==="
  run_cmd ./install-user.sh
}
