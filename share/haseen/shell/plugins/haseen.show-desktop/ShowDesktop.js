.pragma library

// The pure logic of haseen.show-desktop (plan 304), kept out of the QML so
// tests/test-show-desktop.sh runs it under Qt's own JS engine.
//
// Showing the desktop moves the monitor to an empty named workspace of its
// own; it never moves a window. Moving windows out to a special workspace
// and back (what the third-party hot-corners plugin does) makes the tiling
// layout insert them again, in a new order and new sizes. Leaving the
// workspace alone keeps every window's place, size, float and group.

const CORNERS = ["bottom-left", "bottom-right", "top-left", "top-right", "off"];

function intIn(value, fallback, low, high) {
    if (typeof value === "boolean" || value === null || value === undefined || value === "")
        return fallback;
    const n = Number(value);
    if (!Number.isFinite(n))
        return fallback;
    return Math.min(high, Math.max(low, Math.round(n)));
}

// The settings with their defaults, clamped (manifest.json).
function config(settings) {
    const s = settings || {};
    return {
        corner: CORNERS.indexOf(s.corner) >= 0 ? s.corner : "bottom-left",
        dwell: intIn(s.dwell, 150, 0, 1000),
        size: intIn(s.size, 4, 1, 32),
        indicator: s.indicator !== false
    };
}

// Which sides a corner window anchors to; all false for "off".
function anchors(corner) {
    const c = String(corner || "");
    const on = c !== "off" && CORNERS.indexOf(c) >= 0;
    return {
        left: on && c.endsWith("-left"),
        right: on && c.endsWith("-right"),
        top: on && c.startsWith("top-"),
        bottom: on && c.startsWith("bottom-")
    };
}

// The empty workspace a monitor shows the desktop on. One per monitor, so
// two monitors never share it; Hyprland drops it once it is left empty.
function desktopName(monitorName) {
    return "haseen-desktop-" + String(monitorName || "").replace(/[^A-Za-z0-9._-]/g, "_");
}

function isDesktop(workspaceName, monitorName) {
    return String(workspaceName || "") !== "" && String(workspaceName) === desktopName(monitorName);
}

// Why the corner must stay quiet now, or "": the lock, the game context, a
// fullscreen window on that monitor, a held mouse button (a drag into the
// corner is not a push).
function suppressed(state) {
    const s = state || {};
    if (s.locked === true)
        return "locked";
    if (s.context === "game")
        return "game";
    if (s.fullscreen === true)
        return "fullscreen";
    if (Number(s.buttons) > 0)
        return "dragging";
    return "";
}

// What a push does on one monitor. state: { monitor, active: { id, name },
// windows (on the active workspace), saved: { id, name } or null }.
// -> { action: "hide", from: { id, name } } | { action: "show", to: { id,
// name } } | { action: "none", reason }.
function decide(state) {
    const s = state || {};
    const active = s.active || {};
    if (!s.monitor)
        return { action: "none", reason: "no monitor" };
    if (isDesktop(active.name, s.monitor)) {
        const to = s.saved || null;
        if (!to || !(Number(to.id) > 0 || String(to.name || "") !== ""))
            return { action: "none", reason: "nothing to bring back" };
        return { action: "show", to: { id: Number(to.id) || 0, name: String(to.name || "") } };
    }
    if (String(active.name || "").startsWith("special:"))
        return { action: "none", reason: "special workspace" };
    if (!(Number(s.windows) > 0))
        return { action: "none", reason: "already empty" };
    return { action: "hide", from: { id: Number(active.id) || 0, name: String(active.name || "") } };
}

// A workspace as Hyprland's selector: its number when it has one (a
// numbered workspace always comes back by number, even emptied), else its
// name. "" when it is neither.
function selector(ws) {
    const w = ws || {};
    const id = Number(w.id);
    if (Number.isInteger(id) && id > 0)
        return String(id);
    const name = String(w.name || "");
    if (name === "" || /["\\\n]/.test(name))
        return "";
    return "name:" + name;
}

function focusCommand(ws, usingLua) {
    const sel = selector(ws);
    if (sel === "")
        return "";
    return usingLua ? "hl.dsp.focus({ workspace = \"" + sel + "\" })" : "workspace " + sel;
}

// Hyprland's address of a window, as Quickshell or hyprctl gives it.
function address(value) {
    const a = String(value || "").toLowerCase();
    const hex = a.startsWith("0x") ? a.slice(2) : a;
    return /^[0-9a-f]+$/.test(hex) ? "0x" + hex : "";
}

// Move one window, silently, to a workspace: a window opened while the
// desktop showed goes back with the rest rather than stay on the desktop.
function moveCommand(addr, ws, usingLua) {
    const a = address(addr);
    const sel = selector(ws);
    if (a === "" || sel === "")
        return "";
    return usingLua
        ? "hl.dsp.window.move({ workspace = \"" + sel + "\", follow = false, window = \"address:" + a + "\" })"
        : "movetoworkspacesilent " + sel + ",address:" + a;
}
