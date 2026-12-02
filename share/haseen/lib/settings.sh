# shellcheck shell=bash
# settings.sh — the index of every haseen setting, where it is stored and
# which command changes it. Sourced, never executed.
#
# haseen keeps settings in six places on purpose, and this file is the map,
# not a seventh place. Nothing here owns state; every row points at the
# command that already does.
#
#   shell.json   ~/.config/haseen/shell.json, merged over the shipped default;
#                a plugin's settings fall back to its manifest's defaults.
#                User-authored, watched by the shell. Commands avoid rewriting
#                it so a hand-edited file keeps its shape.
#   config       other one-value files under ~/.config/haseen, each owned by
#                one command: the mono font (read by the theme render) and the
#                interface language (read by the shell and notifications).
#   flag         ~/.local/state/haseen/flags/<name>: the file existing means on.
#                Session state (do-not-disturb, recording), not configuration:
#                it must not survive into a config file the user edits, and the
#                shell watches each file individually (qs.Haseen.Flags).
#   hypr-toggle  ~/.local/state/haseen/toggles/hypr/<name>.lua, included by
#                share/haseen/default/hypr/init.lua. Hyprland reads Lua, so a
#                JSON setting would have to be re-emitted as Lua on every
#                change; the Lua file is the setting.
#   state        other files under ~/.local/state/haseen (active shell, the
#                remembered power profile per source, the current theme).
#   env          ~/.config/uwsm/env.d/60-haseen-defaults, read by the next
#                login and pushed into the running systemd user manager.
#
# Row format, tab separated:
#   key \t store \t location \t value \t setter \t takes
# `value` is resolved when the row is produced, in the user's terms; `setter`
# is the command line that changes it. `takes` says what `settings set` passes
# it: `value` appends the new value as is, `on-off` appends on or off,
# `inverted` appends the opposite (the command's on means the feature off),
# and `none` passes nothing (an editor opens the file; a command that toggles).

[[ -n ${HASEEN_SETTINGS_SH:-} ]] && return 0
HASEEN_SETTINGS_SH=1
# shellcheck source=common.sh
source "$(dirname "${BASH_SOURCE[0]}")/common.sh"

# Where the sibling commands live: share/haseen/lib -> <prefix>/bin. Works for
# the checkout, /usr/local and /usr alike, and does not depend on the router
# having exported PATH.
HASEEN_BIN_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/../../../bin" && pwd)"
# The defaults env file is uwsm's, not haseen's own config dir.
HASEEN_DEFAULTS_ENV="${XDG_CONFIG_HOME:-$HOME/.config}/uwsm/env.d/60-haseen-defaults"

# _settings_json_broken — true, with a warning, when the user's shell.json
# exists but does not parse. Its values cannot be read, so the rows fall back
# to the shipped defaults; say so instead of passing them off as the user's.
_settings_json_broken() {
    local user="$HASEEN_USER_CONFIG/shell.json"
    [[ -r $user ]] && have jq || return 1
    jq empty "$user" >/dev/null 2>&1 && return 1
    warn "$user does not parse: the shell.json values below are the shipped defaults, not yours (the shell keeps the last copy that parsed)"
    return 0
}

# _settings_json PATH DEFAULT — a value from the merged shell.json. PATH is a
# jq path; false and 0 are values, only an absent key falls through. Objects
# and arrays print as compact JSON, and so does a string holding a control
# character (a tab would split the row).
_settings_json() {
    local user="$HASEEN_USER_CONFIG/shell.json" def="$HASEEN_PATH/default/shell.json" v=""
    local pick="($1) | select(. != null) | if type == \"string\" and (explode | all(. >= 32)) then . else tojson end"
    have jq || {
        printf '%s' "$2"
        return 0
    }
    [[ -r $user ]] && v="$(jq -r "$pick" "$user" 2>/dev/null || true)"
    [[ -n $v ]] || { [[ -r $def ]] && v="$(jq -r "$pick" "$def" 2>/dev/null || true)"; }
    printf '%s' "${v:-$2}"
}

