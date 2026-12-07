// Adapted from Omarchy shell/Ui/FilterInput.qml. MIT, Copyright (c) David
// Heinemeier Hansson.
// haseen: the theme's font, size and colour by default.
import QtQuick
import qs.Haseen

// The search line of a keyboard-driven panel: the launcher, clipboard, emoji
// and image pickers (plan 219). A TextInput, because Qt hands input-method
// text (fcitx5 composing Japanese, Chinese, Korean or Arabic) only to
// text-input items; a Text fed by Keys.onPressed never receives it.
//
// It is append-only: the panel owns Left and Right, so the caret stays hidden
// at the end and nothing is ever selected (FilterInput.qml:21-25). Every key
// reaches `keyHandler` first (the panel's list); what that leaves unaccepted
// is typed here. Alt and Super chords are shortcuts, never text.
TextInput {
    id: root

    property Item keyHandler: null

    focus: true
    clip: true
    color: Theme.foreground
    font.family: Theme.fontFamily
    font.pixelSize: Theme.font.body
    Keys.priority: Keys.BeforeItem
    Keys.forwardTo: keyHandler ? [keyHandler] : []
    Keys.onPressed: event => {
        if (event.modifiers & (Qt.AltModifier | Qt.MetaModifier))
            event.accepted = true;
    }

    // An empty delegate holds the caret hidden; cursorVisible returns on focus.
    cursorDelegate: Item {}
    onCursorPositionChanged: if (cursorPosition !== length) cursorPosition = length
    onSelectedTextChanged: if (selectedText) deselect()
}
