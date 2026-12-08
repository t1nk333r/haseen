.pragma library

// Row logic for haseen.agents: the TSV agents-list.sh prints turned into the
// lines the panel draws. Pure, so tests run it headless.

// Interface strings stay English here and are translated where QML shows
// them: the panel passes I18n's tr and tn as `tx` ({tr, tn}); without it the
// text is English. N_ and N_n mark the strings for tools/i18n.py (plan 109).
function N_(text) { return text; }
function N_n(singular, plural) { return plural; }

// %1..%9 replaced by args, in one pass.
function fill(text, args) {
    return String(text).replace(/%([1-9])/g, (whole, digit) => args[digit - 1] === undefined ? whole : String(args[digit - 1]));
}

const ENGLISH = {
    tr: (text, ...args) => fill(text, args),
    tn: (singular, plural, count, ...args) => fill(count === 1 ? singular : plural, [count].concat(args))
};

// "pid \t name \t seconds \t cwd" per line. Longest-running first, so the
// session that has been working all afternoon is at the top.
function parse(text, home) {
    const rows = [];
    for (const line of String(text || "").split("\n")) {
        if (line.trim() === "")
            continue;
        const parts = line.split("\t");
        const pid = parseInt(parts[0], 10);
        const name = String(parts[1] || "").trim();
        if (!(pid > 0) || name === "")
            continue;
        const seconds = parseInt(parts[2], 10);
        const cwd = String(parts[3] || "").trim();
        rows.push({
            pid: pid,
            name: name,
            seconds: seconds > 0 ? seconds : 0,
            cwd: cwd,
            project: project(cwd),
            where: shorten(cwd, home)
        });
    }
    rows.sort((a, b) => b.seconds - a.seconds || a.pid - b.pid);
    return rows;
}

// The directory the agent works in, which is the project as far as the panel
// is concerned.
function project(cwd) {
    const parts = String(cwd || "").split("/").filter(p => p !== "");
    return parts.length > 0 ? parts[parts.length - 1] : "";
}

function shorten(cwd, home) {
    const path = String(cwd || "");
    const base = String(home || "");
    if (base !== "" && (path === base || path.startsWith(base + "/")))
        return "~" + path.slice(base.length);
    return path;
}

// "45s", "12m", "3h 07m", "2d 4h".
function duration(seconds, tx) {
    const t = tx || ENGLISH;
    const total = Math.max(0, Math.round(Number(seconds) || 0));
    if (total < 60)
        return t.tr(N_("%1s"), total);
    const minutes = Math.floor(total / 60);
    if (minutes < 60)
        return t.tr(N_("%1m"), minutes);
    const hours = Math.floor(minutes / 60);
    if (hours < 24)
        return t.tr(N_("%1h %2m"), hours, ("0" + (minutes % 60)).slice(-2));
    return t.tr(N_("%1d %2h"), Math.floor(hours / 24), hours % 24);
}

// The line under the title: what is running, in how many projects.
function summary(rows, tx) {
    const t = tx || ENGLISH;
    const list = Array.isArray(rows) ? rows : [];
    if (list.length === 0)
        return t.tr(N_("nothing running"));
    const projects = {};
    for (const row of list)
        projects[row.cwd || row.pid] = true;
    const count = Object.keys(projects).length;
    return t.tn("%1 agent", N_n("%1 agent", "%1 agents"), list.length) + " · " + t.tn("%1 project", N_n("%1 project", "%1 projects"), count);
}

// The limits of one account, or of a record, as a detail line: each window's
// percent, then the status the collector gave.
function limitsLine(limits, status, t) {
    const parts = (Array.isArray(limits) ? limits : []).filter(l => l && typeof l.percent === "number").map(l => String(l.label || l.title || t.tr(N_("limit"))) + " " + Math.round(l.percent * 100) + "%");
    const text = String(status || "");
    return parts.concat(text === "" ? [] : [text]);
}

