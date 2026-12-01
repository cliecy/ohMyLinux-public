-- 每条都带说明（description），Super+K 的快捷键速查（hypr-menu-keybinds）只列有说明的。
local apps = require("conf.apps")

local mod = "SUPER"
local dsp = hl.dsp
local exec = dsp.exec_cmd
local bin = "~/.local/bin/"

local function bind(keys, desc, action, opts)
  opts = opts or {}
  opts.description = desc
  hl.bind(keys, action, opts)
end

local function M(keys)
  return mod .. " + " .. keys
end

-- 原来的 bindeld / bindld / bindmd
local REPEAT_LOCKED = { repeating = true, locked = true }
local LOCKED = { locked = true }
local MOUSE = { mouse = true }
local function opt(t)
  local c = {}
  for k, v in pairs(t) do
    c[k] = v
  end
  return c
end

-- ---- Apps (Omarchy layout) ----
bind(M("Return"), "Terminal", exec(apps.terminal))
bind(M("SHIFT + F"), "File manager", exec(apps.fileManager))
bind(M("SHIFT + B"), "Browser", exec(apps.browser))
bind(M("SHIFT + ALT + B"), "Browser (private)", exec(apps.browserPrivate))
bind(M("SHIFT + N"), "Editor", exec(apps.editor))
bind(M("SHIFT + T"), "Activity (btop)", exec(apps.terminal .. " -e btop"))
bind(M("SHIFT + G"), "Lazygit", exec(apps.terminal .. " -e lazygit"))
bind(M("SHIFT + W"), "KWallet manager",
  exec("sh -c 'command -v kwalletmanager >/dev/null && exec kwalletmanager || exec kwalletmanager5'"))

-- ---- Menus / utilities ----
bind(M("Space"), "Launch apps", exec(bin .. "hypr-launcher"))
bind(M("Escape"), "Power panel", exec(bin .. "hypr-power-panel"))
bind(M("A"), "Control center (sound / network / bluetooth / toggles)", exec(bin .. "hypr-quick-panel"))
-- 直接切到别的会话：结束当前用户的全部会话后自动登录过去（见 session-switch/）。故意用四个修饰键，防误触
bind(M("CTRL + ALT + SHIFT + K"), "Switch to KDE session", exec(bin .. "hypr-session-switch kde"))
bind(M("CTRL + ALT + SHIFT + G"), "Switch to Steam Gaming Mode", exec(bin .. "hypr-session-switch gaming"))
-- 保存日志后干净地重启 Hyprland（结束整个会话再自动登录回来），Hyprland 不对劲时用
bind(M("CTRL + ALT + SHIFT + H"), "Restart Hyprland cleanly", exec(bin .. "hypr-watchdog restart"))
bind(M("CTRL + A"), "Autostart programs", exec(bin .. "hypr-autostart"))
bind(M("K"), "Show key bindings", exec(bin .. "hypr-menu-keybinds"))
bind(M("SHIFT + Space"), "Toggle top bar", exec("sh -c 'pkill -u \"$(id -u)\" -SIGUSR1 waybar'"))
bind(M("CTRL + V"), "Clipboard history",
  exec([[sh -c 's=$(cliphist list | fuzzel --dmenu -p "clip ") && [ -n "$s" ] && printf "%s" "$s" | cliphist decode | wl-copy']]))
bind(M("CTRL + L"), "Lock screen", exec("loginctl lock-session"))
bind(M("CTRL + I"), "Toggle idle lock", exec(bin .. "hypr-toggle-idle"))
bind(M("CTRL + N"), "Toggle night light", exec(bin .. "hypr-toggle-nightlight"))

-- ---- Notifications ----
bind(M("N"), "Notification center", exec("swaync-client -t -sw"))
bind(M("comma"), "Dismiss notification", exec("swaync-client --close-latest -sw"))
bind(M("SHIFT + comma"), "Dismiss all notifications", exec("swaync-client -C -sw"))
bind(M("CTRL + comma"), "Toggle do-not-disturb", exec("swaync-client -d -sw"))

