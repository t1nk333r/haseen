// Adapted from Omarchy shell/plugins/panels/audio/Panel.qml.
// MIT, Copyright (c) David Heinemeier Hansson.
// haseen: haseen widgets and theme tokens; no MPRIS matching; no keyboard
// cursor; device lists only with a choice to make.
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

    readonly property bool outputMuted: sink !== null && sink.audio !== null && sink.audio.muted
    readonly property real outputVolume: sink !== null && sink.audio !== null ? sink.audio.volume : 0
    readonly property bool inputMuted: source !== null && source.audio !== null && source.audio.muted
    readonly property real inputVolume: source !== null && source.audio !== null ? source.audio.volume : 0

    // Omarchy's audio card is 380 px, its sections 14 px apart
    // (audio/Panel.qml:743,791).
    width: Theme.panelWidth(380)
    spacing: Theme.space(14)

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

    // A section's head: Omarchy's caption, upper case, with the level on the
    // right, dimmed while muted (audio/Panel.qml:879-905).
    component SectionHead: Item {
        id: head

        property string label
        property string level: ""
        property bool muted: false

        width: root.width
        implicitHeight: Math.max(caption.implicitHeight, levelText.implicitHeight)

        PanelSectionHeader {
            id: caption

            anchors.left: parent.left
            anchors.verticalCenter: parent.verticalCenter
            text: head.label.toUpperCase()
        }

        Text {
            id: levelText

            anchors.right: parent.right
            anchors.rightMargin: Theme.space(6)
            anchors.verticalCenter: parent.verticalCenter
            visible: head.level !== ""
            textFormat: Text.PlainText
            text: head.level
            color: Theme.dim(Theme.foreground)
            opacity: head.muted ? 0.5 : 1.0
            font.family: Theme.fontFamily
            font.pixelSize: Theme.font.caption
            font.bold: true
        }
    }

    // An output or input device (SinkRow/SourceRow, :1110-1229): a 22 px glyph
    // column at title size, the name in body, bold and on the selected fill
    // when it is the default.
    component DeviceRow: CursorSurface {
        id: row

        required property var node
        property string glyph

        signal activated

        width: root.width
        implicitHeight: inner.implicitHeight + Theme.spacing.xl
        hasCursor: mouse.containsMouse

        Row {
            id: inner

            anchors.left: parent.left
            anchors.right: parent.right
            anchors.verticalCenter: parent.verticalCenter
            anchors.leftMargin: Theme.space(6)
            anchors.rightMargin: Theme.space(6)
            spacing: Theme.space(8)

            Text {
                width: Theme.space(22)
                anchors.verticalCenter: parent.verticalCenter
                horizontalAlignment: Text.AlignHCenter
                textFormat: Text.PlainText
                text: row.glyph
                color: Theme.foreground
                font.family: Theme.fontFamily
                font.pixelSize: Theme.font.title
            }

            Text {
                width: parent.width - Theme.space(22) - parent.spacing
                anchors.verticalCenter: parent.verticalCenter
                textFormat: Text.PlainText
                text: root.shown(Model.nodeLabel(row.node))
                color: Theme.foreground
                elide: Text.ElideRight
                font.family: Theme.fontFamily
                font.pixelSize: Theme.font.body
                font.bold: row.current
            }
        }

        MouseArea {
            id: mouse

            anchors.fill: parent
            hoverEnabled: true
            cursorShape: Qt.PointingHandCursor
            onClicked: row.activated()
        }
    }

    // The hero: the output's level as a glyph, the title, the level's name,
    // and the switch that mutes the output (:793-868).
    PanelHero {
        iconText: Model.outputGlyph(root.sink, root.outputVolume, root.outputMuted)
        iconOpacity: root.outputMuted ? 0.5 : 1.0
        title: I18n.tr("Audio")
        meta: root.sink !== null && root.sink.audio !== null ? I18n.tr(Model.outputVolumeName(root.outputVolume, root.outputMuted)) : ""
        trailingControl: root.sink !== null && root.sink.audio !== null ? muteSwitch : null
    }

    Component {
        id: muteSwitch

        PanelSwitch {
            id: sw

            checked: !root.outputMuted
            onToggled: root.sink.audio.muted = !root.sink.audio.muted

            PanelToolTip {
                visible: sw.containsMouse
                text: root.outputMuted ? I18n.tr("Unmute") : I18n.tr("Mute")
            }
        }
    }

    Text {
        width: parent.width
        visible: root.sink === null
        wrapMode: Text.WordWrap
        text: I18n.tr("No audio output (is PipeWire running?).")
        color: Theme.dim(Theme.foreground)
        font.family: Theme.fontFamily
        font.pixelSize: Theme.font.body
    }

    PanelSeparator {
        visible: root.sink !== null
    }

    Column {
        width: parent.width
        visible: root.sink !== null
        spacing: Theme.space(6)

        SectionHead {
            label: I18n.tr("Output")
            level: root.outputMuted ? I18n.tr("Muted") : Math.round(root.outputVolume * 100) + "%"
            muted: root.outputMuted
        }

        VolumeRow {
            width: parent.width
            visible: root.sink !== null && root.sink.audio !== null
            audio: root.sink ? root.sink.audio : null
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
    }

    PanelSeparator {
        visible: root.source !== null
    }

    Column {
        width: parent.width
        visible: root.source !== null
        spacing: Theme.space(6)

        SectionHead {
            label: I18n.tr("Input")
            level: root.inputMuted ? I18n.tr("Muted") : Math.round(root.inputVolume * 100) + "%"
            muted: root.inputMuted
        }

        VolumeRow {
            width: parent.width
            visible: root.source !== null && root.source.audio !== null
            audio: root.source ? root.source.audio : null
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
    }

    PanelSeparator {
        visible: root.streams.length > 0
    }

    // Apps: the caption 10 px above the rows (:1077-1098).
    Column {
        width: parent.width
        visible: root.streams.length > 0
        spacing: Theme.space(10)

        SectionHead {
            label: I18n.tr("Apps")
        }

        Repeater {
            model: root.streams

            delegate: VolumeRow {
                required property var modelData

                width: root.width
                audio: modelData.audio
                glyph: "\u{F057E}"
                label: root.shown(Model.streamLabel(modelData))
                detail: Model.streamDetail(modelData)
            }
        }
    }
}
