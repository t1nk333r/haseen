# shellcheck shell=bash
# haseen:covers bin/haseen-network-band bin/haseen-network-portal bin/haseen-network-qr
# haseen:covers bin/haseen-network-status share/haseen/omarchy/bin/omarchy-network-password
# haseen:covers bin/haseen-plugin-validate
# haseen:covers share/haseen/shell/Compat/Manifest.js share/haseen/shell/lib/plugin.sh
# haseen:covers share/haseen/shell/plugin.schema.json share/haseen/shell/plugins/haseen.network/**
# haseen:covers share/haseen/shell/plugins/*/manifest.json
# Run through tests/run.sh: it sources tests/lib.sh, whose sandbox moves HOME
# off the live machine. Run directly, the fixtures land in the real ~/.config.
[[ -v TESTS_RUN ]] || { echo "run it as: tests/run.sh ${BASH_SOURCE[0]}" >&2; return 2 2>/dev/null || exit 2; }
# haseen.network panel (port of Omarchy's): the manifest declares the panel,
# the pure helpers in Model.js (icons, details, ping and traffic, band, row
# order, sections and status, credentials, failure reasons, DNS names, the
# captive-portal state of plan 106, the QR card of plan 166) run headless under the real Qt JS engine
# (/usr/lib/qt6/bin/qml, offscreen), the two commands the panel samples read
# stubbed ip/iw/ping/nmcli and a fixture /sys, and `haseen network portal`
# opens a stub browser and asks a stub nmcli. Nothing here touches the
# machine's network.

PLUGIN="$HASEEN_PATH/shell/plugins/haseen.network"

sandbox network-panel
capture haseen plugin validate haseen.network
assert_status "network validates" 0 "$STATUS"
assert_contains "network ok" "$OUTPUT" "ok: haseen.network (builtin:"
assert_eq "network is a bar widget with a panel" "bar-widget panel" "$(jq -r '.kinds | join(" ")' "$PLUGIN/manifest.json")"
assert_eq "panel entry" "Panel.qml" "$(jq -r '.entry.panel' "$PLUGIN/manifest.json")"
assert_eq "settings kept" "debugIpc maxNetworks showName" "$(jq -r '.settings | keys | join(" ")' "$PLUGIN/manifest.json")"
assert_eq "debug hook off by default" "false" "$(jq -r '.settings.debugIpc.default' "$PLUGIN/manifest.json")"
# The panel runs commands and pings 1.1.1.1 while open.
assert_eq "declares exec and network" "exec network" "$(jq -r '.permissions | join(" ")' "$PLUGIN/manifest.json")"

