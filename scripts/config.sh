# shellcheck shell=bash
# 读取本机配置 ohmylinux.toml（缺省键取 ohmylinux.example.toml 的默认值）。
# 由 bootstrap.sh / install-user.sh source；调用前需设置 REPO。
#   cfg_get features.gaming     → true / false / 字符串；列表每项一行；不存在则输出空
#   cfg_true features.gaming    → 布尔判断
# 配置文件位置：$OHMYLINUX_CONFIG，否则 $REPO/ohmylinux.toml。
# 优先用 python3 的 tomllib；没有时（如刚装好的 NixOS）退回 nix eval 的 builtins.fromTOML。

OHMYLINUX_EXAMPLE="$REPO/ohmylinux.example.toml"
OHMYLINUX_CONFIG="${OHMYLINUX_CONFIG:-$REPO/ohmylinux.toml}"
if command -v realpath >/dev/null 2>&1; then
  OHMYLINUX_CONFIG="$(realpath -m "$OHMYLINUX_CONFIG")"
fi

cfg_has_user_file() { [[ -f "$OHMYLINUX_CONFIG" ]]; }

cfg_get() {
  local key="$1" user="$OHMYLINUX_CONFIG"
  [[ -f "$user" ]] || user=""
  if command -v python3 >/dev/null 2>&1 && python3 -c 'import tomllib' 2>/dev/null; then
    python3 -I - "$OHMYLINUX_EXAMPLE" "$user" "$key" <<'PY'
import sys, tomllib
def load(p):
    if not p:
        return {}
    with open(p, "rb") as f:
        return tomllib.load(f)
def merge(a, b):
    out = dict(a)
    for k, v in b.items():
        out[k] = merge(out[k], v) if isinstance(v, dict) and isinstance(out.get(k), dict) else v
    return out
try:
    cfg = merge(load(sys.argv[1]), load(sys.argv[2]))
except tomllib.TOMLDecodeError as e:
    sys.exit(f"配置文件语法错误：{e}")
v = cfg
for part in sys.argv[3].split("."):
    v = v.get(part) if isinstance(v, dict) else None
if isinstance(v, bool):
    print("true" if v else "false")
elif isinstance(v, list):
    print("\n".join(str(x) for x in v))
elif v is not None:
    print(v)
PY
  elif command -v nix >/dev/null 2>&1; then
    OHMYLINUX_EX="$OHMYLINUX_EXAMPLE" OHMYLINUX_USR="$user" OHMYLINUX_KEY="$key" \
      nix --extra-experimental-features nix-command eval --impure --raw --expr '
        let
          ex = builtins.getEnv "OHMYLINUX_EX";
          usr = builtins.getEnv "OHMYLINUX_USR";
          key = builtins.getEnv "OHMYLINUX_KEY";
          load = p: if p == "" then { } else builtins.fromTOML (builtins.readFile (/. + p));
          merge = a: b: a // builtins.mapAttrs (k: v:
            if builtins.isAttrs v && builtins.isAttrs (a.${k} or null) then merge a.${k} v else v) b;
          cfg = merge (load ex) (load usr);
          parts = builtins.filter builtins.isString (builtins.split "\\." key);
          v = builtins.foldl'\'' (acc: k: if builtins.isAttrs acc && acc ? ${k} then acc.${k} else null) cfg parts;
        in
          if v == null then ""
          else if builtins.isBool v then (if v then "true" else "false")
          else if builtins.isList v then builtins.concatStringsSep "\n" (map toString v)
          else toString v
      '
    echo
  else
    echo "无法读取 $OHMYLINUX_CONFIG：需要 python3（≥3.11）或 nix" >&2
    return 1
  fi
}

cfg_true() {
  local v
  v="$(cfg_get "$1")" || return $?
  [[ "$v" == "true" ]]
}

# 加载时立即校验配置语法，避免后续 cfg_true / 进程替换静默吞掉 TOML 解析错误
cfg_get features.gaming >/dev/null || exit 1
