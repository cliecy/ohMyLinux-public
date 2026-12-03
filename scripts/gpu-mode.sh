# shellcheck shell=bash
detect_gpu_mode() {
  local has_nvidia=0 has_amd=0 has_intel=0 igpu_connected=0
  local card vend conn
  for card in /sys/class/drm/card[0-9]*; do
    [[ "${card##*/}" =~ ^card[0-9]+$ && -r "$card/device/vendor" ]] || continue
    vend="$(cat "$card/device/vendor")"
    case "$vend" in
      0x10de) has_nvidia=1 ;;
      0x1002) has_amd=1 ;;
      0x8086) has_intel=1 ;;
    esac
    # 台式机 CPU 常带核显但显示器插在独显上：只有核显上真有 connected 的接口（如笔记本 eDP）才算双显卡
    if [[ "$vend" == "0x8086" || "$vend" == "0x1002" ]]; then
      for conn in "$card"-*/status; do
        [[ -r "$conn" && "$(cat "$conn")" == "connected" ]] && igpu_connected=1
      done
    fi
  done

  if (( has_nvidia && (has_amd || has_intel) )); then
    if (( igpu_connected )); then
      echo "hybrid"
    else
      echo "nvidia"
    fi
  elif (( has_nvidia )); then
    echo "nvidia"
  elif (( has_amd )); then
    echo "amd"
  elif (( has_intel )); then
    echo "intel"
  else
    echo "amd"
  fi
}
