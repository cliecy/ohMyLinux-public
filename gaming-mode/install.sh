#!/usr/bin/env bash
# 安装 / 卸载 Steam Gaming Mode 登录会话（gamescope-session-plus）。
#   ./install.sh            安装（会要求 sudo 密码）
#   ./install.sh --uninstall 卸载系统文件（保留 ~/.config 里的个人设置）
set -euo pipefail
[[ $# -le 1 ]] || exit 2
case "${1:-}" in
  -h|--help) echo "用法：gaming-mode/install.sh --uninstall|--user-only"; exit 0 ;;
  ""|--uninstall|--user-only) ;;
  *) echo "用法：gaming-mode/install.sh --uninstall|--user-only" >&2; exit 2 ;;
esac
[[ $EUID -ne 0 ]] || { echo "请直接以普通用户运行 $0（需要提权处脚本内部会调用 sudo）" >&2; exit 1; }
cd "$(dirname "$0")"

SYSTEM_FILES=(
  usr/bin/gamescope-session-plus
  usr/bin/steamos-session-select
  usr/bin/steamos-update
  usr/share/gamescope-session-plus/gamescope-session-plus
  usr/share/gamescope-session-plus/sessions.d/steam
  usr/lib/systemd/user/gamescope-session-plus@.service
  usr/share/wayland-sessions/gamescope-session-steam.desktop
  etc/gamescope-session-plus/sessions.d/steam
)
USER_CONF="${XDG_CONFIG_HOME:-$HOME/.config}/gamescope-session-plus/sessions.d/steam"

link_user_conf() {
  local src="$PWD/user/gamescope-session-plus/sessions.d/steam"
  if [[ -L "$USER_CONF" && "$(readlink -f "$USER_CONF")" == "$(readlink -f "$src")" ]]; then
    return
  fi
  if [[ -e "$USER_CONF" || -L "$USER_CONF" ]]; then
    local bdir
    bdir="${XDG_STATE_HOME:-$HOME/.local/state}/ohMyLinux/backup-$(date +%Y%m%d-%H%M%S)/gamescope-session-plus/sessions.d"
    mkdir -p "$bdir"
    mv "$USER_CONF" "$bdir/steam"
    echo "已备份原有个人设置到 $bdir/steam"
  fi
  mkdir -p "$(dirname "$USER_CONF")"
  ln -s "$src" "$USER_CONF"
  echo "已链接个人设置：$USER_CONF -> $src"
}

if [[ "${1:-}" == --user-only ]]; then link_user_conf; exit 0; fi
if [[ -e /etc/NIXOS ]]; then
  echo "NixOS 下系统会话与服务已由 nixos/modules/gaming-and-sessions.nix 安装，这里只链接用户级参数。"
  link_user_conf
  systemctl --user daemon-reload 2>/dev/null || true
  echo "完成。注销或按 Super+Ctrl+Alt+Shift+G 即可进入 Steam Gaming Mode。"
  exit 0
fi

if [[ "${1:-}" == "--uninstall" ]]; then
  for f in "${SYSTEM_FILES[@]}"; do sudo rm -fv "/$f"; done
  sudo rmdir --ignore-fail-on-non-empty -p \
    /usr/share/gamescope-session-plus/sessions.d /etc/gamescope-session-plus/sessions.d 2>/dev/null || true
  systemctl --user daemon-reload
  echo "已卸载。个人设置仍在 $USER_CONF"
  exit 0
fi

# Ubuntu 把 gamescope 和 steam 装在 /usr/games，其他发行版在 /usr/bin
for c in gamescope steam; do
  [[ -x /usr/games/$c ]] || command -v "$c" >/dev/null \
    || { echo "缺少 $c：在 ohmylinux.toml 里设 features.gaming = true 后重跑 ./bootstrap.sh" >&2; exit 1; }
done

for f in "${SYSTEM_FILES[@]}"; do
  mode=644; [[ -x "system/$f" ]] && mode=755
  sudo install -D -m "$mode" "system/$f" "/$f"
  echo "已安装 /$f"
done

link_user_conf

systemctl --user daemon-reload

if ! command -v mangoapp >/dev/null; then
  echo
  echo "可选：装上 mangoapp，Steam 快捷菜单里的性能叠加层才能用（Arch、Fedora 的 mangohud 包自带；Ubuntu 要另装 mangoapp 包）"
fi
echo
echo "完成。注销后在 SDDM 的会话列表里选 「Steam Gaming Mode」。"
