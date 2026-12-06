#!/usr/bin/env bash
# 装 zsh + oh-my-zsh + powerlevel10k + 两个常用插件，把配置软链接回仓库，并把登录 shell 换成 zsh。
# 重复跑没关系：已经装过的就 git pull 更新。
set -euo pipefail
[[ $# -le 1 ]] || exit 2
case "${1:-}" in
  -h|--help) echo "用法：zsh/install.sh "; exit 0 ;;
  "") ;;
  *) echo "用法：zsh/install.sh " >&2; exit 2 ;;
esac
[[ $EUID -ne 0 ]] || { echo "请直接以普通用户运行 $0（不要加 sudo），否则会改写 /root/.zshrc" >&2; exit 1; }
cd "$(dirname "$0")"
REPO_DIR=$PWD

if [[ -e /etc/NIXOS ]]; then
  for cmd in zsh git; do
    command -v "$cmd" >/dev/null || { echo "未找到 $cmd，请检查 nixos/configuration.nix" >&2; exit 1; }
  done
else
  missing_pkgs=()
  for pkg in zsh git zoxide; do
    command -v "$pkg" >/dev/null || missing_pkgs+=("$pkg")
  done
  if (( ${#missing_pkgs[@]} )); then
    echo "缺少依赖：${missing_pkgs[*]}（本脚本免 sudo，请先用当前发行版的包管理器安装后再重跑）" >&2
    exit 1
  fi
fi

ZSH_DIR=$HOME/.oh-my-zsh
CUSTOM=$ZSH_DIR/custom

# 直接 git clone，不跑官方的 curl | sh 安装脚本（它会改写 ~/.zshrc 并当场切 shell）
clone_or_pull() {  # 仓库地址 目标目录
  if [[ -d $2/.git ]]; then
    # 断网或上游临时不可达时只提示，不让整个 install-user.sh 在这里中止
    git -C "$2" pull --ff-only --quiet || echo "警告：更新 $(basename "$2") 失败（网络不通？），沿用现有版本" >&2
  else
    git clone --depth 1 --quiet "$1" "$2"
  fi
}
clone_or_pull https://github.com/ohmyzsh/ohmyzsh.git                   "$ZSH_DIR"
clone_or_pull https://github.com/romkatv/powerlevel10k.git             "$CUSTOM/themes/powerlevel10k"
clone_or_pull https://github.com/zsh-users/zsh-autosuggestions.git     "$CUSTOM/plugins/zsh-autosuggestions"
clone_or_pull https://github.com/zsh-users/zsh-syntax-highlighting.git "$CUSTOM/plugins/zsh-syntax-highlighting"

[[ -f p10k.zsh ]] || cp "$CUSTOM/themes/powerlevel10k/config/p10k-lean.zsh" p10k.zsh

link() {  # 仓库文件 家目录文件；原来有普通文件就留个 .bak
  if [[ -e $2 && ! -L $2 ]]; then mv -v "$2" "$2.bak"; fi
  ln -sfn "$1" "$2"
}
link "$REPO_DIR/zshrc"    "$HOME/.zshrc"
link "$REPO_DIR/p10k.zsh" "$HOME/.p10k.zsh"

ME="$(id -un)"
CURRENT_SHELL="$(getent passwd "$ME" | cut -d: -f7)"
if [[ "$(basename "$CURRENT_SHELL")" != "zsh" ]]; then
  if [[ -e /etc/NIXOS ]]; then
    echo "提示：NixOS 登录 shell 由 nixos/configuration.nix 的 users.users.$ME.shell = pkgs.zsh 管理，执行 ohmylinux-rebuild 生效。"
  else
    # 优先选在 /etc/shells 里登记过的系统 zsh（避免 Linuxbrew 的 zsh 被 chsh 拒绝）
    ZSH_BIN=""
    for cand in /usr/bin/zsh /bin/zsh "$(command -v zsh)"; do
      if [[ -x "$cand" ]] && grep -qxF "$cand" /etc/shells 2>/dev/null; then
        ZSH_BIN="$cand"
        break
      fi
    done
    if [[ -n "$ZSH_BIN" ]]; then
      # chsh 要输入当前用户密码：非交互终端、没装 chsh（Fedora 最小安装缺 util-linux-user）或取消输入时只提示，不中断安装
      if [[ -t 0 ]] && command -v chsh >/dev/null 2>&1 && chsh -s "$ZSH_BIN"; then
        echo "登录 shell 已换成 $ZSH_BIN，重新登录后所有地方生效；新开的终端窗口现在就是 zsh。"
      else
        echo "提示：未能自动切换登录 shell，请手动运行：sudo usermod -s $ZSH_BIN $ME" >&2
      fi
    else
      echo "未在 /etc/shells 中找到可用 zsh，请手动检查 /etc/shells 后运行 chsh。" >&2
    fi
  fi
fi
echo "zsh 装好了。"
