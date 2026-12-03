#!/usr/bin/env bash
# 可选：把仓库打成离线压缩包，方便拷进 U 盘带到新电脑（比如在 NixOS Live ISO 里直接解压安装）。
#   ./extras/pack-usb.sh [输出目录]        默认输出到仓库下的 dist/（已被 .gitignore 排除）
# 包里是当前提交的仓库（含精简 .git），再加上你本地的 ohmylinux.toml 和 ohmylinux.notes.md（如果有）。
set -euo pipefail
[[ $# -le 1 ]] || exit 2
case "${1:-}" in -h|--help) echo "用法: $0 [输出目录]"; exit 0 ;; -*) exit 2 ;; esac
umask 077
REPO="$(cd "$(dirname "$0")/.." && pwd)"
OUT="${1:-$REPO/dist}"
TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT
command -v xz >/dev/null 2>&1 || { echo "缺少 xz 命令，请先安装 xz-utils / xz" >&2; exit 1; }
mkdir -p "$OUT"
exec 9<"$OUT"
flock -n 9 || { echo "打包正在进行" >&2; exit 1; }
stage="$(mktemp -d "$OUT/.ohmylinux-pack.XXXXXX")"
trap 'rm -rf -- "$TMP" "$stage"' EXIT

git clone --quiet --no-local --depth 1 "$REPO" "$TMP/ohMyLinux"
ORIGIN_URL="$(git -C "$REPO" remote get-url origin 2>/dev/null || true)"
# 剥离可能内嵌在 HTTPS URL 中的用户名或 Token（https://user:token@host/... -> https://host/...）
if [[ "$ORIGIN_URL" =~ ^(https?://)[^/@]+@(.+)$ ]]; then
  ORIGIN_URL="${BASH_REMATCH[1]}${BASH_REMATCH[2]}"
fi
[[ -n "$ORIGIN_URL" ]] && git -C "$TMP/ohMyLinux" remote set-url origin "$ORIGIN_URL"
git -C "$TMP/ohMyLinux" gc --prune=now --quiet
for f in ohmylinux.toml ohmylinux.notes.md; do
  [[ -f "$REPO/$f" ]] && cp -L "$REPO/$f" "$TMP/ohMyLinux/"
done

tar -C "$TMP" -cf - ohMyLinux | xz -T0 -6 > "$stage/ohMyLinux.tar.xz"
(cd "$stage" && sha256sum ohMyLinux.tar.xz > ohMyLinux.tar.xz.sha256 && sha256sum -c ohMyLinux.tar.xz.sha256)
# Publish regular files so FAT-formatted USB drives also work. The existing archive
# remains readable until the replacement is complete. Restore the checksum on error.
python3 - "$stage" "$OUT" <<'PYTHON'
from pathlib import Path
import os
import shutil
import sys
stage, out = map(Path, sys.argv[1:])
archive = "ohMyLinux.tar.xz"
checksum = archive + ".sha256"
old = stage / "old.sha256"
if (out / checksum).is_file():
    shutil.copyfile(out / checksum, old)
os.replace(stage / checksum, out / checksum)
try:
    os.replace(stage / archive, out / archive)
except BaseException:
    if old.exists():
        os.replace(old, out / checksum)
    else:
        (out / checksum).unlink()
    raise
PYTHON
echo "已生成 $OUT/ohMyLinux.tar.xz（解压后进入 ohMyLinux/ 运行 ./bootstrap.sh）"
if ! git -C "$REPO" diff --quiet HEAD 2>/dev/null; then
  echo "提示：工作区有未提交的改动，它们不在包里（包里是最近一次提交）。" >&2
fi