QML=/usr/lib/qt6/bin/qml
H="$SANDBOX/js"
mkdir -p "$H"
cat >"$H/Units.qml" <<EOF
import QtQuick
import "file://$PLUGIN/Model.js" as N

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

    function net(name, signal, flags) {
        return Object.assign({ name: name, signalStrength: signal, connected: false, known: false, security: 2 }, flags);
    }

    Component.onCompleted: {
        try {
            run();
        } catch (e) {
            failures++;
            console.warn("UNIT-FAIL exception " + e);
        }
        Qt.exit(failures > 0 ? 1 : 0);
    }

    function run() {
        eq("weak wifi", "\u{F092F}", N.wifiIconFor(5));
        eq("full wifi", "\u{F0928}", N.wifiIconFor(100));
        // NetworkManager's two dBm-to-strength formulas (scan results, the
        // connected access point's station refresh) give the same bars for
        // one link, and -50 dBm is full either way (Omarchy #18091, plan 216).
        const scanStrength = dbm => Math.round(100 - (Math.abs(Math.min(Math.max(dbm, -100), -40) + 40) * 100) / 60);
        const stationStrength = dbm => Math.min(Math.max(dbm, -90), -20) + 120;
        for (const dbm of [-44, -50, -56, -66, -70, -74, -82, -88])
            eq("same wifi bars for " + dbm + " dBm from either formula", N.wifiIconFor(scanStrength(dbm)), N.wifiIconFor(stationStrength(dbm)));
        eq("a -50 dBm link shows full bars", N.wifiIconFor(100), N.wifiIconFor(stationStrength(-50)));
        eq("wired wins over wifi", "ethernet", N.connectionKind(true, true));
        eq("wifi only", "wifi", N.connectionKind(false, true));
        eq("ethernet glyph", "\u{F0200}", N.connectionIcon("ethernet", -1));
        eq("disconnected glyph", "\u{F092E}", N.connectionIcon("disconnected", -1));

        eq("ethernet detail is link speed", "2.5gbit", N.headerDetail({ type: "ethernet", speed: "2500" }));
        eq("wifi has no header detail", "", N.headerDetail({ type: "wifi", speed: "1000" }));
        eq("unknown speed", "", N.formatHeaderSpeed("-1"));
        eq("hero title wifi", "Cafe", N.heroTitle({ type: "wifi", ssid: "Cafe" }, "wifi"));
        eq("hero title without route", "Disconnected", N.heroTitle({}, "disconnected"));
        eq("hero meta connected", "BENDING LIGHT", N.heroMeta({ type: "ethernet" }, "ethernet", false, "Bending light"));
        eq("hero meta offline", "NOT CONNECTED", N.heroMeta({}, "disconnected", false, "x"));

        const kv = N.parseKeyValue("iface\twlan0\nssid\tCaf\\\\xc3\\\\xa9 \\\\x01\nnoise\n\tlead\nrx_bytes\t 42 \n");
        eq("key/value lines", { iface: "wlan0", ssid: "Café \\\\x01", rx_bytes: "42" }, kv);
        eq("band status", { band: "5", selected: "auto", available: ["2.4", "5"] }, N.parseBandStatus("band\t5\navailable\t2.4 5\nselected\tauto\n"));
        eq("band status empty", { band: "", selected: "auto", available: [] }, N.parseBandStatus(""));
        eq("band title under auto names the live band", "WI-FI BAND: 5GHZ", N.bandSectionTitle("auto", "5"));
        eq("band title when pinned", "WI-FI BAND", N.bandSectionTitle("2.4", "2.4"));
        eq("band hint", "Stay on 6ghz", N.bandTooltip("6"));

        const first = N.throughputState({}, { iface: "wlan0", rx_bytes: "1000", tx_bytes: "500" }, 10);
        eq("first sample primes, no spike", [0, 0], [first.downloadRate, first.uploadRate]);
        const second = N.throughputState(first, { iface: "wlan0", rx_bytes: "5000", tx_bytes: "900" }, 12);
        eq("rates from deltas", [2000, 200], [second.downloadRate, second.uploadRate]);
        eq("interface switch resets", 0, N.throughputState(second, { iface: "eth0", rx_bytes: "9e9" }, 14).downloadRate);

        let ping = N.pingLatencyState({}, { iface: "wlan0", internet_ping_ms: "20" }, 24, 5);
        ping = N.pingLatencyState(ping, { iface: "wlan0", internet_ping_ms: "" }, 24, 5);
        ping = N.pingLatencyState(ping, { iface: "wlan0", internet_ping_ms: "30" }, 24, 5);
        eq("ping averages answered probes", 25, ping.internetPingLatency);
        eq("timeouts count as loss", 33, ping.internetPingPacketLoss);
        eq("new interface drops old samples", 1, N.pingLatencyState(ping, { iface: "eth0", internet_ping_ms: "5" }, 24, 5).internetPingSamples.length);
        eq("ping before any sample", "--", N.formatPingLatency(-1, false));
        eq("ping timeout", "Timeout", N.formatPingLatency(-1, true));
        eq("ping small", "4.2 ms", N.formatPingLatency(4.2, true));
        eq("loss", "33%", N.formatPacketLoss(33, true));
        eq("bytes", ["512 B", "1.5 KB", "2.0 MB/s"], [N.formatBytes(512), N.formatBytes(1536), N.formatRate(2 * 1024 * 1024)]);

        const all = [net("Weak", 0.2), net("", 0.9), net("Home", 0.4, { known: true }), net("Strong", 0.8), net("Now", 0.3, { connected: true, known: true }), null];
        const rows = N.wifiRows(all, 8);
        eq("rows: connected, saved, then signal; hidden dropped", ["Now", "Home", "Strong", "Weak"], rows.map(r => r.ssid));
        eq("rows are primitives", { connected: false, known: false, ssid: "Strong", signal: 80, security: 2 }, rows[2]);
        eq("rows capped", ["Now", "Home"], N.wifiRows(all, 2).map(r => r.ssid));
        eq("rows from a QML sequence (array-like)", ["Now", "Home"], N.wifiRows({ length: 2, 0: all[2], 1: all[4] }, 8).map(r => r.ssid));
        eq("section titles", ["KNOWN NETWORKS", "", "OTHER NETWORKS", ""], rows.map((r, i) => N.wifiSectionTitle(rows, i)));
        eq("no saved networks", "OTHER NETWORKS", N.wifiSectionTitle([rows[2]], 0));

        eq("open needs no credentials", false, N.requiresCredentials(0, 0, 9));
        eq("owe needs no credentials", false, N.requiresCredentials(9, 0, 9));
        eq("unknown security asks", true, N.requiresCredentials(undefined, 0, 9));
        eq("forget only saved, not connected", [false, true, false], [N.canForgetNetwork(rows[0]), N.canForgetNetwork(rows[1]), N.canForgetNetwork(rows[2])]);
        eq("row actions", ["disconnect", "connect", "prompt", "connect"], [N.rowAction(rows[0], true), N.rowAction(rows[1], true), N.rowAction(rows[2], true), N.rowAction(rows[3], false)]);

        const idle = { kind: "", ssid: "" }, ok = { reason: "", ssid: "" };
        eq("status connected", "Connected", N.rowStatus(rows[0], idle, ok, false));
        eq("status connecting", "Connecting…", N.rowStatus(rows[2], { kind: "connect", ssid: "Strong" }, ok, false));
        eq("status forgetting", "Forgetting…", N.rowStatus(rows[1], { kind: "forget", ssid: "Home" }, ok, false));
        eq("status failure", "Wrong password", N.rowStatus(rows[2], idle, { reason: "Wrong password", ssid: "Strong" }, false));
        eq("status hidden under the prompt", "", N.rowStatus(rows[2], { kind: "connect", ssid: "Strong" }, ok, true));
        eq("other rows unaffected", "", N.rowStatus(rows[3], { kind: "connect", ssid: "Strong" }, ok, false));

        const R = { NoSecrets: 1, WifiAuthTimeout: 2, WifiNetworkLost: 3, WifiClientDisconnected: 4, WifiClientFailed: 5 };
        eq("failure reasons", ["Passphrase required", "Wrong password", "Network lost", "Failed to connect"], [N.networkFailureReason(1, true, R), N.networkFailureReason(2, true, R), N.networkFailureReason(3, true, R), N.networkFailureReason(2, false, R)]);
        eq("reprompt on wrong password only when secured", [true, true, false, false], [N.shouldRepromptPassphrase(1, true, R), N.shouldRepromptPassphrase(2, true, R), N.shouldRepromptPassphrase(2, false, R), N.shouldRepromptPassphrase(3, true, R)]);
        eq("enterprise secret never in argv", true, N.enterpriseConnectScript.indexOf("read -r pw") >= 0 && N.enterpriseConnectScript.indexOf("802-1x.password \"") < 0);

        eq("dns names", ["dhcp", "cloudflare", "google", "custom"], N.dnsProviders.map(p => p.id));
        eq("dns choice", ["google", "dhcp", "dhcp"], [N.dnsChoice("google\n"), N.dnsChoice(""), N.dnsChoice("quad9")]);

        // Captive portal (plan 106): NetworkConnectivity names as numbers.
        const C = { None: 1, Portal: 2, Limited: 3, Full: 4 };
        eq("connectivity words", ["portal", "limited", "full", "none", "unknown"], [2, 3, 4, 1, 0].map(c => N.connectivityState("wifi", c, C, true)));
        eq("disconnected is none whatever NetworkManager kept", "none", N.connectivityState("disconnected", 2, C, true));
        eq("checking off: a cached portal answer is not trusted", "unknown", N.connectivityState("ethernet", 2, C, false));
        eq("portal and limited offer the sign-in row", [true, true, false, false, false], ["portal", "limited", "full", "none", "unknown"].map(N.restricted));
        // The bar button's hover text (plan 243; Omarchy's network/Panel.qml:1292-1293).
        eq("bar hover text only behind a portal or on a limited link", ["Sign in to network", "Limited internet access", "", "", ""], ["portal", "limited", "full", "none", "unknown"].map(N.barHint));
        eq("ping readable once the internet answers", true, N.internetPingReadable([12], "full"));
        eq("ping reads -- behind a portal, on a limited link, offline", [false, false, false], ["portal", "limited", "none"].map(c => N.internetPingReadable([null, null], c)));
        eq("no ping before any sample", false, N.internetPingReadable([], "full"));
        eq("ping with checking off still reads", true, N.internetPingReadable([5], "unknown"));
        eq("hero says a sign-in is needed", "SIGN-IN REQUIRED", N.heroMeta({ type: "wifi" }, "wifi", true, "Bending light", "portal"));
        eq("hero says the access is limited", "LIMITED INTERNET ACCESS", N.heroMeta({ type: "ethernet" }, "ethernet", false, "x", "limited"));
        eq("hero phrase when online", "BENDING LIGHT", N.heroMeta({ type: "ethernet" }, "ethernet", false, "Bending light", "full"));
        eq("hero offline ignores a stale portal", "NOT CONNECTED", N.heroMeta({}, "disconnected", false, "x", "portal"));
        eq("connected row behind a portal", "Sign-in required", N.rowStatus(rows[0], idle, ok, false, "portal"));
        eq("connected row on a limited link stays Connected", "Connected", N.rowStatus(rows[0], idle, ok, false, "limited"));
        eq("other rows say nothing about the portal", "", N.rowStatus(rows[1], idle, ok, false, "portal"));
        eq("an action in flight beats the portal line", "Disconnecting…", N.rowStatus(rows[0], { kind: "disconnect", ssid: "Now" }, ok, false, "portal"));

        const qr = N.parseQr("meta\twlan0\tWPA\tCafe\tNet\n101\n010\n111\n");
        eq("qr meta, the SSID keeping its tab", ["wlan0", "WPA", "Cafe\tNet"], [qr.iface, qr.security, qr.ssid]);
        eq("qr matrix", [3, ["101", "010", "111"]], [qr.size, qr.rows]);
        eq("qr without meta", 2, N.parseQr("10\n01").size);
        eq("a ragged qr matrix draws nothing", 0, N.parseQr("meta\twlan0\tWPA\tx\n101\n01\n111").size);
        eq("a non-square qr matrix draws nothing", 0, N.parseQr("10\n01\n11").size);
        eq("stray characters draw nothing", 0, N.parseQr("1#\n01").size);
        eq("no output, no code, meta kept", ["wlan0", 0], [N.parseQr("meta\twlan0\tnopass\tx\n").iface, N.parseQr("meta\twlan0\tnopass\tx\n").size]);
        eq("one rectangle per dark run", "M0 0h4v2h-4zM2 2h2v2h-2z", N.qrPath(["110", "010"], 2));
        eq("a run reaching the edge closes", "M2 0h4v2h-4z", N.qrPath(["011"], 2));
        eq("no module size, no path", "", N.qrPath(["1"], 0));
        eq("a known refusal is shown", "No active Wi-Fi connection", N.qrError("No active Wi-Fi connection\n", "x"));
        eq("anything else is the fallback", "Could not make the QR code", N.qrError("Error: missing required command(s): qrencode", "Could not make the QR code"));
    }
}
EOF
if [[ -x $QML ]]; then
    set +e
    units="$(QT_QPA_PLATFORM=offscreen QT_FORCE_STDERR_LOGGING=1 NO_AT_BRIDGE=1 timeout 60 "$QML" "$H/Units.qml" 2>&1)"
    rc=$?
    set -e
    assert_status "qml unit runner exits 0" 0 "$rc"
    while read -r line; do
        assert_eq "js: ${line#*UNIT-FAIL }" "" "fail"
    done < <(grep 'UNIT-FAIL' <<<"$units" || true)
    assert_eq "js unit count" "90" "$(grep -c 'UNIT-PASS' <<<"$units")"
