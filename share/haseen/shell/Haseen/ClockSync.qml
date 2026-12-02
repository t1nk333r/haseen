pragma Singleton

import QtQuick
import Quickshell
import Quickshell.Io

// `haseen shell ipc clock resync`: every clock in the shell re-reads the time
// and arms its next tick from now. A SystemClock counts down on the monotonic
// clock, which stands still through a suspend, so after a resume (or a new
// timezone) the bar clock kept the old time for up to a minute, and the
// calendar's today for up to an hour. haseen-lock-before-sleep asks on
// resume, `haseen time timezone` after a change. After Omarchy 0f240028b
// (#20255; MIT, Copyright (c) David Heinemeier Hansson), whose systemd timer
// on OnClockChange is not ported (plan 216).
//
// A clock connects to resyncRequested; referencing this singleton creates it,
// so the IPC target exists only while something shows a clock.
Singleton {
    id: root

    signal resyncRequested

    IpcHandler {
        target: "clock"

        function resync(): void {
            root.resyncRequested();
        }
    }
}
