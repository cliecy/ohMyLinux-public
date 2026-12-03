#!/usr/bin/env bash
# 用户态软件层（user-apps）：给不归系统包管理器（apt / nixpkgs）管的软件准备好落脚点，本身不装任何软件。
#   - ~/.local/bin、~/.local/opt 目录与图形会话 PATH（~/.config/environment.d/90-user-apps-path.conf）
#   - portable-install：把绿色目录 / 压缩包 / AppImage 归位到 ~/.local/opt/<app> 并生成菜单项
#   - user-apps-up：并行升级已经装上的自更新 CLI（claude / opencode / bun 全局包 / uv 工具……装了哪个升哪个）
# 想装什么 curl | sh 的 CLI，直接照官方文档装到 ~/.local/bin 即可。
set -euo pipefail
[[ $# -le 1 ]] || exit 2
case "${1:-}" in
  -h|--help) echo "用法：user-apps/install.sh "; exit 0 ;;
  "") ;;
  *) echo "用法：user-apps/install.sh " >&2; exit 2 ;;
esac
[[ $EUID -ne 0 ]] || { echo "请直接以普通用户运行 $0，不要加 sudo" >&2; exit 1; }
cd "$(dirname "$0")" || exit 1
HERE="$PWD"

BIN="$HOME/.local/bin"
CONF="${XDG_CONFIG_HOME:-$HOME/.config}"
mkdir -p "$BIN" "$CONF/environment.d" "$HOME/.local/opt"

# 图形会话全局 PATH（NixOS 下显式兜底 /run/current-system/sw/bin 等非 FHS 路径）
if [[ -e /etc/NIXOS ]]; then
  cat > "$CONF/environment.d/90-user-apps-path.conf" <<'CONF'
PATH=$HOME/.local/bin:$HOME/.bun/bin:$HOME/.cargo/bin:/run/wrappers/bin:/etc/profiles/per-user/$USER/bin:$HOME/.nix-profile/bin:/run/current-system/sw/bin:$PATH
CONF
else
  cat > "$CONF/environment.d/90-user-apps-path.conf" <<'CONF'
PATH=$HOME/.local/bin:$HOME/.bun/bin:$HOME/.cargo/bin:$PATH
CONF
fi

ln -sfn "$HERE/bin/portable-install" "$BIN/portable-install"
ln -sfn "$HERE/bin/user-apps-up" "$BIN/user-apps-up"
echo "已链接 portable-install 与 user-apps-up 到 $BIN"
