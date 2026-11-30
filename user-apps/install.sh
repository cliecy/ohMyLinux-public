#!/usr/bin/env bash
# 用户态直装软件层（user-apps）：统一管理所有不受系统包管理器（apt / nixpkgs）控制的软件。
# 覆盖三类用户态软件：
#   1. 单行官方脚本直装并自带原位热更新的 CLI（bun / uv / claude / opencode 等）
#   2. 运行时全局工具（snapshot/packages/bun-global.txt 与 uv-tools.txt）
#   3. 绿色目录 / 压缩包 / AppImage 桌面应用（~/.local/opt/<app>，通过 portable-install 统一收口，如 Antigravity）
#
#   ./user-apps/install.sh            安装缺失项并对齐软链接与桌面图标
#   ./user-apps/install.sh --update   安装缺失项并并行升级全部 CLI 工具
set -euo pipefail
[[ $EUID -ne 0 ]] || { echo "请直接以普通用户运行 $0，不要加 sudo" >&2; exit 1; }
cd "$(dirname "$0")" || exit 1
HERE="$PWD"
REPO="$(cd .. && pwd)"

DO_UPDATE=0
[[ "${1:-}" == "--update" ]] && DO_UPDATE=1

BIN="$HOME/.local/bin"
CONF="${XDG_CONFIG_HOME:-$HOME/.config}"
mkdir -p "$BIN" "$CONF/environment.d" "$HOME/.local/opt"

# NixOS 非 FHS 环境：确保当前 shell 已加载 /etc/set-environment 中的 NIX_LD 与 NIX_LD_LIBRARY_PATH，
# 否则刚装完系统尚未重登时，claude / opencode / bun / uv 官方安装脚本内直接执行预编译 ELF 会因缺少 NIX_LD 报错。
# 纯 SSH 新用户 / 容器里可能没设 XDG_* 目录变量，而 /etc/set-environment 会引用它们：先给安全默认值避免 unbound variable。
if [[ -e /etc/NIXOS && -r /etc/set-environment && -z "${NIX_LD:-}" ]]; then
  export XDG_STATE_HOME="${XDG_STATE_HOME:-$HOME/.local/state}" \
         XDG_CACHE_HOME="${XDG_CACHE_HOME:-$HOME/.cache}" \
         XDG_RUNTIME_DIR="${XDG_RUNTIME_DIR:-/run/user/$(id -u)}"
  # shellcheck source=/dev/null
  . /etc/set-environment
fi

export PATH="$HOME/.local/bin:$HOME/.opencode/bin:$HOME/.bun/bin:$HOME/.pi/agent/bin:$HOME/.lmstudio/bin:/run/wrappers/bin:/etc/profiles/per-user/${USER:-$(id -un)}/bin:$HOME/.nix-profile/bin:/run/current-system/sw/bin:$PATH"

# 清理旧命名残留并写入图形会话全局 PATH（NixOS 下显式兜底 /run/current-system/sw/bin 等非 FHS 路径）
rm -f "$CONF/environment.d/90-agents-path.conf" "$BIN/agents-up"
if [[ -e /etc/NIXOS ]]; then
  cat > "$CONF/environment.d/90-user-apps-path.conf" <<'EOF'
PATH=$HOME/.local/bin:$HOME/.opencode/bin:$HOME/.bun/bin:$HOME/.pi/agent/bin:$HOME/.lmstudio/bin:/run/wrappers/bin:/etc/profiles/per-user/$USER/bin:$HOME/.nix-profile/bin:/run/current-system/sw/bin:$PATH
EOF
else
  cat > "$CONF/environment.d/90-user-apps-path.conf" <<'EOF'
PATH=$HOME/.local/bin:$HOME/.opencode/bin:$HOME/.bun/bin:$HOME/.pi/agent/bin:$HOME/.lmstudio/bin:$PATH
EOF
fi

# 1. 挂载通用收口安装器 portable-install 与一键并行更新器 user-apps-up
ln -sfn "$HERE/bin/portable-install" "$BIN/portable-install"
ln -sfn "$HERE/bin/user-apps-up" "$BIN/user-apps-up"