// One usage record (omarchy-agent-usage-update writes them) as the line the
// usage section draws, or null when the record says nothing yet. A record
// that lists several accounts (plan 146: the Claude collector probes each)
// draws one line per account instead, the one in use first; numbers kept
// past a failed check say how old they are. `nowMs` defaults to the clock.
// `id` is the record's file name less .json, which names a record that
// names nothing itself (usageName).
function usage(text, tx, nowMs, id) {
    const t = tx || ENGLISH;
    let r;
    try {
        r = JSON.parse(String(text || ""));
    } catch (e) {
        return null;
    }
    if (!r || typeof r !== "object")
        return null;
    const name = String(r.name || "") || usageName(id || r.id);
    const list = Array.isArray(r.accounts) ? r.accounts.filter(a => a && typeof a === "object" && String(a.id || "") !== "") : [];
    if (list.length >= 2) {
        const now = typeof nowMs === "number" ? nowMs : Date.now();
        const ordered = list.filter(a => a.active === true).concat(list.filter(a => a.active !== true));
        return {
            name: name,
            detail: "",
            accounts: ordered.map(a => {
                const parts = limitsLine(a.limits, a.usageStatusText, t);
                const fetched = Number(a.fetchedAt) || 0;
                if (a.stale === true && fetched > 0)
                    parts.push(t.tr(N_("checked %1 ago"), duration((now - fetched) / 1000, t)));
                return {
                    label: String(a.label || a.id),
                    active: a.active === true,
                    detail: parts.length > 0 ? parts.join(" · ") : t.tr(N_("Not checked yet"))
                };
            })
        };
    }
    // Both are facts about the same account ("1.5k requests · 9.4M tokens ·
    // $4.75" beside its fullest quota windows), so neither hides the other;
    // the row elides what does not fit.
    const detail = limitsLine(r.limits, r.usageStatusText, t).join(" · ");
    if (detail === "")
        return null;
    const account = r.account && r.account.label ? String(r.account.label) : "";
    return {
        name: name + (account !== "" ? " · " + account : ""),
        detail: detail,
        accounts: []
    };
}

// The records the usage section draws first, in this order, and what each is
// called when it names nothing: Omarchy's five collectors and haseen's
// CLIProxyAPI (plan 124). Every other record in the directory follows them
// (plan 246): where Omarchy is installed its passthrough collectors write
// copilot, opencode, openrouter and the rest there too.
const USAGE_FIRST = ["claude", "codex", "grok", "kimi", "fireworks", "cpa"];
const USAGE_NAMES = {
    claude: "Claude",
    codex: "Codex",
    grok: "Grok",
    kimi: "Kimi",
    fireworks: "Fireworks",
    cpa: "CLIProxyAPI"
};

// usageRecords(files) — the record ids the usage section draws, from the
// directory's file names: the known six first in their order, then the rest
// by name. Only NAME.json counts; a collector's half-written .NAME.XXXXXX is
// hidden and skipped.
function usageRecords(files) {
    const ids = [];
    for (const file of Array.isArray(files) ? files : []) {
        const match = /^([^./][^/]*)\.json$/.exec(String(file));
        if (match && ids.indexOf(match[1]) < 0)
            ids.push(match[1]);
    }
    return USAGE_FIRST.filter(id => ids.indexOf(id) >= 0).concat(ids.filter(id => USAGE_FIRST.indexOf(id) < 0).sort());
}

// usageName(id) — what a record that names nothing is called: a known one's
// label, else its id in words ("open-router" is "Open Router").
function usageName(id) {
    const key = String(id || "");
    if (Object.prototype.hasOwnProperty.call(USAGE_NAMES, key))
        return USAGE_NAMES[key];
    return key.split(/[-_.\s]+/).filter(w => w !== "").map(w => w.charAt(0).toUpperCase() + w.slice(1)).join(" ");
}

