#!/usr/bin/env bash
set -euo pipefail

REFRESH_FCITX5=0

usage() {
  cat <<'EOF'
用法：./fcitx5/install.sh [选项]
  --refresh-fcitx5   按 ohmylinux.toml 的 [input] 重写 ~/.config/fcitx5/profile
EOF
}

while (($#)); do
  case "$1" in
    --refresh-fcitx5) REFRESH_FCITX5=1 ;;
    -h|--help)        usage; exit 0 ;;
    *) echo "未知选项: $1" >&2; usage >&2; exit 2 ;;
  esac
  shift
done

[[ $EUID -ne 0 ]] || { echo "请直接以普通用户运行 $0，不要加 sudo" >&2; exit 1; }

HERE="$(cd "$(dirname "$0")" && pwd)"
REPO="$(cd "$HERE/.." && pwd)"
CONF="${XDG_CONFIG_HOME:-$HOME/.config}"
DATA="${XDG_DATA_HOME:-$HOME/.local/share}"
RIME_DIR="$DATA/fcitx5/rime"

# shellcheck source=../scripts/config.sh
source "$REPO/scripts/config.sh"

# XWayland 程序所需的环境变量（Wayland 原生程序由合成器协议接入，不设全局 GTK/QT_IM_MODULE）
if [[ -f "$HERE/environment.d/90-fcitx5.conf" ]]; then
  mkdir -p "$CONF/environment.d"
  if [[ ! -f "$CONF/environment.d/90-fcitx5.conf" ]]; then
    cp -a "$HERE/environment.d/90-fcitx5.conf" "$CONF/environment.d/90-fcitx5.conf"
  fi
fi

WANT_RIME=0; WANT_WETYPE=0; WANT_MOZC=0
cfg_true input.rime && WANT_RIME=1
cfg_true input.wetype && WANT_WETYPE=1
cfg_true input.mozc && WANT_MOZC=1
(( WANT_RIME )) && mkdir -p "$RIME_DIR"

# NixOS 下 rime-ice 由系统包提供；FHS 发行版下自动拉取上游词库
if (( WANT_RIME )) && [[ ! -e /etc/NIXOS ]]; then
  if [[ -d "$RIME_DIR/.git" ]]; then
    git -C "$RIME_DIR" pull --ff-only --quiet 2>/dev/null || true
  elif [[ ! -f "$RIME_DIR/rime_ice.schema.yaml" ]]; then
    echo "正在拉取雾凇拼音上游词库 (iDvel/rime-ice) ..."
    tmp_rime="$(mktemp -d)"
    if git clone --depth 1 --quiet https://github.com/iDvel/rime-ice.git "$tmp_rime/rime-ice"; then
      cp -a "$tmp_rime/rime-ice/." "$RIME_DIR/"
      echo "已部署 rime-ice 词库"
    else
      echo "警告：拉取 rime-ice 失败，稍后可重跑 ./fcitx5/install.sh" >&2
    fi
    rm -rf "$tmp_rime"
  fi
fi

if (( WANT_RIME )); then
  # 方案列表只在本机还没有时写入，不覆盖用户自己的改动
  [[ -f "$RIME_DIR/default.custom.yaml" ]] || cp -a "$HERE/rime/default.custom.yaml" "$RIME_DIR/"
  # 万象语言模型的参数只在下载了模型时才需要
  if cfg_true input.rime_gram && [[ ! -f "$RIME_DIR/rime_ice.custom.yaml" ]]; then
    cp -a "$HERE/rime/rime_ice.custom.yaml" "$RIME_DIR/"
  fi
fi

if (( WANT_RIME )) && cfg_true input.rime_gram && [[ ! -f "$RIME_DIR/wanxiang-lts-zh-hans.gram" ]]; then
  echo "正在下载万象语言模型 wanxiang-lts-zh-hans.gram ..."
  gram_part="$RIME_DIR/wanxiang-lts-zh-hans.gram.part"
  if curl -fL --connect-timeout 15 -o "$gram_part" \
    "https://github.com/amzxyz/RIME-LMDG/releases/download/LTS/wanxiang-lts-zh-hans.gram"; then
    mv -f "$gram_part" "$RIME_DIR/wanxiang-lts-zh-hans.gram"
  else
    rm -f "$gram_part"
    echo "警告：下载万象语言模型失败" >&2
  fi
fi

