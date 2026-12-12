#!/usr/bin/env node
const assert = require("node:assert/strict")
const fs = require("fs")
const os = require("os")
const path = require("path")
const { spawnSync } = require("node:child_process")
const Model = require("../Model.js")

function eq(rows) {
  for (const [actual, expected, msg] of rows) assert.equal(actual, expected, msg)
}

function has(rows) {
  for (const [text, frag, msg] of rows) assert.ok(String(text).indexOf(frag) !== -1, msg)
}

eq([
  [Model.PLUGIN_ID, "haseen.omarr", "plugin id"], [Model.API_MAX_BYTES, 2 * 1024 * 1024, "api max"],
  [Model.curlBounds(0).join(" "), "--connect-timeout 4 --max-time 20 --max-filesize 2097152", "curl bounds fallback"],
  [Model.normalizeUrl(" http://box:8989/ "), "http://box:8989", "normalizeUrl trim"], [Model.normalizeUrl(""), "", "normalizeUrl empty"]
])
has([[Model.curlBounds(Model.IMAGE_MAX_BYTES).join(" "), "8388608", "image bounds"]])
;[
  ["http://127.0.0.1:8989", true, "http ok"],
  ["https://media.lan", true, "https ok"],
  ["ftp://x", false, "ftp rejected"],
  ["javascript:alert(1)", false, "js rejected"],
  ["", false, "empty url rejected"]
].forEach(([url, ok, msg]) => assert.equal(Model.isHttpUrl(url), ok, msg))

var empty = Model.defaultSettings()
eq([
  [empty.services.length, 0, "default services"], [empty.pollSeconds, 30, "default poll"],
  [empty.pageSize, 20, "default page size"], [empty.density, "comfortable", "default density"],
  [empty.showProgressToast, true, "progress toast on"]
])
assert.ok(empty.showCalendar === undefined && empty.showQueue === undefined, "no global panes")

// haseen: the settings object the shell hands the plugin (manifest defaults
// merged with shell.json plugins."haseen.omarr".settings), not Omarchy's whole
// shell.json document.
var fromBar = Model.pluginSettings({
  pollSeconds: 15,
  pageSize: 10,
  density: "compact",
  showCalendar: false,
  showArrQueue: true,
  showQueue: false,
  services: [
    { kind: "sonarr", url: "http://127.0.0.1:8989/", name: "TV" },
    { kind: "sabnzbd", url: "http://127.0.0.1:8080/", name: "SABnzbd" }
  ]
})
eq([
  [fromBar.pollSeconds, 15, "poll from shell.json"], [fromBar.pageSize, 10, "page size from shell.json"],
  [fromBar.density, "compact", "density from shell.json"], [fromBar.services.length, 2, "two services"],
  [fromBar.services[0].kind, "sonarr", "kind"], [fromBar.services[0].url, "http://127.0.0.1:8989", "url stripped"],
  [fromBar.services[0].group, "Media", "default group"], [fromBar.services[0].notifyGrab, true, "notify grab default"],
  [fromBar.services[0].showQueue, true, "legacy showArrQueue migrates"], [fromBar.services[0].showCalendar, false, "legacy showCalendar migrates"],
  [fromBar.services[1].showQueue, false, "legacy showQueue off migrates to sab"], [fromBar.services[1].showCalendar, false, "sab has no calendar"],
  [Model.normalizeService({ kind: "sonarr" }).showQueue, false, "sonarr queue off"], [Model.normalizeService({ kind: "sonarr" }).showCalendar, true, "sonarr calendar on"],
  [Model.normalizeService({ kind: "sabnzbd" }).showQueue, true, "sab queue on"],
  [Model.normalizeService({ kind: "sonarr", showQueue: true }).showQueue, true, "sonarr queue opt in"],
  [Model.normalizeSettings({}).showProgressToast, true, "progress toast default"],
  [Model.normalizeSettings({ showProgressToast: false }).showProgressToast, false, "progress toast off"],
  [Model.settingsPayload({}).showProgressToast, true, "payload keeps progress toast"],
  [Model.settingsPayload({ showProgressToast: false }).showProgressToast, false, "payload progress toast off"]
])
assert.ok(!("showQueue" in Model.settingsPayload({})), "payload drops global queue")
assert.ok(!("showCalendar" in Model.settingsPayload({})), "payload drops global calendar")
assert.ok(!("showArrQueue" in Model.settingsPayload({})), "payload drops global arr queue")

assert.equal(Model.pluginSettings({}).services.length, 0, "missing config")
assert.equal(Model.pluginSettings({ services: [{ kind: "radarr", url: "http://r:7878" }] }).services[0].kind, "radarr", "services from settings")
assert.equal(Model.pluginSettings(null).services.length, 0, "no settings object")
assert.ok(!("id" in Model.settingsPayload({})), "haseen: the payload carries no Omarchy entry id")

var bogus = Model.normalizeService({ kind: "nope", url: "not-a-url" }, 0)
assert.equal(bogus.kind, "generic", "unknown kind")
assert.equal(bogus.url, "", "invalid url dropped")

var idA = Model.newServiceId([])
var idB = Model.newServiceId([{ id: "svc-1" }, { id: "svc-4" }])
assert.ok(idA.indexOf("svc-") === 0, "new id prefix")
assert.equal(idB, "svc-5", "new id increments")
// A removed service's id is never handed out again: its posters and cookie
// jar in the cache would go to the new one.
eq([
  [Model.newServiceId([{ id: "svc-1" }], ["svc-2"]), "svc-3", "a retired id is skipped"],
  [Model.cachedServiceIds(["svc-2-12-poster-hd.jpg", "qbit-svc-7.cookies", "svc-2-9-fanart-hd.jpg", "header.txt", "svc-x.jpg"]).join(","), "svc-2,svc-7", "the cache's ids"],
  [Model.addService(Model.defaultSettings(), { kind: "radarr", url: "http://127.0.0.1:7878" }, ["svc-2"]).services[0].id, "svc-3", "a new service skips them"]
])

var s1 = Model.addService(Model.defaultSettings(), { kind: "sonarr", url: "http://127.0.0.1:8989" })
assert.equal(s1.services.length, 1, "add service")
assert.equal(s1.services[0].name, "Sonarr", "kind default name")
assert.ok(s1.services[0].showQueue === false, "add sonarr queue off")
assert.ok(s1.services[0].showCalendar === true, "add sonarr calendar on")
var s2 = Model.addService(s1, { kind: "radarr", url: "http://127.0.0.1:7878" })
assert.equal(s2.services.length, 2, "second service")
var twoSonarr = Model.addService(s1, { kind: "sonarr", url: "http://192.168.2.200:8989", name: "Sonarr 4K" })
assert.equal(twoSonarr.services.length, 2, "two sonarrs")
assert.equal(twoSonarr.services[0].kind, "sonarr", "first remains sonarr")
assert.equal(twoSonarr.services[1].kind, "sonarr", "second is sonarr")
assert.ok(twoSonarr.services[0].id !== twoSonarr.services[1].id, "sonarrs get distinct ids")
var twoKeys = Model.setCredential({}, twoSonarr.services[0].id, { apiKey: "aaa" })
twoKeys = Model.setCredential(twoKeys, twoSonarr.services[1].id, { apiKey: "bbb" })
assert.equal(Model.credentialFor(twoKeys, twoSonarr.services[0].id).apiKey, "aaa", "first sonarr key")
assert.equal(Model.credentialFor(twoKeys, twoSonarr.services[1].id).apiKey, "bbb", "second sonarr key")

assert.ok(Model.kindNeedsApiKey("sonarr") && Model.kindNeedsApiKey("radarr") && Model.kindNeedsApiKey("sabnzbd") && Model.kindNeedsApiKey("jellyfin"), "arr/sab/media need api key")
assert.ok(Model.KINDS.indexOf("plex") === -1, "plex is not a selectable kind")
assert.ok(Model.kindNeedsApiKey("plex") === false, "plex needs no api key: unsupported")
assert.ok(!Model.kindNeedsApiKey("generic") && !Model.kindNeedsApiKey("qbittorrent"), "generic/qbit no api key")
assert.ok(Model.kindNeedsUserPass("qbittorrent"), "qbit needs user/pass")
assert.ok(!Model.kindNeedsUserPass("sonarr"), "sonarr no user/pass")
assert.ok(Model.kindNeedsUsername("jellyfin"), "jellyfin accepts profile name")
assert.ok(!Model.kindNeedsUserPass("jellyfin"), "jellyfin profile needs no password")
assert.ok(Model.isMediaKind("jellyfin") && Model.isMediaKind("plex") === false, "jellyfin is the only media kind")
assert.equal(Model.defaultUrlForKind("jellyfin"), "http://127.0.0.1:8096", "jellyfin default url")
assert.equal(Model.uniqueServiceName([], "sonarr"), "Sonarr", "first sonarr name")
assert.equal(Model.uniqueServiceName(s1.services, "sonarr"), "Sonarr 2", "second sonarr name")
assert.equal(Model.uniqueServiceName(twoSonarr.services, "sonarr"), "Sonarr 2", "third default skips 4K custom")

var collided = Model.normalizeSettings({
  services: [
    { id: "svc-2", kind: "sonarr", url: "http://a:8989" },
    { kind: "sonarr", url: "http://b:8989" }
  ]
})
assert.equal(collided.services.length, 2, "colliding ids kept both")
assert.ok(collided.services[0].id !== collided.services[1].id, "normalize uniquifies ids")
assert.equal(collided.services[0].kind, "sonarr", "collided first kind")
assert.equal(collided.services[1].kind, "sonarr", "collided second kind")
var s3 = Model.updateService(s2, s2.services[0].id, { name: "TV" })
assert.equal(s3.services[0].name, "TV", "rename")
var s4 = Model.moveService(s3, s3.services[0].id, 1)
assert.equal(s4.services[0].kind, "radarr", "moved down")
var s5 = Model.removeService(s4, s4.services[0].id)
assert.equal(s5.services.length, 1, "removed")
assert.equal(s5.services[0].kind, "sonarr", "remaining")

var grouped = Model.groupedServices([
  { id: "a", group: "Other", order: 2, name: "HA" },
  { id: "b", group: "Media", order: 0, name: "Sonarr" },
  { id: "c", group: "Media", order: 1, name: "Radarr" }
])
assert.equal(grouped.length, 2, "two groups")
assert.equal(grouped[0].group, "Media", "media first")
assert.equal(grouped[0].services.length, 2, "media members")
assert.equal(grouped[1].group, "Other", "other second")

var blankGroup = Model.normalizeService({ kind: "sonarr", url: "http://s:8989", group: "" }, 0)
assert.equal(blankGroup.group, "", "empty group is kept")
assert.equal(Model.normalizeService({ kind: "sonarr", url: "http://s:8989", group: "  Night  " }, 0).group, "Night", "group trimmed")
assert.equal(Model.normalizeService({ kind: "sonarr", url: "http://s:8989" }, 0).group, "Media", "missing group uses kind default")
var cleared = Model.updateService({
  services: [{ id: "svc-1", kind: "sonarr", url: "http://s:8989", group: "Other" }]
}, "svc-1", { group: "" })
assert.equal(cleared.services[0].group, "", "update can clear group")

var regroup = Model.groupedServices([
  { id: "a", group: "", order: 0, name: "Ungrouped" },
  { id: "b", group: "Media", order: 2, name: "Later media" },
  { id: "c", group: "Media", order: 1, name: "First media" },
  { id: "d", group: "Downloads", order: 3, name: "SAB" }
])
assert.equal(regroup.length, 3, "named groups plus ungrouped")
assert.equal(regroup[0].group, "Downloads", "groups sort alphabetically")
assert.equal(regroup[1].group, "Media", "media after downloads")
assert.equal(regroup[1].services[0].name, "First media", "within group by order")
assert.equal(regroup[1].services[1].name, "Later media", "within group second")
assert.equal(regroup[2].group, "", "ungrouped last")
assert.equal(regroup[2].services[0].name, "Ungrouped", "ungrouped member")

var stale = Model.emptySnapshot({ id: "svc-1", kind: "sonarr", name: "Old", url: "http://old", group: "Other" })
stale.health = "up"
var synced = Model.applyServiceMeta(stale, { id: "svc-1", kind: "sonarr", name: "Sonarr LQ", url: "http://new", group: "Media" })
assert.equal(synced.group, "Media", "meta sync group")
assert.equal(synced.name, "Sonarr LQ", "meta sync name")
assert.equal(synced.health, "up", "meta sync keeps health")

var withOrder = Model.applyServiceMeta(Model.emptySnapshot({ id: "a" }), {
  id: "a", kind: "sonarr", name: "Later", group: "Media", order: 2
})
assert.equal(withOrder.order, 2, "snapshot keeps service order")
var unorderedSnaps = [
  Model.applyServiceMeta(Model.emptySnapshot({ id: "a" }), {
    id: "a", kind: "sonarr", name: "First", group: "Media", order: 1
  }),
  Model.applyServiceMeta(Model.emptySnapshot({ id: "b" }), {
    id: "b", kind: "sonarr", name: "Second", group: "Media", order: 0
  })
]
var fleet = Model.groupedServices(unorderedSnaps)
assert.equal(fleet[0].services[0].id, "b", "fleet list sorts by service order")
assert.equal(fleet[0].services[1].id, "a", "fleet list follows moved order")

var creds = Model.parseCredentials('{"svc-1":{"apiKey":"abc"}}')
assert.equal(Model.credentialFor(creds, "svc-1").apiKey, "abc", "cred read")
var creds2 = Model.setCredential(creds, "svc-1", { username: "admin" })
assert.equal(creds2["svc-1"].apiKey, "abc", "cred merge keeps key")
assert.equal(creds2["svc-1"].username, "admin", "cred merge username")
assert.ok(Model.parseCredentials("nope")["x"] === undefined, "bad creds")
assert.equal(Model.credentialsReadable(""), true, "no credentials file text: readable, no keys")
assert.equal(Model.credentialsReadable(" \n"), true, "blank credentials: readable")
assert.equal(Model.credentialsReadable('{"svc-1":{"apiKey":"abc"}}'), true, "credentials object: readable")
assert.equal(Model.credentialsReadable("nope"), false, "corrupt credentials: keys unknown, not absent")
assert.equal(Model.credentialsReadable("[]"), false, "credentials array: unreadable")
assert.equal(Model.credentialsReadable("null"), false, "credentials null: unreadable")
assert.ok(Model.serializeCredentials({ "svc-1": { apiKey: "z" } }).indexOf("svc-1") !== -1, "serialize creds")

assert.equal(Model.parseSeenFile('["a","b"]').join(","), "a,b", "seen parse")
assert.equal(Model.parseSeenFile("x").length, 0, "seen bad")
assert.equal(Model.rememberIds(["1"], ["1", "2"]).join(","), "1,2", "remember")
var longSeen = []
for (var i = 0; i < Model.SEEN_LIMIT + 5; i++) longSeen.push(String(i))
assert.equal(Model.rememberIds(longSeen, ["new"]).length, Model.SEEN_LIMIT, "seen cap")

var range = Model.arrCalendarRange(new Date(Date.UTC(2026, 7, 26)), 7)
assert.equal(range.start, "2026-08-26", "cal start")
assert.equal(range.end, "2026-09-02", "cal end")

