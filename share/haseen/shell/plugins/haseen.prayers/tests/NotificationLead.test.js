// Advance reminders follow the accent lead (plan 229, upstream OmaPrayers
// 2.4.0), unless shell.json still holds the older notifyBeforeMinutes, which
// haseen keeps honouring where upstream ignores it. Adapted from OmaPrayers' tests/NotificationLead.test.js at
// omaprayers@4a4ae4e (MIT, Copyright (c) 2026 Salem Sayed; see ../LICENSE).
// Upstream runs Panel.qml's tick; here the engine and notifier live in
// Service.qml, so its real settings bindings and tick() run under a
// controlled clock.
const assert = require("node:assert/strict")
const { readFileSync } = require("node:fs")
const path = require("node:path")
const test = require("node:test")
const vm = require("node:vm")
const requireQmlJs = require("./qml-js-loader.js")
const Model = requireQmlJs(path.join(__dirname, "..", "Model.js"), module)
const service = readFileSync(path.join(__dirname, "..", "Service.qml"), "utf8")
const manifest = require("../manifest.json")
const prayerAt = Date.parse("2026-08-14T13:00:00+03:00")

function createService(settings = {}) {
  let now = prayerAt - 121 * 60_000
  const queued = []
  const context = vm.createContext({
    Model,
    root: { now: () => now, recompute() {}, refresh() {} },
    setting: (key, fallback) => settings[key] ?? fallback,
    previousTickEpoch: now,
    nowTick: null,
    istijabahWindow: { enabled: false, leadMinutes: 60, repeatMinutes: 0 },
    schedule: { days: [{ date: "2026-08-14", timings: { Dhuhr: {
      at: new Date(prayerAt).toISOString(), time: "13:00"
    } } }] },
    queueNotifications: events => queued.push(...events)
  })
  for (const match of service.matchAll(/^    readonly property (?:int|bool) (\w+): (.+)$/gm)) {
    const [, name, expression] = match
    Object.defineProperty(context, name, {
      get: () => vm.runInContext(expression, context)
    })
  }
  const tick = service.match(/    function tick\(\): void \{[\s\S]*?\n    \}/)
  assert.ok(tick, "Service.qml defines tick")
  vm.runInContext(tick[0].replace("tick(): void", "tick()"), context)
  return {
    queued,
    tick(at) { now = at; context.tick() }
  }
}

for (const lead of [5, 15, 20, 60, 120]) {
  test(`one advance reminder at the ${lead}-minute accent lead`, () => {
    const svc = createService({ notifications: true, highlightBeforeMinutes: lead })
    const boundary = prayerAt - lead * 60_000
    svc.tick(boundary - 1)
    assert.equal(svc.queued.length, 0)
    svc.tick(boundary)
    assert.equal(svc.queued.length, 1)
    assert.equal(svc.queued[0].kind, "before")
    assert.equal(svc.queued[0].minutes, lead)
    assert.equal(svc.queued[0].triggerEpoch, boundary)
    svc.tick(boundary + 1)
    if (lead > 10) svc.tick(prayerAt - 10 * 60_000)
    assert.equal(svc.queued.length, 1, "no repeat or legacy 10-minute reminder")
    svc.tick(prayerAt)
    assert.deepEqual(svc.queued.map(event => event.kind), ["before", "at"])
  })
}

test("without a saved reminder lead, the default reminder uses the manifest's accent lead", () => {
  const svc = createService({ notifications: true })
  const lead = manifest.settings.highlightBeforeMinutes.default
  svc.tick(prayerAt - lead * 60_000 - 1)
  svc.tick(prayerAt - lead * 60_000)
  assert.equal(svc.queued.length, 1)
  assert.equal(svc.queued[0].minutes, lead)
})

// The plugin host merges manifest defaults into the settings it hands the
// service (Plugins.settingsFor), so the legacy key reaches it only when the
// user saved it, which is what lets a saved value be told from no value.
test("the manifest does not declare the legacy reminder lead, so only a saved one is seen", () => {
  assert.equal(manifest.settings.notifyBeforeMinutes, undefined)
  assert.match(manifest.settings.highlightBeforeMinutes.description, /notifyBeforeMinutes/)
})

for (const legacy of [10, 30]) {
  test(`a saved notifyBeforeMinutes of ${legacy} keeps its reminder time over the accent lead`, () => {
    const svc = createService({ notifications: true, highlightBeforeMinutes: 15, notifyBeforeMinutes: legacy })
    svc.tick(prayerAt - legacy * 60_000 - 1)
    assert.equal(svc.queued.length, 0)
    svc.tick(prayerAt - legacy * 60_000)
    assert.equal(svc.queued.length, 1)
    assert.equal(svc.queued[0].minutes, legacy)
    svc.tick(prayerAt - 15 * 60_000 + 1)
    assert.equal(svc.queued.length, 1, "no second reminder at the accent lead")
  })
}

test("a saved notifyBeforeMinutes of 0 sends no advance reminder", () => {
  const svc = createService({ notifications: true, highlightBeforeMinutes: 15, notifyBeforeMinutes: 0 })
  svc.tick(prayerAt - 15 * 60_000)
  svc.tick(prayerAt - 1)
  assert.equal(svc.queued.length, 0)
  svc.tick(prayerAt)
  assert.deepEqual(svc.queued.map(event => event.kind), ["at"])
})

test("accent lead 0 with a saved notifyBeforeMinutes still sends that reminder", () => {
  const svc = createService({ notifications: true, highlightBeforeMinutes: 0, notifyBeforeMinutes: 10 })
  svc.tick(prayerAt - 10 * 60_000)
  assert.equal(svc.queued.length, 1)
  assert.equal(svc.queued[0].minutes, 10)
})

test("accent lead Off, with no saved reminder lead, keeps prayer-time notifications", () => {
  const svc = createService({ notifications: true, highlightBeforeMinutes: 0 })
  svc.tick(prayerAt - 10 * 60_000)
  svc.tick(prayerAt - 1)
  assert.equal(svc.queued.length, 0)
  svc.tick(prayerAt)
  assert.deepEqual(svc.queued.map(event => event.kind), ["at"])
})

test("notifications disabled suppresses both reminders", () => {
  const svc = createService({ notifications: false, highlightBeforeMinutes: 20 })
  svc.tick(prayerAt - 20 * 60_000)
  svc.tick(prayerAt)
  assert.equal(svc.queued.length, 0)
})

test("changing the accent lead updates the running service's reminder timing", () => {
  const settings = { notifications: true, highlightBeforeMinutes: 15 }
  const svc = createService(settings)
  svc.tick(prayerAt - 30 * 60_000)
  settings.highlightBeforeMinutes = 20
  svc.tick(prayerAt - 20 * 60_000)
  assert.equal(svc.queued.length, 1)
  assert.equal(svc.queued[0].minutes, 20)
})
