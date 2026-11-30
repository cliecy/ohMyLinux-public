#!/usr/bin/env bash
# 免 sudo 部署全部用户级软链接、终端配置、字体、KDE/Hyprland 共存项与输入法。
# Kubuntu 与 NixOS 通用，可重复运行（幂等）。选择项来自 ohmylinux.toml（见 ohmylinux.example.toml）。
set -euo pipefail
[[ $EUID -ne 0 ]] || { echo "请直接以普通用户运行 $0，不要加 sudo" >&2; exit 1; }
cd "$(dirname "$0")"
REPO="$PWD"
CONF="${XDG_CONFIG_HOME:-$HOME/.config}"
DATA="${XDG_DATA_HOME:-$HOME/.local/share}"
REFRESH_FCITX5=0

while (($#)); do
  case "$1" in
    --refresh-fcitx5)  REFRESH_FCITX5=1 ;;
    -h|--help)
      cat <<'EOF'
用法：./install-user.sh [选项]
  --refresh-fcitx5   按 ohmylinux.toml 的 [input] 重写 ~/.config/fcitx5/profile（改了输入法选择后用）
其余选择（游戏模式、万象语言模型、默认程序）都读 ohmylinux.toml。
EOF
      exit 0
      ;;
    *) echo "未知选项: $1" >&2; exit 2 ;;
  esac
  shift
done

# shellcheck source=scripts/config.sh
source "$REPO/scripts/config.sh"
# bootstrap.sh 调用时已按显卡过滤过，直接沿用；单独运行时读配置文件
WITH_GAMING="${OHMYLINUX_WITH_GAMING:-}"
[[ -n "$WITH_GAMING" ]] || { cfg_true features.gaming && WITH_GAMING=1 || WITH_GAMING=0; }

# 纯 NVIDIA 独显直连的机器上跳过 Steam Gaming Mode（原因见 bootstrap.sh 同名判断）。
# NixOS 以 gpu.nix 写下的档位为准；其他系统看 sysfs：有 NVIDIA 卡，且没有任何核显接口连着显示器
is_pure_nvidia() {
  if [[ -r /etc/ohmylinux/gpu-vendor ]]; then
    [[ "$(cat /etc/ohmylinux/gpu-vendor)" == "nvidia" ]]
    return
  fi
  local card vend conn has_nvidia=0
  for card in /sys/class/drm/card[0-9]*; do
    [[ "${card##*/}" =~ ^card[0-9]+$ && -r "$card/device/vendor" ]] || continue
    vend="$(cat "$card/device/vendor")"
    if [[ "$vend" == "0x10de" ]]; then has_nvidia=1; continue; fi
    for conn in "$card"-*/status; do
      [[ -r "$conn" && "$(cat "$conn")" == "connected" ]] && return 1
    done
  done
  (( has_nvidia ))
}
if (( WITH_GAMING )) && [[ "${OHMYLINUX_FORCE_NVIDIA_EXTRAS:-0}" != "1" ]] && is_pure_nvidia; then
  echo "检测到纯 NVIDIA 显卡：跳过 Steam Gaming Mode（features.gaming 已忽略）"
  WITH_GAMING=0
fi

echo "=== [1/8] Nix 用户层 unfree 放行配置 ==="
if [[ -e /etc/NIXOS ]] || command -v nix >/dev/null 2>&1; then
  if [[ ! -f "$CONF/nixpkgs/config.nix" ]]; then
    mkdir -p "$CONF/nixpkgs"
    printf '{ allowUnfree = true; }\n' > "$CONF/nixpkgs/config.nix"
    echo "已写入 $CONF/nixpkgs/config.nix"
  fi
fi

echo
echo "=== [2/8] Hyprland 桌面与面板软链接 ==="
./hyprland/install.sh

echo
echo "=== [3/8] zsh + oh-my-zsh + powerlevel10k ==="
./zsh/install.sh

echo
echo "=== [4/8] 用户态软件工具（portable-install / user-apps-up）==="
./user-apps/install.sh