# 2. 用户态基础运行时（bun 与 uv；~/.zshrc 是仓库软链接，传 SHELL= 阻止安装器往里追加硬编码绝对路径）
if ! command -v bun >/dev/null 2>&1; then
  echo "==> 安装 Bun 运行时 -> ~/.bun/bin/bun"
  curl -fsSL --connect-timeout 15 https://bun.sh/install | env SHELL=/bin/true bash >/dev/null \
    || echo "警告：Bun 安装失败，稍后可重跑 ./user-apps/install.sh" >&2
  export PATH="$HOME/.bun/bin:$PATH"
fi

if ! command -v uv >/dev/null 2>&1; then
  echo "==> 安装 uv 运行时 -> ~/.local/bin/uv"
  curl -LsSf --connect-timeout 15 https://astral.sh/uv/install.sh | env UV_NO_MODIFY_PATH=1 sh >/dev/null \
    || echo "警告：uv 安装失败，稍后可重跑 ./user-apps/install.sh" >&2
fi

# 3. 单行 curl | sh 自更新 CLI 工具
if ! command -v claude >/dev/null 2>&1; then
  echo "==> 安装 Claude Code (官方原生安装器) ..."
  curl -fsSL --connect-timeout 15 https://claude.ai/install.sh | bash \
    || echo "警告：Claude Code 安装失败，稍后可重跑 ./user-apps/install.sh" >&2
else
  echo "==> Claude Code 已就绪: $(command -v claude)"
fi

if ! command -v opencode >/dev/null 2>&1; then
  echo "==> 安装 OpenCode (官方原生安装器) ..."
  curl -fsSL --connect-timeout 15 https://opencode.ai/install | bash \
    || echo "警告：OpenCode 安装失败，稍后可重跑 ./user-apps/install.sh" >&2
else
  echo "==> OpenCode 已就绪: $(command -v opencode)"
fi

# 其余官方单行脚本直装、自带自更新的 CLI：命令名 → 安装脚本（及参数）
#   agy / omp / magpie 后台自更新；pi 用 `pi update`，pixi 用 `pixi self-update`（见 user-apps-up）
#   pixi 直接落到 ~/.local/bin 且不改 shell rc（~/.zshrc 是指向本仓库的软链接）
#   magpie 加 --gui：NixOS 没有 ldconfig 可查的 WebKitGTK，依赖由 nix-ld 提供
declare -A CURL_TOOLS=(
  [agy]="https://antigravity.google/cli/install.sh"
  [pi]="https://pi.dev/install.sh"
  [omp]="https://omp.sh/install"
  [pixi]="https://pixi.sh/install.sh"
  [magpie]="https://usemagpie.ai/install.sh"
)
declare -A CURL_TOOL_ARGS=([magpie]="--gui")
for tool in agy pi omp pixi magpie; do
  if command -v "$tool" >/dev/null 2>&1; then
    echo "==> $tool 已就绪: $(command -v "$tool")"
    continue
  fi
  echo "==> 安装 $tool (官方安装脚本) ..."
  # shellcheck disable=SC2086
  curl -fsSL --connect-timeout 15 "${CURL_TOOLS[$tool]}" \
    | PIXI_BIN_DIR="$BIN" PIXI_NO_PATH_UPDATE=1 bash -s -- ${CURL_TOOL_ARGS[$tool]:-} \
    || echo "警告：$tool 安装失败，稍后可重跑 ./user-apps/install.sh" >&2
done

# Hermes Agent（NousResearch）：装到 ~/.hermes，命令挂 ~/.local/bin/hermes，`hermes update` 自更新。
# 安装器会往登录 shell 的 rc 里追加 PATH 行；~/.zshrc 是本仓库软链接且已含 ~/.local/bin，传 SHELL=/bin/true 让它不碰 zshrc。
if ! command -v hermes >/dev/null 2>&1; then
  echo "==> 安装 Hermes Agent (官方安装脚本) ..."
  curl -fsSL --connect-timeout 15 https://hermes-agent.nousresearch.com/install.sh | env SHELL=/bin/true bash \
    || echo "警告：Hermes Agent 安装失败，稍后可重跑 ./user-apps/install.sh" >&2
else
  echo "==> Hermes Agent 已就绪: $(command -v hermes)"
fi

# gopls 在 NixOS 下由 apps.nix 提供；Ubuntu 上沿用 go install
if ! command -v gopls >/dev/null 2>&1 && command -v go >/dev/null 2>&1; then
  echo "==> 安装 gopls (go install) ..."
  go install golang.org/x/tools/gopls@latest || echo "警告：gopls 安装失败" >&2
