#!/usr/bin/env bash
# 带侧键鼠标的通用映射（keyd，系统层生效：Hyprland、KDE、游戏模式里都一样）：
#   前侧键（BTN_EXTRA）→ Super+Tab（Hyprland 里切到下一个非空工作区）
#   后侧键（BTN_SIDE） → 按住等于按住 Super（配合左键拖窗口、配合其他键用快捷键）
# 不绑定具体型号：自动找出当前接着的、带这两个侧键的鼠标，写进 /etc/keyd/ohmylinux-side-buttons.conf。
# 换了鼠标重跑一次即可。需要 sudo。
#   ./install.sh               识别并安装
#   ./install.sh --list        只列出识别到的鼠标，不改系统
#   ./install.sh --uninstall   删掉映射（keyd 本身保留）
set -euo pipefail
[[ $# -le 1 ]] || exit 2
case "${1:-}" in
  -h|--help) echo "用法：mouse-buttons/install.sh --uninstall|--list"; exit 0 ;;
  ""|--uninstall|--list) ;;
  *) echo "用法：mouse-buttons/install.sh --uninstall|--list" >&2; exit 2 ;;
esac
cd "$(dirname "$0")"

CONF=/etc/keyd/ohmylinux-side-buttons.conf
BTN_SIDE=275    # 0x113
BTN_EXTRA=276   # 0x114

# /proc/bus/input/devices 里 KEY 位图是空格分隔的 64 位十六进制字，高位在前
has_bit() {  # 位图 位号
  local -a words
  read -r -a words <<< "$1"
  local n=${#words[@]} idx=$(( $2 / 64 ))
  (( idx < n )) || return 1
  (( (16#${words[n - 1 - idx]} >> ($2 % 64)) & 1 ))
}

detect() {
  local line id="" key="" rel=0
  local -A seen=()
  check() {
    # 0fac 是 keyd 自己的虚拟设备
    [[ -n "$id" && "$id" != 0fac:* && "$id" != 0000:0000 ]] || return 0
    (( rel )) && has_bit "$key" "$BTN_SIDE" && has_bit "$key" "$BTN_EXTRA" || return 0
    [[ -n "${seen[$id]:-}" ]] && return 0
    seen[$id]=1
    echo "$id"
  }
  while IFS= read -r line || [[ -n "$line" ]]; do
    case "$line" in
      "I: "*)
        if [[ "$line" =~ Vendor=([0-9a-fA-F]{4}).*Product=([0-9a-fA-F]{4}) ]]; then
          id="${BASH_REMATCH[1],,}:${BASH_REMATCH[2],,}"
        else
          id=""
        fi
        key=""; rel=0 ;;
      "B: KEY="*) key="${line#B: KEY=}" ;;
      "B: REL="*) rel=1 ;;
      "") check; id="" ;;
    esac
  done < /proc/bus/input/devices
  check
}

case "${1:-}" in
  --list)
    ids="$(detect)"
    if [[ -n "$ids" ]]; then echo "$ids"; else echo "没有识别到带两个侧键的鼠标"; fi
    exit 0
    ;;
  --uninstall)
    sudo rm -fv "$CONF"
    sudo systemctl restart keyd 2>/dev/null || true
    echo "已删除侧键映射（keyd 本身保留）。"
    exit 0
    ;;
  "") ;;
  *) echo "未知选项: $1（见脚本开头的说明）" >&2; exit 2 ;;
esac

mapfile -t ids < <(detect)
if (( ${#ids[@]} == 0 )); then
  echo "没有识别到带两个侧键（BTN_SIDE + BTN_EXTRA）的鼠标，跳过。接上鼠标后重跑 $0。"
  exit 0
fi
echo "==> 识别到带侧键的鼠标：${ids[*]}"

if [[ -e /etc/NIXOS ]]; then
  if ! systemctl cat keyd.service >/dev/null 2>&1; then
    echo "keyd 服务还没有启用：在 ohmylinux.toml 里设 features.mouse_buttons = true，运行 ohmylinux-rebuild 后再重跑本脚本。" >&2
    exit 1
  fi
elif ! command -v keyd >/dev/null 2>&1 && ! command -v keyd.rvaiya >/dev/null 2>&1; then
  if command -v apt-get >/dev/null 2>&1; then
    sudo apt-get install -y keyd
  else
    echo "缺少 keyd，请先使用当前发行版的包管理器安装 keyd 后重跑本脚本。" >&2
    exit 1
  fi
fi

tmp="$(mktemp)"
trap 'rm -f "$tmp"' EXIT
{
  echo "# 由 ohMyLinux mouse-buttons/install.sh 自动生成；换了鼠标就重跑它。"
  echo "# 不加 k:/m: 前缀：有的鼠标会拆成好几个输入设备，侧键所在的那个不一定被认成鼠标，全部接管最稳。"
  echo "[ids]"
  printf '%s\n' "${ids[@]}"
  echo
  echo "[main]"
  echo "# 前侧键 → Super+Tab"
  echo "mouse2 = M-tab"
  echo "# 后侧键 → 按住即 Super"
  echo "mouse1 = layer(meta)"
} > "$tmp"
sudo install -D -m 644 "$tmp" "$CONF"
sudo systemctl enable keyd 2>/dev/null || true
sudo systemctl restart keyd
echo "已写入 $CONF"