// The agents list (plan 205): `haseen agent list --json` as the rows the
// panel draws, in the saved order. A row is {key, id, kind, name, label,
// plan, detail, default, installed, provider, account, active, signedIn};
// kind is subscription, payg or harness, and from plan 206 local. Display
// fields only: the command never prints a credential.
function agents(text) {
    let data = [];
    try {
        data = JSON.parse(String(text || "[]"));
    } catch (e) {
        return [];
    }
    const rows = [];
    for (const r of Array.isArray(data) ? data : []) {
        if (!r || String(r.key || "") === "" || String(r.id || "") === "")
            continue;
        rows.push({
            key: String(r.key),
            id: String(r.id),
            kind: String(r.kind || "harness"),
            name: String(r.name || r.id),
            label: String(r.label || ""),
            plan: String(r.plan || ""),
            detail: String(r.detail || ""),
            default: r.default === true,
            installed: r.installed !== false,
            provider: String(r.provider || ""),
            account: String(r.account || ""),
            active: r.active === true,
            signedIn: r.signedIn === true,
            recipe: String(r.recipe || ""),
            vendor: String(r.vendor || "")
        });
    }
    return rows;
}

// The glyph a row or a picker entry is drawn with: Nerd Font marks for the
// kind, never a provider's logo (plan 205: Omarchy's assets are vendors'
// trademarks, drawn in fixed colours).
const GLYPHS = {
    subscription: "\uee0d",
    payg: "\uf09d",
    harness: "\uf120",
    local: "\uf2db"
};

function glyph(kind) {
    return GLYPHS[kind] || GLYPHS.harness;
}

// title(row) — "Claude", or "Claude · Work" for an account row.
function title(row) {
    if (!row)
        return "";
    return row.label !== "" ? row.name + " · " + row.label : row.name;
}

// detailText(row, tx) — the line under a row's name: for an account, whether
// it is in use, its plan and a lapsed sign-in; else what the list said (the
// providers OpenCode holds a key for), or the kind when it said nothing.
function detailText(row, tx) {
    const t = tx || ENGLISH;
    if (!row)
        return "";
    const parts = [];
    if (row.account !== "") {
        // A click on a signed-out account signs it in again (plan 246).
        if (row.active)
            parts.push(t.tr(N_("in use")));
        else if (row.signedIn)
            parts.push(t.tr(N_("click to use")));
        if (row.plan !== "")
            parts.push(row.plan);
        if (!row.signedIn)
            parts.push(t.tr(N_("signed out, click to sign in again")));
    } else if (!row.installed) {
        parts.push(t.tr(N_("not installed")));
    } else if (row.detail !== "") {
        parts.push(row.detail);
    }
    if (parts.length === 0) {
        if (row.kind === "subscription")
            parts.push(t.tr(N_("Subscription")));
        else if (row.kind === "payg")
            parts.push(t.tr(N_("Pay as you go")));
        else if (row.kind === "local")
            parts.push(t.tr(N_("Local model")));
        else
            parts.push(t.tr(N_("Agent")));
    }
    return parts.join(" · ");
}

// moved(rows, index, delta) — the keys in their new order after the row at
// index moves delta places (-1 up, +1 down), or [] when it cannot move.
function moved(rows, index, delta) {
    const list = Array.isArray(rows) ? rows.map(r => r.key) : [];
    const to = index + delta;
    if (index < 0 || index >= list.length || to < 0 || to >= list.length || delta === 0)
        return [];
    const key = list.splice(index, 1)[0];
    list.splice(to, 0, key);
    return list;
}

// orderCommand(cli, keys) — saves the order: `haseen agent order KEY...`.
function orderCommand(cli, keys) {
    const list = Array.isArray(keys) ? keys.map(k => String(k)) : [];
    return list.length === 0 ? [] : [String(cli), "agent", "order"].concat(list);
}

// starCommand(cli, row) — the star: the row becomes the default agent
// without starting (`haseen agent default`); [] for the default already.
function starCommand(cli, row) {
    if (!row || row.default)
        return [];
    return [String(cli), "agent", "default", row.key];
}

// useCommand(cli, row) — a click on an account row: new sessions start as
// it (plan 108's `haseen agent account use`); [] for any other row, or the
// account in use already.
function useCommand(cli, row) {
    if (!row || row.account === "" || row.active)
        return [];
    return [String(cli), "agent", "account", "use", row.provider, row.account];
}

// startCommand(cli, row) — the terminal button: that agent, unattended, in a
// terminal of its own (`haseen agent start KEY`, which opens one itself).
function startCommand(cli, row) {
    if (!row || !row.installed)
        return [];
    return [String(cli), "agent", "start", row.key];
}

