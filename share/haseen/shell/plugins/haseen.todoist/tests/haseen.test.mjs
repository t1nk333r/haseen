import { test } from "node:test"
import assert from "node:assert/strict"
import { readFileSync } from "node:fs"
import vm from "node:vm"

// The helpers haseen added to Model.js (plan 097): request paths, the settings
// reader, quick-add text, priority tones and the Today section headers. Run
// as model.test.mjs runs upstream's: Model.js in a vm, globals read back.
const source = readFileSync(new URL("../Model.js", import.meta.url), "utf8")
const ctx = vm.createContext({})
vm.runInNewContext(source + "\nthis.M = this", ctx)
const M = ctx.M
const plain = value => JSON.parse(JSON.stringify(value))

test("taskListPath: a path under /api/v1, one per view, paged at 200", () => {
  assert.equal(M.taskListPath("all", "", ""), "tasks?limit=200")
  assert.equal(M.taskListPath("today", "", ""), "tasks/filter?query=today%20%7C%20overdue&lang=en&limit=200")
  assert.equal(M.taskListPath("inbox", "", "c1"), "tasks/filter?query=%23Inbox&lang=en&limit=200&cursor=c1")
  assert.equal(M.taskListPath("custom", "#Work & p1", ""), "tasks/filter?query=%23Work%20%26%20p1&lang=en&limit=200")
  // An emptied filter falls back to the default view, as upstream's field does.
  assert.equal(M.taskListPath("custom", "  ", ""), M.taskListPath("today", "", ""))
  // Never a scheme or host: haseen-todoist.sh adds those, and refuses them.
  for (const view of ["all", "today", "inbox", "custom"])
    assert.doesNotMatch(M.taskListPath(view, "a/../b", "x y"), /^[a-z]+:|\/\/|\s/)
})

test("readSettings: preferences with bounds, and only whether a token exists", () => {
  const s = plain(M.readSettings(JSON.stringify({ apiToken: "secret", filter: "#Work", quickView: "inbox", barCountMode: "all", panelWidth: 9000, panelHeight: 10, showTaskMeta: true, keybind: "SUPER + Y" })))
  assert.deepEqual(s, { hasToken: true, filterQuery: "#Work", quickView: "inbox", barCountMode: "all", panelWidth: 700, panelHeight: 240, showTaskMeta: true })
  assert.ok(!JSON.stringify(s).includes("secret"), "the token itself is never returned")
  assert.deepEqual(plain(M.readSettings("")), { hasToken: false, filterQuery: "today | overdue", quickView: "today", barCountMode: "hide", panelWidth: 340, panelHeight: 480, showTaskMeta: false })
  // Off unless the file says true (plan 228): rows look as they did before.
  assert.equal(M.readSettings('{"showTaskMeta":"yes"}').showTaskMeta, false)
  assert.equal(M.readSettings('{"apiToken":"   "}').hasToken, false, "a blank token is no token")
  assert.equal(M.readSettings('{"quickView":"bogus","barCountMode":7}').quickView, "today")
  assert.equal(M.readSettings("{not json").hasToken, false)
  assert.equal(M.readSettings("[1,2]").panelWidth, 340)
})

test("quickAddText: due today unless the text names a date", () => {
  assert.equal(M.quickAddText("  buy milk "), "buy milk today")
  assert.equal(M.quickAddText("call Sam tomorrow 9am"), "call Sam tomorrow 9am")
  assert.equal(M.quickAddText("report {friday}"), "report {friday}")
  assert.equal(M.quickAddText("   "), "")
})

test("priorityTone: p1 urgent, p2 warning, p3 accent, p4 plain", () => {
  assert.deepEqual([4, 3, 2, 1, undefined].map(p => M.priorityTone(p)), ["urgent", "warning", "accent", "", ""])
})

