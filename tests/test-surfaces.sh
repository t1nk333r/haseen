# shellcheck shell=bash
# haseen:covers bin/haseen-plugin-validate share/haseen/VERSION share/haseen/default/shell.json
# haseen:covers share/haseen/omarchy/bin/omarchy share/haseen/shell/**
# Run through tests/run.sh: it sources tests/lib.sh, whose sandbox moves HOME
# off the live machine. Run directly, the fixtures land in the real ~/.config.
[[ -v TESTS_RUN ]] || { echo "run it as: tests/run.sh ${BASH_SOURCE[0]}" >&2; return 2 2>/dev/null || exit 2; }
# System surfaces (plan 010): the notifications, osd, launcher, lock, idle,
# polkit and session built-ins. Manifests validate, IPC roles have exactly
# one provider, widgets use Theme tokens only, and timers follow the
# architecture 6 rule (none under 2 s except marked single-shot UI timeouts).

SHELL_DIR="$HASEEN_PATH/shell"
PLUGINS="$SHELL_DIR/plugins"
SURFACES=(haseen.notifications haseen.osd haseen.launcher haseen.lock haseen.idle haseen.polkit haseen.session)
# haseen.notifications is the fallback daemon (plan 025): not started by default.
SERVICES=(haseen.pager haseen.osd haseen.polkit haseen.idle haseen.lock)

