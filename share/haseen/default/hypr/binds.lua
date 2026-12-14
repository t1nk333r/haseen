-- haseen default key bindings.
--
-- Hyprland stacks binds: to change one, hl.unbind() the exact key string used
-- here first (in ~/.config/hypr/bindings.lua), then bind it again; otherwise
-- both actions fire.
--
-- Shell actions go through `haseen shell ipc`, which talks to whichever shell
-- is active (haseen or DMS). Volume calls wpctl directly and brightness goes
-- through `haseen brightness` (the backlight, or DDC monitors on a machine
-- without one); the shell's OSD watches PipeWire and the backlight itself.
--
-- The layout is the owner's: vim directions, SUPER + Q to close, a silent
-- SUPER + SHIFT + <n>, ALT for split and workspace layout, and the HYPER snap
-- layer all come from waydots ~/.config/hypr/bindings.lua rather than from
-- Omarchy's defaults. Keep a description on every bind: `haseen keybinds` and
-- the haseen.keybinds sheet show it, and group binds by the `-- Section ---`
-- comment they are written under.

local b = haseen.bind
local ipc = haseen.ipc
local launch = haseen.launch

-- Shell --------------------------------------------------------------------
-- The menus sit on Omarchy's keys (SUPER+SPACE menu, SUPER+ESCAPE system
-- menu), so muscle memory from Omarchy carries over; the app launcher takes
-- SUPER+SHIFT+SPACE, which pushes the bar toggle to SUPER+ALT+SPACE.
b("SUPER + SPACE", "Menu", "haseen menu")
b("SUPER + SHIFT + SPACE", "Launcher", ipc("launcher", "toggle"))
b("SUPER + ESCAPE", "System menu", "haseen menu system")
b("SUPER + CTRL + L", "Lock screen", ipc("lock", "lock"))
b("SUPER + A", "AI panel", ipc("panel", "toggle", "haseen.ai"))
-- Omarchy 4.6's chord for the default coding agent (#19923; owner,
-- 2026-12-01, plan 205): the agent starred in the agents panel, or the agent
-- menu when none is set yet. Free in haseen: SUPER + SHIFT + CTRL takes only
-- the arrows (window to monitor), and HYPER is the four-modifier chord.
b("SUPER + SHIFT + CTRL + A", "Default agent", "haseen agent start --pick")
-- Omarchy 4.6's notification keys (default/hypr/bindings/utilities.lua:26-31;
-- owner, 2026-12-08, plan 244). SUPER + CTRL + comma stays haseen's Do Not
-- Disturb, so Omarchy's keyboard mode there is not bound (the pager has none);
-- Omarchy's own Do Not Disturb chord is bound as well. SUPER + SHIFT + comma
-- dismisses what is shown and keeps Recent, as Omarchy's does.
b("SUPER + comma", "Open the newest notification", ipc("notifications", "act"))
b("SUPER + SHIFT + comma", "Dismiss all notifications", ipc("notifications", "dismissAll"))
b("SUPER + CTRL + comma", "Do not disturb", "haseen toggle dnd")
b("SUPER + ALT + comma", "Dismiss the newest notification", ipc("notifications", "dismissOne"))
b("SUPER + SHIFT + ALT + comma", "Show recent notifications again", ipc("notifications", "showHistory"))
b("SUPER + CTRL + ALT + comma", "Do not disturb", "haseen toggle dnd")
b("SUPER + CTRL + ESCAPE", "Close panel", ipc("panel", "close"))
b("SUPER + ALT + SPACE", "Toggle bar", "haseen bar toggle")
-- SUPER + F1 and ALT + V replace Omarchy's SUPER + SLASH and SUPER + CTRL + V.
b("SUPER + F1", "Keybindings", ipc("keybinds", "toggle"))
b("ALT + V", "Clipboard history", ipc("panel", "toggle", "haseen.clipboard"))
b("SUPER + CTRL + E", "Emoji picker", ipc("panel", "toggle", "haseen.emoji"))
b("SUPER + ALT + C", "Calendar", ipc("panel", "toggle", "haseen.calendar"))
-- The owner's chord for the panel (2026-11-12, plan 162). Omarchy puts its
-- Docker TUI here; haseen binds no Docker key, so nothing is displaced.
b("SUPER + SHIFT + D", "Your computer", ipc("panel", "toggle", "haseen.computer"))

