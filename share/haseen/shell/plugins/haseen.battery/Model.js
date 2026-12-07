// Model.js: pure formatting for the haseen.battery widget and panel
// (plan 076). Devices are UPowerDevice-shaped objects; no QML types here, so
// tests/test-battery.sh runs it under the real Qt JS engine.

// Interface strings stay English here and are translated where QML shows
// them (I18n.tr); N_ marks them for tools/i18n.py (plan 109).
function N_(text) { return text; }

// %1..%9 filled from the further arguments: the English stand-in for
// I18n.tr. The formatters that build a sentence take an optional `tr`, so
// the tests get English and the panel passes I18n.tr for its language.
function fill(text, ...args) {
    return String(text).replace(/%([1-9])/g, (whole, digit) => {
        const value = args[Number(digit) - 1];
        return value === undefined || value === null ? whole : String(value);
    });
}

// The translator to use: `tr` when the caller passed one (a map() index is
// not one), else English.
function translator(tr) {
    return typeof tr === "function" ? tr : fill;
}

// Battery glyphs (Nerd Font, Material Design): empty to full in tenths; while
// charging, Omarchy's ten charging glyphs, one per tenth, and the full one
// once UPower says fully charged (shell/plugins/panels/power/Model.js:71-84,
// v4.6.0-rc2; MIT, Copyright (c) David Heinemeier Hansson; plan 220).
const LEVEL_GLYPHS = ["\u{F008E}", "\u{F007A}", "\u{F007B}", "\u{F007C}", "\u{F007D}", "\u{F007E}", "\u{F007F}", "\u{F0080}", "\u{F0081}", "\u{F0082}", "\u{F0079}"];
const CHARGING_GLYPHS = ["\u{F089C}", "\u{F0086}", "\u{F0087}", "\u{F0088}", "\u{F089D}", "\u{F0089}", "\u{F089E}", "\u{F008A}", "\u{F008B}", "\u{F0085}"];
const FULL_GLYPH = "\u{F0085}";

function glyph(percent, charging, full) {
    const p = Number(percent) || 0;
    if (charging && full === true)
        return FULL_GLYPH;
    if (charging)
        return CHARGING_GLYPHS[Math.max(0, Math.min(9, Math.floor(p / 10)))];
    return LEVEL_GLYPHS[Math.max(0, Math.min(10, Math.round(p / 10)))];
}

// UPowerDeviceState (Quickshell 0.3.1) by number.
function stateKey(state) {
    return ["unknown", "charging", "discharging", "empty", "full", "pending-charge", "pending-discharge"][state] || "unknown";
}

function isCharging(state) {
    const k = stateKey(state);
    return k === "charging" || k === "full" || k === "pending-charge";
}

// holding: haseen-battery-status says the charge limit keeps the plugged-in
// battery from charging; window: its "75-80%".
function stateLabel(state, holding, window, tr) {
    const t = translator(tr);
    if (holding)
        return window ? t(N_("Plugged in, holding at %1"), window) : t(N_("Plugged in, not charging"));
    return t({
        "charging": N_("Charging"),
        "discharging": N_("On battery"),
        "empty": N_("Empty"),
        "full": N_("Fully charged"),
        "pending-charge": N_("Plugged in, not charging"),
        "pending-discharge": N_("On battery"),
        "unknown": N_("Unknown")
    }[stateKey(state)]);
}

// "1 h 05 min", "12 min", "" for an unknown time (seconds <= 0).
function duration(seconds, tr) {
    const t = translator(tr);
    const s = Number(seconds);
    if (!isFinite(s) || s <= 0)
        return "";
    const m = Math.max(1, Math.round(s / 60));
    if (m < 60)
        return t(N_("%1 min"), m);
    const h = Math.floor(m / 60);
    const rest = m % 60;
    return rest === 0 ? t(N_("%1 h"), h) : t(N_("%1 h %2 min"), h, (rest < 10 ? "0" : "") + rest);
}

// "2 h 10 min left" on battery, "45 min to full" while charging, else "".
function timeLine(state, timeToEmpty, timeToFull, tr) {
    const t = translator(tr);
    const k = stateKey(state);
    if (k === "charging") {
        const d = duration(timeToFull, tr);
        return d ? t(N_("%1 to full"), d) : "";
    }
    if (k === "discharging" || k === "pending-discharge") {
        const d = duration(timeToEmpty, tr);
        return d ? t(N_("%1 left"), d) : "";
    }
    return "";
}

function trim1(x) {
    return (Math.round(x * 10) / 10).toFixed(1).replace(/\.0$/, "");
}

