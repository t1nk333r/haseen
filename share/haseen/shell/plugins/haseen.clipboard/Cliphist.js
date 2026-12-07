.pragma library

// `cliphist list` output -> rows for the clipboard panel and launcher
// provider. Pure functions (tests/test-widgets-b.sh runs them).
//
// cliphist prints one `<id>\t<preview>` line per entry, newest first. An image
// entry previews as `[[ binary data 2 KiB png 640x480 ]]`: size, format and
// pixel size (cliphist 0.7.0 `preview()`/`sizeStr()`, units B/KiB/MiB).
// Releases before 0.7 printed a MIME type and no pixel size, so both shapes
// are read. Text previews are whitespace-collapsed and truncated to
// `-preview-width` runes (100 by default), which is why the preview pane has
// to decode an entry to show it in full.

// Interface strings stay English here and are translated where QML shows
// them: the panel passes I18n's tr and tn as `tx` ({tr, tn}); without it the
// text is English. N_ and N_n mark the strings for tools/i18n.py (plan 109).
function N_(text) { return text; }
function N_n(singular, plural) { return plural; }

// %1..%9 replaced by args, in one pass.
function fill(text, args) {
    return String(text).replace(/%([1-9])/g, (whole, digit) => args[digit - 1] === undefined ? whole : String(args[digit - 1]));
}

const ENGLISH = {
    tr: (text, ...args) => fill(text, args),
    tn: (singular, plural, count, ...args) => fill(count === 1 ? singular : plural, [count].concat(args))
};

const IMAGE = /^\[\[ binary data .*?\b(png|jpe?g|gif|bmp|webp)\b.*\]\]$/i;
const BINARY = /^\[\[ binary data .*\]\]$/;
const META = /^\[\[ binary data ([0-9.]+) ([KMG]?i?B) (\S+)(?: ([0-9]+)x([0-9]+))? \]\]$/;
const UNITS = {
    B: 1,
    KiB: 1024,
    MiB: 1048576,
    GiB: 1073741824
};

function parse(text) {
    const out = [];
    for (const line of String(text || "").split("\n")) {
        const tab = line.indexOf("\t");
        if (tab <= 0)
            continue;
        const id = line.slice(0, tab);
        if (!/^\d+$/.test(id))
            continue;
        const preview = line.slice(tab + 1);
        const img = IMAGE.exec(preview);
        const meta = META.exec(preview);
        const unit = meta ? UNITS[meta[2]] : undefined;
        out.push({
            line: line,
            id: id,
            preview: preview,
            image: img !== null,
            binary: BINARY.test(preview),
            ext: img ? img[1].toLowerCase().replace("jpg", "jpeg") : "",
            // cliphist's own type word: an image format, an old-style MIME
            // type, or "text" for everything it did not call binary data.
            type: meta ? meta[3] : "text",
            // Verbatim size from cliphist, and the same value in bytes.
            // cliphist rounds to whole units, so `bytes` is an estimate
            // (-1 when the line carries no size at all).
            size: meta ? meta[1] + " " + meta[2] : "",
            bytes: meta && unit !== undefined ? Math.round(parseFloat(meta[1]) * unit) : -1,
            width: meta && meta[4] ? parseInt(meta[4], 10) : 0,
            height: meta && meta[5] ? parseInt(meta[5], 10) : 0
        });
    }
    return out;
}

// Case-insensitive substring match on the preview; every word must match.
function filter(entries, query) {
    const words = String(query || "").toLowerCase().split(/\s+/).filter(w => w !== "");
    if (words.length === 0)
        return entries;
    return entries.filter(e => {
        const p = e.preview.toLowerCase();
        return words.every(w => p.indexOf(w) >= 0);
    });
}

// Byte count in cliphist's units, so the pane and the list agree.
function humanSize(bytes) {
    if (typeof bytes !== "number" || !isFinite(bytes) || bytes < 0)
        return "";
    const units = ["B", "KiB", "MiB", "GiB"];
    let value = bytes;
    let i = 0;
    while (value >= 1024 && i < units.length - 1) {
        value /= 1024;
        i++;
    }
    return Math.round(value) + " " + units[i];
}

// The preview pane's metadata line: type, size, then the pixel size of an
// image or the line count of text. `bytes` is the decoded size once it is
// known (-1 before that), `lines` the decoded line count (0 for an image).
// The type is cliphist's own word ("png", "image/png"); "text" is ours.
function summary(entry, bytes, lines, tx) {
    if (!entry)
        return "";
    const t = tx || ENGLISH;
    const parts = [entry.type && entry.type !== "text" ? entry.type : t.tr(N_("text"))];
    const size = typeof bytes === "number" && bytes >= 0 ? humanSize(bytes) : entry.size;
    if (size !== "")
        parts.push(size);
    if (entry.width > 0 && entry.height > 0)
        parts.push(entry.width + "\u00d7" + entry.height);
    else if (typeof lines === "number" && lines > 0)
        parts.push(t.tn("%1 line", N_n("%1 line", "%1 lines"), lines));
    return parts.join(" \u00b7 ");
}

// "" when the entry may be decoded, otherwise why it may not be (resource
// rule, architecture 6). `cliphist list` already carries the size and the
// pixel size, so an oversized screenshot is refused from the list line alone
// and is never read into the process. The pixel guard is the one that bounds
// RSS: Qt decodes a PNG in full before it scales it down, so 50 MB of PNG
// would be hundreds of MiB of pixmap.
function tooLarge(entry, maxBytes, maxPixels, tx) {
    if (!entry)
        return "";
    const t = tx || ENGLISH;
    if (maxBytes > 0 && entry.bytes >= 0 && entry.bytes > maxBytes)
        return t.tr(N_("%1, over the %2 preview limit"), entry.size !== "" ? entry.size : humanSize(entry.bytes), humanSize(maxBytes));
    const pixels = entry.width * entry.height;
    if (maxPixels > 0 && pixels > maxPixels)
        return t.tr(N_("%1, over the %2 MP preview limit"), entry.width + "\u00d7" + entry.height, Math.round(maxPixels / 100000) / 10);
    return "";
}

