.pragma library

// Where a native panel popup sits (PanelPopup.qml). Pure: no Qt types, so
// tests/test-panel-placement.sh runs it headless.
//
// An opener is the bar widget a click landed on, as Bar.qml reports it:
// { screen, position, center, extent, time, id }, with `center` the widget's
// middle along the bar and `extent` the bar's length, both measured on the
// bar's edge without the pixel it reaches under the frame at each end,
// `time` from Date.now() and `id` the widget's plugin id.
//
// Widgets open panels through a detached `qs ipc call panel toggle`, which
// carries no item, so the shell pairs the toggle with the last bar press.
// A press older than OPENER_MS did not cause the toggle: that one came from
// a key, the CLI or the menu. Such a panel still hangs under its own widget
// when that widget is on the bar, as Omarchy's panels always hang under
// their icon (KeyboardPanel.qml:240-265): the widget whose click last opened
// it, else the widget of the same plugin (home()), measured now by the bar
// (BarStrip.openerFor). With neither on the bar it is centered on the bar
// edge, as before (plan 219).
const OPENER_MS = 1500;

const EDGES = ["top", "bottom", "left", "right"];

// The press a toggle at `now` came from, or null.
function opener(press, now) {
    if (!press || !(press.extent > 0) || !(now - press.time >= 0) || now - press.time >= OPENER_MS)
        return null;
    return press;
}

// Start of a popup of `size` centered on `center`, kept `margin` inside a bar
// of length `extent`. A popup wider than the room left starts at `margin`.
function offset(center, size, extent, margin) {
    return Math.round(Math.max(margin, Math.min(center - size / 2, extent - size - margin)));
}

// Layer-shell anchors and margins for a popup of width x height on a bar at
// `position`. The bar's edge is always anchored, `margin` off it. With an
// opener on that bar, the start of the bar (left for a top/bottom bar, top
// for a left/right one) is anchored too, with the popup centered on the
// widget. The popup and the bar measure from the same origin: Hyprland lays
// both out in the area the surfaces arranged before them leave (the frame's
// strips, which sit on the bottom layer). Without an opener the compositor
// centers the popup along the bar edge. A panel whose `placement` setting is
// "center" anchors nothing, so the compositor centers it on the screen. One
// whose placement is "overlay" anchors every edge: it gets the whole screen
// and draws its own scrim and card, as Omarchy's menu does.
function place(position, press, width, height, margin, placement) {
    const edge = EDGES.indexOf(position) >= 0 ? position : "top";
    const r = {
        top: false,
        bottom: false,
        left: false,
        right: false,
        marginTop: 0,
        marginBottom: 0,
        marginLeft: 0,
        marginRight: 0
    };
    if (placement === "center")
        return r;
    if (placement === "overlay") {
        r.top = r.bottom = r.left = r.right = true;
        return r;
    }
    r[edge] = true;
    r["margin" + edge[0].toUpperCase() + edge.slice(1)] = margin;
    if (!press || press.position !== edge || !(press.extent > 0))
        return r;
    const vertical = edge === "left" || edge === "right";
    if (vertical) {
        r.top = true;
        r.marginTop = offset(press.center, height, press.extent, margin);
    } else {
        r.left = true;
        r.marginLeft = offset(press.center, width, press.extent, margin);
    }
    return r;
}

// The bar widget a panel hangs under when no press opened it: the widget
// whose press last opened it (`learned`, panel id -> widget id, kept for the
// session), else the widget of the same plugin, when it is in `shown` (the
// ids on the bar now). "" when neither is.
function home(panelId, learned, shown) {
    const list = shown || [];
    const taught = learned ? learned[panelId] : undefined;
    if (typeof taught === "string" && taught !== "" && list.indexOf(taught) >= 0)
        return taught;
    return list.indexOf(panelId) >= 0 ? panelId : "";
}

// The tallest a panel's card may be on a screen `screenHeight` high: the
// screen less a top or bottom bar and gapsOut off each end (Omarchy's
// availableCardHeight, KeyboardPanel.qml:196-198). A left or right bar takes
// no height. 0 when the screen is unknown: no cap.
function maxHeight(position, screenHeight, barThickness, margin) {
    if (!(screenHeight > 0))
        return 0;
    const across = position === "left" || position === "right" ? 0 : Math.max(0, barThickness || 0);
    return Math.max(120, Math.round(screenHeight - across - 2 * Math.max(0, margin || 0)));
}

// Where a card of width x height grows from, in its own coordinates: the
// point on its bar-facing edge nearest the widget it hangs under (Omarchy's
// growOrigin, KeyboardPanel.qml:267-276), the middle of that edge without an
// opener, the card's center for a "center" or "overlay" placement. `r` is
// place()'s answer for the window; `inset` is how far the card sits into
// that window along the bar (a left or right bar centers the card in a
// taller window while its height animates).
function growOrigin(position, press, r, width, height, placement, inset) {
    if (placement === "center" || placement === "overlay")
        return { x: width / 2, y: height / 2 };
    const edge = EDGES.indexOf(position) >= 0 ? position : "top";
    const vertical = edge === "left" || edge === "right";
    const size = vertical ? height : width;
    let along = size / 2;
    if (press && press.position === edge && press.extent > 0 && r && (vertical ? r.top : r.left)) {
        const start = (vertical ? r.marginTop : r.marginLeft) + (inset || 0);
        along = Math.max(0, Math.min(size, press.center - start));
    }
    if (edge === "top")
        return { x: along, y: 0 };
    if (edge === "bottom")
        return { x: along, y: height };
    if (edge === "left")
        return { x: 0, y: along };
    return { x: width, y: along };
}