# timer_violations DIR... — one line per Timer that breaks the rule: an
# unmarked Timer needs a literal interval >= 2000; a Timer whose previous
# line is `// haseen:ui-timeout` must say `repeat: false`.
timer_violations() {
    find "$@" -name '*.qml' -print0 | xargs -0 -r awk '
        FNR == 1 { depth = 0; inside = 0 }
        !inside && /^[[:space:]]*Timer[[:space:]]*\{/ {
            inside = 1; depth = 0; start = FNR
            marked = (prev ~ /\/\/[[:space:]]*haseen:ui-timeout/)
            interval = ""; single = 0; repeating = 0
        }
        inside {
            if (match($0, /^[[:space:]]*interval:[[:space:]]*[0-9]+[[:space:]]*$/)) {
                interval = $0; gsub(/[^0-9]/, "", interval)
            }
            if ($0 ~ /^[[:space:]]*repeat:[[:space:]]*false/) single = 1
            if ($0 ~ /^[[:space:]]*repeat:[[:space:]]*true/) repeating = 1
            n = split($0, ch, "")
            for (i = 1; i <= n; i++) { if (ch[i] == "{") depth++; else if (ch[i] == "}") depth-- }
            if (depth <= 0) {
                inside = 0
                if (marked && (!single || repeating))
                    print FILENAME ":" start ": ui-timeout Timer must be repeat: false"
                else if (!marked && (interval == "" || interval + 0 < 2000))
                    print FILENAME ":" start ": Timer under 2000 ms without // haseen:ui-timeout"
            }
        }
        { prev = $0 }
    '
}

# --- manifests ---------------------------------------------------------------
sandbox surfaces-validate
capture haseen plugin validate "${SURFACES[@]}"
assert_status "surfaces validate" 0 "$STATUS"
for id in "${SURFACES[@]}"; do
    assert_contains "surface $id ok" "$OUTPUT" "ok: $id (builtin:"
done
assert_not_contains "surfaces request no network" "$OUTPUT" "warning:"

# --- roles: every routed IPC role has exactly one provider in the DEFAULT set --
# Built-ins may offer alternatives for a role (haseen.pager is the default
# notification daemon, haseen.notifications the lighter fallback, plan 025);
# what must hold is that the default shell.json never enables two at once.
role_provider() { # ROLE -> the built-in ids providing it
    jq -r --arg r "$1" 'select((.provides // []) | index($r)) | .id' "$PLUGINS"/*/manifest.json | paste -sd' '
}
default_ids="$(jq -r '[.bar.left, .bar.center, .bar.right, .services] | add | unique | .[]' "$HASEEN_PATH/default/shell.json")"
default_provider() { # ROLE -> the providers of ROLE that the default config enables
    # A provider is active when the default config lists it, or when it has no
    # service kind at all (panels such as the launcher and the menu register
    # from the registry and are never listed).
    local id
    for id in $(role_provider "$1"); do
        if grep -qx "$id" <<<"$default_ids" ||
            ! jq -e '.kinds | index("service")' "$PLUGINS/$id/manifest.json" >/dev/null; then
            echo "$id"
        fi
    done | paste -sd' '
}
assert_eq "only notifications has alternative providers" "notifications" \
    "$(jq -r '.provides[]?' "$PLUGINS"/*/manifest.json | sort | uniq -d | paste -sd' ')"
assert_eq "default notifications provider" "haseen.pager" "$(default_provider notifications)"
assert_eq "launcher role" "haseen.launcher" "$(role_provider launcher)"
assert_eq "lock role" "haseen.lock" "$(role_provider lock)"
while read -r role; do
    assert_eq "routed role '$role' has one default provider" "1" "$(default_provider "$role" | wc -w)"
done < <(grep -o 'routeRole("[a-z-]*"' "$SHELL_DIR/shell.qml" | cut -d'"' -f2 | sort -u)
# The functions shell.qml routes to (architecture 5.5) exist on the providers.
svc="$PLUGINS/haseen.notifications/Service.qml"
assert_contains "notifications.clear()" "$(cat "$svc")" "function clear(): void"
assert_contains "notifications.toggleDnd()" "$(cat "$svc")" "function toggleDnd(): void"
assert_contains "lock.lock()" "$(cat "$PLUGINS/haseen.lock/Service.qml")" "function lock(): void"
card="$PLUGINS/haseen.notifications/NotificationCard.qml"
assert_contains "the notification card is Omarchy's [notifications] surface" "$(cat "$card")" "Theme.notifications.background"
assert_contains "and uses its 12 px side padding" "$(cat "$card")" "Theme.space(12)"
# Plan 234: the recent list is as wide as a popup, sized like its sibling
# panels (Theme.panelWidth, plan 222), so the width setting scales with the font.
npanel="$(cat "$PLUGINS/haseen.notifications/Panel.qml")"
assert_contains "the notifications panel is sized like its siblings" "$npanel" "Theme.panelWidth("
assert_contains "from the popup's 380 default" "$npanel" ": 380)"
osd="$PLUGINS/haseen.osd/CardWindow.qml"
assert_contains "the OSD sits 67 px above the screen edge" "$(cat "$osd")" "Theme.space(67)"
assert_contains "the OSD card is the [popups] surface" "$(cat "$PLUGINS/haseen.osd/OsdCard.qml")" "Theme.popups.borderSpec"
assert_contains "launcher is a panel (toggle via the panel host)" \
    "$(jq -r '.kinds | join(" ")' "$PLUGINS/haseen.launcher/manifest.json")" "panel"
# Plan 117: the popups that are not panel cards follow their own Omarchy
# surface group rather than Theme.surface; the launcher the menu's (plan 223).
launcher="$PLUGINS/haseen.launcher/Panel.qml"
assert_contains "the launcher's rows are Omarchy's menu rows" "$(cat "$launcher")" "Theme.menu.selectedBackground"
assert_contains "with the selected border reserved on every row" "$(cat "$launcher")" 'Theme.surfaceSpec("menu", "selected-border"'
assert_contains "and a heading-size query line, not a boxed input" "$(cat "$launcher")" "font.pixelSize: MenuMetrics.headingSize"
assert_not_contains "the launcher no longer paints its old input box" "$(cat "$launcher")" "height: Theme.fontSize * 2.8"
lockview="$PLUGINS/haseen.lock/LockView.qml"
assert_contains "the lock field is Omarchy's 381 x 67" "$(cat "$lockview")" "readonly property int fieldWidth: 381"
assert_contains "with its 3 px outline" "$(cat "$lockview")" "readonly property int outlineThickness: 3"
assert_contains "in [lock]'s active border color" "$(cat "$lockview")" "Theme.lock.borderActive"
assert_contains "over the [lock] fill" "$(cat "$lockview")" "Theme.lock.background"

# Plan 122: the launcher opens at the menu's size, so SUPER + D and
# SUPER + SPACE show the same card.
menu="$PLUGINS/haseen.menu/Panel.qml"
metrics="$PLUGINS/../Haseen/MenuMetrics.qml"
assert_contains "the menu still takes its numbers from MenuStyle.js" "$(cat "$menu")" "Style.WIDTH"
assert_contains "the launcher's rows are the menu's rows" "$(cat "$launcher")" "MenuMetrics.detailRowHeight : MenuMetrics.baseRowHeight"
assert_contains "and its header the menu's" "$(cat "$launcher")" "readonly property int headerHeight: MenuMetrics.headerHeight"
assert_contains "its card is the menu's width, scaled" "$(cat "$launcher")" "MenuMetrics.space(menuWidth)"
assert_contains "padded by the difference of the two paddings" "$(cat "$launcher")" "MenuMetrics.contentMargin - Theme.spacing.popupPadding"
assert_contains "the card's width works out to the menu's" "$(cat "$metrics")" "readonly property int width: space(300)"
assert_contains "with the menu's 18 px content margin" "$(cat "$metrics")" "readonly property int contentMargin: space(18)"
assert_contains "and its 50 px row" "$(cat "$metrics")" "readonly property int baseRowHeight: Math.max(space(50)"
assert_eq "ten rows at rest, the menu's root list" "10" \
    "$(jq -r '.settings.maxResults.default' "$PLUGINS/haseen.launcher/manifest.json")"
assert_eq "the launcher's width is the menu's 300" "300" \
    "$(jq -r '.settings.width.default' "$PLUGINS/haseen.launcher/manifest.json")"

# The launcher opens where the menu's card sits: the middle of the screen,
# not under the bar (owner, 2026-10-26, "still in the sky move down"), as
# the menu's own overlay card since plan 223.
assert_eq "the launcher opens centered like the menu" "overlay" \
    "$(jq -r '.settings.placement.default' "$PLUGINS/haseen.launcher/manifest.json")"
assert_eq "and the menu still opens as its overlay card" "overlay" \
    "$(jq -r '.settings.placement.default' "$PLUGINS/haseen.menu/manifest.json")"

# Neither launcher dims the desktop behind it (owner, 2026-10-25).
assert_not_contains "the menu paints no scrim behind its card" "$(cat "$menu")" "color: root.scrim"
assert_not_contains "and keeps no scrim token" "$(cat "$PLUGINS/haseen.menu/MenuStyle.js")" "SCRIM"
assert_not_contains "the launcher paints no scrim either" "$(cat "$launcher")" "scrim"
# The overlay placement's description and the menu's header said "dimmed
# screen" after plan 123 removed the dim (plan 197).
assert_not_contains "the overlay placement is not described as dimming the screen" \
    "$(jq -r '.settings.placement.description' "$PLUGINS/haseen.menu/manifest.json")" "dimmed"
assert_not_contains "nor is the menu in its header" "$(sed -n '1,30p' "$menu")" "dimmed screen"


# --- default shell.json starts the services ----------------------------------
for id in "${SERVICES[@]}"; do
    assert_eq "default services list $id" "yes" \
        "$(jq -r --arg id "$id" 'if (.services | index($id)) then "yes" else "no" end' "$HASEEN_PATH/default/shell.json")"
done
# `services` is the enable list for everything non-visual, so an overlay (a
# plugin that owns its own layer surface) belongs there as much as a service.
while read -r id; do
    kinds="$(jq -r '.kinds | join(" ")' "$PLUGINS/$id/manifest.json")"
    assert_eq "service id $id is a service or an overlay" "yes" \
        "$(if [[ $kinds == *service* || $kinds == *overlay* ]]; then echo yes; else echo "no ($kinds)"; fi)"
done < <(jq -r '.services[]' "$HASEEN_PATH/default/shell.json")

# --- entry contract: every entry file takes pluginId/settings/screen ---------
for id in "${SURFACES[@]}"; do
    while read -r entry; do
        body="$(cat "$PLUGINS/$id/$entry")"
        for prop in "property string pluginId" "property var settings" "property var screen"; do
            assert_contains "$id/$entry declares $prop" "$body" "$prop"
        done
    done < <(jq -r '.entry[]' "$PLUGINS/$id/manifest.json")
done

# --- resource and theme rules -------------------------------------------------
surface_dirs=()
for id in "${SURFACES[@]}"; do surface_dirs+=("$PLUGINS/$id"); done
assert_eq "no hex color literals in surfaces" "" \
    "$(grep -rnE '#[0-9a-fA-F]{3,8}\b' "${surface_dirs[@]}" --include='*.qml' --include='*.js' || true)"
assert_eq "no Timer under 2000 ms except marked single-shot UI timeouts" "" "$(timer_violations "$SHELL_DIR")"
# Windows owned by services exist only while shown (LazyLoader), apart from
# the session lock, whose surfaces Quickshell creates only while locked. A
# window may sit in a file of its own that a LazyLoader loads by URL
# (haseen.lock's PreviewWindow.qml).
for id in "${SERVICES[@]}"; do
    f="$PLUGINS/$id/Service.qml"
    windows=("$f")
    while IFS= read -r src; do windows+=("$PLUGINS/$id/$src"); done < <(sed -n 's/.*source: Qt.resolvedUrl("\([^"]*\.qml\)").*/\1/p' "$f")
    assert_eq "$id: every PanelWindow sits in a LazyLoader" \
        "$(cat "${windows[@]}" | grep -c 'PanelWindow {')" "$(grep -c 'LazyLoader {' "$f")"
done
assert_eq "notifications are memory-only (no FileView/Process)" "" \
    "$(grep -rnE 'FileView|Process \{|execDetached' "$PLUGINS/haseen.notifications" || true)"

# The checker itself: it must flag what the rule forbids and pass the rest.
T="$SANDBOX/timers"
mkdir -p "$T"
printf 'Item {\n    Timer {\n        interval: 500\n    }\n}\n' >"$T/Fast.qml"
printf 'Item {\n    // haseen:ui-timeout\n    Timer {\n        interval: 500\n        repeat: true\n    }\n}\n' >"$T/MarkedRepeat.qml"
printf 'Item {\n    Timer {\n        interval: root.ms\n    }\n}\n' >"$T/Expr.qml"
printf 'Item {\n    Timer {\n        interval: 2000\n        repeat: true\n    }\n}\n' >"$T/Slow.qml"
printf 'Item {\n    // haseen:ui-timeout\n    Timer {\n        interval: Math.max(a, 1)\n        repeat: false\n        onTriggered: { x() }\n    }\n}\n' >"$T/Marked.qml"
out="$(timer_violations "$T")"
assert_contains "checker flags an unmarked 500 ms timer" "$out" "Fast.qml:2:"
assert_contains "checker flags a repeating ui-timeout" "$out" "MarkedRepeat.qml:3:"
assert_contains "checker flags an unmarked expression interval" "$out" "Expr.qml:2:"
assert_not_contains "checker accepts a 2 s timer" "$out" "Slow.qml"
assert_not_contains "checker accepts a marked single-shot timer" "$out" "Marked.qml"

# --- lock safety and session commands ----------------------------------------
assert_eq "lock preview defaults to off" "false" \
    "$(jq -r '.settings.preview.default' "$PLUGINS/haseen.lock/manifest.json")"
assert_eq "lock uses the system login PAM service by default" "login" \
    "$(jq -r '.settings.pamConfig.default' "$PLUGINS/haseen.lock/manifest.json")"
assert_contains "session lock starts unlocked" "$(cat "$PLUGINS/haseen.lock/Service.qml")" "locked: false"
session="$(cat "$PLUGINS/haseen.session/Panel.qml")"
# Power actions go through `haseen system` (plan 197), boot entries through
# `haseen boot into` (plan 302); test-session-panel.sh presses each row in the
# engine.
assert_contains "session falls back to loginctl lock-session" "$session" '"loginctl", "lock-session"'
for cmd in 'Apps.launch([root.cli, "system", verb])' 'Apps.launch([root.cli, "boot", "into", action.entry'; do
    assert_contains "session runs $cmd" "$session" "$cmd"
done
assert_not_contains "session never calls systemctl itself" "$session" '"systemctl"'
assert_not_contains "nor Hyprland's exit dispatcher" "$session" 'dsp.exit'
