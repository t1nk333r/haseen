# shellcheck shell=bash
# haseen:covers bin/haseen-plugin-validate bin/haseen-theme-bg share/haseen/shell/Compat/Manifest.js
# haseen:covers share/haseen/shell/lib/plugin.sh share/haseen/shell/plugin.schema.json
# haseen:covers share/haseen/shell/plugins/haseen.{agents,background,imagepicker}/**
# haseen:covers tests/fixtures/agents/** share/haseen/shell/plugins/*/manifest.json
# haseen:covers bin/haseen-agent-usage-*
# Run through tests/run.sh: it sources tests/lib.sh, whose sandbox moves HOME
# off the live machine. Run directly, the fixtures land in the real ~/.config.
[[ -v TESTS_RUN ]] || { echo "run it as: tests/run.sh ${BASH_SOURCE[0]}" >&2; return 2 2>/dev/null || exit 2; }
# Starter widgets C: haseen.imagepicker, haseen.background and haseen.agents,
# the three panels ported from Omarchy's image-picker, background and agents
# plugins. Manifests validate, the declared permissions match what the code
# actually does, nothing polls, colors come from Theme only, the background
# panel drives the existing `haseen theme bg` state instead of painting a
# second wallpaper, and the two pure JS modules plus the /proc scanner run for
# real (the scanner against a fixture tree, the JS under the Qt JS engine).

SHELL_DIR="$HASEEN_PATH/shell"
PLUGINS="$SHELL_DIR/plugins"
QML_BIN=${QML_BIN:-/usr/lib/qt6/bin/qml}
IDS=(haseen.imagepicker haseen.background haseen.agents)
DIRS=()
for id in "${IDS[@]}"; do DIRS+=("$PLUGINS/$id"); done

# --- manifests and entry contract ---------------------------------------------
sandbox widgets-c
capture haseen plugin validate "${IDS[@]}"
assert_status "widgets-c validate" 0 "$STATUS"
for id in "${IDS[@]}"; do
    assert_contains "$id validates" "$OUTPUT" "ok: $id (builtin:"
done
assert_not_contains "no plugin asks for network" "$OUTPUT" "warning:"
assert_dry_pure "plugin validate" "$OUTPUT"

