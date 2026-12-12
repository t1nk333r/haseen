# shellcheck shell=bash
# haseen:covers bin/haseen-notification-send bin/haseen-plugin-settings bin/haseen-plugin-validate
# haseen:covers share/haseen/VERSION share/haseen/default/shell.json share/haseen/shell/Compat/**
# haseen:covers share/haseen/shell/Haseen/**
# haseen:covers share/haseen/shell/{Common,Commons,Modules,Services,Ui,Widgets}
# haseen:covers share/haseen/shell/lib/plugin.sh share/haseen/shell/plugin.schema.json
# haseen:covers share/haseen/shell/plugins/haseen.omarr/** tools/smoke-session.conf NOTICE.md
# haseen:covers share/haseen/shell/plugins/*/manifest.json
# Run through tests/run.sh: it sources tests/lib.sh, whose sandbox moves HOME
# off the live machine. Run directly, the fixtures land in the real ~/.config.
[[ -v TESTS_RUN ]] || { echo "run it as: tests/run.sh ${BASH_SOURCE[0]}" >&2; return 2 2>/dev/null || exit 2; }
# tests/test-omarr.sh — haseen.omarr (plan 097): the manifest (off by default,
# nothing in the default shell.json), naming and theme rules, the upstream
# model suite adapted to haseen, and the service, bar widget and panel in the
# real Quickshell engine against a scripted curl: upstream's legacy state
# directory used in place, the API key only in the 0600 header file, the
# notifications through `haseen notification send`, the live download card.
# Keys and addresses are fixture values on 127.0.0.1, never a real setup.

P="$HASEEN_PATH/shell/plugins/haseen.omarr"
M="$P/manifest.json"
QS_BIN=${QS_BIN:-/usr/bin/qs}
FIXTURE="fixture-sonarr-0123"
# A torrent's info hash, as qBittorrent names it.
TORRENT="0123456789abcdef0123456789abcdef01234567"
SEERR_FIXTURE="fixture-seerr-0789"
export FIXTURE

sandbox omarr

# --- manifest ---------------------------------------------------------------------
capture "$REPO/bin/haseen" plugin validate "$P"
assert_status "omarr manifest validates" 0 "$STATUS"
assert_eq "omarr id" "haseen.omarr" "$(jq -r .id "$M")"
assert_eq "omarr kinds" "service,bar-widget,panel" "$(jq -r '.kinds | join(",")' "$M")"
assert_eq "omarr provides" "omarr" "$(jq -r '.provides | join(",")' "$M")"
assert_eq "omarr defaults: no services, 30 s, 20 rows, comfortable, card on, debug off" "[]|30|20|comfortable|true|false" \
    "$(jq -r '.settings | [(.services.default | tojson), .pollSeconds.default, .pageSize.default, .density.default, .showProgressToast.default, .debugIpc.default] | map(tostring) | join("|")' "$M")"
assert_eq "omarr is off by default: not in the default shell.json" "" \
    "$(jq -r '[.bar.left, .bar.center, .bar.right, .services, (.plugins | keys)] | add | map(select(. == "haseen.omarr")) | .[]' "$HASEEN_PATH/default/shell.json")"
assert_contains "omarr LICENSE is upstream MIT" "$(cat "$P/LICENSE")" "Copyright (c) 2026 luccast"
assert_eq "omarr keeps UPSTREAM.md and the icons' notices" "yes" "$([[ -f $P/UPSTREAM.md && -f $P/icons/NOTICE && -f $P/icons/LICENSE-APACHE ]] && echo yes)"
assert_contains "NOTICE.md lists omarr" "$(cat "$REPO/NOTICE.md")" "share/haseen/shell/plugins/haseen.omarr/"
assert_contains "NOTICE.md lists the Apache-2.0 icons" "$(cat "$REPO/NOTICE.md")" "share/haseen/shell/plugins/haseen.omarr/icons/"

# --- naming and theme rules ---------------------------------------------------------
code() { (cd "$P" && grep -rnI --include='*.qml' --include='*.js' --include='*.json' --exclude-dir=tests -v -E '^\s*(//|#)' .); }
assert_eq "omarr code has no Omarchy commands or imports" "" \
    "$(code | grep -E 'qs\.(Commons|Ui)\b|OMARCHY_PATH|omarchy-|"omarchy"|"t1nk33r\.omarr"' || true)"
assert_eq "omarr QML has no hex colors" "" "$(grep -nE '"#[0-9a-fA-F]{3,8}"' "$P"/*.qml || true)"
assert_eq "omarr QML has no shader effects or endless animations" "" "$(grep -nE 'MultiEffect|layer\.effect|Animation\.Infinite' "$P"/*.qml | grep -v ':[0-9]*: *//' || true)"
assert_eq "every omarr Text is plain text" "" \
    "$(for f in "$P"/*.qml; do awk -v f="${f##*/}" '/^[[:space:]]*Text[[:space:]]*\{/ { open = FNR; plain = 0; depth = 0 } open { n = gsub(/\{/, "{"); m = gsub(/\}/, "}"); depth += n - m } open && /textFormat: Text.PlainText/ { plain = 1 } open && depth <= 0 && FNR > open - 1 && /\}/ { if (!plain) print f ":" open; open = 0 }' "$f"; done)"
assert_eq "the panel is lazy: no window of its own" "" "$(grep -nE '^\s*(PanelWindow|FloatingWindow|Window)\s*\{' "$P"/*.qml || true)"

# --- node suite -------------------------------------------------------------------------
NODE=$(command -v node || true)
if [[ -n $NODE ]]; then
    capture "$NODE" "$P/tests/Model.test.js"
    assert_status "omarr Model.test.js" 0 "$STATUS"
    ((STATUS == 0)) || printf '%s\n' "$OUTPUT" | tail -20 >&2
else
    echo "  skip: node not installed (omarr model suite)" >&2
fi

# --- the plugin in the real Quickshell engine ----------------------------------------
if [[ ! -x $QS_BIN ]] || ! command -v dbus-run-session >/dev/null; then
    echo "  skip: Quickshell not installed; omarr engine scenarios not run" >&2
    [[ ${HASEEN_REQUIRE_ENGINE:-0} != 1 ]] || assert_eq "omarr: required engine prerequisite" available unavailable
else
    LOG="$SANDBOX/curl.log"
    NOTES="$SANDBOX/notify.log"
    FIX="$SANDBOX/fixtures"
    mkdir -p "$FIX"
    cp "$P/tests/fixtures/sonarr-queue.json" "$FIX/sonarr-queue.json"
    printf '{"appName":"Sonarr","version":"4.0.9"}' >"$FIX/status.json"
    printf '{"queue":{"paused":false,"speed":"3.1 M","kbpersec":"3174","timeleft":"0:04:12","noofslots":1,"slots":[{"nzo_id":"SABnzbd_nzo_1","filename":"Fixture.Show.S01E02","status":"Downloading","mb":"1000","mbleft":"580","percentage":"42","timeleft":"0:04:12"}]}}' >"$FIX/sab-queue.json"
    printf '{"history":{"slots":[]}}' >"$FIX/sab-history.json"
    printf '[{"hash":"%s","name":"Fixture.Torrent","state":"stalledUP","progress":1,"dlspeed":0,"upspeed":0,"eta":0,"size":1000}]' "$TORRENT" >"$FIX/qbit-torrents.json"
    cp "$P/tests/fixtures/seerr-requests.json" "$FIX/seerr-requests.json"
    # The same list after a new request arrives, swapped in by the probe.
    jq '.pageInfo.results = 4 | .results = [{id: 11, status: 1, type: "movie", is4k: false,
        media: {tmdbId: 27205, mediaType: "movie"}, seasons: [], requestedBy: {displayName: "Carol"}}] + .results' \
        "$FIX/seerr-requests.json" >"$FIX/seerr-requests-new.json"
    # Every request: the waiting ones and two answered, one on its way and
    # one declined.
    jq '.pageInfo.results = 551 | .results += [
        {id: 5, status: 2, type: "movie", media: {tmdbId: 550, status: 3}, requestedBy: {displayName: "dana"}},
        {id: 4, status: 3, type: "tv", media: {tmdbId: 1396, status: 1}, seasons: [{seasonNumber: 1}]}]' \
        "$FIX/seerr-requests.json" >"$FIX/seerr-all.json"
    # Discover and search pages: a person and a title Seerr has are listed
    # but never requested; upcoming series fail, upcoming movies still show.
    jq -n '{page: 1, totalPages: 3, results: [
        {id: 1507696, mediaType: "movie", title: "Apocalypse Z", releaseDate: "2026-10-09", posterPath: "/az.jpg", voteAverage: 6.53},
        {id: 287, mediaType: "person", name: "Brad Pitt"},
        {id: 1399, mediaType: "tv", name: "Game of Thrones", firstAirDate: "2011-04-17", mediaInfo: {status: 5}}]}' >"$FIX/seerr-trending.json"
    jq -n '{page: 1, totalPages: 1, results: [
        {id: 2, mediaType: "movie", title: "Later", releaseDate: "2026-12-16"},
        {id: 1, mediaType: "movie", title: "Sooner", releaseDate: "2026-11-01"}]}' >"$FIX/seerr-movies.json"
    jq -n '{page: 1, totalPages: 1, results: [{id: 603, mediaType: "movie", title: "The Matrix", releaseDate: "1999-03-30", mediaInfo: {status: 2}}]}' >"$FIX/seerr-search.json"
    export CURL_LOG="$LOG" CURL_FIX="$FIX" NOTIFY_LOG="$NOTES"
    stub curl 'url="" body="" out=""
