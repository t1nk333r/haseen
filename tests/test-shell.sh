# shellcheck shell=bash
# haseen:covers bin/haseen-bar-{position,transparent} bin/haseen-hardware-mirror-display
# haseen:covers bin/haseen-notification-send
# haseen:covers bin/haseen-plugin-{disable,enable,info,list,new,settings,validate}
# haseen:covers bin/haseen-shell-{ipc,restart,run} bin/haseen-toggle-idle share/haseen/VERSION
# haseen:covers share/haseen/lib/polkit.sh
# haseen:covers share/haseen/default/shell.json share/haseen/layers/dms/ipc-translate
# haseen:covers share/haseen/layers/shell/** share/haseen/lib/{cairn,layers,packages,preflight}.sh
# haseen:covers share/haseen/omarchy/** share/haseen/shell/** tools/fonts.py
# haseen:covers tests/fixtures/cachyos-limine-luks-dualboot/**
# haseen:covers tests/fixtures/shell-quickshell-installed/**
# Run through tests/run.sh: it sources tests/lib.sh, whose sandbox moves HOME
# off the live machine. Run directly, the fixtures land in the real ~/.config.
[[ -v TESTS_RUN ]] || { echo "run it as: tests/run.sh ${BASH_SOURCE[0]}" >&2; return 2 2>/dev/null || exit 2; }
# Shell core (plan 005): plugin validate/new/enable/disable/list/info, the
# shell run/restart/ipc commands (DMS routing), the shell layer, and the
# contracts the QML and the CLI must agree on.

SHELL_DIR="$HASEEN_PATH/shell"
BUILTINS=(haseen.workspaces haseen.clock haseen.tray haseen.audio haseen.network haseen.battery)

# mkplugin DIR JSON [ENTRY_FILE...] — a plugin directory with a manifest.
mkplugin() {
    local dir="$1" json="$2" f
    shift 2
    mkdir -p "$dir"
    printf '%s\n' "$json" >"$dir/manifest.json"
    for f in "$@"; do : >"$dir/$f"; done
}

# record CMD — a stub that echoes its argv instead of failing.
record() { stub "$1" "echo \"$1: \$*\""; }

# --- contracts: schema, QML registry and CLI agree --------------------------
sandbox shell-contract
schema_kinds="$(jq -r '."$defs".kind.enum | join(" ")' "$SHELL_DIR/plugin.schema.json")"
cli_kinds="$(bash -c 'source "$HASEEN_PATH/shell/lib/plugin.sh"; echo "${PLUGIN_KINDS[*]}"')"
qml_kinds="$(sed -n 's/.*readonly property var kinds: \[\(.*\)\]/\1/p' "$SHELL_DIR/Haseen/Plugins.qml" | tr -d '", ' | tr -s '[:space:]' ' ')"
assert_eq "schema kinds == CLI kinds" "$schema_kinds" "$cli_kinds"
assert_eq "schema kinds == QML kinds" "$(tr -d ' ' <<<"$schema_kinds")" "$(tr -d ' ' <<<"$qml_kinds")"
assert_eq "schema id pattern == CLI pattern" \
    "$(jq -r .properties.id.pattern "$SHELL_DIR/plugin.schema.json")" \
    "$(bash -c 'source "$HASEEN_PATH/shell/lib/plugin.sh"; echo "$PLUGIN_ID_RE"')"
assert_contains "schema has provides" "$(jq -r '.properties | keys | join(" ")' "$SHELL_DIR/plugin.schema.json")" "provides"
# Every id the default config places must exist as a built-in.
while read -r id; do
    assert_eq "default shell.json id $id is a built-in" "yes" "$([[ -r $SHELL_DIR/plugins/$id/manifest.json ]] && echo yes || echo no)"
