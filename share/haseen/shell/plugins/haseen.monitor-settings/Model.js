// Model.js: pure logic for the haseen.monitor-settings panel (plan 098). No
// QML types here, so tests/test-monitor-settings.sh runs it under the real Qt
// JS engine.
//
// Adapted from juliusmork-sys's Omarchy Monitor Settings Extender, Model.js
// and Panel.qml (MIT, Copyright (c) 2026 Julius Getz Mørk): the clean-scale
// rule and friendly EDID names. haseen changes: the monitors come from
// `haseen hardware monitor list`, and scales are a fixed list filtered
// through the clean-scale rule.
//
// Plan 212: the resolutions, refresh rates, the specs line, the layout map's
// drop (against a side of another monitor, its start, center or end within
// the snap) and its placing to one side are adapted from Omarchy 4.6's
// display panel, shell/plugins/panels/monitor/Model.js@v4.6.0-rc2 (MIT,
// Copyright (c) David Heinemeier Hansson), 5K2K label (6169f05c8, PR 20026)
// included. They replace the extender's edge snap and overlap push-out.

// Interface strings stay English here and are translated where QML shows
// them (I18n.tr); N_ marks them for tools/i18n.py (plan 109).
function N_(text) { return text; }

// The scales offered; each is snapped to one Hyprland accepts for the mode.
const SCALES = [1, 1.25, 1.5, 1.6, 1.75, 2, 2.5, 3];

// Physical cursor sizes offered; the panel divides by the focused monitor's
// scale before it asks for one (hyprctl setcursor takes logical pixels).
const CURSOR_SIZES = [20, 24, 32, 40, 48, 64];

const ROTATIONS = [
    { value: 0, label: "0°" },
    { value: 1, label: "90°" },
    { value: 2, label: "180°" },
    { value: 3, label: "270°" }
];

function gcd(a, b) {
    while (b) {
        const r = a % b;
        a = b;
        b = r;
    }
    return a;
}

function normalizeScale(scale) {
    const n = parseFloat(String(scale === undefined || scale === null ? "" : scale));
    return isFinite(n) ? Math.round(n * 100) / 100 : 0;
}

// cleanScale(scale, width, height): the nearest scale at or above `scale`
// that divides the mode into whole logical pixels (Hyprland rejects others),
// on a 1/120 grid, as Omarchy's monitor scaling script does.
function cleanScale(scale, width, height) {
    const s = Number(scale), w = Number(width), h = Number(height);
    if (!(s > 0) || !(w > 0) || !(h > 0))
        return 0;
    const divisor = gcd(Math.round(w * 120), Math.round(h * 120));
    let units = Math.round(s * 120);
    if (units > divisor)
        units = divisor;
    while (divisor % units !== 0)
        units++;
    return normalizeScale(units / 120);
}

// scalesFor(width, height): SCALES snapped to the mode, each once, in order.
function scalesFor(width, height) {
    const out = [];
    for (const s of SCALES) {
        const c = cleanScale(s, width, height);
        if (c > 0 && out.indexOf(c) < 0)
            out.push(c);
    }
    return out;
}

function isInternal(name) {
    return /^(eDP|LVDS|DSI)-/i.test(String(name || ""));
}

function looksLikeRawCode(text) {
    const t = String(text || "").trim();
    return t === "" || /^0x[0-9a-f]+$/i.test(t);
}

function cleanVendor(make) {
    return String(make || "")
        .replace(/\b(Electric Company|Electronics Co\.?,?\s*Ltd\.?|Technology Co\.?,?\s*Ltd\.?|Corporation|Incorporated|Inc\.?|Corp\.?|Co\.?,?\s*Ltd\.?)\b/gi, "")
        .replace(/\s+/g, " ")
        .trim();
}

// label(monitor): "Samsung LC34G55T", "Built-in display", else the
// description, else the connector. Laptop panels' EDID model is a part
// number ("0x07DB"), never worth showing.
function label(m) {
    if (!m)
        return "";
    const name = String(m.name || "");
    if (isInternal(name))
        return N_("Built-in display");
    const make = cleanVendor(m.make);
    const model = String(m.model || "").trim();
    if (!looksLikeRawCode(model))
        return make && make.toLowerCase() !== model.toLowerCase() ? make + " " + model : model;
    const description = String(m.description || "").trim();
    return description || name || N_("Unknown display");
}

