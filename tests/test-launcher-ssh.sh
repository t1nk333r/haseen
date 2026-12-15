# shellcheck shell=bash
# haseen:covers bin/haseen-ssh-hosts bin/haseen-ssh-open
# haseen:covers share/haseen/shell/plugins/haseen.ssh/**
# haseen:covers share/haseen/shell/plugins/haseen.launcher/**
# Run through tests/run.sh: it sources tests/lib.sh, whose sandbox moves HOME
# off the live machine. Run directly, the fixtures land in the real ~/.config.
[[ -v TESTS_RUN ]] || { echo "run it as: tests/run.sh ${BASH_SOURCE[0]}" >&2; return 2 2>/dev/null || exit 2; }
# The launcher's SSH hosts (plan 301): `/ssh` lists the concrete Host aliases
# of ~/.ssh/config and what it includes; Enter opens `haseen ssh open` in
# haseen's terminal (herdr or tmux when that is the multiplexer setting), and
# Shift + Enter copies `ssh <alias>`. Nothing from the config may run: not a
# hostile alias, not ProxyCommand, not `Match exec` (which `ssh -G` would).

PLUGIN="$HASEEN_PATH/shell/plugins/haseen.ssh"

sandbox launcher-ssh
export HASEEN_SYSROOT="$SANDBOX/root"
mkdir -p "$HASEEN_SYSROOT/etc/ssh"
LOG="$SANDBOX/argv.log"
PWNED="$SANDBOX/pwned"
# A hostile alias: `;` and `${IFS}` would run touch in any shell string.
# shellcheck disable=SC2016  # literal on purpose
EVIL='x;touch${IFS}'"$PWNED"
# Each stub logs "name|arg|arg…" in one write.
logger() { printf "l='%s'; for a; do l=\"\$l|\$a\"; done; printf '%%s\\\\n' \"\$l\" >>'%s'" "$1" "$LOG"; }
# ssh -G answers for the fixture hosts; anything else ssh is asked is logged.
stub ssh "$(logger ssh)
if [ \"\$1\" = -G ]; then
    case \"\$3\" in
    web) printf 'user deploy\nhostname 192.0.2.10\nport 22\n' ;;
    *) printf 'user %s\nhostname %s\n' \"\$(id -un)\" \"\$3\" ;;
    esac
fi
exit 0"
for name in tmux setsid wl-copy systemd-run; do
    stub "$name" "$(logger "$name"); exit 0"
done
# herdr's server is up; a new workspace answers with its root pane.
stub herdr "$(logger herdr)
case \"\$1 \$2\" in
'workspace create') printf '{\"result\":{\"workspace\":{\"workspace_id\":\"w9\"},\"root_pane\":{\"pane_id\":\"w9:p1\"}}}\n' ;;
esac
exit 0"

capture haseen plugin validate haseen.ssh
assert_status "haseen.ssh validates" 0 "$STATUS"
assert_eq "haseen.ssh is a launcher provider" "launcher-provider" "$(jq -r '.kinds | join(" ")' "$PLUGIN/manifest.json")"
assert_eq "haseen.ssh is on unless turned off (owner, 2026-12-16)" "null" \
    "$(jq -r '.plugins["haseen.ssh"].enabled' "$HASEEN_PATH/default/shell.json")"
assert_eq "its prefix is /ssh" "/ssh" \
    "$(sed -n 's/^ *readonly property string prefix: "\(.*\)"$/\1/p' "$PLUGIN/Provider.qml")"

# --- a missing config ---------------------------------------------------------
capture haseen ssh hosts --json
assert_status "no ~/.ssh/config: hosts --json succeeds" 0 "$STATUS"
assert_eq "no ~/.ssh/config: nothing listed, and it says the file is missing" \
    '{"exists":false,"hosts":[],"recent":[]}' "$(jq -c '{exists, hosts, recent}' <<<"$OUTPUT")"
capture haseen ssh hosts
assert_eq "no ~/.ssh/config: the plain list says so" "No ~/.ssh/config." "$OUTPUT"
capture haseen ssh hosts --resolve web
assert_eq "no ~/.ssh/config: nothing to resolve" "{}" "$OUTPUT"