done < <(jq -r '[.bar.left, .bar.center, .bar.right, .services] | add | .[]' "$HASEEN_PATH/default/shell.json")
# `permissions` is what plugin info and validate show a reviewer
# (architecture 5.2), so a built-in declares what its code does: running a
# process (Process, execDetached, Apps.launch) is exec, writing a file
# through FileView.setText is files:write (plan 196).
undeclared=""
for dir in "$SHELL_DIR"/plugins/*/; do
    id="$(basename "$dir")"
    perms="$(jq -r '(.permissions // []) | join(" ")' "$dir/manifest.json")"
    if grep -rqE --include='*.qml' 'Process *\{|execDetached\(|Apps\.launch\(' "$dir" && [[ " $perms " != *" exec "* ]]; then
        undeclared+="$id: exec"$'\n'
    fi
    if grep -rqE --include='*.qml' '\.setText\(' "$dir" && [[ " $perms " != *" files:write "* ]]; then
        undeclared+="$id: files:write"$'\n'
    fi
done
assert_eq "built-in plugins declare exec and files:write when their code needs them" "" "$undeclared"
# Widgets take colors from Theme only.
# Bundled third-party icon artwork (haseen.omarr's Dashboard Icons) keeps its
# own colors; the rule is about how widgets are drawn.
assert_eq "no hex color literals in built-in plugins/widgets" "" \
    "$(grep -rnE --exclude='*.svg' '"#[0-9a-fA-F]{3,8}"' "$SHELL_DIR/plugins" "$SHELL_DIR/Haseen/Widgets" "$SHELL_DIR/templates" || true)"
# No polling timers in the shell (architecture 6). Two kinds of Timer are
# allowed, each marked on the line directly above:
#   // haseen:ui-timeout  single-shot UI timeout (OSD hide, notification expiry)
#   // haseen:sample      a sampler that runs only while visible: a literal
#                         `interval:` >= 2000 and a `running:` binding that is
#                         not the literal `true` (plan 021: system usage)
assert_eq "no unmarked or too-fast Timer in shell QML" "" "$(find "$SHELL_DIR" -name '*.qml' -exec awk '
    function report(why) { print FILENAME ":" start ": " why }
    intimer && /\}/ {
        if (kind == "sample" && (interval < 2000)) report("sample interval < 2000")
        if (kind == "sample" && running != "gated") report("sample not gated by a running: binding")
        intimer = 0
    }
    intimer && /interval:[[:space:]]*[0-9]+/ { match($0, /[0-9]+/); interval = substr($0, RSTART, RLENGTH) + 0 }
    intimer && /running:/ { running = ($0 ~ /running:[[:space:]]*true[[:space:]]*$/) ? "always" : "gated" }
    # `Timer {`, or one bound to a property: `property Timer t: Timer {`
    /^[[:space:]]*([^"]*:[[:space:]]*)?Timer[[:space:]]*\{/ {
        start = FNR; interval = 0; running = ""; intimer = 1
        if (prev ~ /haseen:ui-timeout/) kind = "ui"
        else if (prev ~ /haseen:sample/) kind = "sample"
        else { report("unmarked Timer"); intimer = 0 }
    }
    # The brace on the next line would hide a Timer from the check above.
    /^[[:space:]]*([^"]*:[[:space:]]*)?Timer[[:space:]]*$/ { start = FNR; report("Timer without its { on the same line") }
    { prev = $0 }' {} +)"

# One family and one type scale (plan 141): every built-in text element takes
# its family and pixel size from Theme's tokens.
capture python3 -I "$REPO/tools/fonts.py" check
assert_status "built-in text uses one family and one scale" 0 "$STATUS"
assert_contains "and says so" "$OUTPUT" "one family, one scale"
# The checker itself, over a tree of known breaches.
sandbox shell-fonts
fonts="$SANDBOX/fonts/share/haseen/shell/plugins/haseen.demo"
mkdir -p "$fonts" "$SANDBOX/fonts/share/haseen/shell/Haseen"
cat >"$fonts/Widget.qml" <<'QML'
Item {
    readonly property int ownSize: Theme.font.caption
    // fonts-ignore: full-screen
    readonly property int screenSize: Math.round(height / 10)
    Text { font.family: Theme.fontFamily; font.pixelSize: Theme.fontSize - 1 }
    Text { font.pixelSize: Theme.font.body }
    Text { font.family: "Inter"; font.pixelSize: ownSize }
    Text { font.family: Theme.fontMono; font.pixelSize: vertical ? Theme.font.caption : Theme.font.body }
    Text { font.family: Theme.fontMono; font.pixelSize: screenSize }
    Text { font.family: Theme.fontMono; font.pointSize: 9 }
    Text { font: other.font }
}
QML
# A quote inside a regex literal once opened a string to the end of the file
# and hid everything after it (plan 141's review); assignments in JavaScript
# follow the same rules.
cat >"$fonts/Regex.qml" <<'QML'
Item {
    function parse(s) { return /^["']?x$/.test(s) ? s / 2 : s; }
    Text { font.family: "Inter"; font.pixelSize: 31 }
    function grow(t) { t.font.pixelSize = 30; t.font.pixelSize += 2; t.font.pointSize = 9; t.font.family = Theme.fontMono; }
}
QML
# A QML string may span lines; a regex ends at a line's end even after a
# backslash; ++ is relative and ??= checks its value; a quote that never
# closes ends at its line.
cat >"$fonts/Edges.qml" <<'QML'
Item {
    property string script: 'echo {
Text { font.pixelSize: 31 }
}'
    property var r: /abc\
    Text { font.family: "Inter"; font.pixelSize: width / 2 }
    function f(t) { t.font.pixelSize++; t.font.pixelSize ||= 30; t.font.family ??= Theme.fontMono; }
    property int x: 2 '
    Text { font.family: "Mono"; font.pixelSize: Theme.font.body }
}
QML
capture python3 -I "$REPO/tools/fonts.py" --root "$SANDBOX/fonts" check
assert_status "the checker fails on breaches" 1 "$STATUS"
assert_contains "arithmetic on the base size is not a token" "$OUTPUT" "Widget.qml:5: size 'Theme.fontSize - 1' is not a theme token"
assert_contains "a text element without a family is reported" "$OUTPUT" "Widget.qml:6: Text has no font.family"
assert_contains "a literal family is reported" "$OUTPUT" "Widget.qml:7: family '\"Inter\"' is not a theme token"
assert_contains "font.pointSize is reported" "$OUTPUT" "Widget.qml:10: font.pointSize"
assert_contains "and a pixel size is still required" "$OUTPUT" "Widget.qml:10: Text has no font.pixelSize"
assert_not_contains "a size property holding a token passes" "$OUTPUT" "Widget.qml:7: size"
assert_not_contains "a condition choosing between tokens passes" "$OUTPUT" "Widget.qml:8:"
assert_not_contains "a property exempt at its definition passes" "$OUTPUT" "Widget.qml:9:"
assert_not_contains "a text that takes another's font passes" "$OUTPUT" "Widget.qml:11:"
assert_contains "after a regex holding a quote, a literal family is still seen" "$OUTPUT" "Regex.qml:3: family '\"Inter\"' is not a theme token"
assert_contains "... and a literal size" "$OUTPUT" "Regex.qml:3: size '31' is not a theme token"
assert_contains "a size assigned in JavaScript is checked" "$OUTPUT" "Regex.qml:4: size '30' is not a theme token"
assert_contains "a compound assignment is reported" "$OUTPUT" "Regex.qml:4: font.pixelSize += is relative"
assert_contains "a pointSize assigned in JavaScript is reported" "$OUTPUT" "Regex.qml:4: font.pointSize"
assert_not_contains "a theme family assigned in JavaScript passes" "$OUTPUT" "Regex.qml:4: family"
assert_not_contains "text inside a string over several lines is not code" "$OUTPUT" "Edges.qml:3:"
assert_contains "a regex stops at its line even after a backslash" "$OUTPUT" "Edges.qml:6: family '\"Inter\"' is not a theme token"
assert_contains "an increment is relative" "$OUTPUT" "Edges.qml:7: font.pixelSize ++ is relative"
assert_contains "a logical assignment's value is checked" "$OUTPUT" "Edges.qml:7: size '30' is not a theme token"
assert_not_contains "... and passes with a token" "$OUTPUT" "Edges.qml:7: family"
assert_contains "after a quote that never closes, the next line is seen" "$OUTPUT" "Edges.qml:9: family '\"Mono\"' is not a theme token"
assert_contains "and counts them" "$OUTPUT" "fonts: 15 problem(s)"

# --- validate: built-ins pass ----------------------------------------------
sandbox shell-validate
capture haseen plugin validate "${BUILTINS[@]}"
assert_status "built-ins validate" 0 "$STATUS"
for id in "${BUILTINS[@]}"; do
    assert_contains "built-in $id ok" "$OUTPUT" "ok: $id (builtin:"
done
# haseen.network's panel pings 1.1.1.1 while open (Omarchy's ping row); no
# other built-in here reaches the network.
assert_eq "only haseen.network requests network" "1" "$(grep -c '^warning:' <<<"$OUTPUT")"

# --- validate: broken manifests are refused --------------------------------
P="$XDG_CONFIG_HOME/haseen/plugins"
mkplugin "$P/Bad_Id" '{"schemaVersion":1,"id":"Bad_Id","name":"x","version":"1.0.0","kinds":["panel"],"entry":{"panel":"P.qml"}}' P.qml
mkplugin "$P/me.noentry" '{"schemaVersion":1,"id":"me.noentry","name":"x","version":"1.0.0","kinds":["panel"],"entry":{"panel":"Missing.qml"}}'
mkplugin "$P/me.kind" '{"schemaVersion":1,"id":"me.kind","name":"x","version":"1.0.0","kinds":["dock"],"entry":{"dock":"D.qml"}}' D.qml
mkplugin "$P/me.nokindentry" '{"schemaVersion":1,"id":"me.nokindentry","name":"x","version":"1.0.0","kinds":["panel","service"],"entry":{"panel":"P.qml"}}' P.qml
mkplugin "$P/me.escape" '{"schemaVersion":1,"id":"me.escape","name":"x","version":"1.0.0","kinds":["panel"],"entry":{"panel":"../me.kind/D.qml"}}'
mkplugin "$P/me.dirname" '{"schemaVersion":1,"id":"me.other","name":"x","version":"1.0.0","kinds":["panel"],"entry":{"panel":"P.qml"}}' P.qml
mkplugin "$P/me.extra" '{"schemaVersion":1,"id":"me.extra","name":"x","version":"1.0.0","kinds":["panel"],"entry":{"panel":"P.qml"},"permission":["exec"]}' P.qml
mkplugin "$P/me.json" '{"schemaVersion":1,' P.qml
mkplugin "$P/me.settings" '{"schemaVersion":1,"id":"me.settings","name":"x","version":"1.0.0","kinds":["panel"],"entry":{"panel":"P.qml"},"settings":{"n":{"type":"integer","default":"ten"}}}' P.qml
mkplugin "$P/me.choice" '{"schemaVersion":1,"id":"me.choice","name":"x","version":"1.0.0","kinds":["panel"],"entry":{"panel":"P.qml"},"settings":{"c":{"type":"string","default":"z","choices":["a","b"]}}}' P.qml
mkplugin "$P/me.choicetype" '{"schemaVersion":1,"id":"me.choicetype","name":"x","version":"1.0.0","kinds":["panel"],"entry":{"panel":"P.qml"},"settings":{"c":{"type":"integer","choices":[1,{"value":2.5,"label":"x"}]}}}' P.qml
mkplugin "$P/me.choiceok" '{"schemaVersion":1,"id":"me.choiceok","name":"x","version":"1.0.0","kinds":["panel"],"entry":{"panel":"P.qml"},"settings":{"c":{"type":"integer","default":2,"choices":[1,{"value":2,"label":"Two"}]}}}' P.qml
mkplugin "$P/me.net" '{"schemaVersion":1,"id":"me.net","name":"x","version":"1.0.0","kinds":["service"],"entry":{"service":"S.qml"},"permissions":["exec","network"]}' S.qml

check_invalid() { # LABEL ARG EXPECTED_ERROR
    capture haseen plugin validate "$2"
    assert_status "$1: exit 1" 1 "$STATUS"
    assert_contains "$1: reported" "$OUTPUT" "$3"
}
check_invalid "bad id" "$P/Bad_Id" "error: id must be a string matching"
check_invalid "missing entry file" me.noentry "error: entry file 'Missing.qml' does not exist"
check_invalid "unknown kind" me.kind "error: unknown kind 'dock'"
check_invalid "kind without entry" me.nokindentry "error: kind 'service' has no entry"
check_invalid "entry escaping the plugin dir" me.escape "must be a relative .qml path inside the plugin"
check_invalid "id/dir mismatch" me.dirname "error: id 'me.other' does not match its directory 'me.dirname'"
check_invalid "unknown field (typo)" me.extra "error: unknown field 'permission'"
check_invalid "invalid JSON" me.json "error: manifest.json is not valid JSON"
check_invalid "setting default type" me.settings "error: setting 'n' default is not of type integer"
check_invalid "a default outside its choices (plan 305)" me.choice "error: setting 'c' default is not one of its choices"
check_invalid "a choice not of the setting's type" me.choicetype "error: setting 'c' has a choice that is neither of type integer nor {value, label}"
capture haseen plugin validate me.choiceok
assert_status "choices of the setting's type, one labeled, validate" 0 "$STATUS"
capture haseen plugin validate haseen.clock me.kind
assert_status "one bad plugin fails the batch" 1 "$STATUS"
assert_contains "the good one still reported" "$OUTPUT" "ok: haseen.clock"
capture haseen plugin validate me.nonexistent
assert_status "unknown id" 1 "$STATUS"
assert_contains "unknown id message" "$OUTPUT" "unknown plugin: me.nonexistent"

capture haseen plugin validate me.net
assert_status "network plugin is valid" 0 "$STATUS"
assert_contains "permissions printed" "$OUTPUT" "permissions: exec, network"
assert_contains "network warning" "$OUTPUT" "warning: requests unrestricted 'network' access"

capture haseen plugin list
assert_contains "list: invalid shown" "$OUTPUT" "me.kind"
assert_contains "list: invalid state" "$(grep '^me.kind ' <<<"$OUTPUT")" "invalid"
assert_contains "list: service not placed" "$(grep '^me.net ' <<<"$OUTPUT")" "available"
assert_contains "list: default bar widget enabled" "$(grep '^haseen.clock ' <<<"$OUTPUT")" "enabled"

# --- user copy overrides a built-in ----------------------------------------
sandbox shell-override
P="$XDG_CONFIG_HOME/haseen/plugins"
mkdir -p "$P"
cp -R "$SHELL_DIR/plugins/haseen.clock" "$P/"
jq '.name = "My Clock"' "$SHELL_DIR/plugins/haseen.clock/manifest.json" >"$P/haseen.clock/manifest.json"
capture haseen plugin list
assert_contains "override marked user*" "$(grep '^haseen.clock ' <<<"$OUTPUT")" "user*"
assert_contains "override name wins" "$(grep '^haseen.clock ' <<<"$OUTPUT")" "My Clock"
capture haseen plugin info haseen.clock
assert_contains "info: user origin" "$OUTPUT" "origin:      user ($P/haseen.clock)"
assert_contains "info: settings default" "$OUTPUT" 'format (string) default="dddd HH:mm"'

# --- new -> validate -------------------------------------------------------
sandbox shell-new
P="$XDG_CONFIG_HOME/haseen/plugins"
capture haseen plugin new me.dry --kind bar-widget --dry-run
assert_status "new dry-run exit" 0 "$STATUS"
assert_dry_pure "plugin new" "$OUTPUT"
assert_contains "new dry-run shows manifest" "$OUTPUT" "DRYRUN: write $P/.me.dry.new/manifest.json:"
assert_contains "new dry-run swaps the staged dir in" "$OUTPUT" "DRYRUN: mv -- $P/.me.dry.new $P/me.dry"
assert_eq "new dry-run wrote nothing" "" "$(find "$HOME" -mindepth 1 -print -quit)"

for kind in bar-widget panel service launcher-provider overlay; do
    capture haseen plugin new "me.$kind" --kind "$kind"
    assert_status "new $kind exit" 0 "$STATUS"
    capture haseen plugin validate "me.$kind"
    assert_status "new $kind validates" 0 "$STATUS"
    assert_eq "new $kind QML has no placeholder" "" "$(grep -l '@ID@' "$P/me.$kind"/*.qml || true)"
    assert_contains "new $kind QML uses Theme or is non-visual" "$(cat "$P/me.$kind"/*.qml)" "pluginId"
done
assert_eq "no staging dirs left behind" "" "$(find "$P" -mindepth 1 -maxdepth 1 -name '.*' -print)"
# Bar text keeps BarButton's Theme.barForeground (architecture 5.3).
assert_not_contains "bar-widget scaffold keeps the bar's text color" "$(cat "$P/me.bar-widget/Widget.qml")" "Theme.foreground"
capture haseen plugin new me.multi --kind bar-widget --kind panel --kind panel
assert_status "multi-kind new" 0 "$STATUS"
assert_eq "multi-kind manifest kinds (deduplicated)" '["bar-widget","panel"]' "$(jq -c .kinds "$P/me.multi/manifest.json")"
capture haseen plugin validate me.multi
assert_status "multi-kind validates" 0 "$STATUS"
capture haseen plugin info me.multi
assert_contains "info shows scaffold label default" "$OUTPUT" 'label (string) default="Multi"'

capture haseen plugin new me.bar-widget --kind panel
assert_status "new refuses an existing plugin" 1 "$STATUS"
capture haseen plugin new haseen.mine --kind panel
assert_status "new refuses haseen.*" 1 "$STATUS"
assert_contains "haseen.* reserved message" "$OUTPUT" "reserved for built-in"
capture haseen plugin new Bad --kind panel
assert_status "new refuses a bad id" 1 "$STATUS"
capture haseen plugin new me.x --kind dock
assert_status "new refuses an unknown kind" 1 "$STATUS"
capture haseen plugin new me.x
assert_status "new without --kind is a usage error" 2 "$STATUS"

# --- enable / disable edit shell.json idempotently -------------------------
sandbox shell-enable
P="$XDG_CONFIG_HOME/haseen/plugins"
CFG="$XDG_CONFIG_HOME/haseen/shell.json"
haseen plugin new me.widget --kind bar-widget >/dev/null
haseen plugin new me.svc --kind service >/dev/null
haseen plugin new me.pan --kind panel >/dev/null
default_right="$(jq -c .bar.right "$HASEEN_PATH/default/shell.json")"
default_services="$(jq -c .services "$HASEEN_PATH/default/shell.json")"

capture haseen plugin enable me.widget --dry-run
assert_dry_pure "enable" "$OUTPUT"
assert_contains "enable dry-run shows the write" "$OUTPUT" "DRYRUN: write $CFG.new:"
assert_contains "enable dry-run renames into place" "$OUTPUT" "DRYRUN: mv -f -- $CFG.new $CFG"
assert_eq "enable dry-run wrote nothing" "absent" "$([[ -e $CFG ]] && echo present || echo absent)"

capture haseen plugin enable me.widget
assert_status "enable bar-widget" 0 "$STATUS"
assert_contains "first shell.json asks for a reload" "$OUTPUT" "haseen shell ipc shell reload"
assert_eq "no temp file left" "absent" "$([[ -e $CFG.new ]] && echo present || echo absent)"
assert_eq "bar.right = default right + id" "$(jq -c '. + ["me.widget"]' <<<"$default_right")" "$(jq -c .bar.right "$CFG")"
assert_eq "enabled flag set" "true" "$(jq .plugins[\"me.widget\"].enabled "$CFG")"
assert_eq "only right section copied" "null" "$(jq -c .bar.left "$CFG")"
before="$(cat "$CFG")"
capture haseen plugin enable me.widget
assert_status "enable again" 0 "$STATUS"
assert_contains "enable again is a no-op" "$OUTPUT" "already enabled"
assert_eq "enable is idempotent" "$before" "$(cat "$CFG")"

capture haseen plugin enable me.svc
assert_not_contains "existing shell.json needs no reload hint" "$OUTPUT" "shell ipc shell reload"
assert_eq "service appended to services" "$(jq -c '. + ["me.svc"]' <<<"$default_services")" "$(jq -c .services "$CFG")"
assert_eq "service not placed in the bar" "$(jq -c '. + ["me.widget"]' <<<"$default_right")" "$(jq -c .bar.right "$CFG")"
capture haseen plugin enable me.pan
assert_eq "panel only gets the flag" "true" "$(jq .plugins[\"me.pan\"].enabled "$CFG")"
assert_eq "panel not placed anywhere" "$(jq -c '. + ["me.svc"]' <<<"$default_services")" "$(jq -c .services "$CFG")"

capture haseen plugin disable me.widget
assert_status "disable" 0 "$STATUS"
assert_eq "removed from bar.right" "$default_right" "$(jq -c .bar.right "$CFG")"
assert_eq "enabled flag false" "false" "$(jq .plugins[\"me.widget\"].enabled "$CFG")"
before="$(cat "$CFG")"
capture haseen plugin disable me.widget
assert_contains "disable again is a no-op" "$OUTPUT" "already disabled"
assert_eq "disable is idempotent" "$before" "$(cat "$CFG")"
capture haseen plugin disable haseen.clock
assert_eq "built-in removed from the default center section" \
    "$(jq -c '.bar.center - ["haseen.clock"]' "$HASEEN_PATH/default/shell.json")" "$(jq -c .bar.center "$CFG")"
capture haseen plugin disable me.svc
assert_eq "service removed" "$default_services" "$(jq -c .services "$CFG")"
capture haseen plugin enable me.widget
assert_eq "re-enable puts it back once" "1" "$(jq '[.bar.right[] | select(. == "me.widget")] | length' "$CFG")"

capture haseen plugin disable me.gone
assert_status "disable of an id not on disk still works" 0 "$STATUS"
assert_eq "stale id flagged off" "false" "$(jq .plugins[\"me.gone\"].enabled "$CFG")"

mkplugin "$P/me.broken" '{"schemaVersion":1,"id":"me.broken","name":"x","version":"1.0.0","kinds":["bar-widget"],"entry":{"bar-widget":"Nope.qml"}}'
before="$(cat "$CFG")"
capture haseen plugin enable me.broken
assert_status "enable refuses an invalid plugin" 1 "$STATUS"
assert_eq "refused enable left shell.json alone" "$before" "$(cat "$CFG")"

printf '{ "bar": { // comment\n' >"$CFG"
capture haseen plugin enable me.widget
assert_status "enable refuses a non-JSON shell.json" 1 "$STATUS"
assert_eq "non-JSON shell.json untouched" '{ "bar": { // comment' "$(cat "$CFG")"

# --- every shell.json writer shares one transaction lock --------------------
# Each writer reads shell.json, computes an update and renames a staging file
# over it. Without a lock held across the whole transaction, two writers read
# the same snapshot and the second one silently drops the first one's edit.
sandbox shell-lock
CFG="$XDG_CONFIG_HOME/haseen/shell.json"
LOCK="$XDG_CONFIG_HOME/haseen/.shell.json.lock"
BASE='{"plugins":{"me.widget":{"settings":{"keep":1}}}}'
haseen plugin new me.widget --kind bar-widget >/dev/null
printf '%s\n' "$BASE" >"$CFG"

capture haseen bar transparent on --no-apply --dry-run
assert_status "bar transparent dry-run" 0 "$STATUS"
assert_dry_pure "bar transparent" "$OUTPUT"
assert_eq "dry run creates no lock" "absent" "$([[ -e $LOCK ]] && echo present || echo absent)"
assert_eq "dry run leaves shell.json alone" "$BASE" "$(cat "$CFG")"
capture haseen plugin settings me.widget --dry-run <<<'{"settings":{"ghost":true}}'
assert_status "plugin settings dry-run" 0 "$STATUS"
assert_dry_pure "plugin settings" "$OUTPUT"
assert_eq "settings dry run creates no lock" "absent" "$([[ -e $LOCK ]] && echo present || echo absent)"
assert_eq "settings dry run leaves shell.json alone" "$BASE" "$(cat "$CFG")"

# Hold the lock, start a writer, and commit a competing edit while it waits:
# the writer must read shell.json only after it gets the lock, so the edit it
# could not have seen survives next to its own.
exec 9<>"$LOCK"
flock -x 9
haseen bar transparent on --no-apply >"$SANDBOX/w-bar.log" 2>&1 &
w_bar=$!
sleep 1
assert_eq "a writer waits for the transaction lock" "$BASE" "$(cat "$CFG")"
jq -c '.plugins["me.widget"].settings.fromOther = true' <<<"$BASE" >"$CFG"
flock -u 9
exec 9>&-
rc_bar=0
wait "$w_bar" || rc_bar=$?
assert_eq "the writer finished once the lock was free" 0 "$rc_bar"
assert_eq "the waiting writer applied its own edit" "true" "$(jq -c .bar.transparent "$CFG")"
assert_eq "the waiting writer kept the edit committed while it waited" "true" \
    "$(jq -c '.plugins["me.widget"].settings.fromOther' "$CFG")"

# Two different writers started together must both land.
haseen bar position bottom --no-apply >"$SANDBOX/w-pos.log" 2>&1 &
w_pos=$!
haseen plugin settings me.widget >"$SANDBOX/w-set.log" 2>&1 <<<'{"settings":{"fromPanel":true}}' &
w_set=$!
rc_pos=0
wait "$w_pos" || rc_pos=$?
rc_set=0
wait "$w_set" || rc_set=$?
assert_eq "concurrent bar writer exits 0" 0 "$rc_pos"
assert_eq "concurrent settings writer exits 0" 0 "$rc_set"
assert_eq "concurrent writers kept the bar edit" '"bottom"' "$(jq -c .bar.position "$CFG")"
assert_eq "concurrent writers kept the settings edit" "true" "$(jq -c '.plugins["me.widget"].settings.fromPanel' "$CFG")"
assert_eq "concurrent writers kept the earlier edits" "true" "$(jq -c .bar.transparent "$CFG")"
assert_eq "no writer dropped the untouched value" "1" "$(jq -c '.plugins["me.widget"].settings.keep' "$CFG")"
assert_eq "no staging file left behind" "" \
    "$(find "$XDG_CONFIG_HOME/haseen" -maxdepth 1 -name 'shell.json.new*' -print -quit)"

# --- shell run / restart / ipc ---------------------------------------------
sandbox shell-cmds
record qs
capture haseen shell run
assert_eq "run execs qs -p HASEEN_PATH/shell" "qs: -p $HASEEN_PATH/shell" "$OUTPUT"

# Processes the shell starts reach haseen's answers to Omarchy's commands
# (omarchy/bin, plan 093), never Omarchy's own (a stub here stands in for an
# installed one). The qs stub is the shell: its child runs the command, and
# it answers the restart's `qs list` with no Omarchy shell.
stub omarchy-restart-shell 'echo "STUB-CALLED: omarchy-restart-shell $*" >&2; exit 97'
stub omarchy-hyprland-monitor-internal-mirror 'echo "STUB-CALLED: omarchy-hyprland-monitor-internal-mirror $*" >&2; exit 97'
stub systemctl '[ "$2" = is-active ] && exit 0; echo "STUB-CALLED: systemctl $*" >&2; exit 97'
stub qs '[ "$1" = list ] && { echo "[]"; exit 0; }; DRY_RUN=true exec omarchy-restart-shell'
capture haseen shell run
assert_status "shell child: omarchy-restart-shell exits 0" 0 "$STATUS"
assert_dry_pure "shell child: omarchy-restart-shell" "$OUTPUT"
assert_contains "shell child: omarchy-restart-shell restarts the haseen unit" "$OUTPUT" \
    "DRYRUN: systemctl --user restart haseen-shell.service"
# Omarchy's off acts only while mirroring is on.
mkdir -p "$XDG_STATE_HOME/haseen/toggles/hypr"
: >"$XDG_STATE_HOME/haseen/toggles/hypr/mirror-display.lua"
stub qs '[ "$1" = list ] && { echo "[]"; exit 0; }; DRY_RUN=true exec omarchy-hyprland-monitor-internal-mirror off'
capture haseen shell run
assert_status "shell child: mirror off exits 0" 0 "$STATUS"
assert_dry_pure "shell child: mirror off" "$OUTPUT"
assert_contains "shell child: mirror off drops haseen's toggle" "$OUTPUT" \
    "DRYRUN: rm -f $XDG_STATE_HOME/haseen/toggles/hypr/mirror-display.lua"
assert_contains "shell child: mirror off reloads Hyprland" "$OUTPUT" "DRYRUN: hyprctl reload"

# The debrand shims (plan 057, now in omarchy/bin, plan 093) hand each
# Omarchy command to its haseen command. A haseen tree whose bin/ holds
# recording stubs stands in for the targets: each prints its name and every
# argument in brackets.
FAKE="$SANDBOX/fake"
mkdir -p "$FAKE/bin" "$FAKE/share/haseen/shell"
ln -s "$HASEEN_PATH/lib" "$FAKE/share/haseen/lib"
ln -s "$HASEEN_PATH/shell/Compat" "$FAKE/share/haseen/shell/Compat"
ln -s "$HASEEN_PATH/omarchy" "$FAKE/share/haseen/omarchy"
: >"$FAKE/share/haseen/shell/shell.qml"
for t in haseen-update haseen-config-terminal haseen-menu haseen-powerprofile-list haseen-powerprofile-set \
    haseen-capture-screenrecord haseen-notification-send haseen-battery-status; do
    printf '#!/bin/sh\nprintf %%s "${0##*/}"; for a in "$@"; do printf " [%%s]" "$a"; done; echo\n' >"$FAKE/bin/$t"
    chmod +x "$FAKE/bin/$t"
