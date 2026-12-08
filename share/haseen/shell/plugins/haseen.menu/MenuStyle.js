// haseen.menu's look: Omarchy's menu (shell/plugins/menu/Menu.qml) as
// numbers, so Panel.qml and tests/test-menu.sh read the same ones. Colours
// come from the theme's [menu] section (Theme.menu, plan 223), whose
// selected-background default is the foreground at SELECTED_FILL. Sizes are
// Omarchy's pixels at its default base size of 12, haseen's default fontSize
// since plan 115, scaled by fontSize / 12 (scale(), Theme.fontScale).
//
// Adapted from Omarchy (MIT, Copyright (c) David Heinemeier Hansson).
.pragma library

var SELECTED_FILL = 0.08;
var HEADER = 0.58;
var CHEVRON = 0.36;
var DIVIDER = 0.2;
// A row's description, on every row (Menu.qml:1576), and a disabled row
// (Menu.qml:1499).
var DETAIL = 0.52;
var DISABLED = 0.4;
// A submenu's back arrow at rest (Menu.qml:1615 at v4.6.0-rc2).
var BACK = 0.55;
// Omarchy's card widths: 300, and 520 for the menus with long rows.
var WIDTH = 300;
var WIDE = 520;
var WIDE_MENUS = ["trigger.capture.screenrecord", "style.font"];

// Omarchy's Style.space and font scale for a haseen fontSize.
function scale(fontSize) {
    return Math.max(1 / 12, fontSize / 12);
}

function space(fontSize, px) {
    var n = px * scale(fontSize);
    return n <= 0 ? 0 : Math.max(1, Math.round(n));
}

function fontPx(fontSize, mult) {
    return Math.max(1, Math.round(12 * scale(fontSize) * mult));
}
