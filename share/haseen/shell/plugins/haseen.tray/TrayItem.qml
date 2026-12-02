// Adapted from Omarchy shell/plugins/bar/widgets/Tray.qml (TrayItem).
// MIT, Copyright (c) David Heinemeier Hansson.
// haseen: own file, theme tokens, haseen's popup tooltip. The double-click
// for Wine items is Omarchy 4.6's (e1266465d, plan 216).
import QtQuick
import Quickshell
import Quickshell.Services.SystemTray
import qs.Haseen
import "Items.js" as Items

// One StatusNotifier item. Left click activates it (or opens the menu of a
// menu-only item), a double-click activates a Wine item again, middle click
// is its secondary action, right press opens its menu, the wheel scrolls it.
Item {
    id: root

    required property SystemTrayItem modelData
    property int extent: Theme.fontSize + Theme.gap * 2

    signal menuRequested(SystemTrayItem item, Item anchor, real x, real y)

    readonly property string tooltip: modelData.tooltipTitle || modelData.title || modelData.id || ""

    implicitWidth: extent
    implicitHeight: extent

    Rectangle {
        anchors.fill: parent
        anchors.margins: 3
        radius: Theme.radius
        color: Theme.surfaceAlt
        visible: mouse.containsMouse
    }

    TrayIcon {
        anchors.centerIn: parent
        width: Theme.fontSize + 2
        height: Theme.fontSize + 2
        icon: root.modelData.icon
    }

    MouseArea {
        id: mouse

        anchors.fill: parent
        acceptedButtons: Qt.LeftButton | Qt.RightButton | Qt.MiddleButton
        hoverEnabled: true
        cursorShape: Qt.PointingHandCursor
        onPressed: event => {
            if (event.button === Qt.RightButton)
                root.menuRequested(root.modelData, root, event.x, event.y);
        }
        onClicked: event => {
            if (event.button === Qt.RightButton)
                return;
            if (event.button === Qt.MiddleButton)
                root.modelData.secondaryActivate();
            else if (root.modelData.onlyMenu)
                root.menuRequested(root.modelData, root, event.x, event.y);
            else
                root.modelData.activate();
        }
        // A double-click's second click lands here, not in onClicked; Wine
        // needs it to see a double-click (Omarchy #18597, plan 216).
        onDoubleClicked: event => {
            if (event.button === Qt.LeftButton && Items.activatesOnDoubleClick(root.modelData))
                root.modelData.activate();
        }
        onWheel: event => root.modelData.scroll(event.angleDelta.y, false)
    }

    // Hover tooltip; the window exists only while hovered.
    LazyLoader {
        active: mouse.containsMouse && root.tooltip !== ""

        PopupWindow {
            readonly property string pos: Config.barPosition
            readonly property int away: pos === "bottom" ? Edges.Top : pos === "left" ? Edges.Right : pos === "right" ? Edges.Left : Edges.Bottom

            visible: true
            color: "transparent"
            anchor.item: root
            anchor.edges: away
            anchor.gravity: away
            anchor.margins.top: pos === "top" ? Theme.gap : 0
            anchor.margins.bottom: pos === "bottom" ? Theme.gap : 0
            anchor.margins.left: pos === "left" ? Theme.gap : 0
            anchor.margins.right: pos === "right" ? Theme.gap : 0
            implicitWidth: Math.ceil(label.width) + Theme.gap * 2
            implicitHeight: Math.ceil(label.implicitHeight) + Theme.gap * 2

            Rectangle {
                anchors.fill: parent
                color: Theme.surface
                radius: Theme.radius
                border.width: Theme.borderWidth
                border.color: Theme.border

                Text {
                    id: label

                    anchors.centerIn: parent
                    // Apps put whole sentences (or a playing track's lyrics)
                    // in the title; wrap them instead of a screen-wide popup.
                    width: Math.min(implicitWidth, Theme.fontSize * 30)
                    wrapMode: Text.Wrap
                    text: root.tooltip
                    textFormat: Text.PlainText
                    color: Theme.foreground
                    font.family: Theme.fontFamily
                    font.pixelSize: Theme.font.body
                }
            }
        }
    }
}
