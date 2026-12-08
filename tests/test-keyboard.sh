# shellcheck shell=bash
# haseen:covers bin/haseen-plugin-validate share/haseen/VERSION share/haseen/default/hypr/binds.lua
# haseen:covers share/haseen/default/shell.json share/haseen/shell/Compat/**
# haseen:covers share/haseen/shell/Haseen/**
# haseen:covers share/haseen/shell/{Common,Commons,Modules,Services,Ui,Widgets}
# haseen:covers share/haseen/shell/lib/plugin.sh share/haseen/shell/plugin.schema.json
# haseen:covers share/haseen/shell/plugins/haseen.{kblayout,osd}/** tests/fixtures/keyboard/**
# haseen:covers share/haseen/shell/plugins/*/manifest.json
# Run through tests/run.sh: it sources tests/lib.sh, whose sandbox moves HOME
# off the live machine. Run directly, the fixtures land in the real ~/.config.
[[ -v TESTS_RUN ]] || { echo "run it as: tests/run.sh ${BASH_SOURCE[0]}" >&2; return 2 2>/dev/null || exit 2; }
# Keyboard layout and lock keys (plans 079, 080): the haseen.osd kinds (mic,
# layout, Caps/Num Lock) and the haseen.kblayout bar widget. The manifests
# and defaults; the layout-name -> code mapping, the devices reader, the lock
# reader and the OSD kind model under the real Qt JS engine; the lock-key
# binds under a stub hl; and the widget, the Keyboard singleton and the OSD
# in the real Quickshell engine against a stub hyprctl serving fixture
# `hyprctl -j devices` output.

OSD="$HASEEN_PATH/shell/plugins/haseen.osd"
KBL="$HASEEN_PATH/shell/plugins/haseen.kblayout"
KEYBOARD_JS="$HASEEN_PATH/shell/Haseen/Keyboard.js"
DEFAULT="$HASEEN_PATH/default/shell.json"
FX="$FIXTURES/keyboard"

# --- manifests and defaults ----------------------------------------------------
sandbox keyboard
capture haseen plugin validate haseen.osd haseen.kblayout
assert_status "osd and kblayout validate" 0 "$STATUS"
assert_contains "osd ok" "$OUTPUT" "ok: haseen.osd (builtin:"
assert_contains "kblayout ok" "$OUTPUT" "ok: haseen.kblayout (builtin:"
assert_eq "osd kinds: mic and layout on, lock keys off" "true true false" \
    "$(jq -r '[.settings.mic.default, .settings.layout.default, .settings.lockKeys.default] | map(tostring) | join(" ")' "$OSD/manifest.json")"
assert_eq "osd stays a default service" "true" "$(jq '.services | index("haseen.osd") != null' "$DEFAULT")"
assert_eq "default shell.json leaves the osd kinds at their defaults" "null" "$(jq '.plugins["haseen.osd"]' "$DEFAULT")"
assert_eq "kblayout: a bar widget with a panel" "bar-widget panel" "$(jq -r '.kinds | join(" ")' "$KBL/manifest.json")"
assert_eq "kblayout is off by default" "false" "$(jq '.plugins["haseen.kblayout"].enabled' "$DEFAULT")"
assert_eq "kblayout is in no bar section by default" "false" \
    "$(jq '[.bar.left, .bar.center, .bar.right, .bar.overflow] | add | index("haseen.kblayout") != null' "$DEFAULT")"

