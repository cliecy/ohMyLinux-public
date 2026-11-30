-- 快捷键用的默认程序。
-- 优先读 ~/.local/state/hypr/apps.lua（install-user.sh 按 ohmylinux.toml 的 [desktop] 生成，不进 Git），
-- 没写的项按下面的候选顺序取第一个装了的命令。
local lib = require("conf.lib")

local function installed(cmd)
  for dir in (os.getenv("PATH") or ""):gmatch("[^:]+") do
    local f = io.open(dir .. "/" .. cmd, "r")
    if f then
      f:close()
      return true
    end
  end
  return false
end

local function first(candidates, fallback)
  for _, cmd in ipairs(candidates) do
    if installed(cmd) then
      return cmd
    end
  end
  return fallback
end

local chosen = {}
local path = lib.state .. "/apps.lua"
local f = io.open(path, "r")
if f then
  f:close()
  local ok, t = pcall(dofile, path)
  if ok and type(t) == "table" then
    chosen = t
  end
end

local function pick(v)
  return (v ~= nil and v ~= "") and v or nil
end

local browser = pick(chosen.browser) or "xdg-open https://"
-- 隐私窗口参数：Firefox 系与 Chromium 系不同，其他浏览器就直接打开
local private = browser
if browser:match("firefox") or browser:match("librewolf") or browser:match("zen") then
  private = browser .. " --private-window"
elseif browser:match("chrom") or browser:match("brave") or browser:match("edge") or browser:match("vivaldi") then
  private = browser .. " --incognito"
end

return {
  terminal = pick(chosen.terminal) or first({ "alacritty", "ghostty", "kitty", "foot", "konsole" }, "xterm"),
  fileManager = pick(chosen.file_manager) or first({ "dolphin", "nautilus", "thunar" }, "xdg-open ~"),
  browser = browser,
  browserPrivate = private,
  editor = pick(chosen.editor) or first({ "code", "codium", "zeditor", "kate" }, "xdg-open ~"),
}
