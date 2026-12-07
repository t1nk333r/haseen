# shellcheck shell=bash
# haseen:covers share/haseen/shell/{PanelCard,PanelPopup}.qml share/haseen/shell/PanelPlacement.js
# haseen:covers share/haseen/shell/Haseen/Theme.qml share/haseen/shell/Compat/Omarchy/Commons/Style.qml
# haseen:covers share/haseen/shell/Haseen/Widgets/{PanelHero,PanelActionButton,PanelToolTip,FilterInput}.qml
# haseen:covers share/haseen/shell/Haseen/Widgets/{TrackBar,PanelButton,Pill,PanelSurface,BorderRing}.qml
# haseen:covers share/haseen/shell/Haseen/Widgets/qmldir share/haseen/shell/{shell,Bar,BarStrip}.qml
# haseen:covers share/haseen/default/hypr/windowrules.lua
# Run through tests/run.sh: it sources tests/lib.sh, whose sandbox moves HOME
# off the live machine. Run directly, the fixtures land in the real ~/.config.
[[ -v TESTS_RUN ]] || { echo "run it as: tests/run.sh ${BASH_SOURCE[0]}" >&2; return 2 2>/dev/null || exit 2; }
# Plan 219: Omarchy's panel controls and motion in haseen's widget library.
# The tokens (easeOut, dim(), per-side border widths, notchHeight), the new
# widgets (PanelHero, PanelActionButton, PanelToolTip, FilterInput), TrackBar
# as Omarchy's PanelSlider, the press give of PanelButton and Pill, and the
# panel card's motion (PanelCard: open 180 ms, close 120 ms before the window
# goes, height changes over 200 ms, the screen cap), all in the real
# Quickshell engine, offscreen, with real pointer and key events (QtTest's
# TestEvent). PanelPopup's layer-shell window needs a compositor, so it hosts
# the same PanelCard and its wiring is read from the source; the card runs
# here under a LazyLoader in a plain window, as the shell runs the popup.

SHELL_DIR="$HASEEN_PATH/shell"
QS_BIN=${QS_BIN:-/usr/bin/qs}

# --- wiring that needs a compositor, read from the source ---------------------
popup="$(cat "$SHELL_DIR/PanelPopup.qml")"
assert_contains "panels sit on the overlay layer, over a fullscreen window" "$popup" "WlrLayershell.layer: WlrLayer.Overlay"
assert_contains "a going panel takes no keyboard" "$popup" "WlrLayershell.keyboardFocus: !popup.open ? WlrKeyboardFocus.None"
assert_contains "a going panel lets clicks through" "$popup" "mask: popup.open ? null : passThrough"
assert_contains "a going panel holds no focus grab" "$popup" "active: popup.visible && popup.open"
assert_contains "Escape only while open" "$popup" "enabled: !popup.overlay && popup.open"
assert_contains "the popup hosts the card" "$popup" "PanelCard {"
assert_contains "the card's end is the popup's" "$popup" "onClosed: popup.closed()"
shellqml="$(cat "$SHELL_DIR/shell.qml")"
assert_contains "a panel's window lives until its card has gone" "$shellqml" "active: shell.livePanels.indexOf(modelData) >= 0"
assert_contains "then the shell lets it go" "$shellqml" "onClosed: shell.panelGone(panelLoader.modelData)"
assert_contains "the popup is told when it closes" "$shellqml" "open: shell.openPanels.indexOf(panelLoader.modelData) >= 0"
assert_contains "a going panel keeps its own place" "$shellqml" "opener: (shell.panelPlaces[panelLoader.modelData] || {}).opener || null"
assert_contains "a key opens a panel under its own widget" "$shellqml" "from = bar.openerFor(Placement.home(id, panelHomes, bar.barIds()));"
assert_contains "the bars register with the shell" "$shellqml" "shell.noteBar(screenScope.modelData.name, screenBar);"
# The capture toolbar opening over an open panel takes that panel's screen,
# not one from its own earlier opening (plan 184). shell.qml builds the bars'
# layer-shell windows, which need a compositor, so this branch is read here:
# every opening in togglePanel records its place before it opens.
toggle="$(sed -n '/function togglePanel(id: string): void {/,/^    }/p' "$SHELL_DIR/shell.qml")"
assert_contains "the capture toolbar records the open panel's place" "$toggle" \
    "panelPlaces = Object.assign({}, panelPlaces, { [id]: { opener: panelOpener, screen: panelScreen } });"
