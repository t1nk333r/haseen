-- Workspace modes for `haseen toggle workspace-layout` (plan 105): dwindle,
-- scrolling, and floating, where every window on the workspace floats.
--
-- Hyprland has dwindle and scrolling as tiled layouts, but nothing that floats
-- a whole workspace: it reports a workspace's `tiledLayout` and takes an
-- unknown layout name in silence, falling back to dwindle. So floating is
-- applied to the windows themselves, through the same float dispatcher
-- SUPER + T uses.
--
-- Ending the mode has to tile the windows the mode floated and only those, so
-- each one is tagged. The tag lives on the window: it dies with it, follows it
-- between workspaces, and survives the config reload that a monitor being
-- plugged in performs, none of which a table on this side would do.
--
-- A saved mode is a file in $XDG_STATE_HOME/haseen/toggles/hypr/ that calls
-- haseen.workspace_mode({ workspace = "3", mode = "floating" }); init.lua
-- loads those files, then calls haseen.workspace_modes.apply(). Nothing here
-- subscribes to an event until a workspace floats, or a window the mode
-- floated is still around.
--
-- Adapted from Omarchy default/hypr/workspace-modes.lua at 149871896 (#14482,
-- "Add a floating mode with titlebars to the workspace layout cycle"; MIT,
-- Copyright (c) David Heinemeier Hansson). Left out: the titlebars (a compiled
-- Hyprland plugin), the shadows and opacity a floating workspace turned on,
-- and the dock added later (124328fd8), none of which haseen has; and the
-- user-chosen default mode, since haseen keeps Hyprland's general.layout as
-- the default (plan 102). Changed: focus-follows-mouse is read when a floating
-- workspace comes into view, not when the first mode loads, so a value the
-- user's own files set after haseen's is the one given back.
--
-- From Omarchy 4.6 (default/hypr/workspace-modes.lua at v4.6.0-rc2, plan 207):
-- a floated window keeps its tiled spot (cd5958025, #20795), and the rest
-- cascade down from the center (02aa81bf4, #20801). With no titlebars here,
-- nothing is lowered to make room for one. Omarchy's open rule, which floats a
-- new window at the center before it tiles, is not ported: a window that
-- opens, arrives or leaves fullscreen is floated afterwards, centered and
-- cascaded, never in its passing tiled spot (float_for_mode).

local FLOATED_TAG = "haseen-mode-floated"
-- Omarchy's values (v4.6.0-rc2 :32-35): a step down and right per cascaded
-- window, four of them before the cascade starts over at the center; a window
-- floated in place is drawn in by the inset; and one taking more than this
-- share of both sides had the screen to itself.
local CASCADE_STEP = 36
local CASCADE_SLOTS = 4
local IN_PLACE_INSET = 10
local LONE_SHARE = 0.8
-- usable_area() floors a scaled monitor's size (2560 / 1.5 is 1706.67), so a
-- column flush with the right or bottom edge can end a fraction past it.
local EDGE_SLACK = 1

local M = {}

local modes = {}
local watching = false
local cascade = 0

-- Hyprland's lists are plain tables; a stub's may be anything.
local function list(value)
  return type(value) == "table" and value or {}
end

local function set_floating(window, floating)
  hl.dispatch(hl.dsp.window.float({ action = floating and "on" or "off", window = window }))
end

local function set_claimed(window, claimed)
  hl.dispatch(hl.dsp.window.tag({ tag = (claimed and "+" or "-") .. FLOATED_TAG, window = window }))
end

local function claimed()
  local addresses = {}

  for _, window in ipairs(list(hl.get_windows({ tag = FLOATED_TAG }))) do
    addresses[window.address] = true
  end

  return addresses
end

-- Special workspaces, such as the scratchpad and the console, and named ones,
-- which report a negative id, keep whatever state a window arrived with.
local function floating_workspace(id)
  id = tonumber(id)

  if not id or id < 1 then
    return false
  end

  return modes[tostring(id)] == "floating"
end

local function anything_floats()
  for _, mode in pairs(modes) do
    if mode == "floating" then
      return true
    end
  end

  return false
end

-- How far a cascaded window sits from the center of its monitor, each one a
-- step down and to the right of the last. The cascade starts at the center and
-- only goes down: a step up would lift a window under the bar on a short
-- screen (Omarchy 02aa81bf4).
local function cascade_offset()
  return cascade * CASCADE_STEP
end

-- The part of a monitor windows have to themselves, in the layout's own
-- coordinates; nil for a monitor a stub left without its size.
local function usable_area(monitor)
  if not monitor or not monitor.width or not monitor.scale or monitor.scale <= 0 then
    return nil
  end

  local width = math.floor(monitor.width / monitor.scale)
  local height = math.floor(monitor.height / monitor.scale)

  if (monitor.transform or 0) % 2 == 1 then
    width, height = height, width
  end

  local reserved = monitor.reserved or {}
  return {
    x = (monitor.x or 0) + (reserved.left or 0),
    y = (monitor.y or 0) + (reserved.top or 0),
    width = width - (reserved.left or 0) - (reserved.right or 0),
    height = height - (reserved.top or 0) - (reserved.bottom or 0),
  }
end

-- Where a window sat while it tiled, or nil when Hyprland (or a stub) gave no
-- position and size.
local function tiled_spot(window)
  local at, size = window.at, window.size
  if type(at) ~= "table" or type(size) ~= "table" then
    return nil
  end
  if type(at.x) ~= "number" or type(at.y) ~= "number" or type(size.x) ~= "number" or type(size.y) ~= "number" then
    return nil
  end
  -- A window not mapped yet reports 0,0 at size 0; drawn in, it would be
  -- resized to -20x-20.
  if size.x <= 0 or size.y <= 0 then
    return nil
  end
  return { x = at.x, y = at.y, width = size.x, height = size.y }
end

-- A workspace floated with windows on it keeps its arrangement: each window
-- comes loose where it was tiled, drawn in a little, so nothing lands on top of
-- anything else.
--
-- That only holds for a window sharing the screen. One that had nearly all of
-- it -- alone, or as a full column -- one not wholly in view (scrolled away),
-- and one given no spot (it opened or arrived on its own) take a comfortable
-- size in the middle instead, stepped down from the last so they do not stack
-- exactly on each other.
local function place(window, spot)
  local area = usable_area(window.monitor)
  if not area then
    return
  end

  local in_view = spot ~= nil and spot.x >= area.x and spot.x + spot.width <= area.x + area.width + EDGE_SLACK
    and spot.y >= area.y and spot.y + spot.height <= area.y + area.height + EDGE_SLACK
  local fills = spot ~= nil and spot.width > area.width * LONE_SHARE and spot.height > area.height * LONE_SHARE

  if in_view and not fills then
    hl.dispatch(hl.dsp.window.resize({
      x = spot.width - IN_PLACE_INSET * 2,
      y = spot.height - IN_PLACE_INSET * 2,
      relative = false,
      window = window,
    }))
    hl.dispatch(hl.dsp.window.move({
      x = spot.x + IN_PLACE_INSET,
      y = spot.y + IN_PLACE_INSET,
      relative = false,
      window = window,
    }))
    return
  end

  hl.dispatch(hl.dsp.window.resize({
    x = math.min(1100, math.floor(area.width * 0.64)),
    y = math.min(760, math.floor(area.height * 0.68)),
    relative = false,
    window = window,
  }))
  hl.dispatch(hl.dsp.window.center({ window = window }))

  local step = cascade_offset()
  hl.dispatch(hl.dsp.window.move({ x = step, y = step, relative = true, window = window }))
  cascade = (cascade + 1) % CASCADE_SLOTS
end

-- A window already floating on its own account -- an app with a float rule of
-- its own, a dialog, one popped out with SUPER + T -- is left unclaimed, so it
-- is still floating when the mode ends. A fullscreen window is left as it is.
--
-- Every tiled window is claimed before any of them is floated: floating one
-- member of a group floats the rest, and a single pass would then find those
-- already floating and leave them to be stranded when the mode ends. Each
-- one's tiled spot is read then too, as the rest of the workspace is laid out
-- again each time a window leaves it.
--
-- The spot only means something when a whole workspace floats at once
-- (in_place). A window opening on a floating workspace, carried in, or back
-- from fullscreen tiles alone there for a moment, and under the 1:1
-- single-window ratio or scrolling's half-width column that lone spot shares
-- the screen: floated in place, every such window would land on the same
-- spot. Omarchy floats those with an open rule at the center and cascades
-- them; here they are centered and cascaded the same way.
local function float_for_mode(windows, in_place)
  local claiming = {}

  for _, window in ipairs(windows) do
    if not window.floating and (window.fullscreen or 0) == 0 then
      set_claimed(window, true)
      table.insert(claiming, { window = window, spot = in_place and tiled_spot(window) or nil })
    end
  end

  for _, claim in ipairs(claiming) do
    set_floating(claim.window, true)
    place(claim.window, claim.spot)
  end
end

-- A pinned window is one the user asked to keep above everything, and tiling it
-- would unpin it as well, so the mode leaves it be.
local function tile_for_mode(window, mine)
  if not mine[window.address] or window.pinned then
    return
  end

  set_claimed(window, false)
  set_floating(window, false)
end

-- The workspace is passed in when a window is still on its way to it.
local function arrange(windows, workspace, in_place)
  local floating = {}
  local mine = claimed()

  for _, window in ipairs(list(windows)) do
    local id = tonumber(workspace and workspace.id or (window.workspace and window.workspace.id))

    if id and id >= 1 then
      if floating_workspace(id) then
        table.insert(floating, window)
      else
        tile_for_mode(window, mine)
      end
    end
  end

  float_for_mode(floating, in_place)
end

-- Overlapping windows are placed with the pointer, so a floating workspace
-- focuses on click rather than on hover. Every other workspace keeps the
-- user's own setting, read as the floating one comes into view.
local input = { floating = false, follow_mouse = nil }

local function update_input()
  local workspace = hl.get_active_workspace()
  local active = workspace ~= nil and floating_workspace(workspace.id)

  if active == input.floating then
    return
  end
  input.floating = active

  if active then
    local value = hl.get_config("input.follow_mouse")
    input.follow_mouse = type(value) == "number" and value or nil
    hl.config({ input = { follow_mouse = 0 } })
  elseif input.follow_mouse ~= nil then
    hl.config({ input = { follow_mouse = input.follow_mouse } })
    input.follow_mouse = nil
  end
end

-- Windows arrive by opening and by being carried in, and a window rule only ever
-- fires for the first. One carried back out gives up the floating the mode gave
-- it rather than staying floating somewhere that tiles.
local function watch()
  if watching then
    return
  end

  watching = true

  hl.on("window.open", function(window)
    arrange({ window })
  end)

  -- A move is still being committed when this fires, and changing the window's
  -- floating state underneath it loses the move. Let it land first.
  hl.on("window.move_to_workspace", function(window, workspace)
    hl.timer(function()
      arrange({ window }, workspace)
    end, { type = "oneshot", timeout = 1 })
  end)

  -- A fullscreen window is left as it is, so it is arranged once it comes back
  -- out: a tiled one leaving fullscreen on a floating workspace floats then.
  hl.on("window.fullscreen", function(window)
    hl.timer(function()
      arrange({ window })
    end, { type = "oneshot", timeout = 1 })
  end)

  hl.on("workspace.active", update_input)
  hl.on("monitor.focused", update_input)
end

-- The mode a workspace was given in this config load: "floating" from a saved
-- mode, else nil (Hyprland's tiledLayout tells dwindle from scrolling).
function M.mode(workspace)
  return modes[tostring(workspace)]
end

-- haseen.workspace_mode({ workspace = "3", mode = "dwindle"|"scrolling"|"floating" })
function haseen.workspace_mode(spec)
  local workspace = tostring(spec.workspace)
  local mode = spec.mode

  -- Hyprland reads a leading "-" as a selector relative to the current
  -- workspace, so a named workspace's negative id would reach workspace 1.
  local id = tonumber(workspace)
  if not id or id < 1 or math.floor(id) ~= id then
    error("haseen.workspace_mode: workspace must be a positive id, not " .. workspace)
  end
  if mode ~= "dwindle" and mode ~= "scrolling" and mode ~= "floating" then
    error("haseen.workspace_mode: mode must be dwindle, scrolling or floating, not " .. tostring(mode))
  end

  -- Floating keeps whatever tiled layout the workspace had, so nothing has to be
  -- chosen for it on the way back out.
  if mode ~= "floating" then
    hl.workspace_rule({ workspace = workspace, layout = mode })
  end

  modes[workspace] = mode

  -- The watchers are only needed while something floats or something the mode
  -- floated has yet to be tiled again.
  if mode == "floating" or next(claimed()) ~= nil then
    watch()
  end

  arrange(hl.get_workspace_windows(workspace), nil, true)
  if watching then
    update_input()
  end
end

-- Runs once every saved mode has loaded. A reload is a fresh start on this side
-- but not for the windows, so each one is brought in line with the modes as they
-- now stand: a workspace whose saved mode went away has to give back what the
-- mode floated, even though nothing names it any more.
function M.apply()
  if anything_floats() or #list(hl.get_windows({ tag = FLOATED_TAG })) > 0 then
    watch()
  end

  if watching then
    arrange(hl.get_windows(), nil, true)
    update_input()
  end
end

haseen.workspace_modes = M

return M
