// Adapted from omapager (https://github.com/njpatel/omapager), MIT,
// Copyright (c) 2026 Neil Jagdish Patel. See LICENSE and UPSTREAM.md.
//
// Pure functions over notifications: what to keep from one, how to write it
// out, how to read it back. Nothing here touches the UI, the bus or the disk,
// so it runs headless under node or the stock `qml` tool (tests/test-pager.sh).
//
// haseen: upstream wrote through a Python store helper (bin/omapager-store).
// The shell path carries no Python (docs/architecture.md section 6), so the
// store's rules - the persistence allowlist, the 100-entry cap, the
// historyHours trim and the "held" filter - live here and Service.qml writes
// the result with a FileView.
.pragma library
.import "Security.js" as Security
.import "Markup.js" as Markup
.import "Detect.js" as Detect

// Interface strings stay English here and are translated where QML shows
// them (I18n.tr); N_ marks them for tools/i18n.py (plan 109).
function N_(text) { return text; }

// Everything a card draws and a history entry needs. Read defensively: these
// come off the bus from arbitrary senders.
function snapshot(n, key, urgencyEnum) {
  var expire = Number(n.expireTimeout || 0)
  if (!isFinite(expire) || expire < 0) expire = 0
  // An `-i some-icon` arrives as image = "image://icon/some-icon" with appIcon
  // empty. That is a name to look up, not a picture the sender sent: treating
  // it as one skipped icon resolution altogether, and handing the URL straight
  // to an Image draws a broken-texture checkerboard for any name the icon
  // theme does not have.
  var img = Security.bounded(n.image, 256)
  var named = ""
  // The name has to be pulled out before the qsimage-only shape check below,
  // or that check throws it away first (it is never a qsimage handle) and
  // "image://icon/kitty" is indistinguishable from having sent no icon at
  // all - a real regression a prior ordering of these two checks had.
  // Theme names still use the strict appIcon charset below. Absolute paths
  // (Chromium's site icon, a contact photo) stay as image://icon//path; the
  // card loads them with a bounded sourceSize.
  if (img.indexOf("image://icon/") === 0) {
    var iconPayload = img.substring("image://icon/".length)
    if (iconPayload.charAt(0) !== "/") {
      named = iconPayload
      img = ""
    }
  } else if (!/^image:\/\/qsimage\/[0-9]+\/[0-9]+$/.test(img)) {
    img = ""
  }
  // Who actually sent it. The one identity that is never a guess: a terminal
  // relaying a notification from something running inside it owns a window,
  // and its pid says which one.
  var hints = n.hints || {}
  var senderPid = Number(hints["sender-pid"] || 0) || 0
  // haseen (plan 234): the spec's "transient" hint (a boolean; some senders
  // send a byte) means the server keeps nothing of it once it has gone.
  var transient = hints["transient"] === true || hints["transient"] === 1
  var raw = { app: Security.bounded(n.appName, Security.MAX_APP_NAME), summary: Security.bounded(n.summary, Security.MAX_SUMMARY),
              body: Security.bounded(n.body, Security.MAX_BODY) }
  // Who this is really from, and what the body says once the sender's own
  // labelling has been taken off the front of it.
  var id = Markup.identify(raw, n.hints)
  // What the card can offer to do. Scanned from the lifted body, so a Chrome
  // notification does not offer to open the site it announced itself with.
  var found = Detect.scan(id.summary, id.body)
  return normalise({
    key: key,
    originalId: n.id || 0,
    senderPid: senderPid,
    app: Security.bounded(n.appName, Security.MAX_APP_NAME),
    // Else the desktop-entry hint, which names the app's .desktop file and so,
    // usually, its icon. normalise() drops it when it is a path (Chrome's).
    // Upstream 329fd1a9b.
    appIcon: Security.bounded(n.appIcon || named || n.desktopEntry, 256),
    summary: id.summary,
    body: id.body,
    // What the sender actually sent, kept so a replay is faithful: the body
    // above has had the source anchor lifted off the front of it, and
    // re-sending that version loses the only thing that says which site it
    // came from.
    rawBody: Security.bounded(n.body, Security.MAX_BODY),
    bodyRich: Markup.render(id.body),
    bodyLine: Markup.oneLine(id.body),
    source: id.source,
    groupKey: id.groupKey,
    code: found.code,
    codes: found.codes,
    replyPath: "",
    replyTo: "",
    link: found.link,
    meeting: found.meeting,
    phone: found.phone,
    image: img,
    urgency: typeof n.urgency === "number" ? n.urgency : urgencyEnum.Normal,
    expireTimeout: expire,
    duration: 0,
    ts: Date.now() / 1000,
    transient: transient
  })
}

