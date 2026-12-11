.pragma library

// Which bar widgets leave the bar for the overflow panel (Bar.qml,
// BarOverflowPanel.qml). Pure: no Qt types, so tests/test-bar-overflow.sh runs
// it headless.
//
// The bar has three sections along its length: left (from the start),
// center (centered) and right (to the end), and the overflow button sits after
// the right section, at the very end. "Does not fit" means a side section
// would come closer than `gap` to the center one (or, with no center, the two
// side sections to each other).

// The tray anchors the right section: it is always first there, whatever the
// order in shell.json, and never overflows (owner rule, architecture 5.3).
const TRAY = "haseen.tray";

// Each id once across the bar, first occurrence wins in left, center, right
// order: overflow is keyed by id, so one id cannot sit in two places. The
// tray moves to the front of the right section.
function sections(left, center, right) {
    const seen = {};
    const once = list => (Array.isArray(list) ? list : []).filter(id => {
            if (typeof id !== "string" || seen[id])
                return false;
            seen[id] = true;
            return true;
        });
    const l = once(left), c = once(center), r = once(right);
    const t = r.indexOf(TRAY);
    if (t > 0)
        r.unshift(r.splice(t, 1)[0]);
    return { left: l, center: c, right: r };
}

// Length of a section: the positive sizes plus `spacing` between them.
// Zero-size widgets (hidden ones) take no room and get no spacing, as in a
// Qt positioner.
function sectionLength(sizes, spacing) {
    let total = 0, n = 0;
    for (const s of sizes)
        if (s > 0) {
            total += s;
            n++;
        }
    return n > 0 ? total + spacing * (n - 1) : 0;
}

// The smallest k in 0..n with fits(k), or n when none fits. With a previous
// count above that, widgets come back only once they fit with `slack` room
// to spare (fitsSlack), so a width that wobbles by a pixel (a clock, a
// counter) does not flip a widget in and out.
function choose(n, fits, fitsSlack, previous) {
    let k = 0;
    while (k < n && !fits(k))
        k++;
    const prev = typeof previous === "number" ? Math.min(previous, n) : -1;
    if (prev <= k)
        return k;
    let s = k;
    while (s < n && !fitsSlack(s))
        s++;
    return Math.min(prev, s);
}

