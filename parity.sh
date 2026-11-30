#!/usr/bin/env bash
# 软件对齐检查：以 Ubuntu 工作站为准，列出「那边有、本机没有」的桌面应用、用户命令、绿色软件和自建用户服务。
# 只读，不改任何文件。本机多出来的东西默认不报（Ubuntu 是第一公民，反过来无所谓）。
#   ./parity.sh <ssh 主机>    对比指定主机（也可用 OHMYLINUX_REF_HOST 环境变量指定，例如写在 ~/.ssh/config 的别名）
#   ./parity.sh --both        同时列出本机独有项（仅供参考）
# 已知不需要对齐的项写在 parity-ignore.txt（每行一个正则，匹配名字即忽略）。
set -euo pipefail
cd "$(dirname "$0")"

REF_HOST="${OHMYLINUX_REF_HOST:-}"
BOTH=0
for arg in "$@"; do
  case "$arg" in
    --both)    BOTH=1 ;;
    -h|--help) sed -n '2,7p' "$0" | sed 's/^# \{0,1\}//'; exit 0 ;;
    -*)        echo "未知选项: $arg（见 --help）" >&2; exit 2 ;;
    *)         REF_HOST="$arg" ;;
  esac
done
[[ -n "$REF_HOST" ]] || { echo "用法：./parity.sh <参考机的 ssh 主机名>（或设 OHMYLINUX_REF_HOST）" >&2; exit 2; }

# 两台机器上跑同一段采集脚本，输出 JSON：桌面应用、~/.local/bin、~/.local/opt、自建用户服务、可执行命令表
read -r -d '' COLLECT <<'PY' || true
import glob, json, os
home = os.path.expanduser("~")
user = os.environ.get("USER", "")
dirs = os.environ.get("XDG_DATA_DIRS", "").split(":") + [
    "/usr/share", "/usr/local/share", "/run/current-system/sw/share",
    f"/etc/profiles/per-user/{user}/share", f"{home}/.nix-profile/share",
    f"{home}/.local/share", "/var/lib/flatpak/exports/share",
    f"{home}/.local/share/flatpak/exports/share", "/var/lib/snapd/desktop",
]
apps, seen = {}, set()
for d in dirs:
    for f in sorted(glob.glob(os.path.join(d, "applications", "*.desktop"))):
        b = os.path.basename(f)
        if b in seen:
            continue
        seen.add(b)
        # Chrome 网页应用随 Chrome 账号同步，不算本机软件
        if b.startswith("chrome-") or b.startswith("msedge-"):
            continue
        try:
            text = open(f, errors="replace").read()
        except OSError:
            continue
        # 只看 [Desktop Entry] 段（文件开头可能有许可证注释，后面还有 [Desktop Action ...] 段）
        main = text.split("[Desktop Entry]", 1)[-1].split("\n[", 1)[0]
        lines = main.splitlines()
        if "NoDisplay=true" in lines or "Hidden=true" in lines:
            continue
        name = next((l[5:] for l in lines if l.startswith("Name=")), b[:-8])
        apps[b[:-8]] = name

def ls(p):
    try:
        return sorted(os.listdir(p))
    except OSError:
        return []

units = [u for u in ls(f"{home}/.config/systemd/user") if u.endswith((".service", ".timer", ".socket"))]
path_dirs = [p for p in os.environ.get("PATH", "").split(":") if p] + [
    f"{home}/.local/bin", "/run/current-system/sw/bin", f"/etc/profiles/per-user/{user}/bin",
    "/usr/bin", "/usr/local/bin", "/snap/bin", "/var/lib/flatpak/exports/bin",
]
cmds = sorted({c for p in path_dirs for c in ls(p)})
print(json.dumps({
    "apps": apps,
    "localbin": ls(f"{home}/.local/bin"),
    "localopt": [x for x in ls(f"{home}/.local/opt") if x != "manifest.tsv"],
    "units": units,
    "cmds": cmds,
}))
PY

echo "==> 采集本机清单 ..."
local_json="$(python3 -I -c "$COLLECT")"
echo "==> 采集 $REF_HOST 清单 ..."
ref_json="$(ssh -o BatchMode=yes -o ConnectTimeout=10 "$REF_HOST" python3 - <<<"$COLLECT")" || {
  echo "连不上 $REF_HOST（需要免密 ssh）" >&2
  exit 1
}

LOCAL_JSON="$local_json" REF_JSON="$ref_json" REF_HOST="$REF_HOST" BOTH="$BOTH" \
IGNORE_FILE="$PWD/parity-ignore.txt" python3 -I - <<'PY'
import json, os, re

loc = json.loads(os.environ["LOCAL_JSON"])
ref = json.loads(os.environ["REF_JSON"])
both = os.environ["BOTH"] == "1"
pats = []
try:
    for line in open(os.environ["IGNORE_FILE"], encoding="utf-8"):
        line = line.split(" #", 1)[0].strip()
        if line and not line.startswith("#"):
            pats.append(re.compile(line, re.I))
except FileNotFoundError:
    pass
ignored = lambda *names: any(p.search(n) for p in pats for n in names if n)

def norm(s):
    # 桌面文件 ID / 名字归一：去掉反向域名前缀、distrobox 前缀与「(on arch)」后缀，只留字母数字
    s = s.lower()
    s = re.sub(r"\s*\(on [^)]*\)$", "", s)
    s = re.sub(r"^arch(-nv)?-", "", s)
    s = re.sub(r"^[a-z0-9-]+_", "", s)  # snap 的 <snap名>_<应用名>
    s = re.sub(r"^libreoffice-", "", s)  # Ubuntu libreoffice-calc ↔ nixpkgs calc
    s = re.sub(r"^(org|com|io|net|dev|app|it)\.[^.]+\.", "", s)
    return re.sub(r"[^0-9a-z぀-鿿]", "", s)

def app_keys(apps):
    keys = set()
    for i, n in apps.items():
        keys |= {norm(i), norm(n)}
    return keys

def missing_apps(src, dst):
    keys, out = app_keys(dst), []
    for i, n in sorted(src.items(), key=lambda kv: kv[1].lower()):
        if norm(i) in keys or norm(n) in keys or ignored(n, i):
            continue
        out.append(n if n == i else f"{n}  [{i}]")
    return sorted(set(out), key=str.lower)

def missing(src, dst_set, extra=()):
    return [x for x in src if x not in dst_set and x not in extra and not ignored(x)]

host = os.environ["REF_HOST"]
loc_cmds = set(loc["cmds"])
sections = [
    ("桌面应用", missing_apps(ref["apps"], loc["apps"])),
    ("~/.local/bin 命令（本机任何 PATH 里都没有）", missing(ref["localbin"], loc_cmds)),
    ("~/.local/opt 绿色软件", missing(ref["localopt"], set(loc["localopt"]))),
    ("~/.config/systemd/user 自建服务", missing(ref["units"], set(loc["units"]))),
]
total = 0
print(f"\n以 {host} 为准，本机缺少：")
for title, items in sections:
    total += len(items)
    print(f"\n[{title}] {len(items)} 项")
    for x in items:
        print(f"  - {x}")
if both:
    ref_cmds = set(ref["cmds"])
    print("\n（参考）本机独有：")
    for title, items in [
        ("桌面应用", missing_apps(loc["apps"], ref["apps"])),
        ("~/.local/bin 命令", missing(loc["localbin"], ref_cmds)),
    ]:
        print(f"\n[{title}] {len(items)} 项")
        for x in items:
            print(f"  - {x}")
print(f"\n共 {total} 项待对齐（已按 parity-ignore.txt 忽略 {len(pats)} 条规则）")
PY