function num(v, fallback) {
    const n = Number(v);
    return isFinite(n) ? n : fallback;
}

// parseList(text): the JSON of `haseen hardware monitor list` as
// { monitors: [...], mirror, laptopOff, cursorSize }, or an empty state.
function parseList(text) {
    let data = null;
    try {
        data = JSON.parse(String(text || ""));
    } catch (e) {
        data = null;
    }
    const empty = { monitors: [], mirror: false, laptopOff: false, cursorSize: 24 };
    if (!data || typeof data !== "object" || !Array.isArray(data.monitors))
        return empty;
    const monitors = [];
    for (const m of data.monitors) {
        if (!m || typeof m.name !== "string" || !/^[A-Za-z0-9._-]+$/.test(m.name))
            continue;
        monitors.push({
            name: m.name,
            label: label(m),
            internal: isInternal(m.name),
            x: Math.round(num(m.x, 0)),
            y: Math.round(num(m.y, 0)),
            width: Math.round(num(m.width, 0)),
            height: Math.round(num(m.height, 0)),
            identity: typeof m.identity === "string" && m.identity !== "" ? m.identity : m.name,
            refreshRate: num(m.refreshRate, 0),
            physicalWidth: num(m.physicalWidth, 0),
            physicalHeight: num(m.physicalHeight, 0),
            mirrorOf: typeof m.mirrorOf === "string" ? m.mirrorOf : "none",
            scale: num(m.scale, 1) > 0 ? num(m.scale, 1) : 1,
            transform: Math.round(num(m.transform, 0)) & 7,
            disabled: m.disabled === true,
            focused: m.focused === true,
            modes: Array.isArray(m.availableModes) ? m.availableModes.map(String) : [],
            userRule: m.userRule === true
        });
    }
    return {
        monitors: monitors,
        mirror: data.mirror === true,
        laptopOff: data.laptopOff === true,
        cursorSize: num(data.cursorSize, 24) > 0 ? Math.round(num(data.cursorSize, 24)) : 24
    };
}

// The obvious resolutions for a monitor, smallest first so the row reads
// like a slider: its native one, then the smaller modes with the same shape
// down to 1080p, so nothing comes out stretched, at most a handful. The
// current resolution always shows, so the row can mark it.
const RESOLUTION_LIMIT = 5;
const RESOLUTION_MIN_HEIGHT = 1080;

function resolutionOptions(modes, width, height) {
    const sizes = {};
    for (const mode of modes || []) {
        const m = /^(\d+)x(\d+)@/.exec(String(mode));
        if (!m)
            continue;
        const w = Number(m[1]), h = Number(m[2]);
        if (w > 0 && h > 0)
            sizes[w + "x" + h] = { w: w, h: h };
    }
    const all = Object.keys(sizes).map(k => sizes[k]);
    if (all.length === 0)
        return [];
    all.sort((a, b) => b.w * b.h - a.w * a.h || b.w - a.w);
    const aspect = all[0].w / all[0].h;
    const options = all.filter(s => s.h >= RESOLUTION_MIN_HEIGHT && Math.abs(s.w / s.h - aspect) < 0.01)
        .slice(0, RESOLUTION_LIMIT).map(s => s.w + "x" + s.h);
    const current = Number(width) + "x" + Number(height);
    if (sizes[current] && options.indexOf(current) < 0) {
        options.push(current);
        options.sort((a, b) => sizes[b].w * sizes[b].h - sizes[a].w * sizes[a].h);
    }
    return options.reverse();
}

// A short label: the names people know (4K, 5K2K, 1440p), else the height.
function resolutionLabel(resolution) {
    const m = /^(\d+)x(\d+)$/.exec(String(resolution));
    if (!m)
        return String(resolution);
    const w = Number(m[1]), h = Number(m[2]);
    if (h >= 4320)
        return "8K";
    if (w >= 6000)
        return "6K";
    if (w >= 5120 && h >= 2880)
        return "5K";
    if (w >= 5120 && h >= 2160)
        return "5K2K";
    if (w >= 3840 && h >= 2160)
        return "4K";
    return h + "p";
}

