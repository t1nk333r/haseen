.pragma library

// haseen.gestures: the action catalogue and the axis helpers, free of QML.
//
// Adapted from omagesture's Model.js (github.com/heroesofcode/omagesture,
// MIT, Copyright (c) 2026 Pedro Henrique). Upstream repeats its defaults here
// because its host hands a new widget an empty settings object; haseen's host
// merges the manifest defaults into `settings` (architecture 5.2), and
// `haseen gestures apply` reads the same manifest, so they live there only.
//
// The values are the tokens `haseen gestures apply` accepts (lib/gestures.sh
// GESTURES_JQ_VALID); the labels are what a person reads.

// Interface strings stay English here and are translated where QML shows
// them (I18n.tr); N_ marks them for tools/i18n.py (plan 109).
function N_(text) { return text; }

// %1..%9 filled from the further arguments: the English stand-in for
// I18n.tr, which the panel passes to summary() for its language.
function fill(text) {
    var args = Array.prototype.slice.call(arguments, 1);
    return String(text).replace(/%([1-9])/g, function (whole, digit) {
        var value = args[Number(digit) - 1];
        return value === undefined || value === null ? whole : String(value);
    });
}

var ACTIONS = [
    { value: "none", label: N_("Nothing") },
    { value: "workspace", label: N_("Switch workspace") },
    { value: "special", label: N_("Scratchpad") },
    { value: "fullscreen", label: N_("Fullscreen") },
    { value: "maximize", label: N_("Maximize") },
    { value: "float", label: N_("Float / tile") },
    { value: "move_window", label: N_("Move window") },
    { value: "resize_window", label: N_("Resize window") },
    { value: "close_window", label: N_("Close window") },
    { value: "zoom", label: N_("Zoom screen") },
    // Upstream's "Omarchy menu"; haseen's command menu is the same role.
    { value: "menu", label: N_("Command menu") },
    // Omarchy 4.6's gestures (plan 215): the SUPER + GRAVE console, and the
    // window taken along to the previous or next workspace by the direction.
    { value: "console", label: N_("Console") },
    { value: "send_window", label: N_("Window to next workspace") }
];

// Omarchy 4.6's default gestures in haseen's actions, the defaultGestures
// setting (`haseen toggle default-gestures`). The same table as
// GESTURES_OMARCHY46 in lib/gestures.sh, which renders it; test-gestures.sh
// checks they agree.
var OMARCHY_46 = {
    g3Left: "workspace",
    g3Right: "workspace",
    g3Up: "console",
    g3Down: "menu",
    g4Left: "send_window",
    g4Right: "send_window",
    g4Down: "fullscreen"
};

// The mapping the renderer writes: `settings` (the manifest defaults merged
// with shell.json) with, while defaultGestures is on, OMARCHY_46 in every
// gesture slot `own` (shell.json's settings alone) does not set. A slot the
// user set keeps it; the other slots are free. The renderer also leaves the
// set out while ~/.config/hypr registers gestures of its own, which the panel
// cannot see.
function effective(settings, own) {
    if (settings.defaultGestures !== true)
        return settings;
    var mine = own && typeof own === "object" ? own : {};
    var out = {};
    for (var k in settings) {
        if (/^g[234]/.test(k) && !Object.prototype.hasOwnProperty.call(mine, k))
            out[k] = OMARCHY_46[k] !== undefined ? OMARCHY_46[k] : "none";
        else
            out[k] = settings[k];
    }
    return out;
}

var CLICK_METHODS = [
    { value: "clickfinger", label: N_("Two fingers = right click") },
    { value: "buttonareas", label: N_("Bottom-right = right click") }
];

var DRAG_MODES = [
    { value: "off", label: N_("Off") },
    { value: "threefinger", label: N_("Three fingers") },
    { value: "fourfinger", label: N_("Four fingers") }
];

var SWIPE_RANGES = [
    { value: "numbered", label: N_("Every workspace") },
    { value: "existing", label: N_("Only open ones") }
];

// Upstream's "Paste selection" ran `wl-paste --primary` from a bind, which
// prints the selection to nowhere; it is not offered.
var MIDDLE_BUTTONS = [
    { value: "none", label: N_("Nothing") },
    { value: "move", label: N_("Hold & drag to move") },
    { value: "resize", label: N_("Hold & drag to resize") },
    { value: "screenshot", label: N_("Screenshot region") }
];

// An axis is the pair of directions the panel edits as one control: the
// combined Hyprland direction shadows its halves and is the only form that
// follows the fingers continuously.
var AXES = {
    horizontal: ["Left", "Right"],
    vertical: ["Up", "Down"],
    pinch: ["PinchIn", "PinchOut"]
};

function key(fingers, direction) {
    return "g" + fingers + direction;
}

// The action on an axis, or "" when its two halves differ (set per direction
// in shell.json); the control then says so instead of showing one half.
function axisValue(settings, fingers, axis) {
    var a = settings[key(fingers, AXES[axis][0])];
    var b = settings[key(fingers, AXES[axis][1])];
    return a === b ? String(a) : "";
}

function axisPatch(fingers, axis, value) {
    var patch = {};
    patch[key(fingers, AXES[axis][0])] = value;
    patch[key(fingers, AXES[axis][1])] = value;
    return patch;
}

function mapped(settings, fingers) {
    for (var axis in AXES)
        for (var i = 0; i < 2; i++) {
            var v = settings[key(fingers, AXES[axis][i])];
            if (v !== undefined && v !== "none")
                return true;
        }
    return false;
}

// A multi-finger drag and a swipe of the same finger count cannot coexist;
// the renderer drops the drag, and the panel says why.
function dragShadowed(settings) {
    if (settings.enabled === false)
        return false;
    if (settings.drag === "threefinger")
        return mapped(settings, 3);
    if (settings.drag === "fourfinger")
        return mapped(settings, 4);
    return false;
}

function workspaceSwipeMapped(settings) {
    if (settings.enabled === false)
        return false;
    for (var f = 2; f <= 4; f++)
        for (var axis in AXES)
            for (var i = 0; i < 2; i++)
                if (settings[key(f, AXES[axis][i])] === "workspace")
                    return true;
    return false;
}

function labelFor(options, value) {
    for (var i = 0; i < options.length; i++)
        if (options[i].value === value)
            return options[i].label;
    return "";
}

// One line for the panel header: what the swipes do, or that they are off.
// tr: I18n.tr for the interface's language; English without it.
function summary(settings, tr) {
    var t = typeof tr === "function" ? tr : fill;
    if (settings.enabled === false)
        return t(N_("Gestures off"));
    var parts = [];
    for (var f = 3; f <= 4; f++) {
        var h = axisValue(settings, f, "horizontal");
        if (h !== "" && h !== "none")
            parts.push(t(N_("%1 fingers: %2"), f, t(labelFor(ACTIONS, h)).toLowerCase()));
    }
    return parts.length > 0 ? parts.join(" · ") : t(N_("No swipes mapped"));
}

function applyCommand(cli, patch) {
    return [cli, "gestures", "apply", "--set", JSON.stringify(patch)];
}