// The fields an in-place update (replaces_id) must write through to the row.
var ROLES = ["originalId", "senderPid", "app", "appIcon", "summary", "body", "rawBody", "bodyRich",
             "bodyLine", "source", "groupKey", "image", "urgency",
             "expireTimeout", "duration", "ts",
             "code", "codes", "link", "meeting", "phone", "replyPath", "replyTo"]

function applyTo(model, index, row) {
  var current = model.get(index)
  for (var i = 0; i < ROLES.length; i++) {
    var role = ROLES[i]
    if (current[role] !== row[role]) model.setProperty(index, role, row[role])
  }
}

// haseen (plan 244), after Omarchy 4.6's Store.isDuplicate (v4.6.0-rc2
// shell/plugins/notifications/Store.js:84-99, MIT, Copyright (c) David
// Heinemeier Hansson): the same message from the same sender under a new id.
// A web app open in several tabs fires one notification per tab for a single
// reminder, all in the same moment: that is one card, not a stack of
// identical ones. The image does not count, as Chromium hands each copy its
// own temporary file. Past the window, the same words are a second message.
// Omarchy also compares its --exec click targets; haseen's rows carry none,
// and the sender's buttons are compared where the card is looked up.
var DUPLICATE_ROLES = ["app", "source", "summary", "body"]
var DUPLICATE_WINDOW = 2

function isDuplicate(row, shown) {
  if (!row || !shown || Math.abs(row.ts - shown.ts) > DUPLICATE_WINDOW) return false
  for (var i = 0; i < DUPLICATE_ROLES.length; i++)
    if (row[DUPLICATE_ROLES[i]] !== shown[DUPLICATE_ROLES[i]]) return false
  return true
}

// A restored row has no live sender behind it: its actions died with the last
// shell, and re-arming the original timeout would make a notification from
// before the restart expire instantly. It gets a short grace instead - long
// enough to say "this arrived while the shell was down", short enough that a
// restart does not leave yesterday's cards sitting on the screen. Critical
// notifications still wait for you, because that is what critical means.
var RESTORE_GRACE = 20000     // 20s for a notification that outlived its sender

// Every field a row can have, with a default for each. A ListModel fixes its
// roles from the first row it is handed and silently drops keys that row did
// not carry - so one row restored from an older build could define the model
// without `source`, and every notification for the rest of the session lost
// it. Everything goes through normalise() so they all have every field.
var SHAPE = {
  key: "", originalId: 0, senderPid: 0, app: "", appIcon: "", summary: "", body: "",
  bodyRich: "", bodyLine: "", rawBody: "", source: "", groupKey: "", image: "",
  code: "", codes: "", link: "", meeting: false, phone: "", replyPath: "", replyTo: "",
  stored_image: "", urgency: 1, expireTimeout: 0, duration: 0, ts: 0,
  restored: false, transient: false
}

function normalise(row) {
  var out = {}
  for (var k in SHAPE) out[k] = (row && row[k] !== undefined) ? row[k] : SHAPE[k]
  // The group key is derived, never trusted. Rows written by an older build
  // carry whatever the grouping rule was that week - and one of those rules
  // keyed on Chrome's desktop-entry hint, which is a per-session temp path, so
  // history came back holding one group per notification. Recomputing here
  // means a change to the rule fixes what is already stored instead of only
  // applying to whatever arrives next.
  for (var field in SHAPE) {
    if (typeof SHAPE[field] === "string") out[field] = Security.bounded(out[field], Security.MAX_BODY)
    else if (typeof SHAPE[field] === "number") out[field] = typeof out[field] === "number" && isFinite(out[field]) ? out[field] : SHAPE[field]
    else out[field] = out[field] === true
  }
  out.app = out.app.slice(0, Security.MAX_APP_NAME)
  out.summary = out.summary.slice(0, Security.MAX_SUMMARY)
  out.source = out.source.slice(0, Security.MAX_SOURCE)
  out.appIcon = /^[a-zA-Z0-9_.-]{1,256}$/.test(out.appIcon) ? out.appIcon : ""
  out.link = Security.safeHttpUrl(out.link)
  out.phone = out.phone.slice(0, Security.MAX_PHONE)
  out.codes = out.codes.split(" ").slice(0, Security.MAX_CODES).join(" ")
  // qsimage holds in-process pixels; an icon-scheme absolute path is the
  // sender's file, drawn only through a size-bounded Image.
  var okQsimage = /^image:\/\/qsimage\/[0-9]+\/[0-9]+$/.test(out.image)
  var okIconPath = out.image.indexOf("image://icon//") === 0
                && out.image.indexOf("..") === -1
  out.image = (okQsimage || okIconPath) ? out.image : ""
  out.stored_image = ""
  out.bodyRich = Markup.render(out.body)
  out.bodyLine = Markup.oneLine(out.body)
  out.groupKey = Markup.regroup(out)
  return out
}