prev=""
for a in "$@"; do
    case "$prev" in --data-binary) body="${a#@}" ;; -o) out="$a" ;; esac
    prev="$a"
    url="$a"
done
printf "%s\n" "$*" >>"$CURL_LOG"
case "$url" in
*/api/v3/system/status) cat "$CURL_FIX/status.json"; printf "\n200" ;;
*/api/v3/queue*) cat "$CURL_FIX/sonarr-queue.json"; printf "\n200" ;;
*/api/v3/calendar*) printf "[]\n200" ;;
*/api/v3/history*) printf "{\"records\":[]}\n200" ;;
*/api)
    if grep -q "mode=history" "$body" 2>/dev/null; then cat "$CURL_FIX/sab-history.json"; else cat "$CURL_FIX/sab-queue.json"; fi
    printf "\n200" ;;
*/api/v2/torrents/info*) cat "$CURL_FIX/qbit-torrents.json"; printf "\n200" ;;
*/api/v2/transfer/info) printf "{\"dl_info_speed\":0,\"up_info_speed\":0}\n200" ;;
*/api/v2/torrents/delete) printf "body %s\n" "$(cat "$body")" >>"$CURL_LOG"; printf "Ok.\n200" ;;
*/api/v1/status) printf "{\"version\":\"3.5.1\"}\n200" ;;
*/api/v1/request/*/approve|*/api/v1/request/*/decline) printf "{}\n200" ;;
*/api/v1/request\?*filter=pending*) cat "$CURL_FIX/seerr-requests.json"; printf "\n200" ;;
*/api/v1/request\?*) cat "$CURL_FIX/seerr-all.json"; printf "\n200" ;;
*/api/v1/request) printf "create %s\n" "$(cat "$body")" >>"$CURL_LOG"; printf "{}\n201" ;;
*/api/v1/discover/trending\?*) cat "$CURL_FIX/seerr-trending.json"; printf "\n200" ;;
*/api/v1/discover/movies/upcoming\?*) cat "$CURL_FIX/seerr-movies.json"; printf "\n200" ;;
*/api/v1/discover/tv/upcoming\?*) printf "\n500" ;;
*/api/v1/search\?*) cat "$CURL_FIX/seerr-search.json"; printf "\n200" ;;
*/imageproxy/tmdb/t/p/w154/*) [ -n "$out" ] && printf poster >"$out"; printf "\n200" ;;
*/api/v1/movie/603) printf "{\"title\":\"The Matrix\",\"releaseDate\":\"1999-03-30\",\"posterPath\":\"/m603.jpg\"}\n200" ;;
*/api/v1/movie/550) printf "{\"title\":\"Fight Club\",\"releaseDate\":\"1999-10-15\"}\n200" ;;
*/api/v1/tv/1396) printf "{\"name\":\"Breaking Bad\",\"firstAirDate\":\"2008-01-20\"}\n200" ;;
*/api/v1/movie/27205) printf "{\"title\":\"Inception\",\"releaseDate\":\"2010-07-15\"}\n200" ;;
*/api/v1/tv/1399) printf "{\"name\":\"Game of Thrones\",\"firstAirDate\":\"2011-04-17\"}\n200" ;;
*) printf "\n404" ;;
esac'
    # The download card's sender: prints an id, then waits like notify-send -A.
    # An event toast (its action is Open) answers as one that expired unclicked.
    stub notify-send 'printf "%s\n" "$*" >>"$NOTIFY_LOG"
for a in "$@"; do [ "$a" = "exec=Open" ] && { echo 8; exit 0; }; done
for a in "$@"; do [ "$a" = "-A" ] && { echo 7; exec sleep 30; }; done
for a in "$@"; do [ "$a" = "-p" ] && echo 7; done
exit 0'

    legacy="$HOME/.local/state/omarchy/omarr"
    mkdir -p "$legacy" && chmod 700 "$legacy"
    printf '{"svc-1":{"apiKey":"%s"},"svc-4":{"apiKey":"%s"}}\n' "$FIXTURE" "$SEERR_FIXTURE" >"$legacy/credentials.json"
    chmod 600 "$legacy/credentials.json"
    mkdir -p "$XDG_CONFIG_HOME/haseen"
    jq -n '{plugins: {"haseen.omarr": {settings: {debugIpc: true, pollSeconds: 60, services: [
        {id: "svc-1", kind: "sonarr", name: "Sonarr", url: "http://127.0.0.1:8989"},
        {id: "svc-2", kind: "sabnzbd", name: "SABnzbd", url: "http://127.0.0.1:8080"},
        {id: "svc-3", kind: "qbittorrent", name: "qBittorrent", url: "http://127.0.0.1:8081"},
        {id: "svc-4", kind: "seerr", name: "Seerr", url: "http://127.0.0.1:5055"}]}}}}' >"$XDG_CONFIG_HOME/haseen/shell.json"

    harness="$SANDBOX/shell"
    mkdir -p "$harness"
    for module in Haseen Compat Ui Commons; do
        ln -s "$HASEEN_PATH/shell/$module" "$harness/$module"
    done
    ln -s "$HASEEN_PATH/shell/plugins" "$harness/plugins"
    cat >"$harness/shell.qml" <<EOF
import QtQuick
import Quickshell
import qs.Haseen
import "plugins/haseen.omarr/Model.js" as Model