assert.equal(Model.arrStatusUrl("http://s:8989"), "http://s:8989/api/v3/system/status", "status url")
eq([
  [Model.LIST_PAGE_SIZE, 20, "page size"], [Model.clampPageSize(10), 10, "page size ok"],
  [Model.clampPageSize(1), 5, "page size min"], [Model.clampPageSize(999), 50, "page size max"],
  [Model.clampPageSize("nope"), 20, "page size fallback"], [Model.normalizeSettings({ pageSize: 40 }).pageSize, 40, "normalize page size"],
  [Model.listOffset(2, 10), 10, "offset custom size"], [Model.listPage(0), 1, "page min"],
  [Model.listPage(-2), 1, "page negative"], [Model.listPage(3), 3, "page 3"],
  [Model.listOffset(1), 0, "offset page 1"], [Model.listOffset(2), 20, "offset page 2"],
  [Model.arrQueueUrl("http://s:8989", 2, 10), "http://s:8989/api/v3/queue?page=2&pageSize=10", "arr custom page size"],
  [Model.arrQueueUrl("http://s:8989"), "http://s:8989/api/v3/queue?page=1&pageSize=20", "queue url"],
  [Model.arrQueueUrl("http://s:8989", 2), "http://s:8989/api/v3/queue?page=2&pageSize=20", "queue page 2"],
  [Model.arrTotalRecords('{"totalRecords":247,"records":[]}'), 247, "arr total"], [Model.arrTotalRecords("nope"), 0, "arr total junk"],
  [Model.listPager(1, 10, 25, 10).label, "1-10 of 25", "pager custom label"], [Model.listPager(2, 10, 0, 10).hasNext, true, "pager custom full page"]
])
has([
  [Model.qbitTorrentsUrl("http://q:8080", 2, 10), "limit=10", "qbit custom limit"],
  [Model.qbitTorrentsUrl("http://q:8080", 2, 10), "offset=10", "qbit custom offset"],
  [Model.sabBody("k", "queue", null, 10), "limit=10", "sab custom limit"]
])
var pager = Model.listPager(1, 20, 247)
assert.equal(pager.hasNext, true, "pager next")
assert.equal(pager.hasPrev, false, "pager prev")
assert.equal(pager.label, "1-20 of 247", "pager label")
var pageTwo = Model.listPager(2, 20, 0)
assert.equal(pageTwo.hasPrev, true, "unknown total prev")
assert.equal(pageTwo.hasNext, true, "full page implies more")
assert.equal(pageTwo.label, "21-40", "pager label no total")
var lastPage = Model.listPager(2, 5, 0)
assert.equal(lastPage.hasNext, false, "short page is last")
assert.equal(Model.listPager(1, 3, 3).hasNext, false, "exact total no next")
has([
  [Model.arrCalendarUrl("http://s:8989", "2026-08-26", "2026-09-02"), "start=2026-08-26", "cal url"],
  [Model.arrCalendarUrl("http://s:8989", "2026-08-26", "2026-09-02"), "includeSeries=true", "cal include series"],
  [Model.arrWantedUrl("http://s:8989", "sonarr"), "includeSeries=true", "wanted include series"],
  [Model.arrHistoryUrl("http://s:8989", "sonarr"), "/api/v3/history?", "arr history url"],
  [Model.arrHistoryUrl("http://s:8989", "sonarr"), "includeSeries=true", "arr history series"],
  [Model.arrHistoryUrl("http://r:7878", "radarr"), "includeMovie=true", "arr history movie"]
])
eq([
  [Model.arrPosterUrl("http://s:8989", "sonarr", 12), "http://s:8989/api/v3/mediacover/12/poster-500.jpg", "poster url"],
  [Model.arrFanartUrl("http://s:8989", 12), "http://s:8989/api/v3/mediacover/12/fanart.jpg", "fanart url"],
  [Model.formatRating(8.4, "imdb"), "IMDb 8.4", "imdb rating label"], [Model.formatRating(8.5, ""), "8.5", "generic rating"],
  [Model.formatRating(0, "imdb"), "", "empty rating"]
])

var status = Model.parseArrStatus('{"version":"4.0.1","appName":"Sonarr"}')
assert.equal(status.version, "4.0.1", "arr version")
assert.ok(status.healthy === true, "arr healthy")
assert.equal(Model.parseArrStatus("nope").healthy, false, "arr status junk")

var fixtureQueue = fs.readFileSync(path.join(__dirname, "fixtures/sonarr-queue.json"), "utf8")
var queue = Model.parseArrQueue(fixtureQueue, "sonarr")
eq([
  [queue.length, 1, "arr queue len"], [queue[0].progress, 0.75, "arr progress"],
  [queue[0].title, "Show.S01E01", "arr queue title"], [queue[0].protocol, "torrent", "arr queue protocol"],
  [queue[0].timeleft, "00:10:00", "arr queue eta"], [queue[0].status, "downloading", "arr queue status"]
])
var warned = Model.parseArrQueue(JSON.stringify({
  records: [{ id: 2, title: "X", status: "downloading", trackedDownloadStatus: "warning", protocol: "usenet", timeleft: "00:05:00", size: 10, sizeleft: 5 }]
}), "sonarr")
assert.equal(warned[0].status, "warning", "arr queue warning status")
assert.ok(Model.isActiveDownload(warned[0]), "warning still downloading")
assert.equal(Model.queueLine(warned[0]), "warning · usenet · 5m", "queue line warning")
assert.equal(Model.queueLine(queue[0]), "downloading · torrent · 10m", "queue line eta")
assert.equal(Model.formatTimeLeft("00:10:00"), "10m", "format timeleft")
assert.equal(Model.formatTimeLeft("01:05:00"), "1h 5m", "format timeleft hours")
assert.equal(Model.formatTimeLeft("00:00:00"), "", "format timeleft zero")
// SABnzbd's [D:]HH:MM:SS and the .NET span Sonarr and Radarr write.
assert.equal(Model.formatTimeLeft("2:05:30:00"), "2d", "format timeleft sabnzbd days")
assert.equal(Model.formatTimeLeft("1.02:03:04"), "1d", "format timeleft .NET days")
assert.equal(Model.formatTimeLeft("00:12:34.5678"), "12m", "format timeleft .NET fraction")

var cal = Model.parseArrCalendar(JSON.stringify([
  {
    id: 4,
    airDate: "2026-08-26",
    hasFile: false,
    monitored: true,
    series: { title: "Show", id: 3, titleSlug: "show" },
    seasonNumber: 1,
    episodeNumber: 2,
    title: "Next"
  }
]), "sonarr")
assert.equal(cal[0].title, "Show", "cal series")
assert.equal(cal[0].subtitle, "S01E02 Next", "cal episode")
assert.equal(cal[0].posterId, "3", "cal poster")
assert.equal(cal[0].slug, "show", "cal series slug")
assert.equal(cal[0].rating, 0, "cal no rating")

var calRated = Model.parseArrCalendar(JSON.stringify([
  {
    id: 40,
    airDate: "2026-08-26",
    seasonNumber: 1,
    episodeNumber: 1,
    title: "Pilot",
    series: { title: "Show", id: 3, ratings: { votes: 10, value: 8.5 } }
  }
]), "sonarr")
assert.equal(calRated[0].rating, 8.5, "sonarr series rating")
assert.equal(calRated[0].ratingSource, "", "sonarr rating is not imdb")

var calFlat = Model.parseArrCalendar(JSON.stringify([
  {
    id: 5,
    airDate: "2026-08-27",
    title: "The Episode",
    seasonNumber: 2,
    episodeNumber: 3,
    seriesTitle: "The Show",
    seriesId: 9
  }
]), "sonarr")
assert.equal(calFlat[0].title, "The Show", "cal seriesTitle fallback")
assert.equal(calFlat[0].subtitle, "S02E03 The Episode", "cal episode stays subtitle")
assert.equal(calFlat[0].posterId, "9", "cal seriesId poster")

var calBare = Model.parseArrCalendar(JSON.stringify([
  { id: 6, title: "Naked Episode", seasonNumber: 1, episodeNumber: 1 }
]), "sonarr")
assert.equal(calBare[0].title, "", "cal no series not episode title")
assert.ok(calBare[0].subtitle.indexOf("Naked Episode") !== -1, "cal episode in subtitle")

var wed = new Date(2026, 7, 26)
eq([
  [Model.calendarDayKey("2026-08-26"), "2026-08-26", "day key date"], [Model.calendarDayKey("2026-08-26T02:00:00Z"), "2026-08-26", "day key iso"],
  [Model.calendarDayKey(""), "", "day key empty"], [Model.calendarDayLabel("2026-08-26", wed), "Today", "label today"],
  [Model.calendarDayLabel("2026-08-27", wed), "Tomorrow", "label tomorrow"], [Model.calendarDayLabel("2026-08-28", wed), "Friday", "label friday"],
  [Model.calendarDayLabel("2026-09-02", wed), "Next Wednesday", "label next week"], [Model.calendarDateMeta("2026-08-26"), "26-08-26", "date meta"],
  [Model.calendarDateMeta("2026-08-26T18:00:00Z"), "26-08-26", "date meta iso"]
])
var groupedCal = Model.groupedCalendar([
  { id: "1", title: "B", airDate: "2026-08-27" },
  { id: "2", title: "A", airDate: "2026-08-26" },
  { id: "3", title: "C", airDate: "2026-08-26T18:00:00Z" }
], wed)
assert.equal(groupedCal.length, 2, "grouped two days")
assert.equal(groupedCal[0].day, "Today", "grouped today first")
assert.equal(groupedCal[0].heading, "Today · 26-08-26", "grouped heading has date")
assert.equal(groupedCal[1].heading, "Tomorrow · 27-08-26", "grouped tomorrow heading")
assert.equal(groupedCal[0].items.length, 2, "grouped two on today")
assert.equal(groupedCal[1].day, "Tomorrow", "grouped tomorrow")

var mixedDates = Model.groupedCalendar([
  { id: "hq-1", title: "HQ Friday", airDate: new Date(2026, 7, 28) },
  { id: "lq-1", title: "LQ Today", airDate: "2026-08-26" },
  { id: "hq-2", title: "HQ Tomorrow", airDate: "2026-08-27T06:00:00Z" }
], wed)
assert.equal(mixedDates.map(function(g) { return g.day }).join(","), "Today,Tomorrow,Friday", "mixed services regroup by day")

var lqSnap = Model.emptySnapshot({ id: "lq", kind: "sonarr", name: "Sonarr LQ", showCalendar: true })
lqSnap.health = "up"
lqSnap.calendar = [
  { id: "1", title: "LQ Friday", airDate: "2026-08-28" },
  { id: "2", title: "LQ Today", airDate: "2026-08-26" }
]
var hqSnap = Model.emptySnapshot({ id: "hq", kind: "sonarr", name: "Sonarr HQ", showCalendar: true })
hqSnap.health = "up"
hqSnap.calendar = [
  { id: "3", title: "HQ Tomorrow", airDate: "2026-08-27T00:00:00Z" }
]
var mergedCal = Model.mergeNow([lqSnap, hqSnap])
var mergedGroups = Model.groupedCalendar(mergedCal.calendar, wed)
assert.equal(mergedGroups.map(function(g) { return g.day }).join(","), "Today,Tomorrow,Friday", "merged now calendar by day")

lqSnap.calendar[1].rating = 8.5
lqSnap.calendar[1].ratingSource = ""
var mergedRated = Model.mergeNow([lqSnap])
var todayItems = mergedRated.calendar.filter(function(ev) { return ev.title === "LQ Today" })
assert.equal(todayItems[0].rating, 8.5, "merged rating")

// An episode is filed under its local day: 02:00 UTC is still the day before
// in New York and already the next day east of UTC+2.
var lateShow = Model.parseArrCalendar(JSON.stringify([
  { id: 5, airDate: "2026-12-11", airDateUtc: "2026-12-12T02:00:00Z", series: { title: "Late" }, seasonNumber: 1, episodeNumber: 1 }
]), "sonarr")
var lateDay = new Date("2026-12-12T02:00:00Z")
assert.equal(lateShow[0].airDate, lateDay.getFullYear() + "-" + String(lateDay.getMonth() + 1).padStart(2, "0") + "-" + String(lateDay.getDate()).padStart(2, "0"), "episode on its local day")
assert.equal(Model.parseArrCalendar(JSON.stringify([{ id: 6, airDate: "2026-12-11", series: { title: "Bare" } }]), "sonarr")[0].airDate,
  "2026-12-11", "episode without airDateUtc keeps airDate")
// A movie on the calendar for its digital release is filed under it, not under
// a theatrical date months gone; with every release past, the latest.
var released = Model.parseArrCalendar(JSON.stringify([
  { id: 10, title: "Digital", inCinemas: "2026-09-01T00:00:00Z", digitalRelease: "2026-12-15T00:00:00Z", physicalRelease: "2027-01-20T00:00:00Z" },
  { id: 11, title: "Past", inCinemas: "2026-09-01T00:00:00Z", digitalRelease: "2026-11-01T00:00:00Z" }
]), "radarr", 20, new Date(2026, 11, 11, 12))
assert.equal(released.filter(function(m) { return m.title === "Digital" })[0].airDate, "2026-12-15", "movie under its next release")
assert.equal(released.filter(function(m) { return m.title === "Past" })[0].airDate, "2026-11-01", "movie with every release past: the latest")

var movies = Model.parseArrCalendar(JSON.stringify([
  { id: 8, title: "Film", year: 2024, inCinemas: "2026-08-27", hasFile: false, monitored: true }
]), "radarr")
assert.equal(movies[0].title, "Film", "radarr cal")
assert.equal(movies[0].subtitle, "2024", "radarr year")

var movieRated = Model.parseArrCalendar(JSON.stringify([
  {
    id: 9,
    title: "Rated Film",
    year: 2025,
    inCinemas: "2026-08-27",
    ratings: { imdb: { votes: 100, value: 7.3 }, tmdb: { value: 6.1 } }
  }
]), "radarr")
assert.equal(movieRated[0].rating, 7.3, "radarr imdb rating")
assert.equal(movieRated[0].ratingSource, "imdb", "radarr rating source")

var wanted = Model.parseArrWanted(JSON.stringify({
  records: [{ id: 1, title: "Pilot", seasonNumber: 1, episodeNumber: 1, series: { title: "Show", id: 3 } }]
}), "sonarr")
assert.equal(wanted[0].title, "Show", "wanted series")

var wantedFlat = Model.parseArrWanted(JSON.stringify({
  records: [{ id: 2, title: "Pilot", seasonNumber: 1, episodeNumber: 1, seriesTitle: "Flat Show", seriesId: 8 }]
}), "sonarr")
assert.equal(wantedFlat[0].title, "Flat Show", "wanted seriesTitle fallback")
assert.equal(wantedFlat[0].posterId, "8", "wanted seriesId poster")

