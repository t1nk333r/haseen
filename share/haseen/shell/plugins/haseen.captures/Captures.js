.pragma library

// haseen.captures' logic (plan 293), free of QML so tests run it in Qt's
// engine: what `haseen capture recent --json` said, the buttons a capture
// has, the key for each, and how a capture's time and size read.

// The buttons, in the order the bar shows them. `kinds` limits a button to
// those captures; `omacut` to a machine where Omacut is installed.
var ACTIONS = [
    { id: "open", label: "Open", key: "↵" },
    { id: "copy", label: "Copy", key: "C" },
    { id: "folder", label: "Folder", key: "F" },
    { id: "trim", label: "Trim", key: "T", kinds: ["video"], omacut: true },
    { id: "gif", label: "GIF", key: "G", kinds: ["video"] },
    { id: "trash", label: "Trash", key: "Del" }
]

// parse(text) — {items, omacut} from the command's JSON; {items: [],
// omacut: false, failed: true} from anything else.
function parse(text) {
    try {
        var d = JSON.parse(String(text || ""))
        if (!d || !Array.isArray(d.items))
            throw new Error("no items")
        var items = d.items.filter(function(i) {
            return i && typeof i.path === "string" && i.path.charAt(0) === "/"
        })
        return { items: items, omacut: d.omacut === true, failed: false }
    } catch (e) {
        return { items: [], omacut: false, failed: true }
    }
}

// actionsFor(item, omacut) — the buttons this capture has.
function actionsFor(item, omacut) {
    if (!item)
        return []
    return ACTIONS.filter(function(a) {
        if (a.kinds && a.kinds.indexOf(item.kind) < 0)
            return false
        if (a.omacut && !omacut)
            return false
        return true
    })
}

// keyAction(key, text, modifiers) — the button a key presses, or "".
// Qt's key codes are passed in so this stays free of QML: keys is
// {enter, ret, del, c} and ctrl the Control modifier.
function keyAction(key, text, ctrl, keys) {
    if (key === keys.enter || key === keys.ret)
        return "open"
    if (key === keys.del)
        return "trash"
    if (ctrl)
        return key === keys.c ? "copy" : ""
    switch (String(text || "").toLowerCase()) {
    case "c": return "copy"
    case "f": return "folder"
    case "t": return "trim"
    case "g": return "gif"
    }
    return ""
}

// command(action, item, bin) — the argv that does it; [] for open, which
// the panel hands to Apps.launch, and for a button this capture lacks.
// bin is haseen's bin directory.
function command(action, item, bin) {
    if (!item)
        return []
    switch (action) {
    case "open": return ["xdg-open", item.path]
    case "copy": return [bin + "/haseen-capture-recent", "copy", item.path]
    case "folder": return [bin + "/haseen-capture-recent", "folder", item.path]
    case "trash": return [bin + "/haseen-capture-recent", "trash", item.path]
    case "trim": return item.kind === "video" ? ["omacut", item.path] : []
    case "gif": return item.kind === "video" ? [bin + "/haseen-capture-gif", item.path] : []
    }
    return []
}

// day(mtime, now) — "today", "yesterday" or "" for a capture's day, in
// local time; both are epoch seconds.
function day(mtime, now) {
    var a = new Date(mtime * 1000)
    var b = new Date(now * 1000)
    var start = new Date(b.getFullYear(), b.getMonth(), b.getDate()).getTime() / 1000
    if (mtime >= start)
        return "today"
    if (mtime >= start - 86400)
        return "yesterday"
    return ""
}

// sizeText(bytes) — "840 KB", "4.2 MB", decimal as the notices say it.
function sizeText(bytes) {
    var b = Math.max(0, Number(bytes) || 0)
    if (b >= 1e9)
        return (b / 1e9).toFixed(1) + " GB"
    if (b >= 1e6)
        return (b / 1e6).toFixed(1) + " MB"
    return Math.ceil(b / 1e3) + " KB"
}

// without(items, path) — the list after a capture left it.
function without(items, path) {
    return items.filter(function(i) { return i.path !== path })
}