else
    _fail "qml runner missing: $QML"
fi

# --- the panel's portal row and its re-check (plan 106) -------------------------
panel="$(cat "$PLUGIN/Panel.qml")"
assert_contains "the sign-in row shows only on a restricted link" "$panel" $'Pill {\n        width: parent.width\n        visible: root.restricted'
assert_contains "the re-check runs only while open on a restricted link" "$panel" $'// haseen:sample\n    Timer {\n        interval: 5000\n        repeat: true\n        running: root.visible && root.restricted && root.connectivityChecksEnabled'
assert_contains "signing in runs haseen network portal in its own scope" "$panel" 'Apps.launch([binDir + "/haseen-network-portal"]);'
assert_eq "the panel never opens a URL itself" "" "$(grep -nE 'xdg-open|launch-browser|openUrlExternally|https?://' "$PLUGIN/Panel.qml" || true)"
assert_eq "the bar widget never re-checks" "" "$(grep -nE 'checkConnectivity|Timer' "$PLUGIN/Widget.qml" || true)"
# Its hover text (plan 243): NetworkManager's answer read as the panel reads
# it (checks off: no claim), through barHint, and translated.
widget="$(cat "$PLUGIN/Widget.qml")"
assert_contains "the bar button's hover text comes from barHint" "$widget" "readonly property string barTooltip: I18n.tr(Model.barHint(connectivity))"
assert_contains "the bar reads connectivity as the panel does" "$widget" "readonly property string connectivity: Model.connectivityState(kind, Networking.connectivity, {"
# The hero's action row hides when all three of its controls do, so the hero
# keeps no room for it (plan 222). A Row cannot read its children's
# visibility without a binding loop, so it repeats their three conditions.
hero_row="$(sed -n '/id: heroActions/,/PanelActionButton {/p' "$PLUGIN/Panel.qml" | sed -n 's/^ *visible: //p')"
hero_kids="$(sed -n '/id: heroActions/,/^    }$/p' "$PLUGIN/Panel.qml" | sed -n 's/^                visible: //p' | paste -sd '|')"
assert_eq "the hero's action row shows only while one of its controls does" \
    "root.canShareWifi|!!root.info.iface|root.networkManagerAvailable && root.wifiStationAvailable" "$hero_kids"
