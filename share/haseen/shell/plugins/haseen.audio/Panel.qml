// Adapted from Omarchy shell/plugins/panels/audio/Panel.qml.
// MIT, Copyright (c) David Heinemeier Hansson.
// haseen: own layout on haseen widgets and theme tokens; no MPRIS matching.
// Unplugged devices left out after Omarchy eda4adb32 (#18725), plan 216.
import QtQuick
import Quickshell.Io
import Quickshell.Services.Pipewire
import qs.Haseen
import qs.Haseen.Widgets
import "Model.js" as Model

// Audio panel: output volume and mute, output device, input volume and mute,
// input device, per-app playback volumes. Everything is PipeWire property
// bindings (Quickshell.Services.Pipewire); only port availability, which
// PipeWire's nodes do not carry, is read from pactl every 5 s while the panel
// is open. Open with `haseen shell ipc panel toggle haseen.audio` or a bar
// click.
Column {
    id: root

    // Contract (architecture 5.2): every entry component gets these.
    property string pluginId
    property var settings: ({})
    property var screen: null

    readonly property var nodes: Pipewire.nodes ? Pipewire.nodes.values : []
    readonly property var sink: Pipewire.defaultAudioSink
    readonly property var source: Pipewire.defaultAudioSource
    readonly property var sinks: Model.sinks(nodes)
    readonly property var sources: Model.sources(nodes)
    readonly property var streams: Model.streams(nodes)
    // Port availability by node name (omarchy-audio-sink-availability): a
    // device whose ports are all unplugged, such as a headset microphone with
    // nothing in the jack, stays out of the device lists. Empty until the
    // first answer, so nothing is hidden on a guess.
    property var sinkAvailability: ({})
    property var sourceAvailability: ({})
    readonly property var shownSinks: Model.availableDevices(sinks, sinkAvailability, sink)
    readonly property var shownSources: Model.availableDevices(sources, sourceAvailability, source)
    readonly property string availabilityCommand: Paths.haseenPath + "/omarchy/bin/omarchy-audio-sink-availability"

    width: Theme.fontSize * 26
    spacing: Theme.gap

    // A device or app name from PipeWire as it is; only the model's own
    // fallbacks ("Unknown", "Stream") are interface text to translate.
    function shown(label: string): string {
        return label === "Unknown" || label === "Stream" ? I18n.tr(label) : label;
    }

    // Binds every listed node so audio, nickname and properties are live.
    PwObjectTracker {
        objects: root.sinks.concat(root.sources, root.streams)
    }

    // Test hook (settings.debugIpc): read the panel's view of the graph.
    // Read-only: smoke runs must never change the owner's audio.
    IpcHandler {
        target: "haseen.audio"
        enabled: root.settings.debugIpc === true

        function state(): string {
            return JSON.stringify({
                sink: root.sink ? root.sink.name : null,
                source: root.source ? root.source.name : null,
                sinks: root.sinks.map(n => Model.nodeLabel(n)),
                sources: root.sources.map(n => Model.nodeLabel(n)),
                shownSinks: root.shownSinks.map(n => Model.nodeLabel(n)),
                shownSources: root.shownSources.map(n => Model.nodeLabel(n)),
                streams: root.streams.map(n => Model.streamLabel(n))
            });
        }
    }

    Process {
        id: sinkAvailabilityProc

        command: [root.availabilityCommand]
        stdout: StdioCollector {
            onStreamFinished: root.sinkAvailability = Model.parseAvailability(text)
        }
    }

    Process {
        id: sourceAvailabilityProc

        command: [root.availabilityCommand, "sources"]
        stdout: StdioCollector {
            onStreamFinished: root.sourceAvailability = Model.parseAvailability(text)
        }
    }

    // Plugging a headset in changes no PipeWire node, so availability is read
    // again every 5 s while the panel shows (it exists only while open).
    // haseen:sample
    Timer {
        interval: 5000
        running: root.visible
        repeat: true
        triggeredOnStart: true
        onTriggered: {
            if (!sinkAvailabilityProc.running)
                sinkAvailabilityProc.running = true;
            if (!sourceAvailabilityProc.running)
                sourceAvailabilityProc.running = true;
        }
    }

    // Omarchy's panel section caption, Ui/PanelSectionHeader.qml (plan 117):
    // bold, caption size, the foreground darkened 1.4 times.
    component SectionLabel: PanelSectionHeader {
        width: root.width
    }

    component DeviceRow: Item {
        id: row

        required property var node
        property string glyph
        property bool current: false

        signal activated

        width: root.width
        height: Math.round(Theme.fontSize * 2.2)

        CursorSurface {
            anchors.fill: parent
            current: row.current
            hasCursor: mouse.containsMouse
        }

        MouseArea {
            id: mouse

            anchors.fill: parent
            hoverEnabled: true
            onClicked: row.activated()
        }

        Glyph {
            id: icon

            anchors.left: parent.left
            anchors.leftMargin: Theme.gap
            anchors.verticalCenter: parent.verticalCenter
            width: Theme.fontSize * 2
            glyph: row.glyph
            color: row.current ? Theme.accent : Theme.foreground
        }

        Text {
            anchors.left: icon.right
            anchors.leftMargin: Theme.gap
            anchors.right: parent.right
            anchors.rightMargin: Theme.gap
            anchors.verticalCenter: parent.verticalCenter
            text: root.shown(Model.nodeLabel(row.node))
            color: Theme.foreground
            elide: Text.ElideRight
            font.family: Theme.fontFamily
            font.pixelSize: Theme.font.body
        }
    }

    Item {
        width: parent.width
        height: Theme.fontSize * 2.2

        Text {
            anchors.left: parent.left
            anchors.verticalCenter: parent.verticalCenter
            text: I18n.tr("Audio")
            color: Theme.accent
            font.family: Theme.fontFamily
            font.pixelSize: Theme.font.title
        }

        Text {
            anchors.right: parent.right
            anchors.verticalCenter: parent.verticalCenter
            visible: root.sink !== null && root.sink.audio !== null
            text: visible ? I18n.tr(Model.outputVolumeName(root.sink.audio.volume, root.sink.audio.muted)) : ""
            color: Theme.muted
            font.family: Theme.fontFamily
            font.pixelSize: Theme.font.bodySmall
        }
    }

    Text {
        width: parent.width
        visible: root.sink === null
        wrapMode: Text.WordWrap
        text: I18n.tr("No audio output (is PipeWire running?).")
        color: Theme.muted
        font.family: Theme.fontFamily
        font.pixelSize: Theme.font.body
    }

    PanelSeparator {
        visible: root.sink !== null
        foreground: Theme.foreground
    }

    SectionLabel {
        visible: root.sink !== null
        text: I18n.tr("Output")
    }

    VolumeRow {
        width: parent.width
        visible: root.sink !== null && root.sink.audio !== null
        audio: root.sink ? root.sink.audio : null
        glyph: Model.sinkGlyph(root.sink)
        label: root.shown(Model.nodeLabel(root.sink))
    }

    Repeater {
        model: root.shownSinks.length > 1 ? root.shownSinks : []

        delegate: DeviceRow {
            required property var modelData

            node: modelData
            glyph: Model.sinkGlyph(modelData)
            current: modelData === root.sink
            onActivated: Pipewire.preferredDefaultAudioSink = modelData
        }
    }

    PanelSeparator {
        visible: root.source !== null
        foreground: Theme.foreground
    }

    SectionLabel {
        visible: root.source !== null
        text: I18n.tr("Input")
    }

    VolumeRow {
        width: parent.width
        visible: root.source !== null && root.source.audio !== null
        audio: root.source ? root.source.audio : null
        glyph: root.source && root.source.audio && root.source.audio.muted ? "\u{F036D}" : Model.sourceGlyph(root.source)
        label: root.shown(Model.nodeLabel(root.source))
    }

    Repeater {
        model: root.shownSources.length > 1 ? root.shownSources : []

        delegate: DeviceRow {
            required property var modelData

            node: modelData
            glyph: Model.sourceGlyph(modelData)
            current: modelData === root.source
            onActivated: Pipewire.preferredDefaultAudioSource = modelData
        }
    }

    PanelSeparator {
        visible: root.streams.length > 0
        foreground: Theme.foreground
    }

    SectionLabel {
        visible: root.streams.length > 0
        text: I18n.tr("Apps")
    }

    Repeater {
        model: root.streams

        delegate: VolumeRow {
            required property var modelData

            width: root.width
            audio: modelData.audio
            glyph: "\u{F075A}"
            label: root.shown(Model.streamLabel(modelData))
            detail: Model.streamDetail(modelData)
        }
    }
}