done
ln -s "$REPO/bin/haseen-toggle-idle" "$FAKE/bin/haseen-toggle-idle"
for c in omarchy-update omarchy-launch-floating-terminal-with-presentation omarchy-menu omarchy-toggle-idle \
    omarchy-powerprofiles-list omarchy-powerprofiles-set omarchy-capture-screenrecording omarchy-notification-send \
    omarchy-battery-status; do
    stub "$c" "echo \"STUB-CALLED: $c \$*\" >&2; exit 97"
done
# shell_child LABEL EXPECTED CMD — the shell's child runs CMD (sh syntax); its
# output must be EXPECTED and no installed Omarchy command may run.
shell_child() {
    stub qs "$3"
    capture env HASEEN_PATH="$FAKE/share/haseen" "$REPO/bin/haseen-shell-run"
    assert_status "shell child: $1 exits 0" 0 "$STATUS"
    assert_dry_pure "shell child: $1" "$OUTPUT"
    assert_eq "shell child: $1" "$2" "$OUTPUT"
}
shell_child "update is haseen update" "haseen-update [-y]" 'exec omarchy-update -y'
shell_child "presentation terminal is haseen's floating terminal" \
    "haseen-config-terminal [--] [bash] [-c] [omarchy-update --all]" \
    'exec omarchy-launch-floating-terminal-with-presentation omarchy-update --all'