// reauthCommand(cli, row) — a signed-out account's click or Enter (plan
// 246): the CLI's own login for that account again, on this machine, in
// haseen's floating terminal (`haseen agent account add PROVIDER --reauth
// ID`), as Omarchy's panel signs one in again (signInAgain,
// agents/Panel.qml@v4.6.0-rc2:1444-1449). Nothing is copied anywhere. []
// for any other row.
function reauthCommand(cli, row) {
    if (!row || String(row.account || "") === "" || row.signedIn)
        return [];
    return [String(cli), "config", "terminal", "--", String(cli), "agent", "account", "add", String(row.provider), "--reauth", String(row.account)];
}

// openCommand(cli, row) — a click on an account that opens a window instead
// of switching (plan 246): a signed-out one signs in again, and the one in
// use starts a new session as it (startCommand). [] for the rest, which
// useCommand switches to.
function openCommand(cli, row) {
    if (!row || String(row.account || "") === "")
        return [];
    if (!row.signedIn)
        return reauthCommand(cli, row);
    return row.active ? startCommand(cli, row) : [];
}

// "Make something cool": Omarchy's Theme and Plugin starters. Its App and
// Game need Omarchy's Studio and Game Vibes, which haseen does not ship.
const MAKE = [
    {id: "theme", label: N_("Theme"), glyph: "\uf1fc"},
    {id: "plugin", label: N_("Plugin"), glyph: "\uf12e"}
];

// makeCommand(cli, id) — the default agent on making one (`haseen agent
// make`), in the agent's own terminal.
function makeCommand(cli, id) {
    return [String(cli), "agent", "make", String(id)];
}

// instructionsCommand(cli) — the instructions button: the shared
// ~/.agents/AGENTS.md, created or linked only where nothing is, then opened
// in the editor, in haseen's floating terminal.
function instructionsCommand(cli) {
    return [String(cli), "config", "terminal", "--", String(cli), "agent", "instructions", "--edit"];
}

// offers(text) — `haseen agent add --list --json` as the picker's blocks:
// {subscription: [...], payg: [...], local: [...]}, each entry {id, name,
// source, installed}; a local one also {best, detail, short, reason}, where
// short is {needs, free} (GiB) when the memory free now cannot start it, and
// reason says why local models cannot be set up here at all (plan 206).
function offers(text) {
    let data = [];
    try {
        data = JSON.parse(String(text || "[]"));
    } catch (e) {
        data = [];
    }
    const out = {subscription: [], payg: [], local: []};
    for (const o of Array.isArray(data) ? data : []) {
        if (!o || String(o.id || "") === "" || !(o.section in out))
            continue;
        const entry = {
            id: String(o.id),
            name: String(o.name || o.id),
            source: String(o.source || ""),
            installed: o.source === "installed"
        };
        if (o.section === "local")
            Object.assign(entry, {
                best: o.best === true,
                detail: String(o.detail || ""),
                short: o.short && typeof o.short === "object" ? {needs: Number(o.short.needs), free: Number(o.short.free)} : null,
                reason: String(o.reason || "")
            });
        out[o.section].push(entry);
    }
    return out;
}

// pickCommand(cli, id) — an entry in "Add an agent": haseen's add in the
// floating terminal, where the package install's password prompt and the
// sign-in run; the panel closes, as the launcher does.
function pickCommand(cli, id) {
    return [String(cli), "config", "terminal", "--", String(cli), "agent", "add", String(id)];
}

// pickEntries(offers) — "Add an agent"'s entries in the order the page draws
// them (subscription, pay as you go, then local), for the keyboard's cursor
// (plan 235). A local model the memory free now cannot start, or one that
// cannot be set up here, is listed but cannot be chosen, as with the mouse.
function pickEntries(offers) {
    const o = offers || {};
    const out = [];
    for (const kind of ["subscription", "payg", "local"])
        for (const e of Array.isArray(o[kind]) ? o[kind] : [])
            out.push({id: String(e.id), kind: kind, choosable: kind !== "local" || (String(e.reason || "") === "" && !e.short)});
    return out;
}

