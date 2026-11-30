#!/usr/bin/env bash
# Snapshot this machine's configuration into ./snapshot (re-runnable).
# Excludes secrets (ssh keys, tokens, wallets), browser profiles, caches and 50MB upstream Rime dictionaries.
set -uo pipefail
cd "$(dirname "$0")" || exit 1
OUT=snapshot

# 保留本机未入 Git 的个人词频（*.userdb / sync），避免 rm -rf snapshot 时被清掉
RIME_KEEP="$(mktemp -d)"
trap 'rm -rf "$RIME_KEEP"' EXIT
for p in "$OUT"/rime/*.userdb "$OUT"/rime/sync "$OUT"/rime/user.yaml "$OUT"/rime/installation.yaml; do
  [ -e "$p" ] && cp -a "$p" "$RIME_KEEP/"
done

# NixOS 上没有 apt 和 Ubuntu 的 /etc 布局：snapshot/etc 与 apt 清单是 bootstrap.sh
# 在 Kubuntu 上恢复时要用的参考数据，在 NixOS 上备份时原样保留，不能被清空
UBUNTU_KEEP=""
if [[ -e /etc/NIXOS ]]; then
  UBUNTU_KEEP="$(mktemp -d)"
  trap 'rm -rf "$RIME_KEEP" "$UBUNTU_KEEP"' EXIT
  for p in etc packages/apt-manual.txt packages/dpkg-selections.txt packages/apt-sources-list.txt packages/snap.txt; do
    [ -e "$OUT/$p" ] || continue
    mkdir -p "$UBUNTU_KEEP/$(dirname "$p")"
    cp -a "$OUT/$p" "$UBUNTU_KEEP/$p"
  done
fi

rm -rf "$OUT"; mkdir -p "$OUT"/{system,packages,home,config,etc}
if [[ -n "$UBUNTU_KEEP" ]]; then
  rmdir "$OUT/etc"
  cp -a "$UBUNTU_KEEP"/. "$OUT"/
  mkdir -p "$OUT/etc"
fi

# --- system info ---
{
  echo "date: $(date -Is)"; echo "host: $(hostname)"; echo "kernel: $(uname -r)"
  grep PRETTY_NAME /etc/os-release
  echo "desktop: ${XDG_CURRENT_DESKTOP:-?}"; echo "shell: $(getent passwd "$USER" | cut -d: -f7)"
} > "$OUT/system/info.txt"
lsblk -o NAME,SIZE,TYPE,FSTYPE,MOUNTPOINTS > "$OUT/system/lsblk.txt" 2>/dev/null
lspci > "$OUT/system/lspci.txt" 2>/dev/null
systemctl list-unit-files --state=enabled --no-pager > "$OUT/system/systemd-enabled.txt" 2>/dev/null
systemctl --user list-unit-files --state=enabled --no-pager > "$OUT/system/systemd-user-enabled.txt" 2>/dev/null
crontab -l > "$OUT/system/crontab.txt" 2>/dev/null || true

# --- packages ---
if [[ -e /etc/NIXOS ]]; then
  command -v nixos-version >/dev/null && nixos-version --json > "$OUT/packages/nixos-version.json" 2>/dev/null || true
  readlink -f /run/current-system > "$OUT/packages/current-system.txt" 2>/dev/null || true
  nix-store -q --references /run/current-system/sw > "$OUT/packages/system-path-refs.txt" 2>/dev/null || true
  command -v nix >/dev/null && nix profile list > "$OUT/packages/nix-profile.txt" 2>/dev/null || true
else
  apt-mark showmanual | sort > "$OUT/packages/apt-manual.txt"
  dpkg --get-selections > "$OUT/packages/dpkg-selections.txt"
  ls /etc/apt/sources.list.d/ > "$OUT/packages/apt-sources-list.txt" 2>/dev/null
  snap list > "$OUT/packages/snap.txt" 2>/dev/null
fi
flatpak list --app --columns=application,origin > "$OUT/packages/flatpak.txt" 2>/dev/null || true
command -v pipx >/dev/null && pipx list --short > "$OUT/packages/pipx.txt" 2>/dev/null
command -v cargo >/dev/null && cargo install --list > "$OUT/packages/cargo.txt" 2>/dev/null
ls ~/go/bin > "$OUT/packages/go-bin.txt" 2>/dev/null
command -v uv >/dev/null && uv tool list > "$OUT/packages/uv-tools.txt" 2>/dev/null
if [ -f ~/.bun/install/global/package.json ] && command -v jq >/dev/null; then
  jq -r '.dependencies // {} | keys[]' ~/.bun/install/global/package.json 2>/dev/null | sort -u > "$OUT/packages/bun-global.txt"
fi
[ -f ~/.local/opt/manifest.tsv ] && cp -a ~/.local/opt/manifest.tsv "$OUT/packages/portable-apps.txt"
if [ -d ~/Applications ]; then
  find ~/Applications -maxdepth 1 -type f -iname '*.AppImage' -printf '%f\n' 2>/dev/null | sort > "$OUT/packages/appimages.txt"
  [ -s "$OUT/packages/appimages.txt" ] || rm -f "$OUT/packages/appimages.txt"
fi
{
  for f in ~/.local/bin/*; do
    [ -e "$f" ] || continue
    # 排除指向本仓库或 uv/flutter 虚拟环境的软链接，仅记录独立直装的 CLI 二进制名字
    if [ -L "$f" ]; then
      target="$(readlink "$f")"
      case "$target" in
        "$PWD"/*|*/ohMyLinux/*|*/.local/share/uv/*) continue ;;
      esac
    fi
    case "$(basename "$f")" in
      *.old|*.lock|uv|uvx) continue ;;
    esac
    # distrobox-export 生成的包装脚本由 user-apps/arch-packages.txt 管理
    head -c 4096 "$f" 2>/dev/null | grep -qa "distrobox_binary" && continue
    basename "$f"
  done
} | sort -u > "$OUT/packages/user-bins.txt"
[ -s "$OUT/packages/user-bins.txt" ] || rm -f "$OUT/packages/user-bins.txt"
command -v code >/dev/null && code --list-extensions > "$OUT/packages/vscode-extensions.txt" 2>/dev/null
if command -v fc-list >/dev/null; then
  fc-list : file family 2>/dev/null | awk -F: '$1 ~ /\/\.local\/share\/fonts\// {print $2}' \
    | tr ',' '\n' | sed 's/^ *//;s/ *$//' | awk 'NF' | sort -u > "$OUT/packages/user-fonts.txt"
  [ -s "$OUT/packages/user-fonts.txt" ] || rm -f "$OUT/packages/user-fonts.txt"