assert_eq "every opening in togglePanel records its place first" \
    "$(grep -c 'openPanels = ' <<<"$toggle")" "$(grep -c 'panelPlaces = ' <<<"$toggle")"
popup_card="$(cat "$SHELL_DIR/PanelCard.qml")"
assert_contains "the popup's priming flag is the card's" "$popup" "property alias focusPrimed: card.focusPrimed"
assert_contains "primed once the window is active, while open" "$popup_card" "if (card.surface.Window.active && card.open)"
assert_contains "the compositor never animates the panel a second time" \
    "$(sed -n '/name = "haseen_popped_layers"/,/})/p' "$HASEEN_PATH/default/hypr/windowrules.lua")" "no_anim = true"
assert_eq "the new widgets are qs.Haseen.Widgets types" "4" \
    "$(grep -cE '^(PanelHero|PanelActionButton|PanelToolTip|FilterInput) 1\.0 ' "$SHELL_DIR/Haseen/Widgets/qmldir")"
assert_eq "easeOut is Omarchy's line, as plan 220 may write it too" "1" \
    "$(grep -cxF '    readonly property var easeOut: [0.23, 1.0, 0.32, 1.0, 1.0, 1.0]' "$SHELL_DIR/Haseen/Theme.qml")"

if [[ ! -x $QS_BIN ]]; then
    skip "Quickshell not installed"
else
    # controls_run BASE: the harness at font base-size BASE; RESULT -> R.
    controls_run() {
        sandbox "panel-controls-$1"
        local state="$HOME/.local/state/haseen/current/theme" plugins="$XDG_CONFIG_HOME/haseen/plugins"
        mkdir -p "$state" "$plugins/fixture.tall" "$plugins/fixture.w"
        jq -n --arg base "$1" '{mode: "dark", background: "#101010", foreground: "#d0d0d0", accent: "#3366ff", urgent: "#cc3333",
            fontMono: "Fixture Mono", fontSize: 12, radius: 6,
            shellValues: {"font.base-size": $base, "bar.notch-height": "34", "popups.border-width": "2 0",
                "tooltip.border-width-top": "3"}}' >"$state/shell.json"
        printf '{"bar":{"left":["fixture.w"],"center":[],"right":[]},"plugins":{"fixture.w":{"enabled":true},"fixture.tall":{"enabled":true}}}\n' \
            >"$XDG_CONFIG_HOME/haseen/shell.json"
        printf '{"schemaVersion":1,"id":"fixture.tall","name":"Tall","version":"1.0.0","kinds":["panel"],"entry":{"panel":"Panel.qml"}}\n' \
            >"$plugins/fixture.tall/manifest.json"
        cat >"$plugins/fixture.tall/Panel.qml" <<'QML'
import QtQuick
Item {
    property string pluginId
    property var settings
    property var screen
    implicitWidth: 200
    implicitHeight: 100
}
QML
        printf '{"schemaVersion":1,"id":"fixture.w","name":"W","version":"1.0.0","kinds":["bar-widget"],"entry":{"bar-widget":"Widget.qml"}}\n' \
            >"$plugins/fixture.w/manifest.json"
        cat >"$plugins/fixture.w/Widget.qml" <<'QML'
import QtQuick
Item {
    property string pluginId
    property var settings
    property var screen
    implicitWidth: 40
    implicitHeight: 20
}
QML
        local harness="$SANDBOX/shell" entry
        mkdir -p "$harness"
        for entry in "$SHELL_DIR"/*; do
            [[ ${entry##*/} == shell.qml ]] || ln -s "$entry" "$harness/${entry##*/}"
        done
        cat >"$harness/shell.qml" <<'QML'
import QtQuick
import Quickshell
import QtTest
import qs.Haseen
import qs.Haseen.Widgets
import qs.Commons as Commons
import "PanelPlacement.js" as Placement