# --- the models under the real Qt JS engine ------------------------------------
QML=/usr/lib/qt6/bin/qml
H="$SANDBOX/js"
mkdir -p "$H"
cat >"$H/Units.qml" <<EOF
import QtQuick
import "file://$KEYBOARD_JS" as K
import "file://$OSD/Osd.js" as O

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

    function fixture(name) {
        const xhr = new XMLHttpRequest();
        xhr.open("GET", "file://$FX/" + name, false);
        xhr.send();
        return xhr.responseText;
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
        // layout name -> code
        eq("code: English variants", ["EN", "EN", "EN", "EN"],
           ["English (US)", "English (UK)", "English (Dvorak)", "English (US, intl., with dead keys)"].map(K.codeFromName));
        eq("code: Arabic and every xkb Arabic variant", Array(15).fill("AR"),
           ["Arabic", "Arabic (AZERTY)", "Arabic (AZERTY, Eastern Arabic numerals)", "Arabic (Algeria)",
            "Arabic (Buckwalter)", "Arabic (Eastern Arabic numerals)", "Arabic (Egypt)", "Arabic (Iraq)",
            "Arabic (Macintosh)", "Arabic (Macintosh, phonetic)", "Arabic (Morocco)", "Arabic (OLPC)",
            "Arabic (Pakistan)", "Arabic (Syria)", "Arabic (QWERTY, Eastern Arabic numerals)"].map(K.codeFromName));
        eq("code: languages whose code is not their first letters", ["FA", "HE", "DE", "EL", "UK", "SV", "CS", "JA"],
           ["Persian", "Hebrew", "German (no dead keys)", "Greek", "Ukrainian", "Swedish", "Czech", "Japanese"].map(K.codeFromName));
        eq("code: an unknown language falls back to its first two letters", "KL", K.codeFromName("Klingon (pIqaD)"));
        eq("code: nothing to show", ["", "", ""], ["", "   ", undefined].map(K.codeFromName));
        eq("xkb code: names whose language differs", ["EN", "EN", "AR", "AR", "AR", "FA", "HE", "DE", "DE"],
           ["us", "gb", "ara", "eg", "ma", "ir", "il", "de", "ch"].map(K.codeFromXkb));
        eq("xkb code: the rest are their first two letters", ["FR", "RU", "TR"], ["fr", "ru", "tr"].map(K.codeFromXkb));

        // activelayout payloads
        eq("event: keyboard and layout", { keyboard: "at-kbd", layout: "Arabic" }, K.parseLayoutEvent("at-kbd,Arabic"));
        eq("event: a description with a comma stays whole",
           { keyboard: "at-kbd", layout: "Arabic (AZERTY, Eastern Arabic numerals)" },
           K.parseLayoutEvent("at-kbd,Arabic (AZERTY, Eastern Arabic numerals)"));
        eq("event: junk", [null, null, null], ["", "nocomma", ",Arabic"].map(K.parseLayoutEvent));
        eq("event: a known keyboard name with a comma (Hyprland keeps it)",
           { keyboard: "logitech,-inc.-keyboard", layout: "Arabic" },
           K.parseLayoutEvent("logitech,-inc.-keyboard,Arabic", ["logitech", "logitech,-inc.-keyboard"]));
        eq("event: the longest known name wins, the description keeps its comma",
           { keyboard: "a,b", layout: "Arabic (AZERTY, Eastern Arabic numerals)" },
           K.parseLayoutEvent("a,b,Arabic (AZERTY, Eastern Arabic numerals)", ["a", "a,b"]));
        eq("layout event: a switch on a keyboard whose name has a comma", [true, "Arabic"],
           (r => [r.switched, r.layout])(K.layoutEvent({ "logitech,-inc.-keyboard": "English (US)" }, "logitech,-inc.-keyboard,Arabic")));

        // xkb names and the entry a switch went to
        eq("layout names: xkb's descriptions", ["Arabic", "English (US)", "German", "Tajik", "klingon"],
           ["ara", "us", "de", "tj", "klingon"].map(K.layoutName));
        const usAra = [{ layout: "us", variant: "", code: "EN" }, { layout: "ara", variant: "", code: "AR" }];
        eq("index: a switch by description", [1, 0], [K.indexOf(usAra, "Arabic"), K.indexOf(usAra, "English (US)")]);
        eq("index: a variant or an unknown description waits for a read", [-1, -1],
           [K.indexOf(usAra.concat([{ layout: "ara", variant: "buckwalter", code: "AR" }]), "Arabic (Buckwalter)"), K.indexOf(usAra, "French")]);
        eq("index: two entries with one description is not a guess", -1,
           K.indexOf([{ layout: "ara", variant: "", code: "AR" }, { layout: "ara", variant: "", code: "AR" }], "Arabic"));

        // devices
        const two = K.readDevices(fixture("devices-two.json"));
        eq("devices: the main keyboard", "at-translated-set-2-keyboard", two.main);
        eq("devices: its layouts", [{ layout: "us", variant: "", code: "EN" }, { layout: "ara", variant: "", code: "AR" }], two.layouts);
        eq("devices: the active layout", [0, "English (US)"], [two.index, two.layout]);
        eq("devices: every keyboard is the baseline",
           { "power-button": "English (US)", "at-translated-set-2-keyboard": "English (US)" }, two.known);
        eq("devices: one layout", 1, K.readDevices(fixture("devices-one.json")).layouts.length);
        eq("devices: variants follow their layout",
           ["ara/", "ara/buckwalter"], K.readDevices(fixture("devices-three.json")).layouts.slice(1).map(l => l.layout + "/" + l.variant));
        eq("devices: no main flag -> the first keyboard", ["wooting-60he", "DE"],
           (d => [d.main, d.layouts[0].code])(K.readDevices(fixture("devices-nomain.json"))));
        eq("devices: no keyboards", { main: "", layouts: [], index: -1, layout: "", known: {} }, K.readDevices(fixture("devices-none.json")));
        eq("devices: unreadable output", "", K.readDevices("hyprctl: no instance").main);

        // the lock-key reader
        eq("locks: the main keyboard, not the first", { caps: false, num: true }, K.lockState(fixture("devices-two.json")));
        eq("locks: caps on", { caps: true, num: true }, K.lockState(fixture("devices-caps.json")));
        eq("locks: num off", { caps: true, num: false }, K.lockState(fixture("devices-num-off.json")));
        eq("locks: no main flag -> the first keyboard", { caps: true, num: false }, K.lockState(fixture("devices-nomain.json")));
        eq("locks: no keyboard, no reading", [null, null], [K.lockState(fixture("devices-none.json")), K.lockState("{")]);

        // layout events against the baseline
        const base = { "at-kbd": "English (US)", "power-button": "English (US)" };
        const sw = K.layoutEvent(base, "at-kbd,Arabic");
        eq("layout event: a known keyboard switching", [true, "Arabic"], [sw.switched, sw.layout]);
        eq("layout event: the baseline follows", "Arabic", sw.known["at-kbd"]);
        eq("layout event: the input is not changed", "English (US)", base["at-kbd"]);
        eq("layout event: a reload repeats the same layout", false, K.layoutEvent(base, "power-button,English (US)").switched);
        eq("layout event: a new keyboard only seeds", [false, "English (US)"],
           (r => [r.switched, r.known["usb-kbd"]])(K.layoutEvent(base, "usb-kbd,English (US)")));
        eq("layout event: junk changes nothing", [false, base], (r => [r.switched, r.known])(K.layoutEvent(base, "junk")));

        // the OSD kind model
        eq("kinds: defaults", { volume: true, brightness: true, mic: true, layout: true, lockKeys: false }, O.kinds({}));
        eq("kinds: no settings at all", O.kinds({}), O.kinds(undefined));
        eq("kinds: each one is a setting", { volume: false, brightness: false, mic: false, layout: false, lockKeys: true },
           O.kinds({ volume: false, brightness: false, mic: false, layout: false, lockKeys: true }));
        eq("kinds: lock keys need a real true", false, O.kinds({ lockKeys: "true" }).lockKeys);
        eq("mic glyphs, Omarchy's Material Design pair (plan 221)", ["\u{F036C}", "\u{F036D}"], [O.micGlyph(false), O.micGlyph(true)]);
        eq("keyboard and brightness glyphs, Omarchy's too", ["\u{F030C}", "\u{F0379}"], [O.layoutCard("English (US)", "").glyph, O.BRIGHTNESS]);
        eq("the level column is pinned to the loud volume glyph", O.volumeGlyph(1, false), O.widestIcon);
        eq("level card clamps", [1, 0, true], (c => [c.value, O.levelCard("x", -2, false).value, O.levelCard("x", 0.5, true).dim])(O.levelCard("x", 3, false)));
        eq("layout card: the code in the glyph cell, the name as the line",
           { glyph: "", text: "AR", label: "Arabic (Buckwalter)", value: 0, dim: false }, O.layoutCard("Arabic (Buckwalter)", "AR"));
        eq("lock cards", [["Caps Lock on", false], ["Num Lock off", true]],
           [O.lockCard({ key: "caps", on: true }), O.lockCard({ key: "num", on: false })].map(c => [c.label, c.dim]));
        // The card's sides are whole pixels (plan 139): IO's "English (US)" row
        // is 133.0625 px, and 165.0625 cut the right border under the software
        // renderer at 1.25.
        eq("card extent: a fractional row rounds up, then the padding", [166, 115, 32],
           [O.extent(133.0625, 0, 16), O.extent(82.71875, 0, 16), O.extent(0, 0, 16)]);
        eq("card extent: the minimum wins over a shorter row, whole too", [61, 62],
           [O.extent(20, 29, 16), O.extent(29.4, 28, 16)]);
        eq("card extent: a whole row stays as it is", 150, O.extent(118, 0, 16));
        eq("lock changes: caps", [{ key: "caps", on: true }], O.lockChanges({ caps: false, num: true }, { caps: true, num: true }));
        eq("lock changes: num", [{ key: "num", on: false }], O.lockChanges({ caps: true, num: true }, { caps: true, num: false }));
        eq("lock changes: nothing changed (Compose on the Caps key)", [], O.lockChanges({ caps: false, num: true }, { caps: false, num: true }));
        eq("lock changes: no baseline says what Caps Lock is", [{ key: "caps", on: false }], O.lockChanges(null, { caps: false, num: true }));
        eq("lock changes: no reading", [], O.lockChanges({ caps: false, num: true }, null));
    }
}
EOF
if [[ -x $QML ]]; then
    set +e
    units="$(QML_XHR_ALLOW_FILE_READ=1 QT_QPA_PLATFORM=offscreen QT_FORCE_STDERR_LOGGING=1 NO_AT_BRIDGE=1 timeout 60 "$QML" "$H/Units.qml" 2>&1)"
    rc=$?
    set -e
    assert_status "qml unit runner exits 0" 0 "$rc"
    while read -r line; do
        assert_eq "js: ${line#*UNIT-FAIL }" "" "fail"
    done < <(grep 'UNIT-FAIL' <<<"$units" || true)
    assert_eq "js unit count" "55" "$(grep -c 'UNIT-PASS' <<<"$units")"
