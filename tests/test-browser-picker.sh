# shellcheck shell=bash
# haseen:covers bin/haseen-browser-{picker,scan} bin/haseen-setup-default
# haseen:covers bin/haseen-notification-send share/haseen/shell/lib/plugin.sh
# haseen:covers share/haseen/shell/plugins/haseen.browser-picker/**
# haseen:covers share/haseen/default/applications/haseen-browser-picker.desktop
# Run through tests/run.sh: it sources tests/lib.sh, whose sandbox moves HOME
# off the live machine. Run directly, the fixtures land in the real ~/.config.
[[ -v TESTS_RUN ]] || { echo "run it as: tests/run.sh ${BASH_SOURCE[0]}" >&2; return 2 2>/dev/null || exit 2; }
# Plan 226: haseen.browser-picker takes upstream's fixes since 680ad11
# (K53N0/omarchy-browser-picker). The shim forwards only launch-mode flags,
# --default records the browser it replaces and reports a desktop-specific
# list that keeps links away, a picker turned off hands links back to that
# browser without looping, the fallback honours newWindow, and the service
# writes neither file before it has loaded. Stubs stand in for xdg-settings,
# xdg-mime, xdg-open, notify-send and qs; nothing opens a browser.

QS_BIN=${QS_BIN:-/usr/bin/qs}
SHIM_LOG=""

# browsers — a Chromium-family browser with one profile and a plain one, as
# desktop entries the scanner finds through HASEEN_BROWSER_DESKTOP_DIRS.
browsers() {
    local apps="$SANDBOX/apps" b
    mkdir -p "$apps" "$SANDBOX/bin" "$HOME/.config/chromium"
    for b in chromium plain; do
        printf '#!/bin/sh\n' >"$SANDBOX/bin/$b"
        chmod +x "$SANDBOX/bin/$b"
        printf '[Desktop Entry]\nType=Application\nName=%s\nExec=%s %%U\nMimeType=x-scheme-handler/http;x-scheme-handler/https;\n' \
            "${b^}" "$SANDBOX/bin/$b" >"$apps/$b.desktop"
    done
    printf '{"profile":{"info_cache":{"Default":{"name":"You"}}}}\n' >"$HOME/.config/chromium/Local State"
    export HASEEN_BROWSER_DESKTOP_DIRS="$apps"
    # The fallback asks through fzf in a terminal when it has both; never here.
    export TERMINAL=no-such-terminal
}

# picker_on [SETTINGS] — the plugin on in shell.json, with its settings.
picker_on() {
    local settings=${1:-'{}'}
    mkdir -p "$XDG_CONFIG_HOME/haseen"
    printf '{"services":["haseen.browser-picker"],"plugins":{"haseen.browser-picker":{"enabled":true,"settings":%s}}}\n' \
        "$settings" >"$XDG_CONFIG_HOME/haseen/shell.json"
}

# no_env_file — forget what earlier --default runs wrote, so the current
# default is what xdg-settings answers.
no_env_file() { command rm -f "$XDG_CONFIG_HOME/uwsm/env.d/60-haseen-defaults"; }

exists() { [[ -e $1 ]] && echo present || echo absent; }

# logging_stubs — every outside command the shim reaches writes one line to
# SHIM_LOG: what it was asked and the two variables that decide the slot.
logging_stubs() {
    SHIM_LOG="$SANDBOX/calls.log"
    : >"$SHIM_LOG"
    local c
    for c in xdg-settings xdg-mime xdg-open notify-send systemctl systemd-run qs; do
        printf '#!/bin/sh\necho "%s $* desktop=${XDG_CURRENT_DESKTOP-unset} browser=${BROWSER-unset} pass=${HASEEN_BROWSER_PICKER_FALLBACK-unset}" >>"%s"\n' \
            "$c" "$SHIM_LOG" >"$SANDBOX/stubs/$c"
        chmod +x "$SANDBOX/stubs/$c"
    done
    # xdg-settings answers from a file; xdg-mime query from another (what a
    # desktop-specific list would route https to).
    cat >>"$SANDBOX/stubs/xdg-settings" <<EOF
[ "\$1 \$2" = "get default-web-browser" ] && cat "$SANDBOX/default" 2>/dev/null
[ "\$1 \$2" = "set default-web-browser" ] && echo "\$3" >"$SANDBOX/default"
exit 0
EOF
    cat >>"$SANDBOX/stubs/xdg-mime" <<EOF
[ "\$1 \$2" = "query default" ] && cat "$SANDBOX/effective" 2>/dev/null
exit 0
EOF
    # A shell that does not answer: qs ipc fails.
    printf 'exit 1\n' >>"$SANDBOX/stubs/qs"
}