ShellRoot {
    id: probe

    property var svc: null
    property var widget: null
    property int held: 0
    property var panel: null
    property int step: 0
    property int ticks: 0
    property var seen: ({})

    function make(file: string, props: var): var {
        const c = Qt.createComponent("file://$P/" + file);
        const o = c.createObject(win.contentItem, props);
        if (!o)
            console.log("RESULT " + JSON.stringify({ error: file + ": " + c.errorString() }));
        return o;
    }

    function up(): bool {
        return svc.snapshots.length === 4 && svc.snapshots.every(s => s.health === "up");
    }

    // The first item below (or at) item that has the property, else null.
    function find(item: var, prop: string): var {
        if (item[prop] !== undefined)
            return item;
        for (let i = 0; i < item.children.length; i++) {
            const hit = probe.find(item.children[i], prop);
            if (hit)
                return hit;
        }
        return null;
    }

    // How many items below item have the property set.
    function count(item: var, prop: string): int {
        let n = item[prop] === true ? 1 : 0;
        for (let i = 0; i < item.children.length; i++)
            n += probe.count(item.children[i], prop);
        return n;
    }

    // The texts shown below item that match re, in order.
    function shown(item: var, re: var, out: var): var {
        if (item.visible && typeof item.text === "string" && re.test(item.text))
            out.push(item.text);
        for (let i = 0; i < item.children.length; i++)
            probe.shown(item.children[i], re, out);
        return out;
    }

    // Where each scroll mark (2 px, with a view) sits: "end" on its view's
    // right edge, else its x and the view's width.
    function marks(item: var, out: var): var {
        for (let i = 0; i < item.children.length; i++) {
            const c = item.children[i];
            if (c.view && c.width === 2)
                out.push(c.x === c.view.width - c.width ? "end" : "x=" + c.x + "/" + c.view.width);
            probe.marks(c, out);
        }
        return out;
    }

    FloatingWindow {
        id: win

        visible: true
        implicitWidth: 900
        implicitHeight: 720
    }

    // haseen:ui-timeout
    Timer {
        interval: 100
        repeat: true
        running: true
        onTriggered: {
            if (++probe.ticks > 300) {
                console.log("RESULT " + JSON.stringify({ error: "timeout at step " + probe.step, seen: probe.seen,
                    snaps: probe.svc ? probe.svc.snapshots.map(s => s.id + ":" + s.health) : [] }));
                Qt.quit();
                return;
            }
            if (!probe.svc) {
                if (!Plugins.registry["haseen.omarr"])
                    return;
                probe.svc = probe.make("Service.qml", { pluginId: "haseen.omarr", settings: Qt.binding(() => Plugins.settingsFor("haseen.omarr")) });
                Plugins.registerRole("omarr", "haseen.omarr", probe.svc);
                return;
            }
            const s = probe.svc;
            if (probe.step === 0 && s.dirsReady && probe.up() && s.progressNoteId !== "" && s.reqQueue.length === 0) {
                probe.widget = probe.make("Widget.qml", { pluginId: "haseen.omarr" });
                probe.panel = probe.make("Panel.qml", { pluginId: "haseen.omarr", width: 880, height: 700 });
                probe.seen.loaded = { stateDir: s.stateDir, statusText: s.statusText, badge: s.badgeCount, urgent: s.badgeUrgent,
                    bar: probe.widget.text, glyph: probe.widget.glyph !== "", panelOpen: s.panelOpen,
                    downloads: s.nowFeed.downloadingCount, job: s.progressJob ? s.progressJob.title : "", noteId: s.progressNoteId,
                    sonarr: s.snapshots[0].statusText, queue: s.snapshots[0].queue.length };
                probe.panel.showSettings = true;
                // An event notification: the notification server keeps it,
                // so the bar badge must not count it.
                s.sendToast({ type: "grabbed", serviceName: "Sonarr", body: "Fixture Show" }, s.services[0]);
                probe.step = 1;
            } else if (probe.step === 1) {
                probe.seen.toast = { bar: probe.widget.text, badge: s.badgeCount, unread: typeof s.unreadCount };
                probe.seen.settings = { loaded: !!probe.panel.children };
                probe.panel.showSettings = false;
                probe.panel.detailId = "svc-1";
                probe.step = 2;
            } else if (probe.step === 2) {
                probe.seen.marks = probe.marks(probe.panel, []).join(",");
                probe.panel.detailId = "svc-3";
                probe.step = 3;
            } else if (probe.step === 3) {
                // Removing a torrent from its row: the first click asks, the
                // second removes and keeps the files, the one beside it
                // deletes them too; "all" is never sent.
                const d = probe.find(probe.panel, "removeTorrent");
                if (!d || d.queue.length === 0)
                    return;
                const rm = {};
                rm.rows = d.queue.length;
                d.removeTorrent("$TORRENT", false);
                rm.asked = d.confirmId;
                rm.confirming = probe.count(probe.panel, "confirming");
                d.confirmId = "";
                rm.canceled = d.confirmId;
                d.removeTorrent("$TORRENT", false);
                d.removeTorrent("$TORRENT", false);
                rm.after = d.confirmId;
                d.removeTorrent("$TORRENT", true);
                d.removeTorrent("$TORRENT", true);
                d.removeTorrent("all", true);
                d.removeTorrent("all", true);
                s.runControl("svc-3", "remove-item", "all");
                probe.seen.remove = rm;
                probe.step = 4;
            } else if (probe.step === 4 && s.reqQueue.length === 0 && s.currentReq === null) {
                probe.panel.detailId = "svc-4";
                probe.step = 5;
            } else if (probe.step === 5) {
                // Seerr's requests: the waiting ones named by their lookups,
                // approve at once, decline asks first, and only a request id
                // is sent; the answered ones below, with their state.
                const d = probe.find(probe.panel, "declineRequest");
                if (!d || d.pending.length === 0 || d.answered.length === 0)
                    return;
                const snap = s.snapshots.find(x => x.id === "svc-4");
                const rq = { titles: d.pending.map(r => r.title).join("|"), lines: d.pending.map(r => Model.requestLine(r, null)).join("|"),
                    answered: d.answered.map(r => r.title + ": " + Model.requestLine(r, null)).join("|"),
                    fleet: Model.fleetLine(snap, null), status: snap.statusText, tab: d.tab };
                d.approveRequest("9");
                d.declineRequest("7");
                rq.asked = d.confirmId;
                rq.confirming = probe.count(probe.panel, "confirming");
                d.confirmId = "";
                rq.canceled = d.confirmId;
                d.declineRequest("7");
                d.declineRequest("7");
                rq.after = d.confirmId;
                d.declineRequest("all");
                d.declineRequest("all");
                s.runControl("svc-4", "approve-item", "1/approve");
                probe.seen.requests = rq;
                d.showTab("trending");
                probe.step = 6;
            } else if (probe.step === 6) {
                // TRENDING: asked for when shown; a title Seerr lacks is
                // requested on the second click, once.
                const d = probe.find(probe.panel, "declineRequest");
                const b = s.seerrBrowse;
                if (b.tab !== "trending" || b.state !== "ok")
                    return;
                const tr = { titles: d.results.map(r => r.title).join("|"), lines: d.results.map(r => Model.seerrMediaLine(r, null, "")).join("|"),
                    requestable: d.results.map(r => r.requestable).join(","), page: b.page + "/" + b.pages };
                // The page sorted by each key, a second click reversing it;
                // the key shown carries its arrow.
                const order = () => d.results.map(r => r.title).join("|");
                const sorted = [];
                for (const key of ["name", "name", "rating", "rating", "year", "year"]) {
                    s.sortSeerr(key);
                    sorted.push(key + (s.seerrSort.ascending ? "+" : "-") + "=" + order());
                }
                tr.sorted = sorted.join(" ");
                tr.arrows = probe.shown(probe.panel, /[\u2191\u2193]/, []).join(",");
                s.sortSeerr("seerr");
                tr.seerr = order() + "|" + probe.shown(probe.panel, /[\u2191\u2193]/, []).length;
                d.requestMedia("movie:1507696");
                tr.asked = d.confirmMedia;
                tr.confirming = probe.count(probe.panel, "confirming");
                d.requestMedia("movie:1507696");
                tr.after = d.confirmMedia;
                tr.sending = s.seerrAskedFor("svc-4", "movie:1507696");
                s.runControl("svc-4", "request-media", "movie:1507696");
                s.runControl("svc-4", "request-media", "person:287");
                s.runControl("svc-4", "request-media", "movie:0");
                probe.seen.trending = tr;
                probe.step = 7;
            } else if (probe.step === 7 && s.seerrAskedFor("svc-4", "movie:1507696") === "requested") {
                const d = probe.find(probe.panel, "declineRequest");
                probe.seen.made = { line: Model.seerrMediaLine(d.results[0], null, "requested"), rows: probe.count(probe.panel, "canRequest") };
                d.showTab("upcoming");
                probe.step = 8;
            } else if (probe.step === 8) {
                // UPCOMING: movies and series as one list; the series failed.
                const d = probe.find(probe.panel, "declineRequest");
                const b = s.seerrBrowse;
                if (b.tab !== "upcoming" || b.state !== "ok")
                    return;
                probe.seen.upcoming = { titles: d.results.map(r => r.title).join("|") };
                d.showTab("search");
                probe.find(d, "placeholderText").text = "the matrix (1999)!";
                d.search();
                probe.step = 9;
            } else if (probe.step === 9) {
                const d = probe.find(probe.panel, "declineRequest");
                const b = s.seerrBrowse;
                if (b.tab !== "search" || b.state !== "ok")
                    return;
                probe.seen.search = { titles: d.results.map(r => r.title).join("|"), lines: d.results.map(r => Model.seerrMediaLine(r, null, "")).join("|"),
                    query: b.query };
                Quickshell.execDetached(["cp", "$FIX/seerr-requests-new.json", "$FIX/seerr-requests.json"]);
                probe.step = 10;
            } else if (probe.step === 10) {
                // A request arrives: the next poll notifies it, by its title.
                const fresh = s.snapshots.find(x => x.id === "svc-4").pending.find(r => r.id === "11");
                if (fresh && s.reqQueue.length === 0 && s.currentReq === null) {
                    probe.seen.fresh = { title: fresh.title, total: s.snapshots.find(x => x.id === "svc-4").pendingTotal };
                    probe.panel.detailId = "";
                    probe.panel.destroy();
                    probe.step = 11;
                } else if (s.reqQueue.length === 0 && s.currentReq === null && ++probe.held % 5 === 0) {
                    s.forcePoll();
                }
            } else if (probe.step === 11 && !s.panelOpen) {
                probe.seen.closed = { panelOpen: s.panelOpen };
                // Turning the card off closes it: its sender is stopped.
                s.persistSettings({ showProgressToast: false });
                probe.step = 12;
            } else if (probe.step === 12 && s.progressNoteId === "" && s.settingsWriting === null && s.settingsWrites.length === 0) {
                probe.seen.cardOff = { noteId: s.progressNoteId, dismissed: s.progressDismissedKey };
                console.log("RESULT " + JSON.stringify(probe.seen));
                Qt.quit();
            }
        }
    }
}
EOF
    capture env QT_QPA_PLATFORM=offscreen QT_QPA_PLATFORMTHEME='' QT_QUICK_BACKEND=software QT_NO_XDG_DESKTOP_PORTAL=1 \
        timeout 60 dbus-run-session --config-file="$REPO/tools/smoke-session.conf" -- "$QS_BIN" -p "$harness"
    result="$(sed -n 's/^.*RESULT //p' <<<"$OUTPUT" | tail -n1)"
    [[ -n $result ]] || _fail "omarr engine produced no result" "$OUTPUT"
    r() { jq -r "$1" <<<"${result:-"{}"}"; }
    assert_eq "engine: no error" "null" "$(r .error)"
    assert_eq "engine: upstream's state directory used in place" "$legacy" "$(r .loaded.stateDir)"
    assert_eq "engine: the legacy credentials were not moved" "yes" "$([[ -f $legacy/credentials.json && ! -e $XDG_STATE_HOME/haseen/omarr ]] && echo yes || echo no)"
    assert_eq "engine: Sonarr identified with the stored key" "Sonarr 4.0.9" "$(r .loaded.sonarr)"
    assert_eq "engine: one download running" "1" "$(r .loaded.downloads)"
    assert_eq "engine: the bar badge counts it" "1|false|1|true" "$(r '[.loaded.badge, .loaded.urgent, .loaded.bar, .loaded.glyph] | map(tostring) | join("|")')"
    assert_eq "engine: an open panel tells the service" "true" "$(r .loaded.panelOpen)"
    assert_eq "engine: the download card follows the job" "Fixture.Show.S01E02|7" "$(r '[.loaded.job, .loaded.noteId] | join("|")')"
    assert_contains "engine: the card is a waiting haseen notification with the client's icon" "$(cat "$NOTES")" "-a omARR -u low -i $harness/plugins/haseen.omarr/icons/sabnzbd.svg -t 0 -p -A exec=Hide -- Fixture.Show.S01E02 42% · 3.1 MB/s · 4m left · SABnzbd"
    assert_eq "engine: the scroll marks sit on their views' right edge" "end,end,end" "$(r .marks)"
    assert_eq "engine: a torrent's remove asks first, on its row, and can be canceled" "1|$TORRENT|1|" \
        "$(r '[.remove.rows, .remove.asked, .remove.confirming, .remove.canceled] | map(tostring) | join("|")')"
    assert_eq "engine: the second click removes it" "" "$(r .remove.after)"
    # No login asked for, so no cookie jar: the delete still goes out.
    assert_eq "engine: removed once keeping the files, once deleting them, never all" \
        "body hashes=$TORRENT&deleteFiles=false|body hashes=$TORRENT&deleteFiles=true" "$(grep '^body hashes=' "$LOG" | paste -sd'|')"
    assert_eq "engine: each removal posted to torrents/delete without a cookie" "2|0" \
        "$(grep -c ':8081/api/v2/torrents/delete' "$LOG")|$(grep ':8081/api/v2/torrents/delete' "$LOG" | grep -c -- ' -b ')"
    assert_eq "engine: Seerr's waiting requests named by their lookups, newest first" "Game of Thrones (2011)|The Matrix (1999)|requests" "$(r '[.requests.titles, .requests.tab] | join("|")')"
    assert_eq "engine: each says what was asked for and by whom" "Seasons 1, 2 · 4K · by bob|Movie · by Alice" "$(r .requests.lines)"
    assert_eq "engine: the answered ones below, with their state" "Fight Club (1999): Processing · Movie · by dana|Breaking Bad (2008): Declined · Season 1" "$(r .requests.answered)"
    assert_eq "engine: the fleet row counts them, the detail shows the version" "3 pending|3.5.1" "$(r '[.requests.fleet, .requests.status] | join("|")')"
    assert_eq "engine: a decline asks first, on its row, and can be canceled" "7|1|" "$(r '[.requests.asked, .requests.confirming, .requests.canceled] | map(tostring) | join("|")')"
    assert_eq "engine: the second click declines it" "" "$(r .requests.after)"
    assert_eq "engine: approved once, declined once, nothing else" "1|1|0" \
        "$(grep -c -- '-X POST.*:5055/api/v1/request/9/approve' "$LOG")|$(grep -c -- '-X POST.*:5055/api/v1/request/7/decline' "$LOG")|$(grep -cE ':5055/api/v1/request/(all|1)/' "$LOG")"
    assert_eq "engine: every keyed Seerr request carries the header, the status and the posters need none" "" \
        "$(grep ':5055/' "$LOG" | grep -v -e ':5055/api/v1/status' -e ':5055/imageproxy/' | grep -v -- "-H @$XDG_CACHE_HOME/haseen/omarr/header.txt" || true)"
    assert_eq "engine: each title is looked up once, though both lists hold it" "1|1" "$(grep -c ':5055/api/v1/movie/603' "$LOG")|$(grep -c ':5055/api/v1/tv/1399' "$LOG")"
    assert_contains "engine: a request's poster comes through Seerr's image proxy" "$(cat "$LOG")" ":5055/imageproxy/tmdb/t/p/w154/m603.jpg"
    assert_eq "engine: and no image request carries the key" "" "$(grep ':5055/imageproxy/' "$LOG" | grep -e header.txt -e X-Api-Key || true)"
    assert_eq "engine: TRENDING lists movies and series, never people" "Apocalypse Z|Game of Thrones|1/3" "$(r '[.trending.titles, .trending.page] | join("|")')"
    assert_eq "engine: each with its kind, year, state and rating" "Movie · 2026 · ★ 6.5|Series · 2011 · Available" "$(r .trending.lines)"
    assert_eq "engine: only a title Seerr lacks can be requested" "true,false" "$(r .trending.requestable)"
    assert_eq "engine: the page sorts by name, rating and year, each reversed on a second click, unrated last" \
        "name+=Apocalypse Z|Game of Thrones name-=Game of Thrones|Apocalypse Z rating-=Apocalypse Z|Game of Thrones rating+=Apocalypse Z|Game of Thrones year-=Apocalypse Z|Game of Thrones year+=Game of Thrones|Apocalypse Z" \
        "$(r .trending.sorted)"
    assert_eq "engine: the key shown carries its arrow" "YEAR ↑" "$(r .trending.arrows)"
    assert_eq "engine: Seerr's own order comes back, with no arrow" "Apocalypse Z|Game of Thrones|0" "$(r .trending.seerr)"
    assert_eq "engine: a request asks first, on its row" "movie:1507696|1|" "$(r '[.trending.asked, .trending.confirming, .trending.after] | map(tostring) | join("|")')"
    assert_eq "engine: the second click sends it" "sending" "$(r .trending.sending)"
    assert_eq "engine: sent once, as JSON, with the key's header" "1|1" \
        "$(grep -c '^create {"mediaType":"movie","mediaId":1507696}$' "$LOG")|$(grep -- '-X POST.*:5055/api/v1/request$' "$LOG" | grep -- '-H Content-Type: application/json' | grep -c -- "-H @$XDG_CACHE_HOME/haseen/omarr/header.txt")"
    assert_eq "engine: nothing else was requested" "1" "$(grep -c '^create ' "$LOG")"
    assert_eq "engine: the row says it was requested, and asks no more" "Movie · 2026 · Requested · ★ 6.5|0" "$(r '[.made.line, .made.rows] | map(tostring) | join("|")')"
    assert_eq "engine: UPCOMING is soonest first, though the series failed" "Sooner|Later" "$(r .upcoming.titles)"
    assert_contains "engine: SEARCH sends the words encoded" "$(cat "$LOG")" ":5055/api/v1/search?query=the%20matrix%20%281999%29%21&page=1"
    assert_eq "engine: and lists what it found" "The Matrix|Movie · 1999 · Requested|the matrix (1999)!" "$(r '[.search.titles, .search.lines, .search.query] | join("|")')"
    assert_eq "engine: a new request is listed by its title" "Inception (2010)|4" "$(r '[.fresh.title, .fresh.total] | map(tostring) | join("|")')"
    assert_contains "engine: and notified, with Seerr's icon" "$(cat "$NOTES")" "-a omARR -u low -i $harness/plugins/haseen.omarr/icons/seerr.svg -p -A exec=Open -- New request on Seerr Inception (2010) · Carol"
    assert_eq "engine: the requests found at start, the answered ones and the panel's own are not notified" "1" "$(grep -c 'New request on Seerr' "$NOTES")"
    assert_not_contains "engine: Seerr's key never reached an argv" "$(cat "$LOG")" "$SEERR_FIXTURE"
    assert_contains "engine: an event goes to the notification server" "$(cat "$NOTES")" "-a omARR -u low -i $harness/plugins/haseen.omarr/icons/sonarr.svg -p -A exec=Open -- Sonarr grabbed Fixture Show"
    assert_eq "engine: the bar badge does not count it, the server keeps it" "1|1|undefined" "$(r '[.toast.bar, .toast.badge, .toast.unread] | map(tostring) | join("|")')"
    assert_eq "engine: the feed carries no unread tally" "false|true" "$(jq -r '[has("unreadCount"), has("badgeCount")] | map(tostring) | join("|")' "$legacy/feed.json" 2>&1)"
    assert_eq "engine: a closed panel tells the service" "false" "$(r .closed.panelOpen)"
    assert_eq "engine: turning the card off closes it without hiding the job" "|" "$(r '[.cardOff.noteId, .cardOff.dismissed] | join("|")')"
    assert_eq "engine: the setting was saved" "false" "$(jq -r '.plugins["haseen.omarr"].settings.showProgressToast' "$XDG_CONFIG_HOME/haseen/shell.json")"
    assert_eq "engine: saving kept the fleet in shell.json" "4" "$(jq -r '.plugins["haseen.omarr"].settings.services | length' "$XDG_CONFIG_HOME/haseen/shell.json")"
    assert_not_contains "engine: the API key never reached an argv" "$(cat "$LOG")" "$FIXTURE"
    assert_not_contains "engine: nor shell.json" "$(cat "$XDG_CONFIG_HOME/haseen/shell.json")" "$FIXTURE"
    assert_contains "engine: the key travels in the private header file" "$(cat "$LOG")" "-H @$XDG_CACHE_HOME/haseen/omarr/header.txt"
    # The first poll waits for credentials.json: none of Sonarr's requests
    # goes out without its key (CI once saw all four of them bare).
    assert_eq "engine: every Sonarr request carries the header" "" "$(grep ':8989/' "$LOG" | grep -v -- "-H @$XDG_CACHE_HOME/haseen/omarr/header.txt" || true)"
    assert_eq "engine: the cache directory is private" "700" "$(stat -c %a "$XDG_CACHE_HOME/haseen/omarr")"
    assert_eq "engine: no QML warnings" "" "$(grep -E 'ReferenceError|TypeError|is not defined|Cannot read property|Unable to assign|Binding loop|Cannot anchor|Cannot open|haseen.omarr/.*(error|warning)' <<<"$OUTPUT" || true)"

    # Fail closed: a credentials file that cannot be read stops polling
    # instead of sending the requests without their keys; repairing it in
    # place starts polling again, with the header.
    printf 'not json\n' >"$legacy/credentials.json"
    : >"$LOG"
    # Run by the probe to repair the file in place (the key stays in env),
    # keeping the bytes it found there.
    repair="$SANDBOX/repair-creds.sh"
    printf '%s\n' "cp -- '$legacy/credentials.json' '$SANDBOX/creds-before-repair'" >"$repair"
    printf '%s\n' "printf '{\"svc-1\":{\"apiKey\":\"%s\"}}\\n' \"\$FIXTURE\" >'$legacy/credentials.json'" >>"$repair"
    # The permission step needs a reader that permissions stop: not root.
    denied=true
    [[ $(id -u) != 0 ]] || { denied=false; echo "  skip: running as root; the unreadable-credentials step is not run" >&2; }
    harness2="$SANDBOX/shell-creds"
    mkdir -p "$harness2"
    for module in Haseen Compat Ui Commons plugins; do
        ln -s "$harness/$module" "$harness2/$module"
    done
    cat >"$harness2/shell.qml" <<EOF
