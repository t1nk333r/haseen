#!/usr/bin/env bash
# smoke-greeter.sh — run the whole login screen under a headless Hyprland and
# take its picture. tests/test-greeter.sh drives the card's authentication
# without a compositor; this proves the layer surface, the layout and the font
# actually come up, which a login screen has to do before anyone can type.
#
# Needs: Hyprland, quickshell, grim. Writes to ${1:-/tmp/haseen-greeter-smoke}.
set -Eeuo pipefail

REPO="$(cd "$(dirname "$(readlink -f "$0")")/.." && pwd)"
OUT="${1:-/tmp/haseen-greeter-smoke}"
rm -rf "$OUT"
mkdir -p "$OUT/home/.local/state" "$OUT/run"
export HASEEN_PATH="$REPO/share/haseen"

# A fake greetd: the smoke is about the screen and the handover, not about PAM.
# "correct horse" is the password; anything else is "Login incorrect".
cat >"$OUT/greetd.py" <<'PY'
import json, os, socket, struct, sys, threading
path = sys.argv[1]
s = socket.socket(socket.AF_UNIX, socket.SOCK_STREAM); s.bind(path); s.listen(1)
def serve():
    conn, _ = s.accept()
    while True:
        head = conn.recv(4)
        if len(head) < 4: return
        (n,) = struct.unpack("=i", head)
        body = b""
        while len(body) < n:
            body += conn.recv(n - len(body))
        req = json.loads(body)
        if req["type"] == "create_session":
            out = {"type": "auth_message", "auth_message_type": "secret", "auth_message": "Password:"}
        elif req["type"] == "post_auth_message_response":
            if req.get("response") == "correct horse":
                out = {"type": "success"}
            else:
                out = {"type": "error", "error_type": "auth_error", "description": "Login incorrect"}
        elif req["type"] == "start_session":
            print("start_session", json.dumps(req["cmd"]), flush=True)
            out = {"type": "success"}
        else:
            out = {"type": "success"}
        raw = json.dumps(out).encode()
        conn.sendall(struct.pack("=i", len(raw)) + raw)
threading.Thread(target=serve, daemon=True).start()
threading.Event().wait(300)
PY
python3 "$OUT/greetd.py" "$OUT/greetd.sock" >"$OUT/greetd.log" 2>&1 &
greetd=$!

# The compositor config is the one greetd's launcher would write, so this
# smoke also proves Hyprland accepts it. Only the monitor changes: nested, the
# output is a 1280x800 window.
"$REPO/bin/haseen-greeter" --print-config |
    sed 's|mode = "preferred", position = "auto"|mode = "1280x800@60", position = "0x0"|' >"$OUT/hyprland.lua"

# Hyprland's DRM backend needs a seat this process does not have, so the
# compositor nests in the session that is already running: one window, no
# input taken from it, and the greeter inside it is the real thing.
[[ -n ${WAYLAND_DISPLAY:-} ]] || {
    echo "run this from a Wayland session: Hyprland nests in it" >&2
    exit 1
}
export HOME="$OUT/home" XDG_STATE_HOME="$OUT/home/.local/state"
export GREETD_SOCK="$OUT/greetd.sock" QT_QUICK_BACKEND=software HYPRLAND_NO_SD_NOTIFY=1

before="$(find "$XDG_RUNTIME_DIR" -maxdepth 1 -name 'wayland-*' -not -name '*.lock' | sort)"
# Its own process group, so the trap takes the greeter's qs down with the
# compositor: killing only the compositor left qs orphaned on a dead display.
setsid dbus-run-session --config-file="$REPO/tools/smoke-session.conf" -- \
    start-hyprland -- -c "$OUT/hyprland.lua" >"$OUT/hyprland.log" 2>&1 &
hypr=$!
trap 'kill -- -"$hypr" 2>/dev/null || true; kill "$greetd" 2>/dev/null || true' EXIT

for _ in $(seq 60); do
    sock="$(comm -13 <(printf '%s\n' "$before") \
        <(find "$XDG_RUNTIME_DIR" -maxdepth 1 -name 'wayland-*' -not -name '*.lock' | sort) | head -1)"
    [[ -n ${sock:-} ]] && break
    sleep 0.5
done
[[ -n ${sock:-} ]] || {
    tail -20 "$OUT/hyprland.log"
    echo "the nested compositor did not come up" >&2
    exit 1
}
export WAYLAND_DISPLAY="${sock##*/}"
sleep 6

pid="$(pgrep -f '^[^ ]*qs -p .*shell/greeter' | head -1 || true)"
[[ -n $pid ]] || {
    tail -20 "$OUT/hyprland.log"
    echo "the greeter shell is not running" >&2
    exit 1
}

echo "state: $(qs ipc --pid "$pid" call greeter state)"
grim "$OUT/greeter.png" && echo "shot: $OUT/greeter.png"

# And the failure path, which is the one a tired human sees at 2am.
qs ipc --pid "$pid" call greeter login wrong >/dev/null || true
for _ in $(seq 20); do
    grep -q '"status":"Login incorrect' < <(qs ipc --pid "$pid" call greeter state) && break
    sleep 0.25
done
echo "after a wrong password: $(qs ipc --pid "$pid" call greeter state)"
grim "$OUT/greeter-wrong.png" && echo "shot: $OUT/greeter-wrong.png"

# The handover greetd depends on: after a good password the greeter asks for
# the session, Quickshell exits, and the compositor exits with it. A greeter
# that lingers here is a login that never completes.
qs ipc --pid "$pid" call greeter login "correct horse" >/dev/null || true
for _ in $(seq 40); do
    kill -0 "$hypr" 2>/dev/null || break
    sleep 0.25
done
echo "session requested: $(grep start_session "$OUT/greetd.log" || echo none)"
if kill -0 "$hypr" 2>/dev/null; then
    echo "FAIL: the greeter compositor is still running after the login" >&2
    exit 1
fi
echo "handover: the greeter and its compositor exited"