shell_child "menu route" "haseen-menu [setup.plugin]" 'exec omarchy-menu toggle setup.plugin'
shell_child "menu root" "haseen-menu" 'exec omarchy-menu'
shell_child "power profiles list" "haseen-powerprofile-list [--active-state]" 'exec omarchy-powerprofiles-list --active-state'
shell_child "power profile set" "haseen-powerprofile-set [battery] [power-saver]" \
    'exec omarchy-powerprofiles-set battery power-saver'
shell_child "battery status (plan 060)" "haseen-battery-status [--shell]" 'exec omarchy-battery-status --shell'
shell_child "recording stop" "haseen-capture-screenrecord [--stop]" 'exec omarchy-capture-screenrecording --stop-recording'
shell_child "recording flags" "haseen-capture-screenrecord [--fullscreen] [--desktop-audio] [--microphone] [--webcam]" \
    'exec omarchy-capture-screenrecording --fullscreen --with-desktop-audio --with-microphone-audio --with-webcam --webcam-size=large'
shell_child "notification: haseen's sender, Omarchy's low default, no glyph" \
    "haseen-notification-send [-u] [low] [--app-name] [Nearby] [-u] [normal] [Incoming] [-50% off]" \
    'exec omarchy-notification-send --app-name Nearby -g X -u normal Incoming "-50% off"'