calls() { grep "^$1 " "$SHIM_LOG" || true; }

# --- flags: only the launch modes reach the browser (upstream 44b2ae6) --------
sandbox browser-picker-flags
browsers
picker_on
stub qs 'req=$7; jq -c .flags "$req" >"$(dirname "$0")/flags.seen"; printf "x\n" 1<>"$(jq -r .doneFile "$req")"; echo $$'
capture env DRY_RUN=true haseen browser picker --load-extension=/tmp/x --new-tab --remote-debugging-port=9222 --private https://example.com
assert_status "a link with crafted flags still asks" 0 "$STATUS"
assert_eq "only --new-tab and the translated --private reach the picker" '["--new-tab","--incognito"]' "$(cat "$SANDBOX/stubs/flags.seen")"
assert_contains "a dropped flag is said on stderr" "$OUTPUT" "ignoring unrecognized flag: --load-extension=/tmp/x"

# --- the fallback: allowlisted flags, newWindow (upstream 60270bf) ------------
stub qs 'exit 1'
capture env DRY_RUN=true haseen browser picker --load-extension=/tmp/x https://example.com
assert_contains "the fallback opens the link in the first browser" "$OUTPUT" "-- $SANDBOX/bin/chromium --profile-directory=Default https://example.com"
assert_not_contains "and drops the crafted flag" "$OUTPUT" "-- $SANDBOX/bin/chromium --profile-directory=Default --load-extension"
picker_on '{"newWindow":true}'
capture env DRY_RUN=true haseen browser picker https://example.com
assert_contains "with newWindow on, the fallback opens a new window" "$OUTPUT" "-- $SANDBOX/bin/chromium --profile-directory=Default --new-window https://example.com"
capture env DRY_RUN=true haseen browser picker --new-tab https://example.com
assert_contains "an explicit --new-tab beats the setting" "$OUTPUT" "-- $SANDBOX/bin/chromium --profile-directory=Default --new-tab https://example.com"
assert_not_contains "and adds no --new-window" "$OUTPUT" "--new-window"
unset HASEEN_BROWSER_DESKTOP_DIRS TERMINAL

# --- --default: the slot, the record, the desktop list (377a275, 7dcd7ab) ----
sandbox browser-picker-default
logging_stubs
FALLBACK="$XDG_STATE_HOME/haseen/browser-picker-fallback"
echo helium.desktop >"$SANDBOX/default"
echo haseen-browser-picker.desktop >"$SANDBOX/effective"
capture env BROWSER=helium XDG_CURRENT_DESKTOP=Hyprland haseen browser picker --default
assert_status "--default in a session that exports BROWSER" 0 "$STATUS"
assert_contains "xdg-settings writes mimeapps.list, BROWSER and the desktop list out of play" "$(calls xdg-settings)" \
    "xdg-settings set default-web-browser haseen-browser-picker.desktop desktop= browser=unset"
