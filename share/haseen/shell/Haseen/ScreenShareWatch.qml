import QtQuick
import Quickshell
import Quickshell.Services.Pipewire

// Portal screen shares, counted from PipeWire's own event stream (moved here
// from haseen.pager, plan 300, so both notification daemons read one count).
//
// The Hyprland portal names all its PipeWire video streams alike
// (xdph-streaming-N). Observe their lifetime, not compositor frame activity,
// which also includes screenshots and VNC and has no startup snapshot. Only
// video sources are bound, and none while `watching` is off.
Scope {
    id: root

    property bool watching: true

    readonly property var candidates: {
        if (!watching)
            return [];
        const nodes = Pipewire.nodes.values;
        const out = [];
        for (let i = 0; i < nodes.length && out.length < 64; i++)
            if (nodes[i].type === PwNodeType.VideoSource)
                out.push(nodes[i]);
        return out;
    }

    PwObjectTracker {
        objects: root.candidates
    }

    readonly property int streams: {
        if (!Pipewire.ready)
            return 0;
        let count = 0;
        for (const node of candidates) {
            if (!node.ready)
                continue;
            const props = node.properties;
            if (props["media.class"] === "Video/Source" && String(props["media.name"] || "").indexOf("xdph-streaming-") === 0)
                count++;
        }
        return count;
    }
    readonly property bool active: streams > 0
}
