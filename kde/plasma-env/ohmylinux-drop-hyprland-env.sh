# shellcheck shell=sh
# 由 kde/install.sh 链接到 ~/.config/plasma-workspace/env/，Plasma 启动时 source（sh，不是 bash）。
#
# Hyprland 启动时把 HYPRLAND_INSTANCE_SIGNATURE、DCONF_PROFILE、QT_IM_MODULE 推进了 systemd 用户环境
# （hyprland/config/hypr/conf/autostart.lua 里的 dbus-update-activation-environment）。
# 开了 linger，或者还有别的会话（SSH）时，Hyprland 退出后 user@ 不结束，这些变量会留下来；
# 而 startplasma 会把 systemd 用户环境里除 XDG_*、DISPLAY、WAYLAND_* 以外的变量全部导入 KDE 会话
# （plasma-workspace 的 importSystemdEnvrionment）。结果是：KDE 里的 GTK 程序读写 Hyprland 专用的
# dconf 层，Qt 程序绕开 Wayland 输入法协议，脚本以为自己在 Hyprland 里。
# 本文件在那次导入之前执行，先把它们从 systemd 用户环境里删掉；GTK_IM_MODULE 也一并删：
# KDE Wayland 下它应该留空，让程序走 Wayland 输入法协议（见 kde/README.md）。
# 注意不能往 stdout 输出：Plasma 是从这个 sh 进程的 stdout 读回环境变量的。
# （用 hypr-session-switch 切过来的不受影响：它会把 user@ 一起停掉。）
#
# 门户服务同理：Hyprland 退出后它们还带着 XDG_CURRENT_DESKTOP=Hyprland:KDE 在跑，进 KDE 后会读
# hyprland-portals.conf，把屏幕共享交给已经没有 Hyprland 可连的 xdg-desktop-portal-hyprland。
# 这时新会话还没用过门户，统统停掉，之后由 D-Bus 按 KDE 的环境重新拉起。
if [ -z "${HYPRLAND_INSTANCE_SIGNATURE:-}" ]; then
  systemctl --user unset-environment HYPRLAND_INSTANCE_SIGNATURE DCONF_PROFILE QT_IM_MODULE GTK_IM_MODULE >/dev/null 2>&1 || true
  timeout 10 systemctl --user stop xdg-desktop-portal.service xdg-desktop-portal-hyprland.service \
    xdg-desktop-portal-gtk.service plasma-xdg-desktop-portal-kde.service >/dev/null 2>&1 || true
fi