assert_eq "the default it replaced is recorded" "helium" "$(cat "$FALLBACK" 2>/dev/null)"
capture env BROWSER=helium XDG_CURRENT_DESKTOP=Hyprland haseen browser picker --default
assert_eq "a rerun keeps the browser before the picker, not the picker" "helium" "$(cat "$FALLBACK")"
command rm -f "$FALLBACK"
no_env_file
echo omarchy-browser.desktop >"$SANDBOX/default"
capture env XDG_CURRENT_DESKTOP=Hyprland haseen browser picker --default
assert_eq "Omarchy's router is never recorded: it would send links back here" "absent" "$(exists "$FALLBACK")"
echo omarchy-browser.desktop >"$SANDBOX/effective"
capture env XDG_CURRENT_DESKTOP=Hyprland haseen browser picker --default
assert_status "a desktop list that names Omarchy's router is fine: it hands links on" 0 "$STATUS"
mkdir -p "$XDG_CONFIG_HOME"
printf '[Default Applications]\nx-scheme-handler/https=firefox.desktop\n' >"$XDG_CONFIG_HOME/hyprland-mimeapps.list"
echo firefox.desktop >"$SANDBOX/effective"
capture env XDG_CURRENT_DESKTOP=Hyprland haseen browser picker --default
assert_status "a desktop list that sends links elsewhere fails --default" 1 "$STATUS"
assert_contains "naming the list" "$OUTPUT" "$XDG_CONFIG_HOME/hyprland-mimeapps.list"
assert_contains "and the browser it names, first" "$OUTPUT" "Error: links still go to firefox.desktop:"
: >"$SHIM_LOG"
echo zen.desktop >"$SANDBOX/default"
command rm -f "$FALLBACK"
no_env_file
capture env XDG_CURRENT_DESKTOP=Hyprland haseen browser picker --default --dry-run
assert_status "--default --dry-run" 0 "$STATUS"
assert_contains "a dry run says what it would record" "$OUTPUT" "DRYRUN: write $FALLBACK:"
assert_eq "and records nothing" "absent" "$(exists "$FALLBACK")"
assert_eq "and sets nothing" "" "$(calls xdg-settings | grep ' set ' || true)"
# What mimeapps.list says, not the env file a past `haseen setup default`
# wrote (bin/haseen-setup-default's current() reads that first).
mkdir -p "$XDG_CONFIG_HOME/uwsm/env.d"
printf 'export BROWSER=zen\n' >"$XDG_CONFIG_HOME/uwsm/env.d/60-haseen-defaults"
echo helium.desktop >"$SANDBOX/default"
echo haseen-browser-picker.desktop >"$SANDBOX/effective"
command rm -f "$FALLBACK" "$XDG_CONFIG_HOME/hyprland-mimeapps.list"
capture haseen browser picker --default
assert_eq "the record is the browser mimeapps.list names, not the env file's" "helium" "$(cat "$FALLBACK" 2>/dev/null)"
# browser_name reads the names from this line of `haseen setup default
# --help`; a change to it would record nothing (safe, but silent).
assert_contains "the browser names are where browser_name reads them" \
    "$(haseen setup default --help | sed -n 's/^  browser  *//p')" "zen chromium helium"
# Only a browser `haseen setup default browser` can set back: a record it
# refuses would fail every link while the picker is off.
no_env_file
echo vivaldi-stable.desktop >"$SANDBOX/default"
command rm -f "$FALLBACK"
capture haseen browser picker --default
assert_status "--default over a browser haseen does not name" 0 "$STATUS"
assert_eq "records nothing it could not set back" "absent" "$(exists "$FALLBACK")"

# --- the picker turned off: links go back, once, and never loop (7dcd7ab) ---
sandbox browser-picker-off
logging_stubs
browsers
echo haseen-browser-picker.desktop >"$SANDBOX/default"
mkdir -p "$XDG_STATE_HOME/haseen"
FALLBACK="$XDG_STATE_HOME/haseen/browser-picker-fallback"
echo helium >"$FALLBACK"
# The plugin is off: haseen's default shell.json does not run it.
capture env BROWSER=haseen-browser-picker XDG_CURRENT_DESKTOP=Hyprland haseen browser picker 'https://example.com/a b'
assert_status "a link while the picker is off" 0 "$STATUS"
assert_contains "the recorded browser gets the default back, in mimeapps.list" "$(calls xdg-settings)" \
    "xdg-settings set default-web-browser helium.desktop desktop= browser=unset"
