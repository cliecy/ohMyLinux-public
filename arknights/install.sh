#!/usr/bin/env bash
# 明日方舟（国服官服）+ MAA 的系统级准备：Waydroid 安卓容器、ARM 转译、adb。
#   ./install.sh    会要求 sudo 密码；可重复运行，已完成的步骤会跳过。
# 之后的用户级步骤（装游戏、设分辨率、连 MAA）见同目录 README.md。
set -euo pipefail
[[ $EUID -ne 0 ]] || { echo "请直接以普通用户运行 $0（需要提权处脚本内部会调用 sudo）" >&2; exit 1; }
cd "$(dirname "$0")"

SCRIPT_DIR="${XDG_CACHE_HOME:-$HOME/.cache}/arknights-setup/waydroid_script"
MAA_CONF="${XDG_CONFIG_HOME:-$HOME/.config}/maa"
# casualsnek/waydroid_script 会被 sudo 以 root 运行，固定在本机一直在用的这个提交上（2026-09-11），
# 不跟着上游 HEAD 走；要升级就先看一遍上游改动再改这里
WAYDROID_SCRIPT_REV=48dbfaf34a6ddbe78688c530f9ba1c26522aafb2

link_user_files() {
  echo "==> 链接 MAA 配置和命令（配置只在仓库里改一处）"
  if [[ -L "$MAA_CONF" ]]; then :
  elif [[ -e "$MAA_CONF" ]]; then
    mv "$MAA_CONF" "$MAA_CONF.bak.$(date +%s)"; echo "原配置已备份为 $MAA_CONF.bak.*"
  fi
  ln -sfn "$PWD/maa" "$MAA_CONF"
  mkdir -p ~/.local/bin "${XDG_CONFIG_HOME:-$HOME/.config}/fish/functions"
  ln -sf "$PWD/maa-gpu" "$PWD/maa-task" ~/.local/bin/
  ln -sf "$PWD/fish/maa.fish" "${XDG_CONFIG_HOME:-$HOME/.config}/fish/functions/maa.fish"
  echo "显卡版 MaaCore 需另跑 ./build-maacore-gpu.sh"
}

if [[ "${1:-}" == "--user-only" ]]; then
  link_user_files
  exit 0
fi

if [[ -e /etc/NIXOS ]]; then
  for cmd in waydroid adb lzip python3 git bc notify-send; do
    command -v "$cmd" >/dev/null || { echo "缺少 $cmd，请检查 nixos/configuration.nix 与 nixos/modules/apps.nix" >&2; exit 1; }
  done
else
  command -v waydroid >/dev/null || { echo "缺少 waydroid，先运行：sudo apt install waydroid" >&2; exit 1; }
  echo "==> 安装 adb、lzip、bc 和通知工具"
  sudo apt-get install -y adb lzip python3-venv git bc libnotify-bin
fi

if [[ -e /var/lib/waydroid/waydroid.cfg ]]; then
  echo "==> Waydroid 已初始化，跳过"
else
  echo "==> 初始化 Waydroid（纯净版镜像，约 1GB，从 SourceForge 下载）"
  sudo waydroid init -s VANILLA
fi

# 明日方舟只有 ARM 版，x86 机器必须装转译层：Intel CPU 用 libhoudini，AMD CPU 用 libndk。
ARM_BRIDGE="libhoudini"
grep -qi 'AuthenticAMD' /proc/cpuinfo 2>/dev/null && ARM_BRIDGE="libndk"
if sudo grep -qsE 'ro\.dalvik\.vm\.native\.bridge=lib(houdini|ndk_translation)\.so' /var/lib/waydroid/waydroid.cfg \
     /var/lib/waydroid/waydroid_base.prop; then
  echo "==> ARM 转译层已安装，跳过"
else
  echo "==> 安装 ARM 转译层 $ARM_BRIDGE（通过 casualsnek/waydroid_script）"
  waydroid session stop 2>/dev/null || true
  if [[ ! -d "$SCRIPT_DIR/.git" ]]; then
    git init -q "$SCRIPT_DIR"
    git -C "$SCRIPT_DIR" remote add origin https://github.com/casualsnek/waydroid_script
  fi
  git -C "$SCRIPT_DIR" cat-file -e "$WAYDROID_SCRIPT_REV^{commit}" 2>/dev/null \
    || git -C "$SCRIPT_DIR" fetch -q --depth 1 origin "$WAYDROID_SCRIPT_REV"
  git -C "$SCRIPT_DIR" checkout -q --detach "$WAYDROID_SCRIPT_REV"
  python3 -m venv "$SCRIPT_DIR/venv"
  "$SCRIPT_DIR/venv/bin/pip" install -q -r "$SCRIPT_DIR/requirements.txt"
  (cd "$SCRIPT_DIR" && sudo env "NIX_LD=${NIX_LD:-}" "NIX_LD_LIBRARY_PATH=${NIX_LD_LIBRARY_PATH:-}" venv/bin/python3 main.py install "$ARM_BRIDGE")
fi

sudo systemctl restart waydroid-container

# NVIDIA 专有/open 驱动不支持 Waydroid 原生 GBM 硬件加速，需自动切为 swiftshader 软渲染防黑屏；
# AMD 显卡则确保去掉软渲染覆盖，直接走原生 RADV 硬件加速。
GPU_VENDOR="$(cat /etc/ohmylinux/gpu-vendor 2>/dev/null || ([[ -e /dev/nvidia0 ]] && echo nvidia || echo amd))"
if [[ "$GPU_VENDOR" == "nvidia" ]]; then
  if ! sudo grep -qs '^ro.hardware.egl=swiftshader' /var/lib/waydroid/waydroid.cfg; then
    echo "==> 检测到 NVIDIA 显卡：配置 Waydroid 使用 swiftshader 渲染"
    sudo python3 - <<'PY'
import configparser, pathlib
p = pathlib.Path("/var/lib/waydroid/waydroid.cfg")
cfg = configparser.ConfigParser()
cfg.optionxform = str
cfg.read(p)
cfg.setdefault("properties", {})["ro.hardware.gralloc"] = "default"
cfg["properties"]["ro.hardware.egl"] = "swiftshader"
with p.open("w") as f:
    cfg.write(f)
PY
    sudo waydroid upgrade -o >/dev/null
    sudo systemctl restart waydroid-container
  fi
elif sudo grep -qs '^ro.hardware.egl=swiftshader' /var/lib/waydroid/waydroid.cfg; then
  echo "==> 检测到 AMD 显卡：恢复 Waydroid 原生硬件加速"
  sudo sed -i '/^ro\.hardware\.\(gralloc=default\|egl=swiftshader\)$/d' /var/lib/waydroid/waydroid.cfg
  sudo waydroid upgrade -o >/dev/null
  sudo systemctl restart waydroid-container
fi

link_user_files

echo
echo "系统部分完成。接下来按 README.md 的「用户级步骤」继续。"