// The refresh rates at the current resolution, slowest first: one per whole
// rate, since a 59.94 and a 60 are the same choice, keeping the exact rate
// the mode lists, from 60 Hz up. Offered only when one is faster than 60 Hz.
const REFRESH_MIN = 59.5;

function refreshOptions(modes, width, height) {
    const prefix = Number(width) + "x" + Number(height) + "@";
    const rates = {};
    for (const mode of modes || []) {
        const text = String(mode);
        if (text.indexOf(prefix) !== 0)
            continue;
        const rate = parseFloat(text.slice(prefix.length));
        if (!(rate >= REFRESH_MIN))
            continue;
        const whole = Math.round(rate);
        if (!rates[whole] || rate > rates[whole])
            rates[whole] = rate;
    }
    const wholes = Object.keys(rates).map(Number).sort((a, b) => a - b);
    if (wholes.length < 2 || wholes[wholes.length - 1] <= 60)
        return [];
    return wholes.map(w => ({ label: w + " Hz", rate: Math.round(rates[w] * 100) / 100 }));
}

function formatHz(rate) {
    const n = Math.round(Number(rate) * 100) / 100;
    if (!isFinite(n))
        return "";
    return (Number.isInteger(n) ? String(n) : n.toFixed(2)) + " Hz";
}

// nearest(values, current): hyprctl reports 164.99899 for a 165.00 mode.
function nearest(values, current) {
    let best = NaN, dist = Infinity;
    for (const v of values || []) {
        const d = Math.abs(v - Number(current));
        if (d < dist) {
            dist = d;
            best = v;
        }
    }
    return best;
}

// modeArg(monitor, rate): the --mode value for this resolution at `rate`.
function modeArg(m, rate) {
    return m.width + "x" + m.height + "@" + (Math.round(Number(rate) * 100) / 100);
}

// What the monitor is: "1920×1200 · 60 Hz · 161 ppi". The density comes from
// the physical size its EDID reports, and is left out when that size can't
// be trusted: none (projectors, VMs), a shape that doesn't match the mode's,
// or a TV's made-up figure (outside 50-600 ppi).
function pixelDensity(width, height, physicalWidth, physicalHeight) {
    if (!(width > 0 && height > 0 && physicalWidth > 0 && physicalHeight > 0))
        return 0;
    const across = width / (physicalWidth / 25.4), down = height / (physicalHeight / 25.4);
    if (Math.abs(across - down) / Math.max(across, down) > 0.1)
        return 0;
    const ppi = Math.round((across + down) / 2);
    return ppi >= 50 && ppi <= 600 ? ppi : 0;
}

function specs(m) {
    if (!m)
        return "";
    const parts = [];
    if (m.width > 0 && m.height > 0)
        parts.push(m.width + "×" + m.height);
    const hz = Math.round(Number(m.refreshRate));
    if (hz > 0)
        parts.push(hz + " Hz");
    const ppi = pixelDensity(m.width, m.height, m.physicalWidth, m.physicalHeight);
    if (ppi > 0)
        parts.push(ppi + " ppi");
    return parts.join(" · ");
}

// ---- The layout map ----
// Rects are { name, x, y, w, h } in Hyprland's layout space: logical pixels,
// after each monitor's scale, as `haseen hardware monitor` reckons them.

// A monitor's footprint: its mode over its scale, on its side when turned a
// quarter.
function logicalRect(m) {
    const s = Number(m.scale) > 0 ? Number(m.scale) : 1;
    let w = Math.round(Number(m.width) / s), h = Math.round(Number(m.height) / s);
    if ((Number(m.transform) & 1) === 1) {
        const t = w;
        w = h;
        h = t;
    }
    return { name: String(m.name), x: Number(m.x) || 0, y: Number(m.y) || 0, w: w, h: h };
}

// rects(monitors): the monitors that are on and show their own picture.
function rects(monitors) {
    const out = [];
    for (const m of monitors || [])
        if (!m.disabled && (m.mirrorOf || "none") === "none")
            out.push(logicalRect(m));
    return out;
}

