#!/usr/bin/env bash
# 在 Arch distrobox 里安装 user-apps/arch-packages.txt 列出的软件，并把菜单项/命令导出到宿主。
# 幂等：
#   - 宿主已通过原生包/本地目录提供某应用或命令时自动跳过，绝不覆盖宿主原生入口；
#   - 容器内包与导出项已齐全且未传 --update 时零联网秒过；
#   - 两个容器：普通 arch 与挂载 NVIDIA 显卡的 arch-nv（本机无 NVIDIA CDI 时 nv 包回退进 arch，nv-only 跳过）。
#
#   ./user-apps/distrobox-arch.sh            创建/补齐容器并导出
#   ./user-apps/distrobox-arch.sh --update   顺带 yay -Syu 升级容器内全部包
set -euo pipefail

if [[ -e /etc/NIXOS ]]; then
  # 系统切换后再归档旧入口，避免 ~/.local/bin 抢先命中容器命令。
  archive_export() {
    local file="$1" dest="${XDG_STATE_HOME:-$HOME/.local/state}/ohmylinux/distrobox-exports"
    mkdir -p "$dest"
    mv --backup=numbered -- "$file" "$dest/"
  }
  for cmd in flutter dart; do
    file="$HOME/.local/bin/$cmd"
    if [[ -x "/run/current-system/sw/bin/$cmd" && -f "$file" && ! -L "$file" ]] &&
       grep -Fxq '# distrobox_binary' "$file" &&
       grep -Fxq "# name: ${OHMYLINUX_ARCH_BOX:-arch}" "$file"; then
      archive_export "$file"
    fi
  done
  for app in wechat qoder io.github.Predidit.Kazumi; do
    [[ -f "/run/current-system/sw/share/applications/$app.desktop" ]] || continue
    for box in "${OHMYLINUX_ARCH_BOX:-arch}" "${OHMYLINUX_ARCH_NV_BOX:-arch-nv}"; do
      file="${XDG_DATA_HOME:-$HOME/.local/share}/applications/$box-$app.desktop"
      if [[ -f "$file" && ! -L "$file" ]] && grep -Eq '^Exec=.*distrobox-enter ' "$file"; then
        archive_export "$file"
      fi
    done
  done
  echo "NixOS 桌面应用和 Flutter 由 ohMyLinux flake 管理"
  exit 0
fi

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
LIST="$HERE/arch-packages.txt"
BOX="${OHMYLINUX_ARCH_BOX:-arch}"
NV_BOX="${OHMYLINUX_ARCH_NV_BOX:-arch-nv}"
IMAGE="quay.io/toolbx/arch-toolbox:latest"
DO_UPDATE=0
[[ "${1:-}" == "--update" ]] && DO_UPDATE=1

if ! command -v distrobox >/dev/null 2>&1 || ! command -v podman >/dev/null 2>&1; then
  echo "提示：未找到 distrobox / podman，跳过 Arch 容器（NixOS 下由 apps.nix 与 virtualisation.podman 提供）"
  exit 0
fi

# NVIDIA 显卡：宿主有 nvidia-container-toolkit 生成的 CDI 描述（NixOS 的 hardware.nvidia-container-toolkit）
# 时用 --device 把驱动库和 /dev/nvidia* 一起挂进 arch-nv。不用 distrobox 的 --nvidia：它按 FHS 路径找宿主驱动，NixOS 上找不到。
has_nv_cdi=0
for cdi in /run/cdi/nvidia-container-toolkit.json /etc/cdi/nvidia.yaml /etc/cdi/nvidia.json; do
  [[ -f "$cdi" ]] && { has_nv_cdi=1; break; }
done

host_has_native_bin() {
  local b="$1" p
  p="$(command -v "$b" 2>/dev/null || true)"
  [[ -n "$p" ]] || return 1
  head -c 4096 "$p" 2>/dev/null | grep -qa "distrobox_binary" && return 1
  return 0
}

host_has_native_app() {
  local pkg="$1" app_id="$2" deb_name="${1%-bin}"
  if [[ ! -e /etc/NIXOS ]] && command -v dpkg >/dev/null 2>&1 && dpkg -s "$deb_name" >/dev/null 2>&1; then
    return 0
  fi
  [[ -f "/usr/share/applications/${app_id}.desktop" || -f "/run/current-system/sw/share/applications/${app_id}.desktop" ]] && return 0
  command -v flatpak >/dev/null 2>&1 && flatpak info "$app_id" >/dev/null 2>&1 && return 0
  return 1
}

declare -A skipped_pkg=()
pkgs=() exports=() nv_pkgs=() nv_exports=() font_pkgs=()