var arrHist = Model.parseArrHistory(JSON.stringify({
  records: [
    { id: 11, eventType: "grabbed", sourceTitle: "Show.S01E01", series: { title: "Show" }, episode: { seasonNumber: 1, episodeNumber: 1, title: "Pilot" } },
    { id: 12, eventType: "downloadFolderImported", sourceTitle: "Show.S01E01", series: { title: "Show" }, episode: { seasonNumber: 1, episodeNumber: 1, title: "Pilot" } },
    { id: 13, eventType: "downloadFailed", sourceTitle: "Show.S01E02", series: { title: "Show" } },
    { id: 14, eventType: "rssSync" }
  ]
}), "sonarr")
assert.equal(arrHist.length, 3, "arr history skips rss")
assert.equal(arrHist[0].status, "grabbed", "arr hist grab")
assert.equal(arrHist[1].status, "imported", "arr hist import")
assert.equal(arrHist[2].status, "failed", "arr hist fail")
assert.equal(arrHist[0].title, "Show", "arr hist series title")

var radHist = Model.parseArrHistory(JSON.stringify({
  records: [{ id: 21, eventType: "downloadFolderImported", sourceTitle: "Film.mkv", movie: { title: "Film" } }]
}), "radarr")
assert.equal(radHist[0].title, "Film", "radarr hist movie")
assert.equal(radHist[0].status, "imported", "radarr hist import")

var sab = Model.parseSabQueue(JSON.stringify({
  queue: {
    paused: false,
    speed: "1.5 M",
    speedlimit: "",
    mbleft: "100",
    timeleft: "0:12:00",
    kbpersec: 1536,
    noofslots: 40,
    slots: [{
      nzo_id: "SABnzbd_nzo_x",
      filename: "Show.nzb",
      status: "Downloading",
      mb: "800",
      mbleft: "200",
      percentage: "75"
    }]
  }
}))
assert.ok(sab.paused === false, "sab not paused")
assert.equal(sab.queue.length, 1, "sab slots")
assert.equal(sab.total, 40, "sab total")
assert.equal(sab.queue[0].id, "SABnzbd_nzo_x", "sab id")
assert.ok(sab.speed > 0, "sab speed")

var sabHist = Model.parseSabHistory(JSON.stringify({
  history: {
    slots: [
      { nzo_id: "done1", name: "A", status: "Completed" },
      { nzo_id: "fail1", name: "B", status: "Failed" }
    ]
  }
}))
assert.equal(sabHist[0].status, "completed", "hist complete")
assert.equal(sabHist[1].status, "failed", "hist fail")

var torrents = Model.parseQbitTorrents(JSON.stringify([
  { hash: "aa", name: "ubuntu.iso", state: "downloading", progress: 0.4, dlspeed: 1024, upspeed: 0, eta: 90, size: 1000 }
]))
assert.equal(torrents[0].id, "aa", "qbit hash")
assert.equal(torrents[0].progress, 0.4, "qbit progress")
var xfer = Model.parseQbitTransfer('{"dl_info_speed":2048,"up_info_speed":10}')
assert.equal(xfer.speed, 2048, "qbit xfer")

eq([[Model.headerApiKey("secret"), "X-Api-Key: secret\n", "api header"]])
has([
  [Model.sabBody("k", "queue"), "apikey=k", "sab body key"], [Model.sabBody("k", "queue"), "mode=queue", "sab body mode"],
  [Model.sabBody("k", "queue"), "limit=20", "sab queue limit"], [Model.sabBody("k", "queue"), "start=0", "sab queue start"],
  [Model.sabBody("k", "queue", { start: "20" }), "start=20", "sab queue page 2"], [Model.sabBody("k", "history"), "mode=history", "sab history mode"],
  [Model.sabBody("k", "history"), "archive=1", "sab history uses archive"], [Model.sabBody("k", "history", null, 10), "limit=10", "sab history custom limit"],
  [Model.qbitLoginBody("admin", "p a"), "username=admin", "qbit login"], [Model.qbitTorrentsUrl("http://q:8080"), "/api/v2/torrents/info?", "qbit torrents url"],
  [Model.qbitTorrentsUrl("http://q:8080"), "limit=20", "qbit limit"], [Model.qbitTorrentsUrl("http://q:8080"), "offset=0", "qbit offset 0"],
  [Model.qbitTorrentsUrl("http://q:8080", 2), "offset=20", "qbit page 2"]
])
eq([[Model.qbitLoginUrl("http://q:8080"), "http://q:8080/api/v2/auth/login", "qbit login url"]])
// qBittorrent refuses a wrong password with 200 "Fails.": that is a failed
// login, it marks the service down, and the same credentials wait an hour
// before they go out again (plan 193).
var refusedSnap = Model.applyLoginFailure(Object.assign(Model.emptySnapshot({ id: "q", kind: "qbittorrent", name: "qBittorrent" }), { health: "up", statusText: "Reachable" }))
eq([
  [Model.qbitLoginOk(200, "Ok."), true, "qbit login ok"], [Model.qbitLoginOk(200, "Fails."), false, "qbit 200 Fails. is refused"],
  [Model.qbitLoginOk(403, "Your IP address has been banned"), false, "qbit ban is refused"], [Model.qbitLoginOk(0, ""), false, "qbit no answer is no login"],
  [refusedSnap.health, "down", "a refused login is down"], [refusedSnap.statusText, "Login failed", "and says why"],
  [Model.decideHealth("up", 401, 0).commit, true, "a refused login commits at once"],
  [Model.QBIT_LOGIN_RETRY_MS, 3600000, "a refused login waits an hour"],
  [Model.qbitLoginHeld({ key: "k", at: 1000 }, "k", 1000 + 2000), true, "the same credentials wait"],
  [Model.qbitLoginHeld({ key: "k", at: 1000 }, "k", 1000 + Model.QBIT_LOGIN_RETRY_MS), false, "until the hour has passed"],
  [Model.qbitLoginHeld({ key: "k", at: 1000 }, "other", 1000 + 2000), false, "new credentials go out at once"],
  [Model.qbitLoginHeld({ key: "k", at: 5000 }, "k", 1000), false, "a clock set back does not hold forever"],
  [Model.qbitLoginHeld(undefined, "k", 1000), false, "nothing refused, nothing held"],
  [Model.qbitLoginHeld({ key: "", at: 1000 }, "", 1000), false, "an empty key never holds"]
])
// Only an answer about the credentials is a refusal. A proxy's 502 or 503
// while qBittorrent restarts, a 404, a 429 or no status is an error the
// next poll retries, never an hour's hold.
eq([
  [Model.qbitLoginOutcome(200, "Ok."), "ok", "qbit outcome ok"],
  [Model.qbitLoginOutcome(204, ""), "ok", "qbit outcome ok without a body"],
  [Model.qbitLoginOutcome(200, "Fails."), "refused", "qbit outcome Fails. refused"],
  [Model.qbitLoginOutcome(401, ""), "refused", "qbit outcome 401 refused"],
  [Model.qbitLoginOutcome(403, "Your IP address has been banned"), "refused", "qbit outcome 403 refused"],
  [Model.qbitLoginOutcome(502, "Bad Gateway"), "error", "qbit outcome 502 is an error"],
  [Model.qbitLoginOutcome(503, "Fails."), "error", "qbit outcome 503 is an error, whatever the body"],
  [Model.qbitLoginOutcome(504, ""), "error", "qbit outcome 504 is an error"],
  [Model.qbitLoginOutcome(404, ""), "error", "qbit outcome 404 is an error"],
  [Model.qbitLoginOutcome(429, ""), "error", "qbit outcome 429 is an error"],
  [Model.qbitLoginOutcome(0, ""), "error", "qbit outcome no status is an error"],
  [Model.qbitLoginOk(503, "Ok."), false, "qbit 503 is no login"]
])
var manyTorrents = []
for (var ti = 0; ti < 25; ti++) {
  manyTorrents.push({ hash: "h" + ti, name: "t" + ti, state: "pausedUP", progress: 1, dlspeed: 0, upspeed: 0, eta: 0, size: 1 })
}
assert.equal(Model.parseQbitTorrents(JSON.stringify(manyTorrents)).length, 20, "qbit parse cap")
assert.equal(Model.parseQbitTorrents(JSON.stringify(manyTorrents), 10).length, 10, "qbit parse custom cap")
eq([
  [Model.qbitPauseUrl("http://q:8080"), "http://q:8080/api/v2/torrents/pause", "qbit pause url"],
  [Model.qbitResumeUrl("http://q:8080"), "http://q:8080/api/v2/torrents/resume", "qbit resume url"],
  [Model.qbitDeleteUrl("http://q:8080"), "http://q:8080/api/v2/torrents/delete", "qbit delete url"],
  [Model.qbitDeleteBody("ab12", false), "hashes=ab12&deleteFiles=false", "qbit delete keeps the files"],
  [Model.qbitDeleteBody("ab12", true), "hashes=ab12&deleteFiles=true", "qbit delete with the files"],
  [Model.qbitDeleteBody("ab12", "true"), "hashes=ab12&deleteFiles=false", "only a real true deletes the files"],
  [Model.isTorrentHash("0123456789abcdef0123456789ABCDEF01234567"), true, "a v1 hash is one torrent"],
  [Model.isTorrentHash("0123456789abcdef".repeat(4)), true, "a v2 hash is one torrent"],
  [Model.isTorrentHash("all"), false, "never all torrents"],
  [Model.isTorrentHash("0123456789abcdef0123456789abcdef01234567|0123456789abcdef0123456789abcdef01234568"), false, "never a list"],
  [Model.isTorrentHash(""), false, "never no hash"],
  [Model.isTorrentHash(undefined), false, "never an undefined hash"],
  [Model.jellyfinSystemInfoUrl("http://j:8096"), "http://j:8096/System/Info", "jellyfin system url"],
  [Model.jellyfinUsersUrl("http://j:8096"), "http://j:8096/Users?isDisabled=false", "jellyfin users url"],
  [Model.jellyfinSessionsUrl("http://j:8096"), "http://j:8096/Sessions?activeWithinSeconds=300", "jellyfin sessions url"],
  [Model.jellyfinArtUrl("http://j:8096", "abc", "Backdrop"), "http://j:8096/Items/abc/Images/Backdrop?maxWidth=720&maxHeight=405&quality=90", "jellyfin art url"],
  [Model.jellyfinCachePath("/tmp/omarr", "svc-2", "abc"), "/tmp/omarr/svc-2-abc-jellyfin-hd.jpg", "jellyfin cache path"]
])
has([
  [Model.headerJellyfin("key"), "Authorization: MediaBrowser", "jellyfin auth scheme"],
  [Model.headerJellyfin("key"), "Token=\"key\"", "jellyfin token"],
  [Model.jellyfinResumeUrl("http://j:8096", "user id", 10), "userId=user%20id", "jellyfin resume user"],
  [Model.jellyfinResumeUrl("http://j:8096", "u", 10), "limit=10", "jellyfin resume limit"],
  [Model.jellyfinLatestUrl("http://j:8096", "u", 10), "/Items/Latest?", "jellyfin latest url"]
])
assert.ok(!Model.headerIsConfig(Model.headerApiKey("k")), "api key is one header")


eq([
  [Model.itemOpenUrl({ url: "http://j:8096", kind: "jellyfin" }, { id: "guid", kind: "jellyfin" }),
    "http://j:8096/web/index.html#!/details?id=guid", "jellyfin item url"],
  [Model.itemOpenUrl({ url: "http://s:8989", kind: "sonarr" }, { slug: "show", kind: "sonarr" }),
    "http://s:8989/series/show", "sonarr series url"],
  [Model.itemOpenUrl({ url: "http://s:8989", kind: "sonarr" }, { kind: "sonarr" }),
    "http://s:8989", "sonarr without slug"],
  [Model.itemOpenUrl({ url: "http://r:7878", kind: "radarr" }, { slug: "film-2024", kind: "radarr" }),
    "http://r:7878/movie/film-2024", "radarr movie url"],
])
// haseen: one command for every kind, run through Apps.launch.
assert.deepEqual(Model.openItemCommand("http://s:8989/series/show", "sonarr"), ["xdg-open", "http://s:8989/series/show"])
assert.deepEqual(Model.openItemCommand("http://j:8096/web", "jellyfin"), ["xdg-open", "http://j:8096/web"])
assert.deepEqual(Model.openItemCommand("javascript:alert(1)"), [], "only http(s) opens")






// Synthetic payloads keep personal server and library data out of the test suite.
var jellyfinIdent = Model.parseJellyfinIdentity(JSON.stringify({
  ServerName: "Test Server", Version: "1.2.3", ProductName: "Jellyfin Server"
}))
assert.equal(jellyfinIdent.name, "Test Server", "jellyfin server name")
assert.equal(jellyfinIdent.version, "1.2.3", "jellyfin version")
assert.ok(jellyfinIdent.healthy === true, "jellyfin identity ok")

var jellyfinUsers = JSON.stringify([
  { Id: "disabled-user", Name: "Disabled User", Policy: { IsDisabled: true } },
  { Id: "primary-user", Name: "Primary User", Policy: { IsDisabled: false } },
  { Id: "guest-user", Name: "Guest User", Policy: { IsDisabled: false } }
])
assert.equal(Model.pickJellyfinUser(jellyfinUsers, "pRiMaRy UsEr").id, "primary-user", "jellyfin profile match")
assert.equal(Model.pickJellyfinUser(jellyfinUsers, "").id, "primary-user", "jellyfin first enabled profile")
assert.equal(Model.pickJellyfinUser(jellyfinUsers, "missing").id, "", "jellyfin missing profile")

var jellyfinStale = Model.emptySnapshot({ id: "j", kind: "jellyfin", name: "Jellyfin" })
jellyfinStale.onDeck = [{ id: "old-deck" }]
jellyfinStale.recent = [{ id: "old-recent" }]
var jellyfinMiss = Model.applyJellyfinProfileMiss(jellyfinStale, "Missing User")
assert.equal(jellyfinMiss.statusText, "Profile not found: Missing User", "jellyfin missing profile text")
assert.equal(jellyfinMiss.onDeck.length, 0, "jellyfin miss clears on deck")
assert.equal(jellyfinMiss.recent.length, 0, "jellyfin miss clears recent")
assert.equal(Model.applyJellyfinProfileMiss(jellyfinStale, "").statusText, "No enabled profile", "jellyfin no profile text")

var jellyfinDeck = Model.parseJellyfinLibrary(JSON.stringify({ Items: [{
  Id: "episode-id",
  Type: "Episode",
  Name: "First Episode",
  SeriesName: "Example Series",
  SeriesId: "series-id",
  SeriesPrimaryImageTag: "series-tag",
  ParentIndexNumber: 1,
  IndexNumber: 1,
  RunTimeTicks: 40000000,
  CommunityRating: 8.4,
  UserData: { PlaybackPositionTicks: 10000000, PlayedPercentage: 25, Played: false }
}] }), 20)
assert.equal(jellyfinDeck.length, 1, "jellyfin deck len")
assert.equal(jellyfinDeck[0].title, "Example Series", "jellyfin episode uses series title")
assert.ok(jellyfinDeck[0].subtitle.indexOf("S01E01") !== -1, "jellyfin episode code")
assert.equal(jellyfinDeck[0].progress, 0.25, "jellyfin resume progress")
assert.equal(jellyfinDeck[0].artItemId, "series-id", "jellyfin series artwork")
assert.equal(jellyfinDeck[0].rating, 8.4, "jellyfin community rating")