fi

# NixOS 下由 apps.nix 提供、Ubuntu APT 源内暂无的现代终端工具（从上游 GitHub Releases 拉取静态预编译版到 ~/.local/bin）
install_gh_static_cli() {
  [[ "$(uname -m)" == "x86_64" ]] || return 0
  local cmd="$1" url="$2"; shift 2
  local bins=("$@")
  if command -v "$cmd" >/dev/null 2>&1; then
    echo "==> $cmd 已就绪: $(command -v "$cmd")"
    return 0
  fi
  echo "==> 安装 $cmd (GitHub Release 预编译二进制) ..."
  local tmp_d archive
  tmp_d="$(mktemp -d)"
  archive="$tmp_d/$(basename "$url")"
  if curl -fsSL --connect-timeout 15 -o "$archive" "$url"; then
    case "$archive" in
      *.zip)    unzip -q "$archive" -d "$tmp_d/out" ;;
      *.tar.gz) mkdir -p "$tmp_d/out" && tar -xzf "$archive" -C "$tmp_d/out" ;;
      *.tar.xz) mkdir -p "$tmp_d/out" && tar -xJf "$archive" -C "$tmp_d/out" ;;
    esac
    local b found
    for b in "${bins[@]}"; do
      found="$(find "$tmp_d/out" -type f -name "$b" | head -n1 || true)"
      [[ -n "$found" ]] && install -m 755 "$found" "$BIN/$b"
    done
  else
    echo "警告：$cmd 下载失败，稍后可重跑 ./user-apps/install.sh" >&2
  fi
  rm -rf "$tmp_d"
}
install_gh_static_cli yazi   "https://github.com/sxyazi/yazi/releases/latest/download/yazi-x86_64-unknown-linux-musl.zip" yazi ya
install_gh_static_cli zellij "https://github.com/zellij-org/zellij/releases/latest/download/zellij-x86_64-unknown-linux-musl.tar.gz" zellij
install_gh_static_cli typst  "https://github.com/typst/typst/releases/latest/download/typst-x86_64-unknown-linux-musl.tar.xz" typst

