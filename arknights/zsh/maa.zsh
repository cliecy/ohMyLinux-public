# fish/maa.fish 的 zsh 版，由 ~/.zshrc 自动 source。规则一样：
#   maa daily / maa roguelike [局数] / maa collect …  → maa-task（任务文件在 ~/.config/maa/tasks）
#   maa log / maa status / maa stop                  → 看日志、看状态、停止后台任务
#   其他（maa update、maa list、maa run …）          → maa-cli 原样执行
maa() {
  local name="${1:-}"
  local conf="${XDG_CONFIG_HOME:-$HOME/.config}/maa"
  [[ "$name" == rougelike ]] && name=roguelike
  if [[ "$name" == (log|status|stop) ]] || [[ -n "$name" && -f "$conf/tasks/$name.toml" ]]; then
    maa-task "$name" "${@:2}"
  else
    command maa "$@"
  fi
}
