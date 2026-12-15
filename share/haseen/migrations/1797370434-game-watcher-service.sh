# shellcheck shell=bash
# Plan 298: the game context starts by itself when a game window opens
# (haseen.indicators' service, Steam games and gamescope), on by default. A
# user shell.json with its own `services` array hides the new default (arrays
# replace), so append the service there unless it is already listed, as plan
# 165 did for haseen.computer. A user who turned the watcher off (`haseen
# context auto-game off` writes an empty gameClasses) or the plugin off keeps
# it off. Safe to re-run: once it is listed there is nothing to do.

# shellcheck source=../shell/lib/plugin.sh
source "$HASEEN_PATH/shell/lib/plugin.sh"

[[ -e $SHELL_USER_CONFIG ]] || exit 0
shell_config_lock
user="$(shell_user_json)"
jq -e '.services | type == "array"' <<<"$user" >/dev/null || exit 0
jq -e '.services | index("haseen.indicators") != null' <<<"$user" >/dev/null && exit 0
jq -e '.plugins["haseen.indicators"] | (.enabled == false) or (.settings.gameClasses == [])' <<<"$user" >/dev/null && exit 0

jq '.services += ["haseen.indicators"]' <<<"$user" | shell_config_write
info "haseen.indicators: the game context now starts when a game opens (haseen context auto-game off stops it)"