shell_child "notification: image is the icon, --exec kept" \
    "haseen-notification-send [-u] [low] [-i] [/p.png] [-t] [8000] [Copied] [--exec] [xdg-open] [/p.png]" \
    'exec omarchy-notification-send --image=/p.png Copied -t 8000 --exec xdg-open /p.png'
# Stay awake is haseen's idle switch, in Omarchy's words.
shell_child "stay awake" "disabled" 'exec omarchy-toggle-idle stay-awake'
assert_eq "stay awake turns haseen's idle off" "off" "$(haseen toggle idle status)"
shell_child "stay-awake status" '{"enabled":true,"class":"enabled","tooltip":"Allow Idle Lock & Screensaver"}' \
    'exec omarchy-toggle-idle status'
shell_child "allow idle" "enabled" 'exec omarchy-toggle-idle allow-idle'
assert_eq "allow idle turns haseen's idle on" "on" "$(haseen toggle idle status)"
record qs
stub systemctl 'echo "STUB-CALLED: systemctl $*" >&2; exit 97'

capture haseen shell ipc panel toggle me.x
assert_eq "ipc goes to qs by default" "qs: -p $HASEEN_PATH/shell ipc call panel toggle me.x" "$OUTPUT"
capture haseen shell ipc shell
assert_status "ipc needs target and function" 2 "$STATUS"

