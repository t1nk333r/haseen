// Adapted from Omarchy shell/plugins/menu/Menu.qml (its empty state).
// MIT, Copyright (c) David Heinemeier Hansson.
// haseen: theme tokens from qs.Haseen.
import QtQuick
import qs.Haseen

// What Omarchy's menu, clipboard and emoji cards show when nothing matches
// (Menu.qml:1672-1697, Clipboard.qml:586-607, Emojis.qml:316-337): a glyph
// at display-large size in the selected-text colour at 0.8 over one line of
// title-size text at 0.7, centred. Place it with anchors.centerIn.
Column {
    id: root

    property string glyph: "\u{f0209}"
    property string text: ""

    spacing: MenuMetrics.space(8)

    Text {
        width: root.width
        text: root.glyph
        textFormat: Text.PlainText
        color: Theme.menu.selectedText
        opacity: 0.8
        horizontalAlignment: Text.AlignHCenter
        font.family: Theme.font.menuFamily
        font.pixelSize: Theme.font.displayLarge
    }

    Text {
        width: root.width
        text: root.text
        textFormat: Text.PlainText
        color: Theme.menu.text
        opacity: 0.7
        horizontalAlignment: Text.AlignHCenter
        elide: Text.ElideRight
        font.family: Theme.font.menuFamily
        font.pixelSize: Theme.font.title
    }
}