// pickStep(entries, cursor, delta) — the cursor delta entries on, skipping
// the ones that cannot be chosen; it stays put at either end.
function pickStep(entries, cursor, delta) {
    const list = Array.isArray(entries) ? entries : [];
    for (let i = cursor + delta; i >= 0 && i < list.length; i += delta)
        if (list[i].choosable)
            return i;
    return cursor;
}

// enterCommand(cli, row) — Enter on a line: the agent's terminal
// (startCommand), but haseen's add for the default agent whose CLI is gone
// ("not installed"), in the floating terminal, which says why when haseen
// cannot add it (plan 235), and the sign-in again for a signed-out account
// (plan 246), whose agent could not start.
function enterCommand(cli, row) {
    const reauth = reauthCommand(cli, row);
    if (reauth.length > 0)
        return reauth;
    if (row && !row.installed && String(row.account || "") === "" && row.kind !== "local")
        return pickCommand(cli, row.id);
    return startCommand(cli, row);
}

// renameCommand(cli, row, name) — the rename a typed name asks for, or []
// when it asks for nothing (blank, the label it already has, or a row that
// is not an account).
function renameCommand(cli, row, name) {
    const label = String(name || "").trim();
    if (!row || String(row.account || "") === "" || label === "" || label === String(row.label || ""))
        return [];
    return [String(cli), "agent", "account", "rename", String(row.provider), String(row.account), label];
}

// --- local models (plan 206) ---------------------------------------------------
// The panel follows the engine's status.json (omarchy-local-ai writes it
// under ~/.local/state/omarchy/agent-local/) while it is open, and draws each
// local model's state from it. Adapted from Omarchy
// shell/plugins/local-models/Models.qml and agents/Panel.qml@v4.6.0-rc2 (MIT,
// Copyright (c) David Heinemeier Hansson).

// The states the engine writes a model in (Models.qml@v4.6.0-rc2:20).
const LOCAL_UNITS = ["installing", "active", "activating", "inactive", "failed", "deactivating", "removing"];

// localStatus(text) — status.json when it is whole, else null: the caller
// keeps the last good copy, since a rewrite can leave it half written
// (Models.qml@v4.6.0-rc2:318-336).
function localStatus(text) {
    let parsed;
    try {
        parsed = JSON.parse(String(text || ""));
    } catch (e) {
        return null;
    }
    if (!parsed || typeof parsed !== "object" || Array.isArray(parsed))
        return null;
    const models = parsed.models;
    if (!models || typeof models !== "object" || Array.isArray(models))
        return null;
    for (const id in models) {
        const m = models[id];
        if (!m || typeof m !== "object" || m.recipe !== id || id === "" || LOCAL_UNITS.indexOf(m.unit) < 0)
            return null;
    }
    return parsed;
}

// localKey(status) — which coding models are set up: when it changes, the
// list runs again for their lines; a model only changing state does not.
function localKey(status) {
    const models = status && status.models ? status.models : {};
    return Object.keys(models).filter(id => String(models[id].kind || "text") === "text").sort().join("\n");
}

// localModel(status, recipe) — that model as status.json has it, or null.
function localModel(status, recipe) {
    const models = status && status.models ? status.models : {};
    return recipe && Object.prototype.hasOwnProperty.call(models, recipe) ? models[recipe] : null;
}

// rate(bytes) — a download's speed: "112 MB/s", "850 KB/s"; nothing for a
// speed that is not a finite number (1e999 parses to Infinity).
function rate(bytes) {
    const b = Number(bytes) || 0;
    if (!isFinite(b) || b <= 0)
        return "";
    if (b >= 1e9)
        return (b / 1e9).toFixed(1) + " GB/s";
    if (b >= 1e6)
        return Math.round(b / 1e6) + " MB/s";
    return Math.max(1, Math.round(b / 1e3)) + " KB/s";
}

