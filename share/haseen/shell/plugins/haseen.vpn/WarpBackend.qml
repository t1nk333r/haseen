// Adapted from WarpBackend.qml of jkoestinger/omarchy-vpn 1.5.0 (e0f2d97, MIT,
// Copyright (c) 2026 Justin Köstinger); see LICENSE and UPSTREAM.md beside
// this file. haseen (plan 227): `command -v` instead of omarchy-cmd-present;
// every Timer marked for architecture 6, and the settle re-reads every 2 s
// for up to 10 s instead of every 1 s; the probe reads the settings with the
// status; the strings it shows are marked and stay English here (plan 109);
// the setup commands are `haseen vpn warp`.
import QtQuick
import Quickshell.Io
import qs.Haseen
import "model/Shared.js" as Shared
import "model/Warp.js" as Warp

// Cloudflare WARP backend, driven by `warp-cli` talking to `warp-svc`.
// Implements the backend contract documented in Service.qml.
//
// WARP routes through the nearest Cloudflare data center and keeps the user's
// country as the exit location, so there is nothing to pick a place from. The
// targets are its tunnel modes instead.
//
// Every command runs without `--accept-tos`. Without a TTY, warp-cli refuses
// with one line and exit 1 until the terms were accepted once in a terminal —
// that is the user's agreement to make, so the widget reports it through
// `setupHint` rather than accepting on their behalf.
//
// warp-cli is a Rust binary that answers in milliseconds, so unlike Proton
// there is no reason to ration reads.
Item {
  id: root
  visible: false

  property var settings: ({})
  property string filter: ""

  readonly property string backendId: "warp"
  readonly property string label: "Cloudflare WARP" // i18n-ignore
  readonly property var installNames: ["Cloudflare WARP"] // i18n-ignore
  readonly property string glyph: Warp.GLYPH_WARP
  readonly property bool supportsFilter: false
  readonly property string filterPlaceholder: ""

  property var status: Warp.parseWarpStatus("")
  property var warpSettings: Warp.parseWarpSettings("")
  property var stats: Warp.parseWarpStats("")
  property var registration: Warp.parseWarpRegistration("")
  property string actionStatus: ""
  property string lastError: ""

  property bool _present: false
  property bool _probed: false
  // What the registration probe ran into, for `setupHint`. Kept apart from
  // `registration` so a failed probe after a good one does not unregister a
  // device that is plainly still connected.
  property bool _needsTos: false
  property bool _daemonDown: false

  // Installed is not enough: an unregistered client has no tunnel to bring up,
  // and one whose terms were never accepted refuses every command.
  readonly property bool detected: _present && registration.registered

  readonly property var _probe: ({
    present: _present,
    needsTos: _needsTos,
    daemonDown: _daemonDown,
    registered: registration.registered
  })
  readonly property string setupHint: Warp.warpSetupHint(_probe)
  // What the panel runs in a terminal when that hint is clicked.
  readonly property string setupCommand: Warp.warpSetupCommand(_probe)

  // Optimistic connection state so the switch flips the instant you click it.
  // -1 follows warp-svc, 0/1 while a connect/disconnect is still in flight.
  property int _desired: -1

  readonly property bool connected: _desired === -1 ? status.connected : (_desired === 1)
  readonly property bool _working: commandProcess.running || chainTimer.running || _stage !== ""
  readonly property bool busy: _working || statusProcess.running
  readonly property string summary: Warp.warpSummary(status, stats, registration)
  readonly property var details: Warp.warpDetails(status, warpSettings, stats, registration)
  readonly property var targets: Warp.warpTargets()
  readonly property string currentKey: Warp.warpCurrentKey(status, warpSettings)
  readonly property string emptyText: ""

  // What connectTo() is in the middle of: "mode", then "connect".
  property string _stage: ""
  property var _pendingTarget: null

  function detect(force) {
    if (presenceProcess.running || registrationProcess.running) return
    if (_probed && force !== true) return
    presenceProcess.running = true
  }

  function refresh() {
    if (!detected || statusProcess.running) return
    statusProcess.running = true
    if (!settingsProcess.running) settingsProcess.running = true
  }

  function connectTo(target) {
    if (!detected || _working || !target) return

    _desired = 1
    _pendingTarget = target
    lastError = ""
    actionStatus = Shared.compose(I18n.mark("Connecting with %1…"), target.label)

    if (Warp.warpNeedsModeChange(warpSettings, target)) {
      runStage("mode", ["mode"].concat(target.args || []))
    } else {
      runStage("connect", ["connect"])
    }
  }

  function disconnect() {
    if (!detected || _working) return
    _desired = 0
    lastError = ""
    actionStatus = I18n.mark("Disconnecting…")
    runStage("disconnect", ["disconnect"])
  }

  // WARP's own default: `connect` with whichever mode is already set.
  function toggleConnection() {
    if (connected) {
      disconnect()
      return
    }
    if (!detected || _working) return

    _desired = 1
    _pendingTarget = null
    lastError = ""
    actionStatus = I18n.mark("Connecting…")
    runStage("connect", ["connect"])
  }

  function runStage(stage, args) {
    root._stage = stage
    commandProcess.command = ["warp-cli"].concat(args)
    commandProcess.running = true
  }

  function applyStatus(raw) {
    var parsed = Warp.parseWarpStatus(raw)
    // An answer that does not parse is not news. Keep the last reading, so a
    // hiccup cannot report a live tunnel as down.
    if (parsed.state === "") return
    root.status = parsed
    if (_desired !== -1 && parsed.connected === (_desired === 1)) _desired = -1
    // Stats are only meaningful with a tunnel up; while down warp-cli answers
    // with an error object, which would only replace good numbers with none.
    if (parsed.connected && !statsProcess.running) statsProcess.running = true
    if (!parsed.connected) root.stats = Warp.parseWarpStats("")
  }

  // The service applies connect and disconnect a beat after the command
  // returns, and a MASQUE handshake runs through happy eyeballs and
  // connectivity checks first — about a second and a half here — so poll for a
  // little while before trusting the answer.
  // haseen:sample
  Timer {
    id: settleTimer
    property int ticks: 0
    interval: 2000
    repeat: true
    running: false
    onTriggered: {
      settleTimer.ticks += 1
      root.refresh()
      if (settleTimer.ticks >= 5) {
        settleTimer.ticks = 0
        settleTimer.running = false
        root._desired = -1
      }
    }
  }

  // Starting the next command from inside onExited would re-enter the process
  // that is still finishing, so the chain hops through the event loop first.
  // haseen:ui-timeout
  Timer {
    id: chainTimer
    interval: 0
    repeat: false
    onTriggered: root.runStage("connect", ["connect"])
  }

  Process {
    id: presenceProcess
    command: ["sh", "-c", "command -v \"$1\" >/dev/null", "sh", "warp-cli"]
    running: true
    onExited: function(exitCode) {
      root._present = exitCode === 0
      if (root._present) registrationProcess.running = true
      else root._probed = true
    }
  }

  // Answers "registered" and, on the way, whether the terms were ever accepted
  // and whether the service is up — the three things setupHint distinguishes.
  Process {
    id: registrationProcess
    running: false
    command: ["warp-cli", "--json", "registration", "show"]
    stdout: StdioCollector { id: registrationStdout; waitForEnd: true }
    stderr: StdioCollector { id: registrationStderr; waitForEnd: true }
    onExited: function(exitCode) {
      root._probed = true
      var probe = Warp.warpProbeResult(exitCode, registrationStdout.text, registrationStderr.text, root.registration)
      root._needsTos = probe.needsTos
      root._daemonDown = probe.daemonDown
      root.registration = probe.registration
      // One status read belongs to the probe, as Windscribe's does: the
      // controller's refresh() for this round already ran and returned while
      // `detected` was still false, so without it a live tunnel would read as
      // "Not connected" until the next poll. The backend cannot tell whether it
      // is hidden, so a hidden WARP pays this one read too — once per probe,
      // which is shell start and each reopen of the panel, never on the poll.
      // Not refresh(): the contract keeps detect() from falling through to it.
      // haseen (plan 227): the settings are read once here too, so a live
      // tunnel's mode row and ticked target show at once rather than a whole
      // poll interval later; warp-cli answers in milliseconds.
      if (root.detected && !statusProcess.running) statusProcess.running = true
      if (root.detected && !settingsProcess.running) settingsProcess.running = true
    }
  }

  Process {
    id: statusProcess
    running: false
    command: ["warp-cli", "--json", "status"]
    stdout: StdioCollector { id: statusStdout; waitForEnd: true }
    stderr: StdioCollector { id: statusStderr; waitForEnd: true }
    onExited: function(exitCode) {
      var output = String(statusStdout.text || "") + "\n" + String(statusStderr.text || "")
      if (!Warp.warpCommandFailed(exitCode, output)) {
        root.applyStatus(String(statusStdout.text || ""))
        if (root._stage === "") root.lastError = ""
        return
      }
      // Stale, not empty: say what went wrong and leave the last reading up.
      root.lastError = Warp.describeWarpFailure(output, I18n.mark("Could not read WARP status"))
    }
  }

  Process {
    id: settingsProcess
    running: false
    command: ["warp-cli", "--json", "settings", "list"]
    stdout: StdioCollector { id: settingsStdout; waitForEnd: true }
    onExited: function(exitCode) {
      if (exitCode !== 0) return
      var parsed = Warp.parseWarpSettings(String(settingsStdout.text || ""))
      if (parsed.loaded) root.warpSettings = parsed
    }
  }

  Process {
    id: statsProcess
    running: false
    command: ["warp-cli", "--json", "tunnel", "stats"]
    stdout: StdioCollector { id: statsStdout; waitForEnd: true }
    onExited: function(exitCode) {
      if (exitCode !== 0) return
      var parsed = Warp.parseWarpStats(String(statsStdout.text || ""))
      if (parsed.loaded) root.stats = parsed
    }
  }

  Process {
    id: commandProcess
    running: false
    command: []
    stdout: StdioCollector { id: commandStdout; waitForEnd: true }
    stderr: StdioCollector { id: commandStderr; waitForEnd: true }
    onExited: function(exitCode) {
      var output = String(commandStderr.text || "") + "\n" + String(commandStdout.text || "")
      var failed = Warp.warpCommandFailed(exitCode, output)

      if (root._stage === "mode") {
        if (failed) {
          var name = root._pendingTarget ? root._pendingTarget.label : I18n.mark("that mode")
          root._desired = -1
          root._pendingTarget = null
          root._stage = ""
          root.actionStatus = ""
          root.lastError = Warp.describeWarpFailure(output, Shared.compose(I18n.mark("WARP rejected %1"), name))
          return
        }
        root._stage = ""
        if (!settingsProcess.running) settingsProcess.running = true
        chainTimer.restart()
        return
      }

      if (failed) {
        root._desired = -1
        root.lastError = Warp.describeWarpFailure(output, I18n.mark("WARP command failed"))
      } else {
        root.lastError = ""
      }

      root._stage = ""
      root._pendingTarget = null
      root.actionStatus = ""
      settleTimer.ticks = 0
      settleTimer.restart()
      root.refresh()
    }
  }
}