// A plain copy: an array handed through a QML property is no longer one the
// array methods accept.
function copyRects(list) {
    const out = [];
    for (let i = 0; list && i < list.length; i++)
        out.push({ name: list[i].name, x: list[i].x, y: list[i].y, w: list[i].w, h: list[i].h });
    return out;
}

// Touching edges do not overlap, so a flush layout is never a collision.
function overlaps(a, b) {
    return a.x < b.x + b.w && b.x < a.x + a.w && a.y < b.y + b.h && b.y < a.y + a.h;
}

// bounds(rects): the box around them all, for the map's scale.
function bounds(list) {
    if (!list || list.length === 0)
        return { x: 0, y: 0, w: 1, h: 1, right: 1, bottom: 1 };
    let x0 = Infinity, y0 = Infinity, x1 = -Infinity, y1 = -Infinity;
    for (const r of list) {
        x0 = Math.min(x0, r.x);
        y0 = Math.min(y0, r.y);
        x1 = Math.max(x1, r.x + r.w);
        y1 = Math.max(y1, r.y + r.h);
    }
    return { x: x0, y: y0, w: Math.max(1, x1 - x0), h: Math.max(1, y1 - y0), right: x1, bottom: y1 };
}

// Shift the layout so it starts at 0x0, as Hyprland's own does.
function normalizeLayout(list) {
    const b = bounds(list);
    return list.map(r => ({ name: r.name, x: r.x - b.x, y: r.y - b.y, w: r.w, h: r.h }));
}

// Along an edge shared with another monitor: keep at least a pixel of it
// shared, and take the other's start, center or end when within `snap`.
function alignAlong(pos, size, start, length, snap) {
    const aligned = Math.round(Math.max(start - size + 1, Math.min(start + length - 1, pos)));
    const targets = [start, start + (length - size) / 2, start + length - size];
    let best = aligned, bestDistance = snap;
    for (const t of targets) {
        const d = Math.abs(aligned - t);
        if (d <= bestDistance) {
            best = Math.round(t);
            bestDistance = d;
        }
    }
    return best;
}

// dropDisplay(rects, name, x, y, snap): where `name` dropped with its corner
// at x, y lands: against a side of one of the others, at the spot nearest the
// drop that overlaps nothing. The whole layout, normalized, or null when
// nothing fits or there is nothing to place it against.
function dropDisplay(list, name, x, y, snap) {
    const all = copyRects(list);
    const moving = all.find(r => r.name === name);
    const others = all.filter(r => r.name !== name);
    if (!moving || others.length === 0)
        return null;
    let best = null, bestDistance = Infinity;
    for (const o of others) {
        const alongY = alignAlong(y, moving.h, o.y, o.h, snap);
        const alongX = alignAlong(x, moving.w, o.x, o.w, snap);
        const candidates = [
            { x: o.x - moving.w, y: alongY },
            { x: o.x + o.w, y: alongY },
            { x: alongX, y: o.y - moving.h },
            { x: alongX, y: o.y + o.h }
        ];
        for (const c of candidates) {
            const placed = { name: name, x: c.x, y: c.y, w: moving.w, h: moving.h };
            if (others.some(r => overlaps(placed, r)))
                continue;
            const d = Math.hypot(placed.x - x, placed.y - y);
            if (d < bestDistance) {
                best = placed;
                bestDistance = d;
            }
        }
    }
    if (!best)
        return null;
    return normalizeLayout(all.map(r => r.name === name ? best : r));
}

// placeDisplay(rects, name, side): `name` to one side ("left", "right",
// "above", "below") of all the others, centered along it.
function placeDisplay(list, name, side) {
    const all = copyRects(list);
    const moving = all.find(r => r.name === name);
    const others = all.filter(r => r.name !== name);
    if (!moving || others.length === 0)
        return null;
    const b = bounds(others);
    const cx = Math.round(b.x + (b.w - moving.w) / 2), cy = Math.round(b.y + (b.h - moving.h) / 2);
    const p = side === "left" ? { x: b.x - moving.w, y: cy }
        : side === "right" ? { x: b.right, y: cy }
        : side === "above" ? { x: cx, y: b.y - moving.h }
        : { x: cx, y: b.bottom };
    return dropDisplay(all, name, p.x, p.y, Infinity);
}

