#!/usr/bin/env bash
# Called by bootstrap on the mounted target, after resolving and validating its path.
set -euo pipefail
src="$(realpath -e -- "$1")"
dest="$2"
canonical="$(realpath -m -- "$dest")"
[[ "$src" != "$canonical" ]] || exit 0
if [[ "$canonical/" == "$src/"* || "$src/" == "$canonical/"* || -L "$dest" ]]; then
  echo "源仓库和目标目录重叠或目标为软链接" >&2
  exit 1
fi
stage="$(mktemp -d "${dest}.previous.XXXXXX")"
trap 'if [[ -n "$stage" ]]; then rm -rf -- "$stage"; fi' EXIT
cp -a -- "$src" "$stage/ohMyLinux"
python3 "$(dirname "$0")/publish-directory.py" "$stage/ohMyLinux" "$dest"
if [[ -d "$stage/ohMyLinux" ]]; then
  echo "已保留原仓库：$stage/ohMyLinux"
  stage=""
fi