var jellyfinEpisodeStill = Model.parseJellyfinLibrary(JSON.stringify([{
  Id: "episode-still-id",
  Type: "Episode",
  Name: "Last Episode",
  SeriesName: "Example Series",
  SeriesId: "series-id",
  SeriesPrimaryImageTag: "series-tag",
  ImageTags: { Primary: "episode-tag" }
}]), 20)
assert.equal(jellyfinEpisodeStill[0].artItemId, "episode-still-id", "jellyfin prefers episode still")
assert.equal(jellyfinEpisodeStill[0].artType, "Primary", "jellyfin episode still type")

var jellyfinRecent = Model.parseJellyfinLibrary(JSON.stringify([{
  Id: "movie-id",
  Type: "Movie",
  Name: "Example Movie",
  ProductionYear: 2000,
  BackdropImageTags: ["backdrop-tag"],
  UserData: { Played: true }
}]), 20)
assert.equal(jellyfinRecent[0].subtitle, "2000", "jellyfin movie year")
assert.equal(jellyfinRecent[0].artItemId, "movie-id", "jellyfin movie artwork")
assert.equal(jellyfinRecent[0].artType, "Backdrop", "jellyfin prefers backdrop")
assert.ok(jellyfinRecent[0].watched === true, "jellyfin watched state")

var jellyfinNow = Model.parseJellyfinSessions(JSON.stringify([
  { UserName: "Test User", DeviceName: "Test Player", PlayState: { PositionTicks: 100, IsPaused: true }, NowPlayingItem: {
    Id: "now-id", Type: "Movie", Name: "Example Movie", RunTimeTicks: 400
  } },
  { UserName: "Idle User", DeviceName: "Idle Device" }
]), 20)
assert.equal(jellyfinNow.length, 1, "jellyfin active session")
assert.equal(jellyfinNow[0].progress, 0.25, "jellyfin session progress")
assert.ok(jellyfinNow[0].subtitle.indexOf("Test User · Test Player · Paused") !== -1, "jellyfin session context")

var jellyfinLive = Model.parseJellyfinSessions(JSON.stringify([{
  UserName: "Test User",
  DeviceName: "TV",
  PlayState: { PositionTicks: 200, IsPaused: false },
  NowPlayingItem: {
    Id: "live-id",
    Type: "Movie",
    Name: "Example Movie",
    RunTimeTicks: 400,
    UserData: { PlayedPercentage: 10, PlaybackPositionTicks: 40 }
  }
}]), 20)
assert.equal(jellyfinLive[0].progress, 0.5, "jellyfin session uses live playstate")

var snap = Model.emptySnapshot({ id: "svc-1", kind: "sonarr", name: "Sonarr", url: "http://s:8989", group: "Media" })
assert.equal(snap.health, "unknown", "empty health")
var up = Model.applyHttpHealth(snap, 200)
assert.equal(up.health, "up", "http 200")
var down = Model.applyHttpHealth(snap, 0)
assert.equal(down.health, "down", "http fail")
var unauthorized = Model.applyHttpHealth(snap, 401)
assert.equal(unauthorized.statusText, "HTTP 401", "http 401 text")

;[
  ["arr-status", true], ["sab-queue", true], ["generic", true],
  ["arr-calendar", false], ["arr-queue", false], ["arr-wanted", false],
  ["arr-history", false], ["sab-history", false], ["poster", false]
].forEach(([kind, health]) => assert.equal(Model.isHealthKind(kind), health, kind))

var hold = Model.decideHealth("up", 0, 0)
var secondMiss = Model.decideHealth("up", 0, 1)
var authDown = Model.decideHealth("up", 401, 0)
var recovered = Model.decideHealth("down", 200, 4)
var unknownFail = Model.decideHealth("unknown", 0, 0)
eq([
  [hold.health, "up", "one timeout keeps up"], [hold.misses, 1, "timeout counted"],
  [hold.commit, false, "timeout does not rewrite"], [secondMiss.health, "down", "two timeouts mark down"],
  [secondMiss.commit, true, "second timeout commits"], [authDown.health, "down", "401 marks down now"],
  [authDown.commit, true, "401 commits"], [recovered.health, "up", "200 recovers"],
  [recovered.misses, 0, "success clears misses"], [recovered.commit, true, "recovery commits"],
  [unknownFail.health, "down", "first fail from unknown is down"]
])

var sonarrSnap = Model.emptySnapshot({ id: "s", kind: "sonarr", name: "Sonarr", url: "http://s:8989", group: "Media" })
sonarrSnap.health = "up"
sonarrSnap.queue = queue
sonarrSnap.calendar = cal
sonarrSnap.showCalendar = true
var radarrSnap = Model.emptySnapshot({ id: "r", kind: "radarr", name: "Radarr", url: "http://r:7878", group: "Media" })
radarrSnap.health = "down"
radarrSnap.statusText = "Unreachable"
var sabSnap = Model.emptySnapshot({ id: "z", kind: "sabnzbd", name: "SABnzbd", url: "http://z:8080", group: "Downloads" })
sabSnap.health = "up"
sabSnap.queue = sab.queue
sabSnap.speed = sab.speed
sabSnap.showQueue = true
var nowClients = Model.mergeNow([sonarrSnap, radarrSnap, sabSnap])
assert.equal(nowClients.downloads.length, 1, "arr queue hidden by default")
assert.equal(nowClients.downloads[0].kind, "sabnzbd", "download clients only")
assert.ok(nowClients.showQueue === true, "queue pane from sab")
assert.ok(nowClients.showCalendar === true, "calendar pane from sonarr")
sonarrSnap.showQueue = true
var now = Model.mergeNow([sonarrSnap, radarrSnap, sabSnap])
assert.ok(now.downloads.length >= 2, "merged downloads")
assert.equal(now.downloads[0].protocol, "torrent", "merged protocol")
assert.ok(now.calendar.length >= 1, "merged calendar")
assert.ok(now.warnings.length === 1, "warning for down")
assert.ok(now.downloadingCount >= 1, "download count")
assert.equal(now.downCount, 1, "down count")

assert.ok(Model.fleetLine(radarrSnap).indexOf("down") !== -1, "fleet down")
assert.ok(Model.fleetLine(sabSnap).length > 0, "fleet sab")



var jellyfinSnap = Model.emptySnapshot({ id: "j", kind: "jellyfin", name: "Jellyfin" })
jellyfinSnap.health = "up"
jellyfinSnap.sessions = jellyfinNow
jellyfinSnap.onDeck = jellyfinDeck
jellyfinSnap.recent = jellyfinRecent
assert.ok(Model.fleetLine(jellyfinSnap).indexOf("Watching") !== -1, "jellyfin fleet watching")

// The panel's fleet rows hand fleetLine a Repeater's modelData, whose lists
// are Qt sequences: indexed and with a length, but not Arrays.
function qtSequence(list) {
  var seq = { length: list.length }
  for (var si = 0; si < list.length; si++) seq[si] = list[si]
  return seq
}
var seqJellyfin = Object.assign({}, jellyfinSnap, { sessions: qtSequence(jellyfinSnap.sessions), onDeck: qtSequence(jellyfinSnap.onDeck) })
assert.equal(Model.fleetLine(seqJellyfin), Model.fleetLine(jellyfinSnap), "fleet line reads a Qt sequence of sessions")
var seqIdle = Object.assign({}, seqJellyfin, { sessions: qtSequence([]) })
assert.ok(/on deck/.test(Model.fleetLine(seqIdle)), "fleet line reads a Qt sequence on deck")
var rdtSnap = Model.emptySnapshot({ id: "r", kind: "qbittorrent", name: "RDT" })
rdtSnap.health = "up"
rdtSnap.version = "5.0.0"
rdtSnap.queue = qtSequence([{ id: "a", status: "downloading", progress: 0, kind: "qbittorrent" },
  { id: "b", status: "downloading", progress: 0, kind: "qbittorrent" }])
assert.equal(Model.fleetLine(rdtSnap), "2 downloading", "fleet line counts a Qt sequence queue, not idle or the version")
var calSnap = Model.emptySnapshot({ id: "s", kind: "sonarr", name: "Sonarr" })
calSnap.health = "up"
calSnap.version = "4.0.9"
calSnap.calendar = qtSequence([{ id: "e", title: "Fixture Show", airDate: "2026-10-31" }])
assert.equal(Model.fleetLine(calSnap), "Fixture Show", "fleet line reads a Qt sequence calendar")
var jellyfinFeed = Model.mergeNow([jellyfinSnap])
assert.equal(jellyfinFeed.sessions[0].kind, "jellyfin", "jellyfin merged session")
var jellyfinPrev = Model.emptySnapshot({ id: "j", kind: "jellyfin", name: "Jellyfin" })
jellyfinPrev.health = "up"
var jellyfinEvents = Model.eventsFromPoll(jellyfinPrev, jellyfinSnap, { id: "j", kind: "jellyfin", notifyGrab: true })
assert.ok(jellyfinEvents.some(function(e) { return e.type === "library-added" }), "jellyfin added event")

var badge = Model.barBadge([sonarrSnap, radarrSnap, sabSnap])
assert.ok(badge.urgent === true, "badge urgent when down")
assert.ok(badge.count >= 1, "badge count")
sonarrSnap.showQueue = false
assert.equal(Model.barBadge([sonarrSnap]).count, 0, "arr queue not in badge by default")
sonarrSnap.showQueue = true
assert.ok(Model.barBadge([sonarrSnap]).count >= 1, "arr queue in badge when on")
assert.ok(Model.barStatusText([sonarrSnap, radarrSnap]).indexOf("Radarr") !== -1, "bar status names down")
sonarrSnap.showQueue = false
assert.ok(Model.barStatusText([sonarrSnap]).indexOf("downloading") === -1, "bar status skips arr queue")
sonarrSnap.showQueue = true
assert.ok(Model.barStatusText([sonarrSnap]).indexOf("downloading") !== -1, "bar status counts arr queue")
sonarrSnap.showQueue = false

var prev = Model.emptySnapshot({ id: "s", kind: "sonarr", name: "Sonarr", url: "http://s", group: "Media" })
prev.health = "up"
prev.activity = []
var next = Model.emptySnapshot({ id: "s", kind: "sonarr", name: "Sonarr", url: "http://s", group: "Media" })
next.health = "up"
next.activity = arrHist
var svc = { id: "s", kind: "sonarr", notifyGrab: true, notifyHealth: true, notifyDownload: true, notifyImport: true }
var events = Model.eventsFromPoll(prev, next, svc)
assert.ok(events.some(function(e) { return e.type === "grabbed" }), "grabbed event")
assert.ok(events.some(function(e) { return e.type === "import" }), "import event")
assert.ok(events.some(function(e) { return e.type === "download-failed" }), "arr failed event")
var queueOnly = Model.emptySnapshot({ id: "s", kind: "sonarr", name: "Sonarr" })
queueOnly.health = "up"
queueOnly.queue = queue
assert.ok(!Model.eventsFromPoll(prev, queueOnly, svc).some(function(e) { return e.type === "grabbed" }), "queue does not fake grab")

var downPrev = Model.emptySnapshot({ id: "s", kind: "sonarr", name: "Sonarr", url: "http://s", group: "Media" })
downPrev.health = "up"
var downNext = Model.emptySnapshot({ id: "s", kind: "sonarr", name: "Sonarr", url: "http://s", group: "Media" })
downNext.health = "down"
var healthEvents = Model.eventsFromPoll(downPrev, downNext, svc)
assert.ok(healthEvents.some(function(e) { return e.type === "service-down" }), "service down event")

var recovered = Model.eventsFromPoll(downNext, downPrev, svc)
assert.ok(recovered.some(function(e) { return e.type === "service-up" }), "service up event")
eq([
  [Model.withScheme("192.168.1.10:8989"), "http://192.168.1.10:8989", "a bare address is http"],
  [Model.withScheme(" localhost:8989/sonarr "), "http://localhost:8989/sonarr", "a bare host and path is http"],
  [Model.withScheme("https://sonarr.example"), "https://sonarr.example", "a scheme is kept"],
  [Model.withScheme("ftp://host"), "ftp://host", "another scheme is left for normalizeService to refuse"],
  [Model.withScheme(""), "", "no address stays none"]
])
// A service down a second time is news again: health changes stay out of the
// seen list, so a seen.json that once held their ids no longer silences them.
var downEvent = healthEvents.filter(function(e) { return e.type === "service-down" })[0]
var upEvent = recovered.filter(function(e) { return e.type === "service-up" })[0]
assert.equal(Model.shouldNotify(downEvent, svc, [downEvent.id]), true, "a second outage notifies")
assert.equal(Model.shouldNotify(upEvent, svc, [upEvent.id]), true, "a second recovery notifies")
assert.equal(Model.shouldNotify(downEvent, { notifyHealth: false }, []), false, "health switch off")
assert.deepEqual(Model.seenEventIds(healthEvents.concat(recovered)), [], "health changes are not remembered")

var grab = events.filter(function(e) { return e.type === "grabbed" })[0]
assert.ok(Model.shouldNotify(grab, svc, []) === true, "notify new grab")
assert.ok(Model.shouldNotify(grab, svc, [grab.id]) === false, "skip seen")
assert.ok(Model.shouldNotify(grab, { notifyGrab: false }, []) === false, "flag off")
var imported = events.filter(function(e) { return e.type === "import" })[0]
assert.ok(Model.shouldNotify(imported, svc, []) === true, "notify import")
assert.ok(Model.shouldNotify(imported, { notifyImport: false }, []) === false, "import flag off")
var grabParts = Model.toastParts(grab)
var importParts = Model.toastParts(imported)
assert.ok(importParts.title.indexOf("imported") !== -1, "import toast title")
assert.ok(grabParts.title && grabParts.body && grabParts.glyph, "toast parts")
// haseen: `haseen notification send` from bin/, the service icon, and a click
// that toggles the panel; the sender waits for that click.
var toastCmd = Model.toastCommand(grab, "/opt/haseen/bin", "/p/icons/sonarr.svg")
assert.equal(toastCmd[0], "/opt/haseen/bin/haseen-notification-send", "toast binary")
assert.deepEqual(toastCmd.slice(1, 7), ["--app-name", "omARR", "-u", "low", "-i", "/p/icons/sonarr.svg"], "app, urgency, icon")
assert.ok(toastCmd.indexOf("--exec") > toastCmd.indexOf(grabParts.title), "exec after headline")
assert.deepEqual(toastCmd.slice(toastCmd.indexOf("--exec") + 1), ["/opt/haseen/bin/haseen", "shell", "ipc", "panel", "toggle", Model.PLUGIN_ID], "exec is split argv toggling the panel")
assert.equal(Model.toastCommand({ type: "service-down", serviceName: "S" }, "/b", "")[4], "normal", "outages are normal urgency")
assert.ok(Model.toastCommand(grab, "/b", "").indexOf("-i") === -1, "no icon, no -i")
assert.equal(Model.notificationText("-u"), " -u", "dash-led text stays text")
assert.equal(Model.notificationText("Show"), "Show")
var progressJob = { key: "z:1", title: "Show.S01E02", progress: 0.42, speed: 3200000, timeleft: "0:04:12", serviceName: "SABnzbd", count: 2 }
assert.deepEqual(Model.progressNoteParts(progressJob), { title: "Show.S01E02 (+1 more)", body: "42% \u00b7 3.1 MB/s \u00b7 4m left \u00b7 SABnzbd" }, "download card text")
var noteCmd = Model.progressNoteCommand(progressJob, "/b", "")
assert.deepEqual(noteCmd.slice(0, 8), ["/b/haseen-notification-send", "--app-name", "omARR", "-u", "low", "-t", "0", "-p"], "card stays up and prints its id")
assert.deepEqual(noteCmd.slice(-5), ["--action-label", "Hide", "--exec", "echo", "hide"], "Hide ends the sender")
var updateCmd = Model.progressUpdateCommand(progressJob, "/b", "/i.svg", "17")
assert.deepEqual(updateCmd.slice(5, 11), ["-t", "0", "-r", "17", "-i", "/i.svg"], "updates replace the card in place")
assert.ok(updateCmd.indexOf("--exec") === -1, "an update waits for nothing")
assert.notEqual(Model.progressNoteKey(progressJob), Model.progressNoteKey(Object.assign({}, progressJob, { progress: 0.5 })), "a progress change is a new key")
assert.equal(Model.chooseStateDir(false, true, "/n", "/l"), "/l", "legacy directory used in place")
assert.equal(Model.chooseStateDir(true, true, "/n", "/l"), "/n", "haseen's directory wins once it exists")
assert.equal(Model.chooseStateDir(false, false, "/n", "/l"), "/n", "fresh HOME: haseen's directory")