else
    _fail "qml runner missing: $QML"
fi

# --- the lock-key binds under a stub hl -------------------------------------------
if command -v lua >/dev/null; then
    stub_lua="$SANDBOX/hl-stub.lua"
    cat >"$stub_lua" <<'EOF'
local function proxy(name)
  return setmetatable({}, {
    __index = function(_, k) return proxy(name .. "." .. k) end,
    __call = function(_, ...) return { dsp = name, args = { ... } } end,
  })
end
hl = setmetatable({
  dsp = proxy("dsp"),
  bind = function(keys, d, opts)
    if keys == "code:66" or keys == "code:77" then
      local flags = {}
      for _, f in ipairs({ "non_consuming", "release", "ignore_mods", "locked", "repeating" }) do
        if opts and opts[f] then table.insert(flags, f) end
      end
      print("BIND " .. keys .. " -> " .. d.args[1] .. " [" .. table.concat(flags, ",") .. "] " .. tostring(opts.description))
    end
  end,
}, { __index = function() return function() end end })
haseen = { path = os.getenv("HASEEN_PATH") }
-- init.lua loads monitor-workspaces.lua and qconsole.lua before binds.lua (plan 105).
haseen.workspaces = { move_window_to_monitor = function() return function() end end }
haseen.console = { toggle = function() return function() end end }
EOF
    capture lua -e "dofile('$stub_lua')" -e "