// spec: {
//   length,      the bar's length along its edge (px)
//   spacing,     between widgets in a section
//   gap,         the least room between two sections
//   button,      the overflow button's length (shown only when needed)
//   hysteresis,  extra room a widget needs before it comes back (default 0)
//   left, center, right: [{ id, size }] in bar order, size along the bar
//   overflow,    bar.overflow: ids always in the panel
//   pinned,      bar.pinned: ids never moved automatically
//   never,       ids that never overflow, even when listed (the tray)
// }
// previous: the last result (for hysteresis) or null.
//
// Returns { ids, shown, autoRight, autoLeft, button, fits }: `ids` every
// overflowed id in panel order (bar.overflow order, then the automatic ones
// in the order they left), `shown` those with a size (the panel shows only
// them, and the button only appears for them), `button` whether the overflow
// button shows, `fits` whether the bar now fits.
//
// Automatic order: the right section from its innermost widget (the first
// after the tray) outwards, then, if the left section still reaches the
// center, the left section from its innermost (last) widget. The center
// section never overflows on its own; ids in bar.overflow may come from any
// section.
function fit(spec, previous) {
    const L = Number(spec.length) || 0;
    const sp = Number(spec.spacing) || 0;
    const gap = Number(spec.gap) || 0;
    const B = Number(spec.button) || 0;
    const H = Number(spec.hysteresis) || 0;
    const never = (spec.never || []).concat([TRAY]);
    const pinned = spec.pinned || [];
    const entries = s => (Array.isArray(s) ? s : []).map(e => ({ id: e.id, size: Number(e.size) > 0 ? Number(e.size) : 0 }));
    const leftAll = entries(spec.left), centerAll = entries(spec.center), rightAll = entries(spec.right);
    const size = {};
    for (const e of leftAll.concat(centerAll, rightAll))
        size[e.id] = e.size;

    const forced = [];
    for (const id of spec.overflow || [])
        if (id in size && never.indexOf(id) < 0 && forced.indexOf(id) < 0)
            forced.push(id);
    const stay = s => s.filter(e => forced.indexOf(e.id) < 0);
    const left = stay(leftAll), center = stay(centerAll), right = stay(rightAll);
    const movable = e => e.size > 0 && never.indexOf(e.id) < 0 && pinned.indexOf(e.id) < 0;
    const rightCands = right.filter(movable).map(e => e.id);
    const leftCands = left.filter(movable).map(e => e.id).reverse();
    const forcedShown = forced.some(id => size[id] > 0);

    const lenOf = (s, gone) => sectionLength(s.filter(e => gone.indexOf(e.id) < 0).map(e => e.size), sp);
    const leftLen = kL => lenOf(left, leftCands.slice(0, kL));
    // The right section's occupied length, the button included when anything
    // is in overflow.
    const rightLen = (kR, kL) => {
        const r = lenOf(right, rightCands.slice(0, kR));
        const button = forcedShown || kR > 0 || kL > 0;
        return button ? r + B + (r > 0 ? sp : 0) : r;
    };
    const c = sectionLength(center.map(e => e.size), sp);

    let kR = 0, kL = 0, fits;
    if (c > 0) {
        const cStart = (L - c) / 2, cEnd = (L + c) / 2;
        const leftFits = (k, extra) => {
            const l = leftLen(k);
            return l === 0 || l + gap + extra <= cStart;
        };
        const rightFits = (k, extra) => {
            const r = rightLen(k, kL);
            return r === 0 || L - r >= cEnd + gap + extra;
        };
        const prev = previous || {};
        kL = choose(leftCands.length, k => leftFits(k, 0), k => leftFits(k, H), prev.autoLeft);
        kR = choose(rightCands.length, k => rightFits(k, 0), k => rightFits(k, H), prev.autoRight);
        fits = leftFits(kL, 0) && rightFits(kR, 0);
    } else {
        const bothFit = (r, l, extra) => {
            const lr = rightLen(r, l), ll = leftLen(l);
            return ll + lr + (ll > 0 && lr > 0 ? gap + extra : 0) <= L;
        };
        const prev = previous || {};
        kR = choose(rightCands.length, k => bothFit(k, 0, 0), k => bothFit(k, 0, H), prev.autoRight);
        if (kR === rightCands.length)
            kL = choose(leftCands.length, k => bothFit(kR, k, 0), k => bothFit(kR, k, H), prev.autoLeft);
        fits = bothFit(kR, kL, 0);
    }

    const ids = forced.concat(rightCands.slice(0, kR), leftCands.slice(0, kL));
    const shown = ids.filter(id => size[id] > 0);
    return {
        ids: ids,
        shown: shown,
        autoRight: kR,
        autoLeft: kL,
        button: shown.length > 0,
        fits: fits
    };
}

// bar.overflow / bar.pinned after one edit, the rule `haseen bar overflow`
// applies too: `add` puts an id in the panel for good (and unpins it),
// `remove` lets it return when it fits, `pin` keeps it in the bar ("Keep in
// bar": out of bar.overflow, into bar.pinned), `unpin` lets it overflow again
// on its own. The tray is refused for add. Returns null for an unknown verb.
function edit(overflow, pinned, verb, id) {
    const o = (Array.isArray(overflow) ? overflow : []).filter(x => x !== id);
    const p = (Array.isArray(pinned) ? pinned : []).filter(x => x !== id);
    const had = Array.isArray(overflow) && overflow.indexOf(id) >= 0;
    const wasPinned = Array.isArray(pinned) && pinned.indexOf(id) >= 0;
    if (verb === "add") {
        if (id === TRAY)
            return null;
        return { overflow: had ? overflow.slice() : o.concat([id]), pinned: p };
    }
    if (verb === "remove")
        return { overflow: o, pinned: wasPinned ? pinned.slice() : p };
    if (verb === "pin")
        return { overflow: o, pinned: wasPinned ? pinned.slice() : p.concat([id]) };
    if (verb === "unpin")
        return { overflow: had ? overflow.slice() : o, pinned: p };
    return null;
}

const SECTIONS = ["left", "center", "right"];

function strings(list) {
    return Array.isArray(list) ? list.filter(x => typeof x === "string") : [];
}

