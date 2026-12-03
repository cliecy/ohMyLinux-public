#!/usr/bin/env bash
# 屏幕共享的用户层修补（Kubuntu 与 NixOS 通用，免 sudo，可重复运行），原因见 README.md：
#   1. 关掉 PipeWire 的 X11 提示音模块：它会在注销时把 PipeWire 整个弄崩
#   2. xdg-desktop-portal-hyprland 跟着 PipeWire 重启：它自己不会重连
#   ./screen-share/install.sh          链接配置（PipeWire 部分重新登录或重启 PipeWire 后生效）
#   ./screen-share/install.sh --check  检查配置和当前会话里整条共享链路；有问题时退出码为 1
set -euo pipefail
[[ $# -le 1 ]] || { echo "参数过多（见 --help）" >&2; exit 2; }
[[ $EUID -ne 0 ]] || { echo "请直接以普通用户运行 $0，不要加 sudo" >&2; exit 1; }
cd "$(dirname "$0")" || exit 1
HERE="$PWD"
CONF="${XDG_CONFIG_HOME:-$HOME/.config}"
BACKUP="${XDG_STATE_HOME:-$HOME/.local/state}/ohMyLinux/backup-$(date +%Y%m%d-%H%M%S)"

MODE=install
case "${1:-}" in
  "")        ;;
  --check)   MODE=check ;;
  -h|--help) sed -n '2,6p' "$HERE/install.sh" | sed 's/^# \{0,1\}//'; exit 0 ;;
  *)         echo "未知选项: $1（见 --help）" >&2; exit 2 ;;
esac

PW_SRC="$HERE/pipewire/10-ohmylinux-no-x11-bell.conf"
PW_DST="$CONF/pipewire/pipewire.conf.d/10-ohmylinux-no-x11-bell.conf"
XDPH_UNIT="xdg-desktop-portal-hyprland.service"
XDPH_SRC="$HERE/systemd/xdg-desktop-portal-hyprland-pipewire.conf"
XDPH_DST="$CONF/systemd/user/$XDPH_UNIT.d/10-ohmylinux-pipewire.conf"

