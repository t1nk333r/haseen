pragma Singleton
import QtQuick

// Shared by every bar tooltip on every bar (BarTooltip.qml): whether one is
// showing, or hid less than `window` ms ago. Then the next one shows at once,
// so sliding along the bar reads each label without waiting on every one, as
// Omarchy's bar does (shell/plugins/bar/Bar.qml, v4.6.0-rc2, lines 1617-1671;
// MIT, Copyright (c) David Heinemeier Hansson; plan 220).
QtObject {
    readonly property int delay: 400
    readonly property int window: 400
    property int showing: 0
    property real lastHidden: 0

    function warm(): bool {
        return showing > 0 || Date.now() - lastHidden < window;
    }

    function shown(): void {
        showing += 1;
    }

    function hidden(): void {
        showing = Math.max(0, showing - 1);
        lastHidden = Date.now();
    }
}
