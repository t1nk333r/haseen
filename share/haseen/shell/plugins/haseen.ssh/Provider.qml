import QtQuick
import Quickshell
import Quickshell.Io
import qs.Haseen
import "SshHosts.js" as Ssh

// Launcher provider (plan 301): `/ssh` lists the hosts in ~/.ssh/config,
// the recently opened ones first. Enter opens `ssh <alias>` in haseen's
// terminal (`haseen terminal run`), in a herdr or tmux session named after
// the host when that is the multiplexer setting (`haseen ssh open`);
// Shift + Enter copies `ssh <alias>`.
//
// Created when the launcher opens and destroyed with it. The first `/ssh`
// query of an open runs `haseen ssh hosts --json` once; the helper keeps its
// parse until a file it read changes (mtime), so an open with an unchanged
// config reads nothing but those stamps. The rows on screen are resolved
// with `ssh -G` through `--resolve`, cached by the helper too. Nothing
// polls, and nothing from the config runs here.
Scope {
    id: root

    // Contract (architecture 5.2): every entry component gets these.
    property string pluginId
    property var settings: ({})
    property var screen: null

    // Longer than haseen.commands' `/`: the launcher sends input to the
    // longest prefix it starts with, so `/ssh` reaches this one.
    readonly property string prefix: "/ssh"
    readonly property string cli: Paths.haseenPath.replace(/\/share\/haseen\/?$/, "") + "/bin/haseen"
    readonly property string glyph: "\u{F048B}"
    property var data: null
    property bool listed: false
    property bool asked: false
    // alias -> {hostname, user} or null, from `ssh -G` in this open.
    property var resolved: ({})
    // alias -> true once asked, so an alias is resolved once per open.
    property var pending: ({})
    property var queue: []

    function rowsFor(model: var, text: string, answers: var): var {
        const ranked = Ssh.rank(model.hosts, model.recent, text, answers);
        return ranked.slice(0, 50).map(h => {
            const where = Ssh.target(h, answers, model.localUser);
            return {
                title: h.alias,
                subtitle: where !== "" ? I18n.tr("%1  ·  Shift+Enter copies", where) : I18n.tr("SSH host  ·  Shift+Enter copies"),
                icon: "",
                glyph: root.glyph,
                exec: () => root.open(h.alias),
                altExec: () => root.copy(h.alias)
            };
        });
    }

    function hint(title: string, subtitle: string): var {
        return [
            {
                title: title,
                subtitle: subtitle,
                glyph: root.glyph
            }
        ];
    }

    function query(text: string): var {
        // Written later, as haseen.accounts writes `asked`: the launcher
        // reads this inside its results binding (plan 235).
        if (!asked)
            Qt.callLater(root.list);
        if (!listed)
            return hint(I18n.tr("Reading ~/.ssh/config…"), I18n.tr("SSH hosts"));
        if (!data || data.hosts.length === 0)
            return hint(I18n.tr("No SSH hosts"), I18n.tr("Add a Host to ~/.ssh/config"));
        const rows = rowsFor(data, text, resolved);
        if (rows.length === 0)
            return hint(I18n.tr("No matching host"), I18n.tr("SSH hosts: type part of an alias or HostName"));
        if (!data.matchExec) {
            const more = Ssh.toResolve(rows.map(r => r.title), resolved, pending);
            if (more.length > 0)
                Qt.callLater(() => root.resolve(more));
        }
        return rows;
    }

    function list(): void {
        if (asked)
            return;
        asked = true;
        if (!listProc.running)
            listProc.running = true;
    }

    function resolve(aliases: var): void {
        const fresh = aliases.filter(a => !pending[a]);
        if (fresh.length === 0)
            return;
        const next = Object.assign({}, pending);
        for (const a of fresh)
            next[a] = true;
        pending = next;
        queue = queue.concat(fresh);
        startResolve();
    }

    function startResolve(): void {
        if (resolveProc.running || queue.length === 0)
            return;
        resolveProc.command = [cli, "ssh", "hosts", "--resolve", "--"].concat(queue);
        queue = [];
        resolveProc.running = true;
    }

    function open(alias: string): void {
        Apps.launch(Ssh.openArgv(cli, alias));
    }

    function copy(alias: string): void {
        Quickshell.execDetached(["wl-copy", "--", Ssh.copyText(alias)]);
    }

    Process {
        id: listProc

        command: [root.cli, "ssh", "hosts", "--json"]
        stdout: StdioCollector {
            id: listOut
        }
        stderr: StdioCollector {}
        onExited: code => {
            root.data = code === 0 ? Ssh.parse(listOut.text) : null;
            root.listed = true;
        }
        // A process that cannot start never exits: the hint must not stay.
        onRunningChanged: {
            if (!running)
                root.listed = true;
        }
    }

    Process {
        id: resolveProc

        stdout: StdioCollector {
            id: resolveOut
        }
        stderr: StdioCollector {}
        onExited: code => {
            let answers = {};
            try {
                answers = code === 0 ? JSON.parse(resolveOut.text) : {};
            } catch (e) {
                answers = {};
            }
            root.resolved = Object.assign({}, root.resolved, answers);
            root.startResolve();
        }
    }
}
