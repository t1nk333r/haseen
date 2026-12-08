import QtQuick
import Quickshell
import Quickshell.Services.Notifications
import Quickshell.Widgets
import qs.Haseen
import qs.Haseen.Widgets
import "../../Haseen/BorderGeometry.js" as Geometry

// One notification: its mark, summary, body, time and buttons. As a popup it
// times out on its own (paused while hovered) and drops in from above; in
// the panel it stays.
//
// Drawn as haseen.pager's card, which is Omarchy 4.6's toast
// (shell/plugins/notifications/Toast.qml at v4.6.0-rc2, MIT, Copyright (c)
// David Heinemeier Hansson; plan 221): the [notifications] surface and its
// border spec, gradient included and the same for a critical card; 12 px
// sides, 10 px above and below a body and 7 px without; a 40 px mark; the
// title at font.title, bold, up to three lines; the body at the same size a
// shade darker; the time darker still at bodySmall; a close mark only under
// the pointer; and the buttons as a hairline-split bar along the bottom
// edge. The theme's font throughout (one font, plan 141), where Omarchy sets
// "Liberation Sans" for the title and body.
Rectangle {
    id: card

    required property var notification
    property bool popup: false
    // ms until the popup hides itself; 0 = never.
    property int timeout: 0
    // When it arrived (Date.now()), for the time in its headline.
    property double arrived: 0
    // The clock ago() reads, moved on while the card shows (plan 234).
    property double now: Date.now()
    onVisibleChanged: {
        if (visible)
            now = Date.now();
    }

    signal expired
    signal activated
    signal closeClicked

    readonly property bool critical: notification && notification.urgency === NotificationUrgency.Critical
    readonly property bool hasBody: notification ? notification.body !== "" : false
    readonly property bool hovered: hover.hovered
    readonly property color textColor: Theme.notifications.text
    readonly property color dimColor: Qt.darker(textColor, 1.4)
    readonly property color bodyColor: Qt.darker(textColor, 1.15)
    readonly property color accentColor: critical ? Theme.urgent : (notification && notification.urgency === NotificationUrgency.Low ? dimColor : Theme.notifications.countdown)
    // A file the sender names (a bare path as a file URL: IconImage would
    // read it inside qrc:), else an icon theme name. Never another URL: an
    // https icon would tell the sender who saw the toast, and when.
    readonly property string iconSource: {
        const icon = notification ? notification.appIcon : "";
        if (icon === "")
            return "";
        if (icon.startsWith("/"))
            return "file://" + icon;
        return icon.startsWith("file://") ? icon : Quickshell.iconPath(icon, true);
    }
    // The image hint, by the same rule: Quickshell serves image-data as an
    // image:// URL it owns, but image-path is the sender's string, passed on.
    readonly property string imageSource: {
        const src = notification ? String(notification.image) : "";
        if (src === "")
            return "";
        if (src.startsWith("/"))
            return "file://" + src;
        if (src.startsWith("file://") || src.startsWith("image://"))
            return src;
        return src.indexOf("://") >= 0 ? "" : Quickshell.iconPath(src, true);
    }
    // The "default" action is the card click itself.
    readonly property var deeds: notification ? Array.from(notification.actions).filter(a => a.identifier !== "default") : []

    readonly property var borderSpec: Theme.notifications.borderSpec
    // The widest side, so the content clears a thicker one (plan 224).
    readonly property int borderInset: borderSpec ? Math.max(0, borderSpec.widths ? Geometry.maxWidth(borderSpec.widths) : borderSpec.width || 0) : 0
    // A gradient, or widths that differ per side: a BorderRing, since
    // Rectangle.border paints one even colour (plan 224).
    readonly property bool ringBorder: Geometry.needsOverlay(borderSpec)
    readonly property int paddingX: Theme.space(12)
    readonly property int paddingY: hasBody ? Theme.space(10) : Theme.space(7)
    readonly property int travel: Theme.space(24)
    // The body opens under the pointer, and always in the panel.
    readonly property bool open: !popup || hovered

    // "now" for the first minute, then minutes, then the clock time.
    function ago(): string {
        if (!arrived)
            return "";
        const s = Math.max(0, (now - arrived) / 1000);
        if (s < 50)
            return I18n.tr("now");
        if (s < 3600)
            return I18n.tr("%1m", Math.round(s / 60));
        return Qt.formatDateTime(new Date(arrived), "HH:mm");
    }

    color: Theme.notifications.background
    radius: Theme.radius
    // A flat, even border on the rectangle, a gradient or per-side one as a
    // ring above it, as PanelSurface draws a card.
    border.color: ringBorder ? "transparent" : borderSpec.color
    border.width: ringBorder ? 0 : borderInset
    implicitHeight: borderInset * 2 + paddingY * 2 + Math.max(thumb.height, content.implicitHeight) + bar.height
    // Arriving, a popup drops in from above (against a bottom bar, from
    // below) and fades in: Omarchy's travel, easeOut over 250 ms
    // (notifications/Service.qml:466-471).
    property real arrival: popup ? 0 : 1
    opacity: arrival

    transform: Translate {
        y: (1 - card.arrival) * (Config.barPosition === "bottom" ? card.travel : -card.travel)
    }

    NumberAnimation on arrival {
        running: card.popup
        from: 0
        to: 1
        duration: Theme.duration(250)
        easing.type: Easing.Bezier
        easing.bezierCurve: Theme.easeOut
    }

    // A replaced notification (same id, new text) gets its full time again.
    // restart() only when running: the panel copy has no timer to start.
    function _rearm(): void {
        if (hideTimer.running)
            hideTimer.restart();
    }

    Connections {
        target: card.notification
        function onSummaryChanged() {
            card._rearm();
        }
        function onBodyChanged() {
            card._rearm();
        }
    }

    // A minute is the stamp's finest step.
    // haseen:sample
    Timer {
        interval: 60000
        repeat: true
        running: card.visible && card.arrived > 0
        onTriggered: card.now = Date.now()
    }

    // haseen:ui-timeout
    Timer {
        id: hideTimer

        interval: Math.max(card.timeout, 1)
        repeat: false
        running: card.popup && card.timeout > 0 && !hover.hovered
        onTriggered: card.expired()
    }

    HoverHandler {
        id: hover
    }

    Loader {
        anchors.fill: parent
        active: card.ringBorder
        z: 1

        sourceComponent: BorderRing {
            spec: card.borderSpec
            radius: card.radius
        }
    }

    // Left opens it; right or middle dismisses it, as Omarchy's toast does
    // (shell/plugins/notifications/Toast.qml:630-641, v4.6.0-rc2; plan 234).
    function clickedWith(button: int): void {
        if (button === Qt.LeftButton)
            card.activated();
        else
            card.closeClicked();
    }

    // Below the content, so the close mark and the buttons take their own
    // clicks.
    MouseArea {
        objectName: "cardClick"
        anchors.fill: parent
        z: -1
        acceptedButtons: Qt.LeftButton | Qt.MiddleButton | Qt.RightButton
        cursorShape: Qt.PointingHandCursor
        onClicked: mouse => card.clickedWith(mouse.button)
    }

    Row {
        id: layoutRow

        // Anchored, not placed at x, so a mirrored card (plan 109) puts the
        // mark at the right.
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.top: parent.top
        anchors.leftMargin: card.borderInset + card.paddingX
        anchors.rightMargin: card.borderInset + card.paddingX
        anchors.topMargin: card.borderInset + card.paddingY
        spacing: Theme.space(12)

        // The sender's picture, else its app icon, else the first letter of
        // its app.
        Item {
            id: thumb

            width: Theme.space(40)
            height: width

            Rectangle {
                anchors.fill: parent
                radius: Theme.radius
                visible: !picture.visible && !appIcon.visible
                color: Theme.normalFillFor(card.textColor, card.accentColor, Theme.urgent)

                Text {
                    anchors.centerIn: parent
                    textFormat: Text.PlainText
                    text: String((card.notification && card.notification.appName) || "?").substring(0, 1).toUpperCase()
                    color: card.dimColor
                    font.family: Theme.fontFamily
                    font.pixelSize: Theme.font.body
                    font.weight: Font.DemiBold
                }
            }

            Image {
                id: picture

                anchors.fill: parent
                source: card.imageSource
                visible: source.toString() !== "" && status === Image.Ready
                sourceSize.width: width * 2
                sourceSize.height: height * 2
                fillMode: Image.PreserveAspectCrop
                asynchronous: true
            }

            IconImage {
                id: appIcon

                anchors.fill: parent
                source: card.iconSource
                visible: !picture.visible && card.iconSource !== "" && status === Image.Ready
            }
        }

        Column {
            id: content

            width: layoutRow.width - thumb.width - layoutRow.spacing
            spacing: Theme.space(3)

            Item {
                width: parent.width
                height: Math.max(title.implicitHeight, rightSide.height)

                Text {
                    id: title

                    anchors.left: parent.left
                    anchors.verticalCenter: parent.verticalCenter
                    width: Math.max(1, parent.width - rightSide.width - Theme.space(8))
                    text: card.notification ? card.notification.summary : ""
                    color: card.textColor
                    elide: Text.ElideRight
                    maximumLineCount: card.open ? 8 : 3
                    wrapMode: Text.Wrap
                    // The sender's text, as the body: StyledText would fetch
                    // an <img> source it names.
                    textFormat: Text.PlainText
                    font.family: Theme.fontFamily
                    font.pixelSize: Theme.font.title
                    font.bold: true
                }

                // The time and the close mark share one slot and crossfade.
                Item {
                    id: rightSide

                    anchors.right: parent.right
                    anchors.verticalCenter: title.verticalCenter
                    width: Math.max(stamp.implicitWidth, shut.width)
                    height: Math.max(stamp.implicitHeight, shut.height)

                    Text {
                        id: stamp

                        anchors.centerIn: parent
                        text: card.ago()
                        color: card.dimColor
                        opacity: card.hovered ? 0 : 1
                        visible: opacity > 0.01
                        textFormat: Text.PlainText
                        font.family: Theme.fontFamily
                        font.pixelSize: Theme.font.bodySmall

                        Behavior on opacity {
                            NumberAnimation {
                                duration: Theme.duration(150)
                                easing.type: Easing.InOutQuad
                            }
                        }
                    }

                    Item {
                        id: shut

                        anchors.right: parent.right
                        anchors.verticalCenter: parent.verticalCenter
                        width: closeMark.implicitWidth + Theme.space(6)
                        height: closeMark.implicitHeight
                        enabled: card.hovered
                        opacity: card.hovered ? 1 : 0
                        visible: opacity > 0.01

                        Behavior on opacity {
                            NumberAnimation {
                                duration: Theme.duration(150)
                                easing.type: Easing.InOutQuad
                            }
                        }

                        Text {
                            id: closeMark

                            anchors.centerIn: parent
                            text: "\u{2715}"
                            color: closeArea.containsMouse ? card.textColor : card.dimColor
                            textFormat: Text.PlainText
                            font.family: Theme.fontFamily
                            // fonts-ignore: Omarchy's close mark, caption * 1.44 (Toast.qml:522)
                            font.pixelSize: Math.round(Theme.font.caption * 1.44)
                        }

                        MouseArea {
                            id: closeArea

                            anchors.fill: parent
                            anchors.margins: -Theme.space(3)
                            hoverEnabled: true
                            cursorShape: Qt.PointingHandCursor
                            onClicked: card.closeClicked()
                        }
                    }
                }
            }

            Text {
                width: parent.width
                text: card.notification ? card.notification.body : ""
                visible: card.hasBody
                color: card.bodyColor
                elide: Text.ElideRight
                maximumLineCount: card.open ? 8 : 2
                wrapMode: Text.Wrap
                textFormat: Text.PlainText
                font.family: Theme.fontFamily
                font.pixelSize: Theme.font.title
            }
        }
    }

    // The buttons: a hairline above, equal segments split by hairlines,
    // three to a line, a short last line stretched across.
    Item {
        id: bar

        readonly property int columns: Math.max(1, Math.min(3, card.deeds.length))
        readonly property int rows: Math.ceil(card.deeds.length / columns)
        readonly property real rule: 1
        readonly property color ruleColor: Qt.rgba(card.dimColor.r, card.dimColor.g, card.dimColor.b, 0.35)
        readonly property real segmentHeight: Theme.spacing.controlHeight + Theme.space(6)

        anchors.left: parent.left
        anchors.right: parent.right
        anchors.bottom: parent.bottom
        anchors.leftMargin: card.borderInset
        anchors.rightMargin: card.borderInset
        anchors.bottomMargin: card.borderInset
        height: card.deeds.length > 0 ? rows * (rule + segmentHeight) : 0
        visible: height > 0

        Repeater {
            model: card.deeds

            delegate: Item {
                id: segment

                required property var modelData
                required property int index

                readonly property int line: Math.floor(index / bar.columns)
                readonly property int slot: index % bar.columns
                readonly property int perLine: line < bar.rows - 1 ? bar.columns : card.deeds.length - line * bar.columns
                readonly property real start: Math.round(slot * bar.width / perLine)

                width: Math.round((slot + 1) * bar.width / perLine) - start
                height: bar.rule + bar.segmentHeight
                x: card.LayoutMirroring.enabled ? bar.width - start - width : start
                y: line * height

                Rectangle {
                    anchors.fill: parent
                    anchors.topMargin: bar.rule
                    anchors.leftMargin: segment.slot > 0 ? bar.rule : 0
                    color: segmentArea.containsMouse ? Theme.hoverFillFor(card.textColor, Theme.accent, Theme.urgent) : "transparent"
                }

                Rectangle {
                    width: parent.width
                    height: bar.rule
                    color: bar.ruleColor
                }

                Rectangle {
                    visible: segment.slot > 0
                    anchors.left: parent.left
                    anchors.top: parent.top
                    anchors.bottom: parent.bottom
                    width: bar.rule
                    color: bar.ruleColor
                }

                Text {
                    anchors.centerIn: parent
                    anchors.verticalCenterOffset: bar.rule / 2
                    width: Math.min(implicitWidth, parent.width - Theme.space(8))
                    text: segment.modelData.text
                    color: segmentArea.containsMouse ? card.textColor : card.bodyColor
                    elide: Text.ElideRight
                    horizontalAlignment: Text.AlignHCenter
                    textFormat: Text.PlainText
                    font.family: Theme.fontFamily
                    font.pixelSize: Theme.font.body
                }

                MouseArea {
                    id: segmentArea

                    anchors.fill: parent
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    onClicked: segment.modelData.invoke()
                }
            }
        }
    }
}
