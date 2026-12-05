#!/usr/bin/env bash
set -euo pipefail

usage() {
  cat <<'EOF'
用法：./terminal/install.sh

部署终端与监控工具用户层配置（免 sudo，幂等）：
  - ~/.config/alacritty   → 软链接到仓库
  - ~/.config/ghostty     → 软链接到仓库
  - ~/.config/btop/themes → 软链接到仓库（如存在）
  - ~/.config/btop/btop.conf → 首次不存在时拷贝默认配置（btop 退出时会改写它，不软链）
EOF
}

while (($#)); do
  case "$1" in
    -h|--help) usage; exit 0 ;;
    *) echo "未知选项: $1" >&2; usage >&2; exit 2 ;;
  esac
  shift
done

[[ $EUID -ne 0 ]] || { echo "请直接以普通用户运行 $0，不要加 sudo" >&2; exit 1; }

HERE="$(cd "$(dirname "$0")" && pwd)"
CONF="${XDG_CONFIG_HOME:-$HOME/.config}"
BACKUP_DIR="${XDG_STATE_HOME:-$HOME/.local/state}/ohMyLinux/backup-$(date +%Y%m%d-%H%M%S)"
BACKED_UP=0

link_dir() {
  local src="$1" dst="$2"
  mkdir -p "$(dirname "$dst")"
  if [[ -L "$dst" ]]; then
    if [[ "$(readlink -f "$dst" 2>/dev/null || true)" == "$(readlink -f "$src")" ]]; then
      return 0
    fi
    rm -f "$dst"
  elif [[ -e "$dst" ]]; then
    mkdir -p "$BACKUP_DIR"
    mv "$dst" "$BACKUP_DIR/$(basename "$dst")"
    BACKED_UP=1
  fi
  ln -s "$src" "$dst"
  echo "已链接 $dst -> $src"
}

link_dir "$HERE/alacritty" "$CONF/alacritty"
link_dir "$HERE/ghostty" "$CONF/ghostty"

mkdir -p "$CONF/btop"
if [[ -d "$HERE/btop/themes" ]]; then
  link_dir "$HERE/btop/themes" "$CONF/btop/themes"
fi
if [[ ! -e "$CONF/btop/btop.conf" ]]; then
  cp -a "$HERE/btop/btop.conf" "$CONF/btop/btop.conf"
  echo "已写入默认配置 $CONF/btop/btop.conf"
fi

if (( BACKED_UP )); then
  echo "原有配置已备份到 $BACKUP_DIR"
fi
