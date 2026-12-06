#!/usr/bin/env bash
# git 通过 gh 拿 GitHub 凭据，只用 SSH 登录时也不卡住（NixOS 与各 FHS 发行版通用，免 sudo，可重复运行）：
#   1. ~/.gitconfig 里 github.com / gist.github.com 的凭据助手写成 `!gh auth git-credential`，按名字找 gh。
#      不用 `gh auth setup-git`：它写的是 gh 的绝对路径，NixOS 上带版本号，gh 升级并垃圾回收后就失效
#   2. 检查 gh 的 token 是否存在 KWallet 里：钱包没解锁时（只用 SSH 登录、没进桌面），gh 和调用它的
#      git 会一直等解锁窗口。token 要用 --insecure-storage 存进 hosts.yml（见 git-auth/README.md）
#   ./git-auth/install.sh          写入凭据助手、把 hosts.yml 收紧到 600；token 存放的问题只提示
#   ./git-auth/install.sh --check  只检查，不改任何东西；有问题时退出码为 1
set -euo pipefail
[[ $# -le 1 ]] || { echo "参数过多（见 --help）" >&2; exit 2; }
[[ $EUID -ne 0 ]] || { echo "请直接以普通用户运行 $0，不要加 sudo" >&2; exit 1; }

MODE=install
case "${1:-}" in
  "")        ;;
  --check)   MODE=check ;;
  -h|--help) sed -n '2,8p' "$0" | sed 's/^# \{0,1\}//'; exit 0 ;;
  *)         echo "未知选项: $1（见 --help）" >&2; exit 2 ;;
esac

