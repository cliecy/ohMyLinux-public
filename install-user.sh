#!/usr/bin/env bash
# 免 sudo 部署全部用户级软链接、终端配置、字体、KDE/Hyprland 共存项与输入法。
# Kubuntu (main) 与 NixOS (nixos) 通用，可重复运行（幂等）。
set -euo pipefail
[[ $EUID -ne 0 ]] || { echo "请直接以普通用户运行 $0，不要加 sudo" >&2; exit 1; }
cd "$(dirname "$0")"
REPO="$PWD"
CONF="${XDG_CONFIG_HOME:-$HOME/.config}"
DATA="${XDG_DATA_HOME:-$HOME/.local/share}"
WITH_GAMING=0
WITH_ARKNIGHTS=0
WITH_VSCODE_EXT=0
WITH_RIME_GRAM=0
REFRESH_FCITX5=0

while (($#)); do
  case "$1" in
    --with-gaming)     WITH_GAMING=1 ;;
    --with-arknights)  WITH_ARKNIGHTS=1 ;;
    --with-vscode-ext) WITH_VSCODE_EXT=1 ;;
    --with-rime-gram)  WITH_RIME_GRAM=1 ;;
    --refresh-fcitx5)  REFRESH_FCITX5=1 ;;
    -h|--help)
      cat <<'EOF'
用法：./install-user.sh [选项]
  --with-gaming      写入 Steam Gaming Mode 用户级显示器参数（NixOS）或安装会话
  --with-arknights   链接 MAA 用户级配置与脚本
  --with-vscode-ext  按 snapshot/packages/vscode-extensions.txt 恢复 VS Code 插件
  --with-rime-gram   下载万象语言模型 wanxiang-lts-zh-hans.gram（约 386MB）
  --refresh-fcitx5   强制按仓库模板重写 ~/.config/fcitx5/profile
EOF
      exit 0
      ;;
    *) echo "未知选项: $1" >&2; exit 2 ;;
  esac
  shift
done

# 纯 NVIDIA 独显直连的机器上跳过 Steam Gaming Mode 与 Waydroid/MAA（原因见 bootstrap.sh 同名判断）。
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
if (( WITH_GAMING || WITH_ARKNIGHTS )) && [[ "${OHMYLINUX_FORCE_NVIDIA_EXTRAS:-0}" != "1" ]] && is_pure_nvidia; then
  echo "检测到纯 NVIDIA 显卡：跳过 Steam Gaming Mode 与 Waydroid/MAA（--with-gaming / --with-arknights 已忽略）"
  WITH_GAMING=0
  WITH_ARKNIGHTS=0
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
echo "=== [4/8] 用户态直装软件层（user-apps：curl 脚本 / 全局工具 / 绿色桌面包）==="
./user-apps/install.sh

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
  [[ -d "$REPO/snapshot/config/$d" ]] || continue
  if [[ ! -e "$CONF/$d" ]]; then
    mkdir -p "$CONF"
    cp -a "$REPO/snapshot/config/$d" "$CONF/$d"
    echo "已恢复 $CONF/$d"
  fi
done

if [[ -f "$REPO/snapshot/config/environment.d/90-fcitx5.conf" ]]; then
  mkdir -p "$CONF/environment.d"
  cp -a "$REPO/snapshot/config/environment.d/90-fcitx5.conf" "$CONF/environment.d/90-fcitx5.conf"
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
echo "=== [7/8] 输入法配置（fcitx5 + 雾凇拼音 rime-ice + 个人词库）==="
RIME_DIR="$DATA/fcitx5/rime"
mkdir -p "$RIME_DIR"
# NixOS 下 rime-ice 由系统包提供；Ubuntu/Kubuntu 下自动拉取上游词库
if [[ ! -e /etc/NIXOS ]]; then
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

