#!/usr/bin/env bash
# Hyprland 桌面（与 KDE Plasma 共存）的用户级配置（Kubuntu 与 NixOS 通用）。
#   ./install.sh    把本目录的配置链接到 ~/.config 和 ~/.local/bin；可重复运行，不需要 sudo。
# 配置是软链接，改 ~/.config/hypr 等处就等于改这个仓库，提交即可。
# 被替换掉的原有文件会移到 ~/.local/state/ohMyLinux/backup-<时间>/，不会删除。
set -euo pipefail
[[ $EUID -ne 0 ]] || { echo "请直接以普通用户运行 $0，不要加 sudo" >&2; exit 1; }
cd "$(dirname "$0")" || exit 1
HERE="$PWD"
CONF="${XDG_CONFIG_HOME:-$HOME/.config}"
BIN="$HOME/.local/bin"
DATA="${XDG_DATA_HOME:-$HOME/.local/share}"
BACKUP="${XDG_STATE_HOME:-$HOME/.local/state}/ohMyLinux/backup-$(date +%Y%m%d-%H%M%S)"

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

echo "==> 检查依赖"
if [[ -e /etc/NIXOS ]]; then
  declare -A PKG=(
    [Hyprland]=hyprland [waybar]=waybar [swaync]=swaynotificationcenter [fuzzel]=fuzzel [wofi]=wofi
    [hypridle]=hypridle [hyprlock]=hyprlock [hyprsunset]=hyprsunset [hyprpicker]=hyprpicker
    [grim]=grim [slurp]=slurp [wl-copy]=wl-clipboard [cliphist]=cliphist [jq]=jq
    [swayosd-server]=swayosd [swaybg]=swaybg [swappy]=swappy
    [alacritty]=alacritty [fcitx5]=fcitx5 [fcitx5-remote]=fcitx5 [socat]=socat
    [wpctl]=wireplumber [pactl]=pulseaudio
    [notify-send]=libnotify [xdpyinfo]=xdpyinfo [flock]=util-linux [ddcutil]=ddcutil [dconf]=dconf
  )
else
  declare -A PKG=(
    [Hyprland]=hyprland [waybar]=waybar [swaync]=sway-notification-center [fuzzel]=fuzzel [wofi]=wofi
    [hypridle]=hypridle [hyprlock]=hyprlock [hyprsunset]=hyprsunset [hyprpicker]=hyprpicker
    [grim]=grim [slurp]=slurp [wl-copy]=wl-clipboard [cliphist]=cliphist [jq]=jq
    [swayosd-server]=swayosd [swaybg]=swaybg [swappy]=swappy
    [alacritty]=alacritty [fcitx5]=fcitx5 [fcitx5-remote]=fcitx5 [socat]=socat
    [wpctl]=wireplumber [pactl]=pulseaudio-utils
    [notify-send]=libnotify-bin [xdpyinfo]=x11-utils [flock]=util-linux [ddcutil]=ddcutil [dconf]=dconf-cli
  )
