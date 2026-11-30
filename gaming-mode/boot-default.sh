#!/usr/bin/env bash
# 设置开机默认进哪个会话（Kubuntu / NixOS 通用，需要 sudo）。
#   ./boot-default.sh gaming    开机自动登录 Steam Gaming Mode（不用输密码）
#   ./boot-default.sh desktop   恢复原样：开机停在 SDDM 登录界面
#   ./boot-default.sh status    查看当前设置
#
# 实现：写 /etc/sddm.conf.d/zz-ohmylinux-autologin.conf。
#   - 文件名字典序排在 session-switch 的 zz-ohmylinux-oneshot.conf 之前，
#     所以 Steam「切换到桌面」/ Hyprland 快捷键写的一次性配置仍然优先，照样能切到 Hyprland / KDE；
#   - Relogin=false：只在 SDDM 启动（开机）时自动登录一次；从桌面注销或 Gaming Mode 反复崩溃退出后
#     回到登录界面，不会被拉回 Gaming Mode 形成死循环；
#   - 不能写进 /etc/sddm.conf（NixOS 上也不要用 services.displayManager.autoLogin）：
#     那里的 [Autologin] 优先级最高，会盖掉一次性配置，「切换到桌面」就回不去了。
set -euo pipefail

CONF=/etc/sddm.conf.d/zz-ohmylinux-autologin.conf
SESSION=gamescope-session-steam.desktop
SESSION_DIRS=(/run/current-system/sw/share/wayland-sessions /usr/share/wayland-sessions)

status() {
  if [[ -f "$CONF" ]] && grep -q "^Session=$SESSION" "$CONF"; then
    echo "开机默认：Steam Gaming Mode（$(sed -n 's/^User=//p' "$CONF") 自动登录）"
  else
    echo "开机默认：SDDM 登录界面"
  fi
}

case "${1:-}" in
  gaming)
    [[ $EUID -ne 0 ]] || { echo "请以普通桌面用户运行（脚本内部会调用 sudo）" >&2; exit 1; }
    found=0
    for d in "${SESSION_DIRS[@]}"; do [[ -f "$d/$SESSION" ]] && found=1; done
    if (( !found )); then
      echo "找不到 $SESSION：先装好 Gaming Mode（ohmylinux.toml 里设 features.gaming = true 后重跑 ./bootstrap.sh）" >&2
      exit 1
    fi
    command -v ohmylinux-session-switch >/dev/null 2>&1 || [[ -x /usr/local/sbin/ohmylinux-session-switch ]] ||
      echo "警告：没装 session-switch，Steam 的「切换到桌面」只会回到登录界面（不影响开机进 Gaming Mode）" >&2
    sudo install -d -m 755 "$(dirname "$CONF")"
    printf '# 由 ohMyLinux gaming-mode/boot-default.sh 生成；恢复登录界面：boot-default.sh desktop\n[Autologin]\nUser=%s\nSession=%s\nRelogin=false\n' \
      "$(id -un)" "$SESSION" | sudo tee "$CONF" >/dev/null
    sudo chmod 644 "$CONF"
    status
    echo "回桌面：Gaming Mode 里 Steam 菜单 →「切换到桌面」进 Hyprland；下次开机仍回到 Gaming Mode。"
    ;;
  desktop)
    sudo rm -f "$CONF"
    status
    ;;
  status|"")
    status
    ;;
  *)
    sed -n '2,5p' "$0" | sed 's/^# \{0,1\}//'
    exit 2
    ;;
esac