fi

# --- home dotfiles ---
for f in .bashrc .profile .bash_logout .vimrc .gitconfig .gtkrc-2.0; do
  [ -f ~/"$f" ] && cp -a ~/"$f" "$OUT/home/"
done

# --- ~/.config (selected, small, no secrets, no redundant module copies) ---
DIRS="btop fish ghostty alacritty fcitx5 gtk-3.0 gtk-4.0
systemd environment.d autostart menus kdedefaults plasma-workspace xdg-desktop-portal xsettingsd uv"
for d in $DIRS; do [ -e ~/.config/"$d" ] && cp -a ~/.config/"$d" "$OUT/config/"; done
rm -f "$OUT/config/fcitx5/conf/cached_layouts"

# KDE / Plasma rc files (plain-text settings; strip [Recent Files] / [Recent Dirs] privacy noise)
for f in ~/.config/*rc ~/.config/kdeglobals ~/.config/kwinoutputconfig.json ~/.config/mimeapps.list ~/.config/user-dirs.* \
         ~/.config/plasma-org.kde.plasma.desktop-appletsrc ~/.config/QtProject.conf; do
  [ -f "$f" ] && cp -a "$f" "$OUT/config/"
done
rm -f "$OUT/config/kwalletrc"
for rc in "$OUT"/config/*rc; do
  [ -f "$rc" ] || continue
  awk '
    /^\[(Recent Files|Recent Dirs|History)/ { skip = 1; next }
    /^\[/ { skip = 0 }
    !skip { print }
  ' "$rc" > "$rc.clean" && mv "$rc.clean" "$rc"
done

command -v dconf >/dev/null && dconf dump / > "$OUT/config/dconf-dump.ini" 2>/dev/null
if [ -e ~/.config/dconf/hyprland ]; then
  p=$(mktemp); echo user-db:hyprland > "$p"
  DCONF_PROFILE="$p" dconf dump / > hyprland/dconf/hyprland.ini 2>/dev/null; rm -f "$p"
fi

# --- fcitx5 Rime (仅入库个人 *.custom.yaml 与自定义短语，不复制 50MB 上游词典或上游 .gitignore) ---
RIME=~/.local/share/fcitx5/rime
mkdir -p "$OUT/rime"
for p in "$RIME_KEEP"/*; do [ -e "$p" ] && cp -a "$p" "$OUT/rime/"; done
if [ -d "$RIME" ]; then
  for f in "$RIME"/*.custom.yaml "$RIME"/custom_phrase*.txt; do
    [ -f "$f" ] && cp -a "$f" "$OUT/rime/"
  done
  # 词频仅拷入本地忽略路径（由根 .gitignore 忽略，供 pack-usb.sh 打进离线 U 盘包）
  for d in "$RIME"/*.userdb "$RIME"/sync "$RIME"/user.yaml "$RIME"/installation.yaml; do
    [ -e "$d" ] && rsync -a --exclude='LOCK' --exclude='LOG*' "$d" "$OUT/rime/"
  done
  {
    git -C "$RIME" remote get-url origin 2>/dev/null | sed 's/^/rime-ice remote: /'
    git -C "$RIME" log -1 --format='rime-ice commit: %H (%cs)' 2>/dev/null
    for g in "$RIME"/*.gram; do [ -e "$g" ] && echo "language model (not backed up): $(basename "$g") $(du -h "$g" | cut -f1)"; done
  } > "$OUT/rime/BACKUP-NOTE.txt"
fi

# --- ~/.local/share/applications (user overrides of system .desktop files, e.g. chatgpt/chrome/qq) ---
if [ -d ~/.local/share/applications ]; then
  mkdir -p "$OUT/local-share/applications"
  for f in ~/.local/share/applications/*.desktop; do
    [ -f "$f" ] && [ ! -L "$f" ] || continue
    base="$(basename "$f")"
    if [ -f "/run/current-system/sw/share/applications/$base" ] || [ -f "/usr/share/applications/$base" ]; then
      cp -a "$f" "$OUT/local-share/applications/"
    fi
  done
  rmdir "$OUT/local-share/applications" "$OUT/local-share" 2>/dev/null || true
fi

# --- /etc (selected, world-readable only；NixOS 上保留 Ubuntu 参考副本，见开头) ---
[[ -e /etc/NIXOS ]] || for p in fstab hostname hosts default/grub default/apport environment locale.gen locale.conf default/locale \
         apt/sources.list.d modprobe.d sysctl.d udev/rules.d systemd/logind.conf.d NetworkManager/conf.d \
         systemd/zram-generator.conf sddm.conf sddm.conf.d ssh/sshd_config.d X11/xorg.conf.d; do
  [ -r /etc/"$p" ] && { mkdir -p "$OUT/etc/$(dirname "$p")"; cp -aL /etc/"$p" "$OUT/etc/$p" 2>/dev/null || cp -a /etc/"$p" "$OUT/etc/$p" 2>/dev/null; }
done
rm -f "$OUT/etc/sddm.conf.d/zz-ohmylinux-oneshot.conf" "$OUT/etc/sddm.conf.d/99-ohmylinux-oneshot.conf"
rm -f "$OUT"/etc/udev/rules.d/70-snap.*.rules

# 第三方 APT 源引用的公开验签公钥环（排除系统自带 ubuntu-*），供新机器直接恢复 apt update
if [[ ! -e /etc/NIXOS ]] && [ -d /etc/apt/sources.list.d ]; then
  mkdir -p "$OUT/etc/apt/keyrings"
  grep -rhoE '/usr/share/keyrings/[A-Za-z0-9._-]+' /etc/apt/sources.list.d/ 2>/dev/null | sort -u | while read -r kr; do
    base="$(basename "$kr")"
    [[ "$base" == ubuntu-* ]] && continue
    [ -r "$kr" ] && cp -aL "$kr" "$OUT/etc/apt/keyrings/$base" 2>/dev/null || true
  done
  rmdir "$OUT/etc/apt/keyrings" 2>/dev/null || true
fi

# --- safety: drop anything that looks like a secret (case-insensitive) ---
find "$OUT" \( -iname '*.pem' -o -iname '*.key' -o -iname 'id_*' -o -iname '*token*' -o -iname '*secret*' \
  -o -iname 'hosts.yml' -o -iname '*.kwl' \) -print -delete
# --- noise: editor/backup leftovers, crash logs, dangling links, links back into this repo ---
find "$OUT" \( -name '*.bak' -o -name '*.bak.*' -o -name 'crash.log' \) -delete
find "$OUT" -xtype l -delete
find "$OUT" -type l -lname "$PWD/*" -delete
echo "snapshot written to $(pwd)/$OUT ($(du -sh "$OUT" | cut -f1))"