-- Style ------------------------------------------------------------------------
-- Omarchy's keys: SUPER+CTRL+SHIFT+SPACE picks a theme, SUPER+CTRL+SPACE picks a
-- background. Both are pickers; stepping to the next background (also `n` in
-- the picker) gets ALT added.
b("SUPER + CTRL + SHIFT + SPACE", "Theme picker", ipc("panel", "toggle", "haseen.themepicker"))
b("SUPER + CTRL + SPACE", "Background picker", ipc("panel", "toggle", "haseen.background"))
b("SUPER + CTRL + ALT + SPACE", "Next background", "haseen theme bg next")

-- Ambient ----------------------------------------------------------------------
b("SUPER + CTRL + I", "Stay awake", "haseen toggle idle")
b("SUPER + CTRL + N", "Night light", "haseen toggle nightlight")
b("SUPER + CTRL + S", "Screensaver", "haseen screensaver --force")
-- M for mode: free in haseen and in Omarchy's SUPER + CTRL row (plan 062).
b("SUPER + CTRL + M", "Context menu", "haseen menu trigger.context")

-- Apps -----------------------------------------------------------------------
b("SUPER + RETURN", "Terminal", launch('"${TERMINAL:-foot}"'))
b("SUPER + B", "Browser", launch('"$(xdg-settings get default-web-browser)"'))
-- Omarchy's file manager key (owner, 2026-12-12, plan 285): Strata, which the
-- desktop layer installs from [omarchy]. Without it (no omarchy-repo layer)
-- omarchy-launch-files opens the home folder in the folder handler, yazi by
-- default. Strata is also the default folder handler; a user who picks
-- another one with `haseen setup default files` still gets Strata here.
b("SUPER + SHIFT + F", "File manager", "omarchy-launch-files")

-- Clipboard --------------------------------------------------------------------
-- Universal copy, paste and cut: SUPER + C/V/X send the app's own shortcut, so
-- one chord works in browsers, editors and terminals alike. Terminals take
-- CTRL + SHIFT + C / V, as CTRL + C would interrupt: that is the clipboard
-- chord foot, kitty, Alacritty, Ghostty and WezTerm all bind by default,
-- while SHIFT + Insert pastes the primary selection in every one of them and
-- CTRL + Insert copies to the clipboard only in Ghostty (plan 103). Adapted
-- from Omarchy default/hypr/bindings/clipboard.lua (MIT, Copyright (c) David
-- Heinemeier Hansson). The chord is sent with explicit mods to the focused
-- surface, so the held SUPER never merges into it; down and up are split
-- because Hyprland's send_shortcut can leave a synthetic key stuck
-- (hyprwm/Hyprland discussion 14099).
--
-- The keys go by key code (xkb, evdev + 8), not by name (plan 143).
-- send_key_state looks a name up in the active layout only, so under a second
-- layout without Latin letters (Arabic, Russian) "C" is "key not found" and
-- nothing is sent. The code is the same key under every layout. The app reads
-- it in layout group 0 (Latin here): Hyprland sends group 0 with the mods of
-- every synthetic key (Actions::pass), so CTRL + code:54 is CTRL + C even
-- while Arabic is the active layout.
local KEY_C, KEY_V, KEY_X = "code:54", "code:55", "code:53"

local function send_once(mods, key)
  return function()
    hl.dispatch(hl.dsp.send_key_state({ mods = mods, key = key, state = "down" }))
    hl.timer(function()
      hl.dispatch(hl.dsp.send_key_state({ mods = mods, key = key, state = "up" }))
    end, { timeout = 50, type = "oneshot" })
  end
end

-- Whether a shell panel has the keyboard. A focused layer surface is not the
-- active window: hl.get_active_window() still names the window under it, so a
-- launcher opened over a terminal was sent the terminal's CTRL + SHIFT + V,
-- which Qt's text fields ignore (plan 143). A top or overlay layer that asks
-- for the keyboard exclusively holds it while it is mapped: Hyprland gives
-- no window the keyboard meanwhile.
--
-- A haseen panel (shell/PanelPopup.qml, shell/BarOverflowPanel.qml) holds it
-- on demand once open: its focus grab keeps the keyboard in the panel and
-- closes it on a click elsewhere, so a mapped one with keyboard interactivity
-- is the focus. Only those namespaces count on demand. An on-demand layer
-- without that grab, such as an Omarchy plugin's KeyboardPanel or a desktop
-- widget, can stay mapped while a window has the keyboard, and counting it
-- would send CTRL + C, an interrupt, into a terminal.
local KEYBOARD_EXCLUSIVE, LAYER_TOP = 1, 2
local PANEL_NAMESPACES = {
  ["haseen-panel"] = true,
  ["haseen-overlay"] = true,
}

