// Adapted from Omarchy shell/plugins/bar/widgets/Tray.qml.
// MIT, Copyright (c) David Heinemeier Hansson.
// haseen: no per-item pin/hide manager. Hovering the chevron or the icons
// reveals the drawer (a short grace hides it after the pointer leaves, as
// Omarchy did); the chevron click pins it open (settings.pinned, saved by
// `haseen bar tray`), so the icons stay visible, and a second click unpins.
// Theme tokens, haseen popups. Omarchy 4.6's sizes and motion (plan 220):
// iconSlot cells with iconSize icons, the drawer opening over 200 ms and
// closing over 135 ms on Theme.easeOut (Tray.qml:28,50-52,259-278,962-966),
// and a chevron that never turns and never lights up (Tray.qml:320-326).
import QtQuick
import Quickshell
import Quickshell.Services.SystemTray
import qs.Haseen
import "Drawer.js" as Drawer
import qs.Haseen.Widgets

// StatusNotifier items in a drawer behind a chevron. Collapsed, only the
// chevron shows; hovering it slides the icons out, clicking it pins them.
// Item clicks: left activates (or opens a menu-only item's menu), middle is
// the secondary action, right opens the item's menu (an app's own, through
// haseen-bar-tray-menu, when it publishes none), the wheel scrolls it.
Item {
    id: root

    // Contract (architecture 5.2): every entry component gets these.
    property string pluginId
    property var settings: ({})
    property var screen: null
    property bool vertical: false

    readonly property bool pinned: settings.pinned === true
    // Passive items ask not to be shown (Omarchy's filter too).
    readonly property var items: SystemTray.items.values.filter(item => item.status !== Status.Passive)
    readonly property int count: items.length
    readonly property int cell: Theme.barMetrics.iconSlot
    // Hover reveal; `lingering` is the grace after the pointer leaves.
    readonly property bool hovered: hover.hovered
    property bool lingering: false
    readonly property bool open: Drawer.isOpen({ pinned, hovered, menuOpen, lingering })
    // 0 collapsed .. 1 open; the reveal animates the drawer's extent.
    property real reveal: open ? 1 : 0
    // Omarchy's drawer opens briskly and closes a little faster.
    readonly property int expandDuration: 200
    readonly property int collapseDuration: 135
    readonly property real iconsExtent: (vertical ? icons.implicitHeight : icons.implicitWidth) * reveal
    readonly property string cli: Paths.haseenPath + "/../../bin/haseen"
    readonly property string trayMenuCommand: Paths.haseenPath + "/../../bin/haseen-bar-tray-menu"

    property var menuItem: null
    property Item menuAnchor: null
    property bool menuOpen: false

    Behavior on reveal {
        NumberAnimation {
            duration: Theme.duration(root.open ? root.expandDuration : root.collapseDuration)
            easing.type: Easing.Bezier
            easing.bezierCurve: Theme.easeOut
        }
    }

    // No tray items: nothing to reveal, so no chevron either.
    visible: count > 0
    implicitWidth: count === 0 ? 0 : vertical ? cell : cell + iconsExtent
    // The bar slot sets the real size; this is only the natural one, and
    // reading the parent here would feed the slot's size back into itself.
    implicitHeight: vertical ? cell + iconsExtent : Config.barThickness

    function releaseHold(): void {
        if (Drawer.startsGrace({ pinned, hovered, menuOpen })) {
            lingering = true;
            grace.restart();
        }
    }

    onHoveredChanged: {
        if (hovered) {
            grace.stop();
            lingering = false;
        } else {
            releaseHold();
        }
    }
    onMenuOpenChanged: if (!menuOpen)
        releaseHold()

    // haseen:ui-timeout
    Timer {
        id: grace

        interval: 400
        repeat: false
        onTriggered: root.lingering = false
    }

    HoverHandler {
        id: hover
    }

    function togglePinned(): void {
        const next = !pinned;
        if (!next)
            menuOpen = false;
        Config.setRuntime(["plugins", pluginId, "settings", "pinned"], next);
        Quickshell.execDetached([cli, "bar", "tray", next ? "pin" : "unpin", "--no-apply"]);
    }

    function openMenu(item: var, anchor: Item, x: real, y: real): void {
        // Apps that draw their own context menu (Windows apps under Wine)
        // publish no D-Bus menu, and Quickshell shows only D-Bus menus: ask
        // the app for its own (Omarchy #18597, plan 216).
        if (!item.hasMenu) {
            Quickshell.execDetached([trayMenuCommand, item.id]);
            return;
        }
        // Items without a DBus menu model fall back to their own platform
        // menu (the shell runs in QApplication mode for this).
        if (!item.menu) {
            const p = anchor.mapToItem(QsWindow.window.contentItem, x, y);
            item.display(QsWindow.window, p.x, p.y);
            return;
        }
        // Close first: the menu resets its submenu stack before the opener's
        // root changes to the new item.
        menuOpen = false;
        menuItem = item;
        menuAnchor = anchor;
        menuOpen = true;
    }

    // Icons sit before the chevron (left of it, or above it when vertical),
    // so opening the tray pushes away from the rest of its section.
    Item {
        id: clipper

        x: 0
        y: 0
        width: root.vertical ? root.width : root.iconsExtent
        height: root.vertical ? root.iconsExtent : root.height
        clip: true
        visible: root.reveal > 0

        Grid {
            id: icons

            anchors.right: root.vertical ? undefined : parent.right
            anchors.bottom: root.vertical ? parent.bottom : undefined
            anchors.verticalCenter: root.vertical ? undefined : parent.verticalCenter
            columns: root.vertical ? 1 : Math.max(1, root.count)

            Repeater {
                model: root.items

                delegate: TrayItem {
                    extent: root.cell
                    onMenuRequested: (item, anchor, x, y) => root.openMenu(item, anchor, x, y)
                }
            }
        }
    }

    BarButton {
        id: chevron

        objectName: "trayChevron"
        x: root.vertical ? 0 : root.iconsExtent
        y: root.vertical ? root.iconsExtent : 0
        width: root.vertical ? root.width : root.cell
        height: root.vertical ? root.cell : root.height
        inBar: true
        vertical: root.vertical
        // Points where the icons appear, open or not, pinned or not.
        glyph: root.vertical ? "\uf077" : "\uf053"
        onClicked: button => {
            if (button === Qt.LeftButton)
                root.togglePinned();
        }
    }

    TrayMenu {
        trayItem: root.menuItem
        anchorItem: root.menuAnchor
        open: root.menuOpen
        onCloseRequested: root.menuOpen = false
    }
}