assert_contains "the user is told" "$(calls notify-send)" "Browser Picker is off"
assert_contains "and the link reopens there, marked as handed back" "$(calls xdg-open)" "xdg-open https://example.com/a b desktop=Hyprland browser=haseen-browser-picker pass=1"
assert_eq "the shell is not asked" "" "$(calls qs)"
assert_eq "the record is spent" "absent" "$(exists "$FALLBACK")"
: >"$SHIM_LOG"
capture env HASEEN_BROWSER_PICKER_FALLBACK=1 haseen browser picker https://example.com
assert_status "a link that came straight back" 0 "$STATUS"
assert_eq "is not handed back again" "" "$(calls xdg-open)"
assert_contains "but opens in the first browser" "$(calls systemd-run)" "$SANDBOX/bin/chromium --profile-directory=Default https://example.com"
assert_contains "which does not inherit the mark" "$(calls systemd-run)" "pass=unset"
: >"$SHIM_LOG"
capture haseen browser picker https://example.com
assert_contains "off with nothing recorded: the first browser" "$(calls systemd-run)" "$SANDBOX/bin/chromium --profile-directory=Default https://example.com"
assert_contains "and one notice how to choose" "$(calls notify-send)" "haseen setup default browser"
assert_eq "the default is left alone" "" "$(calls xdg-settings | grep ' set ' || true)"
: >"$SHIM_LOG"
capture haseen browser picker https://example.com
assert_eq "one notice a session" "" "$(calls notify-send)"
# The default moved on since --default (another `haseen setup default
# browser`, a settings app, xdg-mime): a stray call to the shim must not take
# it back for the recorded browser.
: >"$SHIM_LOG"
echo helium >"$FALLBACK"
echo zen.desktop >"$SANDBOX/default"
capture haseen browser picker https://example.com
assert_eq "another default, plugin off: the default is left alone" "" "$(calls xdg-settings | grep ' set ' || true)"
assert_eq "the stale record is dropped" "absent" "$(exists "$FALLBACK")"
assert_contains "and the link opens from the list" "$(calls systemd-run)" "$SANDBOX/bin/chromium --profile-directory=Default https://example.com"
# No answer at all (xdg-settings missing or failing) is not another default:
# the record stays for a later link.
: >"$SHIM_LOG"
echo helium >"$FALLBACK"
: >"$SANDBOX/default"
capture haseen browser picker https://example.com
assert_eq "no answer for the default: nothing is set" "" "$(calls xdg-settings | grep ' set ' || true)"
assert_eq "and the record is kept" "helium" "$(cat "$FALLBACK" 2>/dev/null)"
assert_contains "while the link opens from the list" "$(calls systemd-run)" "$SANDBOX/bin/chromium --profile-directory=Default https://example.com"
echo haseen-browser-picker.desktop >"$SANDBOX/default"
: >"$SHIM_LOG"
echo helium >"$FALLBACK"
picker_on
capture haseen browser picker https://example.com
assert_eq "on, with a shell that does not answer: the default is kept" "" "$(calls xdg-settings | grep ' set ' || true)"
assert_contains "and the shell was asked" "$(calls qs)" "haseen.browser-picker pick"
assert_eq "the record waits for the plugin to be turned off" "helium" "$(cat "$FALLBACK")"
unset HASEEN_BROWSER_DESKTOP_DIRS TERMINAL

# --- the service: no write before the files load (upstream 1cdbbb1) ---------
if [[ ! -x $QS_BIN ]] || ! command -v dbus-run-session >/dev/null; then
    echo "  skip: qs or dbus-run-session missing; engine scenarios" >&2
    [[ ${HASEEN_REQUIRE_ENGINE:-0} == 1 ]] && assert_eq "engine scenarios: required engine prerequisite" available unavailable
