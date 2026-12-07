import QtQuick
import Quickshell
import Quickshell.Services.Pipewire
import qs.Haseen
import qs.Haseen.Widgets

// PipeWire default sink via Quickshell.Services.Pipewire (event-driven).
// Left click opens the haseen.audio panel, middle click toggles mute,
// scroll changes the volume. Icon-only, as Omarchy's audio button
// (shell/plugins/panels/audio/Panel.qml, v4.6.0-rc2, lines 465-476 and
// 716-741; MIT, Copyright (c) David Heinemeier Hansson): muted keeps the bar
// colour and shows the crossed speaker; settings.showPercentage puts the
// volume left of the icon (plan 220).
BarButton {
    id: root

    // Contract (architecture 5.2): every entry component gets these.
    property string pluginId
    property var settings: ({})
    property var screen: null

    readonly property PwNode sink: Pipewire.defaultAudioSink
    readonly property bool ready: sink !== null && sink.ready && sink.audio !== null
    readonly property real volume: ready ? sink.audio.volume : 0
    readonly property bool muted: ready ? sink.audio.muted : true
    readonly property real step: typeof settings.step === "number" && settings.step > 0 ? settings.step : 0.05

    glyph: muted || volume <= 0 ? "\ueee8" : volume >= 0.67 ? "\uf028" : volume >= 0.34 ? "\uf027" : "\uf026"
    text: ready && settings.showPercentage === true ? Math.round(volume * 100) + "%" : ""

    onClicked: button => {
        if (button === Qt.MiddleButton) {
            if (ready)
                sink.audio.muted = !sink.audio.muted;
            return;
        }
        if (button === Qt.LeftButton)
            Quickshell.execDetached(["qs", "ipc", "--pid", String(Quickshell.processId), "call", "panel", "toggle", root.pluginId]);
    }
    onScrolled: steps => {
        if (ready)
            sink.audio.volume = Math.max(0, Math.min(1, sink.audio.volume + steps * step));
    }

    // Binds the sink so its audio properties are live.
    PwObjectTracker {
        objects: [root.sink]
    }
}