if [[ -d "$REPO/snapshot/rime" ]]; then
  for p in "$REPO"/snapshot/rime/*.custom.yaml "$REPO"/snapshot/rime/custom_phrase*.txt; do
    [[ -e "$p" ]] && cp -a "$p" "$RIME_DIR/"
  done
  # 词频库与同步状态只在新机器上首次恢复：快照里的是上次备份时的旧数据，
  # 覆盖线上会回滚之后学到的词频，而且 fcitx5 运行中改它的 LevelDB 文件可能损坏词库
  for p in "$REPO"/snapshot/rime/*.userdb "$REPO"/snapshot/rime/sync \
           "$REPO"/snapshot/rime/user.yaml "$REPO"/snapshot/rime/installation.yaml; do
    [[ -e "$p" && ! -e "$RIME_DIR/$(basename "$p")" ]] && cp -a "$p" "$RIME_DIR/"
  done
  echo "已同步个人 Rime 配置与短语 -> $RIME_DIR"
fi

if (( WITH_RIME_GRAM )) && [[ ! -f "$RIME_DIR/wanxiang-lts-zh-hans.gram" ]]; then
  echo "正在下载万象语言模型 wanxiang-lts-zh-hans.gram ..."
  curl -fL --connect-timeout 15 -o "$RIME_DIR/wanxiang-lts-zh-hans.gram" \
    "https://github.com/amzxyz/RIME-LMDG/releases/download/LTS/wanxiang-lts-zh-hans.gram" \
    || echo "警告：下载万象语言模型失败" >&2
fi

mkdir -p "$CONF/fcitx5/conf"
if [[ -d "$REPO/snapshot/config/fcitx5/conf" ]]; then
  for f in "$REPO"/snapshot/config/fcitx5/conf/*; do
    [[ -f "$f" && ! -f "$CONF/fcitx5/conf/$(basename "$f")" ]] && cp -a "$f" "$CONF/fcitx5/conf/"
  done
fi
[[ -f "$REPO/snapshot/config/fcitx5/config" && ! -f "$CONF/fcitx5/config" ]] \
  && cp -a "$REPO/snapshot/config/fcitx5/config" "$CONF/fcitx5/config"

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

  if (( has_wetypex )); then
    cat > "$CONF/fcitx5/profile" <<'EOF'
[Groups/0]
Name=默认
Default Layout=us
DefaultIM=wetypex

[Groups/0/Items/0]
Name=keyboard-us

[Groups/0/Items/1]
Name=wetypex

[Groups/0/Items/2]
Name=rime

[Groups/0/Items/3]
Name=mozc

[GroupOrder]
0=默认
EOF
    echo "已生成 fcitx5 输入法组：keyboard-us / wetypex（默认）/ rime / mozc"
  else
    cat > "$CONF/fcitx5/profile" <<'EOF'
[Groups/0]
Name=默认
Default Layout=us
DefaultIM=rime

[Groups/0/Items/0]
Name=keyboard-us

[Groups/0/Items/1]
Name=rime

[Groups/0/Items/2]
Name=mozc

[GroupOrder]
0=默认
EOF
    echo "已生成 fcitx5 输入法组：keyboard-us / rime（默认）/ mozc"
  fi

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
echo "=== [8/8] 应用启动项覆盖与可选模块 ==="
if [[ -d "$REPO/snapshot/local-share/applications" ]]; then
  mkdir -p "$DATA/applications"
  for f in "$REPO"/snapshot/local-share/applications/*.desktop; do
    [[ -f "$f" ]] || continue
    base="$(basename "$f")"
    # NixOS 下 ai-desktop.nix / pkgs.qq 已在包内处理好 FHS 与输入法参数，且无 /opt、/usr/bin，避免覆盖成死路径
    if [[ -e /etc/NIXOS ]]; then
      case "$base" in
        chatgpt.desktop|com.anthropic.Claude.desktop|qq.desktop|qoder.desktop)
          rm -f "$DATA/applications/$base"
          continue
          ;;
      esac
    fi
    if [[ -f "/usr/share/applications/$base" || -f "/run/current-system/sw/share/applications/$base" ]]; then
      # 把硬编码的 /usr/bin/<cmd> 转为直接调 PATH 中的 <cmd>（兼容 NixOS 非 FHS），并校验目标命令存在；
      # @HOME@ 是仓库模板里的用户名占位符（由本仓库 git archive 导出时替换），
      # 本机 backup.sh 重新生成的 .desktop 里则是你自己的真实路径，两个都兼顾
      rendered="$(sed -E "s#@HOME@/#$HOME/#g; s#/home/${USER:-$(id -un)}/#$HOME/#g; s#^Exec=/usr/bin/#Exec=#g" "$f")"
      first_exec="$(awk -F= '/^Exec=/{print $2; exit}' <<< "$rendered" | awk '{print $1}')"
      [[ "$first_exec" == "env" ]] && first_exec="$(awk -F= '/^Exec=/{print $2; exit}' <<< "$rendered" \
        | awk '{for(i=2;i<=NF;i++) if($i !~ /=/){print $i; exit}}')"
      if [[ -n "$first_exec" ]]; then
        if [[ "$first_exec" == /* ]]; then
          [[ -x "$first_exec" ]] || continue
        else
          command -v "$first_exec" >/dev/null 2>&1 || continue
        fi
      fi
      printf '%s\n' "$rendered" > "$DATA/applications/$base"
      echo "已应用启动项覆盖：$DATA/applications/$base"
    fi
  done
fi

if (( WITH_GAMING )); then
  echo "==> 部署 Steam Gaming Mode 用户参数"
  ./gaming-mode/install.sh
fi

if (( WITH_ARKNIGHTS )); then
  echo "==> 链接 MAA 用户级配置与脚本"
  ./arknights/install.sh --user-only
fi

if (( WITH_VSCODE_EXT )) && command -v code >/dev/null 2>&1 && [[ -f "$REPO/snapshot/packages/vscode-extensions.txt" ]]; then
  echo "==> 恢复 VS Code 扩展"
  installed_ext="$(code --list-extensions 2>/dev/null || true)"
  while read -r ext; do
    [[ -n "$ext" ]] || continue
    grep -qxFi "$ext" <<< "$installed_ext" || code --install-extension "$ext" --force || true
  done < "$REPO/snapshot/packages/vscode-extensions.txt"
fi

echo
echo "用户级配置全部就绪。"
