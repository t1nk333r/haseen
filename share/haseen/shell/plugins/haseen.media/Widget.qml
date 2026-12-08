import QtQuick
import Quickshell
import Quickshell.Services.Mpris
import qs.Haseen
import qs.Haseen.Widgets
import "Media.js" as Media

// Now playing over MPRIS (Quickshell.Services.Mpris, D-Bus signals only).
// Shows the playing player, else a paused one; takes no room without a
// player, or while that player has no title and no artist (Omarchy's
// BarWidget.qml:14,27; plan 243). A label the bar cut, or a vertical bar's
// lone glyph, has the whole label as its hover text (BarWidget.qml:107).
// Left click toggles play/pause, a right or middle click opens the
// haseen.media panel (plan 078), wheel up/down = previous/next. In a
// vertical bar only the play/pause glyph shows. Paused keeps the bar colour:
// the glyph says it (plan 220).
BarButton {
    id: root

    // Contract (architecture 5.2): every entry component gets these.
    property string pluginId
    property var settings: ({})
    property var screen: null

    readonly property var players: Mpris.players.values
    readonly property MprisPlayer player: {
        const i = Media.pickIndex(players.map(p => ({
                    isPlaying: p.isPlaying,
                    stopped: p.playbackState === MprisPlaybackState.Stopped
                })));
        return i >= 0 ? players[i] : null;
    }
    readonly property bool hasTrack: player !== null && Media.hasTrack(player.trackTitle, player.trackArtist)
    readonly property string full: player ? Media.label(player.trackTitle, player.trackArtist, player.identity, settings.showArtist !== false) : ""

    glyph: player && player.isPlaying ? "\uf04c" : "\uf04b"
    text: vertical ? "" : Media.truncate(full, typeof settings.maxLength === "number" ? settings.maxLength : 40)
    // Playing or paused, the bar's colour: the glyph says which.
    color: Theme.barForeground
    visible: hasTrack
    implicitWidth: hasTrack ? contentWidth : 0
    readonly property string barTooltip: hasTrack && (vertical || text !== full) ? full : ""

    onClicked: button => {
        if (button === Qt.LeftButton) {
            if (player && player.canTogglePlaying)
                player.togglePlaying();
            return;
        }
        Quickshell.execDetached(["qs", "ipc", "--pid", String(Quickshell.processId), "call", "panel", "toggle", root.pluginId]);
    }
    onScrolled: steps => {
        if (!player)
            return;
        if (steps > 0 && player.canGoPrevious)
            player.previous();
        else if (steps < 0 && player.canGoNext)
            player.next();
    }
}