import QtQuick
import Quickshell
import qs.Haseen

ShellRoot {
    id: probe

    property var svc: null
    property int step: 0
    property int ticks: 0
    property int held: 0
    property var seen: ({})
    // A second fixture value, offered while the file cannot be read.
    readonly property string refused: "fixture-other-0456"

    // haseen:ui-timeout
    Timer {
        interval: 100
        repeat: true
        running: true
        onTriggered: {
            if (++probe.ticks > 300) {
                console.log("RESULT " + JSON.stringify({ error: "timeout at step " + probe.step, seen: probe.seen }));
                Qt.quit();
                return;
            }
            if (!probe.svc) {
                if (!Plugins.registry["haseen.omarr"])
                    return;
                const c = Qt.createComponent("file://$P/Service.qml");
                probe.svc = c.createObject(probe, { pluginId: "haseen.omarr", settings: Qt.binding(() => Plugins.settingsFor("haseen.omarr")) });
                return;
            }
            const s = probe.svc;
            if (probe.step === 0 && s.dirsReady && s.credsState === "error" && s.services.length === 4) {
                // What would queue requests and write keys: opening the panel,
                // editing a service with a new key.
                s.panelOpen = true;
                s.updateService("svc-1", {}, { apiKey: probe.refused });
                probe.step = 1;
            } else if (probe.step === 1) {
                // Hold 2 s: long enough for the polls that would have run.
                if (++probe.held < 20)
                    return;
                probe.seen.broken = { credsState: s.credsState, ready: s.ready, queued: s.reqQueue.length,
                    status: s.statusText };
                Quickshell.execDetached(["sh", "$repair"]);
                probe.step = 2;
            } else if (probe.step === 2 && s.credsState === "ok" && s.snapshots.length === 4 && s.snapshots[0].health === "up"
                && s.reqQueue.length === 0 && s.currentReq === null) {
                // Only once the repaired poll has drained (the open panel's
                // wanted/missing is queued last): the permission step below
                // drops whatever is still queued.
                probe.seen.repaired = { credsState: s.credsState, sonarr: s.snapshots[0].statusText };
                if (!$denied) {
                    console.log("RESULT " + JSON.stringify(probe.seen));
                    Qt.quit();
                    return;
                }
                Quickshell.execDetached(["chmod", "000", "$legacy/credentials.json"]);
                probe.step = 3;
            } else if (probe.step === 3 && s.credsState === "error") {
                probe.seen.denied = { why: s.credsWhy, ready: s.ready };
                Quickshell.execDetached(["chmod", "600", "$legacy/credentials.json"]);
                probe.step = 4;
            } else if (probe.step === 4 && s.credsState === "ok") {
                probe.seen.restored = { ready: s.ready };
                console.log("RESULT " + JSON.stringify(probe.seen));
                Qt.quit();
            }
        }
    }
}
EOF
    capture env QT_QPA_PLATFORM=offscreen QT_QPA_PLATFORMTHEME='' QT_QUICK_BACKEND=software QT_NO_XDG_DESKTOP_PORTAL=1 \
        timeout 60 dbus-run-session --config-file="$REPO/tools/smoke-session.conf" -- "$QS_BIN" -p "$harness2"
    result="$(sed -n 's/^.*RESULT //p' <<<"$OUTPUT" | tail -n1)"
    [[ -n $result ]] || _fail "omarr credentials engine produced no result" "$OUTPUT"
    assert_eq "engine: no error with broken credentials" "null" "$(r .error)"
    assert_eq "engine: unreadable credentials stop polling, even with the panel open and a service edited" "error|false|0" "$(r '[.broken.credsState, .broken.ready, .broken.queued] | map(tostring) | join("|")')"
    assert_eq "engine: the panel says the keys are unreadable" "Keys unreadable" "$(r .broken.status)"
    assert_eq "engine: a new key is not written over an unreadable file" "not json" "$(cat "$SANDBOX/creds-before-repair" 2>/dev/null)"
    assert_contains "engine: and the refusal is logged" "$OUTPUT" "haseen.omarr: not saving keys: $legacy/credentials.json cannot be read"
    assert_contains "engine: and say why" "$OUTPUT" "haseen.omarr: cannot read $legacy/credentials.json - is not a JSON object - not polling until it can be read"
    assert_eq "engine: repaired in place, polling resumes" "ok|Sonarr 4.0.9" "$(r '[.repaired.credsState, .repaired.sonarr] | join("|")')"
    assert_eq "engine: no request went out while the keys were unknown, each later one with the header" "" \
        "$(grep ':8989/' "$LOG" | grep -v -- "-H @$XDG_CACHE_HOME/haseen/omarr/header.txt" || true)"
    assert_contains "engine: the repaired key was used" "$(cat "$LOG")" ":8989/api/v3/system/status"
    assert_contains "engine: the open panel's requests came after the repair" "$(cat "$LOG")" ":8989/api/v3/wanted/missing"
    assert_eq "engine: the refused key never reached the file" "no" "$(grep -q fixture-other "$legacy/credentials.json" && echo yes || echo no)"
    if [[ $denied == true ]]; then
        assert_eq "engine: a credentials file it may not read holds polling" "Permission denied|false" "$(r '[.denied.why, .denied.ready] | map(tostring) | join("|")')"
        assert_eq "engine: readable again, polling resumes" "true" "$(r .restored.ready)"
    fi
    assert_not_contains "engine: the repaired key never reached an argv" "$(cat "$LOG")" "$FIXTURE"

    # A refused qBittorrent login and a service added mid-session (plan 193).
    # The first login meets a 503 (a proxy while qBittorrent restarts): the
    # row shows the code and nothing is held, so the next poll logs in again.
    # qBittorrent answers a wrong password with 200 "Fails.": the row is
    # down ("Login failed") and the same credentials are not sent again,
    # even with the panel's 2 s downloader poll running; new ones go out at
    # once. Once it is up, a session that expires into two 503s on login
    # keeps the row up through the first miss and shows the code on the
    # second (Model.decideHealth's hysteresis), then logs in again. A Sonarr
    # added later seeds the history it finds instead of notifying every
    # row, and a grab after that is notified.
    LOG3="$SANDBOX/curl-login.log"
    : >"$LOG3"
    FLAKY3="$SANDBOX/qbit-login-503"
    printf '1\n' >"$FLAKY3"
    export CURL_FLAKY3="$FLAKY3"
    EXPIRE3="$SANDBOX/qbit-session-expired"
    export CURL_EXPIRE3="$EXPIRE3"
    jq -n '{records: [range(1; 4) | {id: (9000 + .), eventType: "grabbed", series: {title: ("Old Show " + tostring)}}]}' >"$FIX/history-3.json"
    jq '.records = [{id: 9004, eventType: "grabbed", series: {title: "New Show"}}] + .records' "$FIX/history-3.json" >"$FIX/history-4.json"
    command cp -f "$FIX/history-3.json" "$FIX/history.json"
    export CURL_LOG3="$LOG3"
    stub curl 'url="" body="" jar=""
