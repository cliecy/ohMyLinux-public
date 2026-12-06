#!/usr/bin/env bash
# 免 sudo 部署全部用户级软链接、终端配置、字体、KDE/Hyprland 共存项与输入法。
# NixOS 与各 FHS 发行版通用，可重复运行（幂等）。选择项来自 ohmylinux.toml（见 ohmylinux.example.toml）。
set -euo pipefail
[[ $EUID -ne 0 ]] || { echo "请直接以普通用户运行 $0，不要加 sudo" >&2; exit 1; }
if [[ -n "${OHMYLINUX_CONFIG:-}" ]] && command -v realpath >/dev/null 2>&1; then
  OHMYLINUX_CONFIG="$(realpath -m "$OHMYLINUX_CONFIG")"
  export OHMYLINUX_CONFIG
fi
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
USER_APPS_FAILED=0
if ! ./user-apps/install.sh; then
  # 用户态软件（下载、distrobox 等）出错不应拦住后面的输入法、终端、KDE 配置；最后再统一报错
  echo "警告：user-apps 有步骤失败（见上面的输出），其余用户层配置继续部署" >&2
  USER_APPS_FAILED=1
fi

# 统一入口 oml（各模块脚本的总开关）
ln -sfn "$REPO/oml" "$HOME/.local/bin/oml"
echo "已链接 ~/.local/bin/oml（运行 oml 看全部命令）"

# Hyprland 快捷键与 waybar 用的默认程序（ohmylinux.toml 的 [desktop]），写到 ~/.local/state/hypr，不进 Git
HYPR_STATE="${XDG_STATE_HOME:-$HOME/.local/state}/hypr"
mkdir -p "$HYPR_STATE"
lua_str() {
  local v="$1"
  v="${v//\\/\\\\}"
  v="${v//\"/\\\"}"
  v="${v//$'\r'/\\r}"
  v="${v//$'\n'/\\n}"
  printf '"%s"' "$v"
}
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
      # .tar.xz 要靠系统的 xz 解压（Ubuntu 最小安装可能没有 xz-utils）；解不开只提示，不中断后面的配置
      if tar -xf "$tmp_font/0xProto.tar.xz" -C "$DATA/fonts/0xProto" --wildcards '*.ttf' '*.otf' 2>/dev/null \
         || tar -xf "$tmp_font/0xProto.tar.xz" -C "$DATA/fonts/0xProto"; then
        fc-cache -f "$DATA/fonts/0xProto" >/dev/null 2>&1 || true
        echo "已安装 0xProto Nerd Font"
      else
        echo "警告：解压 0xProto Nerd Font 失败（缺 xz？装好后重跑 ./install-user.sh）" >&2
      fi
    else
      echo "警告：下载 0xProto Nerd Font 失败（稍后可重跑 ./install-user.sh）" >&2
    fi
    rm -rf "$tmp_font"
  else
    echo "0xProto Nerd Font 已就绪"
  fi
fi

echo
echo "=== [6/8] 终端、KDE Plasma 与屏幕共享配置（terminal/ / kde/ / screen-share/）==="
./terminal/install.sh
./kde/install.sh
./screen-share/install.sh

echo
echo "=== [7/8] 输入法配置（fcitx5，按 ohmylinux.toml 的 [input]）==="
fcitx5_flags=()
(( REFRESH_FCITX5 )) && fcitx5_flags+=(--refresh-fcitx5)
./fcitx5/install.sh "${fcitx5_flags[@]}"

echo
echo "=== [8/8] 可选模块 ==="
if (( WITH_GAMING )); then
  echo "==> 部署 Steam Gaming Mode 用户参数"
  ./gaming-mode/install.sh --user-only
fi


echo
if (( USER_APPS_FAILED )); then
  echo "用户级配置已部署，但 user-apps 有步骤失败，修好后重跑 ./user-apps/install.sh（或 ./install-user.sh）" >&2
  exit 1
fi
echo "用户级配置全部就绪。"