var sabPrev = Model.emptySnapshot({ id: "z", kind: "sabnzbd", name: "SABnzbd", url: "http://z", group: "Downloads" })
sabPrev.health = "up"
sabPrev.activity = []
var sabNext = Model.emptySnapshot({ id: "z", kind: "sabnzbd", name: "SABnzbd", url: "http://z", group: "Downloads" })
sabNext.health = "up"
sabNext.activity = sabHist
var sabEvents = Model.eventsFromPoll(sabPrev, sabNext, { id: "z", kind: "sabnzbd", notifyDownload: true })
assert.ok(sabEvents.some(function(e) { return e.type === "download-finished" }), "sab finished")
assert.ok(sabEvents.some(function(e) { return e.type === "download-failed" }), "sab failed")

// One fewer than upstream: the Plex probe was dropped with Plex support.
assert.ok(Model.scanTargets().length >= 7, "scan list")
assert.equal(Model.scanHitsForPort(8080).length, 2, "port 8080 hits both downloaders")
eq([
  [Model.scanUrl("127.0.0.1", 8989), "http://127.0.0.1:8989", "scan url"], [Model.kindFromPort(8989), "sonarr", "port sonarr"],
  [Model.kindFromPort(7878), "radarr", "port radarr"], [Model.kindFromPort(8080), "generic", "port 8080 ambiguous"],
  [Model.formatBytes(1048576), "1.0 MB", "bytes"], [Model.kindLabel("qbittorrent"), "qBittorrent", "kind label"]
])
assert.ok(Model.formatEta(90).indexOf("m") !== -1 || Model.formatEta(90).indexOf("s") !== -1, "eta")
;[
  [{ kind: "radarr" }, "radarr", "radarr kind icon"],
  [{ kind: "sonarr", name: "Sonarr LQ" }, "sonarr", "sonarr kind wins"],
  [{ kind: "sabnzbd" }, "sabnzbd", "sab icon"],
  [{ kind: "qbittorrent" }, "qbittorrent", "qbit icon"],
  [{ kind: "generic", name: "Jellyfin" }, "jellyfin", "jellyfin by name"],
  [{ kind: "generic", name: "Home Assistant" }, "home-assistant", "ha by name"],
  [{ kind: "generic", name: "Prowlarr" }, "prowlarr", "prowlarr by name"],
  [{ kind: "generic", name: "Mystery Box" }, "", "unknown has no icon"],
  [{ kind: "generic", name: "Transmission" }, "transmission", "transmission by name"],
  [{ kind: "generic", name: "Lidarr" }, "lidarr", "lidarr by name"]
].forEach(([svc, slug, msg]) => assert.equal(Model.iconSlug(svc), slug, msg))
eq([
  [Model.iconPageUrl("radarr"), "https://dashboardicons.com/icons/radarr", "icon page"],
  [Model.iconPageUrl(""), "", "empty icon page"],
  [Model.iconCdnUrl("radarr"), "https://cdn.jsdelivr.net/gh/homarr-labs/dashboard-icons/svg/radarr.svg", "icon cdn"]
])
assert.ok(Model.iconSlugs().indexOf("sonarr") !== -1, "bundled sonarr")
assert.ok(Model.iconSlugs().indexOf("radarr") !== -1, "bundled radarr")

var slugs = Model.iconSlugs()
assert.ok(slugs.length >= 30, "bundled icon count")
for (var i = 0; i < slugs.length; i++) {
  assert.ok(fs.existsSync(path.join(__dirname, "..", "icons", slugs[i] + ".svg")), "svg " + slugs[i])
}

eq([
  [Model.posterCachePath("/tmp/omarr", "svc-1", "12"), "/tmp/omarr/svc-1-12-poster-hd.jpg", "poster path"],
  [Model.fanartCachePath("/tmp/omarr", "svc-1", "12"), "/tmp/omarr/svc-1-12-fanart-hd.jpg", "fanart path"],
  [Model.fileUrl("/tmp/omarr/svc-1-12-poster-hd.jpg", 3), "file:///tmp/omarr/svc-1-12-poster-hd.jpg?3", "file url"],
  [Model.fileUrl("", 1), "", "file url empty"],
  [Model.fleetOrderKey([{ id: "a", order: 2 }, { id: "b", order: 0 }]), "a:2,b:0", "fleet order key keeps 0"]
])

var keep = [{ id: "a", title: "Old", progress: 0.2 }]
var newer = [{ id: "a", title: "New", progress: 0.8 }]
var reused = Model.reuseFeedList(keep, newer)
assert.ok(reused === keep, "reuse same ids")
assert.equal(keep[0].title, "New", "reuse patches fields")
assert.equal(keep[0].progress, 0.8, "reuse patches progress")
var swapped = Model.reuseFeedList(keep, [{ id: "b", title: "Other" }])
assert.ok(swapped !== keep, "new ids replace list")

function sabProgressSnap(queue, extra) {
  var snap = {
    id: "sab",
    kind: "sabnzbd",
    name: "SABnzbd",
    paused: false,
    speed: 1024 * 1024,
    queue: queue
  }
  if (extra) for (var k in extra) snap[k] = extra[k]
  return snap
}

function qbitItem(id, title, status, progress, dlspeed) {
  return {
    id: id,
    title: title,
    status: status,
    progress: progress,
    dlspeed: dlspeed,
    timeleft: "10m",
    kind: "qbittorrent"
  }
}

assert.ok(Model.progressToast([]) === null, "progress toast empty")
assert.ok(Model.progressToast([{
  id: "son", kind: "sonarr", name: "Sonarr",
  queue: [{ id: "1", title: "Show", status: "downloading", progress: 0.4, kind: "sonarr" }]
}]) === null, "progress toast skips arr")

var sabJob = Model.progressToast([sabProgressSnap([{
  id: "nzo1", title: "Show.S01E01", status: "downloading", progress: 0.4, timeleft: "00:10:00", kind: "sabnzbd"
}])])
assert.ok(sabJob && sabJob.key === "sab:nzo1", "progress toast sab key")
assert.equal(sabJob.jobs.length, 1, "single job list")
assert.equal(sabJob.count, 1, "single job count")
assert.equal(sabJob.title, "Show.S01E01", "progress toast sab title")
assert.equal(sabJob.kind, "sabnzbd", "progress toast sab kind")
assert.equal(sabJob.progress, 0.4, "progress toast sab progress")
assert.equal(sabJob.speed, 1024 * 1024, "progress toast sab speed")

assert.ok(Model.progressToast([sabProgressSnap([{
  id: "nzo1", title: "Show.S01E01", status: "downloading", progress: 0.4, kind: "sabnzbd"
}], { paused: true })]) === null, "progress toast skips paused sab")

assert.ok(Model.progressToast([sabProgressSnap([{
  id: "nzo1", title: "Queued", status: "queued", progress: 0, kind: "sabnzbd"
}])]) === null, "progress toast skips queued sab")

assert.ok(Model.progressToast([sabProgressSnap([{
  id: "nzo1", title: "Show.S01E01", status: "downloading", progress: 0, kind: "sabnzbd"
}], { speed: 0 })]) !== null, "progress toast shows sab at start")

var qbitSnap = {
  id: "qbit",
  kind: "qbittorrent",
  name: "qBittorrent",
  queue: [
    qbitItem("seed", "Old Movie", "uploading", 1, 0),
    qbitItem("slow", "Show A", "downloading", 0.2, 1000),
    qbitItem("fast", "Show B", "downloading", 0.8, 9000)
  ]
}
var qbitJob = Model.progressToast([qbitSnap])
assert.ok(qbitJob && qbitJob.key === "qbit:fast", "progress toast picks fastest")
assert.equal(qbitJob.title, "Show B", "progress toast fastest title")
assert.equal(qbitJob.jobs.length, 2, "qbit toast lists both downloads")
assert.equal(qbitJob.jobs[0].key, "qbit:slow", "qbit jobs keep queue order")
assert.equal(qbitJob.jobs[1].key, "qbit:fast", "qbit jobs include fastest")

assert.ok(Model.progressToast([{
  id: "qbit", kind: "qbittorrent", name: "qBittorrent",
  queue: [
    qbitItem("seed", "Seeded", "uploading", 1, 0),
    qbitItem("done", "Done", "stalledup", 1, 0),
    qbitItem("full", "Finished", "downloading", 1, 5000)
  ]
}]) === null, "progress toast skips seeding")

var nextJob = Model.progressToast([qbitSnap], "qbit:fast")
assert.ok(nextJob && nextJob.key === "qbit:slow", "progress toast skip dismissed")
assert.equal(nextJob.jobs.length, 1, "dismissed lead leaves remaining job")
assert.equal(nextJob.count, 1, "remaining job is single")
assert.ok(Model.progressToastStale("qbit:gone", [qbitSnap]) === true, "stale dismissed key")
assert.ok(Model.progressToastStale("qbit:fast", [qbitSnap]) === false, "active dismissed key stays")

var posted = Model.progressToast([
  sabProgressSnap([{
    id: "nzo1", title: "Show.S01E01", status: "downloading", progress: 0.4, kind: "sabnzbd"
  }]),
  {
    id: "son", kind: "sonarr", name: "Sonarr",
    queue: [{ id: "9", title: "Show.S01E01", posterId: "12", downloadId: "abc", kind: "sonarr" }]
  }
])
assert.equal(posted.posterServiceId, "son", "progress toast poster service")
assert.equal(posted.posterId, "12", "progress toast poster id")

var hashed = Model.progressToast([
  {
    id: "qbit", kind: "qbittorrent", name: "qBittorrent",
    queue: [qbitItem("deadbeef", "Movie.2024", "downloading", 0.5, 2000)]
  },
  {
    id: "rad", kind: "radarr", name: "Radarr",
    queue: [{ id: "3", title: "Other", posterId: "44", downloadId: "deadbeef", kind: "radarr" }]
  }
])
assert.equal(hashed.posterId, "44", "progress toast matches torrent hash")

var mixed = Model.progressToast([
  sabProgressSnap([{
    id: "nzo1", title: "Show.S01E01", status: "downloading", progress: 0.4, kind: "sabnzbd"
  }]),
  {
    id: "qbit", kind: "qbittorrent", name: "qBittorrent",
    queue: [qbitItem("hash", "Movie.2024", "downloading", 0.5, 2000)]
  }
])
assert.equal(mixed.jobs.length, 2, "mixed downloaders in one toast")
assert.equal(mixed.count, 2, "mixed count")
assert.ok(mixed.jobs.some(function(j) { return j.kind === "sabnzbd" }), "mixed includes sab")
assert.ok(mixed.jobs.some(function(j) { return j.kind === "qbittorrent" }), "mixed includes qbit")
assert.ok(mixed.jobs.some(function(j) { return j.serviceName === "SABnzbd" || j.kind === "sabnzbd" }), "mixed keeps sab identity")
assert.ok(mixed.jobs.some(function(j) { return j.serviceName === "qBittorrent" }), "mixed keeps qbit name")
var mixedSnaps = [
  sabProgressSnap([{
    id: "nzo1", title: "Show.S01E01", status: "downloading", progress: 0.4, kind: "sabnzbd"
  }]),
  {
    id: "qbit", kind: "qbittorrent", name: "qBittorrent",
    queue: [qbitItem("hash", "Movie.2024", "downloading", 0.5, 2000)]
  }
]
assert.equal(Model.progressToastStale("sab:nzo1,qbit:hash", mixedSnaps), false, "dismissed multi still live")
assert.ok(Model.progressToast(mixedSnaps, "sab:nzo1,qbit:hash") === null, "dismissed multi hides both")
assert.equal(Model.progressToastStale("sab:nzo1,qbit:hash", []), true, "dismissed multi stale when idle") 

assert.equal(Model.DOWNLOAD_POLL_MS, 2000, "downloader poll ms")
assert.ok(Model.downloaderBusy([]) === false, "downloader idle empty")
assert.ok(Model.downloaderBusy([sabProgressSnap([{
  id: "nzo1", title: "Show.S01E01", status: "downloading", progress: 0.4, kind: "sabnzbd"
}])]) === true, "downloader busy sab")
assert.ok(Model.downloaderBusy([sabProgressSnap([{
  id: "nzo1", title: "Show.S01E01", status: "downloading", progress: 0.4, kind: "sabnzbd"
}], { paused: true })]) === false, "downloader idle paused sab")
assert.ok(Model.downloaderBusy([qbitSnap]) === true, "downloader busy qbit")
assert.ok(Model.downloaderBusy([{
  id: "qbit", kind: "qbittorrent", name: "qBittorrent",
  queue: [qbitItem("seed", "Seeded", "uploading", 1, 0)]
}]) === false, "downloader idle seeding")
assert.ok(Model.downloaderBusy([{
  id: "son", kind: "sonarr", name: "Sonarr",
  queue: [{ id: "1", title: "Show", status: "downloading", progress: 0.4, kind: "sonarr" }]
}]) === false, "downloader idle arr")
// A torrent that finishes falls to 0 B/s and often off the page sorted by
// speed: it is asked for by hash, and its finish still notifies.
var hashA = "a".repeat(40), hashB = "b".repeat(40), hashC = "c".repeat(40)
var goneSvc = { id: "q", kind: "qbittorrent", name: "qBittorrent", notifyDownload: true }
var gonePrev = { id: "q", kind: "qbittorrent", name: "qBittorrent", health: "up",
  queue: [qbitItem(hashA, "Finishing", "downloading", 0.9, 5000), qbitItem(hashB, "Seeding", "uploading", 1, 0)] }
var goneNext = { id: "q", kind: "qbittorrent", name: "qBittorrent", health: "up", queue: [qbitItem(hashC, "Other", "downloading", 0.2, 4000)] }
eq([
  [Model.qbitGoneHashes(gonePrev.queue, goneNext.queue, 20).join(","), hashA, "only the one downloading before is asked for"],
  [Model.qbitTorrentsByHashUrl("http://q:8080", [hashA, hashB, "../x"]), "http://q:8080/api/v2/torrents/info?hashes=" + hashA + "%7C" + hashB, "hashes joined, nothing else"],
  [Model.eventsFromPoll(gonePrev, goneNext, goneSvc).length, 0, "without its answer nothing is guessed"],
  [Model.eventsFromPoll(gonePrev, Object.assign({}, goneNext, { offPage: [qbitItem(hashA, "Finishing", "stalledup", 1, 0)] }), goneSvc).map(function(e) { return e.type + ":" + e.body }).join(","),
    "download-finished:Finishing", "its finish off the page notifies"]
])