else
    sandbox browser-picker-engine
    browsers
    h="$SANDBOX/shell"
    mkdir -p "$h" "$XDG_CONFIG_HOME/haseen" "$XDG_STATE_HOME/haseen"
    for module in Haseen Compat Ui Commons; do ln -s "$HASEEN_PATH/shell/$module" "$h/$module"; done
    ln -s "$HASEEN_PATH/shell/plugins" "$h/plugins"
    printf '{"version":1,"rules":[{"pattern":"work.example","entryId":"plain:","learned":false}]}\n' >"$XDG_CONFIG_HOME/haseen/browser-picker.json"
    printf '{"version":1,"entries":{"plain:":{"count":40,"last":1800000000}},"domains":{}}\n' >"$XDG_STATE_HOME/haseen/browser-picker.json"
    printf '{"selectionFile":"%s/sel","doneFile":"%s/done","urls":["https://other.example/"],"flags":[]}' "$SANDBOX" "$SANDBOX" >"$SANDBOX/req.json"
    sed "s|@S@|$SANDBOX|g" >"$h/shell.qml" <<'QML'
import QtQuick
import Quickshell
import "plugins/haseen.browser-picker" as B
ShellRoot {
    B.Service { id: s; pluginId: "haseen.browser-picker"; settings: ({ newWindow: true }) }
    // At once, before either FileView has loaded: a pick that learns a rule.
    Component.onCompleted: {
        console.warn("RESULT loaded " + JSON.stringify({ state: s.stateLoaded, config: s.configLoaded }));
        s.doneFile = "@S@/early-done";
        s.host = "early.example";
        s.urls = ["https://early.example/"];
        s.finish({ id: "chromium:Default", family: "chromium", bin: "@S@/bin/chromium", exec: ["@S@/bin/chromium"], profile: "Default" }, true);
        console.warn("RESULT early " + JSON.stringify(s.lastAnswer));
    }
    Timer {
        interval: 1500; running: true
        onTriggered: {
            console.warn("RESULT rules " + JSON.stringify(s.rules.map(r => r.pattern)));
            s.pick("@S@/req.json");
            t2.running = true;
        }
    }
    Timer {
        id: t2; interval: 800
        onTriggered: {
            s.finish(s.entries.find(e => e.id === "chromium:Default"), true);
            console.warn("RESULT picked " + JSON.stringify(s.lastAnswer));
            Qt.quit();
        }
    }
}
QML
    capture timeout 60 dbus-run-session --config-file="$REPO/tools/smoke-session.conf" -- \
        env QT_QPA_PLATFORM=offscreen QT_QPA_PLATFORMTHEME='' QT_QUICK_BACKEND=software QT_NO_XDG_DESKTOP_PORTAL=1 \
        HASEEN_BROWSER_DESKTOP_DIRS="$SANDBOX/apps" "$QS_BIN" -p "$h"
    result() { sed -n "s/^.*RESULT $1 //p" <<<"$OUTPUT" | head -n1; }
    if [[ $STATUS == 0 ]]; then _pass; else _fail "browser-picker: harness completes in the real engine (exit $STATUS)" "$(tail -n 20 <<<"$OUTPUT")"; fi
    assert_eq "the case is real: neither file had loaded" '{"state":false,"config":false}' "$(result loaded)"
    assert_eq "the early pick is still answered, in a new window" "[\"$SANDBOX/bin/chromium\",\"--profile-directory=Default\",\"--new-window\",\"https://early.example/\"]" "$(result early)"
    assert_eq "the rules file was not overwritten before it loaded" '["work.example"]' "$(result rules)"
    assert_eq "the ranking history survives an early pick" "40" "$(jq '.entries["plain:"].count' "$XDG_STATE_HOME/haseen/browser-picker.json")"
    assert_eq "a pick after the load is answered in a new window" "[\"$SANDBOX/bin/chromium\",\"--profile-directory=Default\",\"--new-window\",\"https://other.example/\"]" "$(result picked)"
    assert_eq "and learns its rule next to the old one" '["other.example","work.example"]' "$(jq -c '[.rules[].pattern]' "$XDG_CONFIG_HOME/haseen/browser-picker.json")"
    assert_eq "and is counted on top of the history" "40 1" "$(jq -r '[.entries["plain:"].count, .entries["chromium:Default"].count] | join(" ")' "$XDG_STATE_HOME/haseen/browser-picker.json")"

    # A file that exists but cannot be read is not an empty one: only a
    # missing file counts as loaded, so a pick cannot replace it. Once it is
    # readable again, both files are read without a restart: the next pick
    # retries the load, since a watch cannot attach to a file this user could
    # not read.
    rules_file="$XDG_CONFIG_HOME/haseen/browser-picker.json"
    state_file="$XDG_STATE_HOME/haseen/browser-picker.json"
    chmod 000 "$rules_file" "$state_file"
    if [[ -r $rules_file ]]; then
        _pass # root reads anything; the case cannot be built here
    else
        sed -e "s|@S@|$SANDBOX|g" -e "s|@R@|$rules_file|g" -e "s|@T@|$state_file|g" >"$h/shell.qml" <<'QML'
