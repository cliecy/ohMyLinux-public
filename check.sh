#!/usr/bin/env bash
# 提交前自检：shell 静态检查、Python 语法、Nix 语法、断链与大文件、隐私/密钥扫描。
# 不改动任何文件；Kubuntu (main) 与 NixOS (nixos) 通用。
#   ./check.sh                 检查全部已跟踪文件
#   ./check.sh --staged        只检查暂存区（pre-commit 钩子用）
#   ./check.sh --install-hook  安装 .git/hooks/pre-commit（幂等）
# 临时跳过钩子：git commit --no-verify
set -euo pipefail
cd "$(dirname "$0")"
REPO="$PWD"

MODE=all
case "${1:-}" in
  "")             ;;
  --staged)       MODE=staged ;;
  --install-hook) MODE=hook ;;
  -h|--help)      sed -n '2,7p' "$0" | sed 's/^# \{0,1\}//'; exit 0 ;;
  *)              echo "未知选项: $1（见 --help）" >&2; exit 2 ;;
esac

# 单个已跟踪文件的体积上限（字节）
MAX_BYTES=$((5 * 1024 * 1024))
# 直接搬来的 ChimeraOS 上游脚本：保持与上游可 diff，不做 shellcheck
SHELLCHECK_SKIP_RE='^gaming-mode/system/usr/'
# 隐私/密钥特征（ERE）
SECRET_RES=(
  '-----BEGIN [A-Z ]*PRIVATE KEY-----'
  '(^|:)\[Recent (Files|Dirs|URLs)\]'   # KDE rc 里的最近文件段（只认行首，注释里提到不算）
  'gh[pousr]_[A-Za-z0-9]{36}'
  'github_pat_[A-Za-z0-9_]{20,}'
  'sk-ant-[A-Za-z0-9_-]{20,}'
  'sk-[A-Za-z0-9]{32,}'
  'AKIA[0-9A-Z]{16}'
  'xox[abpr]-[A-Za-z0-9-]{10,}'
  'AIza[0-9A-Za-z_-]{35}'
)

if [[ "$MODE" == hook ]]; then
  hook="$(git rev-parse --git-path hooks/pre-commit)"
  marker='# ohmylinux-check-hook'
  if [[ -e "$hook" ]] && ! grep -qF "$marker" "$hook"; then
    echo "已存在非本仓库的 $hook，未覆盖；请手动合并" >&2
    exit 1
  fi
  mkdir -p "$(dirname "$hook")"
  cat >"$hook" <<EOF
#!/usr/bin/env bash
$marker
# 切到还没有 check.sh 的分支时直接放行
top="\$(git rev-parse --show-toplevel)"
[[ -x "\$top/check.sh" ]] || exit 0
exec "\$top/check.sh" --staged
EOF
  chmod +x "$hook"
  echo "已安装 pre-commit 钩子：$hook"
  exit 0
fi

FAIL=0
fail() { printf '  \e[31m✗\e[0m %s\n' "$*"; FAIL=1; }
skip() { printf '  \e[33m-\e[0m %s\n' "$*"; }
ok()   { printf '  \e[32m✓\e[0m %s\n' "$*"; }

# 待检查文件列表（暂存模式只取新增/修改的文件）
if [[ "$MODE" == staged ]]; then
  mapfile -d '' -t FILES < <(git diff --cached --name-only --diff-filter=ACMR -z)
else
  mapfile -d '' -t FILES < <(git ls-files -z)