// A torrent the user stopped (qBittorrent 5's stoppedDL, 4's pausedDL) or one
// in error moves nothing, whatever its progress.
;["stoppedDL", "pausedDL", "error", "missingFiles"].forEach(function(state) {
  var held = qbitItem("held", "Held", state.toLowerCase(), 0.4, 0)
  assert.equal(Model.isActiveDownload(held), false, state + " is no active download")
  assert.equal(Model.downloaderBusy([{ id: "qbit", kind: "qbittorrent", name: "qBittorrent", health: "up", queue: [held] }]),
    false, "downloader idle with a " + state + " torrent")
})
// A client that stopped answering mid-download keeps its last queue, which
// holds neither the card nor the fast poll.
assert.equal(Model.downloaderBusy([Object.assign({}, qbitSnap, { health: "down" })]), false, "downloader idle while down")

eq([
  [Model.utf8ByteLength("abc"), 3, "utf8 ascii"],
  [Model.utf8ByteLength("é"), 2, "utf8 latin"],
  [Model.utf8ByteLength("🙂"), 4, "utf8 emoji"]
])
assert.equal(Model.leafName("/tmp/omarr/header.txt"), "header.txt", "leaf name")
assert.equal(Model.leafName("/tmp/omarr/../etc/passwd"), "", "leaf rejects parent")
assert.equal(Model.leafName("header.txt"), "header.txt", "leaf bare")
assert.equal(Model.nameInDir("/tmp/omarr", "/tmp/omarr/header.txt"), "header.txt", "name in dir")
assert.equal(Model.nameInDir("/tmp/omarr", "/tmp/other/header.txt"), "", "name outside dir")

var sandbox = fs.mkdtempSync(path.join(os.tmpdir(), "omarr-priv-"))
var stateDir = path.join(sandbox, "state", "omarr")
var cacheDir = path.join(sandbox, "cache", "omarr")
function runCmd(argv, input) {
  return spawnSync(argv[0], argv.slice(1), { input: input || "", encoding: "utf8" })
}
function modeOf(p) {
  return (fs.statSync(p).mode & 0o777).toString(8)
}

var made = runCmd(Model.ensurePrivateDirsCmd(stateDir, cacheDir))
assert.equal(made.status, 0, "ensure private dirs: " + made.stderr)
assert.equal(modeOf(stateDir), "700", "state dir 700")
assert.equal(modeOf(cacheDir), "700", "cache dir 700")
assert.ok(!fs.lstatSync(stateDir).isSymbolicLink(), "state dir not symlink")

var linked = path.join(sandbox, "linked-omarr")
fs.symlinkSync(cacheDir, linked)
var refused = runCmd(Model.ensurePrivateDirsCmd(linked, path.join(sandbox, "other-omarr")))
assert.ok(refused.status !== 0, "ensure refuses symlink dir")

var secret = "api-key=super-secret\n"
var steal = path.join(sandbox, "stolen.txt")
fs.writeFileSync(steal, "UNTOUCHED")
fs.symlinkSync(steal, path.join(cacheDir, "header.txt"))
var wrote = runCmd(Model.atomicWriteCmd(cacheDir, "header.txt", Model.utf8ByteLength(secret)), secret)
assert.equal(wrote.status, 0, "atomic write: " + wrote.stderr)
assert.equal(fs.readFileSync(steal, "utf8"), "UNTOUCHED", "write does not follow symlink")
assert.equal(fs.readFileSync(path.join(cacheDir, "header.txt"), "utf8"), secret, "secret landed on dest")
assert.ok(!fs.lstatSync(path.join(cacheDir, "header.txt")).isSymbolicLink(), "dest is regular")
assert.equal(modeOf(path.join(cacheDir, "header.txt")), "600", "secret file 600")

var slash = runCmd(Model.atomicWriteCmd(cacheDir, "../escape.txt", 4), "nope")
assert.ok(slash.status !== 0, "atomic write rejects path escape")
assert.ok(!fs.existsSync(path.join(sandbox, "escape.txt")), "no escape file")

var fakeCurl = path.join(sandbox, "fake-curl")
fs.writeFileSync(fakeCurl, "#!/bin/sh\nwhile [ \"$1\" != \"-o\" ]; do shift; done\nshift\nprintf STILL > \"$1\"\nprintf '\\n%s' \"${FAKE_CODE:-200}\"\n")
fs.chmodSync(fakeCurl, 0o755)
var artSteal = path.join(sandbox, "art-stolen.txt")
fs.writeFileSync(artSteal, "UNTOUCHED")
fs.symlinkSync(artSteal, path.join(cacheDir, "svc-1-9-poster-hd.jpg"))
var downloaded = runCmd(Model.safeCurlCmd(cacheDir, { outputName: "svc-1-9-poster-hd.jpg" }, [fakeCurl]))
assert.equal(downloaded.status, 0, "safe curl: " + downloaded.stderr)
assert.equal(fs.readFileSync(artSteal, "utf8"), "UNTOUCHED", "download does not follow symlink")
assert.equal(fs.readFileSync(path.join(cacheDir, "svc-1-9-poster-hd.jpg"), "utf8"), "STILL", "art installed")
assert.ok(!fs.lstatSync(path.join(cacheDir, "svc-1-9-poster-hd.jpg")).isSymbolicLink(), "art is regular")
assert.equal(downloaded.stdout, "\n200", "safe curl passes curl's status on")
// An error page or a redirect is no art: nothing is installed under the art's
// name and the status still reaches the caller.
;[["404", "svc-1-10-poster-hd.jpg"], ["302", "svc-1-11-poster-hd.jpg"]].forEach(function(pair) {
  var argv = Model.safeCurlCmd(cacheDir, { outputName: pair[1] }, [fakeCurl])
  var refused = spawnSync(argv[0], argv.slice(1),
    { encoding: "utf8", env: Object.assign({}, process.env, { FAKE_CODE: pair[0] }) })
  assert.equal(refused.status, 0, "safe curl " + pair[0] + ": " + refused.stderr)
  assert.equal(refused.stdout, "\n" + pair[0], "safe curl passes " + pair[0] + " on")
  assert.ok(!fs.existsSync(path.join(cacheDir, pair[1])), "no art saved for " + pair[0])
})
assert.deepEqual(fs.readdirSync(cacheDir).filter(function(n) { return n.indexOf(".art.") === 0 }), [], "no partial art left")

var spy = path.join(sandbox, "spy-curl")
var spyLog = path.join(sandbox, "curl-args.txt")
fs.writeFileSync(spy, "#!/bin/sh\nprintf '%s\\n' \"$@\" > \"" + spyLog + "\"\n")
fs.chmodSync(spy, 0o755)
runCmd(Model.safeCurlCmd(cacheDir, { outputName: "spy.jpg", url: "http://127.0.0.1/art" }, [spy]))
var spyArgs = fs.readFileSync(spyLog, "utf8").trim().split("\n")
assert.ok(spyArgs.indexOf("-o") !== -1 && spyArgs.indexOf("-o") < spyArgs.indexOf("--"), "curl -o before --")
assert.equal(spyArgs[spyArgs.length - 1], "http://127.0.0.1/art", "curl url after --")

fs.rmSync(sandbox, { recursive: true, force: true })

// Lifts a QML JavaScript function out of its .qml file so the real shipped
// body runs here against a fake root. QML functions are plain ECMAScript;
// only the declarative object around them is not. (Upstream's Omarchy
// host-write and host-call guards, and its shell.json document reader, went
// with the host: haseen hands the plugin its settings and owns the popup.)
function qmlFunction(source, name, parameters) {
  var start = source.indexOf("function " + name + "(")
  assert.notEqual(start, -1, "the source declares " + name + "()")
  var depth = 0
  var bodyStart = -1
  for (var i = source.indexOf("{", start); i < source.length; i++) {
    if (source[i] === "{") { depth++; if (depth === 1) bodyStart = i + 1 }
    else if (source[i] === "}" && --depth === 0)
      return new Function(...parameters, source.slice(bodyStart, i))
  }
  throw new Error("unbalanced braces in " + name + "()")
}
var pluginDir = path.join(__dirname, "..")
var serviceSource = fs.readFileSync(path.join(pluginDir, "Service.qml"), "utf8")

// ---- the published feed ------------------------------------------------
// omarr exports its live feed to <stateDir>/feed.json for readers outside this
// process: a desktop widget cannot reach this plugin's service, because the
// shell scopes a third-party plugin to its own id (`shell.qml:386-394` makes
// shell.serviceFor("t1nk33r.omarr") null for every other caller). Reading a
// file the plugin owns is how the other widgets on this machine work.
//
// The feed is a projection built from explicit field whitelists. That is also
// the credentials boundary: credentials.json holds the *arr API keys and the
// Jellyfin passwords, and no row here is built from it -- a field that is not
// in a whitelist cannot reach the file, so nothing credential-derived can
// arrive by accident.
var feedSnap = Model.applyServiceMeta({
  id: "svc-1", kind: "sonarr", name: "TV", health: "up", statusText: "Idle",
  version: "4.0.15", machineId: "MACHINE-ID-TOKEN", paused: false, speed: 0, queueTotal: 3,
  queue: [
    { id: 11, title: "Show.S01", status: "downloading", progress: 0.42, timeleft: "0:12:33", protocol: "nzb", dlspeed: 1048576 },
    { id: 12, title: "Done.S02", status: "completed", progress: 1 }
  ],
  sessions: [{ id: 7, title: "Something playing" }],
  onDeck: [{ id: 21, title: "Next up", subtitle: "S01E02", artPath: "/cache/omarr/art.jpg" }],
  calendar: [{ id: 31, title: "Airs tonight", airDate: "2026-09-14", rating: 8.1, ratingSource: "imdb" }]
}, {
  id: "svc-1", kind: "sonarr", name: "TV", url: "http://user:pass@box:8989/",
  group: "Media", order: 1, showQueue: true, showCalendar: true
})
assert.equal(feedSnap.machineId, "MACHINE-ID-TOKEN", "the snapshot itself still carries its machine id")

var feedState = {
  snapshots: [feedSnap],
  nowFeed: Model.mergeNow([feedSnap]),
  statusText: "1 downloading",
  badgeCount: 1, badgeUrgent: false
}
var feedDoc = Model.feedDocument(feedState, 1700000000000)
eq([
  [feedDoc.version, Model.FEED_VERSION, "versioned document"],
  [feedDoc.version, 1, "version 1"],
  [feedDoc.updatedAt, 1700000000000, "updatedAt is the write time it was handed"],
  [feedDoc.statusText, "1 downloading", "bar summary carried"],
  [feedDoc.badgeCount, 1, "badge count carried"],
  [feedDoc.badgeUrgent, false, "badge urgency carried"],
  [feedDoc.unreadCount, undefined, "no unread tally: missed events are the notification server's (haseen.pager)"],
  [feedDoc.downloadingCount, 1, "downloading count carried"],
  [feedDoc.downCount, 0, "down count carried"],
  [feedDoc.snapshots.length, 1, "one row per configured service"],
  [feedDoc.snapshots[0].id, "svc-1", "snapshot id"],
  [feedDoc.snapshots[0].name, "TV", "snapshot name"],
  [feedDoc.snapshots[0].group, "Media", "snapshot group"],
  [feedDoc.snapshots[0].health, "up", "snapshot health"],
  [feedDoc.snapshots[0].version, "4.0.15", "snapshot version"],
  [feedDoc.snapshots[0].paused, false, "snapshot paused"],
  [feedDoc.snapshots[0].downloadingCount, 1, "only the active queue row counts as downloading"],
  [feedDoc.snapshots[0].queueTotal, 3, "queue total carried"],
  [feedDoc.snapshots[0].url, "http://box:8989", "the settings url, with its userinfo stripped"],
  [feedDoc.downloads.length, 1, "the active queue row becomes a download"],
  [feedDoc.downloads[0].id, "svc-1:11", "download id"],
  [feedDoc.downloads[0].title, "Show.S01", "download title"],
  [feedDoc.downloads[0].speed, 1048576, "download speed"],
  [feedDoc.onDeck.length, 1, "on deck carried"],
  [feedDoc.onDeck[0].title, "Next up", "on deck title"],
  [feedDoc.calendar.length, 1, "calendar carried"],
  [feedDoc.calendar[0].airDate, "2026-09-14", "calendar day key"]
])

// What the writer cannot emit. The snapshot in hand has a machine id, queue
// bodies, session rows and cache paths on it; none of that is part of the
// published shape, and the whitelist is what makes that structural rather than
// a matter of remembering.
var feedRaw = JSON.stringify(feedDoc)
assert.ok(feedRaw.indexOf("MACHINE-ID-TOKEN") === -1, "the machine id is not published")
assert.ok(feedRaw.indexOf("user:pass") === -1, "a credential embedded in a settings url is not published")
assert.ok(feedRaw.indexOf("artPath") === -1, "cache paths are not published")
;["queue", "sessions", "machineId", "activity", "wanted", "order"].forEach(function(key) {
  assert.ok(!(key in feedDoc.snapshots[0]), "a snapshot row drops " + key)
})
assert.ok(!("dlspeed" in feedDoc.downloads[0]), "a download row is rebuilt, not passed through")
assert.equal(Model.feedText("x".repeat(500)).length, 200, "strings are clamped to the text limit")

// Bounded lists: a tile needs a handful, and the file has to stay cheap to
// read. Ten is the cap on every merged list; snapshots stay whole, because
// they are one row per configured service rather than a growing stream.
function feedRows(n, prefix) {
  var out = []
  for (var i = 0; i < n; i++) out.push({ id: prefix + i, title: prefix + i, progress: 0, watched: false })
  return out
}
var bulk = Model.feedDocument({
  snapshots: [Model.emptySnapshot({ id: "svc-9", kind: "sabnzbd", name: "SAB" })],
  nowFeed: {
    downloads: feedRows(14, "dl-"), onDeck: feedRows(14, "od-"), recent: feedRows(14, "rc-"),
    calendar: feedRows(14, "cal-"), downloadingCount: 14, downCount: 0
  },
  statusText: "14 downloading", badgeCount: 14
}, 1)
eq([
  [bulk.downloads.length, Model.FEED_LIST_LIMIT, "downloads capped"],
  [bulk.onDeck.length, 10, "on deck capped"],
  [bulk.recent.length, 10, "recent capped"],
  [bulk.calendar.length, 10, "calendar capped"],
  [bulk.snapshots.length, 1, "snapshots stay whole"],
  [bulk.downloads[0].id, "dl-0", "the cap keeps the head of the list"],
  [bulk.calendar[9].id, "cal-9", "the cap is the first ten"]
])
assert.ok(JSON.stringify(bulk).length < 8192, "the whole document stays small")

