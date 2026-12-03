#!/usr/bin/env bash
# KDE Plasma 6 的用户层配置（Kubuntu 与 NixOS 通用，免 sudo，可重复运行）：
#   1. KWin Wayland 输入法用 Fcitx 5；XWayland 程序靠 environment.d 里的 XMODIFIERS
#   2. 鼠标侧键在 KDE 里的功能（仅 ohmylinux.toml 里 features.mouse_buttons = true 时；
#      侧键本身由 keyd 改成 Super+Tab / Super，见 mouse-buttons/）
#        前侧键 Super+Tab → 桌面总览（再按一次关掉）；不再兼任「遍历窗口」，那个留给 Alt+Tab
#        后侧键 = 按住 Super → 按住 + 左键拖动 = 移动窗口，按住 + 右键拖动 = 调整大小，单按 = 应用启动器
#   3. Plasma 启动时清掉 Hyprland 留在 systemd 用户环境里的变量和门户服务（见 plasma-env/ 里的说明）
#   ./kde/install.sh          写入（KDE 正在运行时立即生效）
#   ./kde/install.sh --check  只检查，不改任何东西；有问题时退出码为 1
set -euo pipefail
[[ $# -le 1 ]] || exit 2
[[ $EUID -ne 0 ]] || { echo "请直接以普通用户运行 $0，不要加 sudo" >&2; exit 1; }
cd "$(dirname "$0")" || exit 1
HERE="$PWD"
REPO="$(dirname "$HERE")"
# shellcheck source=scripts/config.sh
source "$REPO/scripts/config.sh"
CONF="${XDG_CONFIG_HOME:-$HOME/.config}"
BACKUP="${XDG_STATE_HOME:-$HOME/.local/state}/ohMyLinux/backup-$(date +%Y%m%d-%H%M%S)"

MODE=install
case "${1:-}" in
  "")        ;;
  --check)   MODE=check ;;
  -h|--help) sed -n '2,10p' "$HERE/install.sh" | sed 's/^# \{0,1\}//'; exit 0 ;;
  *)         echo "未知选项: $1（见 --help）" >&2; exit 2 ;;
esac

# XWayland 程序的输入法变量，Hyprland 里也要用，不依赖 KDE 是否装好
if [[ $MODE == install && -f "$REPO/templates/config/environment.d/90-fcitx5.conf" ]]; then
  mkdir -p "$CONF/environment.d"
  cp -a "$REPO/templates/config/environment.d/90-fcitx5.conf" "$CONF/environment.d/90-fcitx5.conf"
fi

if ! command -v kwriteconfig6 >/dev/null || ! command -v kreadconfig6 >/dev/null; then
  echo "没有 kwriteconfig6 / kreadconfig6（KDE Plasma 6 没装？），跳过 KDE 配置" >&2
  [[ $MODE == check ]] && exit 1
  exit 0
fi

WANT_MOUSE=0
cfg_true features.mouse_buttons && WANT_MOUSE=1
FRONT_KEY="Meta+Tab"   # keyd 把前侧键发成这个（mouse-buttons/install.sh 生成的配置里的 M-tab）
KEYD_CONF=/etc/keyd/ohmylinux-side-buttons.conf
ENV_SCRIPT="ohmylinux-drop-hyprland-env.sh"
# Hyprland 推进 systemd 用户环境、但在 KDE 里是错的变量（来源：hyprland/config/hypr/conf/autostart.lua）
HYPR_ONLY_VARS=(HYPRLAND_INSTANCE_SIGNATURE DCONF_PROFILE QT_IM_MODULE)

fcitx_desktop="/usr/share/applications/org.fcitx.Fcitx5.desktop"
if [[ -f /run/current-system/sw/share/applications/org.fcitx.Fcitx5.desktop ]] || [[ -e /etc/NIXOS ]]; then
  fcitx_desktop="/run/current-system/sw/share/applications/org.fcitx.Fcitx5.desktop"
fi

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