assert_eq "and its own visibility is any of theirs" \
    "root.canShareWifi || !!root.info.iface || (root.networkManagerAvailable && root.wifiStationAvailable)" "$hero_row"

# --- haseen network portal: open the page, re-check until online ----------------
sandbox network-portal
tree="$SANDBOX/tree"
mkdir -p "$tree/omarchy/bin"
cp -R "$REPO/share/haseen/lib" "$tree/lib"
printf '#!/bin/sh\necho "browser $*" >>"%s/calls.log"\n' "$SANDBOX" >"$tree/omarchy/bin/omarchy-launch-browser"
chmod +x "$tree/omarchy/bin/omarchy-launch-browser"
stub sleep "echo \"sleep \$*\" >>'$SANDBOX/calls.log'"
# nmcli answers portal until its call count reaches FULL_AT.
stub nmcli "n=\$(cat '$SANDBOX/n' 2>/dev/null || echo 0); n=\$((n + 1)); echo \$n >'$SANDBOX/n'
echo \"nmcli \$*\" >>'$SANDBOX/calls.log'
if [ \"\$n\" -ge \"\${FULL_AT:-999}\" ]; then echo full; else echo portal; fi"
calls() { cat "$SANDBOX/calls.log" 2>/dev/null || true; }

capture haseen-network-portal --url
assert_eq "the page is fixed and plain HTTP" "http://neverssl.com/" "$OUTPUT"
capture haseen network portal --help
assert_contains "help says no URL from the network is opened" "$OUTPUT" "never opens an address the network"
capture haseen-network-portal extra
assert_status "no other arguments" 2 "$STATUS"
capture env HASEEN_PATH="$tree" haseen-network-portal --dry-run
assert_status "dry run" 0 "$STATUS"
assert_contains "dry run plans the browser" "$OUTPUT" "DRYRUN: $tree/omarchy/bin/omarchy-launch-browser http://neverssl.com/"
assert_contains "dry run plans the bounded re-check" "$OUTPUT" "every 3s until full, at most 300s"
assert_dry_pure "network portal" "$OUTPUT"
assert_eq "dry run opens and asks nothing" "" "$(calls)"

capture env HASEEN_PATH="$tree" FULL_AT=3 haseen-network-portal
assert_status "signed in" 0 "$STATUS"
assert_contains "says when the internet answers" "$OUTPUT" "signed in"
assert_eq "browser first, then a check every 3 s until full" "browser http://neverssl.com/
sleep 3
nmcli networking connectivity check
sleep 3
nmcli networking connectivity check
sleep 3
nmcli networking connectivity check" "$(calls)"

: >"$SANDBOX/calls.log"
rm -f "$SANDBOX/n"
capture env HASEEN_PATH="$tree" haseen-network-portal
assert_status "never online still ends" 0 "$STATUS"
assert_contains "and says NetworkManager carries on" "$OUTPUT" "NetworkManager keeps checking on its own"
assert_eq "at most 300 s of checks, every 3 s" "100" "$(grep -c '^nmcli networking connectivity check$' "$SANDBOX/calls.log")"

# A click while one waits only opens the page again.
: >"$SANDBOX/calls.log"
exec 7>"$XDG_RUNTIME_DIR/haseen-network-portal.lock"
flock -n 7
capture env HASEEN_PATH="$tree" FULL_AT=1 haseen-network-portal
exec 7>&-
assert_status "second waiter" 0 "$STATUS"
assert_eq "second click: the page only" "browser http://neverssl.com/" "$(calls)"

# --- haseen network status: the active route's details ------------------------
sandbox network-status
root="$SANDBOX/root"
mkdir -p "$root/sys/class/net/wlan0/statistics" "$root/sys/class/net/wlan0/wireless" "$root/sys/class/net/eth0/statistics"
echo 1000 >"$root/sys/class/net/wlan0/statistics/rx_bytes"
echo 2000 >"$root/sys/class/net/wlan0/statistics/tx_bytes"
echo 7 >"$root/sys/class/net/eth0/statistics/rx_bytes"
echo 2500 >"$root/sys/class/net/eth0/speed"
echo full >"$root/sys/class/net/eth0/duplex"
stub ip 'case "$*" in
"-j route get 1.1.1.1") [ -n "$ROUTE_DEV" ] && echo "[{\"dst\":\"1.1.1.1\",\"gateway\":\"192.0.2.1\",\"dev\":\"$ROUTE_DEV\",\"prefsrc\":\"192.0.2.10\"}]" ;;
"-j addr show "*) echo "[{\"addr_info\":[{\"family\":\"inet6\",\"prefixlen\":64},{\"family\":\"inet\",\"prefixlen\":24}]}]" ;;
esac'
stub iw 'printf "Connected to 02:00:00:00:00:01 (on wlan0)\n\tSSID: Cafe: Net\n\tfreq: 5180.0\n\tsignal: -48 dBm\n\ttx bitrate: 866.7 MBit/s VHT-MCS 9\n"'
stub ping '[ -n "$PING_DOWN" ] && exit 1; echo "64 bytes from 1.1.1.1: icmp_seq=1 ttl=57 time=12.3 ms"'