# 4. Bun 全局工具恢复（@openai/codex + snapshot/packages/bun-global.txt）
if command -v bun >/dev/null 2>&1; then
  bun_pkgs=("@openai/codex")
  if [[ -f "$REPO/snapshot/packages/bun-global.txt" ]]; then
    while read -r pkg; do
      [[ -n "$pkg" ]] && bun_pkgs+=("$pkg")
    done < "$REPO/snapshot/packages/bun-global.txt"
  fi
  global_pkg_json="$HOME/.bun/install/global/package.json"
  missing_bun=()
  for pkg in "${bun_pkgs[@]}"; do
    if [[ ! -f "$global_pkg_json" ]] || ! grep -qF "\"$pkg\"" "$global_pkg_json" 2>/dev/null; then
      [[ "$pkg" == "@openai/codex" ]] && command -v codex >/dev/null 2>&1 && continue
      missing_bun+=("$pkg")
    fi
  done
  if (( ${#missing_bun[@]} )); then
    echo "==> 使用 Bun 恢复全局工具: ${missing_bun[*]}"
    bun add -g "${missing_bun[@]}" || echo "警告：部分 Bun 全局包安装失败" >&2
  fi
fi

# 5. uv 全局工具恢复（snapshot/packages/uv-tools.txt）
# 不在 PyPI 上的工具在这里登记安装源
declare -A UV_TOOL_SRC=(
  [gsched]="git+https://github.com/cliecy/gsched-gtop"
  [gtop-tui]="git+https://github.com/cliecy/gtop-tui"
)
if command -v uv >/dev/null 2>&1 && [[ -f "$REPO/snapshot/packages/uv-tools.txt" ]]; then
  installed_uv="$(uv tool list 2>/dev/null | awk '/^[a-zA-Z0-9._-]+ v[0-9]/{print $1}' || true)"
  while read -r tool; do
    [[ -n "$tool" ]] || continue
    if ! grep -qxF "$tool" <<< "$installed_uv"; then
      echo "==> 使用 uv 恢复工具: $tool"
      uv tool install "${UV_TOOL_SRC[$tool]:-$tool}" || echo "警告：uv tool install $tool 失败" >&2
    fi
  done < <(awk '/^[a-zA-Z0-9._-]+ v[0-9]/{print $1}' "$REPO/snapshot/packages/uv-tools.txt")
fi

# 6. ~/.local/opt 绿色桌面软件恢复（以 Antigravity 为代表，支持本地目录直接收口或从更新源自动拉取）
install_or_fetch_antigravity() {
  if [[ -d "$REPO/Antigravity-x64" ]]; then
    echo "==> 检测到仓库根目录下的 Antigravity-x64，正在收口安装到 ~/.local/opt/antigravity ..."
    "$BIN/portable-install" --move "$REPO/Antigravity-x64" antigravity
    return
  fi
  [[ -d "$HOME/.local/opt/antigravity" ]] && return 0

  # 旧的自动更新清单（antigravity-hub-auto-updater …/manifest/latest-linux.yml）已下线（404），
  # 改为从官方下载页取当前 linux-x64 包的直链。只接受 storage.googleapis.com/antigravity-public/ 下的地址，
  # 下载后按服务端给出的长度校验完整性（GCS 不提供 sha512，来源由 HTTPS 保证）。
  local page pkg_url tmp_dir tmp_pkg want_len got_len
  page="$(curl -fsSL --connect-timeout 10 https://antigravity.google/download 2>/dev/null || true)"
  pkg_url="$(grep -oE 'https://storage\.googleapis\.com/antigravity-public/antigravity-hub/[0-9][A-Za-z0-9.-]*/linux-x64/Antigravity\.tar\.gz' <<< "$page" | head -1)"
  if [[ -z "$pkg_url" ]]; then
    echo "警告：没在 antigravity.google/download 找到 Linux 下载链接，跳过 Antigravity（可手动下载后 portable-install）" >&2
    return 0
  fi
  echo "==> 正在从官方下载页拉取 Antigravity ($pkg_url) ..."
  tmp_dir="$(mktemp -d)"
  tmp_pkg="$tmp_dir/Antigravity.tar.gz"
  want_len="$(curl -fsSLI --connect-timeout 15 "$pkg_url" 2>/dev/null | tr -d '\r' | awk 'tolower($1)=="content-length:"{len=$2+0} END{if(len>0) print len}' || true)"
  if curl -fL --connect-timeout 15 -o "$tmp_pkg" "$pkg_url"; then
    got_len="$(stat -c %s "$tmp_pkg")"
    if [[ -z "$want_len" || "$got_len" != "$want_len" ]] || ! tar -tzf "$tmp_pkg" >/dev/null 2>&1; then
      echo "警告：Antigravity 下载不完整或不是有效的 tar.gz，已放弃安装" >&2
    else
      "$BIN/portable-install" --move "$tmp_pkg" antigravity || true
    fi
  fi
  rm -rf "$tmp_dir"
}
install_or_fetch_antigravity

# 对照 snapshot/packages/portable-apps.txt 提示其余需手动下载的绿色包
if [[ -f "$REPO/snapshot/packages/portable-apps.txt" ]]; then
  missing_portable=()
  while IFS=$'\t' read -r slug name _ver url; do
    [[ -n "$slug" && "${slug:0:1}" != "#" ]] || continue
    if [[ ! -d "$HOME/.local/opt/$slug" ]]; then
      missing_portable+=("${name:-$slug}${url:+ ($url)}")
    fi
  done < "$REPO/snapshot/packages/portable-apps.txt"
  if (( ${#missing_portable[@]} )); then
    echo "提示：以下绿色软件需手动下载安装包后运行 'portable-install <包路径>' 归位："
    printf '  - %s\n' "${missing_portable[@]}"
  fi
fi

# 7. Arch distrobox：nixpkgs 没有或太旧的软件（清单见 user-apps/arch-packages.txt）
if (( DO_UPDATE )); then
  "$HERE/distrobox-arch.sh" --update || echo "警告：Arch distrobox 安装/升级失败，稍后可重跑 ./user-apps/distrobox-arch.sh" >&2
else
  "$HERE/distrobox-arch.sh" || echo "警告：Arch distrobox 安装失败，稍后可重跑 ./user-apps/distrobox-arch.sh" >&2
fi

if (( DO_UPDATE )); then
  "$BIN/user-apps-up"
fi
