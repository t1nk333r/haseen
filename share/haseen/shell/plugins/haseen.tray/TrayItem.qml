// Adapted from Omarchy shell/plugins/bar/widgets/Tray.qml (TrayItem).
// MIT, Copyright (c) David Heinemeier Hansson.
// haseen: own file, theme tokens, the bar's tooltip (BarTooltip). The
// double-click for Wine items is Omarchy 4.6's (e1266465d, plan 216). No
// hover fill: an iconSize icon in an iconSlot cell and a pointing hand, as
// Omarchy 4.6 draws it (Tray.qml:950-975; plan 220).
import QtQuick
import Quickshell
import Quickshell.Services.SystemTray
import qs.Haseen
import qs.Haseen.Widgets
import "Items.js" as Items

// One StatusNotifier item. Left click activates it (or opens the menu of a
// menu-only item), a double-click activates a Wine item again, middle click
// is its secondary action, right press opens its menu, the wheel scrolls it.
Item {
    id: root

    required property SystemTrayItem modelData
    property int extent: Theme.barMetrics.iconSlot

    signal menuRequested(SystemTrayItem item, Item anchor, real x, real y)

    readonly property string tooltip: modelData.tooltipTitle || modelData.title || modelData.id || ""

    implicitWidth: extent
    implicitHeight: extent

    TrayIcon {
        x: Math.round((parent.width - width) / 2)
        y: Math.round((parent.height - height) / 2)
        width: Theme.barMetrics.iconSize
        height: Theme.barMetrics.iconSize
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

    // Hover tooltip; the window exists only while it shows. Apps put whole
    // sentences (or a playing track's lyrics) in the title: it wraps.
    BarTooltip {
        target: root
        shown: mouse.containsMouse
        text: root.tooltip
        maxWidth: Theme.fontSize * 30
    }
}