// The bar's lists after one drag-and-drop (a drag on the bar, plan 112),
// the rule `haseen bar move` applies too. layout: { left, center, right,
// overflow, pinned } as in shell.json's `bar`. `id` leaves every section and
// lands in section `to` in front of `before` (an id there; empty, unknown or `id`
// itself: at the end, or where it already is), and out of bar.overflow;
// `pin` also puts it in bar.pinned, so a widget dragged out of the panel is
// not moved straight back. `to` "overflow" keeps the sections as they are
// and puts `id` in bar.overflow in front of `before` (unpinned), as `edit`
// "add" does. The tray never moves and nothing lands in front of it.
// Returns null for the tray, an id not in the bar or an unknown target.
function move(layout, id, to, before, pin) {
    const l = layout || {};
    const out = {
        left: strings(l.left),
        center: strings(l.center),
        right: strings(l.right),
        overflow: strings(l.overflow),
        pinned: strings(l.pinned)
    };
    if (typeof id !== "string" || id === TRAY || !SECTIONS.some(s => out[s].indexOf(id) >= 0))
        return null;
    if (to !== "overflow" && SECTIONS.indexOf(to) < 0)
        return null;
    const target = to === "overflow" ? out.overflow : out[to];
    // In front of itself: where it already is, so in front of its successor.
    let b = typeof before === "string" ? before : "";
    if (b === id) {
        const i = target.indexOf(id);
        b = i >= 0 && i + 1 < target.length ? target[i + 1] : "";
    }
    const put = list => {
        const rest = list.filter(x => x !== id);
        const i = b === "" ? -1 : rest.indexOf(b);
        if (i < 0)
            rest.push(id);
        else
            rest.splice(i, 0, id);
        return rest;
    };
    if (to === "overflow") {
        out.overflow = put(out.overflow);
        out.pinned = out.pinned.filter(x => x !== id);
        return out;
    }
    for (const s of SECTIONS)
        if (s !== to)
            out[s] = out[s].filter(x => x !== id);
    let list = put(out[to]);
    const t = list.indexOf(TRAY), i = list.indexOf(id);
    if (t > i) {
        list = list.filter(x => x !== id);
        list.splice(t, 0, id);
    }
    out[to] = list;
    out.overflow = out.overflow.filter(x => x !== id);
    if (pin && out.pinned.indexOf(id) < 0)
        out.pinned.push(id);
    return out;
}

// Whether a drop changes anything: a widget let go of where it already was
// needs no `haseen bar move` (Bar.qml asks only for real moves).
function changes(layout, id, to, before, pin) {
    const r = move(layout, id, to, before, pin);
    if (r === null)
        return false;
    const l = layout || {};
    return ["left", "center", "right", "overflow", "pinned"].some(k => JSON.stringify(r[k]) !== JSON.stringify(strings(l[k])));
}

// Where a widget dragged along the bar lands. `p` is the pointer's position
// along the bar; spans: { length, spacing, left, center, right } with each
// section the shown widgets in bar order as [{ id, start, end }] (the bar's
// coordinates). The section is the one whose widgets are nearest (an empty
// one sits at its anchor: the start, the middle or the end of the bar); in
// it, the widget goes in front of the first other widget whose middle lies
// past `p`. Returns { section, before, at }: `before` that widget's id or ""
// for the section's end, `at` where to draw the insertion mark. Never in
// front of the tray.
function dropTarget(p, spans, id) {
    const L = Number(spans.length) || 0;
    const sp = Number(spans.spacing) || 0;
    const anchors = { left: 0, center: L / 2, right: L };
    let best = null;
    for (const s of SECTIONS) {
        const items = Array.isArray(spans[s]) ? spans[s] : [];
        const lo = items.length ? items[0].start : anchors[s];
        const hi = items.length ? items[items.length - 1].end : anchors[s];
        const d = p < lo ? lo - p : p > hi ? p - hi : 0;
        if (best === null || d < best.d)
            best = { d: d, section: s, items: items, hi: hi };
    }
    const others = best.items.filter(e => e.id !== id);
    let i = 0;
    while (i < others.length && (others[i].start + others[i].end) / 2 <= p)
        i++;
    if (best.section === "right")
        while (i < others.length && others.slice(i).some(e => e.id === TRAY))
            i++;
    if (i < others.length)
        return { section: best.section, before: others[i].id, at: others[i].start - sp / 2 };
    const last = others.length ? others[others.length - 1].end + sp / 2 : best.hi;
    return { section: best.section, before: "", at: Math.min(last, L) };
}

// Where a widget dropped on the overflow panel lands: cells are the panel's
// widgets in panel order as [{ id, x, y, w, h }] (rows left to right, top
// to bottom); the drop goes in front of the first other cell after `pt`.
// Returns the id to go in front of, or "" for the end.
function panelTarget(pt, cells, id) {
    for (const c of cells) {
        if (c.id === id)
            continue;
        if (pt.y < c.y || (pt.y < c.y + c.h && pt.x < c.x + c.w / 2))
            return c.id;
    }
    return "";
}