mkdir -p "$CONF/fcitx5/conf"
if [[ -d "$HERE/conf" ]]; then
  for f in "$HERE"/conf/*; do
    [[ -f "$f" && ! -f "$CONF/fcitx5/conf/$(basename "$f")" ]] && cp -a "$f" "$CONF/fcitx5/conf/"
  done
fi
[[ -f "$HERE/config" && ! -f "$CONF/fcitx5/config" ]] \
  && cp -a "$HERE/config" "$CONF/fcitx5/config"

if [[ ! -f "$CONF/fcitx5/profile" ]] || (( REFRESH_FCITX5 )); then
  # fcitx5 退出时会把内存里的旧输入法组写回磁盘，改 profile 前必须先等它彻底退出
  was_running=0
  # NixOS 上进程名是 .fcitx5-wrapped
  if pgrep -u "$UID" -x 'fcitx5|\.fcitx5-wrapped' >/dev/null 2>&1; then
    was_running=1
    fcitx5-remote -e >/dev/null 2>&1 || pkill -u "$UID" -x 'fcitx5|\.fcitx5-wrapped' || true
    for _ in 1 2 3 4 5 6 7 8 9 10; do
      pgrep -u "$UID" -x 'fcitx5|\.fcitx5-wrapped' >/dev/null 2>&1 || break
      sleep 0.2
    done
    if pgrep -u "$UID" -x 'fcitx5|\.fcitx5-wrapped' >/dev/null; then echo "fcitx5 仍在运行，保留 profile" >&2; exit 1; fi
  fi

  has_wetypex=0
  if [[ -f /usr/share/fcitx5/inputmethod/wetypex.conf ]] \
    || [[ -f /usr/local/share/fcitx5/inputmethod/wetypex.conf ]] \
    || [[ -f /run/current-system/sw/share/fcitx5/inputmethod/wetypex.conf ]]; then
    has_wetypex=1
    # 新版 fcitx5-wetypex 装好后还要由用户自己下载微信输入法原版运行时（并同意上游许可）才能打字；
    # 运行时没就绪前不把它设为默认输入法，否则一登录就是一个打不出字的输入法
    if command -v fcitx5-wetypex-setup >/dev/null 2>&1 && ! fcitx5-wetypex-setup --check >/dev/null 2>&1; then
      has_wetypex=0
      echo "提示：微信输入法已安装，但还没准备运行时，这次先不把它加进输入法组。准备好后重新生成："
      echo "  fcitx5-wetypex-setup --download --accept-upstream-license"
      echo "  ./fcitx5/install.sh --refresh-fcitx5"
    fi
  fi

  # 输入法组：英文键盘 + 选中的引擎；默认引擎依次取 微信输入法 / 雾凇拼音 / 拼音
  ims=(keyboard-us)
  (( WANT_WETYPE && has_wetypex )) && ims+=(wetypex)
  (( WANT_RIME )) && ims+=(rime)
  (( WANT_RIME )) || ims+=(pinyin)
  (( WANT_MOZC )) && ims+=(mozc)
  {
    printf '[Groups/0]\nName=默认\nDefault Layout=us\nDefaultIM=%s\n' "${ims[1]}"
    for i in "${!ims[@]}"; do
      printf '\n[Groups/0/Items/%d]\nName=%s\n' "$i" "${ims[$i]}"
    done
    printf '\n[GroupOrder]\n0=默认\n'
  } > "$CONF/fcitx5/profile"
  echo "已生成 fcitx5 输入法组：${ims[*]}（默认 ${ims[1]}）"

  if (( was_running )) && [[ -n "${WAYLAND_DISPLAY:-}${DISPLAY:-}" ]]; then
    if [[ -n "${WAYLAND_DISPLAY:-}" && "${XDG_CURRENT_DESKTOP:-}" == *KDE* && -z "${HYPRLAND_INSTANCE_SIGNATURE:-}" ]]; then
      # KDE Wayland 下 fcitx5 必须由 KWin 拉起才能拿到 Wayland 输入法协议，手动 fcitx5 -d 启动的实例无法输入
      echo "提示：请在「系统设置 → 键盘 → 虚拟键盘」先选「无」应用、再选「Fcitx 5」应用（或注销重登），让 KWin 重新拉起 fcitx5"
    else
      nohup fcitx5 -d --replace >/dev/null 2>&1 &
    fi
  fi
fi
