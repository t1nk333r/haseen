.pragma library

// Adapted from Omarchy shell/plugins/bar/widgets/TrayModel.js
// (activatesOnDoubleClick, e1266465d, #18597). MIT, Copyright (c) David
// Heinemeier Hansson. Plan 216.

// Whether a double-click's second click activates the item again. Wine turns
// two activates in quick succession into a double-click, which Windows apps
// like Battle.net need before they reopen, so Wine items (Ids "wine-...") get
// it. A native app that toggles its window on each activate, like
// qBittorrent, would open and hide again, so it gets one.
function activatesOnDoubleClick(item) {
    return !!item && !item.onlyMenu && String(item.id || "").indexOf("wine-") === 0;
}