capture env HASEEN_SYSROOT="$root" ROUTE_DEV=wlan0 haseen-network-status
assert_status "status on wifi" 0 "$STATUS"
assert_eq "wifi details" "iface	wlan0
ip	192.0.2.10
prefix	24
gateway	192.0.2.1
rx_bytes	1000
tx_bytes	2000
type	wifi
ssid	Cafe: Net
signal_dbm	-48
freq	5180.0
bitrate	866.7 MBit/s
internet_ping_ms	12.3" "$OUTPUT"
capture env HASEEN_SYSROOT="$root" ROUTE_DEV=eth0 PING_DOWN=1 haseen-network-status
assert_contains "ethernet type" "$OUTPUT" $'type\tethernet\nspeed\t2500\nduplex\tfull'
assert_contains "ping timeout reads empty" "$OUTPUT" $'internet_ping_ms\t'
assert_not_contains "no ssid on ethernet" "$OUTPUT" "ssid"
capture env HASEEN_SYSROOT="$root" ROUTE_DEV= haseen-network-status
assert_status "no route is not an error" 0 "$STATUS"
assert_eq "no route prints nothing" "" "$OUTPUT"
capture haseen-network-status extra
assert_status "status takes no arguments" 2 "$STATUS"

# --- haseen network band: status, pin, refusal ---------------------------------
sandbox network-band
stub iw 'printf "Connected to 02:00:00:00:00:01 (on wlan0)\n\tSSID: Cafe: Net\n\tfreq: 2437.0\n"'
stub nmcli 'case "$*" in
"-e no -g DEVICE,TYPE,STATE device status") printf "lo:loopback:connected (externally)\nwlan0:wifi:connected\n" ;;
"-e no -g GENERAL.CONNECTION device show wlan0") echo "Cafe profile" ;;
"-e no -g FREQ,SSID dev wifi list ifname wlan0 --rescan no") printf "5180 MHz:Cafe: Net\n2437 MHz:Cafe: Net\n5955 MHz:Cafe: Nett\n5745 MHz:Other\n" ;;
"-e no -g 802-11-wireless.band connection show Cafe profile") echo "${PINNED:-}" ;;
*) echo "STUB-CALLED: nmcli $*" >&2; exit 97 ;;
esac'