local function keyboard_on_panel()
  for _, layer in ipairs(hl.get_layers() or {}) do
    if layer.mapped and (layer.interactivity or 0) ~= 0 then
      if PANEL_NAMESPACES[layer.namespace] then
        return true
      end
      if layer.interactivity == KEYBOARD_EXCLUSIVE and (layer.layer or 0) >= LAYER_TOP then
        return true
      end
    end
  end
  return false
end

local function focused_is_terminal()
  if keyboard_on_panel() then
    return false
  end
  local window = hl.get_active_window()
  for _, tag in ipairs(window and window.tags or {}) do
    if tag:gsub("%*$", "") == "terminal" then
      return true
    end
  end
  return false
end

local function universal(mods, key, terminal_mods, terminal_key)
  return function()
    if focused_is_terminal() then
      send_once(terminal_mods, terminal_key)()
    else
      send_once(mods, key)()
    end
  end
end

b("SUPER + C", "Universal copy", universal("CTRL", KEY_C, "CTRL SHIFT", KEY_C))
b("SUPER + V", "Universal paste", universal("CTRL", KEY_V, "CTRL SHIFT", KEY_V))
b("SUPER + X", "Universal cut", send_once("CTRL", KEY_X))

-- Capture ----------------------------------------------------------------------
-- PRINT opens haseen.capture's toolbar while that plugin is on (owner,
-- 2026-11-02, plan 154). Otherwise it is Omasnap (plan 107), or laqta where
-- it is installed (plan 202): drag a region, click a window or open space, S
-- for a scrolling region; pressed again it dismisses. The two below stay one-key captures without a picker.
b("PRINT", "Capture toolbar or screenshot", "haseen capture toolbar")
b("SHIFT + PRINT", "Screenshot window", "haseen capture screenshot window")
b("CTRL + PRINT", "Screenshot monitor", "haseen capture screenshot output")
b("ALT + PRINT", "Screen recording start/stop", "haseen capture screenrecord")
b("ALT + SHIFT + PRINT", "Screen recording pause/resume", "haseen capture screenrecord --pause")
b("SUPER + PRINT", "Color picker", "haseen capture color")
b("SUPER + ALT + PRINT", "Recent captures", "haseen shell ipc panel toggle haseen.captures")
b("CTRL + ALT + PRINT", "Save instant replay", "haseen capture replay save")
-- Screen search, on the keys the owner uses: read a region, or act on the
-- picture itself. `haseen capture text` is the plain stock OCR and stays in
-- the capture menu.
b("SUPER + CTRL + PRINT", "OCR screen region", "haseen search screen text")
b("SUPER + SHIFT + PRINT", "Search a screen region", "haseen search screen image")
b("SUPER + CTRL + C", "Capture menu", "haseen menu trigger.capture")
-- Omarchy 4.5's screenshot chord (0a7beb7d6, #16048), for keyboards without a
-- PRINT key: the snap tool's capture (laqta or Omasnap), which PRINT takes
-- while the toolbar is off.
b("SUPER + CTRL + ALT + C", "Screenshot", "haseen capture screenshot")

-- Session ----------------------------------------------------------------------
b("SUPER + SHIFT + ESCAPE", "Log out", "haseen system logout")

-- Volume, brightness, media (also on the lock screen) ------------------------
local held = { locked = true, repeating = true }
local once = { locked = true }
b("XF86AudioRaiseVolume", "Volume up", "wpctl set-volume -l 1 @DEFAULT_AUDIO_SINK@ 5%+", held)
b("XF86AudioLowerVolume", "Volume down", "wpctl set-volume @DEFAULT_AUDIO_SINK@ 5%-", held)
b("XF86AudioMute", "Mute", "wpctl set-mute @DEFAULT_AUDIO_SINK@ toggle", once)
b("XF86AudioMicMute", "Mute microphone", "wpctl set-mute @DEFAULT_AUDIO_SOURCE@ toggle", once)
b("XF86MonBrightnessUp", "Brightness up", "haseen brightness up", held)
b("XF86MonBrightnessDown", "Brightness down", "haseen brightness down", held)
b("XF86KbdBrightnessUp", "Keyboard backlight up", "haseen brightness up kbd", held)
b("XF86KbdBrightnessDown", "Keyboard backlight down", "haseen brightness down kbd", held)
b("XF86AudioPlay", "Play/pause", "playerctl play-pause", once)
b("XF86AudioPause", "Play/pause", "playerctl play-pause", once)
b("XF86AudioNext", "Next track", "playerctl next", once)
b("XF86AudioPrev", "Previous track", "playerctl previous", once)

