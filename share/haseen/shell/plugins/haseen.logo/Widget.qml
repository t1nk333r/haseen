import QtQuick
import Quickshell
import qs.Haseen
import qs.Haseen.Widgets

// haseen.logo: the selected mark (Branding, `haseen branding mark`) as a bar
// cell; a left click toggles the menu (top level unless settings.menu names a
// path), as Omarchy's bar logo does. On by default, first in bar.left (plan
// 070, owner-approved). At the bar's icon size in an iconSlot cell, as
// Omarchy's menu mark (shell/plugins/menu/BarWidget.qml, v4.6.0-rc2; MIT,
// Copyright (c) David Heinemeier Hansson; plan 220), so it is no bigger than
// the icons beside it.
BarButton {
    id: root

    // Contract (architecture 5.2): every entry component gets these.
    property string pluginId
    property var settings: ({})
    property var screen: null

    readonly property string menuPath: typeof settings.menu === "string" ? settings.menu : ""

    implicitWidth: vertical ? Config.barThickness : Math.max(slotSize, Math.ceil(mark.width + slotSize - Theme.barMetrics.iconSize))
    implicitHeight: vertical ? slotSize : (parent ? parent.height : Config.barThickness)

    onClicked: button => {
        if (button === Qt.LeftButton)
            Quickshell.execDetached(["qs", "ipc", "--pid", String(Quickshell.processId), "call", "menu", "toggle", menuPath]);
    }

    BrandImage {
        id: mark

        anchors.centerIn: parent
        height: Theme.barMetrics.iconSize
        scale: root.pressScale
        path: Branding.symbolicPath
        // barForeground: readable on a transparent bar too.
        color: root.color
    }
}