local function q(v) return \"'\" .. tostring(v):gsub(\"'\", \"'\\\\''\") .. \"'\" end
function haseen.ipc(t, f, ...) local p = { 'haseen', 'shell', 'ipc', t, f } for _, a in ipairs({ ... }) do table.insert(p, q(a)) end return table.concat(p, ' ') end
function haseen.launch(c) return c end
function haseen.bind(keys, description, dispatcher, options)
  local opts = options or {}
  opts.description = description
  if type(dispatcher) == 'string' then dispatcher = hl.dsp.exec_cmd(dispatcher) end
  return hl.bind(keys, dispatcher, opts)
end
dofile(haseen.path .. '/default/hypr/binds.lua')"
    assert_status "binds.lua loads" 0 "$STATUS"
    lockcmd='test -e "$XDG_RUNTIME_DIR/haseen/osd-lockkeys" && haseen shell ipc osd lockkeys'
    assert_contains "Caps Lock: a non-consuming release bind that asks the OSD" "$OUTPUT" \
        "BIND code:66 -> $lockcmd [non_consuming,release,ignore_mods] Caps Lock OSD"
    assert_contains "Num Lock: the same" "$OUTPUT" \
        "BIND code:77 -> $lockcmd [non_consuming,release,ignore_mods] Num Lock OSD"
    # The bind as Hyprland runs it (sh -c): no IPC client unless the OSD has
    # lockKeys on and keeps the flag (before: one per Caps/Num release).
    bindcmd="$(sed -n 's/^BIND code:66 -> \(.*\) \[non_consuming.*$/\1/p' <<<"$OUTPUT")"
    stub haseen "printf '%s\n' \"\$*\" >>'$SANDBOX/haseen.log'"
    : >"$SANDBOX/haseen.log"
    sh -c "$bindcmd" || true
    assert_eq "lock key with the kind off: no IPC call" "" "$(cat "$SANDBOX/haseen.log")"
    mkdir -p "$XDG_RUNTIME_DIR/haseen" && : >"$XDG_RUNTIME_DIR/haseen/osd-lockkeys"
    sh -c "$bindcmd"
    assert_eq "lock key with the flag: one IPC call" "shell ipc osd lockkeys" "$(cat "$SANDBOX/haseen.log")"
    rm -f "$XDG_RUNTIME_DIR/haseen/osd-lockkeys"
