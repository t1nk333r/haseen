import QtQuick
import qs.Haseen

// A LockView that follows the haseen.lock Service: its state, its messages,
// its wrong-password count, so the field shakes at each one (plan 207), and
// its blurred background (plan 221).
// The session-lock surfaces and the preview window both use it. It is a
// file of its own so tests/test-lock.sh can build it against a real Service
// in the offscreen engine, where neither of those windows exists (plan 210).
LockView {
    id: view

    // The haseen.lock Service. Null until the preview's loader sets it.
    property var service: null

    busy: view.service ? view.service.busy : false
    message: view.service ? view.service.message : ""
    messageText: view.service ? I18n.tr(view.service.messageKey, view.service.messageArg) : ""
    fingerprint: view.service ? view.service.fingerprintAvailable : false
    fingerprintError: view.service ? view.service.fingerprintError : false
    fingerprintUnavailable: view.service ? view.service.fingerprintUnavailable : false
    failedAttempts: view.service ? view.service.failedAttempts : 0
    backgroundSource: view.service ? view.service.backgroundSource : ""
    onSubmitted: password => view.service.submit(password)
    onFailureCleared: view.service.clearFailure()
}
