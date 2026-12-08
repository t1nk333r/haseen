import QtQuick
import qs.Haseen
import qs.Haseen.Widgets

// Recent notifications, newest first, with do-not-disturb and clear. Reads
// the running haseen.notifications service through the role registry; the
// list lives in memory only. Open with `haseen shell ipc panel toggle haseen.notifications`.
Column {
    id: root

    // Contract (architecture 5.2): every entry component gets these.
    property string pluginId
    property var settings: ({})
    property var screen: null

    readonly property var service: {
        const entry = Plugins.roles.notifications;
        return entry && entry.id === root.pluginId ? entry.instance : null;
    }
    readonly property var items: service ? service.history.slice().reverse() : []

    // As wide as a popup, scaled with the font, less what PanelSurface adds
    // around it, as its sibling panels are sized (plan 234).
    width: Theme.panelWidth(typeof settings.width === "number" && settings.width >= 200 ? settings.width : 380)
    spacing: Theme.gap

    Item {
        width: parent.width
        height: Theme.fontSize * 2

        Text {
            anchors.left: parent.left
            anchors.verticalCenter: parent.verticalCenter
            text: root.service && root.service.dnd ? I18n.tr("Notifications (do not disturb)") : I18n.tr("Notifications")
            color: Theme.accent
            font.family: Theme.fontFamily
            font.pixelSize: Theme.font.title
        }

        Row {
            anchors.right: parent.right
            height: parent.height
            visible: root.service !== null

            // Theme.foreground, not the bar's colour: on a transparent bar
            // that one can match the panel.
            BarButton {
                height: parent.height
                color: Theme.foreground
                glyph: root.service && root.service.dnd ? "\uf1f6" : "\uf0f3"
                highlighted: root.service !== null && root.service.dnd
                onClicked: root.service.toggleDnd()
            }

            BarButton {
                height: parent.height
                color: Theme.foreground
                glyph: "\uf1f8"
                visible: root.items.length > 0
                onClicked: root.service.clear()
            }
        }
    }

    Text {
        width: parent.width
        visible: root.items.length === 0
        text: root.service ? I18n.tr("No notifications") : I18n.tr("The notification service is not running")
        color: Theme.muted
        horizontalAlignment: Text.AlignHCenter
        font.family: Theme.fontFamily
        font.pixelSize: Theme.font.body
    }

    Flickable {
        width: parent.width
        height: Math.min(list.implicitHeight, Theme.fontSize * 40)
        visible: root.items.length > 0
        contentHeight: list.implicitHeight
        clip: true
        boundsBehavior: Flickable.StopAtBounds

        Column {
            id: list

            width: parent.width
            spacing: Theme.gap

            Repeater {
                model: root.items

                delegate: NotificationCard {
                    required property var modelData

                    notification: modelData
                    arrived: root.service ? root.service.arrivals[modelData.id] || 0 : 0
                    width: list.width
                    onActivated: root.service.invokeDefault(modelData)
                    onCloseClicked: root.service.dismiss(modelData)
                }
            }
        }
    }
}