-- ---- Universal copy / paste ----
bind(M("C"), "Universal copy", dsp.send_shortcut({ mods = "CTRL", key = "Insert" }))
bind(M("V"), "Universal paste", dsp.send_shortcut({ mods = "SHIFT", key = "Insert" }))
bind(M("X"), "Universal cut", dsp.send_shortcut({ mods = "CTRL", key = "X" }))

-- ---- Screenshots / recording / color ----
bind("Print", "Screenshot region", exec(bin .. "hypr-screenshot region"))
bind("SHIFT + Print", "Screenshot window", exec(bin .. "hypr-screenshot window"))
bind("CTRL + Print", "Screenshot screen", exec(bin .. "hypr-screenshot output"))
bind(M("Print"), "Color picker", exec("hyprpicker -a"))

-- ---- Window management (Omarchy tiling) ----
bind(M("W"), "Close window", dsp.window.close())
bind("CTRL + ALT + Delete", "Close all windows", function()
  for _, w in ipairs(hl.get_windows()) do
    hl.dispatch(dsp.window.close({ window = w }))
  end
end)
bind(M("J"), "Toggle split", dsp.layout("togglesplit"))
bind(M("P"), "Pseudo window", dsp.window.pseudo())
bind(M("T"), "Toggle floating", dsp.window.float({ action = "toggle" }))
bind(M("F"), "Fullscreen", dsp.window.fullscreen({ mode = "fullscreen" }))
bind(M("ALT + F"), "Maximize (keep gaps)", dsp.window.fullscreen({ mode = "maximized" }))
-- 窗口留在平铺里，只让程序以为自己全屏了（再按一次恢复）
bind(M("CTRL + F"), "Tiled fullscreen", dsp.window.fullscreen_state({ internal = 0, client = 2, action = "toggle" }))

bind(M("Left"), "Focus left", dsp.focus({ direction = "left" }))
bind(M("Right"), "Focus right", dsp.focus({ direction = "right" }))
bind(M("Up"), "Focus up", dsp.focus({ direction = "up" }))
bind(M("Down"), "Focus down", dsp.focus({ direction = "down" }))

bind(M("SHIFT + Left"), "Swap left", dsp.window.swap({ direction = "left" }))
bind(M("SHIFT + Right"), "Swap right", dsp.window.swap({ direction = "right" }))
bind(M("SHIFT + Up"), "Swap up", dsp.window.swap({ direction = "up" }))
bind(M("SHIFT + Down"), "Swap down", dsp.window.swap({ direction = "down" }))

-- 多屏：工作区不固定属于哪块屏（见 monitors.lua）；Super+数字总在当前屏打开，跳到它所在的屏用 Super+Ctrl+数字
bind(M("CTRL + Left"), "Move window to left monitor", dsp.window.move({ monitor = "l" }))
bind(M("CTRL + Right"), "Move window to right monitor", dsp.window.move({ monitor = "r" }))
bind(M("O"), "Swap workspaces between monitors", dsp.workspace.swap_monitors({ monitor1 = "current", monitor2 = "+1" }))
bind(M("CTRL + R"), "Rescue off-screen windows", exec(bin .. "hypr-rescue-windows"))
-- 显示器切到别的输入源时用：箭头指向内容要去的那台屏，另一台软关闭；再按一次恢复
bind(M("ALT + Left"), "Move everything to left monitor (toggle)", exec(bin .. "hypr-monitor-solo right"))
bind(M("ALT + Right"), "Move everything to right monitor (toggle)", exec(bin .. "hypr-monitor-solo left"))
-- DDC/CI 直接控制显示器硬件：Super+Alt+D 打开面板（hypr-ddc-panel），切输入源会联动上面的软关闭
bind(M("ALT + D"), "Monitor control panel (input / brightness / volume)", exec(bin .. "hypr-ddc-panel"))
bind(M("ALT + Up"), "Monitor brightness up (both)", exec(bin .. "hypr-ddc bright both +10"), opt(REPEAT_LOCKED))
bind(M("ALT + Down"), "Monitor brightness down (both)", exec(bin .. "hypr-ddc bright both -10"), opt(REPEAT_LOCKED))

