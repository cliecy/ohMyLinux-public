#!/usr/bin/env bash
# 可选：把本机的配置状态备份到仓库外的一个目录（默认 ~/ohmylinux-backup），方便换机时对照或手动恢复。
# 不写回本仓库，不影响安装流程。可重复运行（每次覆盖上一次的结果）。
#   ./extras/backup.sh [输出目录]
# 刻意不备份：SSH 私钥、Token、KWallet 钱包、浏览器数据、缓存、50MB 的 Rime 上游词典。
set -euo pipefail
umask 077
[[ $# -le 1 ]] || exit 2
case "${1:-}" in -h|--help) echo "用法: $0 [输出目录]"; exit 0 ;; -*) exit 2 ;; esac
REPO="$(cd "$(dirname "$0")/.." && pwd)"
OUT="${1:-$HOME/ohmylinux-backup}"
OUT="$(realpath -m "$OUT")"
HOME_REAL="$(realpath -m "$HOME")"
if [[ "$OUT" == "/" || "$OUT" == "$HOME_REAL" || "$OUT" == "$REPO" || "$OUT" == "$REPO"/* || "$REPO" == "$OUT"/* ]]; then
  echo "不安全的输出目录：$OUT（不能是 /、家目录、仓库目录或其上下级目录）" >&2
  exit 2
fi
for source in "$HOME_REAL/.config" "${XDG_DATA_HOME:-$HOME_REAL/.local/share}/fcitx5/rime"; do
  source="$(realpath -m "$source")"
  [[ "$OUT/" != "$source/"* && "$source/" != "$OUT/"* ]] || { echo "备份与源目录重叠" >&2; exit 2; }
done
mkdir -p "$(dirname "$OUT")"
exec 9>"$OUT.lock"
flock -n 9 || { echo "另一份备份正在写入" >&2; exit 1; }
if [[ -e "$OUT" && ! -f "$OUT/.ohmylinux-backup" && -n "$(ls -A "$OUT" 2>/dev/null)" ]]; then
  echo "拒绝覆盖非空且非 ohMyLinux 备份的目录：$OUT" >&2
  exit 2
fi
DEST="$OUT"
STAGE="$(mktemp -d "${DEST}.stage.XXXXXX")"
trap 'rm -rf -- "$STAGE"' EXIT
OUT="$STAGE/new"
mkdir -p "$OUT"/{system,packages,home,config} || exit 1
touch "$OUT/.ohmylinux-backup"

# --- 系统信息 ---
{
  echo "date: $(date -Is)"; echo "host: $(hostname)"; echo "kernel: $(uname -r)"
  grep PRETTY_NAME /etc/os-release
  echo "desktop: ${XDG_CURRENT_DESKTOP:-?}"; echo "shell: $(getent passwd "$(id -u)" | cut -d: -f7)"
} > "$OUT/system/info.txt"
lsblk -o NAME,SIZE,TYPE,FSTYPE,MOUNTPOINTS > "$OUT/system/lsblk.txt" 2>/dev/null
command -v lspci >/dev/null && lspci > "$OUT/system/lspci.txt" 2>/dev/null
systemctl list-unit-files --state=enabled --no-pager > "$OUT/system/systemd-enabled.txt" 2>/dev/null
systemctl --user list-unit-files --state=enabled --no-pager > "$OUT/system/systemd-user-enabled.txt" 2>/dev/null || true
crontab -l > "$OUT/system/crontab.txt" 2>/dev/null || true
for name in ohmylinux.toml ohmylinux.notes.md; do
  if [[ -f "$REPO/$name" ]]; then cp -L "$REPO/$name" "$OUT/"; fi
done

# --- 软件清单 ---
if [[ -e /etc/NIXOS ]]; then
  nixos-version --json > "$OUT/packages/nixos-version.json"
  nix-store -q --references /run/current-system/sw > "$OUT/packages/system-path-refs.txt"
  [[ -s "$OUT/packages/system-path-refs.txt" && -s "$OUT/packages/nixos-version.json" ]]
else
  apt-mark showmanual | sort > "$OUT/packages/apt-manual.txt"
  [[ -s "$OUT/packages/apt-manual.txt" ]]
  ls /etc/apt/sources.list.d/ > "$OUT/packages/apt-sources-list.txt" 2>/dev/null
  command -v snap >/dev/null && snap list > "$OUT/packages/snap.txt" 2>/dev/null
fi
command -v flatpak >/dev/null && flatpak list --app --columns=application,origin > "$OUT/packages/flatpak.txt" 2>/dev/null
if command -v cargo >/dev/null && ! cargo install --list > "$OUT/packages/cargo.txt" 2>/dev/null; then
  rm -f "$OUT/packages/cargo.txt"
  if [[ -f "$DEST/packages/cargo.txt" ]]; then cp -L "$DEST/packages/cargo.txt" "$OUT/packages/"; fi
fi
command -v uv >/dev/null && uv tool list > "$OUT/packages/uv-tools.txt" 2>/dev/null
if [ -f ~/.bun/install/global/package.json ] && command -v jq >/dev/null; then
  jq -r '.dependencies // {} | keys[]' ~/.bun/install/global/package.json > "$OUT/packages/bun-global.txt" 2>/dev/null
fi
[ -f ~/.local/opt/manifest.tsv ] && cp -L ~/.local/opt/manifest.tsv "$OUT/packages/portable-apps.txt"
command -v code >/dev/null && code --list-extensions > "$OUT/packages/vscode-extensions.txt" 2>/dev/null
# ~/.local/bin 里独立安装的命令（排除指回本仓库的软链接）
for f in ~/.local/bin/*; do
  [ -e "$f" ] || continue
  [ -L "$f" ] && [[ "$(readlink -f "$f")" == "$REPO"/* ]] && continue
  basename "$f"
done | sort > "$OUT/packages/user-bins.txt"

# --- 家目录与 ~/.config（只挑白名单内无密钥的配置；指回本仓库的软链接不重复备份）---
for f in .bashrc .profile .vimrc .gitconfig; do
  [ -f ~/"$f" ] && cp -L ~/"$f" "$OUT/home/"
done
for d in btop ghostty alacritty kitty fcitx5 gtk-3.0 gtk-4.0 autostart; do
  [ -e ~/.config/"$d" ] && rsync -a --no-links ~/.config/"$d"/ "$OUT/config/$d/"
done
if [[ -d ~/.config/fish ]]; then
  rsync -a --no-links --exclude=fish_variables ~/.config/fish/ "$OUT/config/fish/"
fi
if [[ -f ~/.config/environment.d/90-fcitx5.conf ]]; then
  mkdir -p "$OUT/config/environment.d"
  awk '/^XMODIFIERS=@im=fcitx$/' ~/.config/environment.d/90-fcitx5.conf > "$OUT/config/environment.d/90-fcitx5.conf"
fi
for rc_name in kwinrc kdeglobals plasmarc plasmashellrc kglobalshortcutsrc kcminputrc \
               kscreenlockerrc dolphinrc konsolerc katerc breezerc kxkbrc \
               powermanagementprofilesrc powerdevilrc mimeapps.list; do
  [ -f ~/.config/"$rc_name" ] && cp -L ~/.config/"$rc_name" "$OUT/config/"
done
# KDE rc 里的最近文件记录属于隐私噪音
for rc in "$OUT"/config/*rc; do
  [ -f "$rc" ] || continue
  awk '/^\[(Recent Files|Recent Dirs|History)/ {skip=1; next} /^\[/ {skip=0} !skip' "$rc" > "$rc.clean" && mv "$rc.clean" "$rc"
done

# --- Rime：个人配置、短语与词频（不含上游词典）---
RIME="${XDG_DATA_HOME:-$HOME/.local/share}/fcitx5/rime"
mkdir -p "$OUT/rime"
printf 'Rime source: %s\n' "$RIME" > "$OUT/rime/BACKUP-NOTE.txt"
for f in "$RIME"/*.custom.yaml "$RIME"/custom_phrase*.txt; do
  [[ -f $f ]] && cp -L "$f" "$OUT/rime/"
done
# A live LevelDB may change underneath rsync. Keep the previous offline copy.
command -v pgrep >/dev/null || { echo "缺少 pgrep，无法判断词库状态" >&2; exit 1; }
live=0
if pgrep -u "$(id -u)" -x 'fcitx5|\.fcitx5-wrapped' >/dev/null; then
  live=1
  echo "fcitx5 正在运行，词频库保留上次离线副本；首次备份请退出 fcitx5 后重跑。" >&2
fi
for old in "$DEST"/rime/*.userdb "$DEST"/rime/{sync,user.yaml,installation.yaml}; do
  [[ -e $old ]] || continue
  name="${old##*/}"
  if [[ ! -e "$RIME/$name" || ( $name == *.userdb && $live == 1 ) ]]; then
    rsync -a --no-links "$old" "$OUT/rime/"
  fi
done
for source in "$RIME"/*.userdb "$RIME"/{sync,user.yaml,installation.yaml}; do
  [[ -e $source ]] || continue
  [[ $source == *.userdb && $live == 1 ]] && continue
  rsync -a --no-links --exclude=LOCK --exclude='LOG*' "$source" "$OUT/rime/"
done

# --- 安全兜底：删掉任何像密钥的文件 ---
find "$OUT" -type f \( -iname '*.pem' -o -iname '*.key' -o -iname 'id_*' -o -iname '*token*' -o -iname '*secret*' \
  -o -iname 'hosts.yml' -o -iname '*.kwl' \) -print -delete
find "$OUT" -xtype l -delete
python3 "$REPO/scripts/publish-directory.py" "$OUT" "$DEST"
echo "已备份到 $DEST（$(du -sh "$DEST" | cut -f1)）"
echo "提示：备份包含 .bashrc/.profile/.gitconfig，如其中存有个人 Token 请妥善保管备份目录。"
