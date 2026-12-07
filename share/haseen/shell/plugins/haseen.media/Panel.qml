import QtQuick
import Quickshell.Services.Mpris
import qs.Haseen
import qs.Haseen.Widgets
import "Media.js" as Media

// haseen.media panel (plan 078): cover art, title, artist and album, a seek
// bar, previous / play-pause / next, shuffle and repeat, the player's own
// volume, and a switcher when several players are on the bus. Everything is
// a Quickshell.Services.Mpris property binding (D-Bus signals); a control the
// player does not offer is hidden (Media.controls). Cover art follows plan
// 010's remote-image rule (Media.artSource): local art always, https art
// only with the remoteArt setting (off by default), else a themed
// placeholder. The host loads the panel only while it is open. Open it with
// a right or middle click on the bar's media label or
// `haseen shell ipc panel toggle haseen.media`.
Column {
    id: root

    // Contract (architecture 5.2): every entry component gets these.
    property string pluginId
    property var settings: ({})
    property var screen: null

    readonly property var players: Mpris.players.values
    // D-Bus name of the player picked in the switcher, for as long as the
    // panel is open; "" follows the bar's pick (playing, else paused).
    property string chosen: ""
    readonly property int index: Media.selectIndex(players.map(p => ({
                dbusName: p.dbusName,
                isPlaying: p.isPlaying,
                stopped: p.playbackState === MprisPlaybackState.Stopped
            })), chosen)
    readonly property MprisPlayer player: index >= 0 ? players[index] : null
    readonly property var labels: Media.playerLabels(players.map(p => ({
                identity: p.identity,
                dbusName: p.dbusName
            })))
    readonly property var controls: Media.controls(player ? {
        canControl: player.canControl,
        canGoPrevious: player.canGoPrevious,
        canGoNext: player.canGoNext,
        canTogglePlaying: player.canTogglePlaying,
        canSeek: player.canSeek,
        lengthSupported: player.lengthSupported,
        positionSupported: player.positionSupported,
        length: player.length,
        shuffleSupported: player.shuffleSupported,
        loopSupported: player.loopSupported,
        volumeSupported: player.volumeSupported
    } : null)
    readonly property string art: player ? Media.artSource(player.trackArtUrl, settings.remoteArt === true) : ""
    readonly property string title: player ? (String(player.trackTitle || "").trim() || player.identity) : ""
    // Quickshell reports `position` extrapolated from the last D-Bus value
    // but only re-reads it when positionChanged() is emitted; the tick below
    // does that, so a tick costs no D-Bus call.
    readonly property real position: player && controls.time ? player.position : 0
    readonly property bool ticking: player !== null && player.isPlaying && controls.time

    // A card as wide as Omarchy's audio panel, 380 px, rows 14 px apart
    // (plan 222; Omarchy has no media panel of its own).
    width: Theme.panelWidth(380)
    spacing: Theme.space(14)

    // A player's name as MPRIS gives it; only the model's own fallback
    // ("Player") is interface text.
    function shown(label: string): string {
        return label === "Player" ? I18n.tr("Player") : label;
    }

    function choose(i: int): void {
        if (i >= 0 && i < players.length)
            chosen = players[i].dbusName;
    }

    function seek(fraction: real): void {
        if (player && controls.seek)
            player.position = fraction * player.length;
    }

    function setVolume(v: real): void {
        if (player && controls.volume)
            player.volume = Math.max(0, Math.min(1, v));
    }

    function toggleShuffle(): void {
        if (player && controls.shuffle)
            player.shuffle = !player.shuffle;
    }

    function cycleLoop(): void {
        if (player && controls.loop)
            player.loopState = Media.nextLoop(player.loopState);
    }

    // The seek bar's clock: one positionChanged() a second while the panel
    // is open and the player plays a track with a length (plan 078). The
    // panel exists only while open, so nothing ticks behind a closed one;
    // single-shot, re-armed from onTriggered while `ticking` holds.
    // haseen:ui-timeout
    Timer {
        id: tick

        interval: 1000
        repeat: false
        running: root.ticking
        onTriggered: {
            if (!root.ticking)
                return;
            root.player.positionChanged();
            tick.restart();
        }
    }

    // Secondary text, as Omarchy's panels draw it: the foreground darkened.
    readonly property color subtle: Qt.darker(Theme.foreground, 1.5)

    // A transport button: Omarchy's borderless action button at title size.
    component Control: PanelActionButton {
        fontSize: Theme.font.title
    }

    // The hero: a note, the title, and the player when there is one.
    PanelHero {
        iconText: "\u{F075A}"
        iconOpacity: root.player !== null && root.player.isPlaying ? 1.0 : 0.5
        title: I18n.tr("Media")
        meta: root.players.length === 1 && root.labels.length > 0 ? root.shown(root.labels[0]) : ""
    }

    Text {
        width: parent.width
        visible: root.player === null
        wrapMode: Text.WordWrap
        text: I18n.tr("Nothing is playing (no MPRIS player on the bus).")
        color: root.subtle
        font.family: Theme.fontFamily
        font.pixelSize: Theme.font.bodySmall
    }

    // The switcher: one pill per player, the shown one filled.
    Flow {
        width: parent.width
        visible: root.players.length > 1
        spacing: Theme.space(6)

        Repeater {
            model: root.labels

            delegate: Pill {
                required property int index
                required property string modelData

                text: root.shown(modelData)
                active: index === root.index
                onClicked: root.choose(index)
            }
        }
    }

    Row {
        visible: root.player !== null
        spacing: Theme.space(14)

        Item {
            id: cover

            width: Theme.space(84)
            height: width

            Rectangle {
                anchors.fill: parent
                radius: Theme.radius
                color: Theme.normalFill
                border.color: Theme.normalBorderColor
                border.width: Theme.normalBorderWidth
                visible: artImage.status !== Image.Ready
            }

            Glyph {
                anchors.centerIn: parent
                visible: artImage.status !== Image.Ready
                glyph: "\uf001"
                color: root.subtle
                font.pixelSize: Theme.font.display
            }

            Image {
                id: artImage

                anchors.fill: parent
                visible: status === Image.Ready
                source: root.art
                asynchronous: true
                fillMode: Image.PreserveAspectCrop
                // Decode at most twice the cell: a player's art can be huge.
                sourceSize.width: cover.width * 2
                sourceSize.height: cover.height * 2
            }
        }

        Column {
            anchors.verticalCenter: parent.verticalCenter
            width: root.width - cover.width - Theme.space(14)
            spacing: Theme.space(2)

            Text {
                width: parent.width
                wrapMode: Text.Wrap
                maximumLineCount: 2
                elide: Text.ElideRight
                textFormat: Text.PlainText
                text: root.title
                color: Theme.foreground
                font.family: Theme.fontFamily
                font.pixelSize: Theme.font.subtitle
                font.bold: true
            }

            Text {
                width: parent.width
                visible: text !== ""
                elide: Text.ElideRight
                textFormat: Text.PlainText
                text: root.player ? String(root.player.trackArtist || "").trim() : ""
                color: Theme.foreground
                font.family: Theme.fontFamily
                font.pixelSize: Theme.font.body
            }

            Text {
                width: parent.width
                visible: text !== ""
                elide: Text.ElideRight
                textFormat: Text.PlainText
                text: root.player ? String(root.player.trackAlbum || "").trim() : ""
                color: root.subtle
                font.family: Theme.fontFamily
                font.pixelSize: Theme.font.bodySmall
            }
        }
    }

    // Time runs left to right in every language (plan 109): the seek bar
    // and its elapsed / length labels keep their places in a mirrored panel.
    Column {
        width: parent.width
        visible: root.controls.time
        spacing: Theme.space(2)
        LayoutMirroring.enabled: false
        LayoutMirroring.childrenInherit: true

        TrackBar {
            width: parent.width
            enabled: root.controls.seek
            live: false
            value: root.player ? Media.fraction(root.position, root.player.length) : 0
            onMoved: v => root.seek(v)
        }

        Item {
            width: parent.width
            height: elapsed.implicitHeight

            Text {
                id: elapsed

                anchors.left: parent.left
                text: Media.formatTime(root.position)
                color: root.subtle
                font.family: Theme.fontFamily
                font.pixelSize: Theme.font.bodySmall
            }

            Text {
                anchors.right: parent.right
                text: root.player ? Media.formatTime(root.player.length) : ""
                color: root.subtle
                font.family: Theme.fontFamily
                font.pixelSize: Theme.font.bodySmall
            }
        }
    }

    // The transport keeps previous / play / next in their physical order and
    // glyphs, as players draw them, in a mirrored panel too (plan 109).
    Item {
        width: parent.width
        height: transport.implicitHeight
        visible: root.player !== null
        LayoutMirroring.enabled: false
        LayoutMirroring.childrenInherit: true

        Row {
            id: transport

            anchors.horizontalCenter: parent.horizontalCenter
            spacing: Theme.space(8)

            // Off is the foreground, not muted: off is a state, not disabled.
            Control {
                anchors.verticalCenter: parent.verticalCenter
                visible: root.controls.shuffle
                iconText: "\uf074"
                foreground: root.player && root.player.shuffle ? Theme.accent : Theme.foreground
                tooltipText: I18n.tr("Shuffle")
                onClicked: root.toggleShuffle()
            }

            Control {
                anchors.verticalCenter: parent.verticalCenter
                visible: root.controls.previous
                iconText: "\uf048"
                tooltipText: I18n.tr("Previous track")
                onClicked: root.player.previous()
            }

            // The main control as the active pill draws it: the accent fill
            // with the accent's own text colour, which reads at 3:1 or more.
            Item {
                objectName: "playPause"
                visible: root.controls.playPause
                anchors.verticalCenter: parent.verticalCenter
                implicitWidth: Theme.space(48)
                implicitHeight: Theme.space(34)

                Rectangle {
                    anchors.fill: parent
                    radius: Theme.radius
                    color: Theme.accent
                    opacity: playMouse.containsMouse ? 0.85 : 1
                }

                Glyph {
                    id: playGlyph

                    anchors.centerIn: parent
                    glyph: root.player && root.player.isPlaying ? "\uf04c" : "\uf04b"
                    color: Theme.accentFg
                }

                MouseArea {
                    id: playMouse

                    anchors.fill: parent
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    onClicked: root.player.togglePlaying()
                }
            }

            Control {
                anchors.verticalCenter: parent.verticalCenter
                visible: root.controls.next
                iconText: "\uf051"
                tooltipText: I18n.tr("Next track")
                onClicked: root.player.next()
            }

            Control {
                anchors.verticalCenter: parent.verticalCenter
                visible: root.controls.loop
                iconText: root.player ? Media.loopGlyph(root.player.loopState) : ""
                foreground: root.player && root.player.loopState !== MprisLoopState.None ? Theme.accent : Theme.foreground
                tooltipText: I18n.tr("Repeat")
                onClicked: root.cycleLoop()
            }
        }
    }

    // The player's own volume, as the audio panel's app rows draw it: a
    // 22 px glyph column, the slider, the level at the end, in a cursor row.
    CursorSurface {
        width: parent.width
        height: volumeRow.implicitHeight + Theme.spacing.controlGap
        visible: root.controls.volume
        hasCursor: volumeHover.hovered

        HoverHandler {
            id: volumeHover
        }

        Row {
            id: volumeRow

            anchors.left: parent.left
            anchors.right: parent.right
            anchors.verticalCenter: parent.verticalCenter
            anchors.leftMargin: Theme.space(6)
            anchors.rightMargin: Theme.space(6)
            spacing: Theme.space(8)

            Text {
                id: volumeIcon

                width: Theme.space(22)
                anchors.verticalCenter: parent.verticalCenter
                horizontalAlignment: Text.AlignHCenter
                textFormat: Text.PlainText
                text: Media.volumeGlyph(root.player ? root.player.volume : 0)
                color: Theme.foreground
                font.family: Theme.fontFamily
                font.pixelSize: Theme.font.title
            }

            TrackBar {
                width: parent.width - volumeIcon.width - volumePct.width - parent.spacing * 2
                anchors.verticalCenter: parent.verticalCenter
                value: root.player ? root.player.volume : 0
                onMoved: v => root.setVolume(v)
            }

            Text {
                id: volumePct

                width: Theme.space(36)
                anchors.verticalCenter: parent.verticalCenter
                horizontalAlignment: Text.AlignRight
                textFormat: Text.PlainText
                text: Math.round((root.player ? root.player.volume : 0) * 100) + "%"
                color: root.subtle
                font.family: Theme.fontFamily
                font.pixelSize: Theme.font.caption
                font.bold: true
            }
        }
    }
}
