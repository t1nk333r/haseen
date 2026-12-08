# shellcheck shell=bash
# haseen:covers bin/haseen-plugin-validate share/haseen/VERSION share/haseen/default/shell.json
# haseen:covers share/haseen/shell/Compat/Manifest.js share/haseen/shell/lib/plugin.sh
# haseen:covers share/haseen/shell/plugin.schema.json share/haseen/shell/plugins/haseen.audio/**
# haseen:covers share/haseen/shell/plugins/*/manifest.json
# Run through tests/run.sh: it sources tests/lib.sh, whose sandbox moves HOME
# off the live machine. Run directly, the fixtures land in the real ~/.config.
[[ -v TESTS_RUN ]] || { echo "run it as: tests/run.sh ${BASH_SOURCE[0]}" >&2; return 2 2>/dev/null || exit 2; }
# haseen.audio panel: the manifest declares the panel, and the pure list
# shaping and labels in Model.js (outputs, inputs, per-app streams) run
# headless under the real Qt JS engine (/usr/lib/qt6/bin/qml, offscreen).

PLUGIN="$HASEEN_PATH/shell/plugins/haseen.audio"

sandbox audio-panel
capture haseen plugin validate haseen.audio
assert_status "audio validates" 0 "$STATUS"
assert_contains "audio ok" "$OUTPUT" "ok: haseen.audio (builtin:"
assert_eq "audio is a bar widget with a panel" "bar-widget panel" "$(jq -r '.kinds | join(" ")' "$PLUGIN/manifest.json")"
assert_eq "panel entry" "Panel.qml" "$(jq -r '.entry.panel' "$PLUGIN/manifest.json")"
assert_eq "debug hook off by default" "false" "$(jq -r '.settings.debugIpc.default' "$PLUGIN/manifest.json")"

QML=/usr/lib/qt6/bin/qml
H="$SANDBOX/js"
mkdir -p "$H"
cat >"$H/Units.qml" <<EOF
import QtQuick
import "file://$PLUGIN/Model.js" as A

Window {
    property int failures: 0

    function eq(name, expected, actual) {
        const e = JSON.stringify(expected), a = JSON.stringify(actual);
        if (e === a)
            console.warn("UNIT-PASS " + name);
        else {
            failures++;
            console.warn("UNIT-FAIL " + name + " expected " + e + " got " + a);
        }
    }

    function node(name, flags, props) {
        return Object.assign({ name: name, description: "", nickname: "", isSink: false, isStream: false, audio: null, type: "", ready: true, properties: props || {} }, flags);
    }

    Component.onCompleted: {
        try {
            run();
        } catch (e) {
            failures++;
            console.warn("UNIT-FAIL exception " + e);
        }
        Qt.exit(failures > 0 ? 1 : 0);
    }

    function run() {
        const vol = { volume: 0.5, muted: false };
        const speaker = node("alsa_output.speaker", { isSink: true, audio: vol, description: "Built-in Audio Speaker Output" });
        const hdmi = node("alsa_output.hdmi", { isSink: true, audio: vol, description: "HDMI / DisplayPort 1 Output" });
        const buds = node("bluez_output.buds", { isSink: true, audio: vol, nickname: "Pixel Buds" }, { "device.icon-name": "audio-headphones-bluetooth" });
        const mic = node("alsa_input.mic", { audio: vol, description: "sof-soundwire Microphones Input" });
        const monitor = node("alsa_output.speaker.monitor", { audio: vol, description: "Monitor of Speaker" });
        const firefox = node("firefox", { isStream: true, isSink: true, audio: vol }, { "application.name": "Firefox", "media.name": "A video" });
        const spotify = node("spotify", { isStream: true, isSink: true, audio: vol }, { "application.name": "spotify", "media.name": "Spotify" });
        const record = node("pw-record", { isStream: true, audio: vol, type: "Stream/Input/Audio" }, { "application.name": "pw-record" });
        const silent = node("no-audio", { isStream: true, isSink: true, audio: null });
        const all = [firefox, mic, speaker, record, hdmi, monitor, buds, spotify, silent, null];

        eq("outputs: hardware sinks only, by label", ["HDMI / DisplayPort 1", "Pixel Buds", "Speaker"], A.sinks(all).map(A.nodeLabel));
        eq("inputs: no streams, sinks or monitors", ["Microphone"], A.sources(all).map(A.nodeLabel));
        eq("apps: playback streams with audio, by label", ["Firefox", "Spotify"], A.streams(all).map(A.streamLabel));
        eq("capture streams are not apps", false, A.isPlaybackStream(record));
        eq("empty graph", [[], [], []], [A.sinks(null), A.sources(undefined), A.streams([])]);

        eq("label strips soundwire and Input", "Microphone", A.nodeLabel(mic));
        eq("nickname wins", "Pixel Buds", A.nodeLabel(buds));
        eq("unknown node", "Unknown", A.nodeLabel(null));
        eq("stream detail is the media", "A video", A.streamDetail(firefox));
        eq("stream detail hides a repeat of the label", "", A.streamDetail(spotify));

        eq("headphones glyph", "\u{F02CB}", A.sinkGlyph(buds));
        eq("hdmi glyph", "\u{F0379}", A.sinkGlyph(hdmi));
        eq("speaker glyph", "\u{F04C3}", A.sinkGlyph(speaker));
        eq("mic glyph", "\u{F036C}", A.sourceGlyph(mic));

        eq("muted name", "Muted", A.outputVolumeName(0.8, true));
        eq("zero", "Silenced", A.outputVolumeName(0, false));
        eq("half", "Steady groove", A.outputVolumeName(0.5, false));
        eq("full", "Concert hall", A.outputVolumeName(1, false));
        // The hero's glyph (plan 222): headphones at any level, else the
        // bar widget's speaker set.
        eq("hero glyph: headphones", "\u{F02CB}", A.outputGlyph(buds, 0.2, true));
        eq("hero glyph: muted and silent", ["\u{EEE8}", "\u{EEE8}"], [A.outputGlyph(speaker, 0.8, true), A.outputGlyph(speaker, 0, false)]);
        eq("hero glyph: low, middle, high", ["\u{F026}", "\u{F027}", "\u{F028}"], [0.2, 0.5, 0.9].map(v => A.outputGlyph(speaker, v, false)));
        eq("clamp high", 1, A.clampVolume(1.4));
        eq("clamp junk", 0, A.clampVolume("x"));
        // The bar's right click (plan 243; Omarchy's toggleAllMuted): mute
        // everything while anything is audible, else unmute; null is a
        // device that is not there.
        eq("mute all: while anything is audible", [true, true, true, false, false, false],
           [A.muteAll(false, false), A.muteAll(true, false), A.muteAll(false, null), A.muteAll(true, true), A.muteAll(true, null), A.muteAll(null, null)]);

        // Unplugged devices leave the lists, inputs as well as outputs; the
        // current one stays (Omarchy #18725, plan 216).
        const headset = node("alsa_input.headset", { audio: vol, description: "Headset Microphone" });
        const avail = A.parseAvailability("alsa_input.mic\t1\nalsa_input.headset\t0\nalsa_output.hdmi\t0\n\njunk\n");
        eq("availability parsed", { "alsa_input.mic": true, "alsa_input.headset": false, "alsa_output.hdmi": false }, avail);
        eq("an unplugged input is left out", ["Microphone"], A.availableDevices(A.sources([mic, headset]), avail, mic).map(A.nodeLabel));
        eq("an unplugged output is left out", ["Pixel Buds", "Speaker"], A.availableDevices(A.sinks(all), avail, speaker).map(A.nodeLabel));
        eq("the current device stays though unplugged", ["Headset Microphone", "Microphone"], A.availableDevices(A.sources([mic, headset]), avail, headset).map(A.nodeLabel));
        eq("nothing known yet: every device shows", ["Headset Microphone", "Microphone"], A.availableDevices(A.sources([mic, headset]), {}, null).map(A.nodeLabel));
    }
}
EOF
if [[ -x $QML ]]; then
    set +e
    units="$(QT_QPA_PLATFORM=offscreen QT_FORCE_STDERR_LOGGING=1 NO_AT_BRIDGE=1 timeout 60 "$QML" "$H/Units.qml" 2>&1)"
    rc=$?
    set -e
    assert_status "qml unit runner exits 0" 0 "$rc"
    while read -r line; do
        assert_eq "js: ${line#*UNIT-FAIL }" "" "fail"
    done < <(grep 'UNIT-FAIL' <<<"$units" || true)
    assert_eq "js unit count" "29" "$(grep -c 'UNIT-PASS' <<<"$units")"
