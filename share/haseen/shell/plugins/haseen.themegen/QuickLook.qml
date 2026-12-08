import QtQuick
import qs.Haseen

// Large in-panel preview of the current local file or Wallhaven thumbnail.
// placeholderPath (Wallhaven's small thumbnail, plan 242) is drawn while
// imagePath (its large one) loads, so browsing never flashes the loading text
// between two pictures that are already on screen.
Item {
    id: root

    property string imagePath: ""
    property string placeholderPath: ""
    readonly property string imageSource: picture.source
    readonly property string placeholderSource: placeholder.source
    property real pixelRatio: 1

    Rectangle {
        anchors.fill: parent
        color: Theme.surface
        radius: Theme.radius
        border.color: Theme.border
        border.width: Theme.borderWidth

        Column {
            anchors.fill: parent
            anchors.margins: Theme.gap * 2
            spacing: Theme.gap

            Item {
                width: parent.width
                height: Math.max(1, parent.height - footer.implicitHeight - parent.spacing)

                Image {
                    id: placeholder

                    anchors.fill: parent
                    source: root.placeholderPath !== "" ? Paths.fileUrl(root.placeholderPath) : ""
                    sourceSize.width: Math.max(1, Math.round(width * root.pixelRatio))
                    sourceSize.height: Math.max(1, Math.round(height * root.pixelRatio))
                    fillMode: Image.PreserveAspectFit
                    asynchronous: true
                    cache: false
                    visible: status === Image.Ready && picture.status !== Image.Ready
                }

                Image {
                    id: picture

                    anchors.fill: parent
                    source: root.imagePath !== "" ? Paths.fileUrl(root.imagePath) : ""
                    sourceSize.width: Math.max(1, Math.round(width * root.pixelRatio))
                    sourceSize.height: Math.max(1, Math.round(height * root.pixelRatio))
                    fillMode: Image.PreserveAspectFit
                    asynchronous: true
                    cache: false
                    visible: status === Image.Ready
                }

                Text {
                    anchors.centerIn: parent
                    text: root.imagePath === "" || picture.status === Image.Error ? I18n.tr("Preview unavailable") : I18n.tr("Loading preview…")
                    color: Theme.subtle(Theme.surface)
                    font.family: Theme.fontFamily
                    font.pixelSize: Theme.font.body
                    visible: picture.status !== Image.Ready && placeholder.status !== Image.Ready
                }
            }

            Text {
                id: footer

                width: parent.width
                text: I18n.tr("Space or Esc closes · h/j/k/l or arrows browse · Enter picks")
                color: Theme.subtle(Theme.surface)
                horizontalAlignment: Text.AlignHCenter
                wrapMode: Text.WordWrap
                font.family: Theme.fontFamily
                font.pixelSize: Theme.font.bodySmall
            }
        }
    }
}