has_owner() {
  busctl --user call org.freedesktop.DBus /org/freedesktop/DBus org.freedesktop.DBus \
    NameHasOwner s "$1" 2>/dev/null | grep true >/dev/null
}

# ---- 全局快捷键 ----
# KDE 运行时 kglobalaccel 在 kwin_wayland 进程里，直接改 kglobalshortcutsrc 会被它写回覆盖，
# 所以走它的 D-Bus 接口（和系统设置一样，KWin 会马上收到新快捷键）；
# KDE 没在运行（在 Hyprland / TTY 里跑）就直接改文件，下次登录 KDE 时生效。

# KGlobalAccel 的 D-Bus 接口用 Qt::Key | Qt::KeyboardModifier 的整数表示按键
qt_key() {
  local parts mods key code=0 m
  IFS=+ read -ra parts <<<"$1"
  key="${parts[-1]}"
  mods=("${parts[@]:0:${#parts[@]}-1}")
  for m in "${mods[@]}"; do
    case "$m" in
      Meta)  code=$((code | 0x10000000)) ;;
      Alt)   code=$((code | 0x08000000)) ;;
      Ctrl)  code=$((code | 0x04000000)) ;;
      Shift) code=$((code | 0x02000000)) ;;
      *) echo "qt_key: 不认识的修饰键 $m" >&2; return 1 ;;
    esac
  done
  case "$key" in
    Tab)   code=$((code | 0x01000001)) ;;
    [A-Z]) code=$((code | $(printf '%d' "'$key"))) ;;
    *) echo "qt_key: 不认识的按键 $key" >&2; return 1 ;;
  esac
  echo "$code"
}

