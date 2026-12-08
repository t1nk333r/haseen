// Adapted from SettingsPanel.qml (the Plugins section and its delete flow)
// and components/DynamicSettingsForm.qml of the owner's fork t1nk33r.settings
// 1.1.0 of AyushKr2003/shell-settings (MIT, Copyright (c) AyushKr2003); see
// LICENSE and UPSTREAM.md beside this file.
// haseen (plan 096): the plugin manager only. Rows come from the shell's own
// registry; every change goes through haseen's CLI (plugin enable, disable,
// settings, uninstall); the Bar, Idle, install and drawer sections of the
// fork are not here, because haseen already has those surfaces.
import QtQuick
import Quickshell
import Quickshell.Io
import qs.Haseen
import qs.Haseen.Widgets
import "Model.js" as Model

// Every plugin the shell knows: search and filter, turn one on or off, edit
// the settings its manifest declares, and delete the ones installed under
// ~/.config/haseen/plugins (alone or a selection, in one process, with a
// summary). Built-in plugins and the read-only Omarchy and DMS plugin
// directories are never offered for deletion; `haseen plugin uninstall`
// refuses them too.
Column {
    id: root

    // Contract (architecture 5.2): every entry component gets these.
    property string pluginId
    property var settings: ({})
    property var screen: null

    readonly property string bin: Paths.haseenPath.replace(/\/share\/haseen\/?$/, "") + "/bin"
    readonly property var allRows: Model.rows(Plugins.registry, id => ({
                listed: Config.isListed(id),
                enabled: Config.isEnabled(id)
            }), Paths.userPlugins)
    property string filter: "all"
    property string query: ""
    readonly property var shown: Model.filterRows(allRows, filter, query)
    // The keyboard cursor over `shown`; -1 until a key moves it (plan 236).
    property int cursor: -1
    property var selected: ({})
    readonly property var selectedNames: Object.keys(selected).filter(k => selected[k])
    property string confirmDelete: ""
    property string notice: ""
    property string busyId: ""

    // The settings form, when one plugin's is open.
    property string formId: ""
    property var edits: ({})
    property var resets: []
    property var fieldErrors: ({})
    readonly property var formRecord: formId !== "" ? Plugins.registry[formId] : null
    readonly property var formFields: formRecord ? Model.fields(formRecord.settings, (Config.pluginEntry(formId) || {}).settings) : []
    readonly property bool formDirty: Object.keys(edits).length > 0 || resets.length > 0
    // Escape or Back on a form with unsaved changes asks first (plan 247):
    // "close" when Escape asked (the panel closes), "back" when Back did
    // (the list shows); "" when nothing is asked.
    property string leaveAsked: ""
    // The field that had the keys when the question showed (-1: none).
    property int leaveField: -1

    function moveCursor(dy: int): void {
        if (shown.length === 0)
            return;
        cursor = cursor < 0 ? (dy > 0 ? 0 : shown.length - 1) : Math.max(0, Math.min(shown.length - 1, cursor + dy));
    }

    // Enter opens the cursor row's settings; with `toggle` (Shift+Enter or
    // Ctrl+Space) it turns the plugin on or off instead.
    function activateCursor(toggle: bool): void {
        const row = cursor >= 0 && cursor < shown.length ? shown[cursor] : null;
        if (!row)
            return;
        if (toggle) {
            if (row.valid && busyId === "")
                setEnabled(row, !Model.isOn(row));
        } else if (row.settingKeys.length > 0) {
            openForm(row.id);
        }
    }

    onFilterChanged: cursor = -1
    onQueryChanged: cursor = -1
    onShownChanged: if (cursor > shown.length - 1)
        cursor = shown.length - 1

    function setEnabled(row: var, on: bool): void {
        if (cli.running)
            return;
        busyId = row.id;
        cli.enabling = on;
        cli.target = row.id;
        cli.command = [root.bin + "/haseen-plugin-" + (on ? "enable" : "disable"), row.id];
        cli.running = true;
    }

    function openForm(id: string): void {
        formId = id;
        leaveAsked = "";
        // The search box is hidden with the list: keys left with it would
        // edit a query no one sees, and Enter would reopen a form.
        root.forceActiveFocus();
        edits = {};
        resets = [];
        fieldErrors = {};
        notice = "";
    }

    function closeForm(): void {
        formId = "";
        leaveAsked = "";
        search.forceActiveFocus();
    }

    // Staged edits and resets, or text typed in a field and not yet staged.
    function unsaved(): bool {
        if (formDirty)
            return true;
        for (let i = 0; i < fieldRepeater.count; i++) {
            const item = fieldRepeater.itemAt(i);
            if (item && item.typed())
                return true;
        }
        return false;
    }

    // Escape ("close") or Back ("back"): a clean form goes at once, as
    // before; one with changes asks inline, and asked again, drops them.
    function leave(action: string): void {
        // Asked again the same way, it drops the changes; Back while
        // Escape's question shows asks Back's question instead.
        if (leaveAsked !== "") {
            if (leaveAsked === action)
                discard();
            else
                leaveAsked = action;
            return;
        }
        if (!unsaved()) {
            if (action === "back")
                closeForm();
            else
                close();
            return;
        }
        // The keys come back to the form, so Enter keeps and Escape drops
        // whichever field had them; leaving the field stages what it held.
        leaveField = -1;
        for (let i = 0; i < fieldRepeater.count; i++) {
            const item = fieldRepeater.itemAt(i);
            if (item && item.hasKeys())
                leaveField = i;
        }
        root.forceActiveFocus();
        leaveAsked = action;
    }

    function discard(): void {
        const action = leaveAsked;
        edits = {};
        resets = [];
        fieldErrors = {};
        leaveAsked = "";
        leaveField = -1;
        if (action === "back")
            closeForm();
        else
            close();
    }

    function keepEditing(): void {
        // Enter reaches here with no question too; then it does nothing.
        if (leaveAsked === "")
            return;
        leaveAsked = "";
        const item = leaveField >= 0 ? fieldRepeater.itemAt(leaveField) : null;
        leaveField = -1;
        if (item)
            item.takeKeys();
    }

    // A save that lands for the open form leaves nothing to discard.
    function savedForm(target: string): void {
        if (formId !== target)
            return;
        edits = {};
        resets = [];
        leaveAsked = "";
        leaveField = -1;
    }

    function close(): void {
        const win = QsWindow.window;
        if (win && typeof win.closeRequested === "function")
            win.closeRequested();
    }

    function stage(field: var, text: string): void {
        const parsed = Model.parseValue(field.type, text);
        const errs = Object.assign({}, fieldErrors);
        const next = Object.assign({}, edits);
        if (!parsed.ok) {
            errs[field.key] = Model.expects(parsed.error);
            delete next[field.key];
        } else {
            delete errs[field.key];
            next[field.key] = parsed.value;
        }
        fieldErrors = errs;
        edits = next;
        resets = resets.filter(k => k !== field.key);
    }

    function reset(field: var): void {
        const next = Object.assign({}, edits);
        delete next[field.key];
        edits = next;
        if (resets.indexOf(field.key) < 0)
            resets = resets.concat([field.key]);
    }

    // One write for the whole form, through `haseen plugin settings`, which
    // takes the latest shell.json under its lock and replaces it atomically.
    // The request goes on its stdin, never in argv (the CLI's own rule), and
    // the running shell is told only once the write succeeded (plan 236).
    function save(): void {
        if (saver.running)
            return;
        // What is typed but not yet staged counts: Save takes no focus.
        for (let i = 0; i < fieldRepeater.count; i++) {
            const item = fieldRepeater.itemAt(i);
            if (item)
                item.commit();
        }
        if (!formDirty || Object.keys(fieldErrors).length > 0)
            return;
        saver.target = formId;
        saver.pending = true;
        saver.applied = Object.assign({}, edits);
        saver.payload = JSON.stringify(Model.request(formId, edits, resets));
        saver.command = [root.bin + "/haseen-plugin-settings", formId, "--yes"];
        saver.running = true;
    }

    function toggleSelected(row: var): void {
        if (row.deleteName === "")
            return;
        const next = Object.assign({}, selected);
        next[row.deleteName] = !next[row.deleteName];
        selected = next;
        confirmDelete = "";
    }

    // The first press arms, the second deletes: one process for the whole
    // selection, which runs to the end even when one fails, and reports
    // each name.
    function requestDelete(names: var): void {
        const list = names.filter(n => /^[A-Za-z0-9][A-Za-z0-9._-]*$/.test(n));
        if (list.length === 0 || deleter.running)
            return;
        const key = list.slice().sort().join(" ");
        if (confirmDelete !== key) {
            confirmDelete = key;
            notice = list.length === 1 ? I18n.tr("Press again to delete %1 from ~/.config/haseen/plugins.", list[0]) : I18n.tn("Press again to delete %1 plugin from ~/.config/haseen/plugins.", "Press again to delete %1 plugins from ~/.config/haseen/plugins.", list.length);
            return;
        }
        confirmDelete = "";
        deleter.command = ["sh", "-c", "u=$1; shift; for n do if out=$(\"$u\" \"$n\" --yes 2>&1); then echo \"ok $n\"; else echo \"fail $n $(printf '%s' \"$out\" | tail -n1)\"; fi; done", "sh", root.bin + "/haseen-plugin-uninstall"].concat(list);
        deleter.running = true;
        notice = I18n.tr("Deleting…");
    }

    width: Theme.fontSize * 34
    spacing: Theme.gap

    Component.onCompleted: search.forceActiveFocus()

    // PanelPopup's window Shortcut takes Escape before any item; on a form
    // with unsaved changes, or while the question is up, the form takes it
    // (plan 247). A field's key events reach here when the field ignores them.
    Keys.onShortcutOverride: event => event.accepted = event.key === Qt.Key_Escape && formId !== "" && (leaveAsked !== "" || unsaved())
    Keys.onEscapePressed: if (formId !== "")
        leave("close")
    Keys.onReturnPressed: keepEditing()
    Keys.onEnterPressed: keepEditing()

    Process {
        id: cli

        property bool enabling: false
        property string target: ""

        stderr: StdioCollector {
            id: cliErr
        }
        onExited: code => {
            root.busyId = "";
            const why = cliErr.text.trim().split("\n").pop();
            root.notice = code === 0 ? "" : enabling ? I18n.tr("Could not enable %1: %2", target, why) : I18n.tr("Could not disable %1: %2", target, why);
        }
    }

    Process {
        id: saver

        property string payload: ""
        property string target: ""
        property var applied: ({})
        // Set at start, cleared on exit: a CLI that never starts never
        // exits, so a stop without an exit is a failed start (the guard
        // Haseen/ClockSettings.qml uses).
        property bool pending: false

        stdinEnabled: true
        stdout: StdioCollector {}
        stderr: StdioCollector {
            id: saveErr
        }
        onStarted: {
            write(payload + "\n");
            stdinEnabled = false;
        }
        onRunningChanged: {
            if (running)
                return;
            Qt.callLater(() => {
                if (!saver.pending || saver.running)
                    return;
                saver.pending = false;
                saver.stdinEnabled = true;
                root.notice = I18n.tr("Could not start haseen plugin settings.");
            });
        }
        onExited: code => {
            pending = false;
            stdinEnabled = true;
            if (code === 0) {
                // The file watch reloads shell.json a moment later; until
                // then the running plugins get the saved values at once.
                for (const k in applied)
                    Config.setRuntime(["plugins", target, "settings", k], applied[k]);
                root.savedForm(target);
                root.notice = I18n.tr("Saved to shell.json.");
            } else {
                const why = saveErr.text.trim().split("\n").pop().replace(/^Error: /, "");
                root.notice = why !== "" ? I18n.tr("Could not save: %1", why) : I18n.tr("haseen plugin settings refused the change.");
            }
        }
    }

    Process {
        id: deleter

        stdout: StdioCollector {
            id: deleteOut
        }
        onExited: {
            const s = Model.deleteSummary(deleteOut.text);
            root.selected = {};
            const parts = [];
            if (s.ok.length > 0)
                parts.push(I18n.tr("Deleted %1.", s.ok.join(", ")));
            if (s.failed.length > 0)
                parts.push(I18n.tr("Not deleted: %1", s.failed.map(f => f.name + " (" + f.reason + ")").join(", ")));
            root.notice = parts.join(" ");
        }
    }

    // Test hook (settings.debugIpc): read and drive the open panel.
    IpcHandler {
        target: "haseen.settings"
        enabled: root.settings.debugIpc === true

        function state(): string {
            return JSON.stringify({
                filter: root.filter,
                shown: root.shown.map(r => r.id + ":" + Model.stateLabel(r) + ":" + r.origin + ":" + (r.deleteName !== "" ? "deletable" : "kept")),
                selected: root.selectedNames,
                notice: root.notice,
                form: root.formId,
                fields: root.formFields.map(f => f.key + "=" + JSON.stringify(f.value) + (f.set ? "*" : "")),
                edits: root.edits,
                errors: root.fieldErrors,
                cursor: root.cursor,
                leaveAsked: root.leaveAsked
            });
        }

        function setFilter(name: string): void {
            root.filter = name;
        }

        function setQuery(text: string): void {
            search.text = text;
        }

        function toggle(id: string): void {
            const row = root.allRows.find(r => r.id === id);
            if (row)
                root.setEnabled(row, !Model.isOn(row));
        }

        function form(id: string): void {
            root.openForm(id);
        }

        function edit(key: string, text: string): void {
            const f = root.formFields.find(x => x.key === key);
            if (f)
                root.stage(f, text);
        }

        function resetKey(key: string): void {
            const f = root.formFields.find(x => x.key === key);
            if (f)
                root.reset(f);
        }

        function save(): void {
            root.save();
        }

        function select(id: string): void {
            const row = root.allRows.find(r => r.id === id);
            if (row)
                root.toggleSelected(row);
        }

        function deleteSelected(): void {
            root.requestDelete(root.selectedNames);
        }

        function move(dy: int): void {
            root.moveCursor(dy);
        }

        function activate(): void {
            root.activateCursor(false);
        }
    }

    Item {
        width: parent.width
        height: Theme.fontSize * 2

        Glyph {
            id: heroGlyph

            anchors.left: parent.left
            anchors.verticalCenter: parent.verticalCenter
            glyph: "\u{f0493}"
            color: Theme.accent
        }

        Text {
            objectName: "formTitle"
            anchors.left: heroGlyph.right
            anchors.leftMargin: Theme.gap
            // A long plugin name stops short of Back instead of running under
            // it (plan 236).
            anchors.right: back.visible ? back.left : parent.right
            anchors.rightMargin: Theme.gap
            anchors.verticalCenter: parent.verticalCenter
            text: root.formRecord ? I18n.tr("%1 settings", root.formRecord.name) : I18n.tr("Plugins")
            textFormat: Text.PlainText
            elide: Text.ElideRight
            color: Theme.accent
            font.family: Theme.fontFamily
            font.pixelSize: Theme.font.title
        }

        BarButton {
            id: back

            objectName: "formBack"
            anchors.right: parent.right
            height: parent.height
            visible: root.formId !== ""
            text: I18n.tr("Back")
            color: Theme.foreground
            onClicked: root.leave("back")
        }
    }

    Text {
        width: parent.width
        visible: text !== ""
        wrapMode: Text.WordWrap
        text: root.notice
        textFormat: Text.PlainText
        color: Theme.warning
        font.family: Theme.fontFamily
        font.pixelSize: Theme.font.body
    }

    // The question, inline in the form rather than a window of its own
    // (plan 247): Escape again or Discard drops the changes, Enter or Keep
    // stays.
    Item {
        objectName: "discardRow"
        width: parent.width
        height: Theme.fontSize * 2
        visible: root.leaveAsked !== ""

        Text {
            anchors.left: parent.left
            anchors.right: keepButton.left
            anchors.rightMargin: Theme.gap
            anchors.verticalCenter: parent.verticalCenter
            text: I18n.tr("Discard unsaved changes?")
            textFormat: Text.PlainText
            elide: Text.ElideRight
            color: Theme.warning
            font.family: Theme.fontFamily
            font.pixelSize: Theme.font.body
        }

        BarButton {
            id: keepButton

            anchors.right: discardButton.left
            height: parent.height
            text: I18n.tr("Keep")
            color: Theme.foreground
            onClicked: root.keepEditing()
        }

        BarButton {
            id: discardButton

            anchors.right: parent.right
            height: parent.height
            text: I18n.tr("Discard")
            color: Theme.urgent
            onClicked: root.discard()
        }
    }

    Text {
        width: parent.width
        visible: root.leaveAsked !== ""
        text: I18n.tr("esc discard · ⏎ keep")
        textFormat: Text.PlainText
        elide: Text.ElideRight
        color: Theme.muted
        font.family: Theme.fontFamily
        font.pixelSize: Theme.font.bodySmall
    }

    // ---------------------------------------------------------------- list
    Rectangle {
        width: parent.width
        height: Theme.fontSize * 2.4
        radius: Theme.radius
        visible: root.formId === ""
        color: Theme.surfaceAlt
        border.color: search.activeFocus ? Theme.accent : Theme.border
        border.width: Theme.borderWidth

        TextInput {
            id: search

            anchors.fill: parent
            anchors.leftMargin: Theme.gap * 1.5
            verticalAlignment: TextInput.AlignVCenter
            color: Theme.foreground
            selectionColor: Theme.selection
            font.family: Theme.fontFamily
            font.pixelSize: Theme.font.subtitle
            clip: true
            onTextChanged: root.query = text
            // PanelPopup's window Shortcut takes Escape before any item;
            // with a query, Escape clears it, and the next one closes
            // (plan 236).
            Keys.onShortcutOverride: event => event.accepted = event.key === Qt.Key_Escape && text !== ""
            Keys.onEscapePressed: text = ""
            Keys.onUpPressed: root.moveCursor(-1)
            Keys.onDownPressed: root.moveCursor(1)
            Keys.onReturnPressed: event => root.activateCursor((event.modifiers & Qt.ShiftModifier) !== 0)
            Keys.onEnterPressed: event => root.activateCursor((event.modifiers & Qt.ShiftModifier) !== 0)
            Keys.onSpacePressed: event => {
                if (event.modifiers & Qt.ControlModifier)
                    root.activateCursor(true);
                else
                    event.accepted = false;
            }

            Text {
                anchors.left: parent.left
                anchors.verticalCenter: parent.verticalCenter
                visible: search.text === ""
                text: I18n.tr("Search plugins")
                color: Theme.muted
                font: search.font
            }
        }
    }

    Flow {
        width: parent.width
        spacing: 2
        visible: root.formId === ""

        Repeater {
            model: Model.FILTERS

            delegate: BarButton {
                required property string modelData

                height: Theme.fontSize * 2
                text: I18n.tr(Model.FILTER_LABELS[modelData]) + " " + Model.countFor(root.allRows, modelData)
                highlighted: root.filter === modelData
                color: Theme.foreground
                onClicked: root.filter = modelData
            }
        }
    }

    ListView {
        id: list

        width: parent.width
        height: Math.min(contentHeight, Theme.fontSize * 28)
        visible: root.formId === ""
        clip: true
        spacing: 2
        boundsBehavior: Flickable.StopAtBounds
        model: root.shown
        currentIndex: root.cursor
        highlightMoveDuration: 0
        onCurrentIndexChanged: if (currentIndex >= 0)
            positionViewAtIndex(currentIndex, ListView.Contain)

        delegate: PluginRow {
            required property var modelData
            required property int index

            width: list.width
            row: modelData
            current: index === root.cursor
            stateText: I18n.tr(Model.stateLabel(modelData))
            busy: root.busyId === modelData.id
            selected: root.selected[modelData.deleteName] === true
            onToggled: on => root.setEnabled(modelData, on)
            onOpenSettings: root.openForm(modelData.id)
            onSelect: root.toggleSelected(modelData)
            onRemove: root.requestDelete([modelData.deleteName])
        }
    }

    // Nothing matches: say so rather than leave a blank space (plan 236).
    Text {
        objectName: "empty"
        width: parent.width
        visible: root.formId === "" && root.shown.length === 0
        wrapMode: Text.WordWrap
        text: root.query.trim() !== "" ? I18n.tr("No plugin matches \"%1\".", root.query.trim()) : root.filter === "installed" ? I18n.tr("Nothing installed under ~/.config/haseen/plugins.") : I18n.tr("No plugins here.")
        textFormat: Text.PlainText
        color: Theme.muted
        font.family: Theme.fontFamily
        font.pixelSize: Theme.font.body
    }

    Item {
        width: parent.width
        height: Theme.fontSize * 2
        visible: root.formId === "" && root.selectedNames.length > 0

        BarButton {
            anchors.left: parent.left
            height: parent.height
            text: I18n.tr("Clear selection")
            color: Theme.muted
            onClicked: {
                root.selected = {};
                root.confirmDelete = "";
            }
        }

        BarButton {
            anchors.right: parent.right
            height: parent.height
            text: deleter.running ? I18n.tr("Deleting…") : I18n.tr("Delete %1", root.selectedNames.length)
            color: Theme.urgent
            onClicked: root.requestDelete(root.selectedNames)
        }
    }

    // ---------------------------------------------------------------- form
    Text {
        width: parent.width
        visible: root.formRecord !== null && root.formRecord.description !== ""
        wrapMode: Text.WordWrap
        text: root.formRecord ? root.formRecord.description : ""
        textFormat: Text.PlainText
        color: Theme.muted
        font.family: Theme.fontFamily
        font.pixelSize: Theme.font.bodySmall
    }

    Repeater {
        id: fieldRepeater

        model: root.formFields

        delegate: SettingField {
            required property var modelData

            width: root.width
            field: modelData
            pending: root.edits[modelData.key]
            hasPending: Object.prototype.hasOwnProperty.call(root.edits, modelData.key)
            resetting: root.resets.indexOf(modelData.key) >= 0
            error: root.fieldErrors[modelData.key] || ""
            onEdited: text => root.stage(modelData, text)
            onReset: root.reset(modelData)
        }
    }

    Text {
        width: parent.width
        visible: root.formId !== "" && root.formFields.length === 0
        text: I18n.tr("This plugin declares no settings.")
        color: Theme.muted
        font.family: Theme.fontFamily
        font.pixelSize: Theme.font.body
    }

    BarButton {
        anchors.left: parent.left
        visible: root.formId !== ""
        height: Theme.fontSize * 2.2
        text: saver.running ? I18n.tr("Saving…") : I18n.tr("Save")
        highlighted: root.formDirty
        color: root.formDirty ? Theme.accent : Theme.muted
        onClicked: root.save()
    }
}
