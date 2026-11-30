#!/usr/bin/env bash
# 把当前分支打成离线压缩包放到 ./dist/，方便直接拷进装有 NixOS ISO 的 U 盘。
# 生成两份：
#   - dist/ohMyLinux-nixos-full.tar.xz：含精简 .git（当前分支）+ snapshot/ + 本地未入 Git 的个人 Rime 词频（userdb/sync）
#   - dist/ohMyLinux-nixos-slim.tar.gz：不含 .git 与 snapshot/，仅含 NixOS Flake 与全部模块配置脚本
set -euo pipefail
cd "$(dirname "$0")" || exit 1

OUT="$PWD/dist"
TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT

mkdir -p "$OUT"

echo "==> 生成完整包 dist/ohMyLinux-nixos-full.tar.xz（含精简 .git、个人 Rime 配置与本地打字词频）"
git clone --quiet --no-local --depth 1 --branch "$(git rev-parse --abbrev-ref HEAD)" "$PWD" "$TMP/ohMyLinux"
ORIGIN_URL="$(git remote get-url origin 2>/dev/null || true)"
[[ -n "$ORIGIN_URL" ]] && git -C "$TMP/ohMyLinux" remote set-url origin "$ORIGIN_URL"
git -C "$TMP/ohMyLinux" gc --prune=now --quiet

# 把本机未入 Git 的个人 Rime 词频（*.userdb / sync / user.yaml / installation.yaml）附带进离线装机包
mkdir -p "$TMP/ohMyLinux/snapshot/rime"
for p in "$PWD"/snapshot/rime/*.userdb "$PWD"/snapshot/rime/sync \
         "$PWD"/snapshot/rime/user.yaml "$PWD"/snapshot/rime/installation.yaml; do
  [[ -e "$p" ]] && cp -a "$p" "$TMP/ohMyLinux/snapshot/rime/"
done

tar -C "$TMP" -cf - ohMyLinux | xz -T0 -6 > "$OUT/ohMyLinux-nixos-full.tar.xz"

echo "==> 生成精简包 dist/ohMyLinux-nixos-slim.tar.gz（不含 .git 与 snapshot/）"
git archive --format=tar --prefix=ohMyLinux/ nixos -- ':!snapshot' \
  | gzip -9 > "$OUT/ohMyLinux-nixos-slim.tar.gz"

(cd "$OUT" && sha256sum ohMyLinux-nixos-full.tar.xz ohMyLinux-nixos-slim.tar.gz > SHA256SUMS)

echo "==> 打包完成："
ls -lh "$OUT/ohMyLinux-nixos-full.tar.xz" "$OUT/ohMyLinux-nixos-slim.tar.gz" "$OUT/SHA256SUMS"