// UPower's EnergyRate in W, positive both ways; "" when it reports none.
function rate(watts) {
    const w = Math.abs(Number(watts) || 0);
    return w > 0 ? trim1(w) + " W" : "";
}

// "41.2 / 50 Wh"; "" without a capacity.
function energy(now, full) {
    const f = Number(full) || 0;
    return f > 0 ? trim1(Math.max(0, Number(now) || 0)) + " / " + trim1(f) + " Wh" : "";
}

// UPowerDevice.healthPercentage is UPower's Capacity, 0-100 (measured in
// plan 076's nested run); "" when the device does not report it.
function health(value, supported) {
    const v = Number(value) || 0;
    if (!supported || v <= 0)
        return "";
    return Math.round(Math.min(v, 100)) + "%";
}

// PowerProfile (Quickshell 0.3.1) by number -> power-profiles-daemon's name.
function profileName(profile) {
    return ["power-saver", "balanced", "performance"][profile] || "";
}

function profileLabel(name) {
    return { "power-saver": N_("Power saver"), "balanced": N_("Balanced"), "performance": N_("Performance") }[name] || String(name || "");
}

// `haseen powerprofile list`: one known profile per line, weakest first.
function profiles(text) {
    const order = ["power-saver", "balanced", "performance"];
    const seen = String(text || "").split("\n").map(l => l.trim().split("\t")[0]).filter(n => order.indexOf(n) >= 0);
    return order.filter(n => seen.indexOf(n) >= 0);
}

// `haseen battery status --shell`: tab-separated key/value lines.
function parseStatus(text) {
    const out = {};
    for (const line of String(text || "").split("\n")) {
        const tab = line.indexOf("\t");
        if (tab > 0)
            out[line.slice(0, tab)] = line.slice(tab + 1).trim();
    }
    return out;
}

// The end of the charge-limit window ("75-80%" or "80%") as a number; -1
// when the battery has no charge_control thresholds.
function limitEnd(threshold) {
    const m = /^(?:\d{1,3}-)?(\d{1,3})%$/.exec(String(threshold || "").trim());
    return m ? Number(m[1]) : -1;
}

// The limits offered as pills, ascending: 60, 80 and 100 (no limit), plus the
// one in force when it is none of them. Empty without thresholds.
function limitChoices(end) {
    if (end < 0)
        return [];
    const c = [60, 80, 100];
    if (c.indexOf(end) < 0)
        c.push(end);
    return c.sort((a, b) => a - b);
}

function limitLabel(end) {
    return end >= 100 ? N_("Full") : end + "%";
}

// `haseen battery limit` arguments for a pill.
function limitArgs(end) {
    return end >= 100 ? ["off"] : ["set", String(end)];
}

// --- plan 213: Omarchy 4.6's history, sleep drain and charge once ---------

// A charge to 100% once is under way (`haseen battery limit once`).
function limitOnce(status) {
    return !!status && status.limit_once === "1";
}

// The limit the pills show: the one a charge to 100% once returns to, else
// the one held now; -1 without thresholds.
function limitShown(status) {
    const s = status || {};
    return limitOnce(s) ? limitEnd(s.limit_cap) : limitEnd(s.threshold);
}

// The "100% once" pill: only where `haseen setup battery-limit on` installed
// the rule that puts the limit back, and only below 100% (or while on).
function onceOffered(status) {
    const s = status || {};
    if (s.limit_rearm !== "1")
        return false;
    const end = limitShown(s);
    return limitOnce(s) || (end > 0 && end < 100);
}

// The last sleep on battery (`haseen battery sleep`, opt-in): "3% in 7h 20m
// · 0.4%/h · 0.6W", with the deepest-state share for s2idle; "" without one.
function sleepLine(status, tr) {
    const t = translator(tr);
    const s = status || {};
    if (!s.sleep_duration)
        return "";
    const parts = [s.sleep_drain_pct ? t(N_("%1 in %2"), s.sleep_drain_pct, s.sleep_duration) : s.sleep_duration];
    if (s.sleep_drain_pct_hr)
        parts.push(s.sleep_drain_pct_hr);
    if (s.sleep_drain_w)
        parts.push(s.sleep_drain_w);
    if (s.sleep_mode === "s2idle" && s.sleep_s0ix)
        parts.push(t(N_("deepest state %1"), s.sleep_s0ix));
    return parts.join(" · ");
}

// s2idle that kept the hardware out of its deepest state for over a fifth of
// the sleep drains like an awake machine: the row is worth a warning colour.
function sleepShallow(status) {
    const s = status || {};
    if (s.sleep_mode !== "s2idle" || !s.sleep_s0ix)
        return false;
    const n = parseFloat(String(s.sleep_s0ix));
    return isFinite(n) && n < 80;
}