function restored(entry) {
  if (!entry || !entry.key) return null
  var row = normalise(entry)
  // The persistence allowlist drops link/meeting/phone on write -
  // deliberately: a stored notification is bounded source text, not a bundle
  // of pre-authorized capabilities a future restore should get to assert. So
  // they are recomputed here from the persisted summary/body with today's
  // detectors, and normalise() re-validates the result (the link, in
  // particular, through today's Security.js policy) exactly as it would for a
  // freshly-arrived notification. Never derives a code/OTP from restored
  // text: if the original write redacted a secret, the persisted body is
  // "[redacted]" and there is nothing in it to find.
  var found = Detect.scan(row.summary, row.body)
  row.link = found.link
  row.meeting = found.meeting
  row.phone = found.phone
  row = normalise(row)
  row.duration = row.urgency === 2 ? 0 : RESTORE_GRACE
  row.restored = true
  return row
}

function parseList(text) {
  try {
    if (String(text || "").length > 100 * Security.MAX_HISTORY_ENTRY_BYTES) return []
    var value = JSON.parse(String(text || "[]"))
    if (!Array.isArray(value)) return []
    value = value.slice(0, 100)
    for (var i = 0; i < value.length; i++) value[i] = normalise(revive(value[i]))
    return value
  } catch (e) {
    return []
  }
}

// A sender that hands over raw pixels rather than an icon name gets an
// "image://qsimage/12/1" handle, which lives inside the running shell and dies
// with it. Read back tomorrow it is a broken-image box - and worse, it looked
// like the sender had provided a picture, so no icon was ever looked up.
// Dropping the dead handle puts those rows back in the queue for a real icon.
function revive(row) {
  if (row && String(row.image || "").indexOf("image://") === 0) row.image = ""
  return row
}

// Persistence is a separate boundary. A secret-bearing notification keeps only
// a placeholder: encoded variants, URLs and sender metadata cannot leak it.
function sanitiseForPersistence(row) {
  var out = normalise(row)
  // Preview text keeps literal markup. Strip it for detection so long attributes
  // cannot push a code outside the keyword window in a legacy/raw-only entry.
  var secret = out.codes || out.code || Detect.codes(
      Markup.decodeEntities(out.summary + " " + out.rawBody + " " + out.body)
        .replace(/<[^>]+>/g, " ").replace(/\s+/g, " ").trim()).length
  if (secret) {
    for (var k in SHAPE) if (typeof SHAPE[k] === "string" && k !== "key") out[k] = ""
    out.summary = N_("Verification notification")
    out.body = N_("[redacted]")
    out.rawBody = out.body
    out.bodyLine = out.body
    out.bodyRich = out.body
  }
  out.replyPath = ""; out.replyTo = ""; out.image = ""; out.stored_image = ""
  return out
}

// ------------------------------------------------------------ the disk store
//
// What upstream's Python store kept, now kept by Service.qml in two JSON files
// under $HASEEN_USER_STATE/pager/: live.json (what was on screen, restored
// after a shell restart) and history.json (closed notifications, newest last).
// The functions below are the store's rules; the files are only ever written
// with their output.

