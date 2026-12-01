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
function usage(text, tx, nowMs) {
    const t = tx || ENGLISH;
    let r;
    try {
        r = JSON.parse(String(text || ""));
    } catch (e) {
        return null;
    }
    if (!r || typeof r !== "object")
        return null;
    const name = String(r.name || r.id || "");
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
            signedIn: r.signedIn === true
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
        parts.push(row.active ? t.tr(N_("in use")) : t.tr(N_("click to use")));
        if (row.plan !== "")
            parts.push(row.plan);
        if (!row.signedIn)
            parts.push(t.tr(N_("signed out")));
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

// offers(text) — `haseen agent add --list --json` as the picker's two
// blocks: {subscription: [...], payg: [...]}, each entry {id, name, source}.
function offers(text) {
    let data = [];
    try {
        data = JSON.parse(String(text || "[]"));
    } catch (e) {
        data = [];
    }
    const out = {subscription: [], payg: []};
    for (const o of Array.isArray(data) ? data : []) {
        if (!o || String(o.id || "") === "" || !(o.section in out))
            continue;
        out[o.section].push({
            id: String(o.id),
            name: String(o.name || o.id),
            source: String(o.source || ""),
            installed: o.source === "installed"
        });
    }
    return out;
}

// pickCommand(cli, id) — an entry in "Add an agent": haseen's add in the
// floating terminal, where the package install's password prompt and the
// sign-in run; the panel closes, as the launcher does.
function pickCommand(cli, id) {
    return [String(cli), "config", "terminal", "--", String(cli), "agent", "add", String(id)];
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