test("sectionTitle: OVERDUE and TODAY headers on the Today view only", () => {
  const tasks = [
    { id: "1", due: { date: "2001-01-01" } },
    { id: "2", due: { date: "2001-01-02" } },
    { id: "3", due: { date: "2999-01-01" } }
  ]
  assert.equal(M.sectionTitle(tasks, 0, "today"), "OVERDUE · 2")
  assert.equal(M.sectionTitle(tasks, 1, "today"), "")
  assert.equal(M.sectionTitle(tasks, 2, "today"), "TODAY · 1")
  assert.equal(M.sectionTitle(tasks, 0, "all"), "")
  assert.equal(M.sectionTitle(tasks, 5, "today"), "")
})

// ---- Upstream 1.15-1.16 (plan 228) ------------------------------------------

test("taskMetaLabel: #Project then @labels, either part may be missing", () => {
  assert.equal(M.taskMetaLabel({ labels: ["errand", "PM 🇿🇦"] }, "Home"), "#Home  @errand  @PM 🇿🇦")
  assert.equal(M.taskMetaLabel({ labels: [] }, "Home"), "#Home")
  assert.equal(M.taskMetaLabel({ labels: ["errand"] }, ""), "@errand")
  assert.equal(M.taskMetaLabel({}, undefined), "")
  assert.equal(M.taskMetaLabel(null, "Home"), "")
})

test("projectNamesById: id to name from a /projects page, nameless rows skipped", () => {
  assert.deepEqual(plain(M.projectNamesById([{ id: "p1", name: "Home" }, { id: "p2", name: "Work" }, { id: "p3" }, null])), { p1: "Home", p2: "Work" })
  assert.deepEqual(plain(M.projectNamesById(undefined)), {})
})

test("labelNames: names from a /labels page", () => {
  assert.deepEqual(plain(M.labelNames([{ name: "errand" }, { id: "x" }, { name: "PM 🇿🇦" }])), ["errand", "PM 🇿🇦"])
  assert.deepEqual(plain(M.labelNames(null)), [])
})

test("quickAddMentionsLabel: only an @ that starts a word", () => {
  assert.equal(M.quickAddMentionsLabel("pay rent @err"), true)
  assert.equal(M.quickAddMentionsLabel("@home sweep"), true)
  assert.equal(M.quickAddMentionsLabel("mail me@example.org"), false)
  assert.equal(M.quickAddMentionsLabel("a lone @ sign"), false)
})

test("resolveQuickAddLabels: exact name first, then a prefix, case-insensitive", () => {
  const names = ["errands", "Errand", "PM 🇿🇦", "work"]
  assert.deepEqual(plain(M.resolveQuickAddLabels("pay rent @errand", names)), { text: "pay rent", labels: ["Errand"] })
  assert.deepEqual(plain(M.resolveQuickAddLabels("pay rent @err", names)), { text: "pay rent", labels: ["errands"] })
  // A name with a space: the prefix finds it, and the whole name typed out is
  // taken out of the text word by word.
  assert.deepEqual(plain(M.resolveQuickAddLabels("call @pm tomorrow", names)), { text: "call tomorrow", labels: ["PM 🇿🇦"] })
  assert.deepEqual(plain(M.resolveQuickAddLabels("call @PM 🇿🇦 tomorrow", names)), { text: "call tomorrow", labels: ["PM 🇿🇦"] })
  // Unmatched words stay for Todoist's own parser; a label named twice is set once.
  assert.deepEqual(plain(M.resolveQuickAddLabels("x @nope @work @WORK p1", names)), { text: "x @nope p1", labels: ["work"] })
  assert.deepEqual(plain(M.resolveQuickAddLabels("x @work", [])), { text: "x @work", labels: [] })
})

test("mergeLabels: the task's own labels, then the matched ones not already set", () => {
  assert.deepEqual(plain(M.mergeLabels(["a"], ["b", "a"])), ["a", "b"])
  assert.deepEqual(plain(M.mergeLabels(undefined, ["b"])), ["b"])
})