for id in "${IDS[@]}"; do
    # haseen.background also has the wallpaper transition's service (plan 161).
    kinds=panel
    [[ $id != haseen.background ]] || kinds="panel service"
    assert_eq "$id is a panel and nothing else" "$kinds" "$(jq -r '.kinds | join(" ")' "$PLUGINS/$id/manifest.json")"
    assert_eq "$id entry is Panel.qml" "Panel.qml" "$(jq -r '.entry.panel' "$PLUGINS/$id/manifest.json")"
    assert_eq "$id debugIpc defaults off" "false" "$(jq -r '.settings.debugIpc.default' "$PLUGINS/$id/manifest.json")"
    # Every entry root takes the three contract properties (architecture 5.2).
    entry="$(cat "$PLUGINS/$id/Panel.qml")"
    assert_contains "$id declares pluginId" "$entry" "property string pluginId"
    assert_contains "$id declares settings" "$entry" "property var settings: ({})"
    assert_contains "$id declares screen" "$entry" "property var screen: null"
    # Every setting the manifest declares has a type and a description, and
    # every settings.<key> the QML reads is declared.
    assert_eq "$id settings are typed and described" "" \
        "$(jq -r '.settings | to_entries[] | select((.value.type | not) or (.value.description | not)) | .key' "$PLUGINS/$id/manifest.json")"
    for key in $(grep -ohE 'settings\.[a-zA-Z]+' "$PLUGINS/$id"/*.qml | cut -d. -f2 | sort -u); do
        assert_eq "$id declares the setting $key it reads" "$key" \
            "$(jq -r --arg k "$key" '.settings | has($k) | if . then $k else "undeclared" end' "$PLUGINS/$id/manifest.json")"
    done
done

# --- permissions say what the code does ----------------------------------------
for id in "${IDS[@]}"; do
    perms="$(jq -r '.permissions | sort | join(" ")' "$PLUGINS/$id/manifest.json")"
    assert_eq "$id declares exactly exec and files:read" "exec files:read" "$perms"
    code="$(cat "$PLUGINS/$id"/*.qml)"
    assert_contains "$id really runs something (exec)" "$code" "Process {"
done
# files:read is earned: the picker decodes image files, the background
# panel reads the theme name, the agents panel's helper reads /proc.
assert_contains "imagepicker reads image files" "$(cat "$PLUGINS/haseen.imagepicker/Panel.qml")" "Paths.fileUrl(picture.path)"
assert_contains "background reads the theme name" "$(cat "$PLUGINS/haseen.background/Panel.qml")" 'Paths.userState + "/current/theme.name"'
assert_contains "agents reads /proc" "$(cat "$PLUGINS/haseen.agents/agents-list.sh")" 'proc="${HASEEN_SYSROOT:-}/proc"'
# Nothing here writes a file, asks the network or posts a notification, so no
# plugin may claim (or quietly use) those permissions.
assert_eq "no write, network or notification permission" "" \
    "$(jq -r '.permissions[]' "$PLUGINS"/haseen.{imagepicker,background,agents}/manifest.json | grep -xE 'files:write|network|network:local|notifications' || true)"
assert_eq "no network or notification API in the QML" "" \
    "$(grep -rnE 'XMLHttpRequest|Qt\.openUrlExternally|notify-send|Notification' "${DIRS[@]}" --include='*.qml' --include='*.js' || true)"
assert_eq "no privilege escalation" "" \
    "$(grep -rnE '\b(sudo|pkexec|run_root)\b' "${DIRS[@]}" || true)"
assert_eq "no plugin writes files of its own" "" \
    "$(grep -rnE 'writeAdapter|setText\(|blockWrite|FileView \{[^}]*write' "${DIRS[@]}" --include='*.qml' || true)"

# --- theme tokens and the no-polling rule ---------------------------------------
assert_eq "no hex color literals" "" \
    "$(grep -rnE '#[0-9a-fA-F]{3,8}\b' "${DIRS[@]}" --include='*.qml' --include='*.js' || true)"
# Every color binding is a Theme token, a property of the component, or the
# literal "transparent" (no color of its own).
assert_eq "colors come from Theme only" "" \
    "$(grep -rnE '(^|[^a-zA-Z])color(\.[a-z]+)?:' "${DIRS[@]}" --include='*.qml' | grep -vE 'Theme\.|card\.|root\.|modelData\.|"transparent"' || true)"
assert_eq "panels use Theme.foreground, never the bar token" "" \
    "$(grep -rn 'Theme.barForeground' "${DIRS[@]}" --include='*.qml' || true)"
# Event-driven or nothing: these three panels scan when they open and when
# asked, so not one of them may own a Timer or a clock tick. The one
# exception is haseen.background's transition service (plan 161), whose
# single-shot bounds run only during a background change
# (tests/test-bg-transition.sh).
assert_eq "no Timer anywhere in the three panels" "" \
    "$(grep -rln 'Timer *{' "${DIRS[@]}" --include='*.qml' --exclude=Transition.qml || true)"
assert_eq "no clock ticks either" "" \
    "$(grep -rnE 'SystemClock|Qt\.callLater\(.*running|interval:' "${DIRS[@]}" --include='*.qml' --exclude=Transition.qml || true)"
assert_eq "paths come from Paths, never a hard-coded home" "" \
    "$(grep -rnE '"/home/|\.local/state/haseen|\.config/haseen' "${DIRS[@]}" --include='*.qml' --include='*.js' || true)"

# --- the background panel is a picker, not a second wallpaper daemon -------------
# (the header comment names swaybg and the link, so the code greps skip comments;
# -H keeps the file name the filter keys on). The transition's covers
# (TransitionWindows.qml, plan 161) are windows of their own, but only while a
# change runs; swaybg still draws the wallpaper (tests/test-bg-transition.sh).
code_lines() { grep -vE '^[^:]+:[0-9]+:[[:space:]]*//'; }
bg="$(cat "$PLUGINS/haseen.background/Panel.qml")"
assert_eq "the background picker paints no wallpaper of its own" "" \
    "$(grep -nHE 'PanelWindow|WlrLayershell|Quickshell\.screens|Variants \{|swaybg|ShellRoot' "$PLUGINS/haseen.background/Panel.qml" | code_lines || true)"
assert_eq "the transition starts no wallpaper daemon" "" \
    "$(grep -nHE 'swaybg|Process \{|execDetached' "$PLUGINS/haseen.background"/Transition*.qml | code_lines || true)"
assert_contains "background lists through the CLI" "$bg" '[root.cli, "theme", "bg", "list"]'
assert_contains "background asks the CLI what is current" "$bg" '[root.cli, "theme", "bg", "current"]'
assert_contains "picking runs haseen theme bg set" "$bg" '[cli, "theme", "bg", "set", path]'
assert_contains "n runs haseen theme bg next" "$bg" '[root.cli, "theme", "bg", "next"]'
assert_contains "it says the service keeps drawing" "$bg" "haseen-background.service"
assert_eq "it never moves the background link itself" "" \
    "$(grep -nHE 'ln -s|current/background' "$PLUGINS/haseen.background"/*.qml | code_lines || true)"
assert_contains "background keeps the Omarchy MIT notice" "$bg" "MIT, Copyright (c) David"

# --- the image picker scans directories and hands the path to a command ----------
ip="$(cat "$PLUGINS/haseen.imagepicker/Panel.qml")"
assert_contains "imagepicker scans with find" "$ip" '["find", "-L"]'
assert_contains "the default action is haseen theme bg set" "$ip" '[cli, "theme", "bg", "set"]'
# The tildes are the manifest's own text; the QML expands them, not the shell.
# shellcheck disable=SC2088
assert_eq "its default directories are the user's pictures and backgrounds" \
    "~/Pictures ~/Pictures/Wallpapers ~/.config/haseen/backgrounds" \
    "$(jq -r '.settings.directories.default | join(" ")' "$PLUGINS/haseen.imagepicker/manifest.json")"
assert_eq "an empty command means the default" "0" \
    "$(jq -r '.settings.command.default | length' "$PLUGINS/haseen.imagepicker/manifest.json")"
assert_contains "arguments are a list, never a shell string" "$ip" "const argv = applyCommand(image.path);"
assert_contains "a configured command starts in its own scope" "$ip" "Apps.launch(argv)"
assert_contains "the default CLI write stays with the shell" "$ip" "Quickshell.execDetached(argv)"
assert_eq "no shell is spawned to apply a pick" "" \
    "$(grep -nE '"(ba)?sh", *"-c"' "$PLUGINS/haseen.imagepicker"/*.qml || true)"
assert_contains "imagepicker keeps the Omarchy MIT notice" "$ip" "MIT, Copyright (c) David"

# --- the agents panel: a read-only scan, and two optional sections ---------------
ag="$(cat "$PLUGINS/haseen.agents/Panel.qml")"
assert_contains "agents runs its own scanner" "$ag" "command: [root.script].concat(root.commands)"
assert_eq "agents starts, stops and signals nothing" "" \
    "$(grep -nE 'execDetached|Hyprland\.dispatch|kill|pkill|systemctl' "$PLUGINS/haseen.agents"/*.qml || true)"
# Plans 108 and 205: the scan, the agents list, the picker's list and the
# changes the panel may make (the star, the order, which account new
# sessions use, an account's name), each through haseen's CLI with a fixed
# argv. Starting an agent, making something, the instructions and adding an
# agent open a window of their own, in their own scope.
assert_eq "four Processes in the agents panel" "4" "$(grep -c 'Process {' <<<"$ag")"
assert_contains "the agents come from haseen's list" "$ag" \
    'command: [root.cli, "agent", "list", "--json"].concat(root.showAccounts ? ["--accounts"] : [])'
assert_contains "the picker lists what haseen can add" "$ag" 'command: [root.cli, "agent", "add", "--list", "--json"]'
assert_contains "the star runs haseen agent default" "$ag" "root.change(Agents.starCommand(root.cli, row));"
assert_contains "a reorder saves the order" "$ag" "root.change(Agents.orderCommand(root.cli, keys));"
assert_contains "a click on an account switches through haseen's use" "$ag" "root.change(Agents.useCommand(root.cli, row));"
assert_contains "or opens the sign-in again or a new session (plan 246)" "$ag" "const argv = Agents.openCommand(root.cli, row);"
assert_contains "a rename runs the argv Agents.js builds" "$ag" "root.change(Agents.renameCommand(root.cli, row, name));"
assert_contains "the terminal button starts that agent" "$ag" "root.launch(Agents.startCommand(root.cli, row));"
assert_contains "a picker entry runs haseen agent add" "$ag" "root.launch(Agents.pickCommand(root.cli, tile.modelData.id))"
assert_contains "Make something cool runs haseen agent make" "$ag" "root.launch(Agents.makeCommand(root.cli, modelData.id))"
assert_contains "the instructions button runs haseen agent instructions" "$ag" "root.launch(Agents.instructionsCommand(root.cli))"
assert_contains "what opens a window runs in its own scope" "$ag" "Apps.launch(argv);"
assert_contains "Escape in the name field cancels the rename, not the panel" "$ag" \
    "Keys.onShortcutOverride: event => event.accepted = event.key === Qt.Key_Escape"
assert_contains "Escape steps back out of the picker" "$ag" \
    "Keys.onShortcutOverride: event => event.accepted = root.picking && event.key === Qt.Key_Escape"
assert_eq "no provider logo is drawn: no image in the panel" "" \
    "$(grep -nE 'Image \{|IconImage|\.svg' "$PLUGINS/haseen.agents"/*.qml || true)"
assert_eq "both sections are off by default" "false false" \
    "$(jq -r '[.settings.accounts.default, .settings.usage.default] | map(tostring) | join(" ")' "$PLUGINS/haseen.agents/manifest.json")"
assert_contains "account lines are asked for only when their section is on" "$ag" 'root.showAccounts ? ["--accounts"] : []'
assert_contains "usage records are read as files, in haseen's state" "$ag" 'Paths.userState + "/agents/usage/"'
# Every collector haseen ships writes a record the panel draws (plan 198:
# plan 124's cpa.json was written but never read). Since plan 246 the panel
# lists every record; the ones haseen ships keep their place first.
assert_contains "the panel lists every record in the usage directory" "$ag" "model: root.usageRecords"
usage_model="$(grep -F 'const USAGE_FIRST' "$PLUGINS/haseen.agents/Agents.js")"
# haseen's collectors are its own commands since plan 287 (cpa sat in
# share/haseen/libexec before); the updater is not one.
for collector in "$HASEEN_PATH"/../../bin/haseen-agent-usage-*; do
    agent="${collector##*/haseen-agent-usage-}"
    [[ $agent == update ]] && continue
    assert_contains "the panel draws $agent's usage record first" "$usage_model" "\"$agent\""
done
assert_eq "the panel never runs a usage collector" "" \
    "$(grep -nHE 'agent-usage|omarchy-' "$PLUGINS/haseen.agents"/*.qml | grep -vE '^[^:]+:[0-9]+:[[:space:]]*//' || true)"
assert_contains "r takes a new snapshot" "$ag" "Qt.Key_R"
assert_contains "agents keeps the Omarchy MIT notice" "$ag" "MIT, Copyright (c) David"
assert_contains "the scanner keeps the Omarchy MIT notice" "$(cat "$PLUGINS/haseen.agents/agents-list.sh")" "MIT, Copyright (c) David"

# --- agents-list.sh against a fixture /proc ---------------------------------------
scan="$PLUGINS/haseen.agents/agents-list.sh"
ticks="$(getconf CLK_TCK)"
export HASEEN_SYSROOT="$FIXTURES/agents"
before="$(find "$HASEEN_SYSROOT" -printf '%p %s %T@\n' | sort)"
capture bash "$scan"
assert_status "agents-list.sh succeeds" 0 "$STATUS"
assert_eq "every agent, longest pid order, with cwd and runtime" \
    "$(printf '1000\tclaude\t%s\t/srv/people/Projects/haseen\n1001\tcodex\t%s\t/srv/people/Projects/site\n1003\topencode\t%s\t/srv/people/Projects/site\n1006\taider\t%s\t/srv/work' \
        "$((100000 - 9000000 / ticks))" "$((100000 - 9990000 / ticks))" "$((100000 - 9999400 / ticks))" "$((100000 - 9500000 / ticks))")" \
    "$OUTPUT"
assert_eq "reading /proc changed nothing" "$before" "$(find "$HASEEN_SYSROOT" -printf '%p %s %T@\n' | sort)"
capture bash "$scan" claude opencode
assert_eq "only the named agents" "claude opencode" "$(cut -f2 <<<"$OUTPUT" | tr '\n' ' ' | sed 's/ $//')"
capture bash "$scan" nothing-runs-by-this-name
assert_status "an unknown name is not an error" 0 "$STATUS"
assert_eq "and lists nobody" "" "$OUTPUT"
export HASEEN_SYSROOT="$SANDBOX/empty"
mkdir -p "$SANDBOX/empty/proc"
capture bash "$scan"
assert_status "an empty /proc is not an error" 0 "$STATUS"
assert_eq "an empty /proc lists nobody" "" "$OUTPUT"
# Plan 235: the agents plan 205's catalog added are looked for too, Pi
# (what the panel's own terminal button opens on a local model) among them.
proc="$SANDBOX/more/proc"
mkdir -p "$proc"
printf '200000.0 1.0\n' >"$proc/uptime"
n=2000
for argv in "node|/usr/bin/pi" "omp" "copilot|--banner" "node|/usr/lib/muse/muse" "hermes" "openclaw|tui"; do
    n=$((n + 1))
    mkdir -p "$proc/$n"
    tr '|' '\0' <<<"$argv" | head -c -1 >"$proc/$n/cmdline"
    printf '%s (x) S 1 %s %s 0 -1 0 0 0 0 0 0 0 0 0 20 0 1 0 100 0 0\n' "$n" "$n" "$n" >"$proc/$n/stat"
    ln -s /srv/work "$proc/$n/cwd"
done
export HASEEN_SYSROOT="$SANDBOX/more"
capture bash "$scan"
assert_eq "the default list finds Pi, Oh My Pi, Copilot, Muse, Hermes and OpenClaw" \
    "pi omp copilot muse hermes openclaw" "$(cut -f2 <<<"$OUTPUT" | tr '\n' ' ' | sed 's/ $//')"
assert_contains "the manifest's setting names them" "$(jq -r .settings.commands.description "$PLUGINS/haseen.agents/manifest.json")" \
    "muse, copilot, pi, omp, hermes and openclaw"
unset HASEEN_SYSROOT

# --- pure JS under the Qt JS engine -----------------------------------------------
if [[ -x $QML_BIN ]]; then
    harness="$SANDBOX/harness"
    mkdir -p "$harness"
    printf 'var tsv = %s;\n' \
        "$(printf '1000\tclaude\t10000\t/srv/people/Projects/haseen\n1001\tcodex\t100\t/srv/people/Projects/site\n9\t\t5\t/x\nnot a line\n1006\taider\t5000\t/srv/work\n' | jq -Rs .)" \
        >"$harness/data.js"
    printf 'var list = %s;\nvar offers = %s;\nvar usage = %s;\nvar usageEmpty = %s;\nvar usageBoth = %s;\nvar usageMany = %s;\n' \
        "$(jq -Rs . <<<'[{"key":"claude:main","id":"claude","kind":"subscription","name":"Claude","label":"Main","plan":"Pro","detail":"Pro","default":false,"installed":true,"provider":"claude","account":"main","active":false,"signedIn":true},{"key":"claude:work","id":"claude","kind":"subscription","name":"Claude","label":"Work","plan":"Max 20x","detail":"Max 20x","default":true,"installed":true,"provider":"claude","account":"work","active":true,"signedIn":true},{"key":"opencode","id":"opencode","kind":"payg","name":"OpenCode","detail":"fireworks · openrouter","default":false,"installed":true},{"key":"pi","id":"pi","kind":"harness","name":"Pi","detail":"","default":false,"installed":true},{"key":"codex","id":"codex","kind":"subscription","name":"Codex","detail":"not installed","default":false,"installed":false},{"id":"nokey"},{"key":"x"}]')" \
        "$(jq -Rs . <<<'[{"id":"claude","name":"Claude","section":"subscription","source":"installed"},{"id":"codex","name":"Codex","section":"subscription","source":"repo:extra"},{"id":"opencode","name":"OpenCode","section":"payg","source":"repo:extra"},{"id":"pi","name":"Pi","section":"harness","source":"installed"},{"name":"nameless","section":"payg"}]')" \
        "$(jq -Rs . <<<'{"id":"claude","name":"Claude","account":{"id":"work","label":"Work"},"limits":[{"label":"Session","percent":0.42},{"label":"Week","percent":0.1}]}')" \
        "$(jq -Rs . <<<'{"id":"codex","name":"Codex","limits":[]}')" \
        "$(jq -Rs . <<<'{"id":"cpa","name":"CLIProxyAPI","usageStatusText":"1.5k requests · $4.75","limits":[{"label":"Codex · 7d","percent":0.91}]}')" \
        "$(jq -Rs . <<<'{"id":"claude","name":"Claude","account":{"id":"work","label":"Work"},"limits":[{"label":"Session","percent":0.42}],"accounts":[{"id":"main","label":"Main","active":false,"stale":true,"fetchedAt":1000000,"usageStatusText":"Limits paused","limits":[{"label":"Session","percent":0.9},{"label":"Week","percent":0.5}]},{"id":"work","label":"Work","active":true,"stale":false,"fetchedAt":4600000,"limits":[{"label":"Session","percent":0.42}]},{"id":"spare","label":"Spare","active":false,"limits":[]}]}')" >>"$harness/data.js"
    cat >"$harness/Harness.qml" <<EOF
import QtQuick
import "file://$PLUGINS/haseen.imagepicker/Images.js" as I
import "file://$PLUGINS/haseen.agents/Agents.js" as A
import "data.js" as D
Item {
    function out(k, v) { console.warn("RESULT " + k + " " + JSON.stringify(v)); }
    Component.onCompleted: {
        out("extensions", I.EXTENSIONS);
        out("extensionsFor", [I.extensionsFor(false), I.extensionsFor(true)]);
        out("expand", [I.expandHome("~/Pictures", "/srv/u"), I.expandHome("\$HOME/x", "/srv/u"), I.expandHome("~", "/srv/u"), I.expandHome("/srv/pics", "/srv/u"), I.expandHome("  ", "/srv/u")]);
        out("dirs", I.directories(["~/Pictures", "~/Pictures", "relative", "", "/srv/pics"], "/srv/u"));
        out("label", [I.labelFor("/a/b/deep-blue_sea.jpg"), I.nameFor("/a/b/deep-blue_sea.jpg")]);
        const images = I.parseList("/a/one.png\n/b/one.png\n\n/c/two toned.JPG\nnot-a-path\n");
        out("images", images.map(i => i.path + "|" + i.label));
        out("filter", I.filter(images, "two TONED").map(i => i.file));
        out("filterPath", I.filter(images, "/a/").map(i => i.file));
        out("filterAll", I.filter(images, "   ").length);
        const rows = A.parse(D.tsv, "/srv/people");
        out("rows", rows.map(r => r.pid + ":" + r.name + ":" + r.seconds + ":" + r.project + ":" + r.where));
        out("durations", [A.duration(0), A.duration(45), A.duration(90), A.duration(3600), A.duration(11430), A.duration(200000)]);
        out("summary", [A.summary(rows), A.summary([]), A.summary(rows.slice(0, 1))]);
        out("usage", [A.usage(D.usage), A.usage(D.usageEmpty), A.usage("{")]);
        out("usageBoth", A.usage(D.usageBoth));
        out("usageMany", A.usage(D.usageMany, undefined, 4600000));
        out("usageOneAccount", A.usage(JSON.stringify(Object.assign(JSON.parse(D.usageMany), {accounts: [JSON.parse(D.usageMany).accounts[1]]}))).accounts.length);
        const agents = A.agents(D.list);
        out("agents", agents.map(a => a.key + ":" + a.kind + ":" + a.default + ":" + a.installed));
        out("agentsBad", [A.agents("not json").length, A.agents("").length, A.agents("{}").length]);
        out("titles", agents.map(a => A.title(a)));
        out("details", agents.map(a => A.detailText(a)));
        out("glyphs", [A.glyph("subscription") === A.GLYPHS.subscription, A.glyph("nonsense") === A.GLYPHS.harness, A.glyph("local") === A.GLYPHS.local]);
        out("moved", [A.moved(agents, 2, -1), A.moved(agents, 0, -1), A.moved(agents, 4, 1), A.moved(agents, 1, 0)]);
        out("order", [A.orderCommand("h", ["pi", "claude:work"]), A.orderCommand("h", [])]);
        out("star", [A.starCommand("h", agents[2]), A.starCommand("h", agents[1]), A.starCommand("h", agents[0]), A.starCommand("h", null)]);
        out("use", [A.useCommand("h", agents[0]), A.useCommand("h", agents[1]), A.useCommand("h", agents[2])]);
        out("start", [A.startCommand("h", agents[1]), A.startCommand("h", agents[3]), A.startCommand("h", agents[4])]);
        out("make", [A.MAKE.map(m => m.id + ":" + m.label), A.makeCommand("h", "theme")]);
        out("instructions", A.instructionsCommand("h"));
        out("offers", A.offers(D.offers));
        out("offersBad", A.offers("nope"));
        out("pick", A.pickCommand("/opt/haseen/bin/haseen", "codex"));
        const picks = A.pickEntries({subscription: [{id: "claude"}], payg: [{id: "opencode"}], local: [{id: "big", reason: "", short: {needs: 40, free: 8}}, {id: "small", reason: ""}]});
        out("pickEntries", picks.map(e => e.id + ":" + e.kind + ":" + e.choosable));
        out("pickStep", [A.pickStep(picks, -1, 1), A.pickStep(picks, 0, 1), A.pickStep(picks, 1, 1), A.pickStep(picks, 3, 1), A.pickStep(picks, 3, -1), A.pickStep(picks, 0, -1), A.pickStep([], -1, 1)]);
        out("enter", [A.enterCommand("h", agents[4]), A.enterCommand("h", agents[3]), A.enterCommand("h", agents[1])]);
        out("rename", [A.renameCommand("h", agents[0], "  Personal  "), A.renameCommand("h", agents[0], "Main"), A.renameCommand("h", agents[0], "   "), A.renameCommand("h", agents[2], "x"), A.renameCommand("h", null, "x")]);
        Qt.quit();
    }
}
EOF
    qml_out="$(cd "$harness" && QT_QPA_PLATFORM=offscreen QT_FORCE_STDERR_LOGGING=1 timeout 30 "$QML_BIN" Harness.qml 2>&1 | sed -n 's/^.*RESULT //p')"
    r() { sed -n "s/^$1 //p" <<<"$qml_out"; }
    # The list the find scan is built from, so the panel asks for file types
    # Qt can actually decode.
    assert_eq "Images: the scanned extensions" \
        '["jpg","jpeg","png","webp","gif","bmp","avif"]' "$(r extensions)"
    # The default action, haseen theme bg set, refuses AVIF, and the panel
    # has closed when it fails: it lists only what the background takes
    # (plan 197). A configured command gets every image.
    assert_eq "Images: the default action scans only what the background takes; a command, every image" \
        '[["jpg","jpeg","png","webp","gif","bmp"],["jpg","jpeg","png","webp","gif","bmp","avif"]]' "$(r extensionsFor)"
    assert_contains "Images: haseen theme bg set takes exactly those types" "$(cat "$REPO/bin/haseen-theme-bg")" \
        "image/png | image/jpeg | image/webp | image/gif | image/bmp | image/x-ms-bmp) return 0 ;;"
    assert_eq "Images: ~ and \$HOME expand" '["/srv/u/Pictures","/srv/u/x","/srv/u","/srv/pics",""]' "$(r expand)"
    assert_eq "Images: absolute, deduplicated directories" '["/srv/u/Pictures","/srv/pics"]' "$(r dirs)"
    assert_eq "Images: label and name" '["Deep Blue Sea","deep-blue_sea"]' "$(r label)"
    assert_eq "Images: first file of a name wins, sorted by label" \
        '["/a/one.png|One","/c/two toned.JPG|Two Toned"]' "$(r images)"
    assert_eq "Images: every word matches, any case" '["two toned.JPG"]' "$(r filter)"
    assert_eq "Images: the path matches too" '["one.png"]' "$(r filterPath)"
    assert_eq "Images: a blank query keeps all" "2" "$(r filterAll)"
    assert_eq "Agents: longest running first, bad lines dropped" \
        '["1000:claude:10000:haseen:~/Projects/haseen","1006:aider:5000:work:/srv/work","1001:codex:100:site:~/Projects/site"]' "$(r rows)"
    assert_eq "Agents: durations" '["0s","45s","1m","1h 00m","3h 10m","2d 7h"]' "$(r durations)"
    assert_eq "Agents: summary counts agents and projects" \
        '["3 agents · 3 projects","nothing running","1 agent · 1 project"]' "$(r summary)"
    assert_eq "Agents: a usage line names the account and its limits" \
        '[{"name":"Claude · Work","detail":"Session 42% · Week 10%","accounts":[]},null,null]' "$(r usage)"
    assert_eq "Agents: a usage line keeps the stats beside the limits" \
        '{"name":"CLIProxyAPI","detail":"Codex · 7d 91% · 1.5k requests · $4.75","accounts":[]}' "$(r usageBoth)"
    # Plan 146: one line per Claude account, the one in use first; numbers
    # kept past a failed check say how old they are (3600 s here).
    assert_eq "Agents: one usage line per account, the one in use first" \
        '{"name":"Claude","detail":"","accounts":[{"label":"Work","active":true,"detail":"Session 42%"},{"label":"Main","active":false,"detail":"Session 90% · Week 50% · Limits paused · checked 1h 00m ago"},{"label":"Spare","active":false,"detail":"Not checked yet"}]}' \
        "$(r usageMany)"
    assert_eq "Agents: one listed account draws the record's own line" "0" "$(r usageOneAccount)"
    # Plan 205: the list as the CLI orders it, rows without a key or id
    # dropped.
    assert_eq "Agents: the list keeps the CLI's order and drops rows without a key" \
        '["claude:main:subscription:false:true","claude:work:subscription:true:true","opencode:payg:false:true","pi:harness:false:true","codex:subscription:false:false"]' "$(r agents)"
    assert_eq "Agents: an unreadable list draws nothing" '[0,0,0]' "$(r agentsBad)"
    assert_eq "Agents: an account row is titled by its provider and label" \
        '["Claude · Main","Claude · Work","OpenCode","Pi","Codex"]' "$(r titles)"
    assert_eq "Agents: the detail line says the account in use, the providers, the kind" \
        '["click to use · Pro","in use · Max 20x","fireworks · openrouter","Agent","not installed"]' "$(r details)"
    assert_eq "Agents: glyphs by kind, the harness one for anything else" '[true,true,true]' "$(r glyphs)"
    assert_eq "Agents: a move gives the whole new order; the ends and no move give nothing" \
        '[["claude:main","opencode","claude:work","pi","codex"],[],[],[]]' "$(r moved)"
    assert_eq "Agents: the order is saved through haseen agent order" '[["h","agent","order","pi","claude:work"],[]]' "$(r order)"
    assert_eq "Agents: the star makes a row the default; the default asks for nothing" \
        '[["h","agent","default","opencode"],[],["h","agent","default","claude:main"],[]]' "$(r star)"
    assert_eq "Agents: a click on an account not in use switches to it, nothing else" \
        '[["h","agent","account","use","claude","main"],[],[]]' "$(r use)"
    assert_eq "Agents: the terminal button starts an installed agent by its key" \
        '[["h","agent","start","claude:work"],["h","agent","start","pi"],[]]' "$(r start)"
    assert_eq "Agents: Make something cool offers Theme and Plugin, through haseen agent make" \
        '[["theme:Theme","plugin:Plugin"],["h","agent","make","theme"]]' "$(r make)"
    assert_eq "Agents: the instructions open in the floating terminal" \
        '["h","config","terminal","--","h","agent","instructions","--edit"]' "$(r instructions)"
    assert_eq "Agents: the picker's two blocks, harness and nameless entries left out" \
        '{"subscription":[{"id":"claude","name":"Claude","source":"installed","installed":true},{"id":"codex","name":"Codex","source":"repo:extra","installed":false}],"payg":[{"id":"opencode","name":"OpenCode","source":"repo:extra","installed":false}],"local":[]}' "$(r offers)"
    assert_eq "Agents: an unreadable picker list offers nothing" '{"subscription":[],"payg":[],"local":[]}' "$(r offersBad)"
    assert_eq "Agents: a picker entry runs haseen agent add in the floating terminal" \
        '["/opt/haseen/bin/haseen","config","terminal","--","/opt/haseen/bin/haseen","agent","add","codex"]' "$(r pick)"
    # Plan 235: the picker's keyboard cursor, and Enter on a line.
    assert_eq "Agents: the picker's entries in the page's order; a local model too big for free memory cannot be chosen" \
        '["claude:subscription:true","opencode:payg:true","big:local:false","small:local:true"]' "$(r pickEntries)"
    assert_eq "Agents: the picker's cursor steps over what cannot be chosen and stops at the ends" \
        '[0,1,3,3,1,0,-1]' "$(r pickStep)"
    assert_eq "Agents: Enter adds a default agent that is not installed, and starts the rest" \
        '[["h","config","terminal","--","h","agent","add","codex"],["h","agent","start","pi"],["h","agent","start","claude:work"]]' "$(r enter)"
    assert_eq "Agents: a rename trims the name; blank, unchanged or not an account asks for nothing" \
        '[["h","agent","account","rename","claude","main","Personal"],[],[],[],[]]' "$(r rename)"
else
    echo "  skip: $QML_BIN not installed, Images.js/Agents.js not exercised" >&2
fi
