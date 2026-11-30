#!/usr/bin/env bash
# 安装 / 卸载鼠标侧键映射（keyd，需要 sudo）。
#   ./install.sh             安装
#   ./install.sh --uninstall 卸载
set -euo pipefail
cd "$(dirname "$0")"

if [[ -e /etc/NIXOS ]]; then
  echo "NixOS 下鼠标侧键映射已由 nixos/modules/peripherals.nix 直接关联到 /etc/keyd/mpanda.conf，无需手动安装。"
  echo "改完 mouse-buttons/system/etc/keyd/mpanda.conf 后运行 ohmylinux-rebuild 即可生效。"
  exit 0
fi

CONF=/etc/keyd/mpanda.conf

if [[ "${1:-}" == "--uninstall" ]]; then
  sudo rm -fv "$CONF"
  sudo systemctl restart keyd 2>/dev/null || true
  echo "已卸载映射（keyd 本身没卸载）。"
  exit 0
fi

if ! dpkg-query -W -f='${Status}' keyd 2>/dev/null | grep -q "install ok installed"; then
  sudo apt-get install -y keyd
fi
sudo install -D -m 644 system$CONF "$CONF"
sudo systemctl enable keyd
sudo systemctl restart keyd
echo "已安装 $CONF"
