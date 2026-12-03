#!/usr/bin/env bash
# 安装 / 卸载会话切换脚本（需要 sudo）。
#   ./install.sh             安装
#   ./install.sh --uninstall 卸载
set -euo pipefail
[[ $# -le 1 ]] || exit 2
case "${1:-}" in
  -h|--help) echo "用法：session-switch/install.sh --uninstall"; exit 0 ;;
  ""|--uninstall) ;;
  *) echo "用法：session-switch/install.sh --uninstall" >&2; exit 2 ;;
esac
cd "$(dirname "$0")"

if [[ -e /etc/NIXOS ]]; then
  echo "NixOS 下 session-switch 已由 nixos/modules/gaming-and-sessions.nix 声明式集成，无需运行此脚本。"
  exit 0
fi

HELPER=/usr/local/sbin/ohmylinux-session-switch
HOOK=/usr/lib/os-session-select
SUDOERS=/etc/sudoers.d/ohmylinux-session-switch
TMPFILES=/etc/tmpfiles.d/ohmylinux-session-switch.conf

if [[ "${1:-}" == "--uninstall" ]]; then
  sudo rm -fv "$HELPER" "$HOOK" "$SUDOERS" "$TMPFILES" \
    /etc/sddm.conf.d/zz-ohmylinux-oneshot.conf /etc/sddm.conf.d/99-ohmylinux-oneshot.conf
  echo "已卸载。"
  exit 0
fi

TARGET_USER="${SUDO_USER:-$(id -un)}"
if [[ "$TARGET_USER" == "root" ]]; then
  echo "请以普通桌面用户运行 ./install.sh（不要在 root 登录 shell 下运行）" >&2
  exit 1
fi

sudo install -D -m 755 system$HELPER "$HELPER"
sudo install -D -m 755 system$HOOK "$HOOK"
echo "已安装 $HELPER 和 $HOOK"

# 开机自动清理可能因断电/内核崩溃残留的一次性自动登录配置
printf 'r /etc/sddm.conf.d/zz-ohmylinux-oneshot.conf\nr /etc/sddm.conf.d/99-ohmylinux-oneshot.conf\n' \
  | sudo tee "$TMPFILES" >/dev/null
sudo chmod 644 "$TMPFILES"

# 只放行这三个固定参数，不需要密码
tmp="$(mktemp)"
trap 'rm -f "$tmp"' EXIT
for t in hyprland kde gaming; do
  echo "$TARGET_USER ALL=(root) NOPASSWD: $HELPER $t"
done > "$tmp"
sudo visudo -cqf "$tmp"
sudo install -m 440 "$tmp" "$SUDOERS"
echo "已写入 $SUDOERS（用户：$TARGET_USER）"

if grep -qE '^\s*Session(Type)?=' /etc/sddm.conf 2>/dev/null; then
  sudo cp -n /etc/sddm.conf /etc/sddm.conf.ohmylinux-bak
  sudo sed -i -E 's/^(\s*Session(Type)?=)/#\1/' /etc/sddm.conf
  echo "已注释 /etc/sddm.conf 里的 Session 行（原文件备份为 /etc/sddm.conf.ohmylinux-bak）"
fi

echo
echo "完成。Hyprland 里 Super+Ctrl+Alt+Shift+K 进 KDE，Super+Ctrl+Alt+Shift+G 进 Gaming Mode；"
echo "Gaming Mode 里 Steam 的「切换到桌面」直接回 Hyprland。"