// The throttle's input: what counts as material. Progress and speed move on
// every poll of an active download, and a signature that followed them would
// write the file every couple of seconds for the whole transfer.
function feedWithDownloadPatch(state, patch) {
  var feed = Model.mergeNow(state.snapshots)
  var row = {}
  for (var key in feed.downloads[0]) row[key] = feed.downloads[0][key]
  for (var p in patch) row[p] = patch[p]
  feed.downloads = [row].concat(feed.downloads.slice(1))
  return {
    snapshots: state.snapshots, nowFeed: feed, statusText: state.statusText,
    badgeCount: state.badgeCount, badgeUrgent: state.badgeUrgent
  }
}
var sigBase = Model.feedSignature(feedState)
eq([
  [Model.feedSignature(feedState), sigBase, "the same state signs the same"],
  [Model.feedSignature(feedWithDownloadPatch(feedState, { progress: 0.9, speed: 987654, timeleft: "0:01:00" })), sigBase,
    "progress and speed are not material"],
  [Model.feedSignature(feedWithDownloadPatch(feedState, { id: "svc-1:99" })) !== sigBase, true,
    "a download arriving is material"],
  [Model.feedSignature(feedWithDownloadPatch(feedState, { id: "" })) !== sigBase, true,
    "a download finishing is material"]
])
var idleFeed = { downloads: [], onDeck: [], recent: [], calendar: [], downloadingCount: 0, downCount: 0 }
var idleSig = Model.feedSignature({ snapshots: [], nowFeed: idleFeed, statusText: "omARR", badgeCount: 0, badgeUrgent: false })
var downSig = Model.feedSignature({
  snapshots: [], nowFeed: { downloads: [], onDeck: [], recent: [], calendar: [], downloadingCount: 0, downCount: 1 },
  statusText: "Radarr unreachable", badgeCount: 1, badgeUrgent: true
})
assert.ok(downSig !== idleSig, "a service going down is material")
var upSnap = Model.applyServiceMeta({ id: "svc-1", health: "up" }, { id: "svc-1", kind: "sonarr", name: "TV" })
var downSnap = Model.applyServiceMeta({ id: "svc-1", health: "down" }, { id: "svc-1", kind: "sonarr", name: "TV" })
assert.ok(
  Model.feedSignature({ snapshots: [upSnap], nowFeed: Model.mergeNow([upSnap]), statusText: "TV idle" })
    !== Model.feedSignature({ snapshots: [downSnap], nowFeed: Model.mergeNow([downSnap]), statusText: "TV idle" }),
  "a health flip is material"
)

var FT = 1700000000000
eq([
  [Model.feedWriteDue(0, "", "a", FT), true, "the first sample is always written"],
  [Model.feedWriteDue(FT - 1000, "a", "a", FT), false, "an unchanged feed waits for the idle refresh"],
  [Model.feedWriteDue(FT - 1000, "a", "b", FT), false, "a material change inside the floor waits"],
  [Model.feedWriteDue(FT - Model.FEED_MIN_WRITE_MS, "a", "b", FT), true, "a material change past the floor writes"],
  [Model.feedWriteDue(FT - Model.FEED_MAX_WRITE_MS, "a", "a", FT), true, "an idle feed still advances updatedAt"],
  [Model.feedWriteDue(FT - 60000, "a", "a", FT), false, "one idle refresh per window, not one per poll"]
])

// The shipped publishFeed(), lifted out of Service.qml and run against a fake
// root: it decides, throttles, and hands the document to the same atomic
// writer the credentials and seen documents already go through.
var publishRaw = qmlFunction(serviceSource, "publishFeed", ["root", "Model", "feedRetry"])
// The one-shot retry (feedRetry) stands in as a fake timer.
var fakeRetry = { running: false, starts: 0, restart: function() { this.running = true; this.starts++ }, stop: function() { this.running = false } }
function publishFn(root, model) { return publishRaw(root, model, fakeRetry) }
function feedRoot(overrides) {
  var writes = []
  var root = {
    dirsReady: true, snapshots: [], nowFeed: Model.mergeNow([]), statusText: "omARR",
    badgeCount: 0, badgeUrgent: false, feedWrittenAt: 0, feedSignature: "",
    stateDir: "/state/omarchy/omarr",
    enqueueWrite: function(dir, name, text, then) { writes.push({ dir: dir, name: name, text: text, then: then }) }
  }
  for (var key in (overrides || {})) root[key] = overrides[key]
  return { root: root, writes: writes }
}
var publishFirst = feedRoot()
publishFn(publishFirst.root, Model)
eq([
  [publishFirst.writes.length, 1, "the first sample writes once"],
  [publishFirst.writes[0].name, "feed.json", "the feed is feed.json"],
  [publishFirst.writes[0].dir, "/state/omarchy/omarr", "the feed lives in the state directory"],
  [publishFirst.writes[0].then, "", "the feed write chains no other work"],
  [JSON.parse(publishFirst.writes[0].text).version, 1, "what lands on disk is the versioned document"]
])
assert.ok(Math.abs(JSON.parse(publishFirst.writes[0].text).updatedAt - Date.now()) < 5000, "updatedAt is the write time")
publishFn(publishFirst.root, Model)
eq([[publishFirst.writes.length, 1, "a second refresh inside the floor does not write again"]])
eq([[fakeRetry.starts, 0, "an unchanged feed inside the floor schedules nothing"]])
// A change inside the floor is held back, and written once the floor ends,
// even when nothing polls again (the last service just removed).
publishFirst.root.snapshots = [Model.emptySnapshot({ id: "svc-1", kind: "sonarr", name: "Sonarr" })]
publishFn(publishFirst.root, Model)
eq([[publishFirst.writes.length, 1, "a change inside the floor is held back"], [fakeRetry.running, true, "and a retry is scheduled"]])
publishFirst.root.feedWrittenAt = Date.now() - Model.FEED_MIN_WRITE_MS - 1
publishFn(publishFirst.root, Model)
eq([[publishFirst.writes.length, 2, "the retry writes it"], [fakeRetry.running, false, "and the retry stops"]])

var publishMaterial = feedRoot({ feedWrittenAt: Date.now() - Model.FEED_MIN_WRITE_MS - 1000, feedSignature: "stale" })
publishFn(publishMaterial.root, Model)
eq([[publishMaterial.writes.length, 1, "a stale signature past the floor writes"]])
assert.ok(publishMaterial.root.feedSignature !== "stale", "the new signature is kept for the next comparison")

var publishUnready = feedRoot({ dirsReady: false })
publishFn(publishUnready.root, Model)
eq([[publishUnready.writes.length, 0, "nothing is written before the state directory exists"]])

// --- Seerr: its requests waiting for approval -------------------------------
eq([
  [Model.KINDS.indexOf("seerr") !== -1, true, "seerr is a kind"],
  [Model.kindLabel("seerr"), "Seerr", "seerr label"], [Model.kindGroup("seerr"), "Media", "seerr group"],
  [Model.kindNeedsApiKey("seerr"), true, "seerr needs its api key"], [Model.kindNeedsUserPass("seerr"), false, "seerr no password"],
  [Model.defaultUrlForKind("seerr"), "http://127.0.0.1:5055", "seerr default url"],
  [Model.kindFromPort(5055), "seerr", "a scan's 5055 is seerr"],
  [Model.normalizeService({ kind: "seerr" }).showQueue, false, "seerr requests stay off the overview queue"],
  [Model.iconSlug({ kind: "seerr" }), "seerr", "seerr icon"],
  [Model.iconSlug({ kind: "seerr", name: "Jellyseerr" }), "jellyseerr", "a seerr kind named jellyseerr keeps its mark"],
  [Model.iconSlug({ kind: "seerr", name: "Overseerr 4K" }), "overseerr", "a seerr kind named overseerr keeps its mark"],
  [Model.iconSlug({ kind: "generic", name: "Seerr" }), "seerr", "a generic named seerr"],
  [Model.iconSlug({ kind: "generic", name: "Jellyseerr" }), "jellyseerr", "jellyseerr is not seerr"],
  [Model.seerrStatusUrl("http://s:5055/"), "http://s:5055/api/v1/status", "seerr status url"],
  [Model.seerrRequestsUrl("http://s:5055", 1, 20, "pending"), "http://s:5055/api/v1/request?take=20&skip=0&filter=pending&sort=added&sortDirection=desc", "seerr pending requests"],
  [Model.seerrRequestsUrl("http://s:5055", 3, 10, "all"), "http://s:5055/api/v1/request?take=10&skip=20&filter=all&sort=added&sortDirection=desc", "seerr requests page 3"],
  [Model.seerrRequestsUrl("http://s:5055", 1, 20, "approved&x=1"), "http://s:5055/api/v1/request?take=20&skip=0&filter=all&sort=added&sortDirection=desc", "any other filter lists all"],
  [Model.seerrTitleKey("tv", "1399"), "tv:1399", "title key tv"], [Model.seerrTitleKey("other", 603), "movie:603", "title key movie"],
  [Model.seerrTitleKey("movie", 0), "", "no title key without an id"],
  [Model.seerrTitleUrl("http://s:5055", "movie:603"), "http://s:5055/api/v1/movie/603", "movie title url"],
  [Model.seerrTitleUrl("http://s:5055", "tv:1399"), "http://s:5055/api/v1/tv/1399", "tv title url"],
  [Model.seerrTitleUrl("http://s:5055", "tv:1399:x"), "", "a bad key has no title url"],
  [Model.seerrTitleUrl("http://s:5055", ""), "", "no key no title url"],
  [Model.seerrDecisionUrl("http://s:5055", "7", true), "http://s:5055/api/v1/request/7/approve", "approve url"],
  [Model.seerrDecisionUrl("http://s:5055", 7, false), "http://s:5055/api/v1/request/7/decline", "decline url"],
  [Model.seerrDecisionUrl("http://s:5055", 7, "true"), "http://s:5055/api/v1/request/7/decline", "only a real true approves"],
  [Model.seerrDecisionUrl("http://s:5055", "1/approve", false), "", "a path is no request id"],
  [Model.isSeerrRequestId("12"), true, "a request id"], [Model.isSeerrRequestId(0), false, "never 0"],
  [Model.isSeerrRequestId("all"), false, "never all"], [Model.isSeerrRequestId(""), false, "never empty"],
  [Model.isSeerrRequestId(undefined), false, "never undefined"],
  [Model.isHealthKind("seerr-requests"), true, "the keyed list decides seerr's health"],
  [Model.isHealthKind("seerr-status"), false, "the keyless status does not"],
  [Model.parseSeerrStatus('{"version":"3.5.1","commitTag":"abc"}').version, "3.5.1", "seerr version"],
  [Model.parseSeerrStatus("nope").version, "", "no version from junk"]
])
var seerrRaw = fs.readFileSync(path.join(__dirname, "fixtures", "seerr-requests.json"), "utf8")
var asked = Model.parseSeerrRequests(seerrRaw, 20)
eq([
  [asked.items.length, 2, "only requests with an id"], [asked.total, 3, "the total is Seerr's"],
  [asked.items[0].id, "9", "newest first, as Seerr sorts"], [asked.items[0].titleKey, "tv:1399", "tv title key"],
  [asked.items[0].seasons.join(","), "1,2", "seasons sorted"], [asked.items[0].is4k, true, "4k"],
  [asked.items[0].requestedBy, "bob", "username when no display name"],
  [asked.items[1].titleKey, "movie:603", "movie title key"], [asked.items[1].requestedBy, "Alice", "display name"],
  [asked.items[1].title, "", "no title until looked up"], [asked.items[1].status, "pending", "pending"],
  [Model.isActiveDownload(asked.items[0]), false, "a request is no download"],
  [Model.parseSeerrRequests("junk", 20).items.length, 0, "junk has no requests"],
  [Model.parseSeerrRequests(seerrRaw, 5).items.length, 2, "page size caps"],
  [Model.parseSeerrTitle('{"title":"The Matrix","releaseDate":"1999-03-30"}'), "The Matrix (1999)", "movie title and year"],
  [Model.parseSeerrTitle('{"name":"Game of Thrones","firstAirDate":"2011-04-17"}'), "Game of Thrones (2011)", "series title and year"],
  [Model.parseSeerrTitle('{"title":"Untitled","releaseDate":""}'), "Untitled", "no year"],
  [Model.parseSeerrTitle("{}"), "", "no title"], [Model.parseSeerrTitle("nope"), "", "junk title"],
  [Model.seerrMissingTitles(asked.items, {}).join(","), "tv:1399,movie:603", "both titles to look up"],
  [Model.seerrMissingTitles(asked.items.concat(asked.items), { "tv:1399": "Got" }).join(","), "movie:603", "each once, known ones skipped"],
  [Model.seerrMissingTitles(asked.items, { "tv:1399": "", "movie:603": "" }).join(","), "", "a failed lookup is not repeated"],
  [Model.seerrMissingTitles(asked.items, {}, { "tv:1399": true }).join(","), "movie:603", "a lookup on its way is not asked twice"],
  [Model.seerrTitlesSettled(asked.items, { "tv:1399": true }), false, "a list waits for its titles"],
  [Model.seerrTitlesSettled(asked.items, { "movie:550": true }), true, "but not for others"],
  [Model.parseSeerrTitleInfo('{"title":"The Matrix","releaseDate":"1999-03-30","posterPath":"/f89U3ADr1oiB1s9GkdPOEpXUk5H.jpg"}').posterPath, "/f89U3ADr1oiB1s9GkdPOEpXUk5H.jpg", "a lookup keeps the poster"],
  [Model.parseSeerrTitleInfo('{"title":"X","posterPath":"/../../etc/passwd"}').posterPath, "", "a path that is no poster is dropped"],
  [Model.parseSeerrTitleInfo("nope").title, "", "junk lookup"]
])
var named = Model.applySeerrTitles(asked.items, { "movie:603": { title: "The Matrix (1999)", posterPath: "/m603.jpg" }, "tv:1399": {} })
eq([
  [named[1].title, "The Matrix (1999)", "title applied"], [named[0].title, "TMDB 1399", "the id without one"],
  [named[1].posterPath, "/m603.jpg", "poster applied"], [named[0].posterPath, "", "no poster without one"],
  [Model.applySeerrTitles(asked.items, { "movie:603": "Old (1999)" })[1].title, "Old (1999)", "a title kept as text still names it"],
  [asked.items[1].title, "", "the parsed rows are not changed"],
  [Model.requestLine(named[1]), "Movie · by Alice", "movie line"],
  [Model.requestLine(named[0]), "Seasons 1, 2 · 4K · by bob", "series line"],
  [Model.requestLine({ mediaType: "tv", seasons: [3] }), "Season 3", "one season"],
  [Model.requestLine({ mediaType: "tv", seasons: [] }), "Series", "no seasons"],
  [Model.queueLine(named[1]), Model.requestLine(named[1]), "a request's queue line"],
  [Model.itemOpenUrl({ url: "http://s:5055", kind: "seerr" }, named[0]), "http://s:5055/tv/1399", "open a series in seerr"],
  [Model.itemOpenUrl({ url: "http://s:5055", kind: "seerr" }, named[1]), "http://s:5055/movie/603", "open a movie in seerr"],
  [Model.itemOpenUrl({ url: "http://s:5055", kind: "seerr" }, { kind: "seerr" }), "http://s:5055", "no id opens seerr"]
])
var seerrSvc = { id: "s", kind: "seerr", name: "Seerr", notifyGrab: true }
var seerrPrev = Model.emptySnapshot(seerrSvc)
seerrPrev.health = "up"
seerrPrev.version = "3.5.1"
seerrPrev.pending = [named[0]]
seerrPrev.pendingTotal = 1
var seerrNext = Model.emptySnapshot(seerrSvc)
seerrNext.health = "up"
seerrNext.pending = named
seerrNext.pendingTotal = 3
var seerrEvents = Model.eventsFromPoll(seerrPrev, seerrNext, seerrSvc)
// Five of seven waiting are polled; approving 7 slides 2 up into the page.
// It waited all along: no notification. A new 8 still notifies.
function waiting(ids, total) {
  var snap = Model.emptySnapshot(seerrSvc)
  snap.health = "up"
  snap.pending = ids.map(function(id) { return { id: String(id), title: "T" + id } })
  snap.pendingTotal = total
  return snap
}
eq([
  [Model.eventsFromPoll(waiting([7, 6, 5, 4, 3], 7), waiting([6, 5, 4, 3, 2], 6), seerrSvc).length, 0, "an older request sliding into the page is no news"],
  [Model.eventsFromPoll(waiting([7, 6, 5, 4, 3], 7), waiting([8, 7, 6, 5, 4], 8), seerrSvc).map(function(e) { return e.id }).join(","), "request-s-8", "a newer one is"],
  [Model.eventsFromPoll(waiting([7], 1), waiting([7, 3], 2), seerrSvc).length, 1, "with every one listed before, any new id is news"]
])
eq([
  [seerrEvents.length, 1, "one new request"], [seerrEvents[0].id, "request-s-7", "request event id"],
  [seerrEvents[0].type, "request", "request event"], [seerrEvents[0].body, "The Matrix (1999) · Alice", "names what and who"],
  [Model.shouldNotify(seerrEvents[0], seerrSvc, []), true, "notify a new request"],
  [Model.shouldNotify(seerrEvents[0], { notifyGrab: false }, []), false, "the grab switch silences requests"],
  [Model.toastParts(seerrEvents[0]).title, "New request on Seerr", "request headline"],
  [Model.eventsFromPoll(seerrNext, seerrNext, seerrSvc).length, 0, "no event for a request already seen"],
  [Model.fleetLine(seerrNext), "3 pending", "fleet line counts the pending"],
  [Model.fleetLine(seerrPrev), "1 pending", "one pending"],
  [Model.fleetLine(Object.assign({}, seerrPrev, { pending: [], pendingTotal: 0, queue: named, queueTotal: 551 })), "3.5.1", "none pending shows the version"],
  [Model.eventsFromPoll(Object.assign({}, seerrPrev, { queue: [] }), Object.assign({}, seerrPrev, { queue: named }), seerrSvc).length, 0, "a request already answered is no news"],
  [Model.emptySnapshot(seerrSvc).pending.length + Model.emptySnapshot(seerrSvc).pendingTotal, 0, "a snapshot starts with none waiting"],
  [Model.feedDocument({ snapshots: [seerrNext] }, 1).snapshots[0].pendingTotal, 3, "the feed carries the count waiting"],
  [Model.feedDocument({ nowFeed: { onDeck: [{ id: "svc-4:x", posterId: "3b177b2a54e7c15985e84e219350c237" }, { id: "svc-2:3", posterId: "3" }] } }, 1).onDeck.map(function(r) { return r.posterId }).join(","),
    "3b177b2a54e7c15985e84e219350c237,3", "a Jellyfin art id stays text, an *arr one a number"],
  [Model.mergeNow([Object.assign({}, seerrNext, { showQueue: true })]).downloadingCount, 0, "requests never count as downloads"]
])