else
    _fail "qml runner missing: $QML"
fi

# Panel wiring (plan 216 review). No engine test: the panel's nodes are bound
# to Quickshell.Services.Pipewire, which has no way to inject fake nodes
# without a PipeWire daemon, so an offscreen run lists no devices at all.
# These checks pin the wiring the unit tests above cannot reach.
panel="$(cat "$PLUGIN/Panel.qml")"
assert_eq "the device lists show only available devices" \
    "model: root.shownSinks.length > 1 ? root.shownSinks : []|model: root.shownSources.length > 1 ? root.shownSources : []" \
    "$(grep -oE 'model: root\.(shown)?(sinks|sources|Sinks|Sources)[^/]*' "$PLUGIN/Panel.qml" | sed 's/ *$//' | paste -sd '|')"
assert_contains "outputs are filtered keeping the current one" "$panel" "shownSinks: Model.availableDevices(sinks, sinkAvailability, sink)"
assert_contains "inputs are filtered keeping the current one" "$panel" "shownSources: Model.availableDevices(sources, sourceAvailability, source)"
assert_contains "output availability comes from the command" "$panel" "onStreamFinished: root.sinkAvailability = Model.parseAvailability(text)"
assert_contains "input availability comes from its sources mode" "$panel" 'command: [root.availabilityCommand, "sources"]'
assert_contains "and is parsed into the input map" "$panel" "onStreamFinished: root.sourceAvailability = Model.parseAvailability(text)"
assert_contains "it is read only while the panel shows" "$panel" "running: root.visible"

# The bar button (plan 243): a right click mutes or unmutes the output and
# the input together, as Omarchy's does; the middle click keeps muting the
# output alone. Pipewire cannot be faked here (above), so the wiring is read.
widget="$(cat "$PLUGIN/Widget.qml")"
assert_contains "a right click mutes everything" "$widget" $'if (button === Qt.RightButton) {\n            root.toggleAllMuted();'
assert_contains "the middle click still mutes the output alone" "$widget" $'if (button === Qt.MiddleButton) {\n            if (ready)\n                sink.audio.muted = !sink.audio.muted;'
assert_contains "the input is the default source" "$widget" "readonly property PwNode source: Pipewire.defaultAudioSource"
assert_contains "one decision for both devices" "$widget" "const mute = Model.muteAll(ready ? sink.audio.muted : null, inputReady ? source.audio.muted : null);"
assert_contains "the source is tracked so its mute is live" "$widget" "objects: [root.sink, root.source]"