mkdir -p "$XDG_STATE_HOME/haseen"
echo haseen >"$XDG_STATE_HOME/haseen/active-shell"
capture haseen shell ipc launcher toggle
assert_eq "active-shell=haseen uses qs" "qs: -p $HASEEN_PATH/shell ipc call launcher toggle" "$OUTPUT"

# A HASEEN_PATH whose dms layer ships a stub translator (the real one belongs
# to the dms slice).
HP="$SANDBOX/haseen-path"
mkdir -p "$HP/layers/dms"
ln -s "$HASEEN_PATH/lib" "$HP/lib"
ln -s "$HASEEN_PATH/shell" "$HP/shell"
printf '#!/bin/sh\necho "TRANSLATE: $*"\n' >"$HP/layers/dms/ipc-translate"
chmod +x "$HP/layers/dms/ipc-translate"
echo dms >"$XDG_STATE_HOME/haseen/active-shell"
capture env HASEEN_PATH="$HP" haseen shell ipc panel toggle me.x
assert_eq "active-shell=dms routes to ipc-translate" "TRANSLATE: panel toggle me.x" "$OUTPUT"
assert_not_contains "dms route never calls qs" "$OUTPUT" "qs:"
rm "$HP/layers/dms/ipc-translate"
capture env HASEEN_PATH="$HP" haseen shell ipc lock lock
assert_status "dms active without translator fails" 1 "$STATUS"
assert_contains "missing translator explained" "$OUTPUT" "haseen layer apply dms"
rm "$XDG_STATE_HOME/haseen/active-shell"

