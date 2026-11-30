#!/usr/bin/env bash
# 编译带 WebGPU（Vulkan）推理后端的 MaaCore，装到 ~/.local/share/maa-gpu，供 ./maa-gpu 使用。
# 官方 Linux 版没有编译这个后端；补丁来自上游尚未合并的 PR：
#   https://github.com/MaaAssistantArknights/MaaAssistantArknights/pull/19223
# 该 PR 合并并发版后，这个脚本和 maa-gpu 就不再需要了。
# 依赖：git、cmake、python3、gh（已登录）、ninja（uv tool install ninja）。不需要 sudo。
set -euo pipefail

REPO_ROOT="$(cd "$(dirname "$0")/.." && pwd)"
# NixOS 下若当前不在构建环境里，自动借用 flake 的 maacore devShell 提供 cmake / ninja / vulkan
if [[ -e /etc/NIXOS ]] && { ! command -v cmake >/dev/null || ! command -v ninja >/dev/null; }; then
  exec nix develop "$REPO_ROOT#maacore" --command "$0" "$@"
fi

SRC="${XDG_CACHE_HOME:-$HOME/.cache}/arknights-setup/maa-src"
PREFIX="${XDG_DATA_HOME:-$HOME/.local/share}/maa-gpu"
REPO=MaaAssistantArknights/MaaAssistantArknights
PR=19223
# 固定时（2026-11-26）PR 的头部提交。PR 还没合并，作者随时可以往里推新提交；
# 头部变了就停下来，读过新差异、改掉这里再编译，不直接编译没看过的代码
PR_HEAD=bed9be8a39b2f9c8be728f89431e699e6952a8ef

[[ -d "$SRC/.git" ]] || git clone --depth 1 --branch dev-v2 "https://github.com/$REPO" "$SRC"
cd "$SRC"
git fetch --depth 1 origin dev-v2
git checkout -q -f -B gpu-linux FETCH_HEAD
git reset --hard -q FETCH_HEAD
git clean -fd -q

# 只取 PR 的差异并应用到上游开发分支上；应用前先自己读一遍这份差异。
IFS=$'\t' read -r pr_state pr_head < <(gh pr view "$PR" -R "$REPO" --json state,headRefOid -q '[.state, .headRefOid] | @tsv')
if [[ "$pr_state" == MERGED ]]; then
  echo "PR #$PR 已合并，直接编译上游分支"
elif [[ "$pr_head" != "$PR_HEAD" ]]; then
  echo "PR #$PR 的头部提交变了：" >&2
  echo "  脚本里记的是 $PR_HEAD" >&2
  echo "  现在是       $pr_head" >&2
  echo "先看新差异（gh pr diff $PR -R $REPO），确认没问题后把本脚本的 PR_HEAD 改成新值再跑。" >&2
  exit 1
else
  gh pr diff "$PR" -R "$REPO" > ../pr-$PR.diff
  git apply ../pr-$PR.diff
fi

git submodule update --init --depth 1 --recursive src/MaaUtils
python3 tools/maadeps-download.py      # 预编译依赖和交叉工具链，约 220MB

cmake --preset linux-x64 -DINSTALL_RESOURCE=ON
cmake --build --preset linux-x64-Release
rm -rf "$PREFIX"
cmake --install build --config Release --prefix "$PREFIX"
echo "已安装到 $PREFIX"