while read -r pkg rest; do
  [[ -n "$pkg" && "${pkg:0:1}" != "#" ]] || continue
  read -ra tags <<< "${rest:-}"

  if [[ " ${tags[*]} " == *" fonts "* ]]; then
    font_pkgs+=("$pkg")
    continue
  fi
  if [[ " ${tags[*]} " == *" nixos-only "* && ! -e /etc/NIXOS ]]; then
    skipped_pkg[$pkg]=1
    continue
  fi
  if [[ " ${tags[*]} " == *" nv-only "* ]] && (( ! has_nv_cdi )); then
    skipped_pkg[$pkg]=1
    continue
  fi

  skip_this=0
  for tag in "${tags[@]}"; do
    case "$tag" in
      with:*)
        parent="${tag#with:}"
        [[ -n "${skipped_pkg[$parent]:-}" ]] && skip_this=1
        ;;
      app:*)
        host_has_native_app "$pkg" "${tag#app:}" && skip_this=1
        ;;
      bin:*)
        host_has_native_bin "$(basename "${tag#bin:}")" && skip_this=1
        ;;
    esac
  done
  if (( skip_this )); then
    skipped_pkg[$pkg]=1
    continue
  fi

  nv=0
  [[ " ${tags[*]} " == *" nv "* || " ${tags[*]} " == *" nv-only "* ]] && (( has_nv_cdi )) && nv=1
  if (( nv )); then nv_pkgs+=("$pkg"); else pkgs+=("$pkg"); fi
  for tag in "${tags[@]}"; do
    [[ "$tag" == app:* || "$tag" == bin:* ]] || continue
    if (( nv )); then nv_exports+=("$tag"); else exports+=("$tag"); fi
  done
done < "$LIST"

(( ${#pkgs[@]} ))    && pkgs+=("${font_pkgs[@]}")
(( ${#nv_pkgs[@]} )) && nv_pkgs+=("${font_pkgs[@]}")

exports_present() {
  local box="$1"; shift
  local item kind target app_dir="${XDG_DATA_HOME:-$HOME/.local/share}/applications"
  for item in "$@"; do
    kind="${item%%:*}" target="${item#*:}"
    case "$kind" in
      bin) [[ -x "$HOME/.local/bin/$(basename "$target")" ]] || return 1 ;;
      app) compgen -G "$app_dir/${box}-*${target}*.desktop" >/dev/null || return 1 ;;
    esac
  done
  return 0
}

# setup_box <容器名> <是否挂 N 卡> <包数> <包...> <导出项...>
setup_box() {
  local box="$1" gpu="$2" n="$3"; shift 3
  local box_pkgs=("${@:1:n}") box_exports=("${@:n+1}")
  (( ${#box_pkgs[@]} )) || return 0

  if podman container exists "$box" 2>/dev/null && (( ! DO_UPDATE )); then
    if exports_present "$box" "${box_exports[@]}" \
       && distrobox enter "$box" -- pacman -Qq "${box_pkgs[@]}" >/dev/null 2>&1; then
      echo "==> Arch distrobox ($box) 已就绪：${box_pkgs[*]}"
      return 0
    fi
  fi

  if ! podman container exists "$box" 2>/dev/null; then
    if (( gpu )); then
      echo "==> 创建 Arch distrobox: $box ($IMAGE)，挂载 NVIDIA 显卡"
      distrobox create --yes --name "$box" --image "$IMAGE" --additional-flags "--device nvidia.com/gpu=all"
    else
      echo "==> 创建 Arch distrobox: $box ($IMAGE)"
      distrobox create --yes --name "$box" --image "$IMAGE"
    fi
  fi

  echo "==> 在 $box 内同步安装：${box_pkgs[*]}"
  # shellcheck disable=SC2016
  distrobox enter "$box" -- bash -euo pipefail -c '
    sudo pacman -Syu --needed --noconfirm base-devel git
    if ! command -v yay >/dev/null 2>&1; then
      tmp="$(mktemp -d)"
      git clone --depth 1 https://aur.archlinux.org/yay-bin.git "$tmp/yay-bin"
      (cd "$tmp/yay-bin" && makepkg -si --noconfirm)
      rm -rf "$tmp"
    elif [[ "$1" == 1 ]]; then
      yay -Sua --noconfirm
    fi
    shift
    yay -S --needed --noconfirm "$@"
  ' _ "$DO_UPDATE" "${box_pkgs[@]}"

  # CDI 挂进来了 NVIDIA 驱动库（ld.so.cache 里有 soname），但没带 glvnd / Vulkan 的登记文件，
  # 容器里的程序只认 Mesa，Mesa 又驱动不了 N 卡。按 soname 登记，宿主驱动升级后也不用改
  if (( gpu )); then
    distrobox enter "$box" -- sudo sh -c '
      mkdir -p /usr/share/glvnd/egl_vendor.d /usr/share/vulkan/icd.d
      printf "%s\n" "{\"file_format_version\":\"1.0.0\",\"ICD\":{\"library_path\":\"libEGL_nvidia.so.0\"}}" \
        > /usr/share/glvnd/egl_vendor.d/10_nvidia.json
      printf "%s\n" "{\"file_format_version\":\"1.0.1\",\"ICD\":{\"library_path\":\"libGLX_nvidia.so.0\",\"api_version\":\"1.4\"}}" \
        > /usr/share/vulkan/icd.d/nvidia_icd.json
    '
    echo "==> 已在 $box 登记 NVIDIA 的 EGL / Vulkan 驱动"
  fi

  local item kind target
  for item in "${box_exports[@]}"; do
    kind="${item%%:*}" target="${item#*:}"
    case "$kind" in
      app) distrobox enter "$box" -- distrobox-export --app "$target" >/dev/null ;;
      bin) distrobox enter "$box" -- distrobox-export --bin "$target" --export-path "$HOME/.local/bin" >/dev/null ;;
      *) echo "警告：未知导出项 $item" >&2; continue ;;
    esac
    echo "==> 已从 $box 导出 $item"
  done
}

setup_box "$BOX" 0 "${#pkgs[@]}" "${pkgs[@]}" "${exports[@]}"
setup_box "$NV_BOX" 1 "${#nv_pkgs[@]}" "${nv_pkgs[@]}" "${nv_exports[@]}"