else
    _fail "lua missing"
fi

# --- the widget, Keyboard and the OSD in the real engine ---------------------------
QS_BIN=${QS_BIN:-/usr/bin/qs}
if [[ ! -x $QS_BIN ]]; then
    echo "  skip: qs missing; engine scenarios not run" >&2
else
    # kb_run NAME DEVICES OSD_SETTINGS — the harness against a stub hyprctl
    # that serves $SANDBOX/devices.json and logs its argv; the harness swaps
    # devices.json itself between steps (cp), as a key press would change it.
    kb_run() {
        sandbox "keyboard-engine-$1"
        local harness="$SANDBOX/shell"
        mkdir -p "$harness"
        for module in Haseen Compat Ui Commons; do
            ln -s "$HASEEN_PATH/shell/$module" "$harness/$module"
        done
        ln -s "$HASEEN_PATH/shell/plugins" "$harness/plugins"
        cp "$FX/$2" "$SANDBOX/devices.json"
        stub hyprctl "printf '%s\n' \"\$*\" >>'$SANDBOX/hyprctl.log'
[ \"\$*\" = '-j devices' ] && exec cat '$SANDBOX/devices.json'
exit 0"
        stub qs "printf '%s\n' \"\$*\" >>'$SANDBOX/qs.log'; exit 0"
        cat >"$harness/shell.qml" <<QML
import QtQuick
import Quickshell
import qs.Haseen
import "plugins/haseen.kblayout" as Kbl
import "plugins/haseen.osd" as Osd
ShellRoot {
    id: shellRoot

    property var states: []

    function snap(): var {
        return {
            visible: widget.visible,
            width: widget.implicitWidth,
            text: widget.text,
            tip: widget.barTooltip,
            main: Keyboard.mainKeyboard,
            idInks: shellRoot.idInks(panel.item),
            layouts: Keyboard.layouts.length,
            index: Keyboard.index,
            shown: osd.shown,
            card: osd.card,
            locks: osd._locks
        };
    }

    // The list's xkb-id column (each row's small monospace Text): whether
    // it draws the subtle ink of the row's surface.
    function idInks(item: var): var {
        if (!item)
            return null;
        const out = [];
        const walk = it => {
            for (const child of it.children) {
                if (child.font !== undefined && child.font.family === Theme.fontMono && child.font.pixelSize === Theme.font.bodySmall)
                    out.push(String(child.color) === String(Theme.subtle(Theme.surface)));
                walk(child);
            }
        };
        walk(item);
        return out;
    }

    function swap(name: string): void {
        Quickshell.execDetached(["cp", "$FX/" + name, "$SANDBOX/devices.json"]);
    }

    FloatingWindow {
        implicitWidth: 200
        implicitHeight: 40
        visible: true

        Kbl.Widget {
            id: widget
            pluginId: "haseen.kblayout"
            height: 28
        }
    }

    // The list itself, only where a run asks for it: opening it reads the
    // devices once more, which the other runs count.
    FloatingWindow {
        implicitWidth: 300
        implicitHeight: 200
        visible: panel.active

        Loader {
            id: panel

            active: Quickshell.env("KBL_PANEL") === "1"
            sourceComponent: Kbl.Panel {
                pluginId: "haseen.kblayout"
            }
        }
    }

    Osd.Service {
        id: osd
        pluginId: "haseen.osd"
        settings: JSON.parse(Quickshell.env("OSD_SETTINGS"))
    }

    // The reads at startup land; a switch event, a reload burst and a click.
    Timer {
        interval: 1500
        running: true
        onTriggered: {
            shellRoot.states.push(shellRoot.snap());
            Keyboard.layoutEvent("at-translated-set-2-keyboard,Arabic");
            Keyboard.layoutEvent("power-button,English (US)");
            shellRoot.states.push(shellRoot.snap());
            widget.clicked(Qt.LeftButton);
            widget.clicked(Qt.RightButton);
            shellRoot.swap("devices-caps.json");
            caps.start();
        }
    }

    Timer {
        id: caps
        interval: 600
        onTriggered: {
            osd.lockKeys();
            num.start();
        }
    }

    Timer {
        id: num
        interval: 800
        onTriggered: {
            shellRoot.states.push(shellRoot.snap());
            shellRoot.swap("devices-num-off.json");
            numRead.start();
        }
    }

    Timer {
        id: numRead
        interval: 600
        onTriggered: {
            osd.lockKeys();
            last.start();
        }
    }

    Timer {
        id: last
        interval: 800
        onTriggered: {
            shellRoot.states.push(shellRoot.snap());
            // A read that finds no keyboard (a compositor hiccup during a
            // reload) keeps the last good one.
            shellRoot.swap("devices-none.json");
            // Whether the lock-key bind's flag is there now (lockKeys on).
            Quickshell.execDetached(["sh", "-c", "if test -e \"\$1\"; then echo on; else echo off; fi >\"\$2\"", "sh", osd.lockFlag, "$SANDBOX/flag-state"]);
            empty.start();
        }
    }

    Timer {
        id: empty
        interval: 600
        onTriggered: {
            Keyboard.refresh();
            done.start();
        }
    }

    Timer {
        id: done
        interval: 800
        onTriggered: {
            shellRoot.states.push(shellRoot.snap());
            console.warn("RESULT " + JSON.stringify(shellRoot.states));
            Qt.quit();
        }
    }
}
QML
        capture env QT_QPA_PLATFORM=offscreen QT_QUICK_BACKEND=software QT_NO_XDG_DESKTOP_PORTAL=1 \
            OSD_SETTINGS="$3" KBL_PANEL="${4:-0}" timeout 60 "$QS_BIN" -p "$harness"
        RESULT="$(sed -n 's/^.*RESULT //p' <<<"$OUTPUT" | head -1)"
        HYPRCTL="$(cat "$SANDBOX/hyprctl.log" 2>/dev/null || true)"
        QSLOG="$(cat "$SANDBOX/qs.log" 2>/dev/null || true)"
    }
    s() { jq -c ".[$1]$2" <<<"$RESULT"; }

    # Two layouts, lock keys on.
    kb_run two devices-two.json '{"lockKeys": true}'
    assert_status "the harness completes in the real engine" 0 "$STATUS"
    assert_eq "us,ara: the widget shows EN" '"EN"' "$(s 0 .text)"
    assert_eq "us,ara: the widget takes room" "true" "$(jq '.[0] | .visible and .width > 0' <<<"$RESULT")"
    # Hover text (plan 243): the layout's name and the fcitx5 switch key, as
    # Omarchy's KeyboardLayoutModel.inputTooltip writes it.
    assert_eq "us,ara: the hover text names the layout and the switch key" '"English (US) · Super + I"' "$(s 0 .tip)"
    assert_eq "an activelayout switch: the hover text follows" '"Arabic · Super + I"' "$(s 1 .tip)"
    assert_eq "the main keyboard and its layouts come from one devices read" '["at-translated-set-2-keyboard",2]' \
        "$(jq -c '.[0] | [.main, .layouts]' <<<"$RESULT")"
    assert_eq "startup flashes no OSD (the lock read is only the baseline)" "false" "$(s 0 .shown)"
    assert_eq "the lock baseline" '{"caps":false,"num":true}' "$(s 0 .locks)"
    assert_eq "an activelayout switch: the widget shows AR" '"AR"' "$(s 1 .text)"
    assert_eq "a switch by description places the list entry without a read" '1' "$(s 1 .index)"
    assert_eq "an activelayout switch: the OSD shows the code and the name" \
        '{"glyph":"","text":"AR","label":"Arabic","value":0,"dim":false}' "$(s 1 .card)"
    assert_eq "an activelayout switch shows the OSD" "true" "$(s 1 .shown)"
    assert_contains "a click switches the main keyboard to the next layout" "$HYPRCTL" "switchxkblayout main next"
    assert_not_contains "a right click with two layouts opens no list" "$QSLOG" "panel toggle"
    assert_eq "Caps Lock pressed: one read, the OSD says so" '["Caps Lock on",false]' "$(jq -c '.[2].card | [.label, .dim]' <<<"$RESULT")"
    assert_eq "Num Lock released: the OSD says it is off" '["Num Lock off",true]' "$(jq -c '.[3].card | [.label, .dim]' <<<"$RESULT")"
    assert_eq "devices reads: Keyboard once, the lock baseline, one per key, one refresh" "5" "$(grep -cx -- '-j devices' <<<"$HYPRCTL")"
    assert_eq "a read with no keyboard keeps the layouts and the code" '[2,"AR",true]' "$(jq -c '.[4] | [.layouts, .text, .visible]' <<<"$RESULT")"
    assert_eq "lockKeys on: the OSD keeps the binds' flag" "on" "$(cat "$SANDBOX/flag-state" 2>/dev/null)"
    assert_eq "and removes it when the shell exits" "absent" "$(test -e "$XDG_RUNTIME_DIR/haseen/osd-lockkeys" && echo present || echo absent)"

    # One layout, lock keys off (the default).
    kb_run one devices-one.json '{}'
    assert_status "the harness completes with one layout" 0 "$STATUS"
    assert_eq "one layout: the widget takes no room" '[false,0]' "$(jq -c '.[0] | [.visible, .width]' <<<"$RESULT")"
    assert_eq "lock keys off: lockkeys reads nothing (Keyboard: startup, a switch not in the list, the refresh)" "3" "$(grep -cx -- '-j devices' <<<"$HYPRCTL")"
    assert_eq "lock keys off: no lock card" "null" "$(s 3 .locks)"
    assert_eq "lock keys off: no flag, so the binds start nothing" "off" "$(cat "$SANDBOX/flag-state" 2>/dev/null)"

    # Three layouts: a right click opens the list.
    kb_run three devices-three.json '{"layout": false}' 1
    assert_status "the harness completes with three layouts" 0 "$STATUS"
    # Plan 121 dropped the row property the id column's colour read, so it
    # drew Qt's default black on the dark surface and logged a TypeError
    # (plan 197).
    assert_eq "the list: each xkb-id draws in the subtle ink of its row" '[true,true,true]' "$(s 0 .idInks)"
    assert_not_contains "the list logs no colour errors" "$OUTPUT" "Cannot read property 'r'"
    assert_eq "three layouts: the active one is the Arabic variant" '"AR"' "$(s 0 .text)"
    assert_contains "three layouts: a right click opens the list" "$QSLOG" "call panel toggle haseen.kblayout"
    assert_eq "layout kind off: a switch shows no OSD" "false" "$(s 1 .shown)"

    # The bar shows the list's code: Tajik is TJ in both, not TA from its
    # description (before, the bar said TA and the list TJ).
    jq '.keyboards[1] += {layout: "us,tj", variant: ",", active_keymap: "Tajik", active_layout_index: 1}' \
        "$FX/devices-two.json" >"$OUT/devices-tajik.json"
    FX_SAVE="$FX"
    FX="$OUT"
    kb_run tajik devices-tajik.json '{}'
    FX="$FX_SAVE"
    assert_eq "us,tj: the bar shows TJ, the list's code" '["TJ",1]' "$(jq -c '.[0] | [.text, .index]' <<<"$RESULT")"

    # The level a command reports (plan 231): `haseen brightness up kbd` and
    # a DDC step call `osd level`, since the OSD cannot watch either.
    osd_level_run() { # NAME OSD_SETTINGS
        sandbox "keyboard-osd-level-$1"
        local harness="$SANDBOX/shell"
        mkdir -p "$harness"
        for module in Haseen Compat Ui Commons; do
            ln -s "$HASEEN_PATH/shell/$module" "$harness/$module"
        done
        ln -s "$HASEEN_PATH/shell/plugins" "$harness/plugins"
        stub hyprctl 'exit 0'
        cat >"$harness/shell.qml" <<QML
import QtQuick
import Quickshell
import "plugins/haseen.osd" as Osd
ShellRoot {
    Osd.Service {
        id: osd
        pluginId: "haseen.osd"
        settings: JSON.parse(Quickshell.env("OSD_SETTINGS"))
    }
    Component.onCompleted: {
        const r = {};
        osd.showLevel("keyboard", 40);
        r.keyboard = { shown: osd.shown, card: osd.card };
        osd.showLevel("brightness", 250);
        r.brightness = { shown: osd.shown, card: osd.card };
        osd.shown = false;
        osd.showLevel("volume", 30);
        r.unknown = { shown: osd.shown };
        console.warn("RESULT " + JSON.stringify(r));
        Qt.quit();
    }
}
QML
        capture env QT_QPA_PLATFORM=offscreen QT_QUICK_BACKEND=software QT_NO_XDG_DESKTOP_PORTAL=1 \
            OSD_SETTINGS="$2" timeout 60 "$QS_BIN" -p "$harness"
        RESULT="$(sed -n 's/^.*RESULT //p' <<<"$OUTPUT" | head -1)"
    }
    osd_level_run on '{}'
    assert_eq "osd level keyboard 40: the keyboard card at 0.4" \
        "[true,[$((0xF030C))],0.4,false]" "$(jq -c '.keyboard | [.shown, (.card.glyph | explode), .card.value, .card.dim]' <<<"$RESULT")"
    assert_eq "osd level brightness: the brightness glyph, clamped to full" \
        "[[$((0xF0379))],1]" "$(jq -c '.brightness.card | [(.glyph | explode), .value]' <<<"$RESULT")"
    assert_eq "osd level with an unknown kind draws nothing" 'false' "$(jq -c '.unknown.shown' <<<"$RESULT")"
    osd_level_run off '{"brightness": false}'
    assert_eq "with the brightness kind off, no card" '[false,false]' "$(jq -c '[.keyboard.shown, .brightness.shown]' <<<"$RESULT")"
    assert_contains "the osd IPC target answers level" "$(cat "$OSD/Service.qml")" "function level(kind: string, percent: int): void"
fi
