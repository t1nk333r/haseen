import QtQuick
import Quickshell
import Quickshell.Io
import qs.Haseen
import "Model.js" as Model

// haseen.omarr service (role `omarr`): polls the configured *arr stack, keeps
// one snapshot per service, sends the event notifications and the live
// download card, and publishes feed.json. Created once per shell while the
// plugin is enabled and listed in `services`; the bar widget (one per screen)
// and the lazily loaded panel read it through Plugins.roles.omarr.
//
// Adapted from Service.qml in omARR (MIT, Copyright (c) 2026 luccast), as the
// owner's fork t1nk33r.omarr 1.0.0; see LICENSE and UPSTREAM.md beside this
// file. haseen changes:
// - settings are the manifest's (shell.json plugins."haseen.omarr".settings),
//   written through `haseen plugin settings` instead of Omarchy's
//   updateEntryInline, and applied at once through Config.setRuntime;
// - the private state directory is $XDG_STATE_HOME/haseen/omarr, unless a HOME
//   already keeps upstream's ~/.local/state/omarchy/omarr and has no haseen
//   one: that one is then used where it is (Model.chooseStateDir), so stored
//   API keys and passwords are never copied or moved;
// - notifications go through `haseen notification send` (the shell's own
//   notification server and its history), and the download card is one such
//   notification updated in place instead of a window of its own; the server
//   keeps what was missed (Recent, Held Back), so the bar badge counts no
//   unread events of its own;
// - pages open through Apps.launch, outside the shell's cgroup;
// - the 2 s downloader poll runs only while a client reported an active job
//   or the panel is open, instead of always (architecture 6);
// - a Seerr kind: its requests, each named by a TMDB title lookup, the
//   waiting ones approved or declined from the panel; its discover lists and
//   search, asked for while the panel shows them, and requests made there.
Scope {
    id: root

    // Contract (architecture 5.2): every entry component gets these.
    property string pluginId
    property var settings: ({})
    property var screen: null

    readonly property string binDir: Paths.haseenPath.replace(/\/share\/haseen\/?$/, "") + "/bin"
    readonly property string pluginDir: Paths.builtinPlugins + "/haseen.omarr"
    // With the debugIpc test hook on, the IPC target below answers state().
    readonly property bool debugIpc: settings.debugIpc === true

    property bool panelOpen: false
    property int pollElapsed: 0 // seconds toward the next regular poll
    property bool scanning: false
    property var scanResults: []
    property var credentials: ({})
    property var seenIds: []
    property string seenWritten: "" // seen.json's text as last read or written
    property var snapshots: []
    property var nowFeed: ({ downloads: [], calendar: [], warnings: [], sessions: [], onDeck: [], recent: [], downloadingCount: 0, downCount: 0 })
    property var qbitReady: ({})
    // Ids no new service may take: the cache's (Model.cachedServiceIds) and
    // the ones removed this session.
    property var retiredIds: []
    property bool scrubRequestFiles: false
    // qBittorrent logins it refused, by service id: {key, at} (Model.qbitLoginHeld).
    // The same credentials are not sent again while one holds.
    property var qbitLoginFailed: ({})
    // The event lists (history, recent, pending) that have answered, by
    // service id, with the URL they answered from: a list's first answer for
    // a service added or pointed elsewhere mid-session seeds its rows
    // instead of notifying each one (commitSnapshot's seedEvents).
    property var listsAnswered: ({})
    // Seerr: the titles and posters looked up, by Model.seerrTitleKey (empty
    // for a lookup that answered an error), the lookups on their way, and
    // each request list waiting for its titles, by "<service id>:<list>:<page>".
    property var seerrTitles: ({})
    property var seerrLooking: ({})
    property var seerrBatches: ({})
    // What the Seerr detail's TRENDING, UPCOMING and SEARCH tabs show: one
    // page of one list, asked for while the panel shows it, never polled.
    // `token` drops the answer to a page no longer asked for.
    property var seerrBrowse: ({
            serviceId: "",
            tab: "",
            query: "",
            page: 1,
            pages: 0,
            items: [],
            state: "",
            error: "",
            token: 0,
            lists: [],
            parts: ({})
        })
    property int seerrBrowseSeq: 0
    // The order those three tabs show their page in (Model.sortSeerrResults),
    // kept while the shell runs, so a closed panel opens the way it was left.
    property var seerrSort: ({
            key: "seerr",
            ascending: false
        })
    // What each request made from the panel came to, by "<service id>|<media
    // key>": "sending", "requested", "nothing" or the failure (Model.seerrCreateOutcome).
    property var seerrAsked: ({})
    property var detailQueue: []
    property int detailQueuePage: 1
    property int detailQueueTotal: 0
    property string detailQueueId: ""
    // The page last asked for (turnQueuePage); its answer alone is shown.
    property string detailWantId: ""
    property int detailWantPage: 1
    // The bar status in English, for feed.json and the test hook; the panel
    // shows statusLabel, the same line in the interface language.
    property string statusText: "omARR"
    readonly property string statusLabel: credsState === "error" ? I18n.tr("Keys unreadable") : configured ? Model.barStatusText(snapshots, I18n) : I18n.tr("Add a service")
    property var artReady: ({})
    property var artPending: ({})
    property var artRev: ({})
    property var onDeckFeed: []
    property var recentFeed: []
    property var calendarFeed: []
    property int badgeCount: 0
    property bool badgeUrgent: false
    property bool seeding: true
    property bool dirsReady: false
    // credentials.json: "" until its first read answers, then "ok" (read, or
    // no file yet) or "error" (unreadable or not JSON). Requests wait for
    // "ok" and for seen.json: one built before the keys were read, or after a
    // read failed, would go out without its key (plan 097).
    property string credsState: ""
    property bool seenLoaded: false
    readonly property bool ready: dirsReady && credsState === "ok" && seenLoaded
    // Why credentials.json is not usable, for the panel; "" while it is.
    property string credsWhy: ""
    property var writeQueue: []
    // True while a finished request is handled. What the handler queues (a
    // login's poll, Jellyfin's library, Seerr's titles) starts after it:
    // started inside the exit, it became currentReq just before the exit
    // cleared that, and its answer was dropped.
    property bool settling: false
    property string pendingWriteText: ""
    property string pendingWriteThen: ""
    property string progressDismissedKey: ""
    property var progressJob: null
    // Feed export bookkeeping: when feed.json was last written and the material
    // signature it was written from (see publishFeed).
    property double feedWrittenAt: 0
    property string feedSignature: ""
    // Every notification argv sent, newest last, for the debug hook.
    property var sentNotes: []

    readonly property string home: Quickshell.env("HOME") || ""
    readonly property string haseenStateDir: Paths.userState + "/omarr"
    readonly property string legacyStateDir: home + "/.local/state/omarchy/omarr"
    // Chosen once at start (stateProbe below); "" until then.
    property string stateDir: ""
    readonly property string cacheDir: (Quickshell.env("XDG_CACHE_HOME") || home + "/.cache") + "/haseen/omarr"
    readonly property string credsPath: stateDir === "" ? "" : stateDir + "/credentials.json"
    readonly property string seenPath: stateDir === "" ? "" : stateDir + "/seen.json"
    readonly property string headerPath: cacheDir + "/header.txt"
    readonly property string bodyPath: cacheDir + "/body.txt"

    // A settings change shows at once: it is applied to the running shell
    // through Config.setRuntime and kept here while its write is queued, so a
    // shell.json reload in between cannot show the old value.
    property var pendingSettings: null
    readonly property var pluginSettings: Model.pluginSettings(pendingSettings !== null ? pendingSettings : settings)
    readonly property var services: pluginSettings.services
    readonly property int pollSeconds: pluginSettings.pollSeconds
    readonly property int pageSize: pluginSettings.pageSize
    readonly property string density: pluginSettings.density
    readonly property bool showProgressToast: pluginSettings.showProgressToast !== false
    readonly property bool configured: services.length > 0
    // Whether the poll tick runs: only while ready and with a service.
    readonly property bool pollTicking: pollTick.running
    // A client reported an active download at the last poll.
    readonly property bool downloadsActive: Model.downloaderBusy(snapshots)

    property var reqQueue: []
    property var currentReq: null
    property var snapshotMap: ({})
    property var healthMisses: ({})

    function setPanelOpen(open: bool): void {
        root.panelOpen = open;
    }

    function cookiePath(id) {
        return cacheDir + "/qbit-" + String(id || "").replace(/[^A-Za-z0-9._-]/g, "_") + ".cookies";
    }

    function serviceById(id) {
        const key = String(id || "");
        for (let i = 0; i < root.services.length; i++) {
            if (root.services[i].id === key)
                return root.services[i];
        }
        return null;
    }

    function iconPath(serviceOrEvent) {
        const slug = Model.iconSlug(serviceOrEvent || {});
        return slug ? root.pluginDir + "/icons/" + slug + ".svg" : "";
    }

    // ---- Settings writes. Each change sends the whole payload, in order,
    // through `haseen plugin settings` (arrays replace, so a removed service
    // stays removed).
    property var settingsWrites: []
    property var settingsWriting: null

    function persistSettings(values) {
        const current = Model.normalizeSettings(root.pluginSettings);
        const extra = values && typeof values === "object" ? values : {};
        for (const key in extra)
            current[key] = extra[key];
        const payload = Model.settingsPayload(current);
        root.pendingSettings = payload;
        Config.setRuntime(["plugins", root.pluginId, "settings"], payload);
        root.settingsWrites = root.settingsWrites.concat([payload]);
        root.startSettingsWrite();
    }

    function startSettingsWrite() {
        if (root.settingsWriting !== null || root.settingsWrites.length === 0)
            return;
        root.settingsWriting = root.settingsWrites[0];
        root.settingsWrites = root.settingsWrites.slice(1);
        settingsWriter.command = [root.binDir + "/haseen-plugin-settings", root.pluginId, "--yes"];
        settingsWriter.running = true;
    }

    function finishSettingsWrite(ok: bool) {
        if (!ok)
            console.warn("haseen.omarr: settings were not saved:", settingsErr.text);
        root.settingsWriting = null;
        if (root.settingsWrites.length === 0 && root.pendingSettings !== null) {
            // A shell.json reload may have cleared the runtime layer before
            // the newest write landed; reassert it, then let the file speak.
            Config.setRuntime(["plugins", root.pluginId, "settings"], root.pendingSettings);
            root.pendingSettings = null;
        }
        Qt.callLater(root.startSettingsWrite);
    }

    // credentials.json is rewritten whole from root.credentials, which is {}
    // until it was read and after a read failed: writing then would replace
    // every stored key with this one change. Every credential write comes
    // through here; it is refused until the file was read.
    function credentialsWritable() {
        if (root.credsState === "ok")
            return true;
        console.warn("haseen.omarr: not saving keys:", root.credsPath, root.credsState === "error" ? "cannot be read" : "is not read yet");
        return false;
    }

    function persistCredentials() {
        root.enqueueWrite(root.stateDir, "credentials.json", Model.serializeCredentials(root.credentials), "");
    }

    // The queue drains every 2 s while a download runs or the panel is open;
    // seen.json is written only when its ids changed since the last write.
    function persistSeen() {
        const text = Model.serializeSeenFile(root.seenIds);
        if (text === root.seenWritten)
            return;
        root.seenWritten = text;
        root.enqueueWrite(root.stateDir, "seen.json", text, "");
    }

    function enqueueWrite(dir, name, text, thenKind) {
        root.writeQueue = root.writeQueue.concat([{
                dir: dir,
                name: name,
                text: String(text || ""),
                thenKind: String(thenKind || "")
            }]);
        root.pumpWrites();
    }

    function pumpWrites() {
        if (secretProc.running || !root.writeQueue.length)
            return;
        const next = root.writeQueue[0];
        root.writeQueue = root.writeQueue.slice(1);
        root.pendingWriteText = next.text;
        root.pendingWriteThen = next.thenKind;
        secretProc.command = Model.atomicWriteCmd(next.dir, next.name, Model.utf8ByteLength(next.text));
        secretProc.running = true;
    }

    function persistCredential(id, patch) {
        if (!root.credentialsWritable())
            return;
        root.credentials = Model.setCredential(root.credentials, id, patch);
        persistCredentials();
    }

    function addService(draft, creds) {
        const next = Model.addService(root.pluginSettings, draft, root.retiredIds.concat(Object.keys(root.credentials || {})));
        persistSettings(next);
        if (creds && next.services.length) {
            const added = next.services[next.services.length - 1];
            persistCredential(added.id, creds);
        }
        Qt.callLater(root.forcePoll);
    }

    function updateService(id, patch, creds) {
        persistSettings(Model.updateService(root.pluginSettings, id, patch));
        if (creds)
            persistCredential(id, creds);
        Qt.callLater(root.forcePoll);
    }

    function removeService(id) {
        const key = String(id);
        persistSettings(Model.removeService(root.pluginSettings, id));
        if (root.retiredIds.indexOf(key) === -1)
            root.retiredIds = root.retiredIds.concat([key]);
        // What was queued for it goes, its marks released, and what the
        // session kept under its id with it.
        const dropped = root.reqQueue.filter(req => req && String(req.serviceId) === key);
        root.reqQueue = root.reqQueue.filter(req => !req || String(req.serviceId) !== key);
        root.releaseRequests(dropped);
        for (const name of ["listsAnswered", "qbitLoginFailed", "qbitReady", "healthMisses", "snapshotMap"]) {
            const map = root.copyMap(root[name]);
            delete map[key];
            root[name] = map;
        }
        const asked = {};
        for (const ak in root.seerrAsked) {
            if (ak.indexOf(key + "|") !== 0)
                asked[ak] = root.seerrAsked[ak];
        }
        root.seerrAsked = asked;
        // The header and body files hold the last key or password sent; they
        // are emptied once the queue is idle (pump), not now: a request
        // between its header and its curl would go out without its key.
        root.scrubRequestFiles = true;
        if (!root.credentialsWritable()) {
            Qt.callLater(root.rebuildSnapshots);
            return;
        }
        const creds = {};
        for (const key in root.credentials) {
            if (key === String(id))
                continue;
            creds[key] = root.credentials[key];
        }
        root.credentials = creds;
        persistCredentials();
        Qt.callLater(root.rebuildSnapshots);
    }

    function moveService(id, delta) {
        persistSettings(Model.moveService(root.pluginSettings, id, delta));
    }

    function openUrl(url) {
        const cmd = Model.openItemCommand(url);
        if (cmd.length)
            Apps.launch(cmd);
    }

    function openService(id) {
        const snap = Model.snapshotById(root.snapshots, id);
        if (snap && snap.url)
            root.openUrl(snap.url);
    }

    function openItem(item, serviceId) {
        const snap = Model.snapshotById(root.snapshots, serviceId || (item && item.serviceId) || "");
        root.openUrl(Model.itemOpenUrl(snap, item));
    }

    // An unreadable credentials file stops polling instead of sending the
    // requests without their keys; a readable one starts it again.
    function setCredsState(state, why) {
        if (state === "error" && root.credsState !== "error")
            console.warn("haseen.omarr: cannot read", root.credsPath, "-", why, "- not polling until it can be read");
        root.credsWhy = state === "error" ? String(why || "") : "";
        root.credsState = state;
        root.refreshDerived();
    }

    // A request is built with the keys of the moment it is queued, so none
    // is queued while not ready (enqueue), and any left from before a change
    // of state is dropped: it may carry stale or no keys. Port scans carry
    // none and stay.
    onReadyChanged: {
        root.releaseRequests(root.reqQueue.filter(req => req && req.kind !== "scan"));
        root.reqQueue = root.reqQueue.filter(req => req && req.kind === "scan");
        if (root.ready)
            root.forcePoll();
    }

    function cred(id) {
        return Model.credentialFor(root.credentials, id);
    }

    // Requests taken out of the queue unsent leave nothing marked as on its
    // way: a title lookup still "looking" would hold its Seerr page back for
    // the session, a request "sending" would refuse that title again, and
    // art "pending" would never be asked for.
    function releaseRequests(reqs) {
        for (const req of reqs || []) {
            if (!req)
                continue;
            if (req.kind === "seerr-title")
                root.keepSeerrTitle(req.titleKey, null);
            else if (req.kind === "poster")
                root.finishArt(req.outputPath, false);
            else if (req.kind === "seerr-create" && root.seerrAskedFor(req.serviceId, req.mediaKey) === "sending")
                root.setSeerrAsked(req.serviceId, req.mediaKey, "");
            else if (req.kind === "seerr-browse")
                root.finishSeerrBrowsePart(req, 0, "");
        }
    }

    function enqueue(req) {
        if (!root.ready && !(req && req.kind === "scan"))
            return;
        root.reqQueue = root.reqQueue.concat([req]);
        root.pump();
    }

    function pump() {
        if (!root.ready || root.settling || apiProc.running || secretProc.running || root.writeQueue.length)
            return;
        if (!root.reqQueue.length) {
            if (root.scrubRequestFiles && root.dirsReady) {
                root.scrubRequestFiles = false;
                root.enqueueWrite(root.cacheDir, "header.txt", "", "");
                root.enqueueWrite(root.cacheDir, "body.txt", "", "");
            }
            root.refreshDerived();
            return;
        }
        const next = root.reqQueue[0];
        root.reqQueue = root.reqQueue.slice(1);
        root.startReq(next);
    }

    function startReq(req) {
        root.currentReq = req;
        if (req.headerText) {
            req.useCurlConfig = Model.headerIsConfig(req.headerText);
            const header = req.useCurlConfig ? Model.curlHeaderConfig(req.headerText) : req.headerText;
            root.enqueueWrite(root.cacheDir, "header.txt", header, req.bodyText ? "body" : "curl");
            return;
        }
        if (req.bodyText) {
            root.enqueueWrite(root.cacheDir, "body.txt", req.bodyText, "curl");
            return;
        }
        root.runCurl(req);
    }

    function setHealthMisses(id, n) {
        const next = {};
        for (const key in root.healthMisses)
            next[key] = root.healthMisses[key];
        next[String(id)] = n;
        root.healthMisses = next;
    }

    function commitHealth(service, snap, statusCode) {
        const decision = Model.decideHealth(root.snapshotFor(service).health, statusCode, root.healthMisses[service.id] || 0);
        root.setHealthMisses(service.id, decision.misses);
        if (!decision.commit)
            return false;
        root.commitSnapshot(Model.applyHttpHealth(snap, statusCode), service);
        return true;
    }

    function commitIdentity(service, snap, statusCode, info) {
        const decision = Model.decideHealth(root.snapshotFor(service).health, statusCode, root.healthMisses[service.id] || 0);
        root.setHealthMisses(service.id, decision.misses);
        if (!decision.commit)
            return;
        if (statusCode < 200 || statusCode >= 400) {
            root.commitSnapshot(Model.applyHttpHealth(snap, statusCode), service);
            return;
        }
        const next = Model.applyHttpHealth(snap, statusCode);
        const row = info && typeof info === "object" ? info : {};
        next.version = String(row.version || "");
        next.statusText = String(row.statusText || next.version || "Reachable");
        if (row.machineId)
            next.machineId = String(row.machineId);
        root.commitSnapshot(next, service);
    }

    // Keys and passwords never reach argv: headers and form bodies go through
    // 0600 files in the 0700 cache directory (Model.atomicWriteCmd).
    function runCurl(req) {
        if (!req || !Model.isHttpUrl(req.url)) {
            Qt.callLater(root.pump);
            return;
        }
        const max = req.image ? Model.IMAGE_MAX_BYTES : Model.API_MAX_BYTES;
        let cmd = ["curl", "-sS", "-w", "\n%{http_code}", "--proto", "=http,https"];
        cmd = cmd.concat(req.scan ? Model.scanCurlBounds() : Model.curlBounds(max));
        if (req.method === "POST")
            cmd.push("-X", "POST");
        if (req.headerText) {
            if (req.useCurlConfig)
                cmd.push("--config", root.headerPath);
            else
                cmd.push("-H", "@" + root.headerPath);
        }
        if (req.bodyText) {
            cmd.push("-H", req.json === true ? "Content-Type: application/json" : "Content-Type: application/x-www-form-urlencoded");
            cmd.push("--data-binary", "@" + root.bodyPath);
        }
        const wrap = req.outputPath || req.cookieWrite || req.cookieRead;
        if (wrap) {
            const out = Model.nameInDir(root.cacheDir, req.outputPath);
            const cwrite = Model.nameInDir(root.cacheDir, req.cookieWrite);
            const cread = Model.nameInDir(root.cacheDir, req.cookieRead);
            if ((req.outputPath && !out) || (req.cookieWrite && !cwrite) || (req.cookieRead && !cread)) {
                Qt.callLater(root.pump);
                return;
            }
            cmd = Model.safeCurlCmd(root.cacheDir, {
                outputName: out,
                cookieWriteName: cwrite,
                cookieReadName: cread,
                url: req.url
            }, cmd);
        } else {
            cmd.push("--", req.url);
        }
        apiProc.command = cmd;
        apiProc.running = true;
    }

    function snapshotFor(service) {
        const existing = root.snapshotMap[service.id];
        return existing ? existing : Model.emptySnapshot(service);
    }

    function commitQbitPage(service, snap, items, offPage, status) {
        root.setHealthMisses(service.id, 0);
        snap = Model.applyHttpHealth(snap, status);
        snap.queue = items;
        snap.queueTotal = 0;
        snap.queuePage = 1;
        snap.offPage = offPage;
        root.commitSnapshot(snap, service);
    }

    function cloneSnap(snap) {
        const next = Model.emptySnapshot(snap);
        const keys = ["health", "statusText", "version", "machineId", "paused", "speed", "queue", "queuePage", "queueTotal", "pending", "pendingTotal", "calendar", "activity", "wanted", "sessions", "onDeck", "recent"];
        for (let i = 0; i < keys.length; i++)
            next[keys[i]] = snap[keys[i]];
        return next;
    }

    // Only the page last asked for is shown: an answer for one the user has
    // since turned past or back from is dropped.
    function setDetailQueue(id, page, items, total) {
        if (String(id || "") !== root.detailWantId || Model.listPage(page) !== root.detailWantPage)
            return;
        root.detailQueueId = String(id || "");
        root.detailQueuePage = Model.listPage(page);
        root.detailQueue = items || [];
        root.detailQueueTotal = parseInt(total, 10) || 0;
    }

    function clearDetailQueue() {
        root.detailWantId = "";
        root.detailWantPage = 1;
        root.detailQueueId = "";
        root.detailQueuePage = 1;
        root.detailQueue = [];
        root.detailQueueTotal = 0;
    }

    function turnQueuePage(serviceId, delta) {
        const service = root.serviceById(serviceId);
        if (!service)
            return;
        // From the page asked for last, so two quick clicks on Next go two
        // pages, not twice to the same one.
        const current = root.detailWantId === serviceId ? root.detailWantPage : root.detailQueueId === serviceId ? root.detailQueuePage : 1;
        const page = Model.listPage(current + (parseInt(delta, 10) || 0));
        if (page <= 1) {
            root.clearDetailQueue();
            return;
        }
        root.detailWantId = String(serviceId);
        root.detailWantPage = page;
        const auth = root.cred(service.id);
        if (service.kind === "sonarr" || service.kind === "radarr") {
            root.enqueue({
                kind: "arr-queue",
                serviceId: service.id,
                url: Model.arrQueueUrl(service.url, page, root.pageSize),
                headerText: auth.apiKey ? Model.headerApiKey(auth.apiKey) : "",
                page: page
            });
        } else if (service.kind === "sabnzbd") {
            root.enqueue({
                kind: "sab-queue",
                serviceId: service.id,
                url: Model.sabApiUrl(service.url),
                method: "POST",
                bodyText: Model.sabBody(auth.apiKey, "queue", {
                    start: String(Model.listOffset(page, root.pageSize))
                }, root.pageSize),
                page: page
            });
        } else if (service.kind === "qbittorrent") {
            const ready = root.qbitReady[service.id] === true;
            root.enqueue({
                kind: "qbit-torrents",
                serviceId: service.id,
                url: Model.qbitTorrentsUrl(service.url, page, root.pageSize),
                cookieRead: ready ? root.cookiePath(service.id) : "",
                page: page
            });
        } else if (service.kind === "seerr") {
            root.enqueue({
                kind: "seerr-requests",
                serviceId: service.id,
                url: Model.seerrRequestsUrl(service.url, page, root.pageSize, "all"),
                headerText: auth.apiKey ? Model.headerApiKey(auth.apiKey) : "",
                page: page
            });
        } else {
            return;
        }
        root.pump();
    }

    // True the first time an event list answers for this service at its
    // current URL; the caller passes it to commitSnapshot as seedEvents.
    function firstAnswer(service, list) {
        const id = String(service.id);
        const known = root.listsAnswered[id];
        const lists = known && known.url === String(service.url) ? known.lists : {};
        if (lists[list] === true)
            return false;
        const marked = root.copyMap(lists);
        marked[list] = true;
        const next = root.copyMap(root.listsAnswered);
        next[id] = {
            url: String(service.url),
            lists: marked
        };
        root.listsAnswered = next;
        return true;
    }

    function commitSnapshot(next, service, seedEvents) {
        const prev = root.snapshotMap[next.id] || Model.emptySnapshot(service);
        const events = Model.eventsFromPoll(prev, next, service);
        if (root.seeding || seedEvents) {
            root.seenIds = Model.rememberIds(root.seenIds, Model.seenEventIds(events));
        } else {
            for (let e = 0; e < events.length; e++) {
                if (!Model.shouldNotify(events[e], service, root.seenIds))
                    continue;
                root.sendToast(events[e], service);
                root.seenIds = Model.rememberIds(root.seenIds, Model.seenEventIds([events[e]]));
            }
        }
        const map = {};
        for (const key in root.snapshotMap)
            map[key] = root.snapshotMap[key];
        map[next.id] = next;
        root.snapshotMap = map;
        root.rebuildSnapshotList();
    }

    function rebuildSnapshotList() {
        const list = [];
        for (let i = 0; i < root.services.length; i++) {
            const svc = root.services[i];
            list.push(Model.applyServiceMeta(root.snapshotMap[svc.id] || Model.emptySnapshot(svc), svc));
        }
        root.snapshots = list;
        root.refreshDerived();
    }

    function rebuildSnapshots() {
        const map = {};
        for (let i = 0; i < root.services.length; i++) {
            const svc = root.services[i];
            map[svc.id] = Model.applyServiceMeta(root.snapshotMap[svc.id] || Model.emptySnapshot(svc), svc);
        }
        root.snapshotMap = map;
        root.rebuildSnapshotList();
    }

    function refreshDerived() {
        const next = Model.mergeNow(root.snapshots);
        const deck = Model.reuseFeedList(root.onDeckFeed, next.onDeck);
        const recent = Model.reuseFeedList(root.recentFeed, next.recent);
        const calendar = Model.reuseFeedList(root.calendarFeed, next.calendar);
        if (deck !== root.onDeckFeed)
            root.onDeckFeed = deck;
        if (recent !== root.recentFeed)
            root.recentFeed = recent;
        if (calendar !== root.calendarFeed)
            root.calendarFeed = calendar;
        next.onDeck = root.onDeckFeed;
        next.recent = root.recentFeed;
        next.calendar = root.calendarFeed;
        root.nowFeed = next;
        root.statusText = root.credsState === "error" ? "Keys unreadable" : root.configured ? Model.barStatusText(root.snapshots) : "Add a service";
        const badge = Model.barBadge(root.snapshots);
        root.badgeCount = badge.count;
        root.badgeUrgent = badge.urgent === true;
        if (Model.progressToastStale(root.progressDismissedKey, root.snapshots))
            root.progressDismissedKey = "";
        root.progressJob = Model.progressToast(root.snapshots, root.progressDismissedKey);
        root.syncProgressNote();
        root.publishFeed();
    }

    // Publish the live feed for readers outside this process (upstream: the
    // owner's desktop widgets read it). Every field is projected by
    // Model.feedDocument() from rows the bar and the panel already show;
    // root.credentials never reaches it. Written through the same atomic 0600
    // writer, and only when Model.feedWriteDue() says so.
    function publishFeed() {
        if (!root.dirsReady)
            return;
        const state = {
            snapshots: root.snapshots,
            nowFeed: root.nowFeed,
            statusText: root.statusText,
            badgeCount: root.badgeCount,
            badgeUrgent: root.badgeUrgent
        };
        const signature = Model.feedSignature(state);
        const now = Date.now();
        if (!Model.feedWriteDue(root.feedWrittenAt, root.feedSignature, signature, now)) {
            // A change inside the floor is written when it ends: nothing may
            // ask again, as when the last service was just removed.
            if (signature !== root.feedSignature && !feedRetry.running)
                feedRetry.restart();
            return;
        }
        feedRetry.stop();
        root.feedWrittenAt = now;
        root.feedSignature = signature;
        root.enqueueWrite(root.stateDir, "feed.json", Model.feedJson(state, now), "");
    }

    // One shot, after a change was held back by the feed's write floor; no
    // poll of its own.
    // haseen:ui-timeout
    Timer {
        id: feedRetry

        interval: Model.FEED_MIN_WRITE_MS
        repeat: false
        onTriggered: root.publishFeed()
    }

    // ---- The download card: one notification per job set, kept by the
    // sender that waits on it (progressNote). Its first line of output is the
    // notification's id; changes replace it in place. The sender exits when
    // the card is closed or its Hide is pressed, which dismisses the jobs it
    // showed until they finish, as upstream's card did; stopping the sender
    // (no job left, or the setting off) closes the card.
    property string progressNoteId: ""
    property string progressNoteShown: ""
    property string progressNoteKeys: ""
    property bool progressNoteStopping: false

    function jobKeys(job) {
        const jobs = job && job.jobs && job.jobs.length ? job.jobs : (job ? [job] : []);
        const keys = [];
        for (let i = 0; i < jobs.length; i++)
            keys.push(jobs[i].key);
        return keys.join(",");
    }

    function syncProgressNote() {
        const job = root.showProgressToast ? root.progressJob : null;
        if (!job) {
            if (progressNote.running) {
                root.progressNoteStopping = true;
                progressNote.running = false;
            }
            return;
        }
        const text = Model.progressNoteKey(job);
        const icon = root.iconPath(root.serviceById(job.serviceId));
        root.progressNoteKeys = root.jobKeys(job);
        if (!progressNote.running) {
            root.progressNoteId = "";
            root.progressNoteShown = text;
            progressNote.command = Model.progressNoteCommand(job, root.binDir, icon, I18n);
            progressNote.running = true;
            root.noteSent(progressNote.command);
            return;
        }
        if (root.progressNoteId === "" || text === root.progressNoteShown)
            return;
        root.progressNoteShown = text;
        const cmd = Model.progressUpdateCommand(job, root.binDir, icon, root.progressNoteId, I18n);
        Quickshell.execDetached(cmd);
        root.noteSent(cmd);
    }

    function dismissProgressToast() {
        root.progressDismissedKey = root.progressNoteKeys || root.jobKeys(root.progressJob);
        root.progressJob = Model.progressToast(root.snapshots, root.progressDismissedKey);
    }

    function noteSent(cmd) {
        if (root.debugIpc)
            root.sentNotes = root.sentNotes.concat([cmd]).slice(-50);
    }

    function sendToast(event, service) {
        const cmd = Model.toastCommand(event, root.binDir, root.iconPath(service), I18n);
        // The sender waits for the notification's click, so it runs detached.
        Quickshell.execDetached(cmd);
        root.noteSent(cmd);
    }

    function handleSuccess(text) {
        const req = root.currentReq;
        if (!req)
            return;
        const parsed = Model.splitHttp(text);
        if (req.kind === "scan") {
            root.handleScan(req, parsed.status);
            return;
        }
        // These settle marks the session keeps whether or not their service
        // is still there: one removed meanwhile must not leave them set.
        if (req.kind === "poster") {
            root.finishArt(req.outputPath, parsed.status >= 200 && parsed.status < 300);
            return;
        }
        if (req.kind === "seerr-title") {
            const ok = parsed.status >= 200 && parsed.status < 400;
            root.keepSeerrTitle(req.titleKey, ok ? Model.parseSeerrTitleInfo(parsed.body) : ({}));
            return;
        }
        if (req.kind === "seerr-browse") {
            root.finishSeerrBrowsePart(req, parsed.status, parsed.body);
            return;
        }
        if (req.kind === "seerr-create") {
            root.finishSeerrCreate(req, parsed.status);
            return;
        }
        const service = root.serviceById(req.serviceId);
        if (!service)
            return;
        let snap = Model.applyServiceMeta(root.cloneSnap(root.snapshotFor(service)), service);
        if (req.kind === "generic") {
            root.commitHealth(service, snap, parsed.status);
            return;
        }
        if (req.kind === "arr-status") {
            const status = Model.parseArrStatus(parsed.body);
            root.commitIdentity(service, snap, parsed.status, {
                version: status.version,
                statusText: status.appName ? status.appName + " " + status.version : status.version
            });
            return;
        }
        if (req.kind === "arr-queue") {
            if (parsed.status >= 200 && parsed.status < 400) {
                const arrItems = Model.parseArrQueue(parsed.body, service.kind, root.pageSize);
                const arrTotal = Model.arrTotalRecords(parsed.body);
                if (req.page > 1) {
                    root.setDetailQueue(service.id, req.page, arrItems, arrTotal);
                    return;
                }
                snap.queue = arrItems;
                snap.queueTotal = arrTotal;
                snap.queuePage = 1;
                root.commitSnapshot(snap, service);
                if (root.panelOpen)
                    root.enqueuePosters(service, snap);
            }
            return;
        }
        if (req.kind === "arr-calendar") {
            if (parsed.status >= 200 && parsed.status < 400) {
                snap.calendar = Model.parseArrCalendar(parsed.body, service.kind, root.pageSize);
                root.commitSnapshot(snap, service);
                if (root.panelOpen)
                    root.enqueuePosters(service, snap);
            }
            return;
        }
        if (req.kind === "arr-wanted") {
            if (parsed.status >= 200 && parsed.status < 400) {
                snap.wanted = Model.parseArrWanted(parsed.body, service.kind);
                root.commitSnapshot(snap, service);
            }
            return;
        }
        if (req.kind === "arr-history") {
            if (parsed.status >= 200 && parsed.status < 400) {
                snap.activity = Model.parseArrHistory(parsed.body, service.kind);
                root.commitSnapshot(snap, service, root.firstAnswer(service, "activity"));
            }
            return;
        }
        if (req.kind === "sab-queue") {
            if (parsed.status < 200 || parsed.status >= 400) {
                if (!(req.page > 1))
                    root.commitHealth(service, snap, parsed.status);
                return;
            }
            const sab = Model.parseSabQueue(parsed.body, root.pageSize);
            if (req.page > 1) {
                root.setDetailQueue(service.id, req.page, sab.queue, sab.total);
                return;
            }
            root.setHealthMisses(service.id, 0);
            snap = Model.applyHttpHealth(snap, parsed.status);
            snap.paused = sab.paused;
            snap.speed = sab.speed;
            snap.queue = sab.queue;
            snap.queueTotal = sab.total;
            snap.queuePage = 1;
            snap.statusText = sab.paused ? "Paused" : (sab.speed ? Model.formatSpeed(sab.speed) : "Idle");
            root.commitSnapshot(snap, service);
            return;
        }
        if (req.kind === "sab-history") {
            if (parsed.status >= 200 && parsed.status < 400) {
                snap.activity = Model.parseSabHistory(parsed.body);
                root.commitSnapshot(snap, service, root.firstAnswer(service, "activity"));
            }
            return;
        }
        if (req.kind === "qbit-login") {
            const ready = {};
            for (const rk in root.qbitReady)
                ready[rk] = root.qbitReady[rk];
            const outcome = Model.qbitLoginOutcome(parsed.status, parsed.body);
            ready[service.id] = outcome === "ok";
            root.qbitReady = ready;
            const failed = root.copyMap(root.qbitLoginFailed);
            if (outcome !== "refused") {
                delete failed[service.id];
                root.qbitLoginFailed = failed;
                if (ready[service.id])
                    root.enqueueQbit(service, true);
                else
                    // Not an answer about the credentials (a 502 while
                    // qBittorrent restarts): show the code, retry next poll.
                    root.commitHealth(service, snap, parsed.status);
                return;
            }
            // Refused (a wrong password answers 200 "Fails.", a ban 403):
            // down, and the same credentials wait (Model.QBIT_LOGIN_RETRY_MS).
            failed[service.id] = {
                key: req.loginKey,
                at: Date.now()
            };
            root.qbitLoginFailed = failed;
            root.commitLoginFailure(service, snap);
            return;
        }
        if (req.kind === "qbit-torrents") {
            if (parsed.status === 403 || parsed.status === 401) {
                const reset = {};
                for (const qk in root.qbitReady)
                    reset[qk] = root.qbitReady[qk];
                reset[service.id] = false;
                root.qbitReady = reset;
                root.enqueueQbitLogin(service);
                return;
            }
            if (parsed.status < 200 || parsed.status >= 400) {
                if (!(req.page > 1))
                    root.commitHealth(service, snap, parsed.status);
                return;
            }
            const qbitItems = Model.parseQbitTorrents(parsed.body, root.pageSize);
            if (req.page > 1) {
                root.setDetailQueue(service.id, req.page, qbitItems, 0);
                return;
            }
            const gone = Model.qbitGoneHashes(root.snapshotFor(service).queue, qbitItems, root.pageSize);
            if (gone.length) {
                // The page waits for the torrents that left it, so their
                // finish is diffed with it (Model.eventsFromPoll's offPage).
                root.enqueue({
                    kind: "qbit-gone",
                    serviceId: service.id,
                    url: Model.qbitTorrentsByHashUrl(service.url, gone),
                    cookieRead: req.cookieRead,
                    items: qbitItems,
                    pageStatus: parsed.status
                });
                return;
            }
            root.commitQbitPage(service, snap, qbitItems, [], parsed.status);
            return;
        }
        if (req.kind === "qbit-gone") {
            const ok = parsed.status >= 200 && parsed.status < 300;
            root.commitQbitPage(service, snap, req.items, ok ? Model.parseQbitTorrents(parsed.body, root.pageSize) : [], req.pageStatus);
            return;
        }
        if (req.kind === "qbit-transfer") {
            if (parsed.status >= 200 && parsed.status < 400) {
                const xfer = Model.parseQbitTransfer(parsed.body);
                snap.speed = xfer.speed;
                if (snap.health === "up")
                    snap.statusText = xfer.speed ? Model.formatSpeed(xfer.speed) : "Idle";
                root.commitSnapshot(snap, service);
            }
            return;
        }
        if (req.kind === "seerr-status") {
            if (parsed.status >= 200 && parsed.status < 400) {
                snap.version = Model.parseSeerrStatus(parsed.body).version;
                if (snap.health === "up")
                    snap.statusText = snap.version || "Reachable";
                root.commitSnapshot(snap, service);
            }
            return;
        }
        if (req.kind === "seerr-pending") {
            if (parsed.status >= 200 && parsed.status < 400) {
                const waiting = Model.parseSeerrRequests(parsed.body, root.pageSize);
                root.nameSeerrRequests(service, "pending", 1, waiting.items, waiting.total);
            }
            return;
        }
        if (req.kind === "seerr-requests") {
            if (parsed.status < 200 || parsed.status >= 400) {
                if (!(req.page > 1))
                    root.commitHealth(service, snap, parsed.status);
                return;
            }
            const asked = Model.parseSeerrRequests(parsed.body, root.pageSize);
            if (!(req.page > 1))
                root.setHealthMisses(service.id, 0);
            root.nameSeerrRequests(service, "all", req.page > 1 ? req.page : 1, asked.items, asked.total);
            return;
        }
        if (req.kind === "jellyfin-identity") {
            const jellyfin = Model.parseJellyfinIdentity(parsed.body);
            root.commitIdentity(service, snap, parsed.status, {
                version: jellyfin.version,
                statusText: jellyfin.name ? jellyfin.name + (jellyfin.version ? " " + jellyfin.version : "") : jellyfin.version
            });
            return;
        }
        if (req.kind === "jellyfin-sessions") {
            if (parsed.status >= 200 && parsed.status < 400) {
                snap.sessions = Model.parseJellyfinSessions(parsed.body, root.pageSize);
                root.commitSnapshot(snap, service);
                if (root.panelOpen)
                    root.enqueueJellyfinArt(service, snap);
            }
            return;
        }
        if (req.kind === "jellyfin-users") {
            if (parsed.status >= 200 && parsed.status < 400) {
                const jfAuth = root.cred(service.id);
                const profile = Model.pickJellyfinUser(parsed.body, jfAuth.username);
                if (!profile.id) {
                    root.commitSnapshot(Model.applyJellyfinProfileMiss(snap, jfAuth.username), service);
                    return;
                }
                snap.profileName = profile.name;
                root.commitSnapshot(snap, service);
                root.enqueueJellyfinLibrary(service, profile.id);
            }
            return;
        }
        if (req.kind === "jellyfin-ondeck") {
            if (parsed.status >= 200 && parsed.status < 400) {
                snap.onDeck = Model.parseJellyfinLibrary(parsed.body, root.pageSize);
                root.commitSnapshot(snap, service);
                if (root.panelOpen)
                    root.enqueueJellyfinArt(service, snap);
            }
            return;
        }
        if (req.kind === "jellyfin-recent") {
            if (parsed.status >= 200 && parsed.status < 400) {
                snap.recent = Model.parseJellyfinLibrary(parsed.body, root.pageSize);
                root.commitSnapshot(snap, service, root.firstAnswer(service, "recent"));
                if (root.panelOpen)
                    root.enqueueJellyfinArt(service, snap);
            }
            return;
        }
    }

    function handleFailure() {
        const req = root.currentReq;
        if (req && req.kind === "poster") {
            root.finishArt(req.outputPath, false);
            return;
        }
        // Not kept: curl did not reach Seerr, so the next poll asks again.
        if (req && req.kind === "seerr-title") {
            root.keepSeerrTitle(req.titleKey, null);
            return;
        }
        if (req && req.kind === "seerr-browse") {
            root.finishSeerrBrowsePart(req, 0, "");
            return;
        }
        if (req && req.kind === "seerr-create") {
            root.finishSeerrCreate(req, 0);
            return;
        }
        // The page answered; only the torrents that left it did not.
        if (req && req.kind === "qbit-gone") {
            const gone = root.serviceById(req.serviceId);
            if (gone)
                root.commitQbitPage(gone, Model.applyServiceMeta(root.cloneSnap(root.snapshotFor(gone)), gone), req.items, [], req.pageStatus);
            return;
        }
        if (!req || !Model.isHealthKind(req.kind) || req.page > 1)
            return;
        const service = root.serviceById(req.serviceId);
        if (!service)
            return;
        root.commitHealth(service, root.cloneSnap(root.snapshotFor(service)), 0);
    }

    function handleScan(req, status) {
        if (!(status >= 200 && status < 400))
            return;
        const found = Model.scanHitsForPort(req.port);
        const hits = [];
        if (!found.length) {
            hits.push({
                kind: "generic",
                name: req.name,
                url: req.url,
                port: req.port
            });
        } else {
            for (let h = 0; h < found.length; h++)
                hits.push({
                    kind: found[h].kind,
                    name: found[h].name,
                    url: req.url,
                    port: req.port
                });
        }
        const existing = root.scanResults.slice();
        for (let i = 0; i < hits.length; i++) {
            let dupe = false;
            for (let j = 0; j < existing.length; j++) {
                if (existing[j].kind === hits[i].kind && existing[j].url === hits[i].url)
                    dupe = true;
            }
            if (!dupe)
                existing.push(hits[i]);
        }
        root.scanResults = existing;
    }

    function enqueuePosters(service, snap) {
        const posters = {};
        const fanarts = {};
        const calendar = snap.calendar || [];
        for (let c = 0; c < calendar.length; c++) {
            const cid = calendar[c].posterId;
            if (cid) {
                posters[cid] = true;
                fanarts[cid] = true;
            }
        }
        const lists = [snap.queue || [], snap.wanted || []];
        for (let l = 0; l < lists.length; l++) {
            for (let i = 0; i < lists[l].length; i++) {
                const pid = lists[l][i].posterId;
                if (pid)
                    posters[pid] = true;
            }
        }
        const auth = root.cred(service.id);
        const header = auth.apiKey ? Model.headerApiKey(auth.apiKey) : "";
        for (const fid in fanarts) {
            root.enqueueArt({
                kind: "poster",
                serviceId: service.id,
                url: Model.arrFanartUrl(service.url, fid),
                headerText: header,
                outputPath: Model.fanartCachePath(root.cacheDir, service.id, fid),
                image: true
            });
        }
        for (const id in posters) {
            root.enqueueArt({
                kind: "poster",
                serviceId: service.id,
                url: Model.arrPosterUrl(service.url, service.kind, id),
                headerText: header,
                outputPath: Model.posterCachePath(root.cacheDir, service.id, id),
                image: true
            });
        }
    }

    function enqueueGeneric(service) {
        root.enqueue({
            kind: "generic",
            serviceId: service.id,
            url: service.url
        });
    }

    function enqueueArr(service) {
        const auth = root.cred(service.id);
        const header = auth.apiKey ? Model.headerApiKey(auth.apiKey) : "";
        const range = Model.arrCalendarRange(new Date(), 7);
        root.enqueue({ kind: "arr-status", serviceId: service.id, url: Model.arrStatusUrl(service.url), headerText: header });
        root.enqueue({ kind: "arr-queue", serviceId: service.id, url: Model.arrQueueUrl(service.url, 1, root.pageSize), headerText: header });
        root.enqueue({ kind: "arr-calendar", serviceId: service.id, url: Model.arrCalendarUrl(service.url, range.start, range.end), headerText: header });
        root.enqueue({ kind: "arr-history", serviceId: service.id, url: Model.arrHistoryUrl(service.url, service.kind, root.pageSize), headerText: header });
        if (root.panelOpen)
            root.enqueue({ kind: "arr-wanted", serviceId: service.id, url: Model.arrWantedUrl(service.url, service.kind), headerText: header });
    }

    function enqueueSeerr(service, requestsOnly) {
        const auth = root.cred(service.id);
        const header = auth.apiKey ? Model.headerApiKey(auth.apiKey) : "";
        if (!requestsOnly)
            root.enqueue({ kind: "seerr-status", serviceId: service.id, url: Model.seerrStatusUrl(service.url) });
        root.enqueue({
            kind: "seerr-pending",
            serviceId: service.id,
            url: Model.seerrRequestsUrl(service.url, 1, root.pageSize, "pending"),
            headerText: header
        });
        root.enqueue({
            kind: "seerr-requests",
            serviceId: service.id,
            url: Model.seerrRequestsUrl(service.url, 1, root.pageSize, "all"),
            headerText: header
        });
    }

    // A list of Seerr requests waits for the titles it lacks: one lookup
    // each, queued behind it, never two for one title (the waiting list and
    // every request share most), and is committed whole once none of its
    // titles is still on its way, so a new request's notification names what
    // was asked for. `list` is "pending" or "all".
    function nameSeerrRequests(service, list, page, items, total) {
        const batches = root.copyMap(root.seerrBatches);
        batches[service.id + ":" + list + ":" + page] = { serviceId: service.id, list: list, page: page, items: items, total: total };
        root.seerrBatches = batches;
        const missing = Model.seerrMissingTitles(items, root.seerrTitles, root.seerrLooking);
        if (missing.length) {
            const looking = root.copyMap(root.seerrLooking);
            const auth = root.cred(service.id);
            const header = auth.apiKey ? Model.headerApiKey(auth.apiKey) : "";
            for (let i = 0; i < missing.length; i++) {
                looking[missing[i]] = true;
                root.enqueue({
                    kind: "seerr-title",
                    serviceId: service.id,
                    url: Model.seerrTitleUrl(service.url, missing[i]),
                    headerText: header,
                    titleKey: missing[i]
                });
            }
            root.seerrLooking = looking;
        }
        root.settleSeerrBatches();
    }

    // A lookup's answer: its title and poster, or nothing for one curl could
    // not make (info null), which the next poll asks for again.
    function keepSeerrTitle(key, info) {
        if (!key)
            return;
        const looking = root.copyMap(root.seerrLooking);
        delete looking[key];
        root.seerrLooking = looking;
        if (info) {
            // A title per media asked for; a long session starts over past this.
            const titles = Object.keys(root.seerrTitles).length >= Model.SEEN_LIMIT ? {} : root.copyMap(root.seerrTitles);
            titles[key] = { title: String(info.title || ""), posterPath: String(info.posterPath || "") };
            root.seerrTitles = titles;
        }
        root.settleSeerrBatches();
    }

    function settleSeerrBatches() {
        const keys = Object.keys(root.seerrBatches);
        for (let i = 0; i < keys.length; i++) {
            const batch = root.seerrBatches[keys[i]];
            if (batch && Model.seerrTitlesSettled(batch.items, root.seerrLooking))
                root.finishSeerrBatch(keys[i]);
        }
    }

    function finishSeerrBatch(batchKey) {
        const batch = root.seerrBatches[batchKey];
        if (!batch)
            return;
        const batches = root.copyMap(root.seerrBatches);
        delete batches[batchKey];
        root.seerrBatches = batches;
        const service = root.serviceById(batch.serviceId);
        if (!service)
            return;
        const items = Model.applySeerrTitles(batch.items, root.seerrTitles);
        if (batch.list === "all" && batch.page > 1) {
            root.setDetailQueue(service.id, batch.page, items, batch.total);
        } else {
            let snap = Model.applyServiceMeta(root.cloneSnap(root.snapshotFor(service)), service);
            let seed = false;
            if (batch.list === "pending") {
                seed = root.firstAnswer(service, "pending");
                snap.pending = items;
                snap.pendingTotal = batch.total;
            } else {
                snap = Model.applyHttpHealth(snap, 200);
                snap.queue = items;
                snap.queueTotal = batch.total;
                snap.queuePage = 1;
            }
            root.commitSnapshot(snap, service, seed);
        }
        if (root.panelOpen)
            root.enqueueSeerrPosters(service, items);
    }

    // Posters through Seerr's image proxy, without the key: an image request
    // never carries it.
    function enqueueSeerrPosters(service, items) {
        const list = items || [];
        for (let i = 0; i < list.length; i++) {
            const poster = Model.seerrPosterPath(list[i] && list[i].posterPath);
            if (!poster)
                continue;
            root.enqueueArt({
                kind: "poster",
                serviceId: service.id,
                url: Model.seerrPosterUrl(service.url, poster),
                outputPath: Model.seerrPosterCachePath(root.cacheDir, service.id, poster),
                image: true
            });
        }
    }

    // One page of the Seerr detail's TRENDING, UPCOMING (movies and series,
    // asked for together and shown as one list) or SEARCH. An empty search
    // clears the list.
    function browseSeerr(serviceId, tab, query, page) {
        const service = root.serviceById(serviceId);
        if (!service || service.kind !== "seerr")
            return;
        const lists = tab === "trending" ? ["trending"] : tab === "upcoming" ? ["movies", "tv"] : tab === "search" ? ["search"] : [];
        if (!lists.length)
            return;
        const words = String(query || "").trim();
        const token = root.seerrBrowseSeq + 1;
        root.seerrBrowseSeq = token;
        const at = Model.seerrPage(page);
        root.seerrBrowse = {
            serviceId: service.id,
            tab: tab,
            query: words,
            page: at,
            pages: 0,
            items: [],
            state: tab === "search" && words === "" ? "" : "loading",
            error: "",
            token: token,
            lists: lists,
            parts: ({})
        };
        if (root.seerrBrowse.state === "")
            return;
        const auth = root.cred(service.id);
        const header = auth.apiKey ? Model.headerApiKey(auth.apiKey) : "";
        for (let i = 0; i < lists.length; i++) {
            root.enqueue({
                kind: "seerr-browse",
                serviceId: service.id,
                url: lists[i] === "search" ? Model.seerrSearchUrl(service.url, words, at) : Model.seerrDiscoverUrl(service.url, lists[i], at),
                headerText: header,
                list: lists[i],
                token: token
            });
        }
        root.pump();
    }

    function finishSeerrBrowsePart(req, statusCode, body) {
        const browse = root.seerrBrowse;
        if (!req || browse.token !== req.token)
            return;
        const ok = statusCode >= 200 && statusCode < 400;
        const parts = root.copyMap(browse.parts);
        parts[req.list] = ok ? Model.parseSeerrResults(body) : {
            items: [],
            pages: 0,
            error: statusCode ? "HTTP " + statusCode : "unreachable"
        };
        const next = root.copyMap(browse);
        next.parts = parts;
        if (Object.keys(parts).length < browse.lists.length) {
            root.seerrBrowse = next;
            return;
        }
        const answered = browse.lists.map(list => parts[list]);
        const failed = answered.filter(part => !!part.error);
        next.items = browse.tab === "upcoming" ? Model.mergeSeerrUpcoming(answered.map(part => part.items)) : answered[0].items;
        next.pages = Math.max.apply(null, answered.map(part => part.pages || 0));
        next.state = failed.length === answered.length ? "error" : "ok";
        next.error = next.state === "error" ? failed[0].error : "";
        next.parts = ({});
        root.seerrBrowse = next;
        const service = root.serviceById(req.serviceId);
        if (service && root.panelOpen)
            root.enqueueSeerrPosters(service, next.items);
    }

    // A new key starts in its own direction; the key shown flips it. Seerr's
    // order has none.
    function sortSeerr(key) {
        const by = Model.seerrSortKey(key);
        const same = root.seerrSort.key === by;
        root.seerrSort = {
            key: by,
            ascending: same && by !== "seerr" ? !root.seerrSort.ascending : Model.seerrSortAscending(by)
        };
    }

    function seerrAskedFor(serviceId, key) {
        return root.seerrAsked[String(serviceId) + "|" + String(key)] || "";
    }

    function setSeerrAsked(serviceId, key, outcome) {
        const asked = root.copyMap(root.seerrAsked);
        asked[String(serviceId) + "|" + String(key)] = outcome;
        root.seerrAsked = asked;
    }

    // A request made from the panel: what it came to shows on its row, and
    // the request lists are asked for again, so it appears there too.
    function finishSeerrCreate(req, statusCode) {
        const outcome = Model.seerrCreateOutcome(statusCode);
        root.setSeerrAsked(req.serviceId, req.mediaKey, outcome);
        const service = root.serviceById(req.serviceId);
        if (service && (outcome === "requested" || outcome === "nothing"))
            root.enqueueSeerr(service, true);
    }

    function enqueueSab(service, queueOnly) {
        const auth = root.cred(service.id);
        root.enqueue({
            kind: "sab-queue",
            serviceId: service.id,
            url: Model.sabApiUrl(service.url),
            method: "POST",
            bodyText: Model.sabBody(auth.apiKey, "queue", null, root.pageSize)
        });
        if (queueOnly)
            return;
        root.enqueue({
            kind: "sab-history",
            serviceId: service.id,
            url: Model.sabApiUrl(service.url),
            method: "POST",
            bodyText: Model.sabBody(auth.apiKey, "history", null, root.pageSize)
        });
    }

    // What a login would send, hashed: a refused one is not sent again
    // until the URL or the credentials change.
    function qbitLoginKey(service) {
        const auth = root.cred(service.id);
        return Qt.md5([service.url, auth.username || "admin", auth.password || ""].join("\n"));
    }

    function qbitLoginHeld(service) {
        return Model.qbitLoginHeld(root.qbitLoginFailed[service.id], root.qbitLoginKey(service), Date.now());
    }

    function commitLoginFailure(service, snap) {
        const decision = Model.decideHealth(root.snapshotFor(service).health, 401, root.healthMisses[service.id] || 0);
        root.setHealthMisses(service.id, decision.misses);
        root.commitSnapshot(Model.applyLoginFailure(snap), service);
    }

    function enqueueQbitLogin(service) {
        if (root.qbitLoginHeld(service)) {
            root.commitLoginFailure(service, Model.applyServiceMeta(root.cloneSnap(root.snapshotFor(service)), service));
            return;
        }
        const auth = root.cred(service.id);
        root.enqueue({
            kind: "qbit-login",
            serviceId: service.id,
            url: Model.qbitLoginUrl(service.url),
            method: "POST",
            bodyText: Model.qbitLoginBody(auth.username || "admin", auth.password),
            cookieWrite: root.cookiePath(service.id),
            loginKey: root.qbitLoginKey(service)
        });
    }

    function enqueueQbit(service, skipLogin) {
        const ready = root.qbitReady[service.id] === true;
        // A refused login holds: nothing goes out, so the polls never walk
        // qBittorrent into banning this address. The row stays "Login failed".
        if (!ready && !skipLogin && root.qbitLoginHeld(service))
            return;
        const auth = root.cred(service.id);
        if (!skipLogin && !ready && (auth.username || auth.password)) {
            root.enqueueQbitLogin(service);
            return;
        }
        const jar = root.cookiePath(service.id);
        root.enqueue({
            kind: "qbit-torrents",
            serviceId: service.id,
            url: Model.qbitTorrentsUrl(service.url, 1, root.pageSize),
            cookieRead: ready || skipLogin ? jar : ""
        });
        root.enqueue({
            kind: "qbit-transfer",
            serviceId: service.id,
            url: Model.qbitTransferUrl(service.url),
            cookieRead: ready || skipLogin ? jar : ""
        });
    }

    function enqueueJellyfin(service) {
        const auth = root.cred(service.id);
        const header = Model.headerJellyfin(auth.apiKey);
        root.enqueue({ kind: "jellyfin-identity", serviceId: service.id, url: Model.jellyfinSystemInfoUrl(service.url), headerText: header });
        root.enqueue({ kind: "jellyfin-sessions", serviceId: service.id, url: Model.jellyfinSessionsUrl(service.url), headerText: header });
        root.enqueue({ kind: "jellyfin-users", serviceId: service.id, url: Model.jellyfinUsersUrl(service.url), headerText: header });
    }

    function enqueueJellyfinLibrary(service, userId) {
        const auth = root.cred(service.id);
        const header = Model.headerJellyfin(auth.apiKey);
        root.enqueue({ kind: "jellyfin-ondeck", serviceId: service.id, url: Model.jellyfinResumeUrl(service.url, userId, root.pageSize), headerText: header });
        root.enqueue({ kind: "jellyfin-recent", serviceId: service.id, url: Model.jellyfinLatestUrl(service.url, userId, root.pageSize), headerText: header });
    }

    function enqueueJellyfinArt(service, snap) {
        const auth = root.cred(service.id);
        const header = Model.headerJellyfin(auth.apiKey);
        const lists = [snap.sessions || [], snap.onDeck || [], snap.recent || []];
        const seen = {};
        for (let l = 0; l < lists.length; l++) {
            for (let i = 0; i < lists[l].length; i++) {
                const item = lists[l][i] || {};
                const id = String(item.id || "");
                if (!id || seen[id])
                    continue;
                seen[id] = true;
                const url = Model.jellyfinArtUrl(service.url, item.artItemId || id, item.artType);
                if (!url)
                    continue;
                root.enqueueArt({
                    kind: "poster",
                    serviceId: service.id,
                    url: url,
                    headerText: header,
                    outputPath: Model.jellyfinCachePath(root.cacheDir, service.id, id),
                    image: true
                });
            }
        }
    }

    function enqueuePoll(scope) {
        if (root.reqQueue.length)
            return;
        const downloaders = scope === "downloaders";
        function enqueueOne(svc) {
            if (!Model.isHttpUrl(svc.url))
                return;
            if (svc.kind === "sonarr" || svc.kind === "radarr")
                root.enqueueArr(svc);
            else if (svc.kind === "sabnzbd")
                root.enqueueSab(svc, downloaders);
            else if (svc.kind === "qbittorrent")
                root.enqueueQbit(svc);
            else if (downloaders)
                return;
            else if (svc.kind === "jellyfin")
                root.enqueueJellyfin(svc);
            else if (svc.kind === "seerr")
                root.enqueueSeerr(svc);
            else
                root.enqueueGeneric(svc);
        }
        for (let i = 0; i < root.services.length; i++) {
            const downloader = root.services[i];
            if (downloader.kind === "sabnzbd" || downloader.kind === "qbittorrent")
                enqueueOne(downloader);
        }
        if (downloaders)
            return;
        for (let j = 0; j < root.services.length; j++) {
            const other = root.services[j];
            if (other.kind === "sabnzbd" || other.kind === "qbittorrent")
                continue;
            enqueueOne(other);
        }
    }

    function forcePoll() {
        root.rebuildSnapshots();
        if (!root.reqQueue.length && !apiProc.running)
            root.enqueuePoll();
        root.pump();
    }

    function hasDownloaderRequest() {
        function isDl(req) {
            if (!req)
                return false;
            const k = String(req.kind || "");
            return k === "sab-queue" || k.indexOf("qbit-") === 0;
        }
        if (isDl(root.currentReq))
            return true;
        for (let i = 0; i < root.reqQueue.length; i++) {
            if (isDl(root.reqQueue[i]))
                return true;
        }
        return false;
    }

    function forceDownloaderPoll() {
        if (secretProc.running || root.writeQueue.length || root.hasDownloaderRequest())
            return;
        const rest = root.reqQueue;
        root.reqQueue = [];
        root.enqueuePoll("downloaders");
        root.reqQueue = root.reqQueue.concat(rest);
        root.pump();
    }

    function startScan() {
        root.scanning = true;
        root.scanResults = [];
        const targets = Model.scanTargets();
        for (let i = 0; i < targets.length; i++) {
            const t = targets[i];
            root.enqueue({
                kind: "scan",
                url: Model.scanUrl("127.0.0.1", t.port),
                port: t.port,
                name: t.name,
                scan: true
            });
        }
        root.pump();
    }

    function finishScanIfIdle() {
        if (!root.scanning)
            return;
        if (root.reqQueue.length || apiProc.running || secretProc.running || root.writeQueue.length)
            return;
        root.scanning = false;
    }

    function commandReq(service, spec) {
        const req = spec || {};
        req.kind = "command";
        req.serviceId = service.id;
        root.enqueue(req);
    }

    function runControl(serviceId, action, itemId) {
        const service = root.serviceById(serviceId);
        if (!service)
            return;
        const auth = root.cred(service.id);
        if (service.kind === "sabnzbd") {
            let extra = {};
            let mode = action;
            if (action === "pause-item") {
                mode = "queue";
                extra = { name: "pause", value: String(itemId || "") };
            } else if (action === "resume-item") {
                mode = "queue";
                extra = { name: "resume", value: String(itemId || "") };
            } else {
                return;
            }
            root.commandReq(service, {
                url: Model.sabApiUrl(service.url),
                method: "POST",
                bodyText: Model.sabBody(auth.apiKey, mode, extra)
            });
        }
        if (service.kind === "qbittorrent") {
            const hashes = String(itemId || "");
            // The session cookie only once a login gave one, as the poll does:
            // a client that asks for no login has no cookie jar, and a command
            // that names a missing jar never goes out.
            const jar = root.qbitReady[service.id] === true ? root.cookiePath(service.id) : "";
            if (action === "remove-item" || action === "remove-item-files") {
                // Exactly one torrent: never "all", never a list.
                if (!Model.isTorrentHash(hashes))
                    return;
                root.commandReq(service, {
                    url: Model.qbitDeleteUrl(service.url),
                    method: "POST",
                    bodyText: Model.qbitDeleteBody(hashes, action === "remove-item-files"),
                    cookieRead: jar
                });
            } else if (action === "pause-item" || action === "resume-item") {
                const pause = action === "pause-item";
                // qBittorrent renamed pause/resume to stop/start in 5.0; both
                // are sent, and the one a version does not know answers 404.
                root.commandReq(service, {
                    url: pause ? Model.qbitPauseUrl(service.url) : Model.qbitResumeUrl(service.url),
                    method: "POST",
                    bodyText: Model.qbitHashesBody(hashes),
                    cookieRead: jar
                });
                root.commandReq(service, {
                    url: pause ? Model.qbitStopUrl(service.url) : Model.qbitStartUrl(service.url),
                    method: "POST",
                    bodyText: Model.qbitHashesBody(hashes),
                    cookieRead: jar
                });
            } else {
                return;
            }
        }
        if (service.kind === "seerr" && action === "request-media") {
            // One movie or series by its media key, and never twice at once.
            const media = String(itemId || "");
            const body = Model.seerrCreateBody(media);
            if (!body || root.seerrAskedFor(service.id, media) === "sending")
                return;
            root.setSeerrAsked(service.id, media, "sending");
            root.enqueue({
                kind: "seerr-create",
                serviceId: service.id,
                url: Model.seerrCreateUrl(service.url),
                method: "POST",
                headerText: auth.apiKey ? Model.headerApiKey(auth.apiKey) : "",
                bodyText: body,
                json: true,
                mediaKey: media
            });
            root.pump();
            return;
        }
        if (service.kind === "seerr") {
            const request = String(itemId || "");
            if ((action !== "approve-item" && action !== "decline-item") || !Model.isSeerrRequestId(request))
                return;
            root.commandReq(service, {
                url: Model.seerrDecisionUrl(service.url, request, action === "approve-item"),
                method: "POST",
                headerText: auth.apiKey ? Model.headerApiKey(auth.apiKey) : ""
            });
            // The answered request leaves the list now, not at the next poll:
            // page 1, and the page shown when it is another.
            root.enqueueSeerr(service, true);
            if (root.detailQueueId === service.id && root.detailQueuePage > 1)
                root.turnQueuePage(service.id, 0);
        }
        // The polls ask for page 1 only: a removed, paused or resumed job on a
        // later page shows its change once that page is asked for again,
        // behind the command in the queue.
        if ((service.kind === "sabnzbd" || service.kind === "qbittorrent") && root.detailQueueId === service.id && root.detailQueuePage > 1)
            root.turnQueuePage(service.id, 0);
        Qt.callLater(root.forcePoll);
    }

    function posterPath(serviceId, posterId) {
        return Model.posterCachePath(root.cacheDir, serviceId, posterId);
    }

    function fanartPath(serviceId, posterId) {
        return Model.fanartCachePath(root.cacheDir, serviceId, posterId);
    }

    function mediaPath(serviceId, itemId) {
        return Model.jellyfinCachePath(root.cacheDir, serviceId, itemId);
    }

    function seerrPosterFile(serviceId, posterPath) {
        return Model.seerrPosterCachePath(root.cacheDir, serviceId, posterPath);
    }

    function copyMap(obj) {
        const next = {};
        if (!obj)
            return next;
        for (const k in obj)
            next[k] = obj[k];
        return next;
    }

    function enqueueArt(req) {
        const path = req && req.outputPath;
        if (!path || root.artReady[path] || root.artPending[path])
            return;
        const pending = root.copyMap(root.artPending);
        pending[path] = true;
        root.artPending = pending;
        root.enqueue(req);
    }

    function finishArt(path, ok) {
        if (!path)
            return;
        const pending = root.copyMap(root.artPending);
        delete pending[path];
        root.artPending = pending;
        if (!ok || root.artReady[path])
            return;
        const ready = root.copyMap(root.artReady);
        ready[path] = true;
        root.artReady = ready;
        const rev = root.copyMap(root.artRev);
        rev[path] = (rev[path] || 0) + 1;
        root.artRev = rev;
    }

    Process {
        id: settingsWriter

        stdinEnabled: true
        stdout: StdioCollector {}
        stderr: StdioCollector {
            id: settingsErr
        }
        onStarted: {
            write(JSON.stringify({ settings: root.settingsWriting }) + "\n");
            stdinEnabled = false;
        }
        onExited: code => {
            stdinEnabled = true;
            root.finishSettingsWrite(code === 0);
        }
    }

    FileView {
        id: credsFile

        // Loaded after its path appears, not in the same turn: nothing polls
        // until it answered (credsState).
        path: root.dirsReady ? root.credsPath : ""
        blockLoading: true
        watchChanges: true
        printErrors: false
        onLoaded: {
            const raw = text();
            root.credentials = Model.parseCredentials(raw);
            root.setCredsState(Model.credentialsReadable(raw) ? "ok" : "error", "is not a JSON object");
        }
        onLoadFailed: error => {
            root.credentials = ({});
            root.setCredsState(error === FileViewError.FileNotFound ? "ok" : "error", FileViewError.toString(error));
        }
        onFileChanged: reload()
    }

    FileView {
        id: seenFile

        path: root.dirsReady ? root.seenPath : ""
        blockLoading: true
        watchChanges: false
        printErrors: false
        onLoaded: {
            root.seenIds = Model.parseSeenFile(text());
            root.seenWritten = Model.serializeSeenFile(root.seenIds);
            root.seenLoaded = true;
        }
        onLoadFailed: {
            root.seenIds = [];
            root.seenLoaded = true;
        }
    }

    // Which state directory this HOME uses (Model.chooseStateDir), then the
    // 0700 state and cache directories, then what the cache already holds.
    Process {
        id: stateProbe

        command: Model.stateDirProbeCmd(root.haseenStateDir, root.legacyStateDir)
        stdout: StdioCollector {
            id: stateProbeOut
            waitForEnd: true
        }
        onExited: code => {
            root.stateDir = code === 0 && stateProbeOut.text !== "" ? stateProbeOut.text : root.haseenStateDir;
            ensureDirProc.command = Model.ensurePrivateDirsCmd(root.stateDir, root.cacheDir);
            ensureDirProc.running = true;
        }
    }

    Process {
        id: ensureDirProc

        onExited: code => {
            if (code !== 0) {
                console.warn("haseen.omarr: cannot make the private directories", root.stateDir, root.cacheDir);
                return;
            }
            cacheIndexProc.command = ["ls", "-1", "--", root.cacheDir];
            cacheIndexProc.running = true;
        }
    }

    Process {
        id: cacheIndexProc

        stdout: StdioCollector {
            id: cacheIndexOut
            waitForEnd: true
        }
        onExited: {
            const ready = {};
            const lines = String(cacheIndexOut.text || "").split("\n");
            for (let i = 0; i < lines.length; i++) {
                const name = String(lines[i] || "").trim();
                if (!name || name.indexOf(".jpg") === -1)
                    continue;
                ready[root.cacheDir + "/" + name] = true;
            }
            root.artReady = ready;
            root.retiredIds = Model.cachedServiceIds(lines.map(line => String(line || "").trim()));
            root.dirsReady = true;
            root.rebuildSnapshots();
        }
    }

    Process {
        id: secretProc

        stdinEnabled: true
        onStarted: {
            write(root.pendingWriteText);
            stdinEnabled = false;
        }
        onExited: code => {
            stdinEnabled = true;
            const thenKind = root.pendingWriteThen;
            root.pendingWriteText = "";
            root.pendingWriteThen = "";
            if (code !== 0) {
                if (thenKind === "body" || thenKind === "curl") {
                    root.settling = true;
                    try {
                        root.handleFailure();
                    } finally {
                        root.currentReq = null;
                        root.settling = false;
                    }
                }
                Qt.callLater(root.pumpWrites);
                Qt.callLater(root.pump);
                return;
            }
            if (thenKind === "body") {
                const req = root.currentReq;
                if (req && req.bodyText)
                    root.enqueueWrite(root.cacheDir, "body.txt", req.bodyText, "curl");
            } else if (thenKind === "curl") {
                root.runCurl(root.currentReq);
            }
            Qt.callLater(root.pumpWrites);
            Qt.callLater(root.pump);
        }
    }

    // The download card's sender (see syncProgressNote).
    Process {
        id: progressNote

        stdout: SplitParser {
            onRead: line => {
                const text = String(line).trim();
                if (root.progressNoteId === "" && /^[0-9]+$/.test(text))
                    root.progressNoteId = text;
            }
        }
        onExited: {
            const stopped = root.progressNoteStopping;
            root.progressNoteStopping = false;
            root.progressNoteId = "";
            root.progressNoteShown = "";
            // Closed by the user (or Hide): those jobs stay hidden until they end.
            if (!stopped)
                root.dismissProgressToast();
        }
    }

    Process {
        id: apiProc

        stdout: StdioCollector {
            id: apiOut
            waitForEnd: true
        }
        onExited: exitCode => {
            root.settling = true;
            try {
                if (root.currentReq && root.currentReq.kind === "scan") {
                    if (exitCode === 0)
                        root.handleSuccess(apiOut.text);
                } else if (exitCode !== 0) {
                    root.handleFailure();
                } else {
                    root.handleSuccess(apiOut.text);
                }
            } finally {
                root.currentReq = null;
                root.settling = false;
            }
            if (!root.reqQueue.length) {
                root.seeding = false;
                root.persistSeen();
                root.finishScanIfIdle();
            }
            Qt.callLater(root.pump);
        }
    }

    // The poll at the configured cadence (pollSeconds, at least 5 s): a
    // fixed 5 s tick counts toward it, because the timer rule wants a
    // literal interval (a cadence that is not a multiple of 5 rounds up).
    // With no service there is nothing to poll, and each poll would rewrite
    // an empty feed.json every FEED_MAX_WRITE_MS (architecture 6: no work
    // while idle); addService polls the first one at once.
    // haseen:sample
    Timer {
        id: pollTick

        interval: 5000
        running: root.ready && root.configured
        repeat: true
        onTriggered: {
            root.pollElapsed += 5;
            if (root.pollElapsed < Math.max(5, root.pollSeconds))
                return;
            root.pollElapsed = 0;
            root.forcePoll();
        }
    }

    // A faster full poll while the panel is open.
    // haseen:sample
    Timer {
        interval: 8000
        running: root.panelOpen && root.ready
        repeat: true
        onTriggered: {
            if (!root.reqQueue.length && !apiProc.running)
                root.forcePoll();
        }
    }

    // SABnzbd and qBittorrent every 2 s (Model.DOWNLOAD_POLL_MS), so the
    // download card follows a job; only while one runs or the panel is open.
    // haseen:sample
    Timer {
        interval: 2000
        running: root.ready && (root.downloadsActive || root.panelOpen)
        repeat: true
        onTriggered: root.forceDownloaderPoll()
    }

    onServicesChanged: root.rebuildSnapshots()
    onShowProgressToastChanged: root.syncProgressNote()
    onPanelOpenChanged: {
        if (root.panelOpen)
            root.forcePoll();
    }

    Component.onCompleted: stateProbe.running = true
    Component.onDestruction: {
        root.progressNoteStopping = true;
        progressNote.running = false;
    }

    // Test hook (settings.debugIpc): the service's state as JSON.
    IpcHandler {
        target: "haseen.omarr"
        enabled: root.debugIpc

        function state(): string {
            return JSON.stringify({
                stateDir: root.stateDir,
                cacheDir: root.cacheDir,
                dirsReady: root.dirsReady,
                credsState: root.credsState,
                configured: root.configured,
                pollTicking: root.pollTicking,
                services: root.services.length,
                badgeCount: root.badgeCount,
                badgeUrgent: root.badgeUrgent,
                statusText: root.statusText,
                notes: root.sentNotes
            });
        }

        function poll(): void {
            root.forcePoll();
        }
    }
}
