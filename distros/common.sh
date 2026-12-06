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
    # NetworkManager 没在运行时 nmcli 会失败，pipefail 下不能让它中断整个脚本
    { nmcli -t -f UUID,TYPE con show 2>/dev/null || true; } | awk -F: '$2=="802-3-ethernet"{print $1}' | while read -r uuid; do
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
    # Arch / Fedora 的 openssh 包不生成主机密钥（要等 sshd 首次启动），没有密钥时 sshd -t 直接失败；
    # sshd 在 /usr/sbin 时普通用户的 PATH 里也找不到，所以按路径判断是否装了
    if [[ -x /usr/sbin/sshd || -x /usr/bin/sshd ]]; then
      run_cmd sudo ssh-keygen -A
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

# 与 NixOS 的 services.zerotierone.joinNetworks 对齐：不光启用服务，还要加入 features.zerotier_networks 里的网络
join_zerotier_networks() {
  local -a nets=()
  mapfile -t nets < <(cfg_get features.zerotier_networks | awk 'NF')
  (( ${#nets[@]} )) || return 0
  if ! systemctl list-unit-files zerotier-one.service >/dev/null 2>&1 || [[ ! -x /usr/sbin/zerotier-cli && ! -x /usr/bin/zerotier-cli ]]; then
    echo "提示：没有装上 ZeroTier，未加入 features.zerotier_networks 里的网络（装好后重跑 ./bootstrap.sh）"
    return 0
  fi
  run_cmd sudo systemctl enable --now zerotier-one.service || true
  if (( ! DRY_RUN )); then
    # 服务刚启动时控制端口还没就绪，zerotier-cli 会直接失败
    local _
    for _ in $(seq 20); do sudo zerotier-cli info >/dev/null 2>&1 && break; sleep 1; done
  fi
  local net
  for net in "${nets[@]}"; do
    if [[ ! $net =~ ^[0-9a-fA-F]{16}$ ]]; then
      echo "警告：ZeroTier 网络 ID 应为 16 位十六进制，已跳过：$net" >&2
      continue
    fi
    echo "==> 加入 ZeroTier 网络 $net"
    run_cmd sudo zerotier-cli join "$net" || echo "警告：加入 ZeroTier 网络 $net 失败，可稍后手动 sudo zerotier-cli join $net" >&2
  done
}

finish_public_fhs_bootstrap() {
  echo
  echo "=== [5/6] ohmylinux.toml 里开启的可选模块 ==="
  cfg_true features.mouse_buttons && run_cmd ./mouse-buttons/install.sh
  cfg_true features.wake_on_lan && setup_wake_on_lan_common
  if cfg_true features.tailscale && systemctl list-unit-files tailscaled.service >/dev/null 2>&1; then
    run_cmd sudo systemctl enable --now tailscaled.service 2>/dev/null || true
  fi
  join_zerotier_networks
  (( WITH_GAMING )) && run_cmd ./gaming-mode/install.sh
  run_cmd sudo udevadm control --reload-rules 2>/dev/null || true

  echo
  echo "=== [6/6] 部署用户层配置与软链接 ==="
  run_cmd ./install-user.sh
}

# 微信输入法（panxuc/fcitx5-wetypex）：上游 Release 同时提供 .deb、.rpm 和 Arch 包，各发行版挑自己那份装。
#   $1  资产文件名的正则（不要匹配到 -legacy 版：那是给老发行版的，依赖 libssl1.1，新系统装不上）
#   其余参数为安装命令，下载好的包路径追加在最后
install_wetypex_release() {
  local asset_re="$1"; shift
  [[ "$(uname -m)" == x86_64 ]] || return 0
  echo "==> 拉取并安装微信输入法 (panxuc/fcitx5-wetypex) ..."
  if (( DRY_RUN )); then
    echo "[dry-run] download latest fcitx5-wetypex release asset, then: $* <包>"
    return 0
  fi
  local url tmp_dir pkg
  url="$(curl -fsSL --connect-timeout 15 https://api.github.com/repos/panxuc/fcitx5-wetypex/releases/latest 2>/dev/null \
    | jq -r --arg re "$asset_re" '.assets[]?.browser_download_url | select(test($re))' | head -n1 || true)"
  if [[ -z "$url" || "$url" != https://github.com/panxuc/fcitx5-wetypex/releases/download/* ]]; then
    echo "警告：未能获取合法的 fcitx5-wetypex 下载地址，将自动使用雾凇拼音作为默认输入法" >&2
    return 0
  fi
  tmp_dir="$(mktemp -d)"
  pkg="$tmp_dir/${url##*/}"
  if curl -fL --connect-timeout 15 --max-time 300 -o "$pkg" "$url"; then
    # apt 以 _apt 用户读本地包，目录和文件都要可读
    chmod 755 "$tmp_dir"; chmod 644 "$pkg"
    "$@" "$pkg" || echo "警告：fcitx5-wetypex 安装失败，将自动使用雾凇拼音作为默认输入法" >&2
  else
    echo "警告：下载 fcitx5-wetypex 失败，将自动使用雾凇拼音作为默认输入法" >&2
  fi
  rm -rf -- "$tmp_dir"
}