sandbox shell-restart
stub systemctl '[ "$2" = is-active ] && exit 0; echo "STUB-CALLED: systemctl $*" >&2; exit 97'
capture haseen shell restart --dry-run
assert_status "restart (unit active) dry-run" 0 "$STATUS"
assert_dry_pure "restart unit" "$OUTPUT"
assert_contains "restart uses the unit" "$OUTPUT" "DRYRUN: systemctl --user restart haseen-shell.service"
assert_not_contains "restart unit does not kill qs" "$OUTPUT" "qs kill"
stub systemctl '[ "$2" = is-active ] && exit 3; echo "STUB-CALLED: systemctl $*" >&2; exit 97'
capture haseen shell restart --dry-run
assert_dry_pure "restart instance" "$OUTPUT"
assert_contains "restart kills the instance for the path" "$OUTPUT" "DRYRUN: qs kill -p $HASEEN_PATH/shell"
assert_contains "restart relaunches detached through shell run" "$OUTPUT" "DRYRUN: $REPO/bin/haseen-shell-run -d"
stub setsid "echo \"setsid: \$*\" >\"$SANDBOX/setsid.log\""
capture haseen shell restart
assert_contains "restart without the unit finishes in its own session" "$(cat "$SANDBOX/setsid.log")" \
    "setsid: -f $REPO/bin/haseen-shell-restart"
capture haseen shell restart extra
assert_status "restart rejects arguments" 2 "$STATUS"
# A password prompt waiting (plan 290): the shell is its polkit agent, and
# dropping it counts as a failed password, so the restart refuses; --force
# restarts anyway.
stub systemctl '[ "$2" = is-active ] && exit 0
[ "$1" = list-units ] && { echo "polkit-agent-helper@9-1-2_3-$(id -u).service loaded active running polkit"; exit 0; }
echo "STUB-CALLED: systemctl $*" >&2; exit 97'
capture haseen shell restart --dry-run
assert_status "restart refuses while a prompt waits" 1 "$STATUS"
assert_contains "and says why" "$OUTPUT" "1 password prompt(s) are waiting"
assert_contains "and how to go on" "$OUTPUT" "haseen shell restart --force"
assert_not_contains "nothing is restarted" "$OUTPUT" "DRYRUN: systemctl --user restart"
capture haseen shell restart --force --dry-run
assert_status "--force restarts anyway" 0 "$STATUS"
assert_contains "through the unit" "$OUTPUT" "DRYRUN: systemctl --user restart haseen-shell.service"

# --- shell layer -----------------------------------------------------------
shell_layer() { # FIXTURE ACTION — runs the layer directly (its requirements have their own tests)
    capture env HASEEN_SYSROOT="$1" DRY_RUN=true bash -c 'source "$HASEEN_PATH/lib/layers.sh"; '"$2"
}
fx_bare="$FIXTURES/cachyos-limine-luks-dualboot"
fx_qs="$FIXTURES/shell-quickshell-installed"

sandbox shell-layer
assert_eq "layer requires desktop, theme and flatpak (Zen, plan 248)" $'desktop\ntheme\nflatpak' "$(bash -c 'source "$HASEEN_PATH/lib/layers.sh"; layer_field shell LAYER_REQUIRES')"
shell_layer "$fx_bare" 'layer_run_apply shell'
assert_status "layer dry-run exit" 0 "$STATUS"
assert_dry_pure "shell layer" "$OUTPUT"
assert_contains "packages planned" "$OUTPUT" "DRYRUN: sudo pacman -S --needed quickshell jq"
assert_contains "shell.json seeded" "$OUTPUT" "DRYRUN: seed $XDG_CONFIG_HOME/haseen/shell.json from $HASEEN_PATH/layers/shell/files/shell.json"
assert_contains "example seeded" "$OUTPUT" "DRYRUN: seed $XDG_CONFIG_HOME/haseen/shell.example.json"
assert_contains "unit enabled" "$OUTPUT" "DRYRUN: systemctl --user enable haseen-shell.service"
assert_contains "lock-before-sleep enabled with it" "$OUTPUT" "DRYRUN: systemctl --user enable haseen-sleep-lock.service"
assert_contains "and the crash watcher" "$OUTPUT" "DRYRUN: systemctl --user enable haseen-crash-watch.service"
assert_contains "and the update notice (plan 183)" "$OUTPUT" "DRYRUN: systemctl --user enable haseen-update-notify.timer"
assert_contains "remembering that haseen turned it on" "$OUTPUT" "DRYRUN: touch $XDG_STATE_HOME/haseen/update-notify-enabled"
assert_contains "Helium with it (plan 073)" "$OUTPUT" "helium-browser-bin"
assert_contains "and Cairn handed to Helium" "$OUTPUT" "DRYRUN: write $XDG_CONFIG_HOME/net.imput.helium/External Extensions/bddeidknhkokohcgdkpgdmlppgfkblig.json:"
assert_contains "Zen from Flathub, into the user installation (plan 248)" "$OUTPUT" "DRYRUN: flatpak install --user flathub app.zen_browser.zen"
assert_eq "layer dry-run wrote nothing" "" "$(find "$HOME" -mindepth 1 -print -quit)"
assert_eq "seeded shell.json is {}" "{}" "$(jq -c . "$HASEEN_PATH/layers/shell/files/shell.json")"
capture jq -e '.bar.right | length > 0' "$HASEEN_PATH/layers/shell/files/shell.example.json"
assert_status "example is plain JSON with a bar" 0 "$STATUS"