var HISTORY_MAX = 100
var LIVE_MAX = 100
var HISTORY_HOURS = [0, 1, 24, 168]
// Closing reasons that mean "this never reached the screen".
var HELD_REASONS = ["snoozed", "silenced"]
// The only fields that reach the disk. Rich text, actions, image handles and
// reply paths are reconstructed or dropped; code flags never leave memory.
var DISK_FIELDS = ["key", "originalId", "senderPid", "app", "appIcon", "summary",
                   "body", "rawBody", "bodyLine", "source", "groupKey", "urgency",
                   "expireTimeout", "duration", "ts", "closed_ts", "closed_reason"]

function forDisk(row) {
  var clean = sanitiseForPersistence(row)
  var out = {}
  for (var i = 0; i < DISK_FIELDS.length; i++) {
    var k = DISK_FIELDS[i]
    var v = k === "closed_ts" || k === "closed_reason" ? (row ? row[k] : undefined) : clean[k]
    if (typeof v === "string" || typeof v === "boolean" || (typeof v === "number" && isFinite(v)))
      out[k] = v
  }
  if (out.closed_reason !== undefined) out.closed_reason = String(out.closed_reason).slice(0, 32)
  return out
}

function retentionHours(hours) {
  var h = Number(hours)
  return HISTORY_HOURS.indexOf(h) >= 0 ? h : 24
}

// Oldest first in, oldest first out: drop anything past its age, then keep
// the newest HISTORY_MAX. A retention of 0 keeps nothing.
function trimHistory(entries, hours, nowSeconds) {
  var h = retentionHours(hours)
  if (!h || !Array.isArray(entries)) return []
  var cutoff = nowSeconds - h * 3600
  var kept = entries.filter(function(e) {
    return e && typeof e === "object" && Number(e.closed_ts || 0) >= cutoff
  })
  return kept.slice(Math.max(0, kept.length - HISTORY_MAX))
}

// Append one closed row. Returns the new list (oldest first). A key that
// closes again replaces its held row: a muted notification the sender keeps
// updating (replaces_id, same key) is still one notification.
function closeInto(entries, row, reason, hours, nowSeconds) {
  if (!row || !retentionHours(hours)) return trimHistory(entries, hours, nowSeconds)
  var entry = {}
  for (var k in row) entry[k] = row[k]
  entry.closed_ts = nowSeconds
  entry.closed_reason = String(reason || "")
  var key = String(row.key || "")
  var kept = (entries || []).filter(function(e) {
    return !(key && e && String(e.key || "") === key
      && HELD_REASONS.indexOf(String(e.closed_reason || "")) >= 0)
  })
  return trimHistory(kept.concat([forDisk(entry)]), hours, nowSeconds)
}

// Newest first, at most `limit`, optionally only what was held back.
function newest(entries, limit, heldOnly) {
  var out = []
  for (var i = (entries || []).length - 1; i >= 0 && out.length < limit; i--) {
    var e = entries[i]
    if (heldOnly && HELD_REASONS.indexOf(String(e.closed_reason || "")) < 0) continue
    out.push(e)
  }
  return out
}

function forgetHeld(entries) {
  return (entries || []).filter(function(e) {
    return HELD_REASONS.indexOf(String(e.closed_reason || "")) < 0
  })
}

// The live set, oldest first, capped: floods cannot grow the file forever.
function putLive(live, row) {
  var key = String(row && row.key || "")
  if (!/^[A-Za-z0-9_-]{1,120}$/.test(key)) return live || []
  var out = (live || []).filter(function(e) { return e.key !== key })
  // haseen (plan 234): a transient notification is never kept, whoever asks.
  if (row.transient === true) return out
  out.push(forDisk(row))
  return out.slice(Math.max(0, out.length - LIVE_MAX))
}

function dropLive(live, key) {
  return (live || []).filter(function(e) { return e.key !== key })
}

// Parse one of the files, tolerating absence and damage: a broken file is an
// empty one, never a crash or a partially trusted list.
function parseFile(text) {
  try {
    if (String(text || "").length > (HISTORY_MAX + 1) * Security.MAX_HISTORY_ENTRY_BYTES) return []
    var value = JSON.parse(String(text || "[]"))
    if (!Array.isArray(value)) return []
    return value.filter(function(e) { return e && typeof e === "object" && !Array.isArray(e) })
      .slice(-HISTORY_MAX).map(forDisk)
  } catch (e) {
    return []
  }
}