# 每行输出一个快捷键序列（4 个整数，用空格分隔）
dbus_keys() {
  local out
  out="$(busctl --user call org.kde.kglobalaccel /kglobalaccel org.kde.KGlobalAccel \
    shortcutKeys as 4 "$1" "$2" "" "")" || return 1
  # 输出形如：a(ai) 2 4 150994945 0 0 0 4 285212673 0 0 0
  # shellcheck disable=SC2086
  set -- $out
  shift 2
  while (($# >= 5)); do
    echo "$2 $3 $4 $5"
    shift 5
  done
}

dbus_set_keys() {
  local comp="$1" action="$2" seq ints args=()
  shift 2
  for seq in "$@"; do
    read -ra ints <<<"$seq"
    args+=(4 "${ints[@]}")
  done
  busctl --user call org.kde.kglobalaccel /kglobalaccel org.kde.KGlobalAccel \
    setForeignShortcutKeys 'asa(ai)' 4 "$comp" "$action" "" "" "$#" "${args[@]}"
}

has_shortcut() {
  local comp="$1" action="$2" combo="$3"
  if has_owner org.kde.kglobalaccel; then
    dbus_keys "$comp" "$action" | grep -xF "$(qt_key "$combo") 0 0 0" >/dev/null
  else
    kreadconfig6 --file kglobalshortcutsrc --group "$comp" --key "$action" \
      | cut -d, -f1 | tr '\t' '\n' | grep -xF "$combo" >/dev/null
  fi
}

# shortcut_edit add|remove <组件> <动作> <按键>：只增删这一个键，动作上的其他快捷键保持不变
shortcut_edit() {
  local op="$1" comp="$2" action="$3" combo="$4"
  if [[ $op == add ]] && has_shortcut "$comp" "$action" "$combo"; then return; fi
  if [[ $op == remove ]] && ! has_shortcut "$comp" "$action" "$combo"; then return; fi

  if has_owner org.kde.kglobalaccel; then
    local target seqs=() kept=() s
    target="$(qt_key "$combo") 0 0 0"
    mapfile -t seqs < <(dbus_keys "$comp" "$action")
    for s in "${seqs[@]}"; do
      [[ $s == "$target" ]] || kept+=("$s")
    done
    [[ $op == add ]] && kept+=("$target")
    dbus_set_keys "$comp" "$action" "${kept[@]}"
  else
    local cur keys rest arr=() kept=() k
    cur="$(kreadconfig6 --file kglobalshortcutsrc --group "$comp" --key "$action")"
    if [[ $cur == *,* ]]; then keys="${cur%%,*}"; rest="${cur#*,}"; else keys="$cur"; rest="none,$action"; fi
    IFS=$'\t' read -ra arr <<<"$keys"
    for k in "${arr[@]}"; do
      [[ $k == "$combo" || $k == none || -z $k ]] || kept+=("$k")
    done
    [[ $op == add ]] && kept+=("$combo")
    ((${#kept[@]})) || kept=(none)
    kwriteconfig6 --file kglobalshortcutsrc --group "$comp" --key "$action" "$(IFS=$'\t'; echo "${kept[*]}"),$rest"
  fi
  if [[ $op == add ]]; then echo "已把 $combo 加到 $comp「$action」"; else echo "已把 $combo 从 $comp「$action」移除"; fi
}

kwin_reconfigure() {
  has_owner org.kde.KWin && busctl --user call org.kde.KWin /KWin org.kde.KWin reconfigure >/dev/null 2>&1 || true
}

# ======================= 写入 =======================
if [[ $MODE == install ]]; then
  echo "==> KWin Wayland 输入法 = Fcitx 5"
  kwriteconfig6 --file kwinrc --group Wayland --key InputMethod "$fcitx_desktop"
  echo "已设置 $fcitx_desktop"

  echo "==> 鼠标侧键"
  if ((WANT_MOUSE)); then
    # 同一个键在 kglobalaccel 里只能属于一个动作，先从「遍历窗口」上摘下来再给「桌面总览」
    shortcut_edit remove kwin "Walk Through Windows" "$FRONT_KEY"
    shortcut_edit add kwin "Overview" "$FRONT_KEY"
    if [[ "$(kreadconfig6 --file kwinrc --group Plugins --key overviewEnabled --default true)" != true ]]; then
      kwriteconfig6 --file kwinrc --group Plugins --key overviewEnabled --type bool true
      echo "已重新启用「桌面总览」效果"
    fi
    # 后侧键：以下都是 Plasma 6 的默认值，写死是为了在系统设置里被改掉后，重跑本脚本能恢复
    kwriteconfig6 --file kwinrc --group MouseBindings --key CommandAllKey Meta
    kwriteconfig6 --file kwinrc --group MouseBindings --key CommandAll1 "Activate, raise and move"
    kwriteconfig6 --file kwinrc --group MouseBindings --key CommandAll3 "Activate, raise and resize"
    kwin_reconfigure
    echo "前侧键 = 桌面总览；后侧键 = Super（按住拖动移动 / 调整窗口，单按打开启动器）"
  else
    echo "没开 features.mouse_buttons，KDE 快捷键保持原样"
  fi

  echo "==> Plasma 启动时清理 Hyprland 残留的环境变量"
  link "$HERE/plasma-env/$ENV_SCRIPT" "$CONF/plasma-workspace/env/$ENV_SCRIPT"

  echo "KDE 配置完成。用 ./kde/install.sh --check 检查"
  exit 0
fi

# ======================= 检查 =======================
fails=0
ok()   { echo "  [OK]   $*"; }
warn() { echo "  [WARN] $*"; }
fail() { echo "  [FAIL] $*"; fails=$((fails + 1)); }

echo "==> 输入法"
im="$(kreadconfig6 --file kwinrc --group Wayland --key InputMethod)"
if [[ -z $im ]]; then
  fail "kwinrc 没设 [Wayland] InputMethod，KDE Wayland 下 fcitx5 不会被 KWin 拉起"
elif [[ ! -f $im ]]; then
  fail "kwinrc 的 InputMethod 指向不存在的文件：$im"
elif [[ $im != "$fcitx_desktop" ]]; then
  warn "InputMethod 是 $im，不是本机的 $fcitx_desktop"
else
  ok "KWin 输入法 = $im"
fi
if grep -qs '^XMODIFIERS=@im=fcitx' "$CONF/environment.d/90-fcitx5.conf"; then
  ok "environment.d 里有 XMODIFIERS=@im=fcitx（XWayland 程序用）"
else
  fail "缺 $CONF/environment.d/90-fcitx5.conf（XWayland 程序打不了中文）"
fi

echo "==> 鼠标侧键"
if ((WANT_MOUSE)); then
  if grep -qs '^mouse2 = M-tab' "$KEYD_CONF"; then
    ok "keyd 侧键映射已写入（$KEYD_CONF）"
  else
    warn "没有 $KEYD_CONF，或前侧键不是 Super+Tab（运行 ./mouse-buttons/install.sh；NixOS 上先 ohmylinux-rebuild）"
  fi
  src="配置文件"; has_owner org.kde.kglobalaccel && src="正在运行的 KDE"
  if has_shortcut kwin "Overview" "$FRONT_KEY"; then
    ok "前侧键 $FRONT_KEY = 桌面总览（$src）"
  else
    fail "$FRONT_KEY 没绑到「桌面总览」（$src）"
  fi
  if has_shortcut kwin "Walk Through Windows" "$FRONT_KEY"; then
    fail "$FRONT_KEY 还绑在「遍历窗口」上，会和桌面总览抢键"
  fi
  if [[ "$(kreadconfig6 --file kwinrc --group Plugins --key overviewEnabled --default true)" != true ]]; then
    fail "「桌面总览」效果被关掉了"
  fi
  mod="$(kreadconfig6 --file kwinrc --group MouseBindings --key CommandAllKey --default Meta)"
  b1="$(kreadconfig6 --file kwinrc --group MouseBindings --key CommandAll1 --default "Activate, raise and move")"
  b3="$(kreadconfig6 --file kwinrc --group MouseBindings --key CommandAll3 --default "Activate, raise and resize")"
  if [[ $mod == Meta && $b1 == *move* && $b3 == *resize* ]]; then
    ok "后侧键（Super）+ 左键拖动 = 移动，+ 右键拖动 = 调整大小"
  else
    fail "窗口修饰键是 $mod、左键 $b1、右键 $b3，后侧键拖动窗口不对"
  fi
else
  echo "  （没开 features.mouse_buttons，跳过）"
fi

echo "==> 会话环境"
env_link="$CONF/plasma-workspace/env/$ENV_SCRIPT"
if [[ "$(readlink -f "$env_link" 2>/dev/null)" == "$(readlink -f "$HERE/plasma-env/$ENV_SCRIPT")" ]]; then
  ok "Plasma 启动时会清掉 Hyprland 残留变量（$env_link）"
else
  fail "缺 $env_link：Hyprland 注销后再进 KDE，会带进 ${HYPR_ONLY_VARS[*]}"
fi
# 只在 KDE 会话里检查（Hyprland 的 XDG_CURRENT_DESKTOP 是 Hyprland:KDE）
if [[ "${XDG_CURRENT_DESKTOP:-}" == KDE ]]; then
  sysenv="$(systemctl --user show-environment 2>/dev/null || true)"
  env_bad=0
  for v in "${HYPR_ONLY_VARS[@]}" GTK_IM_MODULE; do
    where=()
    [[ -n "${!v:-}" ]] && where+=("本会话")
    grep -q "^$v=" <<<"$sysenv" && where+=("systemd 用户环境")
    ((${#where[@]})) || continue
    env_bad=1
    case "$v" in
      QT_IM_MODULE|GTK_IM_MODULE) warn "$v 在 ${where[*]} 里设了：KDE Wayland 下应该留空，让程序走 Wayland 输入法协议" ;;
      *) fail "$v 在 ${where[*]} 里设了：这是 Hyprland 的变量，不该出现在 KDE 里" ;;
    esac
  done
  ((env_bad)) || ok "KDE 会话里没有 Hyprland 专用变量"
else
  echo "  （当前不是 KDE 会话，跳过会话环境检查）"
fi

echo
if ((fails)); then
  echo "有 $fails 项不对，运行 ./kde/install.sh 修复"
  exit 1
fi
echo "KDE 配置正常"