ShellRoot {
    id: probe
    property var r: ({})
    property int step: 0
    property double mark: 0
    property double closeAt: 0
    property double closedAfter: -1
    property int closedCount: 0
    property bool live: false
    property bool cardOpen: true
    property int cards: 0
    property var card: null
    // Frames seen between the ends of an animation: proof it animated,
    // whatever the timer's own timing on a loaded machine.
    property var seen: ({})
    function note(key) { if (!seen[key]) { const s = Object.assign({}, seen); s[key] = true; seen = s; } }

    function since() { return Date.now() - mark; }
    function next() { step++; mark = Date.now(); }
    function find(item, pred) {
        if (!item) return null;
        if (pred(item)) return item;
        for (const c of item.children) { const hit = find(c, pred); if (hit) return hit; }
        return null;
    }
    function named(item, name) { return find(item, o => o.objectName === name); }
    function textOf(item, text) { return find(item, o => o.text === text && o.font !== undefined); }
    function col(c) { return String(c); }
    function finish() { console.log("RESULT " + JSON.stringify(probe.r)); Qt.quit(); }

    FloatingWindow {
        id: win
        visible: true
        implicitWidth: 1000
        implicitHeight: 400
        color: "transparent"

        Column {
            spacing: 4
            PanelSurface { id: sides; Rectangle { width: 100; height: 50; color: "transparent" } }
            PanelHero {
                id: hero
                width: 360
                iconText: "A"
                title: "Sound"
                meta: "Speakers"
                trailingControl: Component { PanelSwitch {} }
            }
            Row {
                spacing: 4
                PanelActionButton { id: action; iconText: "x" }
                PanelActionButton { id: urgent; iconText: "x"; urgent: true }
                PanelActionButton { id: off; iconText: "x"; enabled: false }
                PanelActionButton { id: outline; iconText: "o"; outlined: true; hasCursor: true }
                PanelButton { id: button; text: "Go"; bordered: true; tooltipText: "Go there" }
                Pill { id: pill; text: "Balanced" }
                Pill { id: iconPill; text: "Balanced"; iconText: "B" }
            }
            TrackBar { id: track; width: 200; value: 0 }
            TrackBar { id: stepped; width: 200; steps: 3 }
            FilterInput { id: filter; width: 200; text: "abc" }
            // A child item, so its key events reach this window.
            TestEvent { id: ev }
        }
        PanelToolTip { id: tip; text: "Hint" }
    }

    Connections {
        id: knobWatch
        target: null
        function onXChanged() { if (target.x > 0 && target.x < track.width - track.knobSize) probe.note("knob"); }
    }
    Connections {
        target: button
        function onScaleChanged() { if (button.scale > 0.97 && button.scale < 1) probe.note(probe.step === 2 ? "buttonDown" : "buttonUp"); }
    }
    Connections {
        target: pill
        function onScaleChanged() { if (pill.scale > 0.97 && pill.scale < 1) probe.note("pillDown"); }
    }

    FloatingWindow {
        id: barWin
        visible: true
        implicitWidth: 1000
        implicitHeight: 28
        BarStrip {
            id: strip
            anchors.fill: parent
            screen: ({ name: "T-1", width: 1000, height: 800 })
            position: "top"
        }
    }

    LazyLoader {
        active: probe.live
        FloatingWindow {
            visible: true
            implicitWidth: Math.max(1, cardItem.implicitWidth)
            implicitHeight: Math.max(1, cardItem.windowHeight)
            color: "transparent"
            PanelCard {
                id: cardItem
                anchors.fill: parent
                pluginId: "fixture.tall"
                screen: Quickshell.screens[0]
                open: probe.cardOpen
                onViewportHeightChanged: if (heightLive && viewportHeight > 100 && viewportHeight < 300) probe.note(windowHeight >= 300 + verticalInset ? "growing" : "growingCropped")
                onShownChanged: if (shown > 0 && shown < 1) probe.note((open ? "opening" : "closing") + (probe.cards === 1 ? "" : "Orphan"))
                onClosed: {
                    probe.closedCount++;
                    if (probe.closedAfter < 0) probe.closedAfter = Date.now() - probe.closeAt;
                    probe.live = false;
                }
                Component.onCompleted: { probe.cards++; probe.card = cardItem; }
                Component.onDestruction: probe.cards--
            }
        }
    }

    Timer {
        interval: 15
        repeat: true
        running: true
        onTriggered: {
            const S = probe;
            switch (S.step) {
            case 0: {
                if (Object.keys(Theme.tokens).length === 0 || Plugins.componentUrl("fixture.tall", "panel") === "" || !strip.slots["fixture.w"] || !strip.slots["fixture.w"].shown) {
                    if (S.since() > 8000 && S.mark > 0) { S.r.notReady = true; S.finish(); }
                    if (S.mark === 0) S.mark = Date.now();
                    break;
                }
                const sp = Theme.popups.borderSpec, tp = Theme.tooltip.borderSpec;
                S.r.tokens = {
                    easeOut: Theme.easeOut, compatEaseOut: Commons.Style.easeOut,
                    dim: S.col(Theme.dim(Theme.foreground)) === S.col(Qt.darker(Theme.foreground, 1.4)),
                    dimValue: S.col(Theme.dim(Theme.foreground)),
                    notch: Theme.barMetrics.notchHeight, compatNotch: Commons.Style.bar.notchHeight,
                    iconSlot: Theme.barMetrics.iconSlot, base: Theme.font.baseSize,
                    popupWidths: sp.widths, popupWidth: sp.width, tooltipWidths: tp.widths
                };
                S.r.sides = { size: [sides.implicitWidth, sides.implicitHeight], native: sides.border.width, ring: sides.ringBorder };
                const meta = S.textOf(hero, "SPEAKERS"), title = S.textOf(hero, "Sound"), icon = S.textOf(hero, "A");
                S.r.hero = {
                    meta: meta ? [meta.font.pixelSize, meta.font.bold, meta.font.letterSpacing, S.col(meta.color) === S.col(Theme.dim(Theme.foreground))] : null,
                    title: title ? [title.font.pixelSize, title.font.bold, S.col(title.color) === S.col(Theme.foreground)] : null,
                    icon: icon ? icon.font.pixelSize : null,
                    labelsX: title ? Math.round(title.mapToItem(hero, 0, 0).x) : null, iconWidth: icon ? Math.round(icon.width) : null,
                    trailing: hero.trailingItem ? [Math.round(hero.trailingItem.mapToItem(hero, 0, 0).x + hero.trailingItem.width), Math.round(hero.trailingInset - hero.trailingItem.width)] : null,
                    width: hero.width
                };
                S.r.action = {
                    size: [action.width, action.height, action.width % 2], rest: action.color.a,
                    urgentHover: S.col(urgent.hoverColor) === S.col(Theme.urgent),
                    offGlyph: S.col(S.textOf(off, "x").color) === S.col(Qt.darker(Theme.foreground, 2.0))
                };
                action.hasCursor = true;
                S.r.tip = { delay: tip.delay, padding: tip.padding,
                    text: [tip.contentItem.leftPadding, tip.contentItem.rightPadding, tip.contentItem.topPadding, tip.contentItem.bottomPadding],
                    size: tip.contentItem.font.pixelSize };
                S.r.pills = [pill.implicitWidth, iconPill.implicitWidth];
                // FilterInput: the caret stays at the end, nothing is selected.
                filter.forceActiveFocus();
                filter.cursorPosition = 0;
                const pos = filter.cursorPosition;
                filter.select(0, 2);
                S.r.filter = { pos: pos, selected: filter.selectedText, delegate: filter.cursorDelegate !== null };
                // Keys go to the active window: make it this one first.
                filter.Window.window.requestActivate();
                // TrackBar: the track inset by knob/2; notches at each step.
                const t = S.named(track, "trackBarTrack");
                S.r.track = { x: t.x, width: t.width, knob: track.knobSize, ends: [track.trackX(0), track.trackX(1)],
                    ticks: stepped.children.filter(c => c.objectName === "trackBarTick").length,
                    plainTicks: track.children.filter(c => c.objectName === "trackBarTick").length,
                    ring: S.col(S.named(track, "trackBarKnob").border.color) === S.col(Theme.bar.background) };
                knobWatch.target = S.named(track, "trackBarKnob");
                track.value = 1;
                S.next();
                break;
            }
            case 1:
                // Not before the colour's own 60 ms fade has ended.
                if (S.since() < 300) break;
                S.r.action.hot = S.col(action.color) === S.col(Theme.hoverFillFor(Theme.foreground, Theme.foreground));
                S.r.action.outlined = [outline.color.a, S.col(outline.border.color) === S.col(Theme.hoverBorderFor(Theme.accent, Theme.accent)), S.col(S.textOf(outline, "o").color) === S.col(Theme.accent)];
                filter.forceActiveFocus();
                ev.keyClick(Qt.Key_D, Qt.NoModifier, -1);
                ev.keyClick(Qt.Key_X, Qt.AltModifier, -1);
                S.r.filter.text = filter.text;
                S.r.filter.focus = filter.activeFocus;
                action.hasCursor = false;
                S.r.track.end = S.named(track, "trackBarKnob").x;
                S.r.track.glided = !!S.seen.knob;
                // A drag follows the pointer at once.
                ev.mousePress(track, 100, track.height / 2, Qt.LeftButton, 0, -1);
                S.r.track.dragKnob = S.named(track, "trackBarKnob").x;
                ev.mouseRelease(track, 100, track.height / 2, Qt.LeftButton, 0, -1);
                // PanelButton gives under a press.
                ev.mousePress(button, button.width / 2, button.height / 2, Qt.LeftButton, 0, -1);
                S.next();
                break;
            case 2:
                if (S.since() < 300) break;
                S.r.press = { buttonHeld: button.scale };
                ev.mouseRelease(button, button.width / 2, button.height / 2, Qt.LeftButton, 0, -1);
                S.next();
                break;
            case 3:
                if (S.since() < 300) break;
                S.r.press.buttonUp = button.scale;
                ev.mousePress(pill, pill.width / 2, pill.height / 2, Qt.LeftButton, 0, -1);
                S.next();
                break;
            case 4:
                if (S.since() < 300) break;
                S.r.press.pillHeld = pill.scale;
                ev.mouseRelease(pill, pill.width / 2, pill.height / 2, Qt.LeftButton, 0, -1);
                S.next();
                break;
            case 5: {
                if (S.since() < 300) break;
                S.r.press.pillUp = pill.scale;
                S.r.press.seen = [!!S.seen.buttonDown, !!S.seen.buttonUp, !!S.seen.pillDown];
                // The bar: a panel a key opens hangs under its widget.
                const slot = strip.slots["fixture.w"], c = slot.mapToItem(null, slot.width / 2, slot.height / 2);
                const o = strip.openerFor("fixture.w");
                S.r.bar = { ids: strip.barIds(), centre: o ? o.centre : null, expect: c.x, id: o ? o.id : null,
                    none: strip.openerFor("fixture.none"), position: o ? o.position : null,
                    home: [Placement.home("fixture.w", {}, strip.barIds()), Placement.home("fixture.cal", { "fixture.cal": "fixture.w" }, strip.barIds()), Placement.home("fixture.cal", {}, strip.barIds())] };
                // The card: open.
                S.cardOpen = true;
                S.live = true;
                S.next();
                break;
            }
            case 6:
                if (S.since() < 20 || !S.card) break;
                S.r.open = { cards: S.cards, growFrom: S.card.growFrom, width: S.card.surface.width };
                S.next();
                break;
            case 7: {
                if (S.since() < 300) break;
                const c = S.card;
                S.r.open.faded = !!S.seen.opening;
                S.r.open.scaleEnd = c.surface.transform[0].xScale;
                S.r.open.end = c.shown;
                S.r.open.live = c.heightLive;
                S.r.open.inset = c.verticalInset;
                S.r.open.window = c.windowHeight;
                // Grow the content: the window takes the new height at once,
                // the card grows into it.
                c.slot.item.implicitHeight = 300;
                S.r.grow = { window: c.windowHeight };
                S.next();
                break;
            }
            case 8:
                S.next();
                break;
            case 9:
                if (S.since() < 350) break;
                S.r.grow.end = [S.card.viewportHeight, S.card.windowHeight, S.card.surface.height];
                S.card.slot.item.implicitHeight = 100;
                S.r.shrink = { window: S.card.windowHeight };
                S.next();
                break;
            case 10:
                if (S.since() < 20) break;
                S.r.shrink.mid = [S.card.viewportHeight, S.card.windowHeight];
                S.next();
                break;
            case 11: {
                if (S.since() < 350) break;
                const c = S.card;
                S.r.shrink.end = [c.viewportHeight, c.windowHeight];
                // Taller than the screen allows: capped, and it scrolls.
                c.slot.item.implicitHeight = 5000;
                S.next();
                break;
            }
            case 12: {
                if (S.since() < 350) break;
                const c = S.card, vp = c.surface.children[c.surface.children.length - 1].children[0];
                S.r.cap = { max: c.maxCardHeight, viewport: c.viewportHeight, card: c.surface.height, screen: Quickshell.screens[0].height,
                    bar: Config.barThickness, gaps: Theme.gapsOut, interactive: vp ? vp.interactive : null, clip: vp ? vp.clip : null };
                c.slot.item.implicitHeight = 100;
                S.next();
                break;
            }
            case 13:
                if (S.since() < 350) break;
                // Close: the card goes over 120 ms, then the window.
                S.closeAt = Date.now();
                S.cardOpen = false;
                S.next();
                break;
            case 14:
                S.r.close = { enabled: S.card ? S.card.surface.enabled : null };
                S.next();
                break;
            case 15:
                if (S.since() < 400) break;
                S.r.close.faded = [!!S.seen.closing, !!S.seen.closingOrphan];
                S.r.close.after = S.closedAfter;
                S.r.close.end = S.cards;
                S.r.close.count = S.closedCount;
                // Reopened mid-fade: the same window comes back.
                S.closedAfter = -1;
                S.closedCount = 0;
                S.cardOpen = true;
                S.live = true;
                S.next();
                break;
            case 16:
                if (S.since() < 300) break;
                // As once its window was active: the keyboard on demand.
                S.card.focusPrimed = true;
                S.closeAt = Date.now();
                S.cardOpen = false;
                S.next();
                break;
            case 17:
                if (S.since() < 40) break;
                S.cardOpen = true;
                S.r.reprimed = S.card ? S.card.focusPrimed : null;
                S.next();
                break;
            case 18:
                if (S.since() < 400) break;
                S.r.reopen = { cards: S.cards, closed: S.closedCount, shown: S.card ? S.card.shown : null };
                S.r.grew = [!!S.seen.growing, !!S.seen.growingCropped];
                // Animations off: no motion, closed at once.
                Theme.reduceMotion = true;
                S.cardOpen = false;
                S.next();
                break;
            case 19:
                if (S.since() < 60) break;
                S.r.reduce = { closed: S.closedCount, cards: S.cards };
                S.cardOpen = true;
                S.live = true;
                S.next();
                break;
            case 20:
                if (S.since() < 30) break;
                S.r.reduce.shown = S.card ? S.card.shown : null;
                S.cardOpen = false;
                S.next();
                break;
            case 21:
                if (S.since() < 60) break;
                S.r.reduce.end = S.cards;
                S.finish();
                break;
            }
        }
    }
    Timer {
        interval: 30000
        running: true
        onTriggered: { probe.r.timeout = probe.step; probe.finish(); }
    }
}
QML
        local pid status=0
        setsid env QT_QPA_PLATFORM=offscreen QT_QPA_PLATFORMTHEME='' QT_QUICK_BACKEND=software QT_FORCE_STDERR_LOGGING=1 \
            timeout -k 5 60 "$QS_BIN" -p "$harness" >"$SANDBOX/qs.out" 2>&1 &
        pid=$!
        wait "$pid" || status=$?
        kill -- -"$pid" 2>/dev/null || true
        OUTPUT="$(cat "$SANDBOX/qs.out")"
        R="$(sed -n 's/^.*RESULT //p' <<<"$OUTPUT" | tail -n1)"
        [[ -n $R ]] || _fail "the controls harness produced a result (base $1, exit $status)" "$OUTPUT"
    }
    g() { jq -c "$1" <<<"$R"; }

    controls_run 12
    assert_eq "every fixture loaded, no timeout" "null null" "$(g .notReady) $(g .timeout)"
    assert_not_contains "no QML warning from the controls" "$OUTPUT" "Haseen/Widgets/"
    assert_not_contains "no QML warning from the card" "$OUTPUT" "PanelCard.qml"
    # Tokens.
    assert_eq "easeOut is Omarchy's curve (Style.qml:371)" "[0.23,1,0.32,1,1,1]" "$(g .tokens.easeOut)"
    assert_eq "and the compat Style re-exports it" "[0.23,1,0.32,1,1,1]" "$(g .tokens.compatEaseOut)"
    assert_eq "dim() is Qt.darker(c, 1.4)" "true" "$(g .tokens.dim)"
    assert_eq "notchHeight is the [bar] key, unscaled" "34 34" "$(g .tokens.notch) $(g .tokens.compatNotch)"
    assert_eq "a two-value border width is top/bottom, left/right" '{"top":2,"right":0,"bottom":2,"left":0}' "$(g .tokens.popupWidths)"
    assert_eq "width stays the top width for uniform callers" "2" "$(g .tokens.popupWidth)"
    assert_eq "a -top key overrides one side" '{"top":3,"right":1,"bottom":1,"left":1}' "$(g .tokens.tooltipWidths)"
    assert_eq "an uneven card is a ring, inset per side" '{"size":[128,82],"native":0,"ring":true}' "$(g .sides)"
    # PanelHero.
    assert_eq "hero caption: caption size, bold, letterSpacing 1.2 (font units round it), dim()" "[10,true,true,true]" \
        "$(jq -c '.hero.meta | [.[0], .[1], ((.[2] - 1.2) | fabs < 0.02), .[3]]' <<<"$R")"
    assert_eq "hero title: title size, bold, foreground" "[14,true,true]" "$(g .hero.title)"
    assert_eq "hero glyph at display size" "24" "$(g .hero.icon)"
    slot=$(((24 * 7 + 3) / 6))
    iw=$(g .hero.iconWidth)
    assert_eq "labels 14 px past the glyph's slot, as Omarchy 4.6 sets them" "$(((iw > slot ? iw : slot) + 14))" "$(g .hero.labelsX)"
    assert_eq "the trailing control ends at the hero's edge, 12 px reserved" "[360,12]" "$(g .hero.trailing)"
    # PanelActionButton.
    assert_eq "action button: square, odd, 23 px at base 12" "[23,23,1]" "$(g .action.size)"
    assert_eq "borderless and clear at rest" "0" "$(g .action.rest)"
    assert_eq "the hover-cursor fill under a cursor" "true" "$(g .action.hot)"
    assert_eq "urgent hovers in the urgent colour" "true" "$(g .action.urgentHover)"
    assert_eq "outlined: no fill, an accent outline and glyph (Omarchy 4.6)" "[0,true,true]" "$(g .action.outlined)"
    assert_eq "disabled dims the glyph" "true" "$(g .action.offGlyph)"
    # PanelToolTip.
    assert_eq "tooltip: Omarchy's 400 ms delay, no outer padding" "400 0" "$(g .tip.delay) $(g .tip.padding)"
    assert_eq "text padding: border + control padding per side" "[11,11,9,7]" "$(g .tip.text)"
    assert_eq "tooltip text at body-small" "11" "$(g .tip.size)"
    # FilterInput.
    assert_eq "the caret is pinned to the end" "3" "$(g .filter.pos)"
    assert_eq "nothing is ever selected" '""' "$(g .filter.selected)"
    assert_eq "the caret is drawn by an empty delegate" "true" "$(g .filter.delegate)"
    assert_eq "a key types, an Alt chord does not" '"abcd"' "$(g .filter.text)"
    # TrackBar.
    assert_eq "the track is inset by knob/2 at both ends" "7 186 14" "$(g .track.x) $(g .track.width) $(g .track.knob)"
    assert_eq "trackX spans the inset track" "[7,193]" "$(g .track.ends)"
    assert_eq "notches at each of 3 steps, none on a plain bar" "4 0" "$(g .track.ticks) $(g .track.plainTicks)"
    assert_eq "the knob ring is the bar's background" "true" "$(g .track.ring)"
    assert_eq "a new value glides (140 ms OutCubic) and lands" "true 186" "$(g .track.glided) $(g .track.end)"
    assert_eq "a drag follows the pointer at once" "93" "$(g .track.dragKnob)"
    # Press give.
    assert_eq "PanelButton and Pill give to 0.97 when held" "0.97 0.97" "$(g .press.buttonHeld) $(g .press.pillHeld)"
    assert_eq "over Omarchy's 160 ms ease-out, down and back up" "[true,true,true]" "$(g .press.seen)"
    assert_eq "and come back on release" "1 1" "$(g .press.buttonUp) $(g .press.pillUp)"
    assert_eq "an icon widens a pill" "yes" "$(jq -r 'if .pills[1] > .pills[0] then "yes" else "no" end' <<<"$R")"
    # The bar measures the widget a key-opened panel hangs under.
    assert_eq "the widget is on the bar" '["fixture.w"]' "$(g .bar.ids)"
    assert_eq "openerFor measures it as a press would" "$(g .bar.expect)" "$(g .bar.centre)"
    assert_eq "with its id and edge" '"fixture.w" "top"' "$(g .bar.id) $(g .bar.position)"
    assert_eq "a widget not on the bar has no opener" "null" "$(g .bar.none)"
    assert_eq "home: the same id, a taught widget, else none" '["fixture.w","fixture.w",""]' "$(g .bar.home)"
    # The card's motion.
    assert_eq "one window while open" "1" "$(g .open.cards)"
    assert_eq "it fades and grows in, to full size" "true 1" "$(g .open.faded) $(g .open.scaleEnd)"
    assert_eq "from the middle of its bar-facing edge without an opener" "{\"x\":$(jq '.open.width / 2' <<<"$R"),\"y\":0}" "$(g .open.growFrom)"
    assert_eq "shown by 300 ms, height changes live" "1 true" "$(g .open.end) $(g .open.live)"
    inset=$(g .open.inset)
    assert_eq "window = content + inset" "$((100 + inset))" "$(g .open.window)"
    assert_eq "growing: the window takes the new height at once" "$((300 + inset))" "$(g .grow.window)"
    assert_eq "the card grows into it over 200 ms, never cropped by the window" "[true,false]" "$(g .grew)"
    assert_eq "and lands" "[300,$((300 + inset)),$((300 + inset))]" "$(g .grow.end)"
    assert_eq "shrinking: the window waits for the card" "$((300 + inset))" "$(g .shrink.window)"
    assert_eq "mid-shrink the window is still the taller" "$((300 + inset))" "$(jq '.shrink.mid[1]' <<<"$R")"
    assert_eq "then settles on the new height" "[100,$((100 + inset))]" "$(g .shrink.end)"
    want=$(jq '.cap.screen - .cap.bar - 2 * .cap.gaps' <<<"$R")
    assert_eq "the card is capped to the screen less the bar and 2 x gapsOut" "$want $want" "$(g .cap.max) $(g .cap.card)"
    assert_eq "the content scrolls inside it" "true true" "$(g .cap.interactive) $(g .cap.clip)"
    assert_eq "closing: the card fades with its window still there, never after" "[true,false]" "$(g .close.faded)"
    assert_eq "a going card takes no input" "false" "$(g .close.enabled)"
    assert_eq "closed after the 120 ms fade, once" "yes 1" \
        "$(jq -r 'if .close.after >= 100 and .close.after < 400 then "yes" else "no" end' <<<"$R") $(g .close.count)"
    assert_eq "then the LazyLoader destroys the window: none left" "0" "$(g .close.end)"
    assert_eq "reopened mid-fade: the same window, never closed" '{"cards":1,"closed":0,"shown":1}' "$(g .reopen)"
    assert_eq "and it asks for the keyboard exclusively again" "false" "$(g .reprimed)"
    assert_eq "animations off: closed at once, nothing left" '{"closed":1,"cards":0,"shown":1,"end":0}' "$(jq -c '{closed: .reduce.closed, cards: .reduce.cards, shown: .reduce.shown, end: .reduce.end}' <<<"$R")"

    # Base 24: the bar tokens double, the notch does not; the action button
    # stays odd.
    controls_run 24
    assert_eq "base 24: bar tokens scale, the notch stays 34" "54 34" "$(g .tokens.iconSlot) $(g .tokens.notch)"
    assert_eq "base 24: the action button is still odd (45)" "[45,45,1]" "$(g .action.size)"
fi