shell_layer "$fx_bare" 'layer_run_status shell'
assert_status "status: nothing applied" 1 "$STATUS"

# Applied state: user files present, unit symlinked, packages in the fixture.
mkdir -p "$XDG_CONFIG_HOME/haseen" "$XDG_CONFIG_HOME/systemd/user/graphical-session.target.wants"
echo '{"bar":{"height":30}}' >"$XDG_CONFIG_HOME/haseen/shell.json"
ln -s /usr/lib/systemd/user/haseen-shell.service "$XDG_CONFIG_HOME/systemd/user/graphical-session.target.wants/haseen-shell.service"
shell_layer "$fx_qs" 'layer_run_status shell'
assert_status "status: degraded without the lock-before-sleep unit" 2 "$STATUS"
assert_contains "status says what that costs" "$OUTPUT" "no lock before suspend"
ln -s /usr/lib/systemd/user/haseen-sleep-lock.service "$XDG_CONFIG_HOME/systemd/user/graphical-session.target.wants/haseen-sleep-lock.service"
ln -s /usr/lib/systemd/user/haseen-crash-watch.service "$XDG_CONFIG_HOME/systemd/user/graphical-session.target.wants/haseen-crash-watch.service"
shell_layer "$fx_qs" 'layer_run_status shell'
assert_contains "status names the update notice when it is off" "$OUTPUT" \
    "missing: haseen-update-notify.timer not enabled (no notice when updates are waiting)"
# Turned off after haseen enabled it: the user's choice, kept.
mkdir -p "$XDG_STATE_HOME/haseen"
: >"$XDG_STATE_HOME/haseen/update-notify-enabled"
shell_layer "$fx_qs" 'layer_run_status shell'
assert_contains "status calls a notice turned off a choice" "$OUTPUT" "ok: haseen-update-notify.timer off (your choice"
shell_layer "$fx_qs" 'layer_run_apply shell --dry-run'
assert_not_contains "and a re-apply does not turn it on again" "$OUTPUT" "enable haseen-update-notify.timer"
assert_contains "it says it stays off" "$OUTPUT" "haseen-update-notify.timer stays off (your choice)"
rm -f "$XDG_STATE_HOME/haseen/update-notify-enabled"
mkdir -p "$XDG_CONFIG_HOME/systemd/user/timers.target.wants"
ln -s /usr/lib/systemd/user/haseen-update-notify.timer "$XDG_CONFIG_HOME/systemd/user/timers.target.wants/haseen-update-notify.timer"
shell_layer "$fx_bare" 'layer_run_status shell'
assert_status "status: degraded without packages" 2 "$STATUS"
assert_contains "status names the missing package" "$OUTPUT" "missing: package quickshell"
printf '[Default Applications]\nx-scheme-handler/dms=haseen-dms-url.desktop;\n' >"$XDG_CONFIG_HOME/mimeapps.list"
shell_layer "$fx_qs" 'layer_run_status shell'
assert_status "status: degraded without Cairn" 2 "$STATUS"
assert_contains "status names Cairn" "$OUTPUT" "missing: Cairn is not set up for Helium (haseen setup cairn)"
mkdir -p "$XDG_CONFIG_HOME/net.imput.helium/External Extensions" "$XDG_DATA_HOME/haseen/extensions/cairn/0.1.1"
: >"$XDG_DATA_HOME/haseen/extensions/cairn/0.1.1/cairn-0.1.1.crx"
echo '{"external_crx":"x","external_version":"0.1.1"}' >"$XDG_CONFIG_HOME/net.imput.helium/External Extensions/bddeidknhkokohcgdkpgdmlppgfkblig.json"
shell_layer "$fx_qs" 'layer_run_status shell'
assert_status "status: degraded without Zen" 2 "$STATUS"
assert_contains "status names Zen" "$OUTPUT" "missing: Zen (app.zen_browser.zen from Flathub; haseen install app zen)"
mkdir -p "$XDG_DATA_HOME/flatpak/app/app.zen_browser.zen"
shell_layer "$fx_qs" 'layer_run_status shell'
assert_status "status: applied" 0 "$STATUS"
shell_layer "$fx_qs" 'layer_run_apply shell'
assert_contains "re-apply leaves Zen as it is" "$OUTPUT" "Zen is already installed"
assert_not_contains "and installs it from nowhere" "$OUTPUT" "flatpak install"
assert_dry_pure "re-apply" "$OUTPUT"
assert_not_contains "re-apply never reseeds shell.json" "$OUTPUT" "seed $XDG_CONFIG_HOME/haseen/shell.json "
assert_not_contains "re-apply does not re-enable" "$OUTPUT" "systemctl --user enable"
assert_contains "re-apply reports enabled" "$OUTPUT" "already enabled"
assert_contains "an update notice already on is remembered as haseen's" "$OUTPUT" \
    "DRYRUN: touch $XDG_STATE_HOME/haseen/update-notify-enabled"
assert_eq "user shell.json kept" '{"bar":{"height":30}}' "$(cat "$XDG_CONFIG_HOME/haseen/shell.json")"
