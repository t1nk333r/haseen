.pragma library

// The keybind sheet's keys and empty states (plan 232), kept out of
// Overlay.qml so tests/test-keybinds.sh runs them without a layer shell.

// The sheet's scroll position after a key, or -1 when the key is not one
// the sheet scrolls by (plain Home and End stay with the search field).
function scrolledY(key, ctrl, y, view, content, row, keys) {
    var bottom = Math.max(0, content - view);
    var next;
    if (key === keys.up)
        next = y - row;
    else if (key === keys.down)
        next = y + row;
    else if (key === keys.pageUp)
        next = y - view;
    else if (key === keys.pageDown)
        next = y + view;
    else if (key === keys.home && ctrl)
        next = 0;
    else if (key === keys.end && ctrl)
        next = bottom;
    else
        return -1;
    return Math.max(0, Math.min(next, bottom));
}

// Why an empty sheet is empty: "error" (a failed read), "reading", "nomatch"
// (a search found nothing), or "" while it has rows, or with no query.
function emptyState(rowCount, error, reading, query) {
    if (rowCount > 0)
        return "";
    if (error !== "")
        return "error";
    if (reading)
        return "reading";
    return String(query).trim() !== "" ? "nomatch" : "";
}

// What Escape does (plan 240): "clear" a typed query, as the menu and the
// launcher do, then "close" the sheet.
function escapeAction(query) {
    return String(query) !== "" ? "clear" : "close";
}