# _settings_plugin ID KEY — a plugin setting: the user's shell.json, else the
# shipped one, else the plugin manifest's default.
_settings_plugin() {
    local manifest="$HASEEN_PATH/shell/plugins/$1/manifest.json" v
    v="$(_settings_json ".plugins[\"$1\"].settings[\"$2\"]" "")"
    if [[ -z $v ]] && have jq && [[ -r $manifest ]]; then
        v="$(jq -r --arg k "$2" '.settings[$k].default | select(. != null) | if type == "string" and (explode | all(. >= 32)) then . else tojson end' "$manifest" 2>/dev/null || true)"
    fi
    printf '%s' "$v"
}

# _settings_flag NAME — on when the flag file exists.
_settings_flag() {
    [[ -e $HASEEN_USER_STATE/flags/$1 ]] && printf 'on' || printf 'off'
}

# _settings_toggle NAME — on when the Hyprland toggle file exists.
_settings_toggle() {
    [[ -e $HASEEN_USER_STATE/toggles/hypr/$1.lua ]] && printf 'on' || printf 'off'
}

# _settings_file PATH DEFAULT — the first line of PATH, or DEFAULT.
_settings_file() {
    local v=""
    [[ -r $1 ]] && IFS= read -r v <"$1"
    printf '%s' "${v:-$2}"
}

# _settings_row KEY STORE LOCATION VALUE SETTER [TAKES]
# No field may be empty: the readers split on tab, and bash collapses runs of
# whitespace delimiters, so an empty value would shift every later column. A
# tab or newline inside a value (a hand-edited state file) is written escaped.
_settings_row() {
    local value="${4:-(unset)}"
    value="${value//$'\t'/\\t}"
    value="${value//$'\n'/\\n}"
    printf '%s\t%s\t%s\t%s\t%s\t%s\n' "$1" "$2" "$3" "$value" "${5:-(read-only)}" "${6:-value}"
}

