import QtQuick

// Notifications held while the screen is shared or recorded (plan 300).
//
// The hold is a quiet of its own beside Do Not Disturb, never a write to the
// `dnd` flag: when the share ends, DND is exactly what it was, because the
// hold never touched it, and a shell that dies mid-share leaves no DND
// behind. The daemon treats `holding` as it treats DND: popups stay away,
// the notification still lands in history, and whatever DND lets through
// (critical urgency, verification codes) gets through the hold too.
//
// The user's word wins for the rest of the share:
//   - turning DND on during it keeps DND on after, since the flag is theirs;
//   - turning DND off during it (or "let everything through", letThrough())
//     ends the hold until the next share starts.
//
// Pure QtQuick, no Quickshell, so tests drive it under the plain `qml`
// engine (tests/test-share-hold.sh). The daemon feeds the inputs:
// `sharing` from ScreenShareWatch, `recording` from Flags.recording.
QtObject {
    id: root

    // The daemon's holdWhileSharing setting.
    property bool enabled: true
    // A portal screencast (xdph) has a consumer.
    property bool sharing: false
    // haseen's own screen recording is running (Flags.recording).
    property bool recording: false
    // The `dnd` flag, read only.
    property bool dnd: false
    // The user let notifications through during this share.
    property bool released: false

    readonly property bool active: enabled && (sharing || recording)
    readonly property bool holding: active && !released
    // Which reason the indicator names: "recording" wins, since a recording
    // keeps what it sees and a share may be a preview nobody watches.
    readonly property string reason: !holding ? "" : recording ? "recording" : "sharing"

    // A new share starts held; an ended one leaves nothing behind.
    onActiveChanged: released = false
    // DND turned off mid-share is the user asking for notifications now.
    onDndChanged: {
        if (active && !dnd)
            released = true;
    }

    // "Let everything through" while held: the indicator's click, the
    // panel's switch, the DND key.
    function letThrough(): void {
        if (holding)
            released = true;
    }
}
