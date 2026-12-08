// Adapted from Omarchy shell/plugins/panels/audio/Model.js.
// MIT, Copyright (c) David Heinemeier Hansson.
// haseen: device/stream list shaping added, MPRIS label matching dropped.
// Port availability (parseAvailability, availableDevices) after Omarchy
// eda4adb32 (#18725), plan 216.

// Pure helpers for the haseen.audio panel. Nodes are PwNode-shaped objects
// (name, description, nickname, isSink, isStream, audio, type, properties).

// Interface strings stay English here and are translated where QML shows
// them (I18n.tr); N_ marks them for tools/i18n.py (plan 109).
function N_(text) { return text; }

function isPlaybackStream(node) {
    if (!node || !node.isStream)
        return false;
    if (node.isSink === true)
        return true;
    const mediaClass = String(node.type || "");
    return mediaClass.indexOf("Output") !== -1;
}

function isAudioSource(node) {
    if (!node)
        return false;
    if (node.audio)
        return true;
    return String(node.type || "").indexOf("Source") !== -1;
}

function outputVolumeName(volume, muted) {
    if (muted)
        return N_("Muted");
    const p = Math.round(volume * 100);
    if (p === 0)
        return N_("Silenced");
    if (p >= 100)
        return N_("Concert hall");
    if (p >= 85)
        return N_("Party mode");
    if (p >= 70)
        return N_("Cranked up");
    if (p >= 50)
        return N_("Steady groove");
    if (p >= 30)
        return N_("Easy listening");
    if (p >= 15)
        return N_("Murmur");
    return N_("Whisper");
}

// The panel hero's glyph: headphones whatever the level, else the bar
// widget's speaker set, so the panel and the bar agree (Omarchy's
// outputIcon, audio/Panel.qml:465-476).
function outputGlyph(node, volume, muted) {
    if (isHeadphones(node))
        return "\u{F02CB}";
    if (muted || !(volume > 0))
        return "\u{EEE8}";
    return volume >= 0.67 ? "\u{F028}" : volume >= 0.34 ? "\u{F027}" : "\u{F026}";
}

function friendlyDeviceLabel(text) {
    return String(text || "").trim()
        .replace(/^sof-soundwire\s+/i, "")
        .replace(/^built-?in audio\s+/i, "")
        .replace(/\s+Output$/i, "")
        .replace(/\s+Input$/i, "")
        .replace(/\bMicrophones\b/g, "Microphone");
}

function nodeProps(node) {
    return node && node.ready !== false && node.properties ? node.properties : {};
}

function nodeLabel(node) {
    if (!node)
        return N_("Unknown");
    const p = nodeProps(node);
    const nick = friendlyDeviceLabel(node.nickname || p["node.nick"] || p["device.profile.description"] || "");
    if (nick)
        return nick;
    return friendlyDeviceLabel(node.description || p["node.description"] || node.name || "") || N_("Unknown");
}

function blobOf(node, keys) {
    const p = nodeProps(node);
    return [node.name, node.description, node.nickname].concat(keys.map(k => p[k] || "")).join(" ").toLowerCase();
}

function isHeadphones(node) {
    if (!node)
        return false;
    return /headphone|headset|earbud|earphone|airpod/.test(blobOf(node, ["device.icon-name", "device.product.name", "node.description", "node.nick"]));
}

function sinkGlyph(node) {
    if (!node)
        return "\u{F04C3}";
    if (isHeadphones(node))
        return "\u{F02CB}";
    const blob = blobOf(node, ["device.icon-name", "device.product.name"]);
    if (blob.indexOf("bluetooth") !== -1)
        return "\u{F00AF}";
    if (blob.indexOf("hdmi") !== -1 || blob.indexOf("display") !== -1)
        return "\u{F0379}";
    return "\u{F04C3}";
}

function sourceGlyph(node) {
    if (!node)
        return "\u{F036C}";
    const blob = blobOf(node, ["device.icon-name"]);
    if (blob.indexOf("headset") !== -1)
        return "\u{F02CB}";
    if (blob.indexOf("bluetooth") !== -1)
        return "\u{F00AF}";
    if (blob.indexOf("webcam") !== -1 || blob.indexOf("camera") !== -1)
        return "\u{F0100}";
    return "\u{F036C}";
}

function streamLabel(node) {
    if (!node)
        return N_("Stream");
    const p = nodeProps(node);
    const label = String(p["application.name"] || node.description || p["media.name"] || p["node.name"] || node.name || "").trim();
    return label.toLowerCase() === "spotify" ? "Spotify" : (label || N_("Stream"));
}

// What the stream plays (media.name), unless it only repeats the app label.
function streamDetail(node) {
    const media = String(nodeProps(node)["media.name"] || "").trim();
    return media.toLowerCase() === streamLabel(node).toLowerCase() ? "" : media;
}

function byLabel(a, b) {
    return nodeLabel(a).localeCompare(nodeLabel(b));
}

// Hardware outputs, alphabetical.
function sinks(nodes) {
    return (nodes || []).filter(n => n && n.isSink && !n.isStream).sort(byLabel);
}

// Hardware inputs, alphabetical. Monitor sources are not inputs a person picks.
function sources(nodes) {
    return (nodes || []).filter(n => n && !n.isSink && !n.isStream && isAudioSource(n) && !/\.monitor$/.test(String(n.name || ""))).sort(byLabel);
}

// Per-app playback streams with volume control, alphabetical by app label.
function streams(nodes) {
    return (nodes || []).filter(n => isPlaybackStream(n) && n.audio).sort((a, b) => streamLabel(a).localeCompare(streamLabel(b)));
}

function clampVolume(v) {
    return Math.max(0, Math.min(1, Number(v) || 0));
}

// The bar button's right click mutes everything while anything is audible,
// else unmutes everything (Omarchy's toggleAllMuted, audio/Panel.qml:527-532;
// plan 243). Each argument is that device's muted flag, or null when the
// device is not there.
function muteAll(outputMuted, inputMuted) {
    return outputMuted === false || inputMuted === false;
}

// omarchy-audio-sink-availability's "<name><TAB>0|1" lines as { name: bool }.
function parseAvailability(raw) {
    const next = {};
    for (const line of String(raw || "").split("\n")) {
        const parts = line.trim().split("\t");
        if (parts.length >= 2 && parts[0] !== "")
            next[parts[0]] = parts[1] !== "0";
    }
    return next;
}

// A device whose ports are all unplugged, like a headset microphone with
// nothing in the jack, stays out of the list; one pactl did not mention stays
// in. The current device always stays, where it was.
function availableDevices(candidates, availability, current) {
    const known = availability || {};
    return (candidates || []).filter(n => n === current || !n || !n.name || known[String(n.name)] !== false);
}

if (typeof module !== "undefined")
    module.exports = {
        isPlaybackStream,
        isAudioSource,
        outputVolumeName,
        friendlyDeviceLabel,
        nodeLabel,
        isHeadphones,
        sinkGlyph,
        sourceGlyph,
        streamLabel,
        streamDetail,
        sinks,
        sources,
        streams,
        clampVolume,
        parseAvailability,
        availableDevices
    };