fi
if ((${#FILES[@]} == 0)); then
  echo "没有需要检查的文件"
  exit 0
fi

# 暂存模式下检查的是暂存区里的内容，而不是工作区（两者可能不同）
SRC="$REPO"
if [[ "$MODE" == staged ]]; then
  SRC="$(mktemp -d)"
  trap 'rm -rf "$SRC"' EXIT
  printf '%s\0' "${FILES[@]}" | git checkout-index -z --stdin --prefix="$SRC/"
fi

# 一次性取出暂存区里的软链接与文件大小，避免逐个文件调用 git
declare -A IS_LINK=() SIZE=()
while IFS=$'\t' read -r meta path; do
  [[ "${meta%% *}" == 120000 ]] && IS_LINK["$path"]=1
done < <(git ls-files -s)
mapfile -t sizes < <(printf ':%s\n' "${FILES[@]}" | git cat-file --batch-check='%(objectsize)')
for i in "${!FILES[@]}"; do
  SIZE["${FILES[$i]}"]="${sizes[$i]%% *}"
done

SH=() PY=() NIX=() LINKS=()
for f in "${FILES[@]}"; do
  if [[ -n "${IS_LINK[$f]:-}" ]]; then
    LINKS+=("$f"); continue
  fi
  [[ -f "$SRC/$f" ]] || continue
  [[ "$f" == snapshot/* ]] && continue
  case "$f" in
    *.nix) NIX+=("$f"); continue ;;
    *.py)  PY+=("$f");  continue ;;
  esac
  first="$(head -n1 "$SRC/$f" 2>/dev/null | tr -d '\0' || true)"
  if [[ "$first" =~ ^#!.*python ]]; then
    PY+=("$f")
  elif [[ "$first" =~ ^#!.*(/|[[:space:]])(ba|da)?sh([[:space:]]|$) ]]; then
    [[ "$f" =~ $SHELLCHECK_SKIP_RE ]] || SH+=("$f")
  fi
done

echo "[1/5] shellcheck（${#SH[@]} 个脚本）"
if ((${#SH[@]} == 0)); then
  skip "无 shell 脚本"
elif ! command -v shellcheck >/dev/null; then
  skip "未安装 shellcheck，跳过"
elif out="$(cd "$SRC" && shellcheck -S warning -x -f gcc "${SH[@]}" 2>&1)"; then
  ok "通过"
else
  printf '%s\n' "$out" | sed 's/^/    /'
  fail "shellcheck 有告警"
fi

echo "[2/5] Python 语法（${#PY[@]} 个文件）"
if ((${#PY[@]} == 0)); then
  skip "无 Python 文件"
elif out="$(cd "$SRC" && python3 - "${PY[@]}" <<'PYEOF' 2>&1
import ast, sys
bad = 0
for path in sys.argv[1:]:
    try:
        with open(path, "rb") as fh:
            ast.parse(fh.read(), path)
    except SyntaxError as e:
        print(f"{path}:{e.lineno}: {e.msg}")
        bad = 1
sys.exit(bad)
PYEOF
)"; then
  ok "通过"
else
  printf '%s\n' "$out" | sed 's/^/    /'
  fail "Python 语法错误"
fi

echo "[3/5] Nix 语法（${#NIX[@]} 个文件）"
if ((${#NIX[@]} == 0)); then
  skip "无 Nix 文件"
elif ! command -v nix-instantiate >/dev/null; then
  skip "未安装 nix，跳过"
else
  nix_bad=0
  for f in "${NIX[@]}"; do
    if ! out="$(nix-instantiate --parse "$SRC/$f" 2>&1 >/dev/null)"; then
      printf '%s\n' "$out" | sed 's/^/    /'
      nix_bad=1
    fi
  done
  if command -v statix >/dev/null && [[ "$MODE" == all ]]; then
    statix check "$REPO" || nix_bad=1
  fi
  if ((nix_bad)); then fail "Nix 检查未通过"; else ok "通过"; fi
fi

echo "[4/5] 断链与大文件"
fs_bad=0
for l in "${LINKS[@]}"; do
  # snapshot/ 原样记录了原工作站的系统软链接（指向 /etc 等绝对路径），换台机器必然解析不到，不算断链
  [[ "$l" == snapshot/* && "$(readlink "$REPO/$l" 2>/dev/null)" == /* ]] && continue
  if [[ ! -e "$REPO/$l" ]]; then
    echo "    断链：$l -> $(readlink "$REPO/$l" 2>/dev/null || echo '?')"
    fs_bad=1
  fi
done
for f in "${FILES[@]}"; do
  size="${SIZE[$f]:-0}"
  [[ "$size" =~ ^[0-9]+$ ]] || size=0
  if ((size > MAX_BYTES)); then
    echo "    过大：$f（$(awk -v b="$size" 'BEGIN{printf "%.1f", b/1048576}') MB）"
    fs_bad=1
  fi
done
if ((fs_bad)); then fail "存在断链或超过 $((MAX_BYTES / 1024 / 1024)) MB 的文件"; else ok "通过"; fi

echo "[5/5] 隐私/密钥扫描"
pat_args=()
for re in "${SECRET_RES[@]}"; do pat_args+=(-e "$re"); done
if [[ "$MODE" == staged ]]; then
  # 只看本次新增的行
  hits="$(git diff --cached -U0 --no-color --diff-filter=ACMR \
    | awk '/^\+\+\+ /{file=substr($0,7); next} /^@@/{split($3,a,/[+,]/); line=a[2]; next}
           /^\+/{print file ":" line ":" substr($0,2); line++}' \
    | grep -E "${pat_args[@]}" | grep -v '^check\.sh:' || true)"
else
  hits="$(git grep -nIE "${pat_args[@]}" -- . ':!check.sh' || true)"
fi
if [[ -n "$hits" ]]; then
  printf '%s\n' "$hits" | cut -c1-200 | sed 's/^/    /'
  fail "疑似泄漏隐私或密钥，确认后再提交"
else
  ok "通过"
fi

echo
if ((FAIL)); then
  echo "自检未通过。确认无误时可用 git commit --no-verify 跳过。" >&2
  exit 1
fi
echo "自检通过。"
