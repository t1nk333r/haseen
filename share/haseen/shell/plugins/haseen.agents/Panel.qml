import QtQuick
import Qt.labs.folderlistmodel
import Quickshell
import Quickshell.Io
import qs.Haseen
import qs.Haseen.Widgets
import "Agents.js" as Agents

// haseen.agents: every coding agent you use on one page (plan 205), then the
// ones running right now. Open with `haseen shell ipc panel toggle
// haseen.agents`; Escape closes (the panel host handles it), or steps back
// out of "Add an agent".
//
// Adapted from Omarchy shell/plugins/agents (MIT, Copyright (c) David
// Heinemeier Hansson), 4.6's panel (Panel.qml@v4.6.0-rc2) ported by
// structure, not line by line:
//   the list     one line per agent (`haseen agent list --json`), in the
//                order you keep (the arrows, or Ctrl + Up/Down: `haseen
//                agent order`), with a star that makes it the default
//                without starting it (`haseen agent default`), and a
//                terminal button that starts it (`haseen agent start`).
//                With settings.accounts, Claude, Codex and Grok get a line
//                per account once one is signed in or there are two (plan
//                108): a click makes
//                new sessions start as it, its pencil renames it; a click
//                on the one in use starts a new session as it, and on a
//                signed-out one signs it in again (plan 246);
//   the head     Omarchy's PanelHero with 4.6's hero buttons (Ui/HeroButton.qml,
//                plan 222): gray squares outlined in the accent under the
//                pointer;
//   Make something cool   the default agent on a new theme or shell plugin
//                (`haseen agent make`);
//   Add an agent the + swaps the page for the agents haseen can install
//                from a binary repo and sign in to (`haseen agent add`), in
//                the floating terminal, then the local models that fit this
//                computer (plan 206); the arrows and Enter pick one, and r
//                asks again (plan 235);
//   local models a line per coding model the omarchy-local-ai engine has set
//                up here (plan 206), keyed local:<recipe>: its download,
//                loading or error, read from the engine's status.json while
//                the panel is open (watched, never polled), and play, pause,
//                update, remove and the terminal (Pi on it), each through
//                `haseen agent local` or `haseen agent start`;
//   instructions the file button: the shared ~/.agents/AGENTS.md, created
//                or linked only where nothing is (`haseen agent
//                instructions --edit`);
//   Running      the coding agents running now, read from /proc
//                (agents-list.sh), read-only;
//   Usage        settings.usage: the records omarchy's collectors keep in
//                haseen's state, read as files (plans 108, 124, 146), every
//                one in the directory (plan 246).
//
// Nothing runs until the panel opens, and nothing polls: one list and one
// scan when it opens, one more per `r` or change (a list that a later change
// overtook is dropped and runs again), and one when the set of local models
// changes; the picker lists once each time it opens, and once per `r` there.
// A refused change shows the CLI's reason under the head (plan 235).
Column {
    id: root

    // Contract (architecture 5.2): every entry component gets these.
    property string pluginId
    property var settings: ({})
    property var screen: null

    readonly property string script: Qt.resolvedUrl("agents-list.sh").toString().replace("file://", "")
    readonly property string cli: Paths.haseenPath + "/../../bin/haseen"
    readonly property bool showAccounts: settings.accounts === true
    readonly property bool showUsage: settings.usage === true
    readonly property string usageDir: Paths.userState + "/agents/usage/"
    // The usage records in that directory, as Agents.usageRecords orders them.
    property var usageRecords: []
    readonly property var commands: Array.isArray(settings.commands) ? settings.commands.map(c => String(c)) : []
    readonly property bool showPaths: settings.paths !== false
    readonly property int rowHeight: Theme.fontSize * (showPaths ? 3.2 : 2.2)
    readonly property int agentHeight: Theme.fontSize * 3.2
    readonly property int controlSize: Theme.fontSize * 1.7

    // The running agents, from /proc.
    property var rows: []
    property bool scanned: false
    // The agents list, from `haseen agent list --json`.
    property var agents: []
    property bool listed: false
    // The last list failed: say so instead of "No coding agent yet".
    property bool listFailed: false
    // Why the last star, reorder, switch or rename was refused: the CLI's own
    // last line, cleared by the next change or r (plan 235).
    property string failure: ""
    // Every change bumps the generation. A list started before the latest
    // change answers for the old order or star, so it is dropped and the
    // list runs again; so is one that a refresh asked for while it ran.
    property int generation: 0
    property int listGeneration: 0
    property bool relist: false
    // The keyboard's row in the list, -1 for none.
    property int cursor: -1
    // The account row being renamed (its key), or "".
    property string renaming: ""
    // "Add an agent": the picker's page and its entries.
    property bool picking: false
    property var offers: ({
            subscription: [],
            payg: [],
            local: []
        })
    property bool offered: false
    property bool offerFailed: false
    // How many times the picker has asked, for the test hook.
    property int offerRuns: 0
    // The keyboard's entry in "Add an agent" (Agents.pickEntries), -1 for none.
    property int pickCursor: -1
    readonly property var pickList: Agents.pickEntries(offers)
    // The local models, as the engine's status.json last said (the last
    // whole copy), which set of coding models that is, and the button just
    // pressed on each ("start", "stop", "update") until the engine answers.
    property var localStatus: ({
            models: {}
        })
    property string localKey: ""
    property bool localSeen: false
    property var pending: ({})
    // I18n's translators for Agents.js, which stays English on its own.
    readonly property var tx: ({
            tr: (text, ...args) => I18n.tr(text, ...args),
            tn: (singular, plural, count, ...args) => I18n.tn(singular, plural, count, ...args)
        })

    function refresh(): void {
        if (!scanProc.running)
            scanProc.running = true;
        if (listProc.running)
            root.relist = true;
        else
            root.list();
    }

    function list(): void {
        if (listProc.running)
            return;
        root.listGeneration = root.generation;
        root.relist = false;
        listProc.running = true;
    }

    // One change through haseen's CLI (the star, a reorder, a switch, a
    // rename), then the list again.
    function change(argv): void {
        if (!argv || argv.length === 0 || changeProc.running)
            return;
        root.generation++;
        root.failure = "";
        changeProc.command = argv;
        changeProc.running = true;
    }

    // A command that opens a window of its own (an agent's terminal, the
    // floating terminal): in its own scope; the panel closes, as the
    // launcher does.
    function launch(argv): void {
        if (!argv || argv.length === 0)
            return;
        Apps.launch(argv);
        const win = QsWindow.window;
        if (win && typeof win.closeRequested === "function")
            win.closeRequested();
    }

    // A click on a line (plan 246): a signed-out account signs in again and
    // the account in use starts a new session as it, each in a window of its
    // own; another account becomes the one new sessions use.
    function clickRow(row): void {
        const argv = Agents.openCommand(root.cli, row);
        if (argv.length > 0)
            root.launch(argv);
        else
            root.change(Agents.useCommand(root.cli, row));
    }

    // The usage directory's records, once listed (plan 246).
    function readUsage(): void {
        const model = usageLoader.item;
        const files = [];
        for (let i = 0; model && i < model.count; i++)
            files.push(String(model.get(i, "fileName")));
        root.usageRecords = Agents.usageRecords(files);
    }

    // Moves the row at index up (-1) or down (+1): drawn at once, then saved.
    function move(index, delta): void {
        const keys = Agents.moved(root.agents, index, delta);
        if (keys.length === 0 || changeProc.running)
            return;
        const byKey = {};
        for (const row of root.agents)
            byKey[row.key] = row;
        root.agents = keys.map(k => byKey[k]);
        root.cursor = index + delta;
        root.change(Agents.orderCommand(root.cli, keys));
    }

    function openPicker(): void {
        root.picking = true;
        root.renaming = "";
        root.pickCursor = -1;
        root.listOffers();
        root.forceActiveFocus();
    }

    // What "Add an agent" can offer, asked again: on opening, and on r there.
    function listOffers(): void {
        root.offered = false;
        if (!offerProc.running)
            offerProc.running = true;
    }

    // A local model's play, pause or update: in its own scope, so it carries
    // on when the panel closes; the line follows status.json meanwhile.
    function act(recipe, verb): void {
        const argv = Agents.localCommand(root.cli, verb, recipe);
        if (argv.length === 0)
            return;
        const next = Object.assign({}, root.pending);
        next[recipe] = verb;
        root.pending = next;
        Apps.launch(argv);
    }

    // A whole status.json: drawn at once. A button's pending state ends
    // when its model's state changes, and a new set of models lists again.
    function takeStatus(text): void {
        const status = Agents.localStatus(text);
        if (!status)
            return;
        const next = {};
        for (const recipe in root.pending) {
            const before = Agents.localModel(root.localStatus, recipe);
            const now = Agents.localModel(status, recipe);
            if (now && before && now.unit === before.unit && now.updating === before.updating)
                next[recipe] = root.pending[recipe];
        }
        root.pending = next;
        root.localStatus = status;
        const key = Agents.localKey(status);
        // The first copy is the one the opening list read too.
        const first = !root.localSeen;
        root.localSeen = true;
        if (key === root.localKey || first) {
            root.localKey = key;
            return;
        }
        root.localKey = key;
        if (listProc.running)
            root.relist = true;
        else if (root.listed)
            root.list();
    }

    function closePicker(): void {
        root.picking = false;
        root.forceActiveFocus();
    }

    function renameAccount(row, name): void {
        root.renaming = "";
        root.forceActiveFocus();
        root.change(Agents.renameCommand(root.cli, row, name));
    }

    // Omarchy's agents card is 380 px, its blocks 16 px apart
    // (agents/Panel.qml:2161,2264), a separator between them.
    width: Theme.panelWidth(380)
    spacing: Theme.space(16)
    focus: true

    // Escape steps back out of "Add an agent" instead of closing the panel.
    Keys.onShortcutOverride: event => event.accepted = root.picking && event.key === Qt.Key_Escape
    Keys.onEscapePressed: root.closePicker()
    Keys.onPressed: event => event.accepted = root.press(event.key, event.modifiers)

    // One key: true when the panel used it. A function of its own so the test
    // hook can press keys without injecting them into the session.
    function press(key, modifiers): bool {
        const ctrl = (modifiers & Qt.ControlModifier) !== 0;
        const enter = key === Qt.Key_Return || key === Qt.Key_Enter;
        const row = root.cursor >= 0 && root.cursor < root.agents.length ? root.agents[root.cursor] : null;
        if (key === Qt.Key_R && root.picking) {
            root.failure = "";
            root.listOffers();
        } else if (key === Qt.Key_R) {
            root.failure = "";
            root.refresh();
        } else if (root.picking) {
            // "Add an agent": every arrow steps through the entries in the
            // page's order, as with the agents; Enter adds the one it is on.
            const entry = root.pickCursor >= 0 && root.pickCursor < root.pickList.length ? root.pickList[root.pickCursor] : null;
            if (key === Qt.Key_Down || key === Qt.Key_J || key === Qt.Key_Right || key === Qt.Key_L)
                root.pickCursor = Agents.pickStep(root.pickList, root.pickCursor, 1);
            else if (key === Qt.Key_Up || key === Qt.Key_K || key === Qt.Key_Left || key === Qt.Key_H)
                root.pickCursor = Agents.pickStep(root.pickList, root.pickCursor, -1);
            else if (entry && entry.choosable && enter)
                root.launch(Agents.pickCommand(root.cli, entry.id));
            else
                return false;
        } else if (key === Qt.Key_Plus || key === Qt.Key_A) {
            root.openPicker();
        } else if (ctrl && (key === Qt.Key_Up || key === Qt.Key_Down)) {
            root.move(root.cursor, key === Qt.Key_Up ? -1 : 1);
        } else if (key === Qt.Key_Down || key === Qt.Key_J) {
            root.cursor = Math.min(root.agents.length - 1, root.cursor + 1);
        } else if (key === Qt.Key_Up || key === Qt.Key_K) {
            root.cursor = Math.max(root.agents.length > 0 ? 0 : -1, root.cursor - 1);
        } else if (row && (key === Qt.Key_S || key === Qt.Key_Space)) {
            root.change(Agents.starCommand(root.cli, row));
        } else if (row && row.kind === "local" && enter) {
            // A stopped model starts first; one running opens in Pi.
            const buttons = Agents.localButtons(Agents.localModel(root.localStatus, row.recipe), root.pending[row.recipe]);
            if (buttons.open)
                root.launch(Agents.startCommand(root.cli, row));
            else if (buttons.play)
                root.act(row.recipe, "start");
        } else if (row && enter) {
            // A default agent whose CLI is gone is added again.
            root.launch(Agents.enterCommand(root.cli, row));
        } else {
            return false;
        }
        return true;
    }

    Component.onCompleted: {
        scanProc.running = true;
        root.list();
        forceActiveFocus();
    }

    // Test hook (settings.debugIpc): read the open panel over IPC, so a smoke
    // test never injects keys into the session.
    IpcHandler {
        target: "haseen.agents"
        enabled: root.settings.debugIpc === true

        function refresh(): void {
            root.refresh();
        }

        function picker(): void {
            root.openPicker();
        }

        function move(index: int, delta: int): void {
            root.move(index, delta);
        }

        function press(key: int): bool {
            return root.press(key, Qt.NoModifier);
        }

        // A click on the line with that key, as the mouse gives it.
        function click(key: string): void {
            const row = root.agents.find(a => a.key === key);
            if (row)
                root.clickRow(row);
        }

        // The star on a key, listed or not (a line a later change removed).
        function star(key: string): void {
            root.change(Agents.starCommand(root.cli, {
                key: key,
                default: false
            }));
        }

        function rename(key: string): void {
            root.renaming = key;
        }

        function state(): string {
            const focused = root.Window.activeFocusItem;
            return JSON.stringify({
                scanned: root.scanned,
                listed: root.listed,
                listFailed: root.listFailed,
                failure: root.failure,
                picking: root.picking,
                offerRuns: root.offerRuns,
                offerFailed: root.offerFailed,
                pickCursor: root.pickCursor >= 0 && root.pickCursor < root.pickList.length ? root.pickList[root.pickCursor].id : "",
                renaming: root.renaming,
                renameFocused: root.renaming !== "" && !!focused && String(focused).startsWith("QQuickTextInput"),
                rootFocused: root.activeFocus,
                count: root.rows.length,
                agents: root.agents.map(a => a.key + (a.default ? ":default" : "")),
                running: root.rows.map(r => r.name + ":" + r.pid + ":" + r.project),
                usage: root.usageRecords,
                offers: root.offers.subscription.concat(root.offers.payg).map(o => o.id),
                local: root.offers.local.map(o => o.id + (o.short ? ":short" : "") + (o.reason !== "" ? ":unavailable" : "")),
                models: root.agents.filter(a => a.kind === "local").map(a => {
                    const m = Agents.localModel(root.localStatus, a.recipe);
                    const meter = Agents.localMeter(m, root.pending[a.recipe]);
                    return a.recipe + ":" + (m ? m.unit : "none") + ":" + (meter ? meter.title : "");
                })
            });
        }
    }

    // One snapshot of /proc. The script is read-only and prints TSV; a
    // failure leaves the list empty rather than guessing.
    Process {
        id: scanProc

        command: [root.script].concat(root.commands)
        stdout: StdioCollector {
            id: scanOut
        }
        stderr: StdioCollector {}
        onExited: code => {
            root.rows = code === 0 ? Agents.parse(scanOut.text, Paths.home) : [];
            root.scanned = true;
        }
        // A scanner that cannot start never exits; stop saying "Looking…".
        onRunningChanged: {
            if (!running)
                root.scanned = true;
        }
    }

    // The agents, as the CLI lists them: display fields only.
    Process {
        id: listProc

        command: [root.cli, "agent", "list", "--json"].concat(root.showAccounts ? ["--accounts"] : [])
        stdout: StdioCollector {
            id: listOut
        }
        stderr: StdioCollector {}
        onExited: code => {
            if (root.relist || root.listGeneration !== root.generation || changeProc.running) {
                // A change still saving lists again when it exits.
                if (!changeProc.running)
                    Qt.callLater(root.list);
                return;
            }
            root.agents = code === 0 ? Agents.agents(listOut.text) : [];
            root.listFailed = code !== 0;
            root.cursor = Math.min(root.cursor, root.agents.length - 1);
            root.listed = true;
            // A rename whose line went (renamed or removed elsewhere) ends;
            // without one, the keys come back to the list, whose focused
            // field the redraw may have taken.
            if (root.renaming !== "" && !root.agents.some(a => a.key === root.renaming))
                root.renaming = "";
            if (root.renaming === "")
                root.forceActiveFocus();
        }
        onRunningChanged: {
            if (!running)
                root.listed = true;
        }
    }

    // A star, a reorder, a switch or a rename; then list again. A refusal
    // shows the CLI's last line under the head.
    Process {
        id: changeProc

        stdout: StdioCollector {}
        stderr: StdioCollector {
            id: changeErr
        }
        onExited: code => {
            const lines = changeErr.text.split("\n").filter(l => l.trim() !== "");
            root.failure = code === 0 ? "" : (lines.length > 0 ? lines[lines.length - 1].trim() : I18n.tr("That did not work."));
            root.refresh();
        }
    }

    // What "Add an agent" can offer here: read-only.
    Process {
        id: offerProc

        command: [root.cli, "agent", "add", "--list", "--json"]
        stdout: StdioCollector {
            id: offerOut
        }
        stderr: StdioCollector {}
        onStarted: root.offerRuns++
        onExited: code => {
            root.offers = code === 0 ? Agents.offers(offerOut.text) : {
                subscription: [],
                payg: [],
                local: []
            };
            root.offerFailed = code !== 0;
            root.pickCursor = Math.min(root.pickCursor, root.pickList.length - 1);
            root.offered = true;
        }
        onRunningChanged: {
            if (!running)
                root.offered = true;
        }
    }

    // The engine's status.json, followed while the panel is open: it rewrites
    // the file as a model downloads, loads or stops, and the watch reloads
    // it. A missing file (no engine, or none set up) is no local model.
    FileView {
        path: Paths.omarchyState + "/agent-local/status.json"
        watchChanges: true
        printErrors: false
        onFileChanged: reload()
        onLoaded: root.takeStatus(text())
    }

    // The square in the hero's corner (Omarchy 4.6's Ui/HeroButton.qml): gray
    // until hovered, then outlined in the accent with an accent glyph.
    component HeroButton: Rectangle {
        id: heroButton

        property string glyph
        property string tooltip

        signal clicked

        readonly property bool hot: heroMouse.containsMouse
        readonly property color gray: Qt.darker(Theme.foreground, 1.55)

        implicitWidth: Theme.space(34)
        implicitHeight: implicitWidth
        radius: Theme.radius
        color: Qt.alpha(Qt.darker(Theme.foreground, 1.55), 0.12)
        border.width: hot ? Math.max(1, Theme.hoverBorderWidth) : 0
        border.color: Theme.accent

        Text {
            anchors.centerIn: parent
            textFormat: Text.PlainText
            text: heroButton.glyph
            color: heroButton.hot ? Theme.accent : heroButton.gray
            font.family: Theme.fontFamily
            font.pixelSize: Theme.font.heading
        }

        MouseArea {
            id: heroMouse

            anchors.fill: parent
            hoverEnabled: true
            cursorShape: Qt.PointingHandCursor
            onClicked: heroButton.clicked()
        }

        PanelToolTip {
            visible: heroMouse.containsMouse
            text: heroButton.tooltip
        }
    }

    // --- the header ------------------------------------------------------------
    PanelHero {
        iconText: "\u{EE0D}"
        title: root.picking ? I18n.tr("Add an agent") : I18n.tr("Agents")
        meta: root.picking ? I18n.tr("Subscription, pay as you go, or local") : I18n.tr("Let's make something cool")
        trailingControl: heroButtons
    }

    // Why the last change was refused (plan 235).
    Text {
        width: parent.width
        visible: root.failure !== ""
        text: root.failure
        color: Theme.urgent
        wrapMode: Text.Wrap
        maximumLineCount: 3
        elide: Text.ElideRight
        textFormat: Text.PlainText
        font.family: Theme.fontFamily
        font.pixelSize: Theme.font.caption
    }

    Component {
        id: heroButtons

        Row {
            spacing: Theme.space(6)

            HeroButton {
                visible: !root.picking
                glyph: "\u{F0219}"
                tooltip: I18n.tr("Edit the agents' instructions")
                onClicked: root.launch(Agents.instructionsCommand(root.cli))
            }

            HeroButton {
                glyph: root.picking ? "\u{F0156}" : "\u{F0415}"
                tooltip: root.picking ? I18n.tr("Back to the agents") : I18n.tr("Add an agent")
                onClicked: root.picking ? root.closePicker() : root.openPicker()
            }
        }
    }

    // --- the agents ------------------------------------------------------------
    Column {
        width: parent.width
        visible: !root.picking
        spacing: Theme.space(4)

        Text {
            width: parent.width
            visible: !root.picking && root.agents.length === 0
            text: !root.listed ? I18n.tr("Looking…") : root.listFailed ? I18n.tr("Could not list the agents. r tries again.") : I18n.tr("No coding agent yet. + adds one.")
            color: Theme.dim(Theme.foreground)
            wrapMode: Text.Wrap
            font.family: Theme.fontFamily
            font.pixelSize: Theme.font.body
        }

        Repeater {
            model: root.picking ? [] : root.agents

            delegate: CursorSurface {
                id: agentRow

                required property var modelData
                required property int index
                readonly property bool hot: root.cursor === index
                readonly property bool editing: root.renaming !== "" && root.renaming === modelData.key
                // A local model's state, as status.json has it now (plan 206).
                readonly property bool isLocal: modelData.kind === "local"
                readonly property var engineModel: isLocal ? Agents.localModel(root.localStatus, modelData.recipe) : null
                readonly property var meter: isLocal ? Agents.localMeter(engineModel, root.pending[modelData.recipe], root.tx) : null
                readonly property var buttons: Agents.localButtons(engineModel, isLocal ? root.pending[modelData.recipe] : "")

                width: root.width
                height: root.agentHeight
                hasCursor: hot && !editing

                // Under the controls, so the buttons take their own clicks: a
                // click on an account row makes new sessions start as it.
                MouseArea {
                    anchors.fill: parent
                    hoverEnabled: true
                    enabled: !agentRow.editing
                    onEntered: root.cursor = agentRow.index
                    onClicked: root.clickRow(agentRow.modelData)
                }

                Glyph {
                    id: mark

                    anchors.left: parent.left
                    anchors.leftMargin: Theme.gap / 2
                    anchors.verticalCenter: parent.verticalCenter
                    width: Theme.fontSize * 2
                    glyph: Agents.glyph(agentRow.modelData.kind)
                    color: agentRow.modelData.installed ? Theme.foreground : Theme.dim(Theme.foreground)
                }

                Text {
                    id: name

                    anchors.left: mark.right
                    anchors.right: controls.left
                    anchors.rightMargin: Theme.gap
                    anchors.top: parent.top
                    anchors.topMargin: Theme.gap / 2
                    visible: !agentRow.editing
                    text: Agents.title(agentRow.modelData)
                    color: agentRow.modelData.installed && !Agents.localStopped(agentRow.engineModel) ? Theme.foreground : Theme.dim(Theme.foreground)
                    elide: Text.ElideRight
                    textFormat: Text.PlainText
                    font.family: Theme.fontFamily
                    font.pixelSize: Theme.font.body
                    font.bold: true
                }

                Text {
                    id: detail

                    anchors.left: mark.right
                    anchors.right: controls.left
                    anchors.rightMargin: Theme.gap
                    anchors.bottom: parent.bottom
                    anchors.bottomMargin: Theme.gap / 2
                    text: agentRow.meter ? [agentRow.meter.title, agentRow.meter.value >= 0 ? Math.round(agentRow.meter.value * 100) + "%" : "", agentRow.meter.rate].filter(p => p !== "").join(" · ") : Agents.detailText(agentRow.modelData, root.tx)
                    color: agentRow.meter && agentRow.meter.error ? Theme.urgent : (agentRow.modelData.active ? Theme.accent : Theme.dim(Theme.foreground))
                    elide: Text.ElideRight
                    textFormat: Text.PlainText
                    font.family: Theme.fontMono
                    font.pixelSize: Theme.font.caption

                    // A failed model's error opens its logs, which forgets the
                    // failure (docs/local-models.md@v4.6.0-rc2).
                    MouseArea {
                        anchors.fill: parent
                        enabled: !!agentRow.meter && agentRow.meter.logs
                        cursorShape: enabled ? Qt.PointingHandCursor : Qt.ArrowCursor
                        onClicked: root.launch(Agents.localTerminalCommand(root.cli, "logs", agentRow.modelData.recipe))
                    }
                }

                // How far a download is: a thin bar along the line's foot.
                Rectangle {
                    anchors.left: mark.right
                    anchors.right: controls.left
                    anchors.rightMargin: Theme.gap
                    anchors.bottom: parent.bottom
                    height: 2
                    visible: !!agentRow.meter && agentRow.meter.value >= 0
                    color: Theme.surfaceAlt

                    Rectangle {
                        width: parent.width * (agentRow.meter ? Math.max(0, agentRow.meter.value) : 0)
                        height: parent.height
                        color: Theme.accent
                    }
                }

                // The row's controls: the star always on the default, the rest
                // while the row has the cursor (the mouse or the keys).
                Row {
                    id: controls

                    anchors.right: parent.right
                    anchors.rightMargin: Theme.gap / 2
                    anchors.verticalCenter: parent.verticalCenter
                    spacing: 0

                    Repeater {
                        model: [
                            {
                                id: "up",
                                glyph: "\uf077",
                                shown: agentRow.hot && agentRow.index > 0
                            },
                            {
                                id: "down",
                                glyph: "\uf078",
                                shown: agentRow.hot && agentRow.index < root.agents.length - 1
                            },
                            {
                                id: "rename",
                                glyph: "\uf040",
                                shown: agentRow.hot && agentRow.modelData.account !== ""
                            },
                            {
                                id: "remove",
                                glyph: "\uf1f8",
                                shown: agentRow.hot && agentRow.buttons.remove
                            },
                            {
                                id: "update",
                                glyph: "\uf021",
                                shown: agentRow.hot && agentRow.buttons.update
                            },
                            {
                                id: "star",
                                glyph: agentRow.modelData.default ? "\uf005" : "\uf006",
                                shown: agentRow.modelData.default || agentRow.hot
                            },
                            // A local model's play or pause shows at all times,
                            // as Omarchy's lines do.
                            {
                                id: "play",
                                glyph: "\uf04b",
                                shown: agentRow.buttons.play
                            },
                            {
                                id: "pause",
                                glyph: "\uf04c",
                                shown: agentRow.buttons.pause
                            },
                            {
                                id: "start",
                                glyph: "\uf120",
                                shown: agentRow.hot && agentRow.modelData.installed && (!agentRow.isLocal || agentRow.buttons.open)
                            }
                        ]

                        delegate: Glyph {
                            id: control

                            required property var modelData

                            width: root.controlSize
                            height: root.controlSize
                            visible: modelData.shown && !agentRow.editing
                            glyph: modelData.glyph
                            color: controlHover.containsMouse || (modelData.id === "star" && agentRow.modelData.default) ? Theme.accent : Theme.dim(Theme.foreground)

                            MouseArea {
                                id: controlHover

                                anchors.fill: parent
                                hoverEnabled: true
                                onEntered: root.cursor = agentRow.index
                                onClicked: {
                                    const row = agentRow.modelData;
                                    if (control.modelData.id === "up" || control.modelData.id === "down")
                                        root.move(agentRow.index, control.modelData.id === "up" ? -1 : 1);
                                    else if (control.modelData.id === "rename")
                                        root.renaming = row.key;
                                    else if (control.modelData.id === "star")
                                        root.change(Agents.starCommand(root.cli, row));
                                    else if (control.modelData.id === "play")
                                        root.act(row.recipe, "start");
                                    else if (control.modelData.id === "pause")
                                        root.act(row.recipe, "stop");
                                    else if (control.modelData.id === "update")
                                        root.act(row.recipe, "update");
                                    else if (control.modelData.id === "remove")
                                        root.launch(Agents.localTerminalCommand(root.cli, "remove", row.recipe));
                                    else
                                        root.launch(Agents.startCommand(root.cli, row));
                                }
                            }
                        }
                    }
                }

                // Rename: Enter renames; Escape or leaving the field keeps the
                // old name.
                TextInput {
                    anchors.left: mark.right
                    anchors.right: parent.right
                    anchors.rightMargin: Theme.gap
                    anchors.top: parent.top
                    anchors.topMargin: Theme.gap / 2
                    visible: agentRow.editing
                    text: agentRow.modelData.label || ""
                    color: Theme.foreground
                    selectionColor: Theme.selection
                    font.family: Theme.fontFamily
                    font.pixelSize: Theme.font.body
                    font.bold: true
                    clip: true
                    onVisibleChanged: if (visible) {
                        selectAll();
                        forceActiveFocus();
                    }
                    // A redraw mid-rename (a list, a reorder) makes this field
                    // anew, already visible: it takes the keys from the start.
                    Component.onCompleted: if (agentRow.editing) {
                        selectAll();
                        forceActiveFocus();
                    }
                    onAccepted: root.renameAccount(agentRow.modelData, text)
                    onActiveFocusChanged: if (!activeFocus && agentRow.editing)
                        root.renaming = ""
                    // Escape cancels the rename here instead of closing the panel.
                    Keys.onShortcutOverride: event => event.accepted = event.key === Qt.Key_Escape
                    Keys.onEscapePressed: {
                        root.renaming = "";
                        root.forceActiveFocus();
                    }
                }
            }
        }
    }

    // --- make something cool -----------------------------------------------------
    PanelSeparator {
        visible: !root.picking
    }

    Column {
        width: parent.width
        visible: !root.picking
        spacing: Theme.space(10)

        PanelSectionHeader {
            text: I18n.tr("Make something cool").toUpperCase()
        }

        Grid {
            columns: 2
            spacing: Theme.space(6)

            Repeater {
                model: Agents.MAKE

                delegate: PanelButton {
                    required property var modelData

                    width: (root.width - Theme.space(6)) / 2
                    iconText: modelData.glyph
                    text: I18n.tr(modelData.label)
                    bordered: true
                    onClicked: root.launch(Agents.makeCommand(root.cli, modelData.id))
                }
            }
        }
    }

    // --- add an agent --------------------------------------------------------------
    Text {
        width: parent.width
        visible: root.picking && root.offers.subscription.length + root.offers.payg.length + root.offers.local.length === 0
        text: !root.offered ? I18n.tr("Looking…") : root.offerFailed ? I18n.tr("Could not list what haseen can install. r tries again.") : I18n.tr("No agent haseen can install here: none is in an enabled repository.")
        color: Theme.dim(Theme.foreground)
        wrapMode: Text.Wrap
        font.family: Theme.fontFamily
        font.pixelSize: Theme.font.body
    }

    Repeater {
        model: root.picking ? [
            {
                title: I18n.tr("Use a subscription"),
                kind: "subscription",
                entries: root.offers.subscription
            },
            {
                title: I18n.tr("Use pay as you go"),
                kind: "payg",
                entries: root.offers.payg
            }
        ] : []

        delegate: Column {
            id: block

            required property var modelData

            width: root.width
            spacing: Theme.space(10)
            visible: modelData.entries.length > 0

            PanelSectionHeader {
                text: block.modelData.title.toUpperCase()
            }

            Grid {
                columns: 4
                spacing: Theme.space(6)

                Repeater {
                    model: block.modelData.entries

                    delegate: CursorSurface {
                        id: tile

                        required property var modelData
                        required property int index
                        // Its place in Agents.pickEntries: the pay-as-you-go
                        // block follows the subscriptions.
                        readonly property int entry: (block.modelData.kind === "payg" ? root.offers.subscription.length : 0) + index

                        width: (root.width - Theme.space(6) * 3) / 4
                        height: Theme.fontSize * 4
                        // The pointer's highlight follows the pointer; the
                        // keys' entry moves only with the keys.
                        hasCursor: tileHover.containsMouse || root.pickCursor === entry

                        Column {
                            anchors.centerIn: parent
                            spacing: Theme.gap / 4

                            Glyph {
                                anchors.horizontalCenter: parent.horizontalCenter
                                glyph: Agents.glyph(block.modelData.kind)
                                color: tile.modelData.installed ? Theme.accent : Theme.foreground
                                font.pixelSize: Theme.font.title
                            }

                            Text {
                                anchors.horizontalCenter: parent.horizontalCenter
                                width: tile.width - Theme.gap
                                horizontalAlignment: Text.AlignHCenter
                                text: tile.modelData.name
                                color: Theme.foreground
                                elide: Text.ElideRight
                                textFormat: Text.PlainText
                                font.family: Theme.fontFamily
                                font.pixelSize: Theme.font.caption
                            }
                        }

                        MouseArea {
                            id: tileHover

                            anchors.fill: parent
                            hoverEnabled: true
                            onClicked: root.launch(Agents.pickCommand(root.cli, tile.modelData.id))
                        }
                    }
                }
            }
        }
    }

    // --- add an agent: use a local model (plan 206) ----------------------------------
    // The recommended model first, marked so when there are others, then
    // every other one that fits this computer; one the memory free now
    // cannot start is dimmed, says what it needs, and cannot be chosen, so
    // nothing that could not run is downloaded. Without the engine and no
    // binary repo to install it from, one line says why.
    Column {
        width: parent.width
        visible: root.picking && root.offers.local.length > 0
        spacing: Theme.space(4)

        PanelSectionHeader {
            text: I18n.tr("Use a local model").toUpperCase()
            bottomPadding: Theme.space(6)
        }

        Repeater {
            model: root.picking ? root.offers.local : []

            delegate: CursorSurface {
                id: offer

                required property var modelData
                required property int index
                readonly property bool choosable: modelData.reason === "" && !modelData.short
                readonly property int entry: root.offers.subscription.length + root.offers.payg.length + index

                width: root.width
                height: root.agentHeight
                hasCursor: (offerHover.containsMouse || root.pickCursor === entry) && choosable

                Glyph {
                    id: offerMark

                    anchors.left: parent.left
                    anchors.leftMargin: Theme.gap / 2
                    anchors.verticalCenter: parent.verticalCenter
                    width: Theme.fontSize * 2
                    glyph: Agents.glyph("local")
                    color: offer.choosable ? Theme.foreground : Theme.dim(Theme.foreground)
                }

                Text {
                    anchors.left: offerMark.right
                    anchors.right: parent.right
                    anchors.rightMargin: Theme.gap
                    anchors.top: parent.top
                    anchors.topMargin: Theme.gap / 2
                    text: offer.modelData.best && root.offers.local.length > 1 ? I18n.tr("%1 · Recommended", offer.modelData.name) : offer.modelData.name
                    color: offer.choosable ? Theme.foreground : Theme.dim(Theme.foreground)
                    elide: Text.ElideRight
                    textFormat: Text.PlainText
                    font.family: Theme.fontFamily
                    font.pixelSize: Theme.font.body
                    font.bold: true
                }

                Text {
                    anchors.left: offerMark.right
                    anchors.right: parent.right
                    anchors.rightMargin: Theme.gap
                    anchors.bottom: parent.bottom
                    anchors.bottomMargin: Theme.gap / 2
                    text: offer.modelData.reason !== "" ? I18n.tr("Unavailable: %1", offer.modelData.reason) : offer.modelData.short ? Agents.shortText(offer.modelData.short, root.tx) : offer.modelData.detail
                    color: Theme.dim(Theme.foreground)
                    elide: Text.ElideRight
                    textFormat: Text.PlainText
                    font.family: Theme.fontMono
                    font.pixelSize: Theme.font.caption
                }

                MouseArea {
                    id: offerHover

                    anchors.fill: parent
                    hoverEnabled: true
                    enabled: offer.choosable
                    onClicked: root.launch(Agents.pickCommand(root.cli, offer.modelData.id))
                }
            }
        }
    }

    // --- running now ---------------------------------------------------------------
    PanelSeparator {
        visible: !root.picking
    }

    Column {
        width: parent.width
        visible: !root.picking
        spacing: Theme.space(4)

        PanelSectionHeader {
            width: parent.width
            elide: Text.ElideRight
            bottomPadding: Theme.space(6)
            text: I18n.tr("Running · %1 · r refreshes", Agents.summary(root.rows, root.tx)).toUpperCase()
        }

        Text {
            width: parent.width
            text: root.scanned ? I18n.tr("No coding agent is running.") : I18n.tr("Looking…")
            color: Theme.dim(Theme.foreground)
            visible: !root.picking && root.rows.length === 0
            font.family: Theme.fontFamily
            font.pixelSize: Theme.font.body
        }

        Repeater {
            model: root.picking ? [] : root.rows

            delegate: CursorSurface {
                required property var modelData

                width: root.width
                height: root.rowHeight
                hasCursor: hover.containsMouse

                Glyph {
                    id: running

                    anchors.left: parent.left
                    anchors.leftMargin: Theme.gap / 2
                    anchors.verticalCenter: parent.verticalCenter
                    width: Theme.fontSize * 2
                    glyph: "\uf120"
                    color: Theme.foreground
                }

                Text {
                    id: age

                    anchors.right: parent.right
                    anchors.rightMargin: Theme.gap
                    anchors.top: parent.top
                    anchors.topMargin: Theme.gap / 2
                    text: Agents.duration(modelData.seconds, root.tx)
                    color: Theme.dim(Theme.foreground)
                    font.family: Theme.fontMono
                    font.pixelSize: Theme.font.body
                }

                Text {
                    anchors.left: running.right
                    anchors.right: age.left
                    anchors.rightMargin: Theme.gap
                    anchors.top: parent.top
                    anchors.topMargin: Theme.gap / 2
                    text: modelData.project !== "" ? modelData.name + " · " + modelData.project : modelData.name
                    color: Theme.foreground
                    elide: Text.ElideRight
                    textFormat: Text.PlainText
                    font.family: Theme.fontFamily
                    font.pixelSize: Theme.font.body
                    font.bold: true
                }

                Text {
                    anchors.left: running.right
                    anchors.right: parent.right
                    anchors.rightMargin: Theme.gap
                    anchors.bottom: parent.bottom
                    anchors.bottomMargin: Theme.gap / 2
                    text: modelData.where !== "" ? I18n.tr("%1  pid %2", modelData.where, modelData.pid) : I18n.tr("pid %1", modelData.pid)
                    color: Theme.dim(Theme.foreground)
                    elide: Text.ElideLeft
                    textFormat: Text.PlainText
                    visible: root.showPaths
                    font.family: Theme.fontMono
                    font.pixelSize: Theme.font.caption
                }

                MouseArea {
                    id: hover

                    anchors.fill: parent
                    hoverEnabled: true
                }
            }
        }
    }

    // --- usage, as last collected ----------------------------------------------------
    PanelSeparator {
        visible: !root.picking && root.showUsage
    }

    Column {
        width: parent.width
        visible: !root.picking && root.showUsage
        spacing: Theme.space(4)

        PanelSectionHeader {
            bottomPadding: Theme.space(6)
            text: I18n.tr("Usage · as last collected").toUpperCase()
        }

        // The directory's records, listed while the panel is open: Omarchy's
        // five and haseen's own CLIProxyAPI (cpa, plan 124) first, then any
        // other collector's (plan 246). Each is read once; a record that
        // says nothing draws no line. FolderListModel falls back to the
        // working directory for a missing folder, so it is made only once a
        // FileView probe (NotAFile = a directory) says the directory is
        // there, as Plugins.qml does.
        FileView {
            id: usageProbe

            property bool isDir: false

            path: root.showUsage ? root.usageDir.replace(/\/$/, "") : ""
            printErrors: false
            onLoadFailed: error => usageProbe.isDir = error === FileViewError.NotAFile
        }

        LazyLoader {
            id: usageLoader

            active: root.showUsage && usageProbe.isDir

            FolderListModel {
                folder: Paths.fileUrl(root.usageDir)
                nameFilters: ["*.json"]
                showDirs: false
                showDotAndDotDot: false
                sortField: FolderListModel.Name
                onCountChanged: root.readUsage()
                onStatusChanged: root.readUsage()
            }
        }

        Repeater {
            model: root.usageRecords

            delegate: Column {
                id: usageRow

                required property string modelData
                property var line: null

                width: root.width
                visible: !root.picking && line !== null

                FileView {
                    path: root.usageDir + usageRow.modelData + ".json"
                    printErrors: false
                    onLoaded: usageRow.line = Agents.usage(text(), root.tx, Date.now(), usageRow.modelData)
                }

                Text {
                    width: parent.width
                    text: usageRow.line ? usageRow.line.name : ""
                    color: Theme.foreground
                    elide: Text.ElideRight
                    textFormat: Text.PlainText
                    font.family: Theme.fontFamily
                    font.pixelSize: Theme.font.body
                    font.bold: true
                }

                Text {
                    width: parent.width
                    visible: text !== ""
                    text: usageRow.line ? usageRow.line.detail : ""
                    color: Theme.dim(Theme.foreground)
                    elide: Text.ElideRight
                    textFormat: Text.PlainText
                    font.family: Theme.fontMono
                    font.pixelSize: Theme.font.caption
                }

                // Several accounts: one line each, the one in use first.
                Repeater {
                    model: usageRow.line ? usageRow.line.accounts : []

                    delegate: Text {
                        required property var modelData

                        width: usageRow.width
                        text: (modelData.active ? "● " : "○ ") + modelData.label + " · " + modelData.detail
                        color: modelData.active ? Theme.foreground : Theme.dim(Theme.foreground)
                        elide: Text.ElideRight
                        textFormat: Text.PlainText
                        font.family: Theme.fontMono
                        font.pixelSize: Theme.font.caption
                    }
                }
            }
        }
    }
}