// UPower states on external power: charging, fully charged, pending charge.
function pluggedState(state) {
    return state === 1 || state === 4 || state === 5;
}

// `haseen battery history`: "EPOCH<tab>PERCENT<tab>STATE" lines -> points
// { t, p, s }, oldest first; malformed lines are dropped.
function historyPoints(text) {
    const out = [];
    for (const line of String(text || "").split("\n")) {
        const f = line.split("\t");
        if (f.length < 3)
            continue;
        const t = Number(f[0]), p = Number(f[1]), s = Number(f[2]);
        if (!isFinite(t) || t <= 0 || !isFinite(p) || p < 0 || p > 100 || !isFinite(s))
            continue;
        out.push({ t: t, p: p, s: s });
    }
    return out.sort((a, b) => a.t - b.t);
}

// The last `hours` (24) hours of UPower's history, one column per hour,
// oldest first, the last one the hour now running. Hours start on whole
// hours of UTC, like Omarchy's (a zone offset by half an hour sees them run
// 14:30 to 15:30).
//   level     the charge at the hour's last point; an hour without a point
//             keeps the level before it (UPower records only changes, so
//             nothing new means unchanged, or asleep or off) and is marked
//             unmeasured; -1 before the first point;
//   plugged   seconds on external power, from each point's state until the
//             next point (or now);
//   used      every drop between consecutive points that ends in the hour,
//             so a dip charged back within the hour still counts; a drop
//             from a point older than the window is older drain, left out;
//   change    the level against the column before.
// Returns { columns, plugged, used } with the day's totals.
function historyChart(points, nowSec, hours) {
    const n = hours || 24;
    const current = nowSec - nowSec % 3600;
    const oldest = current - (n - 1) * 3600;
    const pts = (points || []).filter(q => q.t <= nowSec);
    const columns = [];
    for (let i = 0; i < n; i++)
        columns.push({ start: oldest + i * 3600, level: -1, measured: false, plugged: 0, used: 0, change: 0 });
    const column = t => Math.floor((t - oldest) / 3600);

    let k = 0;
    let level = -1;
    for (let c = 0; c < n; c++) {
        const end = columns[c].start + 3600;
        while (k < pts.length && pts[k].t < end) {
            if (pts[k].t >= columns[c].start)
                columns[c].measured = true;
            level = pts[k].p;
            k++;
        }
        columns[c].level = level;
    }

    for (let i = 0; i < pts.length; i++) {
        if (i > 0 && pts[i - 1].t >= oldest && pts[i - 1].p > pts[i].p)
            columns[column(pts[i].t)].used += pts[i - 1].p - pts[i].p;
        if (!pluggedState(pts[i].s))
            continue;
        let a = Math.max(pts[i].t, oldest);
        const b = Math.min(i + 1 < pts.length ? pts[i + 1].t : nowSec, nowSec);
        while (a < b) {
            const c = column(a);
            const stop = Math.min(b, columns[c].start + 3600);
            columns[c].plugged += stop - a;
            a = stop;
        }
    }

    let plugged = 0, used = 0;
    for (let c = 0; c < n; c++) {
        plugged += columns[c].plugged;
        used += columns[c].used;
        columns[c].used = Math.round(columns[c].used * 10) / 10;
        if (c > 0 && columns[c - 1].level >= 0 && columns[c].level >= 0)
            columns[c].change = Math.round((columns[c].level - columns[c - 1].level) * 10) / 10;
    }
    return { columns: columns, plugged: plugged, used: Math.round(used * 10) / 10 };
}

// The line under the chart: "On power 6 h 10 min · 84% used"; "" for an
// empty history.
function historySummary(chart, tr) {
    const t = translator(tr);
    const c = chart || {};
    if (!c.columns || !c.columns.some(col => col.level >= 0))
        return "";
    const parts = [];
    const on = duration(c.plugged, tr);
    parts.push(on ? t(N_("On power %1"), on) : t(N_("Not plugged in")));
    parts.push(t(N_("%1% used"), trim1(c.used || 0)));
    return parts.join(" · ");
}

// One column's caption, shown while the pointer is on it: "14:00 · 62% ·
// −6%" with "on power" when it was. hourText is the hour as the panel's
// clock writes it.
function historyCaption(col, hourText, tr) {
    const t = translator(tr);
    if (!col || col.level < 0)
        return hourText + " · " + t(N_("no reading"));
    const parts = [hourText, trim1(col.level) + "%"];
    if (col.used > 0)
        parts.push("−" + trim1(col.used) + "%");
    if (col.plugged > 0)
        parts.push(t(N_("on power")));
    if (!col.measured)
        parts.push(t(N_("no change recorded")));
    return parts.join(" · ");
}