prev=""
for a in "$@"; do
    case "$prev" in --data-binary) body="${a#@}" ;; -c) jar="$a" ;; esac
    prev="$a"
    url="$a"
done
printf "%s\n" "$*" >>"$CURL_LOG3"
case "$url" in
*/api/v2/auth/login)
    printf "login %s\n" "$(cat "$body")" >>"$CURL_LOG3"
    n="$(cat "$CURL_FLAKY3" 2>/dev/null || true)"
    if [ "${n:-0}" -gt 0 ]; then printf "%s\n" "$((n - 1))" >"$CURL_FLAKY3"; printf "Service Unavailable\n503"
    elif grep -q "password=right" "$body"; then [ -n "$jar" ] && printf "jar\n" >"$jar"; printf "Ok.\n200"; else printf "Fails.\n200"; fi ;;
*/api/v2/torrents/info*) if [ -e "$CURL_EXPIRE3" ]; then rm -f "$CURL_EXPIRE3"; printf "Forbidden\n403"; exit 0; fi
    case " $* " in *" -b "*) printf "[]\n200" ;; *) printf "Forbidden\n403" ;; esac ;;
*/api/v2/transfer/info) printf "{\"dl_info_speed\":0,\"up_info_speed\":0}\n200" ;;
*/api/v3/system/status) cat "$CURL_FIX/status.json"; printf "\n200" ;;
*/api/v3/queue*) printf "{\"records\":[],\"totalRecords\":0}\n200" ;;
*/api/v3/calendar*) printf "[]\n200" ;;
*/api/v3/history*) cat "$CURL_FIX/history.json"; printf "\n200" ;;
*) printf "\n404" ;;
esac'
    printf '{"svc-1":{"username":"admin","password":"wrong"}}\n' >"$legacy/credentials.json"
    chmod 600 "$legacy/credentials.json"
    jq -n '{plugins: {"haseen.omarr": {settings: {debugIpc: true, pollSeconds: 60, services: [
        {id: "svc-1", kind: "qbittorrent", name: "qBittorrent", url: "http://127.0.0.1:8081"}]}}}}' >"$XDG_CONFIG_HOME/haseen/shell.json"
    harness3="$SANDBOX/shell-login"
    mkdir -p "$harness3"
    for module in Haseen Compat Ui Commons plugins; do
        ln -s "$harness/$module" "$harness3/$module"
    done
    cat >"$harness3/shell.qml" <<EOF