# --- the fixture config -------------------------------------------------------
SSHD="$HOME/.ssh"
mkdir -p "$SSHD/config.d" "$SSHD/extra"
cat >"$SSHD/config" <<EOF
# The owner's hosts.
Host web web-backup *.lan !blocked
    HostName 192.0.2.10
    User admin   # a trailing comment
Host=db
  HostName=db.example.test
Include config.d/*.conf ~/.ssh/extra/one
Host "x;touch \$HOME/../pwned" $EVIL x\$(touch\${IFS}$PWNED) -oProxyCommand=touch
  ProxyCommand touch $PWNED
Host *
  User everyone
Host ?? gate*
EOF
printf 'Host inc-b\n  HostName b.example.test\n' >"$SSHD/config.d/20-b.conf"
printf 'Host inc-a\n  HostName a.example.test\n' >"$SSHD/config.d/10-a.conf"
printf 'Host skipped\n' >"$SSHD/config.d/not-matched.txt"
printf 'Host extra\n' >"$SSHD/extra/one"

capture haseen ssh hosts --json
assert_status "hosts --json" 0 "$STATUS"
assert_eq "the aliases in config order, Include globs expanded relative to ~/.ssh and sorted" \
    "$(jq -nc --arg e "$EVIL" --arg d "x\$(touch\${IFS}$PWNED)" '["web","web-backup","db","inc-a","inc-b","extra",$e,$d]')" \
    "$(jq -c '[.hosts[].alias]' <<<"$OUTPUT")"
assert_not_contains "an alias with a blank (quoted) is left out: ssh_config cannot name it" "$OUTPUT" "../pwned"
assert_not_contains "a wildcard or negated pattern is never a host" "$(jq -c '[.hosts[].alias]' <<<"$OUTPUT")" '*'
assert_not_contains "a two-character ?? pattern is never a host" "$(jq -c '[.hosts[].alias]' <<<"$OUTPUT")" '"??"'
assert_not_contains "an alias that reads as an ssh option is left out" "$OUTPUT" "-oProxyCommand"
assert_not_contains "a file the glob does not match is not read" "$OUTPUT" "skipped"
assert_eq "HostName and User come from the alias's own block, = and comments allowed" \
    '{"alias":"web","hostname":"192.0.2.10","user":"admin"}' "$(jq -c '.hosts[0]' <<<"$OUTPUT")"
assert_eq "an included block's HostName" "a.example.test" "$(jq -r '.hosts[] | select(.alias == "inc-a") | .hostname' <<<"$OUTPUT")"
assert_eq "Host * defaults are not written to a host: ssh -G resolves those" "" \
    "$(jq -r '.hosts[] | select(.alias == "db") | .user' <<<"$OUTPUT")"
assert_eq "no Match exec anywhere" "false" "$(jq -r .matchExec <<<"$OUTPUT")"
assert_eq "listing ran nothing from the config" "absent" "$([[ -e $PWNED ]] && echo present || echo absent)"
capture haseen ssh hosts
assert_contains "the plain list shows user@hostname" "$OUTPUT" "admin@192.0.2.10"

# The cache: while no file it read changed, the parse is the cached one.
CACHE="$XDG_CACHE_HOME/haseen/ssh-hosts.json"
assert_eq "the parse is cached" "true" "$([[ -s $CACHE ]] && echo true || echo false)"
jq -c '.hosts += [{alias: "from-cache", hostname: "", user: ""}]' "$CACHE" >"$CACHE.new" && mv "$CACHE.new" "$CACHE"
capture haseen ssh hosts --json
assert_contains "an unchanged config is not read again" "$OUTPUT" '"from-cache"'
printf 'Host inc-c\n' >"$SSHD/config.d/30-c.conf"
capture haseen ssh hosts --json
assert_not_contains "a new file in a globbed folder reads the config again" "$OUTPUT" '"from-cache"'
assert_contains "and lists its host" "$OUTPUT" '"inc-c"'
printf 'Host later\n' >>"$SSHD/config"
touch -d '+1 minute' "$SSHD/config"
capture haseen ssh hosts --json
assert_contains "a changed config (mtime) is read again" "$OUTPUT" '"later"'

# --resolve: ssh -G for listed aliases only, once each until the config changes.
: >"$LOG"
capture haseen ssh hosts --resolve web db 'not-listed' "$EVIL"
assert_status "hosts --resolve" 0 "$STATUS"
assert_eq "ssh -G answers for listed aliases" \
    "$(jq -nc --arg e "$EVIL" --arg u "$(id -un)" '{web: {hostname: "192.0.2.10", user: "deploy"}, db: {hostname: "db", user: $u}, ($e): {hostname: $e, user: $u}}')" \
    "$OUTPUT"
assert_contains "the alias reaches ssh -G as one argument after --" "$(cat "$LOG")" "ssh|-G|--|$EVIL"
assert_not_contains "an alias the config does not list never reaches ssh" "$(cat "$LOG")" "not-listed"
: >"$LOG"
capture haseen ssh hosts --resolve web
assert_eq "a second resolve answers from the cache" '{"web":{"hostname":"192.0.2.10","user":"deploy"}}' "$OUTPUT"
assert_eq "without running ssh again" "" "$(cat "$LOG")"
capture haseen ssh hosts --resolve --dry-run inc-a
assert_contains "--dry-run still answers" "$OUTPUT" '"inc-a"'
assert_eq "--dry-run writes no cache" "false" "$(jq -r '.resolved | has("inc-a")' "$CACHE")"

# Match exec: ssh -G would run its command, so it is never asked.
printf 'Match host db exec "touch %s"\n  User matched\n' "$PWNED" >"$SSHD/config.d/40-match.conf"
: >"$LOG"
capture haseen ssh hosts --json
assert_eq "a Match exec line is noticed" "true" "$(jq -r .matchExec <<<"$OUTPUT")"
capture haseen ssh hosts --resolve web db
assert_eq "with Match exec, nothing is resolved" "{}" "$OUTPUT"
assert_eq "and ssh is never run" "" "$(cat "$LOG")"
rm "$SSHD/config.d/40-match.conf"
printf 'Match exec "touch %s"\n' "$PWNED" >"$HASEEN_SYSROOT/etc/ssh/ssh_config"
capture haseen ssh hosts --resolve web
assert_eq "a Match exec in the system config (ssh -G reads it too) stops it as well" "{}" "$OUTPUT"
assert_eq "and still ssh never ran" "" "$(cat "$LOG")"
rm "$HASEEN_SYSROOT/etc/ssh/ssh_config"
assert_eq "nothing from the config ever ran" "absent" "$([[ -e $PWNED ]] && echo present || echo absent)"

# --- haseen ssh open --------------------------------------------------------------
capture haseen ssh open --dry-run -- "$EVIL"
assert_status "open --dry-run" 0 "$STATUS"
assert_contains "no multiplexer setting: a plain ssh, the alias one quoted argument" "$OUTPUT" \
    "DRYRUN: ssh -- $(printf '%q' "$EVIL")"
assert_eq "--dry-run keeps no recent list" "absent" "$([[ -e $XDG_STATE_HOME/haseen/ssh-recent ]] && echo present || echo absent)"
capture haseen ssh open -- -oProxyCommand=touch
assert_status "an alias that reads as an option is refused" 1 "$STATUS"
capture haseen ssh open -- 'two words'
assert_status "an alias with a blank is refused" 1 "$STATUS"

: >"$LOG"
capture haseen ssh open -- "$EVIL"
assert_eq "plain: exec ssh with the alias after --" "ssh|--|$EVIL" "$(cat "$LOG")"
mkdir -p "$XDG_CONFIG_HOME/haseen"
echo tmux >"$XDG_CONFIG_HOME/haseen/mux"
: >"$LOG"
capture haseen ssh open -- "web.lan:2"
assert_eq "tmux: a session named after the host (. and : as _), attached again if it exists, running ssh itself" \
    "tmux|new-session|-A|-s|web_lan_2|ssh|--|web.lan:2" "$(cat "$LOG")"
: >"$LOG"
capture haseen ssh open -- "$EVIL"
assert_eq "tmux: the hostile alias stays one argument" "tmux|new-session|-A|-s|${EVIL//./_}|ssh|--|$EVIL" "$(cat "$LOG")"
echo herdr >"$XDG_CONFIG_HOME/haseen/mux"
: >"$LOG"
capture haseen ssh open -- "$EVIL"
assert_status "herdr: open" 0 "$STATUS"
# shellcheck disable=SC2016  # the pane's shell expands it
assert_eq "herdr: a workspace labeled with the host, the alias in its environment, a constant line typed, then attached" \
    "herdr|workspace|list
herdr|workspace|create|--label|$EVIL|--env|HASEEN_SSH_HOST=$EVIL|--focus
herdr|pane|run|w9:p1|exec ssh -- \"\$HASEEN_SSH_HOST\"
herdr" "$(cat "$LOG")"
echo zellij >"$XDG_CONFIG_HOME/haseen/mux"
: >"$LOG"
capture haseen ssh open -- web
assert_eq "a setting haseen does not drive: plain ssh" "ssh|--|web" "$(cat "$LOG")"
rm "$XDG_CONFIG_HOME/haseen/mux"

# The recent list: newest first, each host once, eight at most.
RECENT="$XDG_STATE_HOME/haseen/ssh-recent"
assert_eq "opened hosts are remembered, newest first, once each" \
    "web
$EVIL
web.lan:2" "$(cat "$RECENT")"
for h in h1 h2 h3 h4 h5 h6 h7 h8 h9; do haseen ssh open -- "$h" >/dev/null; done
assert_eq "the recent list keeps the last eight" "h9 h8 h7 h6 h5 h4 h3 h2" "$(paste -sd' ' "$RECENT")"
printf 'db\nweb\n' >"$RECENT"
capture haseen ssh hosts --json
assert_eq "hosts --json carries the recent list" '["db","web"]' "$(jq -c .recent <<<"$OUTPUT")"

# --- the model in the Qt JS engine ---------------------------------------------
QML=/usr/lib/qt6/bin/qml
H="$SANDBOX/js"
mkdir -p "$H"
cat >"$H/Units.qml" <<EOF
import QtQuick
import "file://$PLUGIN/SshHosts.js" as S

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
    function aliases(list) {
        return list.map(h => h.alias);
    }

    Component.onCompleted: {
        try {
            const data = S.parse(JSON.stringify({ exists: true, matchExec: false, localUser: "me",
                hosts: [
                    { alias: "web", hostname: "192.0.2.10", user: "admin" },
                    { alias: "db", hostname: "db.example.test", user: "" },
                    { alias: "webmail", hostname: "", user: "" },
                    { alias: "gate", hostname: "", user: "" },
                    { alias: 7 }
                ], recent: ["gate", "", "db"] }));
            eq("parse: a malformed host is dropped", ["web", "db", "webmail", "gate"], aliases(data.hosts));
            eq("parse: an empty recent entry is dropped", ["gate", "db"], data.recent);
            eq("parse: nothing usable is null", null, S.parse("not json"));
            eq("parse: a missing config has no hosts", [], S.parse('{"exists":false,"hosts":[],"recent":[]}').hosts);
            eq("rank: recent hosts first, newest first, then the config's order",
               ["gate", "db", "web", "webmail"], aliases(S.rank(data.hosts, data.recent, "", {})));
            eq("rank: recent first among the matches too", ["db", "web", "webmail", "gate"], aliases(S.rank(data.hosts, ["db"], "e", {})));
            eq("rank: an alias that starts with the query before one that only contains it", ["webmail", "mailweb"],
               aliases(S.rank([{ alias: "mailweb", hostname: "", user: "" }, { alias: "webmail", hostname: "", user: "" }], [], "web", {})));
            eq("rank: the HostName matches", ["db"], aliases(S.rank(data.hosts, [], "example", {})));
            eq("rank: a resolved HostName matches too", ["gate"], aliases(S.rank(data.hosts, [], "198.51", { gate: { hostname: "198.51.100.7", user: "me" } })));
            eq("rank: every word must match", ["web"], aliases(S.rank(data.hosts, [], "web 192", {})));
            eq("rank: case does not matter", ["db"], aliases(S.rank(data.hosts, [], "DB.EX", {})));
            eq("rank: no match is empty", [], S.rank(data.hosts, [], "zzz", {}));
            eq("target: user@hostname from the block", "admin@192.0.2.10", S.target(data.hosts[0], {}, "me"));
            eq("target: hostname alone without a user", "db.example.test", S.target(data.hosts[1], {}, "me"));
            eq("target: nothing set is empty", "", S.target(data.hosts[2], {}, "me"));
            eq("target: ssh -G's answer wins", "deploy@192.0.2.10", S.target(data.hosts[0], { web: { hostname: "192.0.2.10", user: "deploy" } }, "me"));
            eq("target: the local user and the alias as HostName are ssh's defaults, not shown", "",
               S.target(data.hosts[3], { gate: { hostname: "gate", user: "me" } }, "me"));
            eq("target: a resolved user on the alias itself", "root@gate", S.target(data.hosts[3], { gate: { hostname: "gate", user: "root" } }, "me"));
            eq("toResolve: the visible rows not yet answered or asked", ["db", "gate"],
               S.toResolve(["web", "db", "webmail", "gate"], { web: null }, { webmail: true }));
            eq("toResolve: only the first ten", 10, S.toResolve(Array.from({ length: 30 }, (x, i) => "h" + i), {}, {}).length);
            eq("copy: a plain alias as is", "ssh web.lan", S.copyText("web.lan"));
            eq("copy: a hostile alias quoted for the shell", "ssh 'x;rm \$(id)'", S.copyText("x;rm \$(id)"));
            eq("copy: a quote in the alias is closed and escaped", "ssh 'a'\\\\''b'", S.copyText("a'b"));
            eq("open: haseen's terminal runs haseen ssh open, the alias last after --",
               ["/x/bin/haseen", "terminal", "run", "--", "/x/bin/haseen", "ssh", "open", "--", "x;rm \$(id)"], S.openArgv("/x/bin/haseen", "x;rm \$(id)"));
        } catch (e) {
            failures++;
            console.warn("UNIT-FAIL exception " + e + " " + e.stack);
        }
        Qt.exit(failures > 0 ? 1 : 0);
    }
}
EOF
if [[ -x $QML ]]; then
    set +e
    units="$(QT_QPA_PLATFORM=offscreen QT_FORCE_STDERR_LOGGING=1 timeout 60 "$QML" "$H/Units.qml" 2>&1)"
    set -e
    while read -r line; do
        _fail "js: ${line#*UNIT-FAIL }"
    done < <(grep 'UNIT-FAIL' <<<"$units" || true)
    assert_eq "ssh model unit count" "24" "$(grep -c 'UNIT-PASS' <<<"$units")"
else
    _fail "qml runner missing: $QML"
fi

# --- the launcher in the real engine -------------------------------------------
QS_BIN=${QS_BIN:-/usr/bin/qs}
if [[ ! -x $QS_BIN ]]; then
    echo "  skip: qs missing; engine scenario not run" >&2
else
    harness="$SANDBOX/shell"
    mkdir -p "$harness"
    for module in Haseen Compat Ui Commons; do
        ln -s "$HASEEN_PATH/shell/$module" "$harness/$module"
    done
    ln -s "$HASEEN_PATH/shell/plugins" "$harness/plugins"
    # haseen.commands on too: `/ssh` must still reach the SSH hosts.
    cat >"$XDG_CONFIG_HOME/haseen/shell.json" <<'JSON'
{"bar":{"left":[],"center":[],"right":[]},"services":[],
 "plugins":{"haseen.commands":{"enabled":true}}}
JSON
    printf 'db\n' >"$RECENT"
    rm -f "$CACHE"
    export EVIL
    : >"$LOG"
    cat >"$harness/shell.qml" <<'QML'
import QtQuick
import Quickshell
import qs.Haseen
import "plugins/haseen.launcher" as Launcher
ShellRoot {
    id: probe

    property var launcher: null
    property var out: ({})
    property int step: 0

    function provider(id: string): var {
        return launcher.providers.find(p => p.pluginId === id);
    }
    function titles(): var {
        return launcher.results.map(r => r.title);
    }
    function put(key: string, value: var): void {
        const next = Object.assign({}, probe.out);
        next[key] = value;
        probe.out = next;
    }

    Component {
        id: launcherComponent
        Launcher.Panel {
            pluginId: "haseen.launcher"
        }
    }

    Timer {
        interval: 100
        repeat: true
        running: true
        onTriggered: {
            if (probe.step === 0 && Plugins.ready) {
                probe.launcher = launcherComponent.createObject(null, { settings: Plugins.settingsFor("haseen.launcher") });
                probe.put("help", probe.launcher.prefixHelp);
                probe.put("unread", !probe.provider("haseen.ssh").asked);
                probe.launcher.query = "/ssh";
                probe.put("loading", probe.titles());
                probe.step = 1;
            } else if (probe.step === 1 && probe.provider("haseen.ssh").listed && Object.keys(probe.provider("haseen.ssh").resolved).length > 0) {
                probe.put("rows", probe.titles());
                probe.put("subtitles", probe.launcher.results.slice(0, 2).map(r => r.subtitle));
                probe.put("resolved", Object.keys(probe.provider("haseen.ssh").resolved).sort());
                probe.launcher.query = "/ssh inc";
                probe.put("filtered", probe.titles());
                probe.launcher.query = "/ssh x;";
                probe.put("evil", probe.titles());
                probe.launcher.launch(0);
                probe.launcher.query = "/ssh x;";
                probe.launcher.launchAlt(0);
                probe.launcher.query = "/ssh zzz";
                probe.put("none", [probe.titles(), probe.launcher.launch(0)]);
                probe.launcher.query = "/s";
                probe.put("slash", probe.provider("haseen.commands") !== undefined && probe.titles().indexOf("db") < 0);
                probe.step = 2;
                quit.start();
            }
        }
    }

    Timer {
        id: quit
        interval: 1000
        onTriggered: {
            console.warn("RESULT " + JSON.stringify(probe.out));
            Qt.quit();
        }
    }
}
QML
    capture env QT_QPA_PLATFORM=offscreen QT_QUICK_BACKEND=software QT_NO_XDG_DESKTOP_PORTAL=1 \
        timeout 60 "$QS_BIN" -p "$harness"
    assert_status "the launcher with the SSH hosts runs in the real engine" 0 "$STATUS"
    RESULT="$(sed -n 's/^.*RESULT //p' <<<"$OUTPUT" | head -1)"
    ARGV="$(cat "$LOG" 2>/dev/null || true)"
    r() { jq -c "$1" <<<"${RESULT:-null}"; }
    assert_contains "the empty launcher lists /ssh" "$(r .help)" "/ssh SSH hosts"
    assert_eq "nothing is read before the first /ssh query" "true" "$(r .unread)"
    assert_eq "while the helper answers, /ssh says so" "$(jq -c . <<<'["Reading ~/.ssh/config…"]')" "$(r .loading)"
    assert_eq "/ssh lists the hosts, the recent one first, even with / commands on" \
        "$(jq -nc --arg e "$EVIL" --arg d "x\$(touch\${IFS}$PWNED)" '["db","web","web-backup","inc-a","inc-b","inc-c","extra",$e,$d,"later"]')" \
        "$(r .rows)"
    assert_contains "the rows on screen were resolved with ssh -G" "$(r .resolved)" '"web"'
    assert_contains "a resolved row shows ssh -G's user and HostName" "$(r .subtitles)" "deploy@192.0.2.10  ·  Shift+Enter copies"
    assert_eq "a query filters on alias and HostName" '["inc-a","inc-b","inc-c"]' "$(r .filtered)"
    assert_eq "the hostile alias is a row like any other" "$(jq -nc --arg e "$EVIL" '[$e]')" "$(r .evil)"
    assert_contains "Enter opens haseen ssh open in haseen's terminal through Apps.launch, the alias one argument" "$ARGV" \
        "|--|$REPO/bin/haseen|terminal|run|--|$REPO/bin/haseen|ssh|open|--|$EVIL"
    assert_contains "Shift+Enter copies ssh <alias>, quoted for a shell" "$ARGV" "wl-copy|--|ssh '$EVIL'"
    assert_eq "a query with no match says so, and Enter on it runs nothing" "$(jq -c . <<<'[["No matching host"],false]')" "$(r .none)"
    assert_eq "/s is still the commands' query, not the hosts'" "true" "$(r .slash)"
    assert_not_contains "no binding loop from the first /ssh query" "$OUTPUT" "Binding loop detected"
    assert_eq "nothing from the config ran in the engine either" "absent" "$([[ -e $PWNED ]] && echo present || echo absent)"
    assert_not_contains "nothing reached a stubbed binary" "$OUTPUT" "STUB-CALLED"
fi