// A positive integer setting for a QML `int` property, which is 32-bit: a
// value past 2^31-1 would wrap, to a negative number that switches a bound
// off. Rounded, clamped to 1..2^31-1, `fallback` when not a positive number.
function limit(value, fallback) {
    if (typeof value !== "number" || !isFinite(value) || value <= 0)
        return fallback;
    return Math.max(1, Math.min(Math.round(value), 2147483647));
}

// The image cache: decoded images for the row thumbnails and the preview
// pane, in "" when there is no XDG_RUNTIME_DIR. There is no /tmp fallback:
// a shared, predictable directory would show copied images to other users.
function cacheDir(runtimeDir) {
    const dir = String(runtimeDir || "");
    return dir.charAt(0) === "/" ? dir + "/haseen-clipboard" : "";
}

// `private DIR`: a real directory (not a link), ours, mode 0700.
const PRIVATE = "private() { [ -d \"$1\" ] && [ ! -L \"$1\" ] && [ -O \"$1\" ] && [ \"$(stat -c %a -- \"$1\")\" = 700 ]; }\n";

// The paste (History.paste), as Omarchy's omarchy-clipboard-paste-text
// does it (owner, 2026-12-07, plan 223): the line goes in as $1 and the
// entry is copied back. Then, once the panel has gone and the window under
// it has the keyboard (0.15 s), the keys that paste the clipboard there.
// Apps read Shift+Insert as paste, but foot, kitty, Ghostty, Alacritty and
// WezTerm read it as the primary selection (plan 103); Omarchy rebinds it in
// every terminal config it ships, haseen does not. So a window the
// "terminal" tag marks (share/haseen/default/hypr/windowrules.lua, the tag
// binds.lua's SUPER + V reads) gets Ctrl+Shift+V, what SUPER + V sends it,
// and any other window Shift+Insert. The entry never reaches wtype: it
// presses keys only. It fails closed: no wtype, wtype failing (as it does
// without the virtual-keyboard protocol), an XWayland window (where neither
// is sure to paste the clipboard), no focused window (a reply without an
// address; a window without a class still gets Shift+Insert), or a
// `hyprctl -j activewindow` read that fails, takes over a second or is not
// JSON jq can read, and no key is pressed. The entry stays copied and $2
// (haseen-notification-send) shows $3 and $4 as one low-urgency notice.
function pasteScript() {
    return "printf '%s\\n' \"$1\" | cliphist decode | wl-copy || exit; " + pasteTail();
}

// What follows the copy, shared by the paste and by haseen.emoji's insert
// (its Panel.qml carries the same text, and a test compares them): $2..$4
// as above.
function pasteTail() {
    return "n=$2 s=$3 b=$4; " +
        "note() { \"$n\" -u low -t 3000 \"$s\" \"$b\" >/dev/null 2>&1 || :; }; " +
        "command -v wtype >/dev/null 2>&1 || { note; exit 0; }; sleep 0.15; " +
        "w=$(timeout 1 hyprctl -j activewindow 2>/dev/null) || { note; exit 0; }; " +
        "k=$(printf '%s' \"$w\" | jq -r 'if .xwayland == true then \"x\" elif (.address // \"\") == \"\" then \"n\" elif ((.tags // []) | map(rtrimstr(\"*\")) | index(\"terminal\")) != null then \"t\" else \"g\" end' 2>/dev/null) || k=; " +
        "case $k in t) wtype -M ctrl -M shift -k v -m shift -m ctrl || note ;; g) wtype -M shift -k Insert -m shift || note ;; *) note ;; esac";
}

// The one image decode, shared by the row thumbnail and the pane: argv for a
// Process that decodes entry `id` to `path` (`<cacheDir>/<id>.<ext>`). The
// runtime dir and the cache must both be private; the cache is created 0700
// and the file written under umask 077, and an existing cache that is a link,
// not ours, or open to others exits 3 untouched (its mode is never changed).
// The image is written through a temporary file, so a row and the pane asking
// for the same entry never read a half-written image. The id goes in argv,
// never in the script. Exits 127 without cliphist.
function imageCommand(id, path) {
    return ["sh", "-c", "umask 077\n" + "command -v cliphist >/dev/null || exit 127\n" + PRIVATE + "d=${2%/*}\n" + "private \"${d%/*}\" || exit 3\n" + "[ -e \"$d\" ] || [ -L \"$d\" ] || mkdir -m 700 -- \"$d\" 2>/dev/null\n" + "private \"$d\" || exit 3\n" + "[ -s \"$2\" ] && exit 0\n" + "cliphist decode \"$1\" >\"$2.part.$$\" && mv -f -- \"$2.part.$$\" \"$2\" && exit 0\n" + "rc=$?\n" + "rm -f -- \"$2.part.$$\"\n" + "exit \"$rc\"\n", "sh", String(id), path];
}

// argv that removes the cache when the panel closes, but only a cache that
// is private: a planted link or someone else's directory is left alone.
function cleanupCommand(dir) {
    return ["sh", "-c", PRIVATE + "private \"$1\" && rm -rf -- \"$1\"", "sh", dir];
}