# Hyprland 快捷键与 waybar 用的默认程序（ohmylinux.toml 的 [desktop]），写到 ~/.local/state/hypr，不进 Git
HYPR_STATE="${XDG_STATE_HOME:-$HOME/.local/state}/hypr"
mkdir -p "$HYPR_STATE"
lua_str() { local v="${1//\\/\\\\}"; printf '"%s"' "${v//\"/\\\"}"; }
{
  echo "-- 由 install-user.sh 按 ohmylinux.toml 的 [desktop] 生成；改配置后重跑 ./install-user.sh"
  echo "return {"
  for k in terminal browser file_manager editor; do
    printf '  %s = %s,\n' "$k" "$(lua_str "$(cfg_get "desktop.$k")")"
  done
  echo "}"
} > "$HYPR_STATE/apps.lua"
cfg_get desktop.terminal > "$HYPR_STATE/terminal"
echo "已写入默认程序选择 $HYPR_STATE/apps.lua"

echo
echo "=== [5/8] 0xProto Nerd Font 字体检查 ==="
if [[ ! -e /etc/NIXOS ]] && command -v fc-list >/dev/null 2>&1; then
  if ! fc-list : family 2>/dev/null | grep -qi '0xProto Nerd Font'; then
    echo "正在下载 0xProto Nerd Font -> $DATA/fonts/0xProto ..."
    tmp_font="$(mktemp -d)"
    if curl -fsSL --connect-timeout 15 -o "$tmp_font/0xProto.tar.xz" \
         "https://github.com/ryanoasis/nerd-fonts/releases/latest/download/0xProto.tar.xz"; then
      mkdir -p "$DATA/fonts/0xProto"
      tar -xf "$tmp_font/0xProto.tar.xz" -C "$DATA/fonts/0xProto" --wildcards '*.ttf' '*.otf' 2>/dev/null \
        || tar -xf "$tmp_font/0xProto.tar.xz" -C "$DATA/fonts/0xProto"
      fc-cache -f "$DATA/fonts/0xProto" >/dev/null 2>&1 || true
      echo "已安装 0xProto Nerd Font"
    else
      echo "警告：下载 0xProto Nerd Font 失败（稍后可重跑 ./install-user.sh）" >&2
    fi
    rm -rf "$tmp_font"
  else
    echo "0xProto Nerd Font 已就绪"
  fi
fi

echo
echo "=== [6/8] 终端与桌面环境配置（alacritty / ghostty / btop / KDE Wayland 输入法）==="
for d in alacritty ghostty btop; do
  [[ -d "$REPO/templates/config/$d" ]] || continue
  if [[ ! -e "$CONF/$d" ]]; then
    mkdir -p "$CONF"
    cp -a "$REPO/templates/config/$d" "$CONF/$d"
    echo "已恢复 $CONF/$d"
  fi
done

if [[ -f "$REPO/templates/config/environment.d/90-fcitx5.conf" ]]; then
  mkdir -p "$CONF/environment.d"
  cp -a "$REPO/templates/config/environment.d/90-fcitx5.conf" "$CONF/environment.d/90-fcitx5.conf"
fi

# 精准写入 KDE Wayland 输入法（兼容 NixOS 非 FHS 路径 /run/current-system/sw/share/applications）
fcitx_desktop="/usr/share/applications/org.fcitx.Fcitx5.desktop"
if [[ -f /run/current-system/sw/share/applications/org.fcitx.Fcitx5.desktop ]] || [[ -e /etc/NIXOS ]]; then
  fcitx_desktop="/run/current-system/sw/share/applications/org.fcitx.Fcitx5.desktop"
fi
if command -v kwriteconfig6 >/dev/null 2>&1; then
  kwriteconfig6 --file kwinrc --group Wayland --key InputMethod "$fcitx_desktop"
  echo "已设置 KDE Wayland 虚拟键盘为 Fcitx 5 ($fcitx_desktop)"
elif [[ -d "$CONF" ]]; then
  python3 - "$CONF/kwinrc" "$fcitx_desktop" <<'PY'
