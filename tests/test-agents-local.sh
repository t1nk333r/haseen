# shellcheck shell=bash
# haseen:covers bin/haseen-agent-{local,add,default,start,make,list} share/haseen/lib/agents.sh
# haseen:covers share/haseen/omarchy/bin/omarchy-models* share/haseen/omarchy/bin/omarchy-agent
# haseen:covers share/haseen/omarchy/bin/omarchy-agent-make bin/haseen-setup-default
# haseen:covers share/haseen/shell/plugins/haseen.agents/** plans/206-omarchy46-local-models.md
# Run through tests/run.sh: it sources tests/lib.sh, whose sandbox moves HOME
# off the live machine. Run directly, the fixtures land in the real ~/.config.
[[ -v TESTS_RUN ]] || { echo "run it as: tests/run.sh ${BASH_SOURCE[0]}" >&2; return 2 2>/dev/null || exit 2; }
# Plan 206: Omarchy 4.6's local models in the agents panel. The engine's
# status.json and list.json read against fixtures, the lines and their states
# (active, activating, inactive, failed, downloading), the star's pin, "Use a
# local model" with and without the engine, the setup's dry runs (the engine,
# Podman and crun through haseen's package order), the model buttons through
# omarchy-models, omarchy-agent --local-model and the panel in the real engine.

AGENT_CMDS=" claude codex grok gemini muse cursor-agent copilot opencode agy kimi pi omp crush ori hermes openclaw omarchy-local-ai "