// localMeter(model, pending, tx) — what a local model's line says under its
// name while something happens, or null when it is running or at rest
// (Omarchy's localMeter, agents/Panel.qml@v4.6.0-rc2:729-751):
//   {title, value, rate, error, logs}
// value is how far a download is (0..1), or -1 for none. pending is the
// button just pressed ("start", "stop", "update"), until the engine says
// what it is doing.
function localMeter(model, pending, tx) {
    const t = tx || ENGLISH;
    if (!model)
        return null;
    const install = model.install && typeof model.install === "object" ? model.install : {};
    const unit = String(model.unit || "");
    const meter = (title, extra) => Object.assign({title: title, value: -1, rate: "", error: false, logs: false}, extra || {});
    if (unit === "removing")
        return meter(t.tr(N_("Removing")));
    const error = String(model.error || "");
    if ((unit === "installing" && install.phase === "failed") || (["active", "activating", "deactivating"].indexOf(unit) < 0 && error !== ""))
        return meter(error !== "" ? error : t.tr(N_("Setting it up failed")), {error: true, logs: true});
    if ((unit === "inactive" || unit === "failed") && model.fits === false)
        return meter(t.tr(N_("Not enough memory to start it")), {error: true});
    if (unit === "installing" && install.phase === "dependencies")
        return meter(t.tr(N_("Installing Podman")));
    if (unit === "installing") {
        const total = Number(install.total_bytes) || 0;
        return meter(t.tr(N_("Downloading")), {value: total > 0 ? Math.min(1, (Number(install.done_bytes) || 0) / total) : 0, rate: rate(install.rate_bytes_s)});
    }
    if (model.updating === true || pending === "update")
        return meter(t.tr(N_("Updating")));
    if (unit === "activating" || (pending === "start" && unit !== "active"))
        return meter(t.tr(N_("Loading")));
    if (unit === "deactivating" || (pending === "stop" && unit === "active"))
        return meter(t.tr(N_("Stopping")));
    return null;
}

// localButtons(model, pending) — which of a local model's buttons apply now:
// play while it is stopped and fits, pause while it runs or loads, the
// terminal once it runs (agents/README.md@v4.6.0-rc2:49-52), update when the
// catalogue has a newer one, remove unless it is still being set up.
function localButtons(model, pending) {
    const unit = model ? String(model.unit || "") : "";
    const busy = pending !== undefined && pending !== null && pending !== "";
    const stopped = unit === "inactive" || unit === "failed";
    return {
        play: stopped && model.fits !== false && !busy,
        pause: (unit === "active" || unit === "activating") && !busy,
        open: unit === "active" && !busy,
        update: !!model && !!model.update && model.updating !== true && (stopped || unit === "active") && !busy,
        remove: !!model && unit !== "installing" && unit !== "removing"
    };
}

// localStopped(model) — a model at rest steps back: its name is muted.
function localStopped(model) {
    return !!model && (model.unit === "inactive" || model.unit === "failed");
}

// localCommand(cli, verb, recipe) — a local model's button: `haseen agent
// local start|stop|update RECIPE`, which acts through omarchy-models.
function localCommand(cli, verb, recipe) {
    if (["start", "stop", "update"].indexOf(verb) < 0 || String(recipe || "") === "")
        return [];
    return [String(cli), "agent", "local", String(verb), String(recipe)];
}

// localTerminalCommand(cli, verb, recipe) — remove (it asks first) and logs
// (then the failure is forgotten), in haseen's floating terminal.
function localTerminalCommand(cli, verb, recipe) {
    if (["remove", "logs"].indexOf(verb) < 0 || String(recipe || "") === "")
        return [];
    return [String(cli), "config", "terminal", "--", String(cli), "agent", "local", String(verb), String(recipe)];
}

// shortText(short, tx) — why a local model cannot be chosen: what it needs
// and what is free (agents/Panel.qml@v4.6.0-rc2:632-636).
function shortText(short, tx) {
    const t = tx || ENGLISH;
    if (!short || !(short.needs > short.free) || !(short.free >= 0))
        return t.tr(N_("Not enough memory to start it"));
    return t.tr(N_("Needs %1 GB of memory, %2 GB free"), Math.round(short.needs), short.free < 10 ? short.free.toFixed(1) : Math.round(short.free));
}