import QtQuick
import Quickshell
import qs.Haseen

ShellRoot {
    id: probe

    property var svc: null
    property int step: 0
    property int ticks: 0
    property int held: 0
    property var seen: ({})

    function snap(kind: string): var {
        return probe.svc.snapshots.find(x => x.kind === kind) || ({});
    }

    function idle(): bool {
        return probe.svc.reqQueue.length === 0 && probe.svc.currentReq === null;
    }

    function grabs(): var {
        return probe.svc.sentNotes.map(c => c.join(" ")).filter(c => c.indexOf("Sonarr grabbed") !== -1);
    }

    // haseen:ui-timeout
    Timer {
        interval: 100
        repeat: true
        running: true
        onTriggered: {
            if (++probe.ticks > 600) {
                console.log("RESULT " + JSON.stringify({ error: "timeout at step " + probe.step, seen: probe.seen }));
                Qt.quit();
                return;
            }
            if (!probe.svc) {
                if (!Plugins.registry["haseen.omarr"])
                    return;
                const c = Qt.createComponent("file://$P/Service.qml");
                probe.svc = c.createObject(probe, { pluginId: "haseen.omarr", settings: Qt.binding(() => Plugins.settingsFor("haseen.omarr")) });
                return;
            }
            const s = probe.svc;
            if (probe.step === 0 && s.ready && probe.snap("qbittorrent").health !== undefined
                && probe.snap("qbittorrent").health !== "unknown" && probe.idle()) {
                probe.seen.transient = { health: probe.snap("qbittorrent").health, status: probe.snap("qbittorrent").statusText,
                    held: Object.keys(s.qbitLoginFailed).length };
                // The open panel polls the downloaders every 2 s.
                s.panelOpen = true;
                probe.step = 5;
            } else if (probe.step === 5 && probe.snap("qbittorrent").statusText === "Login failed" && probe.idle()) {
                probe.seen.refused = { health: probe.snap("qbittorrent").health, status: probe.snap("qbittorrent").statusText };
                probe.step = 1;
            } else if (probe.step === 1) {
                if (++probe.held < 50)
                    return;
                probe.seen.held = { health: probe.snap("qbittorrent").health, status: probe.snap("qbittorrent").statusText };
                s.updateService("svc-1", {}, { username: "admin", password: "right" });
                probe.step = 2;
            } else if (probe.step === 2 && probe.snap("qbittorrent").health === "up") {
                probe.seen.fixed = { status: probe.snap("qbittorrent").statusText };
                // The session expires (403) and the next two logins meet a 503.
                Quickshell.execDetached(["sh", "-c", "printf '2\\n' >'$FLAKY3' && : >'$EXPIRE3'"]);
                probe.step = 6;
            } else if (probe.step === 6 && s.healthMisses["svc-1"] === 1) {
                probe.seen.firstMiss = { health: probe.snap("qbittorrent").health, status: probe.snap("qbittorrent").statusText };
                probe.step = 7;
            } else if (probe.step === 7 && probe.snap("qbittorrent").health === "down") {
                probe.seen.secondMiss = { status: probe.snap("qbittorrent").statusText };
                probe.step = 8;
            } else if (probe.step === 8 && probe.snap("qbittorrent").health === "up") {
                s.addService({ kind: "sonarr", name: "Sonarr", url: "http://127.0.0.1:8989" }, { apiKey: "$FIXTURE" });
                probe.step = 3;
            } else if (probe.step === 3 && (probe.snap("sonarr").activity || []).length === 3 && probe.idle()) {
                probe.seen.added = { grabs: probe.grabs().length };
                Quickshell.execDetached(["cp", "-f", "$FIX/history-4.json", "$FIX/history.json"]);
                probe.step = 4;
            } else if (probe.step === 4 && (probe.snap("sonarr").activity || []).length === 4 && probe.idle()) {
                probe.seen.later = { grabs: probe.grabs() };
                console.log("RESULT " + JSON.stringify(probe.seen));
                Qt.quit();
            }
        }
    }
}
EOF
    capture env QT_QPA_PLATFORM=offscreen QT_QPA_PLATFORMTHEME='' QT_QUICK_BACKEND=software QT_NO_XDG_DESKTOP_PORTAL=1 \
        timeout 90 dbus-run-session --config-file="$REPO/tools/smoke-session.conf" -- "$QS_BIN" -p "$harness3"
    result="$(sed -n 's/^.*RESULT //p' <<<"$OUTPUT" | tail -n1)"
    [[ -n $result ]] || _fail "omarr login engine produced no result" "$OUTPUT"
    assert_eq "engine: no error with a refused login" "null" "$(r .error)"
    assert_eq "engine: a 503 on login shows the code, not a failed login" "down|HTTP 503|0" "$(r '[.transient.health, .transient.status, .transient.held] | map(tostring) | join("|")')"
    assert_eq "engine: qBittorrent's 200 \"Fails.\" is a failed login, not a reachable service" "down|Login failed" "$(r '[.refused.health, .refused.status] | join("|")')"
    assert_eq "engine: it stays failed while the panel polls" "down|Login failed" "$(r '[.held.health, .held.status] | join("|")')"
    assert_eq "engine: the wrong password went out twice, met a 503 and a refusal, then never again" "2" "$(grep -c '^login username=admin&password=wrong$' "$LOG3")"
    assert_eq "engine: nothing else went to qBittorrent while they held" "" \
        "$(sed -n '/password=right/q;p' "$LOG3" | grep ':8081/' | grep -v ':8081/api/v2/auth/login' || true)"
    assert_eq "engine: new credentials go out at once and log in" "Idle" "$(r .fixed.status)"
    assert_eq "engine: a row that was up stays up through one 503 on login" "up|Idle" "$(r '[.firstMiss.health, .firstMiss.status] | join("|")')"
    assert_eq "engine: and shows the code on the second" "HTTP 503" "$(r .secondMiss.status)"
    assert_eq "engine: the right password went out once, twice into a 503, then logged in again" "4" "$(grep -c '^login username=admin&password=right$' "$LOG3")"
    assert_eq "engine: a Sonarr added mid-session notifies none of the history it finds" "0" "$(r .added.grabs)"
    assert_eq "engine: and notifies the grab that follows, once" "1" "$(r '.later.grabs | length')"
    assert_contains "engine: naming it" "$(r '.later.grabs[0]')" "Sonarr grabbed New Show"
    assert_eq "engine: no QML warnings with a refused login" "" "$(grep -E 'ReferenceError|TypeError|is not defined|Cannot read property|Unable to assign|Binding loop|Cannot anchor|Cannot open|haseen.omarr/.*(error|warning)' <<<"$OUTPUT" || true)"

    # The fleet keys and the idle tick (plan 237). With no service the 5 s
    # tick does not run; the first service starts it. The keys walk the
    # fleet as it is drawn (groups by name, ungrouped last), not in settings
    # order, and scroll the cursor's row (and a group's heading with its
    # first row) into view on a long fleet. Seerr's
    # SEARCH tab gives its field the keys.
    # With QtTest at hand, real key events go into the search field
    # (plan 282): Enter searches and neither opens Seerr nor closes the panel,
    # the arrows stay in the field, and a field left hidden gives the keys
    # back. The panel closes through \`qs ipc\`, stubbed here to a log.
    harness4="$SANDBOX/shell-keys"
    mkdir -p "$harness4"
    for module in Haseen Compat Ui Commons plugins; do
        ln -s "$harness/$module" "$harness4/$module"
    done
    QS_LOG4="$SANDBOX/qs-calls.log"
    : >"$QS_LOG4"
    export QS_LOG4
    stub qs 'printf "%s\n" "$*" >>"$QS_LOG4"'
    qttest_import="" qttest_events="" keys_real=false
    if [[ -d /usr/lib/qt6/qml/QtTest ]]; then
        qttest_import="import QtTest" qttest_events="TestEvent { id: events }" keys_real=true
    fi
    cat >"$harness4/shell.qml" <<EOF