# settings_rows — every setting, in display order.
settings_rows() {
    local state="$HASEEN_USER_STATE" shell_json="$HASEEN_USER_CONFIG/shell.json"
    _settings_json_broken || true

    _settings_row theme state "$state/current/theme.name" \
        "$(_settings_file "$state/current/theme.name" "(none)")" "haseen theme set"
    _settings_row font.mono config "$HASEEN_USER_CONFIG/font" \
        "$(_settings_file "$HASEEN_USER_CONFIG/font" "(theme default)")" "haseen font set"
    _settings_row language config "$HASEEN_USER_CONFIG/language" \
        "$(_settings_file "$HASEEN_USER_CONFIG/language" en)" "haseen language"
    _settings_row shell state "$state/active-shell" \
        "$(_settings_file "$state/active-shell" haseen)" "haseen shell use"

    # The bar commands save shell.json and then tell the running shell; with
    # --dry-run they only print both steps (haseen shell ipc has no dry run).
    _settings_row bar.position shell.json "$shell_json" \
        "$(_settings_json .bar.position top)" "haseen bar position"
    _settings_row bar.height shell.json "$shell_json" \
        "$(_settings_json .bar.height 28)" "haseen config edit $shell_json" none
    _settings_row bar.transparent shell.json "$shell_json" \
        "$([[ $(_settings_json .bar.transparent false) == true ]] && echo on || echo off)" \
        "haseen bar transparent" on-off
    # Only a transparent bar shows it (plan 211); off by default.
    _settings_row bar.mist shell.json "$shell_json" \
        "$([[ $(_settings_json .bar.mist false) == true ]] && echo on || echo off)" \
        "haseen bar mist" on-off
    _settings_row frame.enabled shell.json "$shell_json" \
        "$(_settings_json .frame.enabled false)" "haseen config edit $shell_json" none
    _settings_row frame.thickness shell.json "$shell_json" \
        "$(_settings_json .frame.thickness 6)" "haseen config edit $shell_json" none
    # Unset means Theme.radius, Hyprland's decoration:rounding (plan 115).
    # The frame and the menu follow an edit at once; window corners are the
    # theme's own Hyprland rounding since plan 114, not this.
    _settings_row frame.radius shell.json "$shell_json" \
        "$(_settings_json .frame.radius "(window rounding)")" "haseen config edit $shell_json" none

    # Plugin settings a user is likely to look for: the battery warnings
    # (plan 075), the lock-key OSD (079), idle suspend (082), the clock's day
    # name (085), the clipboard preview (042) and the screensaver style,
    # the one with a command of its own. The rest are in each manifest
    # (`haseen plugin info <id>`).
    local plugin_key
    for plugin_key in haseen.battery:warnAt haseen.battery:criticalAt haseen.battery:criticalAction \
        haseen.osd:lockKeys haseen.idle:suspendAfter haseen.idle:onBattery \
        haseen.clock:showDayName haseen.clipboard:preview; do
        _settings_row "${plugin_key%%:*}.${plugin_key#*:}" shell.json "$shell_json" \
            "$(_settings_plugin "${plugin_key%%:*}" "${plugin_key#*:}")" "haseen config edit $shell_json" none
    done
    _settings_row haseen.screensaver.style shell.json "$shell_json" \
        "$(_settings_plugin haseen.screensaver style)" "haseen screensaver style"

    _settings_row dnd flag "$state/flags/dnd" "$(_settings_flag dnd)" "haseen toggle dnd" on-off
    _settings_row idle flag "$state/flags/idle-off" \
        "$([[ $(_settings_flag idle-off) == on ]] && echo off || echo on)" "haseen toggle idle" on-off
    _settings_row screensaver flag "$state/flags/screensaver-off" \
        "$([[ $(_settings_flag screensaver-off) == on ]] && echo off || echo on)" "haseen toggle screensaver" on-off
    _settings_row nightlight flag "$state/flags/nightlight" \
        "$(_settings_flag nightlight)" "haseen toggle nightlight" on-off
    # One command starts and stops a recording; it takes no on/off.
    _settings_row recording flag "$state/flags/recording" \
        "$(_settings_flag recording)" "haseen capture screenrecord" none

    # The Hyprland toggles are stored inverted (the file turns the default
    # off), so the reported value is the user-facing one. `haseen toggle gaps`
    # names the no-gaps mode (its on removes the gaps), so its value is
    # inverted on the way in; `haseen toggle animations` already speaks of
    # the animations themselves.
    _settings_row gaps hypr-toggle "$state/toggles/hypr/no-gaps.lua" \
        "$([[ $(_settings_toggle no-gaps) == on ]] && echo off || echo on)" "haseen toggle gaps" inverted
    _settings_row animations hypr-toggle "$state/toggles/hypr/no-animations.lua" \
        "$([[ $(_settings_toggle no-animations) == on ]] && echo off || echo on)" "haseen toggle animations" on-off
    _settings_row one-window-ratio hypr-toggle "$state/toggles/hypr/single-window-aspect-ratio.lua" \
        "$(_settings_toggle single-window-aspect-ratio)" "haseen toggle one-window-ratio" on-off
    # Per-monitor workspaces are off by default (plan 105): each monitor owns a
    # block of ten ids, so on one monitor that was ever second, or after a
    # monitor is replaced, SUPER + 1..0 reach ids 11-20 rather than 1-10.
    _settings_row monitor-workspaces hypr-toggle "$state/toggles/hypr/monitor-workspaces.lua" \
        "$(_settings_toggle monitor-workspaces)" "haseen toggle monitor-workspaces" on-off

    local kind
    for kind in browser terminal editor agent; do
        _settings_row "default.$kind" env "$HASEEN_DEFAULTS_ENV" \
            "$("$HASEEN_BIN_DIR/haseen-setup-default" "$kind" 2>/dev/null || echo '(unset)')" \
            "haseen setup default $kind"
    done
}

# settings_lookup KEY — SETTING_SETTER and SETTING_TAKES for KEY, or failure.
settings_lookup() {
    local key setter takes
    while IFS=$'\t' read -r key _ _ _ setter takes; do
        [[ $key == "$1" ]] || continue
        # shellcheck disable=SC2034  # both are read by the caller
        SETTING_SETTER="$setter" SETTING_TAKES="$takes"
        return 0
    done < <(settings_rows 2>/dev/null)
    return 1
}