bind(M("minus"), "Shrink width", dsp.window.resize({ x = -100, y = 0, relative = true }))
bind(M("equal"), "Grow width", dsp.window.resize({ x = 100, y = 0, relative = true }))
bind(M("SHIFT + minus"), "Shrink height", dsp.window.resize({ x = 0, y = -100, relative = true }))
bind(M("SHIFT + equal"), "Grow height", dsp.window.resize({ x = 0, y = 100, relative = true }))

-- Workspaces：数字键按键码绑（code:10 = 1 … code:19 = 0），不受键盘布局影响
for i = 1, 10 do
  local key = "code:" .. (9 + i)
  bind(M(key), "Workspace " .. i, exec(bin .. "hypr-workspace-go " .. i))
  bind(M("SHIFT + " .. key), "Move to workspace " .. i, dsp.window.move({ workspace = i }))
  bind(M("CTRL + " .. key), "Jump to workspace " .. i .. " (on its monitor)", exec(bin .. "hypr-workspace-go --jump " .. i))
end

bind(M("Tab"), "Next workspace (skip empty)", exec(bin .. "hypr-workspace-cycle next"))
bind(M("SHIFT + Tab"), "Previous workspace (skip empty)", exec(bin .. "hypr-workspace-cycle prev"))
bind(M("CTRL + Tab"), "Former workspace", dsp.focus({ workspace = "previous" }))
bind(M("mouse_down"), "Next workspace (skip empty)", exec(bin .. "hypr-workspace-cycle next"))
bind(M("mouse_up"), "Previous workspace (skip empty)", exec(bin .. "hypr-workspace-cycle prev"))

-- Scratchpad
bind(M("S"), "Toggle scratchpad", dsp.workspace.toggle_special("scratchpad"))
bind(M("ALT + S"), "Move to scratchpad", dsp.window.move({ workspace = "special:scratchpad", follow = false }))

-- Groups
bind(M("G"), "Toggle group", dsp.group.toggle())
bind(M("ALT + G"), "Leave group", dsp.window.move({ out_of_group = true }))
bind(M("ALT + Tab"), "Next in group", dsp.group.next())
bind(M("ALT + SHIFT + Tab"), "Previous in group", dsp.group.prev())

-- Mouse
bind(M("mouse:272"), "Move window", dsp.window.drag(), opt(MOUSE))
bind(M("mouse:273"), "Resize window", dsp.window.resize(), opt(MOUSE))

-- ---- Media keys (with OSD) ----
bind("XF86AudioRaiseVolume", "Volume up", exec("swayosd-client --output-volume raise"), opt(REPEAT_LOCKED))
bind("XF86AudioLowerVolume", "Volume down", exec("swayosd-client --output-volume lower"), opt(REPEAT_LOCKED))
bind("XF86AudioMute", "Mute", exec("swayosd-client --output-volume mute-toggle"), opt(REPEAT_LOCKED))
bind("XF86AudioMicMute", "Mute mic", exec("swayosd-client --input-volume mute-toggle"), opt(REPEAT_LOCKED))
bind("XF86MonBrightnessUp", "Brightness up", exec("swayosd-client --brightness raise"), opt(REPEAT_LOCKED))
bind("XF86MonBrightnessDown", "Brightness down", exec("swayosd-client --brightness lower"), opt(REPEAT_LOCKED))
bind("XF86AudioNext", "Next track", exec("swayosd-client --playerctl next"), opt(LOCKED))
bind("XF86AudioPause", "Pause", exec("swayosd-client --playerctl play-pause"), opt(LOCKED))
bind("XF86AudioPlay", "Play", exec("swayosd-client --playerctl play-pause"), opt(LOCKED))
bind("XF86AudioPrev", "Previous track", exec("swayosd-client --playerctl previous"), opt(LOCKED))