capture haseen-network-band
assert_status "band status" 0 "$STATUS"
assert_eq "bands of this SSID only, low to high" $'band\t2.4\navailable\t2.4 5\nselected\tauto' "$OUTPUT"
capture env PINNED=a haseen-network-band
assert_contains "pinned band read back" "$OUTPUT" $'selected\t5'

capture haseen-network-band 5 --dry-run
assert_status "pin dry-run" 0 "$STATUS"
assert_contains "pin modifies the active profile" "$OUTPUT" "DRYRUN: nmcli connection modify Cafe profile 802-11-wireless.band a"
assert_contains "pin reconnects" "$OUTPUT" "DRYRUN: nmcli connection up Cafe profile"
assert_dry_pure "band pin" "$OUTPUT"
capture env PINNED=a haseen-network-band auto --dry-run
assert_contains "auto clears the pin" "$OUTPUT" "DRYRUN: nmcli connection modify Cafe profile 802-11-wireless.band "
capture haseen-network-band auto --dry-run
assert_contains "auto when already automatic is a no-op" "$OUTPUT" "already auto"
assert_dry_pure "band no-op" "$OUTPUT"
capture haseen-network-band 6 --dry-run
assert_status "unavailable band refused" 1 "$STATUS"
assert_contains "refusal names the band" "$OUTPUT" "6 GHz is not available"
capture haseen-network-band 7
assert_status "unknown band is a usage error" 2 "$STATUS"
# iw escapes non-ASCII bytes and edge spaces; nmcli prints the raw name.
stub iw 'printf "Connected to 02:00:00:00:00:01 (on wlan0)\n\tSSID: \\x20Caf\\xc3\\xa9 \\xd9\\x85\\x5c\n\tfreq: 2437.0\n"'
stub nmcli 'case "$*" in
"-e no -g DEVICE,TYPE,STATE device status") printf "wlan0:wifi:connected\n" ;;
"-e no -g GENERAL.CONNECTION device show wlan0") echo "Cafe profile" ;;
"-e no -g FREQ,SSID dev wifi list ifname wlan0 --rescan no") printf "5180 MHz: Café م\\\\\n2437 MHz: Café م\\\\\n" ;;
"-e no -g 802-11-wireless.band connection show Cafe profile") echo "" ;;
*) echo "STUB-CALLED: nmcli $*" >&2; exit 97 ;;
esac'
capture haseen-network-band
assert_eq "an escaped non-ASCII SSID still finds its bands" $'band\t2.4\navailable\t2.4 5\nselected\tauto' "$OUTPUT"
stub nmcli 'exit 0'
capture haseen-network-band
assert_eq "no Wi-Fi connected prints nothing" "" "$OUTPUT"
capture haseen-network-band 5 --dry-run
assert_status "pin without Wi-Fi fails" 1 "$STATUS"

# --- the Wi-Fi QR card (plan 166) ------------------------------------------------
panel="$(cat "$PLUGIN/Panel.qml")"
assert_contains "the QR button shows only on a personal Wi-Fi network" "$panel" 'readonly property bool canShareWifi: networkManagerAvailable && kind === "wifi" && connectedWifiNetwork !== null && !isEnterprise(connectedWifiNetwork.security)'
assert_contains "the card reads the code with haseen network qr" "$panel" 'command: [root.binDir + "/haseen-network-qr", "--meta"]'
assert_contains "the password is read only on a click, for the shared interface" "$panel" 'pwProc.command = [binDir + "/haseen-network-qr", "--password", qrIface];'
assert_contains "another network closes the card" "$panel" 'onConnectedSsidChanged: closeQr()'
assert_contains "the code is one Shape path, not a Canvas" "$panel" 'path: Model.qrPath(root.qrRows, qrCode.module)'
assert_eq "the panel draws no Canvas and no layer" "" "$(grep -nE 'Canvas \{|layer\.enabled' "$PLUGIN/Panel.qml" || true)"
assert_eq "the debug hook never reads the password" "" "$(sed -n '/IpcHandler {/,/^    }/p' "$PLUGIN/Panel.qml" | grep -nE 'togglePassword|wifiPassword' || true)"