// --- Seerr: request states, discover lists, search, requests from the panel --
eq([
  [Model.seerrRequestState(1, 2), "pending", "status 1 waits"], [Model.seerrRequestState(3, 1), "declined", "declined"],
  [Model.seerrRequestState(4, 3), "failed", "failed"], [Model.seerrRequestState(2, 3), "processing", "approved and on its way"],
  [Model.seerrRequestState(2, 4), "partial", "partly there"], [Model.seerrRequestState(5, 5), "available", "there"],
  [Model.seerrRequestState(2, 2), "approved", "approved, media still pending"], [Model.seerrRequestState(5, 1), "completed", "completed"],
  [Model.seerrRequestState(2, 7), "deleted", "deleted since"], [Model.seerrRequestState(2, 6), "blocklisted", "blocklisted"],
  [Model.seerrMediaState(2), "requested", "media requested"], [Model.seerrMediaState(1), "", "unknown is untracked"],
  [Model.seerrMediaState(undefined), "", "no media info"],
  [Model.seerrStateLabel("partial"), "Partly available", "state label"], [Model.seerrStateLabel("x"), "", "no label for junk"]
])
var answeredRaw = JSON.stringify({ pageInfo: { results: 551 }, results: [
  { id: 5, status: 2, type: "movie", media: { tmdbId: 550, status: 3 }, requestedBy: { displayName: "dana" } },
  { id: 6, status: 2, type: "movie", is4k: true, media: { tmdbId: 551, status: 5, status4k: 3 } },
  { id: 4, status: 3, type: "tv", media: { tmdbId: 1396, status: 1 }, seasons: [{ seasonNumber: 1 }] },
  { id: 3, status: 1, type: "movie", media: { tmdbId: 552, status: 2 } }
] })
var answered = Model.applySeerrTitles(Model.parseSeerrRequests(answeredRaw, 20).items, { "movie:550": { title: "Fight Club (1999)" } })
eq([
  [answered.map(r => r.status).join(","), "processing,processing,declined,pending", "each request's state; a 4K one by its 4K media"],
  [Model.requestLine(answered[0]), "Processing · Movie · by dana", "an answered request says its state"],
  [Model.requestLine(answered[2]), "Declined · Season 1", "declined series"],
  [Model.requestLine(answered[3]), "Movie", "a waiting one does not"],
  [Model.seerrAnswered(answered).map(r => r.id).join(","), "5,6,4", "the waiting ones leave the answered list"],
  [Model.fleetLine(Object.assign(Model.emptySnapshot(seerrSvc), { health: "up", version: "3.5.1", queue: answered, queueTotal: 551 })), "3.5.1", "answered requests are not counted as pending"]
])
eq([
  [Model.seerrDiscoverUrl("http://s:5055/", "trending", 2), "http://s:5055/api/v1/discover/trending?page=2", "trending url"],
  [Model.seerrDiscoverUrl("http://s:5055", "movies", 0), "http://s:5055/api/v1/discover/movies/upcoming?page=1", "upcoming movies url"],
  [Model.seerrDiscoverUrl("http://s:5055", "tv", 9999), "http://s:5055/api/v1/discover/tv/upcoming?page=500", "pages stop at 500"],
  [Model.seerrDiscoverUrl("http://s:5055", "../settings", 1), "", "only the known lists"],
  [Model.seerrQuery("  the   matrix (1999)! "), "the%20matrix%20%281999%29%21", "a query encoded past encodeURIComponent"],
  [Model.seerrQuery("x".repeat(150)).length, 100, "at most 100 characters"],
  [Model.seerrQuery("a&page=9#b"), "a%26page%3D9%23b", "no parameter smuggled in"],
  [Model.seerrSearchUrl("http://s:5055", "dune", 1), "http://s:5055/api/v1/search?query=dune&page=1", "search url"],
  [Model.seerrSearchUrl("http://s:5055", "   ", 1), "", "no search without words"],
  [Model.seerrPosterPath("/plu8tTviVZDO5jP7nzNXsDHLu8P.jpg"), "/plu8tTviVZDO5jP7nzNXsDHLu8P.jpg", "a poster path"],
  [Model.seerrPosterPath("/a/../b.jpg"), "", "no traversal"], [Model.seerrPosterPath("http://x/y.jpg"), "", "no url"],
  [Model.seerrPosterUrl("http://s:5055", "/p1.jpg"), "http://s:5055/imageproxy/tmdb/t/p/w154/p1.jpg", "posters through seerr's proxy"],
  [Model.seerrPosterUrl("http://s:5055", "p1.jpg"), "", "no poster url for a bad path"],
  [Model.seerrPosterCachePath("/c", "svc-8", "/p1.jpg"), "/c/svc-8-p1-seerr-hd.jpg", "a poster's cache file"],
  [Model.seerrPosterCachePath("/c", "svc-8", ""), "", "none without a poster"],
  [Model.isSeerrMediaKey("movie:603"), true, "a movie key"], [Model.isSeerrMediaKey("tv:1399"), true, "a series key"],
  [Model.isSeerrMediaKey("person:1"), false, "no person"], [Model.isSeerrMediaKey("movie:0"), false, "no zero"],
  [Model.isSeerrMediaKey("movie:603/x"), false, "no path"],
  [Model.seerrCreateBody("movie:603"), '{"mediaType":"movie","mediaId":603}', "request a movie"],
  [Model.seerrCreateBody("tv:1399"), '{"mediaType":"tv","mediaId":1399,"seasons":"all"}', "request every season of a series"],
  [Model.seerrCreateBody("tv:x"), "", "nothing for a bad key"],
  [Model.seerrCreateUrl("http://s:5055"), "http://s:5055/api/v1/request", "create url"],
  [Model.seerrCreateOutcome(201), "requested", "made"], [Model.seerrCreateOutcome(409), "requested", "there already"],
  [Model.seerrCreateOutcome(202), "nothing", "no season left"], [Model.seerrCreateOutcome(403), "HTTP 403", "refused"],
  [Model.seerrCreateOutcome(0), "unreachable", "not reached"]
])
var trending = Model.parseSeerrResults(JSON.stringify({ page: 1, totalPages: 900, results: [
  { id: 1507696, mediaType: "movie", title: "Apocalypse Z", releaseDate: "2026-10-09", posterPath: "/a.jpg", voteAverage: 6.53, mediaInfo: null },
  { id: 287, mediaType: "person", name: "Brad Pitt" },
  { id: 1399, mediaType: "tv", name: "Game of Thrones", firstAirDate: "2011-04-17", posterPath: "/g.jpg", mediaInfo: { status: 4 } },
  { id: 603, mediaType: "movie", title: "The Matrix", releaseDate: "1999-03-30", mediaInfo: { status: 5 } },
  { id: 604, mediaType: "movie", title: "Reloaded", mediaInfo: { status: 2 } },
  { id: 0, mediaType: "movie", title: "No id" }
] }))
eq([
  [trending.items.map(r => r.id).join(","), "movie:1507696,tv:1399,movie:603,movie:604", "movies and series only, by key"],
  [trending.pages, 500, "Seerr pages stop at 500"], [trending.page, 1, "the page"],
  [trending.items.map(r => r.requestable).join(","), "true,true,false,false", "requestable: new, or a series partly there"],
  [trending.items[0].rating, 6.5, "rating to one decimal"], [trending.items[0].date, "2026-10-09", "date"],
  [Model.seerrMediaLine(trending.items[0]), "Movie · 2026 · \u2605 6.5", "a new title's line"],
  [Model.seerrMediaLine(trending.items[1]), "Series · 2011 · Partly available", "a series partly there"],
  [Model.seerrMediaLine(trending.items[0], null, "sending"), "Movie · 2026 · Requesting… · \u2605 6.5", "on its way"],
  [Model.seerrMediaLine(trending.items[0], null, "requested"), "Movie · 2026 · Requested · \u2605 6.5", "requested from the panel"],
  [Model.seerrMediaLine(trending.items[1], null, "nothing"), "Series · 2011 · Nothing left to request", "nothing left"],
  [Model.seerrMediaLine(trending.items[2], null, "HTTP 403"), "Movie · 1999 · Request failed (HTTP 403)", "refused"],
  [Model.seerrMediaLine(trending.items[2], null, "unreachable"), "Movie · 1999 · Request failed (Unreachable)", "not reached"],
  [Model.parseSeerrResults("junk").items.length, 0, "junk has no results"],
  [Model.itemOpenUrl({ url: "http://s:5055", kind: "seerr" }, trending.items[1]), "http://s:5055/tv/1399", "a result opens in seerr"]
])
var upcoming = Model.mergeSeerrUpcoming([
  [{ id: "movie:1", title: "B", date: "2026-12-16" }, { id: "movie:2", title: "Undated", date: "" }],
  [{ id: "tv:3", title: "A", date: "2026-11-01" }, { id: "tv:4", title: "C", date: "2026-12-16" }, { id: "movie:1", title: "B", date: "2026-12-16" }]
])
eq([[upcoming.map(r => r.title).join(","), "A,B,C,Undated", "upcoming soonest first, undated last, once each"]])

var page = [
  { id: "movie:1", title: "Beta", date: "2024-05-01", rating: 7.1 },
  { id: "movie:2", title: "alpha", date: "", rating: 0 },
  { id: "tv:3", title: "Gamma", date: "2024-01-09", rating: 8.4 },
  { id: "movie:4", title: "Delta", date: "1999-03-30", rating: 7.1 },
  null,
  { id: "tv:5", title: "Epsilon", date: "2026-11-01", rating: 0 }
]
var titles = rows => rows.map(r => r.title).join(",")
eq([
  [Model.SEERR_SORTS.join(","), "seerr,rating,name,year", "the sort keys, Seerr's own first"],
  [Model.seerrSortKey("rating"), "rating", "a known key"], [Model.seerrSortKey("votes"), "seerr", "an unknown key is Seerr's order"],
  [Model.seerrSortKey(""), "seerr", "no key is Seerr's order"],
  [Model.seerrSortAscending("name"), true, "names start A to Z"], [Model.seerrSortAscending("rating"), false, "ratings start with the best"],
  [Model.seerrSortAscending("year"), false, "years start with the newest"],
  [titles(Model.sortSeerrResults(page, "seerr")), "Beta,alpha,Gamma,Delta,Epsilon", "Seerr's order, the blank row left out"],
  [titles(Model.sortSeerrResults(page, "rating")), "Gamma,Beta,Delta,alpha,Epsilon", "best rated first, ties by name, unrated last"],
  [titles(Model.sortSeerrResults(page, "rating", true)), "Beta,Delta,Gamma,alpha,Epsilon", "lowest rated first, unrated still last"],
  [titles(Model.sortSeerrResults(page, "name")), "alpha,Beta,Delta,Epsilon,Gamma", "A to Z, whatever the case"],
  [titles(Model.sortSeerrResults(page, "name", false)), "Gamma,Epsilon,Delta,Beta,alpha", "Z to A"],
  [titles(Model.sortSeerrResults(page, "year")), "Epsilon,Beta,Gamma,Delta,alpha", "newest first, by the whole date, undated last"],
  [titles(Model.sortSeerrResults(page, "year", true)), "Delta,Gamma,Beta,Epsilon,alpha", "oldest first, undated still last"],
  [titles(Model.sortSeerrResults(page, "votes")), "Beta,alpha,Gamma,Delta,Epsilon", "an unknown key keeps Seerr's order"],
  [Model.sortSeerrResults(null, "name").length, 0, "nothing to sort"],
  [titles(page.filter(Boolean)), "Beta,alpha,Gamma,Delta,Epsilon", "the page itself is left as it was"]
])

console.log("Model.test.js ok")