import QtQuick
import Quickshell
import qs.Haseen
$qttest_import

ShellRoot {
    id: probe

    readonly property bool keysReal: $keys_real

    function key(k: int): void {
        events.keyClick(k, 0, -1);
    }

    property var svc: null
    property var panel: null
    property int step: 0
    property int ticks: 0
    property var seen: ({})
    property var cfg: ({ pollSeconds: 60, services: [] })

    function byName(item: var, name: string): var {
        if (item.objectName === name)
            return item;
        for (let i = 0; i < item.children.length; i++) {
            const hit = probe.byName(item.children[i], name);
            if (hit)
                return hit;
        }
        return null;
    }

    function find(item: var, prop: string): var {
        if (item[prop] !== undefined)
            return item;
        for (let i = 0; i < item.children.length; i++) {
            const hit = probe.find(item.children[i], prop);
            if (hit)
                return hit;
        }
        return null;
    }

    function down(): void {
        probe.panel.handleKey({ key: Qt.Key_Down, text: "", modifiers: 0, accepted: false });
    }

    FloatingWindow {
        id: win

        visible: true
        implicitWidth: 900
        implicitHeight: 720
    }

    $qttest_events

    // haseen:ui-timeout
    Timer {
        interval: 100
        repeat: true
        running: true
        onTriggered: {
            if (++probe.ticks > 300) {
                console.log("RESULT " + JSON.stringify({ error: "timeout at step " + probe.step, seen: probe.seen }));
                Qt.quit();
                return;
            }
            if (!probe.svc) {
                if (!Plugins.registry["haseen.omarr"])
                    return;
                const c = Qt.createComponent("file://$P/Service.qml");
                probe.svc = c.createObject(probe, { pluginId: "haseen.omarr", settings: Qt.binding(() => probe.cfg) });
                return;
            }
            const s = probe.svc;
            if (probe.step === 0 && s.ready) {
                probe.seen.empty = { configured: s.configured, tick: s.pollTicking };
                const list = [
                    { id: "k-1", kind: "sonarr", name: "Sonarr", group: "Media", url: "http://127.0.0.1:8989" },
                    { id: "k-2", kind: "sabnzbd", name: "SABnzbd", group: "", url: "http://127.0.0.1:8080" },
                    { id: "k-3", kind: "radarr", name: "Radarr", group: "Media", url: "http://127.0.0.1:7878" },
                    { id: "k-4", kind: "seerr", name: "Seerr", group: "", url: "http://127.0.0.1:5055" }
                ];
                for (let i = 0; i < 14; i++)
                    list.push({ id: "f-" + (i < 10 ? "0" : "") + i, kind: "sabnzbd", name: "Filler " + i, group: i < 2 ? "Mid" : "Zed", url: "http://127.0.0.1:" + (9100 + i) });
                probe.cfg = { pollSeconds: 60, services: list };
                probe.step = 1;
            } else if (probe.step === 1 && s.snapshots.length === 18) {
                probe.seen.configured = { configured: s.configured, tick: s.pollTicking };
                Plugins.registerRole("omarr", "haseen.omarr", s);
                const c = Qt.createComponent("file://$P/Panel.qml");
                probe.panel = c.createObject(win.contentItem, { pluginId: "haseen.omarr", width: 880 });
                probe.step = 2;
            } else if (probe.step === 2) {
                const flick = probe.byName(probe.panel, "fleetFlick");
                // The fleet laid out first: keys before it would scroll a
                // view of no height.
                if (!flick || !(flick.height > 0) || !(flick.contentHeight > flick.height))
                    return;
                probe.down();
                const first = probe.panel.selectedSnap ? probe.panel.selectedSnap.id : "";
                probe.down();
                const second = probe.panel.selectedSnap ? probe.panel.selectedSnap.id : "";
                probe.down();
                const third = probe.panel.selectedSnap ? probe.panel.selectedSnap.id : "";
                probe.seen.order = [first, second, third].join(",");
                probe.seen.scroll = { overflows: !!flick && flick.contentHeight > flick.height, before: flick ? flick.contentY : -1 };
                for (let i = 0; i < 20; i++)
                    probe.down();
                probe.seen.scroll.last = probe.panel.selectedSnap ? probe.panel.selectedSnap.id : "";
                probe.seen.scroll.after = flick ? flick.contentY : -1;
                probe.seen.scroll.bottom = flick ? Math.round(flick.contentY + flick.height) >= Math.round(flick.contentHeight) : false;
                // k back from the end to Mid's first row, above the view:
                // its heading comes into view with it.
                for (let i = 0; i < 15; i++)
                    probe.panel.handleKey({ key: Qt.Key_Up, text: "", modifiers: 0, accepted: false });
                const heading = probe.byName(probe.panel, "fleetHeading:Mid");
                probe.seen.heading = { at: probe.panel.selectedSnap ? probe.panel.selectedSnap.id : "", scrolled: flick ? flick.contentY > 0 : false,
                    shown: !!heading && !!flick && heading.mapToItem(flick.contentItem, 0, 0).y >= flick.contentY };
                for (let i = 0; i < 20; i++)
                    probe.panel.handleKey({ key: Qt.Key_Up, text: "", modifiers: 0, accepted: false });
                probe.seen.scroll.top = flick ? flick.contentY : -1;
                probe.panel.detailId = "k-4";
                probe.step = 3;
            } else if (probe.step === 3) {
                const d = probe.find(probe.panel, "declineRequest");
                const field = d ? probe.find(d, "placeholderText") : null;
                if (!d || !field)
                    return;
                d.showTab("search");
                probe.seen.search = { tab: d.tab, focus: field.activeFocus };
                if (!probe.keysReal) {
                    console.log("RESULT " + JSON.stringify(probe.seen));
                    Qt.quit();
                    return;
                }
                win.contentItem.forceActiveFocus();
                field.forceActiveFocus();
                field.text = "matrix";
                field.cursorPosition = 0;
                const at = probe.panel.selectedSnap ? probe.panel.selectedSnap.id : "";
                probe.key(Qt.Key_Left);
                probe.key(Qt.Key_Up);
                probe.key(Qt.Key_Down);
                probe.seen.arrows = { detail: probe.panel.detailId, moved: (probe.panel.selectedSnap ? probe.panel.selectedSnap.id : "") !== at, focus: field.activeFocus };
                probe.key(Qt.Key_Return);
                probe.seen.enter = { focus: field.activeFocus, detail: probe.panel.detailId };
                probe.step = 4;
            } else if (probe.step === 4) {
                const d = probe.find(probe.panel, "declineRequest");
                const field = probe.find(d, "placeholderText");
                probe.seen.enter.browse = [s.seerrBrowse.tab, s.seerrBrowse.query].join("|");
                // Back to SEARCH, then away by a click on REQUESTS: the hidden
                // field lets go, and j types nothing into it.
                d.showTab("search");
                const held = field.activeFocus;
                d.showTab("requests");
                probe.key(Qt.Key_J);
                probe.seen.hidden = { held: held, focus: field.activeFocus, text: field.text };
                // A page answer that comes after the user turned back is
                // dropped (plan 283).
                s.turnQueuePage("k-2", 1);
                s.turnQueuePage("k-2", -1);
                s.setDetailQueue("k-2", 2, [{ id: "late", title: "Late" }], 30);
                probe.seen.late = { shown: s.detailQueue.length, page: s.detailQueuePage };
                probe.panel.detailId = "";
                probe.panel.showSettings = true;
                probe.step = 5;
            } else if (probe.step === 5) {
                const loader = probe.find(probe.panel, "editorOpen");
                if (!loader)
                    return;
                // The add form takes the keys: s and Tab neither close it nor
                // reach the panel.
                loader.startAdd();
                const focused = loader.editorOpen;
                probe.key(Qt.Key_S);
                probe.key(Qt.Key_Tab);
                probe.seen.form = { focused: focused, settings: probe.panel.showSettings, mode: loader.mode, open: loader.editorOpen };
                loader.leaveForm();
                probe.panel.showSettings = false;
                // A Seerr removed with a title lookup still queued leaves no
                // lookup marked, and its id is retired.
                const looking = {};
                looking["movie:4242"] = true;
                s.seerrLooking = looking;
                s.reqQueue = s.reqQueue.concat([{ kind: "seerr-title", serviceId: "k-4", titleKey: "movie:4242", url: "http://127.0.0.1:5055/api/v1/movie/4242" }]);
                s.removeService("k-4");
                probe.seen.removed = { retired: s.retiredIds.indexOf("k-4") !== -1, queued: s.reqQueue.filter(r => r && r.serviceId === "k-4").length };
                probe.step = 6;
            } else if (probe.step === 6) {
                if (s.scrubRequestFiles || s.writeQueue.length)
                    return;
                probe.seen.removed.looking = s.seerrLooking["movie:4242"] === true;
                console.log("RESULT " + JSON.stringify(probe.seen));
                Qt.quit();
            }
        }
    }
}
EOF
    capture env QT_QPA_PLATFORM=offscreen QT_QPA_PLATFORMTHEME='' QT_QUICK_BACKEND=software QT_NO_XDG_DESKTOP_PORTAL=1 \
        timeout 60 dbus-run-session --config-file="$REPO/tools/smoke-session.conf" -- "$QS_BIN" -p "$harness4"
    result="$(sed -n 's/^.*RESULT //p' <<<"$OUTPUT" | tail -n1)"
    [[ -n $result ]] || _fail "omarr keys engine produced no result" "$OUTPUT"
    assert_eq "engine: no error in the keys scenario" "null" "$(r .error)"
    assert_eq "engine: with no service the poll tick does not run" "false|false" "$(r '[.empty.configured, .empty.tick] | map(tostring) | join("|")')"
    assert_eq "engine: the first service starts it" "true|true" "$(r '[.configured.configured, .configured.tick] | map(tostring) | join("|")')"
    assert_eq "engine: j walks the fleet as drawn: Media's two, then the next group" "k-1,k-3,f-00" "$(r .order)"
    assert_eq "engine: the long fleet overflows its view" "true|0" "$(r '[.scroll.overflows, .scroll.before] | map(tostring) | join("|")')"
    assert_eq "engine: the cursor reaches the last drawn row, ungrouped Seerr" "k-4" "$(r .scroll.last)"
    assert_eq "engine: and the view scrolled down to show it" "true|true" "$(r '[(.scroll.after > 0), .scroll.bottom] | map(tostring) | join("|")')"
    assert_eq "engine: k up to a group's first row brings its heading into view" "f-00|true|true" "$(r '[.heading.at, .heading.scrolled, .heading.shown] | map(tostring) | join("|")')"
    assert_eq "engine: k back past the first row scrolls to the top" "0" "$(r .scroll.top)"
    assert_eq "engine: Seerr's SEARCH tab gives its field the keys" "search|true" "$(r '[.search.tab, .search.focus] | map(tostring) | join("|")')"
    if [[ $keys_real == true ]]; then
        assert_eq "engine: the arrows stay in the search field: the detail stays, the fleet cursor does not move" "k-4|false|true" \
            "$(r '[.arrows.detail, .arrows.moved, .arrows.focus] | map(tostring) | join("|")')"
        assert_eq "engine: Enter in the search field searches and hands the keys back" "false|k-4|search|matrix" \
            "$(r '[.enter.focus, .enter.detail, .enter.browse] | map(tostring) | join("|")')"
        assert_eq "engine: and neither closes the panel nor opens Seerr" "" "$(grep -E 'panel close' "$QS_LOG4" || true)"
        assert_eq "engine: a search field left hidden gives the keys back" "true|false|matrix" \
            "$(r '[.hidden.held, .hidden.focus, .hidden.text] | map(tostring) | join("|")')"
        assert_eq "engine: a page answer after turning back is dropped" "0|1" "$(r '[.late.shown, .late.page] | map(tostring) | join("|")')"
        assert_eq "engine: the add form takes the keys; s and Tab keep it open" "true|true|edit|true" \
            "$(r '[.form.focused, .form.settings, .form.mode, .form.open] | map(tostring) | join("|")')"
        assert_eq "engine: a removed Seerr's queued lookup goes, unmarked, and its id is retired" "true|0|false" \
            "$(r '[.removed.retired, .removed.queued, .removed.looking] | map(tostring) | join("|")')"
        assert_eq "engine: and the request files are emptied once the queue is idle" "0|0" \
            "$(printf '%s|%s' "$(wc -c <"$XDG_CACHE_HOME/haseen/omarr/header.txt" 2>/dev/null || echo missing)" "$(wc -c <"$XDG_CACHE_HOME/haseen/omarr/body.txt" 2>/dev/null || echo missing)")"
    fi
    assert_eq "engine: no QML warnings in the keys scenario" "" "$(grep -E 'ReferenceError|TypeError|is not defined|Cannot read property|Unable to assign|Binding loop|Cannot anchor|Cannot open|haseen.omarr/.*(error|warning)' <<<"$OUTPUT" || true)"
fi