# --- haseen network qr: the join code and the password ---------------------------
sandbox network-qr
root="$SANDBOX/root"
mkdir -p "$root/sys/class/net/wlan0/wireless" "$root/sys/class/net/eth0"
stub ip '[ -n "$ROUTE_DEV" ] && echo "1.1.1.1 via 192.0.2.1 dev $ROUTE_DEV src 192.0.2.10 uid 1000"; exit 0'
# Fields one per line, as nmcli prints them with --escape no: ssid and hidden,
# then key-mgmt, psk and wep-key0. OPEN=1 is a profile without the
# 802-11-wireless-security setting, for which nmcli prints nothing at all.
stub nmcli 'case "$*" in
"-t -f DEVICE,TYPE,STATE device status") printf "eth0:ethernet:connected\nwlan1:wifi:connected\n" ;;
"--get-values GENERAL.CON-UUID device show wlan0"|"--get-values GENERAL.CON-UUID device show wlan1") echo "${UUID-u-1}" ;;
"--escape no --get-values 802-11-wireless.ssid,802-11-wireless.hidden connection show uuid u-1")
    printf "%s\n%s\n" "${SSID-Cafe;Net}" "${HIDDEN-no}" ;;
"--show-secrets --escape no --get-values 802-11-wireless-security.key-mgmt,802-11-wireless-security.psk,802-11-wireless-security.wep-key0 connection show uuid u-1")
    [ -n "${OPEN-}" ] || printf "%s\n%s\n%s\n" "${KM-wpa-psk}" "${PSK-pa:ss,w\\d}" "${WEP-}" ;;
*) echo "STUB-CALLED: nmcli $*" >&2; exit 97 ;;
esac'
# qrencode records the payload it was given on stdin and draws a 2x2 code.
stub qrencode 'cat >"$SANDBOX_QR"; printf "##  \n  ##\n"'
export SANDBOX_QR="$SANDBOX/payload"

capture env HASEEN_SYSROOT="$root" ROUTE_DEV=wlan0 haseen-network-qr --meta
assert_status "qr on wifi" 0 "$STATUS"
assert_eq "meta line, then the matrix" $'meta\twlan0\tWPA\tCafe;Net\n10\n01' "$OUTPUT"
assert_eq "the payload escapes ; , : and backslash" 'WIFI:T:WPA;S:Cafe\;Net;P:pa\:ss\,w\\d;;' "$(cat "$SANDBOX_QR")"
capture env HASEEN_SYSROOT="$root" ROUTE_DEV=eth0 haseen-network-qr
assert_eq "a wired default route falls back to the connected Wi-Fi, no meta by default" $'10\n01' "$OUTPUT"
capture env HASEEN_SYSROOT="$root" ROUTE_DEV=wlan0 HIDDEN=yes KM=none PSK= haseen-network-qr
assert_eq "an open hidden network" 'WIFI:T:nopass;S:Cafe\;Net;H:true;;' "$(cat "$SANDBOX_QR")"
capture env HASEEN_SYSROOT="$root" ROUTE_DEV=wlan0 OPEN=1 haseen-network-qr --meta
assert_status "a profile with no security setting is open" 0 "$STATUS"
assert_contains "and shares a nopass code" "$OUTPUT" $'meta\twlan0\tnopass\t'
assert_eq "an open profile as NetworkManager stores it" 'WIFI:T:nopass;S:Cafe\;Net;;' "$(cat "$SANDBOX_QR")"
capture env HASEEN_SYSROOT="$root" ROUTE_DEV=wlan0 OPEN=1 HIDDEN=yes haseen-network-qr
assert_eq "keeps its hidden flag" 'WIFI:T:nopass;S:Cafe\;Net;H:true;;' "$(cat "$SANDBOX_QR")"
capture env HASEEN_SYSROOT="$root" ROUTE_DEV=wlan0 OPEN=1 haseen-network-qr --password
assert_eq "and has no password" "This network has no password" "$OUTPUT"
capture env HASEEN_SYSROOT="$root" ROUTE_DEV=wlan0 KM=owe PSK= haseen-network-qr --meta
assert_status "an OWE (Enhanced Open) network" 0 "$STATUS"
assert_eq "joins as open" 'WIFI:T:nopass;S:Cafe\;Net;;' "$(cat "$SANDBOX_QR")"
capture env HASEEN_SYSROOT="$root" ROUTE_DEV=wlan0 KM=owe PSK= haseen-network-qr --password
assert_eq "OWE has no password" "This network has no password" "$OUTPUT"
capture env HASEEN_SYSROOT="$root" ROUTE_DEV=wlan0 KM=none PSK= WEP=abcde haseen-network-qr --meta
assert_contains "WEP is key-mgmt none with a wep-key" "$OUTPUT" $'meta\twlan0\tWEP\t'
assert_eq "WEP shares its key" 'WIFI:T:WEP;S:Cafe\;Net;P:abcde;;' "$(cat "$SANDBOX_QR")"
capture env HASEEN_SYSROOT="$root" ROUTE_DEV=wlan0 SSID='say "hi"' haseen-network-qr
assert_eq "a double quote is escaped" 'WIFI:T:WPA;S:say \"hi\";P:pa\:ss\,w\\d;;' "$(cat "$SANDBOX_QR")"

