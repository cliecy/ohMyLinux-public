-- 各模块共用的小工具：读 ~/.local/state/hypr 下的本机状态文件。
-- 状态文件都是可选的：不存在就跳过；内容有错不会拖垮整份配置，只在启动后弹一条 Hyprland 通知。
local M = {}

M.home = os.getenv("HOME") or ""
M.runtime = os.getenv("XDG_RUNTIME_DIR") or ""
M.state = M.home .. "/.local/state/hypr"

local problems = {}

local function report(msg)
  problems[#problems + 1] = msg
  print("[ohMyLinux] " .. msg)
end

local function readable(path)
  local f = io.open(path, "r")
  if f then
    f:close()
    return true
  end
  return false
end

-- 执行一个可选的 Lua 片段（gpu.lua、host-monitors.lua 等由脚本生成的文件）
function M.load_lua(path)
  if not readable(path) then
    return
  end
  local ok, err = pcall(dofile, path)
  if not ok then
    report(path .. ": " .. tostring(err))
  end
end

-- hl.monitor 里按数值处理的字段，其余都按字符串原样传
local NUMERIC = {
  bitdepth = true, vrr = true, transform = true,
  sdrbrightness = true, sdrsaturation = true,
  sdr_min_luminance = true, sdr_max_luminance = true,
  min_luminance = true, max_luminance = true, max_avg_luminance = true,
}

local function trim(s)
  return (s:gsub("^%s+", ""):gsub("%s+$", ""))
end

-- 去掉 hyprlang 注释：单个 # 开始注释，## 是转义的 #
local function strip_comment(line)
  local out, i = {}, 1
  while i <= #line do
    local c = line:sub(i, i)
    if c == "#" then
      if line:sub(i + 1, i + 1) == "#" then
        out[#out + 1] = "#"
        i = i + 2
      else
        break
      end
    else
      out[#out + 1] = c
      i = i + 1
    end
  end
  return table.concat(out)
end

-- 把一行 hyprlang 的 "monitor = 输出, 模式, 位置, 缩放[, 键, 值]..." 换成 hl.monitor 的参数表
local function parse_monitor(spec)
  local parts = {}
  for p in (spec .. ","):gmatch("([^,]*),") do
    parts[#parts + 1] = trim(p)
  end
  local rule = { output = parts[1] or "" }
  local second = parts[2] or ""
  if second == "disable" or second == "disabled" then
    rule.disabled = true
    return rule
  end
  local i = 2
  if second ~= "transform" then
    rule.mode, rule.position, rule.scale = parts[2], parts[3], parts[4]
    i = 5
  end
  while parts[i] and parts[i] ~= "" do
    local key, val = parts[i], parts[i + 1]
    if val == nil then
      return nil, "缺少 " .. key .. " 的值"
    end
    if NUMERIC[key] then
      local num = tonumber(val)
      if num == nil then
        return nil, key .. " 需要数值，收到 " .. tostring(val)
      end
      rule[key] = num
    else
      rule[key] = val
    end
    i = i + 2
  end
  return rule
end

-- 读只含 monitor= 行的 hyprlang 文件：nwg-displays 写的 monitor-layout.conf、
-- hypr-monitor-solo 写的 monitor-solo.conf（Gaming Mode 也按这个格式读它）。
-- hl.monitor 对同一个 output 是合并覆盖，所以这里的行会盖掉前面手写的同名规则。
function M.load_monitor_rules(path)
  local f = io.open(path, "r")
  if not f then
    return
  end
  local n = 0
  for raw in f:lines() do
    n = n + 1
    local line = trim(strip_comment(raw))
    if line ~= "" then
      local spec = line:match("^monitor%s*=%s*(.*)$")
      local rule, err
      if spec then
        rule, err = parse_monitor(spec)
      else
        err = "只认 monitor= 行"
      end
      -- hl.monitor 不认的字段会直接抛错；不接住的话 hyprland.lua 在这里就中断了，
      -- 后面的输入、快捷键、自启动全都不加载
      if rule then
        local ok, e = pcall(hl.monitor, rule)
        if not ok then
          err = tostring(e)
        end
      end
      if err then
        report(string.format("%s:%d: %s（%s）", path, n, err, raw))
      end
    end
  end
  f:close()
end

-- 在 hyprland.lua 末尾调用：有状态文件出错就在启动 / 重载完成后弹通知。
-- 没有亮着的显示器时（Hyprland --verify-config、刚启动还没出图）不弹，那时通知层还不存在
function M.flush_problems()
  if #problems == 0 then
    return
  end
  local text = "ohMyLinux 配置：\n" .. table.concat(problems, "\n")
  local function notify()
    if hl.get_active_monitor() == nil then
      return
    end
    hl.notification.create({ text = text, duration = 15000, icon = "warning" })
  end
  hl.on("hyprland.start", notify)
  hl.on("config.reloaded", notify)
end

return M
