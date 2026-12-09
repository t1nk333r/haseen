-- Each monitor's mode, position, scale and rotation as chosen in the
-- haseen.monitor-settings panel or with `haseen hardware monitor`, kept by the
-- physical monitor rather than the port it is plugged into (plan 212).
--
-- A monitor is named by its make, model and serial, as per-monitor workspaces
-- name it (haseen.workspaces.identities(), plan 105): two that report the same
-- are told apart as "… #2". A dock renames its connectors between plugs, so a
-- rule naming DP-1 would hand one monitor's mode to whatever turns up on that
-- port next, and a `desc:` rule matches both monitors of an identical pair.
--
-- `haseen hardware monitor` writes $XDG_STATE_HOME/haseen/toggles/hypr/
-- display-layout.lua, which hands the saved settings to load() below; nothing
-- here writes a file, and with no saved settings nothing here runs. A monitor
-- turned off is kept there as a plain rule, since Hyprland lists no disabled
-- monitor to apply it to.
--
-- Precedence stays haseen's: the toggle loads after haseen's defaults and
-- before hyprmod's hyprland-gui.lua, the host file (plan 253) and the user's
-- ~/.config/hypr/monitors.lua, so a rule there for the same monitor still wins at every load. When a
-- monitor arrives later, a monitor either of those files names is left to
-- them, and one already running as saved is left alone, so plugging it back
-- in does not reconfigure it for nothing.
--
-- Adapted from Omarchy default/hypr/monitor-settings.lua@v4.6.0-rc2 (MIT,
-- Copyright (c) David Heinemeier Hansson). Changes: the settings come from
-- haseen's toggle instead of a state file read here; applied before the
-- user's files, not after them, and never over a monitor they name; every
-- field is applied, as `haseen hardware monitor` saves them all; GDK_SCALE is
-- left to omarchy-hyprland-monitor-scaling and the user's files.

local M = { saved = {} }

-- Whether hyprmod's file, the user's monitors.lua or this machine's host file
-- (hosts/<hostname>.lua, plan 253) names this monitor, by its connector or its
-- description, as `haseen hardware monitor list` reports it. haseen.paths.host
-- is nil without a usable hostname, which ends the list there.
local function user_names(monitor)
  local description = monitor.description or ""
  local hypr = haseen.paths.config_home .. "/hypr/"
  for _, path in ipairs({ hypr .. "monitors.lua", hypr .. "hyprland-gui.lua", haseen.paths.host }) do
    local file = io.open(path, "r")
    if file then
      local text = file:read("a") or ""
      file:close()
      -- Lua strings may use either quote or long brackets.
      if text:find('"' .. monitor.name .. '"', 1, true)
        or text:find("'" .. monitor.name .. "'", 1, true)
        or text:find("[[" .. monitor.name .. "]]", 1, true)
        or (description ~= "" and text:find("desc:" .. description, 1, true)) then
        return true
      end
    end
  end
  return false
end

-- Whether a monitor already runs at its saved mode, position, scale and
-- rotation.
local function matches(monitor, saved)
  if saved.scale and math.abs((monitor.scale or 0) - saved.scale) > 0.001 then
    return false
  end

  if saved.position then
    local x, y = saved.position:match("^(-?%d+)x(-?%d+)$")
    if tonumber(x) ~= monitor.x or tonumber(y) ~= monitor.y then
      return false
    end
  end

  if saved.mode then
    local width, height, rate = saved.mode:match("^(%d+)x(%d+)@?([%d.]*)$")
    if tonumber(width) ~= monitor.width or tonumber(height) ~= monitor.height then
      return false
    end
    if rate ~= "" and math.abs((monitor.refresh_rate or 0) - tonumber(rate)) > 0.5 then
      return false
    end
  end

  if saved.transform and saved.transform ~= (monitor.transform or 0) then
    return false
  end

  return true
end

local function rule(name, saved)
  return { output = name, mode = saved.mode, position = saved.position, scale = saved.scale, transform = saved.transform }
end

-- Apply the saved settings of the connected monitors, or just of `only`.
-- While the config loads every one is applied, and the user's files after
-- this still have their say; afterwards a monitor they name, or one already
-- running as saved, is left alone.
function M.apply(loading, only)
  if next(M.saved) == nil then
    return
  end

  local identities = haseen.workspaces.identities()
  for _, monitor in ipairs(hl.get_monitors() or {}) do
    local saved = M.saved[identities[monitor.name]]
    if saved and not monitor.is_mirror and (not only or monitor.name == only)
      and (loading or (not user_names(monitor) and not matches(monitor, saved))) then
      hl.monitor(rule(monitor.name, saved))
    end
  end
end

-- The toggle's entry point: identity -> { mode, position, scale, transform }.
-- Hyprland drops every subscription on a reload and the toggle calls this on
-- each load, so the events are subscribed once per load, and only when
-- something is saved.
function M.load(saved)
  M.saved = type(saved) == "table" and saved or {}
  if next(M.saved) == nil then
    return
  end

  M.apply(true)

  hl.on("hyprland.start", function()
    M.apply(false)
  end)

  hl.on("monitor.added", function(monitor)
    M.apply(false, monitor and monitor.name)
  end)
end

haseen.monitor_settings = M

return M