# local_sandbox NAME — a sandbox whose PATH sees no agent CLI and no engine
# of this machine's, a fixture sysroot (no packages, an [omarchy] repo that
# carries nothing yet, 32 GiB free) and the engine's state directory.
local_sandbox() {
    sandbox "$1"
    local tools="$SANDBOX/tools" f
    mkdir -p "$tools" "$SANDBOX/fake"
    ln -s /usr/bin/* "$tools/"
    for f in $AGENT_CMDS; do
        rm -f "$tools/$f"
    done
    export PATH="$SANDBOX/stubs:$SANDBOX/fake:$REPO/bin:$tools"
    STATE="$HOME/.local/state/haseen"
    ENGINE_STATE="$HOME/.local/state/omarchy/agent-local"
    mkdir -p "$ENGINE_STATE"
    stub systemctl 'exit 0'
    ROOT="$SANDBOX/sysroot"
    mkdir -p "$ROOT/etc" "$ROOT/var/lib/pacman/sync" "$ROOT/var/lib/pacman/local" "$ROOT/proc" "$ROOT/sys/bus/pci/devices"
    printf '[options]\n[core]\n[extra]\n[omarchy]\n' >"$ROOT/etc/pacman.conf"
    printf 'podman\ncrun\nnvidia-container-toolkit\n' >"$ROOT/var/lib/pacman/sync/extra.pkgs"
    : >"$ROOT/var/lib/pacman/sync/omarchy.pkgs"
    printf 'MemTotal:       65000000 kB\nMemAvailable:   33554432 kB\n' >"$ROOT/proc/meminfo"
    export HASEEN_SYSROOT="$ROOT"
    CALLS="$SANDBOX/calls"
    : >"$CALLS"
}

# fake_engine — an installed omarchy-local-ai that logs each call and answers
# status, overlay and logs from the fixture.
fake_engine() {
    cat >"$SANDBOX/fake/omarchy-local-ai" <<EOF
#!/bin/sh
echo "omarchy-local-ai \$*" >>"$CALLS"
case "\$1" in
status) cat "$ENGINE_STATE/status.json" ;;
overlay) printf '%s\n' /usr/share/omarchy-local-ai/pi-extension.ts omarchy-local "\${3:-last}" ;;
logs) echo "the server ran out of GPU memory" ;;
esac
exit 0
EOF
    chmod +x "$SANDBOX/fake/omarchy-local-ai"
}

fake_agent() {
    local n
    for n in "$@"; do
        printf '#!/bin/sh\necho "%s ran: $*"\n' "$n" >"$SANDBOX/fake/$n"
        chmod +x "$SANDBOX/fake/$n"
    done
}

installed() { # PKG... — the fixture's pacman database has them
    local p
    for p in "$@"; do mkdir -p "$ROOT/var/lib/pacman/local/$p-1.0-1"; done
}

# The screenshot's lines: Qwen running, Nemotron downloading, an older Qwen
# that stopped on an error, GLM loading, a stopped one, and an image model,
# which gets no line. Made-up recipes, as Omarchy's catalogue names them.
write_status() {
    cat >"$ENGINE_STATE/status.json" <<'EOF'
{"models": {
  "qwen3.8-27b": {"recipe": "qwen3.8-27b", "name": "Qwen3.8 27B", "vendor": "qwen", "kind": "text",
    "unit": "active", "sub_state": "running", "decode_tok_s": 24.2, "ctx": 262144, "fits": true,
    "update": {"weights": true, "download_bytes": 1000}},
  "nemotron-3.5-bolt": {"recipe": "nemotron-3.5-bolt", "name": "Nemotron 3.5 Bolt", "vendor": "nvidia", "kind": "text",
    "unit": "installing", "install": {"phase": "downloading", "done_bytes": 40, "total_bytes": 100, "rate_bytes_s": 112000000}},
  "qwen3.6-35b": {"recipe": "qwen3.6-35b", "name": "Qwen3.6 35B A3B", "vendor": "qwen", "kind": "text",
    "unit": "failed", "error": "Stopped unexpectedly: the server ran out of GPU memory", "fits": true},
  "glm-5.3-flash": {"recipe": "glm-5.3-flash", "name": "GLM 5.3 Flash", "vendor": "zai", "kind": "text",
    "unit": "activating", "sub_state": "start", "expected_load_seconds": 40},
  "gemma-4-12b": {"recipe": "gemma-4-12b", "name": "Gemma 4 12B", "kind": "text", "unit": "inactive", "fits": true},
  "flux-2": {"recipe": "flux-2", "name": "Flux 2", "kind": "image", "unit": "inactive"}},
 "last": "glm-5.3-flash", "ram_total_gib": 62}
EOF
}

write_list() {
    cat >"$ENGINE_STATE/list.json" <<'EOF'
[{"id": "qwen3.8-27b", "name": "Qwen3.8 27B", "kind": "text", "available": true, "installed": true,
  "memory_gib": 42, "context": 262144, "decode_tok_s": 24},
 {"id": "inkling-2-mini", "name": "Inkling 2 Mini", "kind": "text", "available": true, "installed": false,
  "memory_gib": 12.4, "context": 65536, "decode_tok_s": 60},
 {"id": "qwen3.8-flash-next", "name": "Qwen3.8 Flash Next", "vendor": "qwen", "kind": "text", "available": true,
  "installed": false, "best": true, "memory_gib": 20, "context": 131072, "decode_tok_s": 81.6},
 {"id": "kimi-k3-full", "name": "Kimi K3", "kind": "text", "available": true, "installed": false, "memory_gib": 400},
 {"id": "too-big", "name": "Too Big", "kind": "text", "available": false, "memory_gib": 900},
 {"id": "flowtune-1", "name": "Flowtune", "kind": "music", "available": true}]
EOF
}

keys() { jq -r '[.[].key] | join(" ")' <<<"$1"; }

# --- status.json and the lines ----------------------------------------------------------
local_sandbox local-lines
assert_eq "no engine state: no local line, no error" "[]" "$(haseen agent list --json)"
assert_eq "and the status reads as no model" '{"models":{}}' "$(haseen agent local --json)"
capture haseen agent local
assert_contains "the text list says how to add one" "$OUTPUT" "haseen agent add --list"

write_status
write_list
json="$(haseen agent list --json)"
assert_eq "a line per coding model set up, in any state; the image model gets none" \
    "local:gemma-4-12b local:glm-5.3-flash local:nemotron-3.5-bolt local:qwen3.6-35b local:qwen3.8-27b" "$(keys "$json")"
assert_eq "each a local line on the local model's id" "local local" \
    "$(jq -r '[.[] | select(.key == "local:qwen3.8-27b") | .kind, .id] | join(" ")' <<<"$json")"
assert_eq "memory, speed and context as Omarchy's line shows them" "42 GiB memory · 24 tok/s · 256K context" \
    "$(jq -r '.[] | select(.key == "local:qwen3.8-27b") | .detail' <<<"$json")"
assert_eq "the maker comes from the engine" "nvidia" "$(jq -r '.[] | select(.recipe == "nemotron-3.5-bolt") | .vendor' <<<"$json")"
assert_eq "no default yet: no star" "0" "$(jq '[.[] | select(.default)] | length' <<<"$json")"
fake_agent claude
assert_eq "the local lines follow the catalogue's agents" "claude local:gemma-4-12b" \
    "$(jq -r '.[0:2] | map(.key) | join(" ")' <<<"$(haseen agent list --json)")"
haseen agent order local:qwen3.8-27b claude >/dev/null
assert_eq "and the saved order places them like any line" "local:qwen3.8-27b claude local:gemma-4-12b" \
    "$(jq -r '.[0:3] | map(.key) | join(" ")' <<<"$(haseen agent list --json)")"
capture haseen agent local
assert_contains "the text list names each model and its state" "$OUTPUT" "qwen3.6-35b"
assert_contains "with its error" "$OUTPUT" "failed (Stopped unexpectedly"

# A rewrite can leave the file half written; Models.qml keeps the last good
# copy, and the CLI reads such a file as no model rather than guessing.
cp "$ENGINE_STATE/status.json" "$SANDBOX/good.json"
bad=""
for raw in '{' 'null' '[]' '{}' '{"models":[]}' '{"models":{"a":{"recipe":false,"unit":"active"}}}' \
    '{"models":{"a":{"recipe":"a","unit":"rebooting"}}}' '{"models":{"a":{"recipe":"b","unit":"active"}}}'; do
    printf '%s' "$raw" >"$ENGINE_STATE/status.json"
    [[ $(haseen agent local --json) == '{"models":{}}' ]] || bad+="$raw "
done
assert_eq "a status.json that is not whole is no model" "" "$bad"
printf '{"models":{"Bad Recipe":{"recipe":"Bad Recipe","unit":"active","kind":"text"},"ok-1":{"recipe":"ok-1","unit":"inactive"}}}' \
    >"$ENGINE_STATE/status.json"
assert_eq "a recipe that may not go on a command line gets no line; no kind means text" "local:ok-1" \
    "$(jq -r '[.[] | select(.kind == "local") | .key] | join(" ")' <<<"$(haseen agent list --json)")"
cp "$SANDBOX/good.json" "$ENGINE_STATE/status.json"

# One badly typed number in the engine's files loses that fact, never the
# lines: a string speed or context, a number for a name, a string memory.
jq '.models."qwen3.8-27b" |= (.decode_tok_s = "fast" | .ctx = "262144" | .name = 7)' "$SANDBOX/good.json" >"$ENGINE_STATE/status.json"
cp "$ENGINE_STATE/list.json" "$SANDBOX/list.json"
jq '(.[] | select(.id == "qwen3.8-27b") | .memory_gib) = "42"' "$SANDBOX/list.json" >"$ENGINE_STATE/list.json"
capture haseen agent list --json
assert_status "badly typed numbers still list" 0 "$STATUS"
assert_eq "every line is there, the catalogue's too" "local:qwen3.8-27b claude local:gemma-4-12b" \
    "$(jq -r '.[0:3] | map(.key) | join(" ")' <<<"$OUTPUT")"
assert_eq "the line keeps the facts that are numbers, from the listing" "24 tok/s · 256K context" \
    "$(jq -r '.[] | select(.key == "local:qwen3.8-27b") | .detail' <<<"$OUTPUT")"
assert_eq "a name that is not text falls back to the recipe" "qwen3.8-27b" \
    "$(jq -r '.[] | select(.key == "local:qwen3.8-27b") | .name' <<<"$OUTPUT")"
jq '.models."qwen3.8-27b".decode_tok_s = 1e999 | .last = {"x": 1}' "$SANDBOX/good.json" >"$ENGINE_STATE/status.json"
jq '(.[] | select(.id == "qwen3.8-27b")) |= (.decode_tok_s = -3 | .context = [1])' "$SANDBOX/list.json" >"$ENGINE_STATE/list.json"
capture haseen agent list --json
assert_eq "an infinite speed, a negative one and a list for a context are no facts; the engine's context stays" \
    "42 GiB memory · 256K context" \
    "$(jq -r '.[] | select(.key == "local:qwen3.8-27b") | .detail' <<<"$OUTPUT")"
cp "$SANDBOX/good.json" "$ENGINE_STATE/status.json"
cp "$SANDBOX/list.json" "$ENGINE_STATE/list.json"

# --- the star: local models as the default ----------------------------------------------------
capture haseen agent default --dry-run local:qwen3.8-27b
assert_contains "a dry star prints the pin" "$OUTPUT" "DRYRUN: write $STATE/agents/local-model"
assert_contains "and the default's write" "$OUTPUT" "DRYRUN: write $HOME/.config/uwsm/env.d/60-haseen-defaults"
assert_dry_pure "agent default local" "$OUTPUT"
assert_eq "and writes no pin" "no" "$([[ -e $STATE/agents/local-model ]] && echo yes || echo no)"
capture haseen agent default local:qwen3.8-27b
assert_status "starring a local model makes local models the default" 0 "$STATUS"
assert_not_contains "local is no missing CLI" "$OUTPUT" "not installed"
assert_contains "where haseen setup default keeps it" "$(cat "$HOME/.config/uwsm/env.d/60-haseen-defaults")" "export HASEEN_AGENT=local"
assert_eq "and pins that model" "qwen3.8-27b" "$(cat "$STATE/agents/local-model")"
assert_eq "the star is on it alone" "local:qwen3.8-27b" \
    "$(jq -r '[.[] | select(.default) | .key] | join(" ")' <<<"$(haseen agent list --json)")"
capture haseen agent default local
assert_status "local alone drops the pin" 0 "$STATUS"
assert_eq "no pin left" "no" "$([[ -e $STATE/agents/local-model ]] && echo yes || echo no)"
assert_eq "then the default opens the model started last" "local:glm-5.3-flash" \
    "$(jq -r '[.[] | select(.default) | .key] | join(" ")' <<<"$(haseen agent list --json)")"
capture haseen agent default local:kimi-k3-full
assert_status "a model that is not set up here cannot be pinned" 1 "$STATUS"
capture haseen agent default "local:../x"
assert_status "nor a key that is not a recipe" 1 "$STATUS"
haseen agent default local:gemma-4-12b >/dev/null
jq '.models |= del(."gemma-4-12b")' "$SANDBOX/good.json" >"$ENGINE_STATE/status.json"
assert_eq "a pinned model removed since hands the star to the one started last" "local:glm-5.3-flash" \
    "$(jq -r '[.[] | select(.default) | .key] | join(" ")' <<<"$(haseen agent list --json)")"
cp "$SANDBOX/good.json" "$ENGINE_STATE/status.json"

# --- "Use a local model" ----------------------------------------------------------------------
local_sandbox local-offers
offers() { haseen agent add --list --json | jq -c '[.[] | select(.section == "local")]'; }
assert_eq "no engine and no binary repo carries it: one line that says why" "local none" \
    "$(jq -r '.[] | "\(.id) \(.source)"' <<<"$(offers)")"
assert_contains "why" "$(jq -r '.[0].reason' <<<"$(offers)")" "haseen builds no engine from the AUR"
echo omarchy-local-ai >"$ROOT/var/lib/pacman/sync/omarchy.pkgs"
assert_eq "[omarchy] carries it: the best model for this computer, from there" "local:best omarchy" \
    "$(jq -r '.[] | "\(.id) \(.source)"' <<<"$(offers)")"
fake_engine
assert_eq "an engine that has not listed yet still offers the best model" "local:best installed" \
    "$(jq -r '.[] | "\(.id) \(.source)"' <<<"$(offers)")"
write_status
write_list
json="$(offers)"
assert_eq "the recommended first, then what fits and is not set up; never one unavailable here or not for coding" \
    "local:qwen3.8-flash-next local:inkling-2-mini local:kimi-k3-full" "$(jq -r 'map(.id) | join(" ")' <<<"$json")"
assert_eq "the recommended one is marked" "true false false" "$(jq -r 'map(.best | tostring) | join(" ")' <<<"$json")"
assert_eq "with its facts" "20 GiB memory · 82 tok/s · 128K context" "$(jq -r '.[0].detail' <<<"$json")"
assert_eq "one the memory free now cannot start says what it needs and what is free" '{"needs":400,"free":32}' \
    "$(jq -c '.[] | select(.id == "local:kimi-k3-full") | .short' <<<"$json")"
assert_eq "one that fits is no shortfall" "null" "$(jq -c '.[0].short' <<<"$json")"
# One badly typed number in list.json loses that fact, never the picker:
# not the local block, and not the subscriptions and pay as you go above it.
fake_agent claude
cp "$ENGINE_STATE/list.json" "$SANDBOX/list.json"
jq '(.[] | select(.id == "qwen3.8-flash-next") | .memory_gib) = "20"
    | (.[] | select(.id == "inkling-2-mini")) |= (.decode_tok_s = "fast" | .context = {"k": 1} | .vendor = 3)
    | (.[] | select(.id == "kimi-k3-full") | .memory_gib) = 1e999' "$SANDBOX/list.json" >"$ENGINE_STATE/list.json"
capture haseen agent add --list --json
assert_status "a list.json with a string for a number still lists" 0 "$STATUS"
assert_eq "the subscriptions stay" "claude" "$(jq -r '[.[] | select(.section == "subscription") | .id] | join(" ")' <<<"$OUTPUT")"
assert_eq "and every local offer" "local:qwen3.8-flash-next local:inkling-2-mini local:kimi-k3-full" \
    "$(jq -r '[.[] | select(.section == "local") | .id] | join(" ")' <<<"$OUTPUT")"
assert_eq "each keeps the facts that are numbers" "82 tok/s · 128K context|12 GiB memory|" \
    "$(jq -r '[.[] | select(.section == "local") | .detail] | join("|")' <<<"$OUTPUT")"
assert_eq "a memory that is no number is no shortfall, and a maker that is no name is local" "null null local" \
    "$(jq -r '[.[] | select(.section == "local")] | "\(.[0].short) \(.[2].short) \(.[1].vendor)"' <<<"$OUTPUT")"
cp "$SANDBOX/list.json" "$ENGINE_STATE/list.json"
printf '[]' >"$ENGINE_STATE/list.json"
assert_eq "a listing with nothing left to offer offers nothing" "[]" "$(offers)"

# --- setting a model up ---------------------------------------------------------------------------
local_sandbox local-add
capture haseen agent add local:qwen3.8-flash-next --dry-run
assert_status "no binary repo carries the engine: refused" 1 "$STATUS"
assert_contains "and never built from the AUR" "$OUTPUT" "haseen builds no engine from the AUR"
assert_not_contains "no AUR helper was asked" "$OUTPUT" "paru"
echo omarchy-local-ai >"$ROOT/var/lib/pacman/sync/omarchy.pkgs"
capture haseen agent add local:qwen3.8-flash-next --dry-run
assert_status "a dry setup plans" 0 "$STATUS"
assert_contains "the engine from [omarchy]" "$OUTPUT" "DRYRUN: sudo pacman -S --needed omarchy/omarchy-local-ai"
assert_contains "Podman and crun from the official repos" "$OUTPUT" "DRYRUN: sudo pacman -S --needed podman crun"
assert_not_contains "no NVIDIA toolkit without an NVIDIA GPU" "$OUTPUT" "nvidia-container-toolkit"
assert_contains "then the setup, in the background" "$OUTPUT" "DRYRUN: omarchy-local-ai use --detach qwen3.8-flash-next"
assert_contains "and local models become the default, none being set" "$OUTPUT" "HASEEN_AGENT=local"
assert_dry_pure "agent add local" "$OUTPUT"
assert_eq "a dry setup writes nothing" "" "$(find "$HOME" -type f -newer "$ROOT/etc/pacman.conf" | grep -v '/run/' || true)"
mkdir -p "$ROOT/sys/bus/pci/devices/0000:01:00.0"
printf '0x10de\n' >"$ROOT/sys/bus/pci/devices/0000:01:00.0/vendor"
printf '0x030000\n' >"$ROOT/sys/bus/pci/devices/0000:01:00.0/class"
capture haseen agent add local:qwen3.8-flash-next --dry-run
assert_contains "an NVIDIA GPU adds the container toolkit" "$OUTPUT" "DRYRUN: sudo pacman -S --needed podman crun nvidia-container-toolkit"
printf 'python\nsystemd\nomarchy\n' >"$ROOT/var/lib/pacman/sync/omarchy-local-ai.deps"
capture haseen agent add local:qwen3.8-flash-next --dry-run --yes
assert_status "an engine that would bring omarchy in is refused under --yes" 1 "$STATUS"
assert_not_contains "and nothing is set up" "$OUTPUT" "use --detach"
rm "$ROOT/var/lib/pacman/sync/omarchy-local-ai.deps"
capture haseen agent add "local:Bad Recipe" --dry-run
assert_status "a recipe that may not go on a command line is refused" 1 "$STATUS"

# --yes answers haseen's questions and is never the engine's verb: a setup
# under it installs the missing packages without asking, then hands the
# model to the engine (in a terminal, where pkg_install's sudo can ask).
fake_engine
stub sudo "echo \"sudo \$*\" >>'$CALLS'; exit 0"
capture env SHELL=/bin/bash script -qec "haseen agent add local:qwen3.8-flash-next --yes" /dev/null </dev/null
assert_status "a setup under --yes runs" 0 "$STATUS"
assert_contains "Podman, crun and the toolkit are installed without asking" "$(cat "$CALLS")" \
    "sudo pacman -S --needed --noconfirm podman crun nvidia-container-toolkit"
assert_contains "then the engine sets the model up" "$(cat "$CALLS")" "omarchy-local-ai use --detach qwen3.8-flash-next"
assert_not_contains "and --yes never reaches the engine" "$(cat "$CALLS")" "omarchy-local-ai --yes"
: >"$CALLS"
capture "$HASEEN_PATH/omarchy/bin/omarchy-models" -y --dry-run use --detach qwen3.8-flash-next
assert_contains "omarchy-models takes -y as haseen's too" "$OUTPUT" "DRYRUN: sudo pacman -S --needed --noconfirm podman crun"
assert_contains "and leaves it off the engine's call" "$OUTPUT" "DRYRUN: omarchy-local-ai use --detach qwen3.8-flash-next"
stub sudo 'echo "STUB-CALLED: sudo $*" >&2; exit 97'
: >"$CALLS"

# With the engine installed and Podman and crun present, the setup runs.
fake_engine
installed podman crun nvidia-container-toolkit
fake_agent pi
haseen agent default pi >/dev/null 2>&1
write_list
capture haseen agent add local
assert_status "local alone sets up the best model" 0 "$STATUS"
assert_eq "the recommended one, handed to the background" "omarchy-local-ai use --detach qwen3.8-flash-next" "$(cat "$CALLS")"
assert_contains "and says where to follow it" "$OUTPUT" "the agents panel shows how far it is"
assert_eq "an existing default stays" "pi" "$(haseen agent default)"
: >"$CALLS"
rm "$ENGINE_STATE/list.json"
capture haseen agent add local
assert_contains "a fresh engine lists first" "$(cat "$CALLS")" "omarchy-local-ai refresh --quiet"
assert_status "and with nothing recommended it says so" 1 "$STATUS"
assert_contains "naming the listing" "$OUTPUT" "omarchy-models list"

# --- omarchy-models, haseen's answer ----------------------------------------------------------------
local_sandbox local-models
OMA="$HASEEN_PATH/omarchy/bin"
capture "$OMA/omarchy-models" status
assert_status "no engine: refused" 1 "$STATUS"
assert_contains "naming the haseen way" "$OUTPUT" "haseen agent add local"
capture "$OMA/omarchy-models" --help
assert_status "--help" 0 "$STATUS"
assert_contains "--help names the engine" "$OUTPUT" "omarchy-local-ai"
fake_engine
write_status
capture "$OMA/omarchy-models" --dry-run status --json
assert_contains "what only reads runs, even dry" "$(cat "$CALLS")" "omarchy-local-ai status --json"
: >"$CALLS"
capture "$OMA/omarchy-models" --dry-run stop qwen3.8-27b
assert_eq "a dry change prints the engine call" "DRYRUN: omarchy-local-ai stop qwen3.8-27b" "$OUTPUT"
assert_eq "and runs nothing" "" "$(cat "$CALLS")"
for verb in status network; do
    capture "$OMA/omarchy-models" --dry-run "$verb" --write
    assert_eq "a dry $verb --write, which rewrites the engine's file, prints the call" "DRYRUN: omarchy-local-ai $verb --write" "$OUTPUT"
done
assert_eq "and runs nothing either" "" "$(cat "$CALLS")"
capture "$OMA/omarchy-models" status --write
assert_eq "without --dry-run it reaches the engine" "omarchy-local-ai status --write" "$(cat "$CALLS")"
: >"$CALLS"
capture "$OMA/omarchy-models" use --detach qwen3.8-flash-next </dev/null
assert_status "a setup with no terminal and Podman missing is refused" 1 "$STATUS"
assert_contains "saying where it can ask for the password" "$OUTPUT" "needs a terminal"
assert_eq "and the engine is not run" "" "$(cat "$CALLS")"
installed podman crun
capture "$OMA/omarchy-models" use --detach qwen3.8-flash-next </dev/null
assert_status "with them it hands the setup to the engine" 0 "$STATUS"
assert_eq "as Omarchy's does" "omarchy-local-ai use --detach qwen3.8-flash-next" "$(cat "$CALLS")"
: >"$CALLS"
stub systemctl 'exit 3'
capture "$OMA/omarchy-models" share qwen3.8-27b
assert_status "sharing without the SSH server is refused" 1 "$STATUS"
assert_contains "naming how to set it up" "$OUTPUT" "haseen setup sshd"
capture "$OMA/omarchy-models" share qwen3.8-27b --off
assert_eq "stopping a share never asks for it" "omarchy-local-ai share qwen3.8-27b --off" "$(cat "$CALLS")"
stub systemctl 'exit 0'
: >"$CALLS"
capture "$OMA/omarchy-models" remove qwen3.8-27b
assert_eq "no launcher is written after a removal" "omarchy-local-ai remove qwen3.8-27b" "$(cat "$CALLS")"
assert_eq "and no launcher exists" "" "$(find "$HOME" -name '*.desktop')"

# --- the buttons: haseen agent local ------------------------------------------------------------------
: >"$CALLS"
for verb in start stop; do
    capture haseen agent local "$verb" qwen3.8-27b
    assert_status "$verb answers" 0 "$STATUS"
done
capture haseen agent local update qwen3.8-27b
assert_eq "play, pause and update go through omarchy-models; update in the background" \
    "$(printf 'omarchy-local-ai start qwen3.8-27b\nomarchy-local-ai stop qwen3.8-27b\nomarchy-local-ai update --detach qwen3.8-27b')" "$(cat "$CALLS")"
: >"$CALLS"
capture haseen agent local start qwen3.8-27b --dry-run
assert_eq "a dry button prints the call" "DRYRUN: omarchy-local-ai start qwen3.8-27b" "$OUTPUT"
capture haseen agent local remove qwen3.8-27b <<<"n"
assert_status "remove asks first; no keeps it" 1 "$STATUS"
assert_eq "nothing removed" "" "$(cat "$CALLS")"
capture haseen agent local remove qwen3.8-27b --yes
assert_eq "--yes removes it" "omarchy-local-ai remove qwen3.8-27b" "$(cat "$CALLS")"
: >"$CALLS"
capture haseen agent local logs qwen3.6-35b
assert_contains "logs shows them" "$OUTPUT" "the server ran out of GPU memory"
assert_eq "then forgets the failure" "$(printf 'omarchy-local-ai logs qwen3.6-35b\nomarchy-local-ai dismiss qwen3.6-35b')" "$(cat "$CALLS")"
capture haseen agent local start kimi-k3-full
assert_status "a model not set up here is refused" 1 "$STATUS"
capture haseen agent local start "../x"
assert_status "so is a key that is not a recipe" 1 "$STATUS"
capture haseen agent local reboot qwen3.8-27b
assert_status "an unknown button is a usage error" 2 "$STATUS"

# --- warming a model up --------------------------------------------------------------------------------
: >"$CALLS"
capture "$OMA/omarchy-models-warmup" qwen3.8-27b
assert_status "a running model is up already" 0 "$STATUS"
assert_not_contains "and is not started again" "$(cat "$CALLS")" "start"
capture "$OMA/omarchy-models-warmup" gemma-4-12b --dry-run
assert_eq "a dry warmup of a stopped model prints its start" "DRYRUN: $OMA/omarchy-models start gemma-4-12b" "$OUTPUT"
capture "$OMA/omarchy-models-warmup" gemma-4-12b
assert_status "a stopped model starts" 0 "$STATUS"
assert_contains "through omarchy-models" "$(cat "$CALLS")" "omarchy-local-ai start gemma-4-12b"
capture "$OMA/omarchy-models-warmup" kimi-k3-full
assert_status "a model not set up says so" 1 "$STATUS"
assert_contains "and how to set it up" "$OUTPUT" "haseen agent add local:kimi-k3-full"
capture "$OMA/omarchy-models-warmup" "../x"
assert_status "a recipe that may not go on a command line is refused" 1 "$STATUS"
assert_contains "as the other model commands refuse it" "$OUTPUT" "not a local model: ../x"
assert_not_contains "and is never started" "$(cat "$CALLS")" "start ../x"
# One loading is waited for: the engine answers activating once, then active.
jq '.models."glm-5.3-flash".unit = "active" | .models."glm-5.3-flash".sub_state = "running"' \
    "$ENGINE_STATE/status.json" >"$SANDBOX/up.json"
cp "$ENGINE_STATE/status.json" "$SANDBOX/loading.json"
cat >"$SANDBOX/fake/omarchy-local-ai" <<EOF
#!/bin/sh
echo "omarchy-local-ai \$*" >>"$CALLS"
n=\$(grep -c status "$CALLS")
if [ "\$n" -ge 2 ]; then cat "$SANDBOX/up.json"; else cat "$SANDBOX/loading.json"; fi
EOF
: >"$CALLS"
capture "$OMA/omarchy-models-warmup" glm-5.3-flash
assert_status "a model already loading is waited for" 0 "$STATUS"
assert_not_contains "never started twice" "$(cat "$CALLS")" "start"
fake_engine

# --- omarchy-agent --local-model and the default ------------------------------------------------------
OA="$OMA/omarchy-agent"
capture "$OA" --local-model qwen3.8-27b --inline --dry-run
assert_status "Pi is required" 1 "$STATUS"
assert_contains "and named" "$OUTPUT" "pi is not installed"
fake_agent pi
capture "$OA" --local-model qwen3.8-27b --inline --dry-run
assert_status "a running model opens in Pi" 0 "$STATUS"
assert_eq "pointed at it through the engine's overlay, never Pi's config" \
    "DRYRUN: pi --extension /usr/share/omarchy-local-ai/pi-extension.ts --provider omarchy-local --model qwen3.8-27b" "$OUTPUT"
capture "$OA" --local-model gemma-4-12b --inline --dry-run
assert_contains "a stopped model is started first" "$OUTPUT" "DRYRUN: $OMA/omarchy-models start gemma-4-12b"
assert_contains "then opened" "$OUTPUT" "--model gemma-4-12b"
capture "$OA" --local-model gemma-4-12b --dry-run
assert_contains "from a key or the panel, in the agent's own terminal" "$OUTPUT" "$OA --inline --local-model gemma-4-12b --dry-run"
capture "$OA" --local --inline --dry-run
assert_contains "--local opens the model started last" "$OUTPUT" "--model glm-5.3-flash"
haseen agent default local:qwen3.8-27b >/dev/null 2>&1
capture "$OA" --inline --dry-run
assert_contains "a default of local opens the pinned model in Pi" "$OUTPUT" "DRYRUN: pi --extension"
assert_contains "the pinned one" "$OUTPUT" "--model qwen3.8-27b"
capture "$OA" --check
assert_status "--check answers for local models too" 0 "$STATUS"
capture "$OA" --local-model "x y"
assert_status "a recipe that is not one is refused" 1 "$STATUS"
printf '#!/bin/sh\necho "omarchy-local-ai $*" >>"%s"\n[ "$1" = status ] && cat "%s"\nexit 0\n' "$CALLS" "$ENGINE_STATE/status.json" \
    >"$SANDBOX/fake/omarchy-local-ai"
capture "$OA" --local-model qwen3.8-27b --inline --dry-run
assert_status "an engine with no overlay to give fails" 1 "$STATUS"
assert_contains "saying how to add a model" "$OUTPUT" "haseen agent add local"
fake_engine
capture haseen agent start local:qwen3.8-27b --dry-run
assert_contains "haseen agent start local:<recipe> opens Pi on it, in a terminal of its own" "$OUTPUT" "-e pi --extension"
assert_contains "on that model" "$OUTPUT" "--model qwen3.8-27b"
capture "$HASEEN_PATH/omarchy/bin/omarchy-agent-make" --local-model qwen3.8-27b theme --dry-run
assert_status "omarchy-agent-make --local-model maps across" 0 "$STATUS"
assert_contains "Pi on the model, with haseen's theme prompt" "$OUTPUT" "--model qwen3.8-27b Make me a new haseen theme"

# --- Agents.js under the Qt JS engine -----------------------------------------------------------------
QML_BIN=${QML_BIN:-/usr/lib/qt6/bin/qml}
PLUGINS="$HASEEN_PATH/shell/plugins"
if [[ -x $QML_BIN ]]; then
    harness="$SANDBOX/harness"
    mkdir -p "$harness"
    write_status
    printf 'var status = %s;\nvar offers = %s;\n' "$(jq -Rs . <"$ENGINE_STATE/status.json")" \
        "$(jq -Rs . <<<'[{"id":"claude","name":"Claude","section":"subscription","source":"installed"},{"id":"local:qwen3.8-flash-next","name":"Qwen3.8 Flash Next","section":"local","source":"installed","best":true,"detail":"20 GiB memory","short":null},{"id":"local:kimi-k3-full","name":"Kimi K3","section":"local","source":"installed","best":false,"detail":"","short":{"needs":400,"free":32}},{"id":"local","name":"Local models","section":"local","source":"none","reason":"no repo"}]')" \
        >"$harness/data.js"
    cat >"$harness/Harness.qml" <<EOF
import QtQuick
import "file://$PLUGINS/haseen.agents/Agents.js" as A
import "data.js" as D
Item {
    function out(k, v) { console.warn("RESULT " + k + " " + JSON.stringify(v)); }
    function meter(m, p) { const r = A.localMeter(m, p); return r ? [r.title, r.value, r.rate, r.error, r.logs] : null; }
    Component.onCompleted: {
        const s = A.localStatus(D.status);
        out("bad", ["{", "null", "[]", "{}", '{"models":[]}', '{"models":{"a":{"recipe":"b","unit":"active"}}}', '{"models":{"a":{"recipe":"a","unit":"x"}}}'].map(t => A.localStatus(t)));
        out("key", A.localKey(s));
        out("states", ["qwen3.8-27b", "nemotron-3.5-bolt", "qwen3.6-35b", "glm-5.3-flash", "gemma-4-12b", "nope"].map(r => meter(A.localModel(s, r))));
        out("more", [meter({recipe: "a", unit: "removing"}), meter({recipe: "a", unit: "deactivating"}), meter({recipe: "a", unit: "inactive", fits: false}),
            meter({recipe: "a", unit: "installing", install: {phase: "dependencies"}}), meter({recipe: "a", unit: "installing", install: {phase: "failed"}}),
            meter({recipe: "a", unit: "inactive"}, "start"), meter({recipe: "a", unit: "active"}, "stop"), meter({recipe: "a", unit: "active"}, "update")]);
        out("buttons", ["qwen3.8-27b", "nemotron-3.5-bolt", "qwen3.6-35b", "glm-5.3-flash", "gemma-4-12b"].map(r => {
            const b = A.localButtons(A.localModel(s, r)); return Object.keys(b).filter(k => b[k]).join(","); }));
        out("busy", A.localButtons(A.localModel(s, "gemma-4-12b"), "start").play);
        out("short", [A.localButtons({recipe: "a", unit: "inactive", fits: false}).play, A.localStopped(A.localModel(s, "gemma-4-12b")), A.localStopped(A.localModel(s, "qwen3.8-27b"))]);
        const o = A.offers(D.offers);
        out("offers", [o.subscription.map(x => x.id), o.payg.length, o.local.map(x => x.id + ":" + x.best + ":" + (x.short ? x.short.needs : "") + ":" + x.reason)]);
        out("shortText", [A.shortText({needs: 400, free: 32}), A.shortText({needs: 13, free: 4.25}), A.shortText(null)]);
        out("commands", [A.localCommand("h", "start", "q"), A.localCommand("h", "remove", "q"), A.localCommand("h", "stop", ""),
            A.localTerminalCommand("h", "remove", "q"), A.localTerminalCommand("h", "start", "q")]);
        out("rate", [A.rate(112000000), A.rate(850000), A.rate(2500000000), A.rate(0), A.rate(1e999), A.rate("fast")]);
        out("row", A.agents('[{"key":"local:q","id":"local","kind":"local","name":"Q","recipe":"q","vendor":"qwen"}]').map(a => a.kind + ":" + a.recipe + ":" + A.detailText(a)));
        Qt.quit();
    }
}
EOF
    qml_out="$(cd "$harness" && QT_QPA_PLATFORM=offscreen QT_FORCE_STDERR_LOGGING=1 timeout 30 "$QML_BIN" Harness.qml 2>&1 | sed -n 's/^.*RESULT //p')"
    result() { sed -n "s/^$1 //p" <<<"$qml_out"; }
    assert_eq "a status.json that is not whole parses to null" "[null,null,null,null,null,null,null]" "$(result bad)"
    assert_eq "the key is the coding models set up" '"gemma-4-12b\nglm-5.3-flash\nnemotron-3.5-bolt\nqwen3.6-35b\nqwen3.8-27b"' "$(result key)"
    assert_eq "each line's state: running says nothing, a download shows how far and how fast, a failure its error, loading, at rest nothing" \
        '[null,["Downloading",0.4,"112 MB/s",false,false],["Stopped unexpectedly: the server ran out of GPU memory",-1,"",true,true],["Loading",-1,"",false,false],null,null]' \
        "$(result states)"
    assert_eq "removing, stopping, too big, installing Podman, a failed setup, and a button pressed before the engine answers" \
        '[["Removing",-1,"",false,false],["Stopping",-1,"",false,false],["Not enough memory to start it",-1,"",true,false],["Installing Podman",-1,"",false,false],["Setting it up failed",-1,"",true,true],["Loading",-1,"",false,false],["Stopping",-1,"",false,false],["Updating",-1,"",false,false]]' \
        "$(result more)"
    assert_eq "buttons: running pauses, opens, updates, removes; downloading none; failed and stopped play; loading pauses" \
        '["pause,open,update,remove","","play,remove","pause,remove","play,remove"]' "$(result buttons)"
    assert_eq "a pressed play waits for the engine" "false" "$(result busy)"
    assert_eq "too big to start has no play; stopped steps back" "[false,true,false]" "$(result short)"
    assert_eq "the picker's local block, with its shortfall and its reason" \
        '[["claude"],0,["local:qwen3.8-flash-next:true::","local:kimi-k3-full:false:400:","local:false::no repo"]]' "$(result offers)"
    assert_eq "what a model needs and what is free" '["Needs 400 GB of memory, 32 GB free","Needs 13 GB of memory, 4.3 GB free","Not enough memory to start it"]' "$(result shortText)"
    assert_eq "the buttons' argv" '[["h","agent","local","start","q"],[],[],["h","config","terminal","--","h","agent","local","remove","q"],[]]' "$(result commands)"
    assert_eq "download speeds; none for an infinite or unreadable one" '["112 MB/s","850 KB/s","2.5 GB/s","","",""]' "$(result rate)"
    assert_eq "a local row keeps its recipe" '["local:q:Local model"]' "$(result row)"
elif [[ ${HASEEN_REQUIRE_ENGINE:-} == 1 ]]; then
    _fail "Agents.js under the Qt JS engine" "qml missing"
fi

# --- the panel in the real engine -----------------------------------------------------------------
# Panel.qml in Quickshell, offscreen, read through its test hook. The panel
# follows status.json as the engine rewrites it: a download that finishes and
# loads, and a new model set up, which lists again.
QS_BIN=${QS_BIN:-/usr/bin/qs}
if [[ ! -x $QS_BIN ]] || ! command -v dbus-run-session >/dev/null; then
    if [[ ${HASEEN_REQUIRE_ENGINE:-} == 1 ]]; then
        _fail "the agents panel's local models in the real engine" "qs or dbus-run-session missing"
    else
        echo "  skip: qs or dbus-run-session missing; the agents panel was not run" >&2
    fi
else
    local_sandbox local-engine
    fake_engine
    fake_agent pi
    write_status
    write_list
    jq '.models."nemotron-3.5-bolt".unit = "activating" | .models."nemotron-3.5-bolt".sub_state = "start" | del(.models."nemotron-3.5-bolt".install)' \
        "$ENGINE_STATE/status.json" >"$SANDBOX/step2.json"
    jq '.models."qwen3.8-flash-next" = {recipe: "qwen3.8-flash-next", name: "Qwen3.8 Flash Next", kind: "text", unit: "installing", install: {phase: "dependencies"}}' \
        "$SANDBOX/step2.json" >"$SANDBOX/step3.json"
    harness="$SANDBOX/shell"
    mkdir -p "$harness"
    for module in Haseen Compat Ui Commons; do
        ln -s "$HASEEN_PATH/shell/$module" "$harness/$module"
    done
    ln -s "$HASEEN_PATH/shell/plugins" "$harness/plugins"
    cat >"$harness/shell.qml" <<QML
import QtQuick
import Quickshell
import Quickshell.Io
import qs.Haseen
import "plugins/haseen.agents" as Agents
ShellRoot {
    id: shell

    property int step: 0

    function hook(): var {
        for (const o of panel.data)
            if (o && o.target === "haseen.agents")
                return o;
        return null;
    }

    FloatingWindow {
        implicitWidth: 480
        implicitHeight: 900
        visible: true

        Agents.Panel {
            id: panel

            pluginId: "haseen.agents"
            settings: ({debugIpc: true})
        }
    }

    Process {
        id: write
    }

    // Step 0 reads the lines, step 1 rewrites status.json (the download is
    // done and loading), step 3 adds a model being set up, step 4 opens the
    // picker, step 6 quits.
    Timer {
        interval: 1500
        repeat: true
        running: true
        onTriggered: {
            const h = shell.hook();
            console.warn("STATE " + shell.step + " " + h.state());
            if (shell.step === 1) {
                write.command = ["cp", "$SANDBOX/step2.json", "$ENGINE_STATE/status.json"];
                write.running = true;
            }
            if (shell.step === 3) {
                write.command = ["cp", "$SANDBOX/step3.json", "$ENGINE_STATE/status.json"];
                write.running = true;
            }
            if (shell.step === 4)
                h.picker();
            if (shell.step >= 6) {
                Qt.quit();
                return;
            }
            shell.step++;
        }
    }
}
QML
    run="$(mktemp -d "$SANDBOX/run.XXXXXX")"
    chmod 700 "$run"
    setsid env XDG_RUNTIME_DIR="$run" QT_QPA_PLATFORM=offscreen QT_QPA_PLATFORMTHEME='' \
        QT_QUICK_BACKEND=software QT_NO_XDG_DESKTOP_PORTAL=1 \
        timeout -k 5 60 dbus-run-session --config-file="$REPO/tools/smoke-session.conf" -- "$QS_BIN" -p "$harness" \
        >"$SANDBOX/qs.out" 2>&1 &
    group=$!
    STATUS=0
    wait "$group" || STATUS=$?
    kill -- -"$group" 2>/dev/null || true
    OUTPUT="$(cat "$SANDBOX/qs.out")"
    assert_status "the panel runs in the real engine" 0 "$STATUS"
    state() { sed -n "s/^.*STATE $1 //p" <<<"$OUTPUT" | head -1 | jq -r "$2"; }
    assert_eq "a line per local model, after Pi" \
        "pi local:gemma-4-12b local:glm-5.3-flash local:nemotron-3.5-bolt local:qwen3.6-35b local:qwen3.8-27b" "$(state 0 '.agents | join(" ")')"
    assert_eq "each line's state from status.json: stopped, loading, downloading, failed, running" \
        "gemma-4-12b:inactive: glm-5.3-flash:activating:Loading nemotron-3.5-bolt:installing:Downloading qwen3.6-35b:failed:Stopped unexpectedly: the server ran out of GPU memory qwen3.8-27b:active:" \
        "$(state 0 '.models | join(" ")')"
    assert_eq "a rewrite of status.json is followed: the download done, it loads" "nemotron-3.5-bolt:activating:Loading" \
        "$(state 2 '.models[] | select(startswith("nemotron"))')"
    assert_eq "a model set up meanwhile gets a line" "local:qwen3.8-flash-next" \
        "$(state 5 '.agents | map(select(. == "local:qwen3.8-flash-next")) | join(" ")')"
    assert_eq "showing it installs Podman" "qwen3.8-flash-next:installing:Installing Podman" \
        "$(state 5 '.models[] | select(startswith("qwen3.8-flash"))')"
    assert_eq "Add an agent offers the local models that fit and are not set up, the too big one marked" \
        "local:inkling-2-mini local:kimi-k3-full:short" "$(state 6 '.local | join(" ")')"
    assert_eq "no QML error or warning from the panel" "" \
        "$(grep -E 'haseen\.agents/|TypeError|ReferenceError|Cannot anchor|Unable to assign|is not a type' <<<"$OUTPUT" || true)"
fi

for verb in local add default start; do
    capture haseen agent "$verb" --help
    assert_status "haseen agent $verb --help" 0 "$STATUS"
done
assert_contains "haseen agent local keeps Omarchy's MIT notice" "$(cat "$REPO/bin/haseen-agent-local")" "MIT, Copyright (c) David Heinemeier Hansson"
assert_contains "omarchy-models keeps Omarchy's MIT notice" "$(cat "$HASEEN_PATH/omarchy/bin/omarchy-models")" "MIT, Copyright (c) David"
assert_contains "and the warmup" "$(cat "$HASEEN_PATH/omarchy/bin/omarchy-models-warmup")" "MIT, Copyright (c) David"