link() {
  local src="$1" dst="$2"
  if [[ -L "$dst" && "$(readlink -f "$dst")" == "$(readlink -f "$src")" ]]; then return; fi
  if [[ -e "$dst" || -L "$dst" ]]; then
    mkdir -p "$BACKUP/$(dirname "${dst#"$HOME"/}")"
    mv "$dst" "$BACKUP/${dst#"$HOME"/}"
    echo "已备份原有的 $dst"
  fi
  mkdir -p "$(dirname "$dst")"
  ln -s "$src" "$dst"
  echo "已链接 $dst"
}

have_user_bus() { systemctl --user show-environment >/dev/null 2>&1; }

x11_bell_loaded() { pw-cli ls Module 2>/dev/null | grep -q 'libpipewire-module-x11-bell'; }

# 进程 $1 是否连着当前的 PipeWire（看 PipeWire 记录的对端 pid）
pw_connected() { pw-cli ls Client 2>/dev/null | grep -q "pipewire.sec.pid = \"$1\""; }

unit_pid() {
  local pid
  pid="$(systemctl --user show "$1" -p MainPID --value 2>/dev/null || true)"
  [[ -n $pid && $pid != 0 ]] && echo "$pid"
}

if [[ $MODE == install ]]; then
  echo "==> PipeWire：关掉 X11 提示音模块"
  link "$PW_SRC" "$PW_DST"
  echo "==> xdg-desktop-portal-hyprland：跟着 PipeWire 重启"
  link "$XDPH_SRC" "$XDPH_DST"
  if have_user_bus; then
    systemctl --user daemon-reload
    if x11_bell_loaded; then
      echo "PipeWire 还在用旧配置，重新登录后生效；不想重新登录就执行 systemctl --user restart pipewire（会断一下声音）"
    fi
  else
    echo "未连接到 systemd --user（纯 SSH / 容器环境？），登录桌面后重跑本脚本即可" >&2
  fi
  echo "屏幕共享配置完成。用 ./screen-share/install.sh --check 检查"
  exit 0
fi

# ======================= 检查 =======================
fails=0
ok()   { echo "  [OK]   $*"; }
warn() { echo "  [WARN] $*"; }
fail() { echo "  [FAIL] $*"; fails=$((fails + 1)); }

echo "==> 配置文件"
if [[ "$(readlink -f "$PW_DST" 2>/dev/null)" == "$(readlink -f "$PW_SRC")" ]]; then
  ok "PipeWire 不加载 X11 提示音模块（$PW_DST）"
else
  fail "缺 $PW_DST：注销时 PipeWire 会崩溃，下个会话里共享屏幕失败"
fi
if [[ "$(readlink -f "$XDPH_DST" 2>/dev/null)" == "$(readlink -f "$XDPH_SRC")" ]]; then
  ok "xdg-desktop-portal-hyprland 跟着 PipeWire 重启（$XDPH_DST）"
else
  fail "缺 $XDPH_DST：PipeWire 重启后 Hyprland 里共享屏幕会一直失败"
fi

if ! have_user_bus; then
  echo "  （未连接到 systemd --user，跳过运行状态检查）"
else
  echo "==> PipeWire"
  if [[ "$(systemctl --user show "$XDPH_UNIT" -p BindsTo --value 2>/dev/null)" == *pipewire.service* ]]; then
    ok "systemd 已读到 $XDPH_UNIT 的修补"
  else
    warn "systemd 还没读到 $XDPH_UNIT 的修补，执行 systemctl --user daemon-reload"
  fi
  if ! systemctl --user is-active --quiet pipewire.service; then
    fail "pipewire.service 没在运行（原因看 journalctl --user -b -u pipewire；恢复：systemctl --user reset-failed pipewire.socket pipewire.service && systemctl --user start pipewire.socket pipewire.service）"
  elif x11_bell_loaded; then
    warn "PipeWire 还加载着 X11 提示音模块（旧配置启动的），重新登录或 systemctl --user restart pipewire 后生效"
  else
    ok "PipeWire 在运行，没加载 X11 提示音模块"
  fi

  echo "==> 当前会话的门户"
  if pid="$(unit_pid xdg-desktop-portal.service)"; then
    # -r 不可靠（沙盒里显示可读，实际读会被拒），直接读，失败就跳过
    if portal_env="$(tr '\0' '\n' 2>/dev/null < "/proc/$pid/environ")"; then
      portal_desktop="$(sed -n 's/^XDG_CURRENT_DESKTOP=//p' <<< "$portal_env")"
      if [[ -z ${XDG_CURRENT_DESKTOP:-} || -n ${SSH_CONNECTION:-} ]]; then
        echo "  （当前终端没有本地图形会话上下文，跳过门户桌面比较）"
      elif [[ $portal_desktop == "${XDG_CURRENT_DESKTOP:-}" ]]; then
        ok "门户服务按本会话的桌面（$portal_desktop）选后端"
      else
        fail "门户服务是上一个会话留下的（XDG_CURRENT_DESKTOP=$portal_desktop，当前是 ${XDG_CURRENT_DESKTOP:-空}），执行 systemctl --user restart xdg-desktop-portal"
      fi
    else
      echo "  （读不到门户进程的环境，跳过）"
    fi
  else
    ok "门户服务未运行（第一次用到时由 D-Bus 按本会话的环境拉起）"
  fi

  if [[ -n ${HYPRLAND_INSTANCE_SIGNATURE:-} ]]; then
    if grep -qsx 'org.freedesktop.impl.portal.ScreenCast=hyprland' "$CONF/xdg-desktop-portal/hyprland-portals.conf"; then
      ok "hyprland-portals.conf 把屏幕共享交给 xdg-desktop-portal-hyprland"
    else
      fail "$CONF/xdg-desktop-portal/hyprland-portals.conf 不是仓库里的版本，运行 ./hyprland/install.sh"
    fi
    if pid="$(unit_pid "$XDPH_UNIT")"; then
      if pw_connected "$pid"; then
        ok "xdg-desktop-portal-hyprland 连着当前的 PipeWire"
      else
        fail "xdg-desktop-portal-hyprland 和 PipeWire 断开了，执行 systemctl --user restart $XDPH_UNIT（之后重开用门户注册全局快捷键的程序）"
      fi
    else
      ok "xdg-desktop-portal-hyprland 未运行（第一次共享时由 D-Bus 拉起）"
    fi
  elif [[ ${XDG_CURRENT_DESKTOP:-} == KDE ]]; then
    if systemctl --user is-active --quiet "$XDPH_UNIT"; then
      fail "KDE 里还跑着 xdg-desktop-portal-hyprland（Hyprland 留下的），执行 systemctl --user stop $XDPH_UNIT && systemctl --user restart xdg-desktop-portal"
    else
      ok "没有 Hyprland 留下的门户后端"
    fi
  else
    echo "  （当前不是 Hyprland / KDE 图形会话，跳过）"
  fi
fi

echo
if ((fails)); then
  echo "有 $fails 项不对，按上面的提示处理；配置文件缺失就运行 ./screen-share/install.sh"
  exit 1
fi
echo "屏幕共享配置正常"