HELPER='!gh auth git-credential'
CRED_HOSTS=(https://github.com https://gist.github.com)
# 先放一个空值，清掉别处（如系统 gitconfig）配的凭据助手，和 gh auth setup-git 的写法一样
WANT=$'\n'"$HELPER"
GH_HOSTS_YML="${GH_CONFIG_DIR:-${XDG_CONFIG_HOME:-$HOME/.config}/gh}/hosts.yml"
# 指向不存在的 D-Bus：gh 连不上密码服务会立刻放弃，不会去等锁着的钱包
NO_DBUS=unix:path=/nonexistent

fails=0
ok()   { echo "  [OK]   $*"; }
warn() { echo "  [WARN] $*"; }
fail() { echo "  [FAIL] $*"; fails=$((fails + 1)); }
# 写入模式下修不了的问题（要交互登录）只提示，不让 install-user.sh 中断
bad()  { if [[ $MODE == check ]]; then fail "$@"; else warn "$@"; fi; }

helpers() { git config --global --get-all "credential.$1.helper" || true; }
# gh auth logout 的 --no-revoke 只有较新版 gh 才有（Ubuntu 源的 2.46.0 会报 unknown flag），
# 按实际版本决定要不要写进提示里；不拿 -u 指定账号，免得自己解析 hosts.yml 猜错当前账号
logout_cmd() {
  local flag=""
  if gh auth logout --help 2>/dev/null | grep -q -- '--no-revoke'; then flag=" --no-revoke"; fi
  echo "DBUS_SESSION_BUS_ADDRESS=$NO_DBUS gh auth logout -h github.com$flag"
}
# 多个值显示在一行，空值（清掉别处配置的那一行）写成 (空)
show() {
  local l out=()
  while IFS= read -r l; do out+=("${l:-(空)}"); done <<<"$1"
  (IFS=,; echo "${out[*]}")
}

if ! command -v gh >/dev/null; then
  echo "没有 gh（GitHub CLI），git 的 GitHub 凭据还没配（gh 不是 user-apps 装的，这里补不上，要先装 gh 再重跑）" >&2
  if [[ -e /etc/NIXOS ]]; then
    echo "  NixOS：在 ohmylinux.toml 的 [packages] nix 中加入 \"gh\"，跑一次 ./bootstrap.sh 或 ohmylinux-rebuild" >&2
  else
    echo "  其他发行版：在 ohmylinux.toml 的 [packages] 里加上它（apt / dnf 写 \"gh\"，pacman 写 \"github-cli\"），重跑 ./bootstrap.sh" >&2
  fi
  [[ $MODE == check ]] && exit 1
  exit 0
fi

if [[ $MODE == install ]]; then
  echo "==> 凭据助手"
  for h in "${CRED_HOSTS[@]}"; do
    cur="$(helpers "$h")"
    if [[ $cur == "$WANT" ]]; then
      echo "  $h 已是 $HELPER"
      continue
    fi
    [[ -z $cur ]] || echo "  $h 原来是：$(show "$cur")"
    git config --global --unset-all "credential.$h.helper" || true
    git config --global --add "credential.$h.helper" ''
    git config --global --add "credential.$h.helper" "$HELPER"
    echo "  已把 $h 的凭据助手设为 $HELPER"
  done
else
  echo "==> 凭据助手"
  for h in "${CRED_HOSTS[@]}"; do
    cur="$(helpers "$h")"
    if [[ $cur == "$WANT" ]]; then
      ok "$h → $HELPER"
    elif [[ -z $cur ]]; then
      fail "$h 没配凭据助手，git 推拉 GitHub 的 https 仓库时拿不到 token"
    elif [[ $cur == */nix/store/* ]]; then
      fail "$h 的凭据助手写死了 Nix store 路径，gh 升级并垃圾回收后会失效：$(show "$cur")"
    else
      warn "$h 的凭据助手是 $(show "$cur")，不是 $HELPER"
    fi
  done
fi

echo "==> gh 能否取出 token"
# 禁掉会话 D-Bus：gh 连不上密码服务会立即放弃。探测只能证明这一次调用的结果：成功不代表别的 SSH
# 会话也一样，超时也不等于钱包就是锁着的。提示里只说探测到的事实，可能原因写成可能。
gh_note="" gh_rc=0
gh_note=$(DBUS_SESSION_BUS_ADDRESS=$NO_DBUS timeout 10 gh auth token -h github.com 2>&1 >/dev/null) || gh_rc=$?
case "$gh_rc" in
  0)
    if [[ -n "${GH_TOKEN:-}${GITHUB_TOKEN:-}" ]]; then
      ok "当前环境里有 GH_TOKEN/GITHUB_TOKEN，这一次 gh 不必去读密码服务"
    else
      ok "本次禁用会话 D-Bus 后，gh 成功取出了 token。其他 SSH 会话需单独验证"
    fi ;;
  124)
    bad "gh 在这次探测里 10 秒没返回。钱包锁着、解锁提示没地方显示是常见原因之一（只用 SSH 登录时尤其），但探测本身只能确认超时。先把 token 改存进 hosts.yml："
    echo "         $(logout_cmd)"
    echo "         DBUS_SESSION_BUS_ADDRESS=$NO_DBUS gh auth login -h github.com -p https --insecure-storage" ;;
  *)
    bad "gh 取不出 github.com 的 token：$(sed -n 1p <<<"$gh_note")。原因不止一种（没登录、当前账号不对、token 存进了钱包），先跑 DBUS_SESSION_BUS_ADDRESS=$NO_DBUS gh auth status 看当前账号；确认 SSH 下不卡的话，token 要用 --insecure-storage 存进 hosts.yml："
    echo "         DBUS_SESSION_BUS_ADDRESS=$NO_DBUS gh auth login -h github.com -p https --insecure-storage" ;;
esac

echo "==> hosts.yml 权限"
if [[ ! -f "$GH_HOSTS_YML" ]]; then
  echo "  还没有 hosts.yml，跳过"
else
  # -L：hosts.yml 可能是软链接，stat 不加 -L 只看链接自身（永远是 777），而 chmod 改的是目标
  mode="$(stat -Lc '%a' "$GH_HOSTS_YML" 2>/dev/null || echo '?')"
  # 按八进制解析权限值，兼容 stat 省略前导零的输出（0040 → 40、0000 → 0）：接受 1 至 4 位八进制数，拿整个数值做 077 掩码
  if [[ ! "$mode" =~ ^[0-7]{1,4}$ ]]; then
    bad "读不出 hosts.yml 的权限位（stat 返回 $mode）"
  elif (( (8#$mode & 077) == 0 )); then
    ok "group/other 都没有权限位（当前 $mode）"
  elif [[ $MODE == install ]]; then
    # 只去掉 group/other 的位，不动 owner：0440 这类文件收紧后应是 0400，用 chmod 600 会反过来给 owner 加上写权限
    if chmod go-rwx -- "$GH_HOSTS_YML"; then
      echo "  已去掉 group/other 的权限位：$mode → $(stat -Lc '%a' "$GH_HOSTS_YML")"
    else
      fail "收紧 hosts.yml 权限失败：chmod go-rwx '$GH_HOSTS_YML'"
    fi
  else
    fail "hosts.yml 是 $mode，group/other 还有权限位：chmod go-rwx '$GH_HOSTS_YML'（权限位只能看出这一点；里面有没有 token 得自己看）"
  fi
fi

[[ $MODE == check ]] || exit 0
echo
if ((fails)); then
  echo "有 $fails 项不对，见上面的提示；凭据助手可以运行 ./git-auth/install.sh 修复"
  exit 1
fi
echo "git 凭据配置正常"