fi
missing=()
for c in "${!PKG[@]}"; do command -v "$c" >/dev/null || missing+=("${PKG[$c]}"); done
command -v qdbus6 >/dev/null || command -v qdbus >/dev/null || missing+=(qdbus-qt6)
[[ -x /run/current-system/sw/libexec/hyprpolkitagent || -x /usr/libexec/hyprpolkitagent ]] || missing+=(hyprpolkitagent)
PY_CHECK=python3
[[ -x /etc/ohmylinux/hyprpanel-python ]] && PY_CHECK=/etc/ohmylinux/hyprpanel-python
"$PY_CHECK" -c 'import gi; gi.require_version("GtkLayerShell", "0.1")' 2>/dev/null || missing+=(python3-gi gir1.2-gtklayershell-0.1)
if ((${#missing[@]})); then
  echo "缺少以下软件包，配置照样会装好，但相应功能用不了："
  if [[ -e /etc/NIXOS ]]; then
    echo "  请检查 nixos/modules/desktop.nix 并运行 ohmylinux-rebuild（缺少：${missing[*]}）"
  else
    echo "  sudo apt install ${missing[*]}"
  fi
fi
# 配置是 Lua 版（hyprland.lua），Hyprland 0.56 起才认；更老的版本找不到 hyprland.conf 会自己生成一份默认配置
if command -v Hyprland >/dev/null; then
  hypr_ver=$(Hyprland --version 2>/dev/null | sed -nE '1s/^Hyprland ([0-9]+)\.([0-9]+).*/\1 \2/p')
  if [[ -n $hypr_ver ]] && read -r hv_major hv_minor <<<"$hypr_ver" && (( hv_major == 0 && hv_minor < 56 )); then
    echo "警告：Hyprland 是 0.$hv_minor，本仓库的配置是 Lua 版（hyprland.lua），需要 0.56 以上；" >&2
    echo "      Ubuntu 需 26.10 及以后，NixOS 需 26.11 及以后（先运行 ohmylinux-rebuild）" >&2
  fi
fi

echo "==> 配置目录"
for d in hypr waybar swaync fuzzel wofi; do link "$HERE/config/$d" "$CONF/$d"; done
link "$HERE/config/xdg-desktop-portal/hyprland-portals.conf" "$CONF/xdg-desktop-portal/hyprland-portals.conf"

# conf/monitors.lua / conf/env.lua 会读这些状态文件（不存在也不报错），先建好
state="$HOME/.local/state/hypr"
mkdir -p "$state"
touch "$state/monitor-solo.conf" "$state/monitor-layout.conf"
# 旧版 hyprlang 配置用的生成文件，Lua 版改成同名 .lua，留着只会让人看糊涂
rm -f "$state/host-monitors.conf" "$state/gpu.conf"

# 本机专属光标设置，其他机器留空自适应：
# - 显示器分别接在不同显卡上（如一块接 NVIDIA 独显、一块接核显）时关掉硬件光标：
#   跨卡时光标离开的那块屏会残留一个不动的光标
cursor_opts=""
mapfile -t display_cards < <(grep -lx connected /sys/class/drm/card*-*/status 2>/dev/null \
  | sed -E 's#.*/(card[0-9]+)-.*#\1#' | sort -u)
if (( ${#display_cards[@]} > 1 )); then
  cursor_opts+='    no_hardware_cursors = 1,\n'
fi
if [[ -n "$cursor_opts" ]]; then
  printf -- '-- 由 hyprland/install.sh 按本机显示器生成，换了接线方式后重跑 install.sh\nhl.config({\n  cursor = {\n%b  },\n})\n' \
    "$cursor_opts" > "$state/host-monitors.lua"
else
  : > "$state/host-monitors.lua"
fi

if [[ -e /etc/ohmylinux/hypr-gpu.lua ]]; then
  ln -sfn /etc/ohmylinux/hypr-gpu.lua "$state/gpu.lua"
elif [[ ! -e "$state/gpu.lua" ]]; then
  has_nvidia=0; has_igpu=0
  for v in /sys/class/drm/card*/device/vendor; do
    [[ -r "$v" ]] || continue
    case "$(cat "$v")" in
      0x10de) has_nvidia=1 ;;
      0x8086|0x1002) has_igpu=1 ;;
    esac
  done
  [[ -e /dev/nvidia0 ]] && has_nvidia=1
  # 仅纯 NVIDIA 独显直连时写全局 GLX/VAAPI 变量；核显+独显混合笔记本保持空文件（由核显跑合成器防黑屏）
  if (( has_nvidia && ! has_igpu )); then
    printf '%s\n' '-- 由 hyprland/install.sh 生成（纯 NVIDIA 独显直连）' \
      'hl.env("LIBVA_DRIVER_NAME", "nvidia")' \
      'hl.env("__GLX_VENDOR_LIBRARY_NAME", "nvidia")' \
      'hl.env("NVD_BACKEND", "direct")' > "$state/gpu.lua"
  else
    : > "$state/gpu.lua"
  fi
fi

echo "==> 脚本"
for f in bin/*; do
  [[ -f "$f" ]] || continue
  link "$HERE/$f" "$BIN/$(basename "$f")"
done

echo "==> D-Bus 服务"
for f in dbus-1/services/*.service; do
  dst="$DATA/$f"
  want="$(sed "s#@BIN@#$BIN#" "$f")"
  if [[ -f "$dst" && "$(cat "$dst")" == "$want" ]]; then continue; fi
  if [[ -e "$dst" ]]; then
    mkdir -p "$BACKUP/$(dirname "${dst#"$HOME"/}")"; mv "$dst" "$BACKUP/${dst#"$HOME"/}"
  fi
  mkdir -p "$(dirname "$dst")"; printf '%s\n' "$want" > "$dst"
  echo "已写入 $dst"
done

echo "==> systemd 用户服务"
[[ -L "$CONF/systemd/user/hyprsunset.service.d" ]] && rm -f "$CONF/systemd/user/hyprsunset.service.d"
MASK=(waybar.service mako.service swaync.service hypridle.service hyprpaper.service
      hyprpolkitagent.service hyprsunset.service
      gnome-keyring-daemon.service gnome-keyring-daemon.socket)
# 连不上 systemd --user 总线时不硬断（纯 SSH 新用户 / 容器里还没有会话管理器）
if systemctl --user show-environment >/dev/null 2>&1; then
  for u in "${MASK[@]}"; do
    [[ "$(readlink "$CONF/systemd/user/$u" 2>/dev/null)" == /dev/null ]] || systemctl --user mask "$u"
  done
  systemctl --user daemon-reload
else
  echo "未连接到 systemd --user（纯 SSH / 容器环境？），跳过服务 mask 与重载，登录桌面后重跑本脚本即可" >&2
fi

echo "==> Hyprland 专用的 GTK 设置"
link "$HERE/dconf/hyprland.profile" "$CONF/dconf/hyprland.profile"
if [[ -e "$CONF/dconf/hyprland" ]]; then
  :
elif ! command -v dconf >/dev/null; then
  echo "未找到 dconf，跳过导入（装好 dconf-cli 后重跑本脚本）" >&2
else
  tmp="$(mktemp)"; echo user-db:hyprland > "$tmp"
  DCONF_PROFILE="$tmp" dconf load / < dconf/hyprland.ini \
    || echo "警告：导入 GTK 设置失败，稍后可重跑本脚本" >&2
  rm -f "$tmp"
  [[ -e "$CONF/dconf/hyprland" ]] && echo "已导入 $CONF/dconf/hyprland"
fi

if [[ -n "${HYPRLAND_INSTANCE_SIGNATURE:-}" ]]; then
  hyprctl reload >/dev/null && echo "==> 已重新加载 Hyprland 配置"
fi
echo
echo "完成。登录界面选 Hyprland 会话即可使用。"
