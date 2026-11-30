# 让 maa 用起来顺手：自己写的任务都在后台无人值守、用显卡跑，其余照常交给 maa-cli。
#   maa daily / maa roguelike [局数] / maa collect …  → maa-task（任务文件在 ~/.config/maa/tasks）
#   maa log / maa status / maa stop                  → 看日志、看状态、停止后台任务
#   其他（maa update、maa list、maa run …）          → maa-cli 原样执行
function maa --wraps maa --description 'maa-cli；自定义任务改走后台的 maa-task'
    set -l name "$argv[1]"
    set -l conf (set -q XDG_CONFIG_HOME; and echo $XDG_CONFIG_HOME; or echo ~/.config)/maa
    test "$name" = rougelike; and set name roguelike
    if contains -- "$name" log status stop; or begin; test -n "$name"; and test -f "$conf/tasks/$name.toml"; end
        maa-task "$name" $argv[2..]
    else
        command maa $argv
    end
end