capture env HASEEN_SYSROOT="$root" ROUTE_DEV=wlan0 haseen-network-qr --password
assert_eq "--password prints the password only" 'pa:ss,w\d' "$OUTPUT"
capture env HASEEN_SYSROOT="$root" ROUTE_DEV=wlan0 KM=none PSK= haseen-network-qr --password
assert_status "an open network has no password" 1 "$STATUS"
assert_eq "and says so" "This network has no password" "$OUTPUT"
capture env HASEEN_SYSROOT="$root" ROUTE_DEV=wlan0 KM=wpa-eap haseen-network-qr
assert_status "enterprise refused" 1 "$STATUS"
assert_eq "enterprise says why" "Enterprise Wi-Fi cannot be shared with a QR code" "$OUTPUT"
capture env HASEEN_SYSROOT="$root" ROUTE_DEV=wlan0 PSK= haseen-network-qr
assert_eq "a secured profile without a stored password" "Could not read the Wi-Fi password" "$OUTPUT"
capture env HASEEN_SYSROOT="$root" ROUTE_DEV=wlan0 UUID=-- haseen-network-qr
assert_eq "no active profile" "No active Wi-Fi connection" "$OUTPUT"
capture env HASEEN_SYSROOT="$root" ROUTE_DEV=wlan0 SSID= haseen-network-qr
assert_eq "no SSID" "Could not read the Wi-Fi name" "$OUTPUT"
capture env OPEN=1 "$HASEEN_PATH/omarchy/bin/omarchy-network-password" wlan0
assert_eq "Omarchy's password command: an open profile" "This network has no password" "$OUTPUT"
capture env KM=owe PSK= "$HASEEN_PATH/omarchy/bin/omarchy-network-password" wlan0
assert_eq "Omarchy's password command: OWE has no password" "This network has no password" "$OUTPUT"
capture "$HASEEN_PATH/omarchy/bin/omarchy-network-password" wlan0
assert_eq "Omarchy's password command: WPA" 'pa:ss,w\d' "$OUTPUT"
capture haseen-network-qr --bogus
assert_status "an unknown option is a usage error" 2 "$STATUS"
capture haseen network qr --help
assert_contains "help says the password goes to stdout only" "$OUTPUT" "The password goes to stdout only"
capture env HASEEN_SYSROOT="$root" ROUTE_DEV=wlan0 "$HASEEN_PATH/omarchy/bin/omarchy-network-qr" --meta wlan0
assert_eq "Omarchy's command answers through haseen network qr" $'meta\twlan0\tWPA\tCafe;Net\n10\n01' "$OUTPUT"

# The real qrencode: the matrix is square and decodes back to the payload.
if [[ -x /usr/bin/qrencode && -x /usr/bin/zbarimg ]]; then
    command rm -f "$SANDBOX/stubs/qrencode"
    capture env HASEEN_SYSROOT="$root" ROUTE_DEV=wlan0 haseen-network-qr
    assert_status "real qrencode" 0 "$STATUS"
    size=$(head -n1 <<<"$OUTPUT" | tr -d '\n' | wc -c)
    assert_eq "a square matrix" "$size" "$(wc -l <<<"$OUTPUT")"
    assert_eq "with the quiet zone" "0000" "$(head -n1 <<<"$OUTPUT" | cut -c1-4)"
    # Each module as 4x4 pixels of a plain PBM, which zbarimg reads.
    {
        printf 'P1\n%d %d\n' $((size * 4)) $((size * 4))
        while IFS= read -r row; do
            line=$(sed 's/./& & & & /g' <<<"$row")
            printf '%s\n%s\n%s\n%s\n' "$line" "$line" "$line" "$line"
        done <<<"$OUTPUT"
    } >"$SANDBOX/qr.pbm"
    assert_eq "the code joins the network" 'QR-Code:WIFI:T:WPA;S:Cafe\;Net;P:pa\:ss\,w\\d;;' "$(zbarimg -q "$SANDBOX/qr.pbm" 2>/dev/null || true)"
fi