// sameLayout(a, b): every monitor in the same place.
function sameLayout(a, b) {
    if (!a || !b || a.length !== b.length)
        return false;
    for (const r of a) {
        const m = b.find(v => v.name === r.name);
        if (!m || m.x !== r.x || m.y !== r.y)
            return false;
    }
    return true;
}

// layoutArgs(rects): the `haseen hardware monitor layout` arguments.
function layoutArgs(list) {
    return (list || []).map(r => r.name + "=" + Math.round(r.x) + "x" + Math.round(r.y));
}

// ---- Brightness ----
// parseBrightness(text): `haseen brightness list` lines (ID KIND PERCENT …,
// tab-separated) as { id, kind, percent } for backlights and DDC monitors.
function parseBrightness(text) {
    const out = [];
    for (const line of String(text || "").split("\n")) {
        const f = line.split("\t");
        if (f.length < 3 || (f[1] !== "backlight" && f[1] !== "ddc") || !/^[0-9]+$/.test(f[2]))
            continue;
        out.push({ id: f[0], kind: f[1], percent: Math.min(100, parseInt(f[2], 10)) });
    }
    return out;
}

// brightnessFor(monitor, devices): the built-in panel's is the first
// backlight; an external monitor's is the DDC one on its connector.
function brightnessFor(m, devices) {
    if (!m)
        return null;
    for (const d of devices || [])
        if (m.internal ? d.kind === "backlight" : d.id === "ddc:" + m.name)
            return d;
    return null;
}

// cursorLogical(physical, scale): the logical size that draws `physical`
// pixels on a monitor at `scale`.
function cursorLogical(physical, scale) {
    return Math.max(8, Math.round(Number(physical) / (Number(scale) > 0 ? Number(scale) : 1)));
}

// cursorPhysical(logical, scale, options): the option that `logical` came
// from, so the pill that was picked stays lit after the round trip.
function cursorPhysical(logical, scale, options) {
    return nearest(options || CURSOR_SIZES, Number(logical) * (Number(scale) > 0 ? Number(scale) : 1));
}

// The keyboard cursor (plan 245), after Omarchy's display panel
// (shell/plugins/panels/monitor/Panel.qml@v4.6.0-rc2, visibleSections,
// landingSection, moveCursor, clampCursor). Every row is one stop: Up/Down
// go row to row, a row of pills is walked with Left/Right, a slider (the
// brightness) has no pills and index -1.

// cursorRows(candidates): the rows the cursor can stop on, top to bottom.
// Each candidate is { id, visible, values, current }, values null for a
// slider; a row lands on its current value, else its first.
function cursorRows(candidates) {
    return candidates.filter(c => c.visible).map(c => {
        const values = c.values || [];
        return {
            id: c.id,
            values: values,
            current: c.current,
            count: values.length,
            first: c.values ? Math.max(0, values.indexOf(c.current)) : -1
        };
    });
}

function cursorAt(row) {
    return { id: row.id, index: row.first };
}

// cursorLanding(rows): where the first key shows the cursor: the brightness,
// else the scale, else the first row; null with no rows.
function cursorLanding(rows) {
    for (const id of ["brightness", "scale"]) {
        const row = rows.find(r => r.id === id);
        if (row)
            return cursorAt(row);
    }
    return rows.length > 0 ? cursorAt(rows[0]) : null;
}

// cursorMove(rows, id, delta): the row above (-1) or below (+1) row `id`,
// on its current value; the ends hold. A row that went away starts over at
// the top.
function cursorMove(rows, id, delta) {
    const i = rows.findIndex(r => r.id === id);
    if (i < 0)
        return rows.length > 0 ? cursorAt(rows[0]) : null;
    return cursorAt(rows[Math.max(0, Math.min(rows.length - 1, i + delta))]);
}

// cursorClamp(rows, id, index): the cursor kept inside the rows after they
// changed: a row that went away starts over at the top, an index past a
// row's pills goes back to its current value.
function cursorClamp(rows, id, index) {
    const row = rows.find(r => r.id === id);
    if (!row)
        return rows.length > 0 ? cursorAt(rows[0]) : null;
    if (row.count === 0)
        return { id: id, index: -1 };
    return index >= 0 && index < row.count ? { id: id, index: index } : cursorAt(row);
}
