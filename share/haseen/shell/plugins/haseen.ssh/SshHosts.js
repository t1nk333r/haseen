// SSH hosts in the launcher for haseen.ssh (plan 301): `/ssh` lists the
// Host aliases of ~/.ssh/config, the recently opened ones first.
//
// `haseen ssh hosts --json` parses the config (a helper script, not a regex
// here) and `--resolve` adds `ssh -G`'s HostName and User for the rows on
// screen. Pure functions, so tests/test-launcher-ssh.sh runs them in the Qt
// JS engine; the provider starts the processes.
.pragma library

// The launcher shows ten rows (haseen.launcher maxResults); only those are
// resolved.
const VISIBLE = 10;

// parse(jsonText) — {exists, matchExec, localUser, hosts, recent}, or null
// when the helper printed nothing usable.
function parse(text) {
    let data;
    try {
        data = JSON.parse(String(text || ""));
    } catch (e) {
        return null;
    }
    if (!data || typeof data !== "object" || !Array.isArray(data.hosts))
        return null;
    const hosts = data.hosts.filter(h => h && typeof h.alias === "string" && h.alias !== "").map(h => ({
                alias: h.alias,
                hostname: typeof h.hostname === "string" ? h.hostname : "",
                user: typeof h.user === "string" ? h.user : ""
            }));
    return {
        exists: data.exists === true,
        matchExec: data.matchExec === true,
        localUser: typeof data.localUser === "string" ? data.localUser : "",
        hosts: hosts,
        recent: Array.isArray(data.recent) ? data.recent.filter(a => typeof a === "string" && a !== "") : []
    };
}

// The HostName and User to show: `ssh -G`'s where it answered, else the
// values written in the alias's own block.
function values(host, resolved) {
    const r = resolved && resolved[host.alias];
    if (r && typeof r === "object")
        return {
            hostname: typeof r.hostname === "string" ? r.hostname : "",
            user: typeof r.user === "string" ? r.user : "",
            resolved: true
        };
    return {
        hostname: host.hostname,
        user: host.user,
        resolved: false
    };
}

// rank(hosts, recent, text, resolved) — the hosts whose alias or HostName
// has every word of the query, the recently opened ones first (newest
// first), then an alias that starts with the query, then the config's order.
function rank(hosts, recent, text, resolved) {
    const words = String(text || "").toLowerCase().split(/\s+/).filter(w => w !== "");
    const order = {};
    (recent || []).forEach((a, i) => {
        if (order[a] === undefined)
            order[a] = i;
    });
    const first = words.length > 0 ? words[0] : "";
    return (hosts || []).map((h, i) => {
        const v = values(h, resolved);
        const hay = (h.alias + "\n" + h.hostname + "\n" + v.hostname).toLowerCase();
        return {
            h: h,
            i: i,
            ok: words.every(w => hay.indexOf(w) >= 0),
            recent: order[h.alias] !== undefined ? order[h.alias] : Infinity,
            prefix: first !== "" && h.alias.toLowerCase().startsWith(first) ? 0 : 1
        };
    }).filter(x => x.ok).sort((a, b) => (a.recent - b.recent) || (a.prefix - b.prefix) || (a.i - b.i)).map(x => x.h);
}

// The aliases among the first VISIBLE, in rank order, that `ssh -G` has not
// answered and nobody asked it about yet.
function toResolve(aliases, resolved, asked) {
    return aliases.slice(0, VISIBLE).filter(a => !(resolved && a in resolved) && !(asked && asked[a]));
}

// "user@hostname": the user where it is not the local one (ssh's default),
// the hostname where it is not the alias itself.
function target(host, resolved, localUser) {
    const v = values(host, resolved);
    const name = v.hostname !== "" && v.hostname !== host.alias ? v.hostname : "";
    const user = v.user !== "" && !(v.resolved && v.user === localUser) ? v.user : "";
    if (user === "")
        return name;
    return user + "@" + (name !== "" ? name : host.alias);
}

// The text a copy puts on the clipboard: `ssh <alias>`, quoted for a POSIX
// shell when the alias has anything a shell would read, so pasting it into a
// terminal connects and runs nothing else.
function copyText(alias) {
    const a = String(alias);
    if (/^[A-Za-z0-9._@%+=:,\/-]+$/.test(a))
        return "ssh " + a;
    return "ssh '" + a.replace(/'/g, "'\\''") + "'";
}

// The argv Enter starts: haseen's terminal running `haseen ssh open`, the
// alias the last argument after `--`, never a shell string.
function openArgv(cli, alias) {
    return [cli, "terminal", "run", "--", cli, "ssh", "open", "--", String(alias)];
}