import QtQuick
import Quickshell
import "plugins/haseen.browser-picker" as B
ShellRoot {
    B.Service { id: s; pluginId: "haseen.browser-picker"; settings: ({}) }
    function pickLate(): void {
        s.doneFile = "@S@/late-done";
        s.host = "late.example";
        s.urls = ["https://late.example/"];
        s.finish({ id: "plain:", family: "other", bin: "@S@/bin/plain", exec: ["@S@/bin/plain"], profile: "" }, true);
    }
    Timer {
        interval: 1500; running: true
        onTriggered: {
            pickLate();
            console.warn("RESULT unreadable " + JSON.stringify({ state: s.stateLoaded, config: s.configLoaded, answer: s.lastAnswer }));
            Quickshell.execDetached(["chmod", "600", "@R@", "@T@"]);
            t2.running = true;
        }
    }
    Timer {
        id: t2; interval: 1000
        onTriggered: { pickLate(); t3.running = true; }
    }
    Timer {
        id: t3; interval: 1000
        onTriggered: {
            console.warn("RESULT recovered " + JSON.stringify({ state: s.stateLoaded, config: s.configLoaded }));
            pickLate();
            t4.running = true;
        }
    }
    Timer {
        id: t4; interval: 600
        onTriggered: Qt.quit()
    }
}
QML
        capture timeout 60 dbus-run-session --config-file="$REPO/tools/smoke-session.conf" -- \
            env QT_QPA_PLATFORM=offscreen QT_QPA_PLATFORMTHEME='' QT_QUICK_BACKEND=software QT_NO_XDG_DESKTOP_PORTAL=1 \
            HASEEN_BROWSER_DESKTOP_DIRS="$SANDBOX/apps" "$QS_BIN" -p "$h"
        assert_eq "unreadable files are not loaded, and the pick is still answered" \
            "{\"state\":false,\"config\":false,\"answer\":[\"$SANDBOX/bin/plain\",\"https://late.example/\"]}" "$(result unreadable)"
        assert_eq "readable again: both files load without a restart" '{"state":true,"config":true}' "$(result recovered)"
        chmod 600 "$rules_file" "$state_file"
        assert_eq "the rules the refused pick could not replace are kept, the new one added" \
            '["late.example","other.example","work.example"]' "$(jq -c '[.rules[].pattern]' "$rules_file")"
        assert_eq "the history the refused pick could not replace is kept and counted on" "true" \
            "$(jq '.entries["plain:"].count > 40 and .entries["chromium:Default"].count == 1' "$state_file")"
    fi
    chmod 600 "$rules_file" "$state_file"
    unset HASEEN_BROWSER_DESKTOP_DIRS TERMINAL
fi