import pathlib, re, sys
p = pathlib.Path(sys.argv[1])
desktop = sys.argv[2]
text = p.read_text(encoding="utf-8") if p.exists() else ""
if "org.fcitx.Fcitx5.desktop" not in text:
    if "[Wayland]" not in text:
        text = text.rstrip() + ("\n\n" if text.strip() else "") + f"[Wayland]\nInputMethod={desktop}\n"
        p.write_text(text, encoding="utf-8")
elif desktop not in text:
    text = re.sub(r"^InputMethod=.*org\.fcitx\.Fcitx5\.desktop.*$", f"InputMethod={desktop}", text, flags=re.M)
    p.write_text(text, encoding="utf-8")
PY
fi

echo
echo "=== [7/8] 输入法配置（fcitx5，按 ohmylinux.toml 的 [input]）==="
RIME_DIR="$DATA/fcitx5/rime"
WANT_RIME=0; WANT_WETYPE=0; WANT_MOZC=0
cfg_true input.rime && WANT_RIME=1
cfg_true input.wetype && WANT_WETYPE=1
cfg_true input.mozc && WANT_MOZC=1
(( WANT_RIME )) && mkdir -p "$RIME_DIR"
# NixOS 下 rime-ice 由系统包提供；Ubuntu/Kubuntu 下自动拉取上游词库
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
      echo "警告：拉取 rime-ice 失败，稍后可重跑 ./install-user.sh" >&2
    fi
    rm -rf "$tmp_rime"
  fi
fi

if (( WANT_RIME )); then
  # 方案列表只在本机还没有时写入，不覆盖用户自己的改动
  [[ -f "$RIME_DIR/default.custom.yaml" ]] || cp -a "$REPO/templates/rime/default.custom.yaml" "$RIME_DIR/"
  # 万象语言模型的参数只在下载了模型时才需要
  if cfg_true input.rime_gram && [[ ! -f "$RIME_DIR/rime_ice.custom.yaml" ]]; then
    cp -a "$REPO/templates/rime/rime_ice.custom.yaml" "$RIME_DIR/"
  fi
fi

if (( WANT_RIME )) && cfg_true input.rime_gram && [[ ! -f "$RIME_DIR/wanxiang-lts-zh-hans.gram" ]]; then
  echo "正在下载万象语言模型 wanxiang-lts-zh-hans.gram ..."
  curl -fL --connect-timeout 15 -o "$RIME_DIR/wanxiang-lts-zh-hans.gram" \
    "https://github.com/amzxyz/RIME-LMDG/releases/download/LTS/wanxiang-lts-zh-hans.gram" \
    || echo "警告：下载万象语言模型失败" >&2
fi

mkdir -p "$CONF/fcitx5/conf"
if [[ -d "$REPO/templates/config/fcitx5/conf" ]]; then
  for f in "$REPO"/templates/config/fcitx5/conf/*; do
    [[ -f "$f" && ! -f "$CONF/fcitx5/conf/$(basename "$f")" ]] && cp -a "$f" "$CONF/fcitx5/conf/"
  done
fi
[[ -f "$REPO/templates/config/fcitx5/config" && ! -f "$CONF/fcitx5/config" ]] \
  && cp -a "$REPO/templates/config/fcitx5/config" "$CONF/fcitx5/config"

if [[ ! -f "$CONF/fcitx5/profile" ]] || (( REFRESH_FCITX5 )); then
  # fcitx5 退出时会把内存里的旧输入法组写回磁盘，改 profile 前必须先停掉
  was_running=0
  if pgrep -x fcitx5 >/dev/null 2>&1; then
    was_running=1
    fcitx5-remote -e >/dev/null 2>&1 || pkill -x fcitx5 || true
    sleep 0.5
  fi

  has_wetypex=0
  if [[ -f /usr/share/fcitx5/inputmethod/wetypex.conf ]] \
    || [[ -f /run/current-system/sw/share/fcitx5/inputmethod/wetypex.conf ]] \
    || dpkg -s fcitx5-wetypex >/dev/null 2>&1; then
    has_wetypex=1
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

echo
echo "=== [8/8] 可选模块 ==="
if (( WITH_GAMING )); then
  echo "==> 部署 Steam Gaming Mode 用户参数"
  ./gaming-mode/install.sh
fi


echo
echo "用户级配置全部就绪。"