-- Lock keys ----------------------------------------------------------------
-- Hyprland sends no event when Caps Lock or Num Lock changes, so a bind on
-- the keys tells the OSD to read the state once (plan 079). code:66 and
-- code:77 are those keys whatever they type (with keyd on, a CapsLock tap is
-- Escape and the read finds nothing changed). non_consuming: the key still
-- reaches xkb and the app; release: the lock state has settled; ignore_mods:
-- Shift + Caps Lock too. This OSD is off by default and Caps is a busy key,
-- so the bind is one `test`; the IPC call (two scripts and a qs client,
-- ~40 ms) follows only while haseen.osd has lockKeys on, which keeps the flag
-- file in $XDG_RUNTIME_DIR/haseen.
local lockkey = { non_consuming = true, release = true, ignore_mods = true }
local lockkeys = 'test -e "$XDG_RUNTIME_DIR/haseen/osd-lockkeys" && ' .. ipc("osd", "lockkeys")
b("code:66", "Caps Lock OSD", lockkeys, lockkey)
b("code:77", "Num Lock OSD", lockkeys, lockkey)

-- Windows ----------------------------------------------------------------------
-- SUPER + Q is the owner's close key; SUPER + W is Omarchy's and stays, so
-- muscle memory from either keeps working.
b("SUPER + Q", "Close window", hl.dsp.window.close())
b("SUPER + W", "Close window", hl.dsp.window.close())
b("SUPER + T", "Toggle floating", hl.dsp.window.float({ action = "toggle" }))
-- Omarchy's pop-out (its default/hypr/bindings/tiling.lua:11): float, size,
-- center and pin, so the window stays on top and follows you across
-- workspaces; the key again unpins and tiles it back. The command is one of
-- the omarchy answers haseen ships; SUPER + T stays the plain toggle.
b("SUPER + O", "Pop window out (float & pin)", "omarchy-hyprland-window-pop")
b("SUPER + F", "Fullscreen", hl.dsp.window.fullscreen({ mode = "fullscreen" }))
b("SUPER + ALT + F", "Maximize", hl.dsp.window.fullscreen({ mode = "maximized" }))
-- The bar hidden and the gaps gone together (Omarchy a7486beb6, #10672).
b("SUPER + CTRL + ALT + F", "Full-screen desktop", "haseen toggle fullscreen-desktop")
b("SUPER + P", "Pseudo-tile", hl.dsp.window.pseudo())
b("SUPER + G", "Toggle group", hl.dsp.group.toggle())
b("SUPER + ALT + TAB", "Next window in group", hl.dsp.group.next())

-- On ALT, not SUPER: SUPER + J and SUPER + L are focus keys below.
b("ALT + J", "Toggle split", hl.dsp.layout("togglesplit"))
b("ALT + L", "Toggle workspace layout", "haseen toggle workspace-layout")

-- Focus and move, on the arrows and on the vim keys. SUPER + SHIFT swaps with
-- the arrows (Omarchy's pairing) and moves with the vim keys (the owner's),
-- so both habits reach the dispatcher they expect.
for _, d in ipairs({
  { arrow = "LEFT", vim = "H", dir = "l", name = "left" },
  { arrow = "RIGHT", vim = "L", dir = "r", name = "right" },
  { arrow = "UP", vim = "K", dir = "u", name = "up" },
  { arrow = "DOWN", vim = "J", dir = "d", name = "down" },
}) do
  b("SUPER + " .. d.arrow, "Move focus " .. d.name, hl.dsp.focus({ direction = d.dir }))
  b("SUPER + " .. d.vim, "Move focus " .. d.name, hl.dsp.focus({ direction = d.dir }))
  b("SUPER + SHIFT + " .. d.arrow, "Swap window " .. d.name, hl.dsp.window.swap({ direction = d.dir }))
  b("SUPER + SHIFT + " .. d.vim, "Move window " .. d.name, hl.dsp.window.move({ direction = d.dir }))
end

-- Cycling raises too, so the window you land on is not left under a floating
-- one. Omarchy stacks a second bind on the key for that; one Lua function is
-- one bind, so the sheet shows the key once.
local function cycle_and_raise(dispatcher)
  return function()
    hl.dispatch(dispatcher)
    hl.dispatch(hl.dsp.window.bring_to_top())
  end
end
b("ALT + TAB", "Next window (raised)", cycle_and_raise(hl.dsp.window.cycle_next()))
b("ALT + SHIFT + TAB", "Previous window (raised)", cycle_and_raise(hl.dsp.window.cycle_next({ next = false })))

b("SUPER + mouse:272", "Move window", hl.dsp.window.drag(), { mouse = true })
b("SUPER + mouse:273", "Resize window", hl.dsp.window.resize(), { mouse = true })

b("SUPER + minus", "Shrink width", hl.dsp.window.resize({ x = -100, y = 0, relative = true }), { repeating = true })
b("SUPER + equal", "Grow width", hl.dsp.window.resize({ x = 100, y = 0, relative = true }), { repeating = true })
b("SUPER + SHIFT + minus", "Shrink height", hl.dsp.window.resize({ x = 0, y = -100, relative = true }), { repeating = true })
b("SUPER + SHIFT + equal", "Grow height", hl.dsp.window.resize({ x = 0, y = 100, relative = true }), { repeating = true })

-- Workspaces -----------------------------------------------------------------
-- code:10..19 are the number-row keys 1..0 on every layout, including AZERTY
-- and Arabic, where the keysyms are not digits.
--
-- SUPER + SHIFT moves the window silently (the owner's layout): the window
-- goes, the view stays. Add ALT to follow it over.
--
-- These are Hyprland's global numbers. `haseen toggle monitor-workspaces on`
-- rebinds the same keys to the focused monitor's own 1..0
-- (monitor-workspaces.lua).
for ws = 1, 10 do
  local key = "code:" .. tostring(ws + 9)
  local name = tostring(ws)
  b("SUPER + " .. key, "Workspace " .. name, hl.dsp.focus({ workspace = name }))
  b("SUPER + SHIFT + " .. key, "Move window silently to workspace " .. name,
    hl.dsp.window.move({ workspace = name, follow = false }))
  b("SUPER + SHIFT + ALT + " .. key, "Move window to workspace " .. name,
    hl.dsp.window.move({ workspace = name }))
end

b("SUPER + TAB", "Next workspace", hl.dsp.focus({ workspace = "e+1" }))
b("SUPER + SHIFT + TAB", "Previous workspace", hl.dsp.focus({ workspace = "e-1" }))
b("SUPER + mouse_down", "Next workspace", hl.dsp.focus({ workspace = "e+1" }))
b("SUPER + mouse_up", "Previous workspace", hl.dsp.focus({ workspace = "e-1" }))

b("SUPER + S", "Scratchpad", hl.dsp.workspace.toggle_special("scratchpad"))
b("SUPER + ALT + S", "Move window to scratchpad", hl.dsp.window.move({ workspace = "special:scratchpad", follow = false }))
-- The console drops a terminal down from the top (qconsole.lua), which lends
-- it the dim and the slide while it shows. code:49 is the key left of 1 on
-- every layout, as the number row is above.
b("SUPER + code:49", "Console", haseen.console.toggle())
b("SUPER + SHIFT + code:49", "Move window to console", hl.dsp.window.move({ workspace = "special:console", follow = false }))

b("SUPER + SHIFT + ALT + LEFT", "Move workspace to left monitor", hl.dsp.workspace.move({ monitor = "l" }))
b("SUPER + SHIFT + ALT + RIGHT", "Move workspace to right monitor", hl.dsp.workspace.move({ monitor = "r" }))
-- Omarchy 4.5's window-to-monitor keys (f2bd3cef6). With no monitor that way
-- nothing happens, where the plain dispatcher shows Hyprland's error.
for _, d in ipairs({ { "LEFT", "l", "left" }, { "RIGHT", "r", "right" }, { "UP", "u", "up" }, { "DOWN", "d", "down" } }) do
  b("SUPER + SHIFT + CTRL + " .. d[1], "Move window to " .. d[3] .. " monitor", haseen.workspaces.move_window_to_monitor(d[2]))
end

-- Snap layer -------------------------------------------------------------------
-- Rectangle-style snapping on HYPER, which is CapsLock remapped to
-- SUPER+SHIFT+ALT+CTRL by keyd; the four-modifier chord works without keyd too.
-- A snap floats the window, sizes it to a fraction of the monitor's usable
-- area (the space a bar reserves is left out) and pushes it to an edge.
-- Pressing the same snap again puts the window back where it was.
--
-- All of it is Hyprland dispatchers from Lua: no helper process, no polling,
-- nothing to install.
local HYPER = "SUPER + SHIFT + ALT + CTRL + "

-- One record, not a table keyed by window: the restore you want is for the
-- window you are snapping right now, and a per-address table would outlive
-- every window in it. It lives on `haseen` because Hyprland re-runs this file
-- on reload, which would forget a local.
haseen.snap = haseen.snap or {}

-- usable_area(MONITOR) -> x, y, w, h in layout coordinates, whole pixels.
-- Monitor width and height are physical pixels and the reserved edges are
-- floats; everything a dispatcher takes is scaled and integral.
local function usable_area(mon)
  local reserved = mon.reserved or {}
  local left, top = reserved.left or 0, reserved.top or 0
  local scale = mon.scale
  if not scale or scale == 0 then
    scale = 1
  end
  -- Width and height are the panel's own pixels, before rotation: a quarter
  -- turn (the odd transforms) swaps them on screen, as in qconsole.lua's fit()
  -- (plan 190).
  local width, height = mon.width, mon.height
  if (mon.transform or 0) % 2 == 1 then
    width, height = height, width
  end
  return math.floor(mon.x + left),
    math.floor(mon.y + top),
    math.floor(width / scale - left - (reserved.right or 0)),
    math.floor(height / scale - top - (reserved.bottom or 0))
end

-- offset(ANCHOR, SLACK) -> how far from the left or top edge to start.
local function offset(anchor, slack)
  if anchor == "r" or anchor == "d" then
    return slack
  elseif anchor == "c" then
    return math.floor(slack / 2)
  end
  return 0
end

-- snap(MODE, WIDTH%, HEIGHT%, XANCHOR l|c|r, YANCHOR u|c|d) -> the bind action.
local function snap(mode, wpct, hpct, xanchor, yanchor)
  return function()
    local win = hl.get_active_window()
    if not win then
      return
    end
    local was = haseen.snap
    if was.address == win.address and was.mode == mode then
      -- The same snap twice: undo it.
      if was.floating then
        hl.dispatch(hl.dsp.window.resize({ x = was.w, y = was.h, exact = true }))
        hl.dispatch(hl.dsp.window.move({ x = was.x, y = was.y, exact = true }))
      else
        hl.dispatch(hl.dsp.window.float({ action = "off" }))
      end
      haseen.snap = {}
      return
    end
    local mon = win.monitor or hl.get_active_monitor()
    if not mon then
      return
    end
    if was.address == win.address then
      -- A different snap on the same window: keep the geometry it started
      -- from, so a later repeat still restores that and not this snap.
      was.mode = mode
    else
      haseen.snap = {
        address = win.address,
        mode = mode,
        floating = win.floating,
        x = win.at.x,
        y = win.at.y,
        w = win.size.x,
        h = win.size.y,
      }
    end
    local ux, uy, uw, uh = usable_area(mon)
    local w = math.floor(uw * wpct / 100)
    local h = math.floor(uh * hpct / 100)
    if not win.floating then
      hl.dispatch(hl.dsp.window.float({ action = "on" }))
    end
    hl.dispatch(hl.dsp.window.resize({ x = w, y = h, exact = true }))
    hl.dispatch(hl.dsp.window.move({
      x = ux + offset(xanchor, uw - w),
      y = uy + offset(yanchor, uh - h),
      exact = true,
    }))
  end
end

b(HYPER .. "H", "Snap left", snap("left", 50, 100, "l", "u"))
b(HYPER .. "L", "Snap right", snap("right", 50, 100, "r", "u"))
b(HYPER .. "K", "Snap top", snap("top", 100, 50, "l", "u"))
b(HYPER .. "J", "Snap bottom", snap("bottom", 100, 50, "l", "d"))
-- The bracket and quote keys sit where the corners are on the keyboard.
b(HYPER .. "BRACKETLEFT", "Snap top-left", snap("tl", 50, 50, "l", "u"))
b(HYPER .. "BRACKETRIGHT", "Snap top-right", snap("tr", 50, 50, "r", "u"))
b(HYPER .. "APOSTROPHE", "Snap bottom-left", snap("bl", 50, 50, "l", "d"))
b(HYPER .. "BACKSLASH", "Snap bottom-right", snap("br", 50, 50, "r", "d"))
b(HYPER .. "G", "Snap 80% centered", snap("big", 80, 80, "c", "c"))
-- F and M both maximize: the owner reaches for either.
b(HYPER .. "F", "Snap maximize", snap("max", 100, 100, "l", "u"))
b(HYPER .. "M", "Snap maximize", snap("max", 100, 100, "l", "u"))
