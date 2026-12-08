import QtQuick
import Quickshell
import Quickshell.Io
import qs.Haseen
import qs.Haseen.Widgets
import "Themegen.js" as Model
import "Wallhaven.js" as Wh
// The image list and its thumbnail card are haseen.imagepicker's, shared
// rather than copied: both panels scan the same directories the same way.
import "../haseen.imagepicker" as Picker
import "../haseen.imagepicker/Images.js" as Images

// haseen.themegen: build a theme from an image with matugen. Pick an image in
// the grid, a scheme and dark or light; the preview shows the palette as
// swatches and on a small mock desktop. Save writes the theme
// (`haseen theme generate … --no-apply`), Apply writes it and switches to it.
// The source switch picks between the user's own images and Wallhaven
// (plan 072, WallhavenGrid.qml): a search, sort chips and a paged grid whose
// pick is downloaded with `haseen wallhaven get` and then previewed the same.
// Both sources show two rows of thumbnails in an area of one height, and the
// preview keeps its place while it is made, so the centred panel never
// changes size under the pointer. The header names the active stage's keys
// on a line of their own; notes and errors sit beside the title.
// Keys (plans 083, 086) go in three stages, the active one framed in the accent.
// The search field: type to filter (to search, on Wallhaven); Enter (searching
// first on Wallhaven) or Down moves to the pictures. The pictures: h/j/k/l or
// the arrows move, Enter picks (downloads, on Wallhaven), and Space opens Quick
// Look. It shows the local file, or Wallhaven's thumbs.large, the cached
// thumbs.small until that lands (plan 242); Space or Escape closes it, Enter
// picks, and h/j/k/l or the arrows browse. The palette: h/j/k/l or the arrows
// change the scheme, Enter applies once the preview is of the picture picked.
// Tab flips dark/light, n puts the keys in the name field (plan 242; Enter
// there saves and gives them back), Ctrl+S saves, `/` goes back to the field
// and Backspace back one stage. Escape closes only Quick Look when it is
// open; otherwise the panel host closes the panel. The panel opens in the
// middle of the screen (`placement` "center"). Open with `haseen shell ipc
// panel toggle haseen.themegen` or menu Appearance › Theme Generator.
//
// Every colour comes from the CLI's --json preview: the mapping and the
// readability clamp live in bin/haseen-theme-generate only. Nothing runs
// until the panel opens: one `find`, then one matugen run per change of
// image, scheme or mode. A change while a run is busy waits for it and then
// runs once with the latest choice.
Column {
    id: root

    // Contract (architecture 5.2): every entry component gets these.
    property string pluginId
    property var settings: ({})
    property var screen: null

    // bin/haseen next to share/haseen (checkout, /usr/local, /usr).
    readonly property string cli: Paths.haseenPath + "/../../bin/haseen"
    readonly property var dirs: Images.directories(Array.isArray(settings.directories) && settings.directories.length > 0 ? settings.directories : ["~/Pictures", "~/Pictures/Wallpapers", Paths.userConfig + "/backgrounds"], Paths.home)
    readonly property int depth: typeof settings.depth === "number" && settings.depth >= 1 ? Math.round(settings.depth) : 3
    readonly property int limit: typeof settings.limit === "number" && settings.limit >= 1 ? Math.round(settings.limit) : 400
    readonly property int columns: typeof settings.columns === "number" && settings.columns >= 1 ? Math.round(settings.columns) : 4
    readonly property real pixelRatio: screen && screen.devicePixelRatio ? screen.devicePixelRatio : 1
    readonly property real screenWidth: screen && screen.width > 0 ? screen.width : 1920
    readonly property real screenHeight: screen && screen.height > 0 ? screen.height : 1080
    // Thumbnails 18 em wide (10 before plan 083), smaller only where the panel
    // would pass 60% of the screen's width or about 85% of its height.
    readonly property int cardWidth: Math.max(Theme.fontSize * 10, Math.min(Theme.fontSize * 18, Math.floor((screenWidth * 0.6 - Theme.gap) / columns) - Theme.gap, Math.floor((screenHeight * 0.85 - Theme.fontSize * 28) / 2.2)))
    readonly property int cellWidth: cardWidth + Theme.gap
    // A thumbnail with its caption; both sources show two rows of them.
    readonly property int cellHeight: Math.round(cardWidth * 9 / 16) + Theme.fontSize * 2
    // The pictures area: Wallhaven's sort chips, two rows and the download
    // track with the gaps between them (its Column spacing), for the user's
    // images too, so a source switch moves nothing.
    readonly property int imagesHeight: Math.max(Math.round(Theme.fontSize * 2.1) + cellHeight * 2 + Math.max(2, Math.round(Theme.gap / 2)) + Theme.gap * 2, wallhaven.item ? wallhaven.item.implicitHeight : 0)
    // The palette mock spans two thumbnails, at the 2:1 it always had.
    readonly property int mockWidth: cardWidth * 2 + Theme.gap
    readonly property color subtle: Theme.subtle(Theme.surface)

    property var images: []
    property string query: ""
    readonly property var results: Images.filter(images, query)

    property string image: ""
    property string scheme: Model.SCHEMES.indexOf(settings.scheme) >= 0 ? settings.scheme : Model.SCHEMES[0]
    property string mode: Theme.mode === "light" ? "light" : "dark"
    property string name: ""
    // The name follows the image until the user types one.
    property bool nameEdited: false

    property var preview: Model.parsePreview("")
    // The image the preview on show was made from: Save and Apply need it to
    // be the picture picked, not one shown before (plan 083).
    property string previewImage: ""
    // The name it was made for: the note says what Save would do to that
    // name, so Save and Apply wait for a preview of the name typed (plan 233).
    property string previewName: ""
    property bool previewQueued: false
    property string notice: ""
    property bool noticeIsError: false
    property bool writing: false
    // "local" (the strip of the user's images) or "wallhaven" (plan 072).
    property string source: settings.source === "wallhaven" ? "wallhaven" : "local"
    property bool wallhavenUsed: source === "wallhaven"
    // The keyboard flow (plan 083): "search" (the text field has the focus),
    // "images" (the strip or the Wallhaven grid) or "palette" (the scheme
    // chips); in the last two the panel itself has the focus.
    property string stage: "search"
    property bool quickLookOpen: false
    readonly property int quickLookWidth: Math.max(1, Math.floor(screenWidth * 0.85))
    readonly property int quickLookHeight: Math.max(1, Math.floor(screenHeight * 0.68))
    readonly property string quickLookPath: {
        if (source === "wallhaven")
            return wallhaven.item ? wallhaven.item.largePath || wallhaven.item.previewPath : "";
        return image;
    }
    // What Quick Look shows while its picture loads: the small thumbnail the
    // grid shows, until Wallhaven's large one is drawn (plan 242).
    readonly property string quickLookPlaceholder: source === "wallhaven" && wallhaven.item ? wallhaven.item.previewPath : ""
    readonly property bool downloading: wallhaven.item !== null && wallhaven.item.fetching
    // Save and Apply only for the picture on show: never while its download
    // or a preview run is still to land, so Enter cannot apply a half-loaded
    // pick (plan 083). A Wallhaven pick drops the picture before it lands,
    // and a failed download leaves none, so Enter never applies an older one.
    // A download only holds Wallhaven's pick: back on the user's own images,
    // their pick is ready while it runs (plan 233).
    readonly property bool ready: image !== "" && previewImage === image && previewName === name && preview.ok && !previewProc.running && !previewQueued && !(source === "wallhaven" && downloading) && !writing && Model.validName(name) && Model.canWrite(preview.target)
    // What the pictures area says when the user's images show none: still
    // looking, or nothing matches the filter (plan 233).
    readonly property string emptyText: {
        if (source !== "local" || quickLookOpen || results.length > 0)
            return "";
        if (scanProc.running)
            return I18n.tr("Loading…");
        return query.trim() !== "" ? I18n.tr("No matches for \"%1\"", query.trim()) : "";
    }
    readonly property string hint: {
        if (quickLookOpen)
            return I18n.tr("Space or Esc closes · h/j/k/l or arrows browse · Enter picks");
        if (stage === "images")
            return source === "wallhaven" ? I18n.tr("h j k l or arrows move · Enter downloads · Space quick look · / search · Esc closes") : I18n.tr("h j k l or arrows move · Enter picks · Space quick look · / search · Esc closes");
        if (stage === "palette")
            return ready ? I18n.tr("h j k l or arrows: scheme · Tab dark/light · n names · Enter applies · Ctrl+S saves · Backspace: pictures") : I18n.tr("h j k l or arrows: scheme · Tab dark/light · n names · Enter applies once ready · Ctrl+S saves · Backspace: pictures");
        return source === "wallhaven" ? I18n.tr("Enter searches · Down: pictures · Esc closes") : I18n.tr("Enter or Down: pictures · Esc closes");
    }

    function closeQuickLook(): void {
        if (!quickLookOpen)
            return;
        quickLookOpen = false;
        Qt.callLater(() => root.forceActiveFocus());
    }

    function openQuickLook(): void {
        if (source === "wallhaven") {
            if (!wallhaven.item || wallhaven.item.currentIndex < 0)
                return;
        } else if (results.length === 0 || strip.currentIndex < 0) {
            return;
        }
        quickLookOpen = true;
    }

    function quickLookMove(delta: int): void {
        if (source === "wallhaven") {
            if (wallhaven.item)
                wallhaven.item.move(delta, 0);
        } else if (results.length > 0) {
            strip.currentIndex = Math.max(0, Math.min(results.length - 1, strip.currentIndex + delta));
        }
    }

    function pickQuickLook(): void {
        closeQuickLook();
        choose();
    }

    function handleQuickLookKey(key: int, modifiers: int): bool {
        if (!quickLookOpen || (modifiers & (Qt.ControlModifier | Qt.AltModifier | Qt.MetaModifier)))
            return false;
        // Sideways keys move on screen: in a mirrored (right-to-left) panel
        // the pictures run from the right, so left is the next one.
        const side = root.LayoutMirroring.enabled ? -1 : 1;
        switch (key) {
        case Qt.Key_Space:
        case Qt.Key_Escape:
            closeQuickLook();
            return true;
        case Qt.Key_Return:
        case Qt.Key_Enter:
            pickQuickLook();
            return true;
        case Qt.Key_Up:
        case Qt.Key_K:
            quickLookMove(-1);
            return true;
        case Qt.Key_Left:
        case Qt.Key_H:
            quickLookMove(-side);
            return true;
        case Qt.Key_Down:
        case Qt.Key_J:
            quickLookMove(1);
            return true;
        case Qt.Key_Right:
        case Qt.Key_L:
            quickLookMove(side);
            return true;
        default:
            return false;
        }
    }

    function close(): void {
        const win = QsWindow.window;
        if (win && typeof win.closeRequested === "function")
            win.closeRequested();
    }

    // The header note: an error in the urgent colour, anything else muted.
    function say(text: string, error: bool): void {
        notice = text;
        noticeIsError = error && text !== "";
    }

    function refresh(): void {
        if (image === "")
            return;
        // A name the CLI would refuse (the field shows it in red): no run,
        // and a run queued while it was still valid is dropped, so typing
        // `ab!` never flashes the CLI's error mid-word (plan 233). An empty
        // field still previews, under the picture's own name.
        if (name !== "" && !Model.validName(name)) {
            previewQueued = false;
            return;
        }
        if (previewProc.running) {
            previewQueued = true;
            return;
        }
        say("", false);
        previewProc.command = Model.previewArgv(cli, image, scheme, mode, name);
        previewProc.image = image;
        previewProc.name = name;
        previewProc.running = true;
    }

    function pick(index: int): void {
        const entry = results[index];
        const path = entry ? entry.path : "";
        // The results change and the strip's index moves in one step: one run.
        if (path === image)
            return;
        image = path;
        if (!nameEdited)
            name = image !== "" ? Model.defaultName(image) : "";
        // No match: the palette of the picture before goes with it (plan 233).
        if (image === "") {
            previewImage = "";
            previewName = "";
            preview = Model.parsePreview("");
        }
        refresh();
    }

    function setStage(value: string): void {
        if (value !== "search" && value !== "images" && value !== "palette")
            return;
        stage = value;
        if (value === "search")
            input.forceActiveFocus();
        else
            root.forceActiveFocus();
    }

    // Enter in the field: the filter is live already; on Wallhaven, search.
    // The pictures are next either way.
    function submit(): void {
        if (source === "wallhaven" && wallhaven.item)
            wallhaven.item.search(input.text);
        setStage("images");
    }

    // Enter on a picture: a local one is previewed already, a Wallhaven one
    // is downloaded now. The palette is next either way.
    function choose(): void {
        if (source === "wallhaven") {
            if (!wallhaven.item || wallhaven.item.currentIndex < 0)
                return;
            wallhaven.item.select(wallhaven.item.currentIndex);
        } else {
            if (results.length === 0)
                return;
            pick(strip.currentIndex);
        }
        setStage("palette");
    }

    // Enter on the palette: Apply, once the preview is of the picture picked.
    function confirm(): void {
        if (ready)
            write(true);
        else if (source === "wallhaven" && downloading)
            say(I18n.tr("still downloading: Enter applies once the preview shows"), false);
    }

    // The panel-stage keys; false leaves a key for the field or the host.
    // Ctrl, Alt and Super chords are the shortcuts'.
    function handleKey(key: int, modifiers: int): bool {
        if (quickLookOpen)
            return handleQuickLookKey(key, modifiers);
        if (stage === "search" || !root.activeFocus || (modifiers & (Qt.ControlModifier | Qt.AltModifier | Qt.MetaModifier)))
            return false;
        let dx = 0;
        let dy = 0;
        switch (key) {
        case Qt.Key_Left:
        case Qt.Key_H:
            dx = -1;
            break;
        case Qt.Key_Right:
        case Qt.Key_L:
            dx = 1;
            break;
        case Qt.Key_Up:
        case Qt.Key_K:
            dy = -1;
            break;
        case Qt.Key_Down:
        case Qt.Key_J:
            dy = 1;
            break;
        case Qt.Key_Return:
        case Qt.Key_Enter:
            if (stage === "images")
                choose();
            else
                confirm();
            return true;
        case Qt.Key_Space:
            if (stage === "images") {
                openQuickLook();
                return true;
            }
            return false;
        case Qt.Key_Backspace:
            setStage(stage === "palette" ? "images" : "search");
            return true;
        case Qt.Key_Slash:
            setStage("search");
            return true;
        case Qt.Key_Tab:
            setMode(Model.cycle(Model.MODES, mode, 1));
            return true;
        case Qt.Key_N:
            if (stage === "palette") {
                focusName();
                return true;
            }
            return false;
        default:
            return false;
        }
        // Sideways keys move on screen: in a mirrored (right-to-left) panel
        // the pictures and the scheme chips run from the right.
        if (root.LayoutMirroring.enabled)
            dx = -dx;
        if (stage === "images")
            move(dx, dy);
        else
            setScheme(Model.cycle(Model.SCHEMES, scheme, dx + dy));
        return true;
    }

    // The name field takes the keys (n, plan 242), its text selected so a
    // typed name replaces the suggested one. This key press is accepted
    // here, so the n itself is not typed into the field.
    function focusName(): void {
        nameInput.forceActiveFocus();
        nameInput.selectAll();
    }

    function setScheme(value: string): void {
        if (Model.SCHEMES.indexOf(value) < 0 || value === scheme)
            return;
        scheme = value;
        refresh();
    }

    function setMode(value: string): void {
        if (Model.MODES.indexOf(value) < 0 || value === mode)
            return;
        mode = value;
        refresh();
    }

    function setName(value: string): void {
        nameEdited = value !== "";
        name = nameEdited ? value : Model.defaultName(image);
        nameInput.text = name;
        refresh();
    }

    function write(apply: bool): void {
        if (!ready) {
            // A name typed a moment ago: its preview is still to land.
            if (previewProc.running || previewQueued)
                say(I18n.tr("previewing %1…", name), false);
            return;
        }
        writing = true;
        say(apply ? I18n.tr("applying %1…", name) : I18n.tr("saving %1…", name), false);
        writeProc.apply = apply;
        writeProc.command = Model.writeArgv(cli, image, scheme, mode, name, apply);
        writeProc.running = true;
    }

    // My wallpapers or Wallhaven. Back on the user's own images, the strip's
    // picture is previewed again.
    function setSource(value: string): void {
        if ((value !== "local" && value !== "wallhaven") || value === source)
            return;
        source = value;
        input.text = "";
        // onTextChanged may not fire (the field was empty already on
        // Wallhaven), so the local filter is cleared here (plan 233).
        query = "";
        if (value === "wallhaven") {
            wallhavenUsed = true;
            return;
        }
        image = "";
        pick(strip.currentIndex);
    }

    // The pictures: the user's grid or the Wallhaven grid, by one sideways
    // and by a row up and down. Moving downloads nothing.
    function move(dx: int, dy: int): void {
        if (source === "wallhaven") {
            if (wallhaven.item)
                wallhaven.item.move(dx, dy);
        } else {
            const next = Wh.gridStep(strip.currentIndex, results.length, columns, dx, dy);
            if (next >= 0)
                strip.currentIndex = next;
        }
    }

    // A picture `haseen wallhaven get` saved: previewed like the user's own,
    // named after its wallhaven id until the user types a name.
    function useDownload(path: string, id: string): void {
        // Landed after a switch to My wallpapers: the local pick stays
        // (plan 233). Picking it again on Wallhaven reuses the file.
        if (source !== "wallhaven")
            return;
        image = path;
        if (!nameEdited)
            name = Wh.themeName(id);
        refresh();
    }

    // A Wallhaven pick: the picture on show is not the one picked any more.
    // The palette is next, by key or by a click on the card (plan 233).
    function awaitDownload(): void {
        if (source !== "wallhaven")
            return;
        image = "";
        previewImage = "";
        previewName = "";
        preview = Model.parsePreview("");
        setStage("palette");
    }

    // The pick did not download: back to the pictures, with the error shown.
    function downloadFailed(): void {
        if (source === "wallhaven" && stage === "palette")
            setStage("images");
    }

    onResultsChanged: {
        strip.currentIndex = 0;
        if (source === "local")
            pick(0);
    }

    width: quickLookOpen ? quickLookWidth : columns * cellWidth + Theme.gap
    spacing: Theme.gap
    focus: true
    // Escape closes Quick Look before PanelPopup's window shortcut.
    Keys.onShortcutOverride: event => event.accepted = root.quickLookOpen && event.key === Qt.Key_Escape
    Keys.onPressed: event => event.accepted = root.handleKey(event.key, event.modifiers)

    Component.onCompleted: {
        if (dirs.length === 0)
            say(I18n.tr("no directories configured"), true);
        else
            scanProc.running = true;
        input.forceActiveFocus();
    }

    Shortcut {
        sequence: "Ctrl+S"
        context: Qt.WindowShortcut
        onActivated: root.write(false)
    }

    // Test hook (settings.debugIpc): drive the open panel over IPC, so a
    // smoke test or a screenshot never injects keys into the session.
    IpcHandler {
        target: "haseen.themegen"
        enabled: root.settings.debugIpc === true

        function setQuery(text: string): void {
            input.text = text;
        }

        function move(delta: int): void {
            root.move(delta, 0);
        }

        function setScheme(value: string): void {
            root.setScheme(value);
        }

        function setMode(value: string): void {
            root.setMode(value);
        }

        function setName(value: string): void {
            root.setName(value);
        }

        function save(): void {
            root.write(false);
        }

        function apply(): void {
            root.write(true);
        }

        function setSource(value: string): void {
            root.setSource(value);
        }

        function search(text: string): void {
            input.text = text;
            if (wallhaven.item)
                wallhaven.item.search(text);
        }

        function setSort(value: string): void {
            if (wallhaven.item)
                wallhaven.item.setSort(value);
        }

        function more(): void {
            if (wallhaven.item)
                wallhaven.item.more();
        }

        function pickResult(index: int): void {
            if (wallhaven.item)
                wallhaven.item.select(index);
        }

        // The name field takes the keys, as a click in it does.
        function focusName(): void {
            nameInput.forceActiveFocus();
        }

        function state(): string {
            return JSON.stringify({
                count: root.images.length,
                shown: root.results.length,
                source: root.source,
                image: root.image,
                scheme: root.scheme,
                mode: root.mode,
                name: root.name,
                busy: previewProc.running || root.writing,
                ready: root.ready,
                preview: root.preview,
                notice: root.notice,
                stage: root.stage,
                quickLook: root.quickLookOpen,
                quickLookPath: root.quickLookPath,
                quickLookSource: quickLook.imageSource,
                quickLookPlaceholder: quickLook.placeholderSource,
                hint: root.hint,
                query: input.text,
                filter: root.query,
                empty: root.emptyText,
                previewName: root.previewName,
                nameFocus: nameInput.activeFocus,
                nameSelected: nameInput.selectedText,
                strip: strip.currentIndex,
                wallhaven: wallhaven.item ? {
                    count: wallhaven.item.count,
                    page: wallhaven.item.page,
                    lastPage: wallhaven.item.lastPage,
                    sort: wallhaven.item.sort,
                    current: wallhaven.item.currentIndex,
                    scrollY: wallhaven.item.scrollY,
                    downloading: wallhaven.item.downloading
                } : null
            });
        }
    }

    // Existing files only, so no card asks for an image that is not there. A
    // missing directory makes find exit 1; its output still counts.
    Process {
        id: scanProc

        command: {
            const argv = ["find", "-L"].concat(root.dirs);
            argv.push("-maxdepth", String(root.depth), "-type", "f", "(");
            // Only what `haseen theme generate` takes (its IMAGE_TYPES, the
            // background's list): an AVIF could never be previewed (plan 233).
            const extensions = Images.extensionsFor(false);
            for (let i = 0; i < extensions.length; i++) {
                if (i > 0)
                    argv.push("-o");
                argv.push("-iname", "*." + extensions[i]);
            }
            argv.push(")", "-print");
            return argv;
        }
        stdout: StdioCollector {
            id: scanOut
        }
        // "No such file or directory" for an absent dir: expected, not news.
        stderr: StdioCollector {}
        onExited: {
            const found = Images.parseList(scanOut.text);
            root.images = found.slice(0, root.limit);
            if (found.length === 0)
                root.say(I18n.tr("no images in %1", root.dirs.join(", ")), true);
            else if (found.length > root.limit)
                root.say(I18n.tr("showing %1 of %2", root.limit, found.length), false);
        }
    }

    Process {
        id: previewProc

        // The image and the name this run is for.
        property string image: ""
        property string name: ""

        stdout: StdioCollector {
            id: previewOut
        }
        stderr: StdioCollector {
            id: previewErr
        }
        onExited: code => {
            // A Wallhaven pick dropped the picture meanwhile: nothing to show.
            // Otherwise `previewImage` says which picture this palette is of.
            const ok = code === 0 && root.image !== "";
            root.preview = ok ? Model.parsePreview(previewOut.text) : Model.parsePreview("");
            root.previewImage = ok ? previewProc.image : "";
            root.previewName = ok ? previewProc.name : "";
            if (code !== 0 && root.image !== "")
                root.say(Model.errorLine(previewErr.text, I18n.tr("haseen theme generate failed")), true);
            if (root.previewQueued) {
                root.previewQueued = false;
                root.refresh();
            }
        }
    }

    Process {
        id: writeProc

        property bool apply: false

        stdout: StdioCollector {}
        stderr: StdioCollector {
            id: writeErr
        }
        onExited: code => {
            root.writing = false;
            if (code !== 0) {
                root.say(Model.errorLine(writeErr.text, I18n.tr("haseen theme generate failed")), true);
                return;
            }
            if (writeProc.apply) {
                root.close();
                return;
            }
            // The preview again, so the name now reads as ours; then the note.
            root.refresh();
            root.say(I18n.tr("saved %1 (haseen theme set %1)", root.name), false);
        }
    }

    Item {
        width: parent.width
        height: title.implicitHeight

        Text {
            id: title

            anchors.left: parent.left
            text: root.quickLookOpen ? I18n.tr("Quick Look") : I18n.tr("Theme generator")
            color: Theme.foreground
            font.family: Theme.fontFamily
            font.pixelSize: Theme.font.title
            font.bold: true
        }

        // The latest note, the run in progress or an error, beside the title.
        Text {
            anchors.right: parent.right
            anchors.baseline: title.baseline
            width: Math.min(implicitWidth, parent.width - title.width - Theme.gap * 2)
            horizontalAlignment: Text.AlignRight
            textFormat: Text.PlainText
            text: root.notice !== "" ? root.notice : previewProc.running ? I18n.tr("generating…") : ""
            color: root.noticeIsError ? Theme.urgent : root.subtle
            elide: Text.ElideRight
            font.family: Theme.fontFamily
            font.pixelSize: Theme.font.bodySmall
        }
    }

    // The current stage's keys, always whole: wrapped, never cut.
    Text {
        width: parent.width
        text: root.hint
        textFormat: Text.PlainText
        color: root.subtle
        wrapMode: Text.WordWrap
        font.family: Theme.fontFamily
        font.pixelSize: Theme.font.bodySmall
    }

    Row {
        anchors.left: parent.left
        visible: !root.quickLookOpen
        spacing: Math.round(Theme.gap / 2)

        Repeater {
            model: [
                {
                    key: "local",
                    label: I18n.mark("My wallpapers")
                },
                {
                    key: "wallhaven",
                    label: "Wallhaven" // i18n-ignore: the site's name
                }
            ]

            Pill {
                required property var modelData

                text: I18n.tr(modelData.label)
                active: root.source === modelData.key
                onClicked: root.setSource(modelData.key)
            }
        }
    }

    Rectangle {
        visible: !root.quickLookOpen
        width: parent.width
        height: Theme.fontSize * 2.4
        radius: Theme.radius
        color: Theme.surfaceAlt
        border.color: input.activeFocus ? Theme.accent : Theme.border
        border.width: Theme.borderWidth

        TextInput {
            id: input

            anchors.fill: parent
            anchors.leftMargin: Theme.gap * 1.5
            anchors.rightMargin: Theme.gap * 1.5
            verticalAlignment: TextInput.AlignVCenter
            focus: true
            color: Theme.foreground
            selectionColor: Theme.selection
            font.family: Theme.fontFamily
            font.pixelSize: Theme.font.body
            onTextChanged: if (root.source === "local")
                root.query = text
            // Enter (a search first, on Wallhaven) or Down: to the pictures.
            // Keys, not onAccepted: TextInput passes an accepted Return on to
            // its parent, where the pictures stage would take it as a pick.
            Keys.onReturnPressed: root.submit()
            Keys.onEnterPressed: root.submit()
            // A click in the field is the search stage too.
            onActiveFocusChanged: if (activeFocus)
                root.stage = "search"
            Keys.onDownPressed: root.setStage("images")
            Keys.onTabPressed: root.setMode(Model.cycle(Model.MODES, root.mode, 1))

            Text {
                anchors.left: parent.left
                anchors.verticalCenter: parent.verticalCenter
                text: root.source === "wallhaven" ? I18n.tr("search wallhaven · Enter searches") : I18n.tr("filter images")
                color: root.subtle
                visible: input.text === ""
                font: input.font
            }
        }
    }

    StageFrame {
        x: -pad
        width: parent.width + pad * 2
        active: root.stage === "images"

        Item {
            width: parent.width
            height: root.quickLookOpen ? root.quickLookHeight : root.imagesHeight

            GridView {
                id: strip

                width: parent.width
                height: root.cellHeight * 2
                cellWidth: root.cellWidth
                cellHeight: root.cellHeight
                clip: true
                boundsBehavior: Flickable.StopAtBounds
                highlightMoveDuration: 0
                visible: root.source === "local" && !root.quickLookOpen
                model: root.results
                onCurrentIndexChanged: {
                    positionViewAtIndex(currentIndex, GridView.Contain);
                    if (root.source === "local")
                        root.pick(currentIndex);
                }

                delegate: Picker.ImageCard {
                    required property var modelData
                    required property int index

                    width: root.cardWidth
                    path: modelData.path
                    label: modelData.label
                    selected: GridView.isCurrentItem
                    pixelRatio: root.pixelRatio
                    // A click is the pictures stage too, so the next key
                    // moves the selection, not the filter (plan 233).
                    onPicked: {
                        strip.currentIndex = index;
                        root.setStage("images");
                    }
                }

                ScrollMark {
                    view: strip
                }
            }

            Text {
                anchors.centerIn: strip
                width: strip.width - Theme.gap * 2
                horizontalAlignment: Text.AlignHCenter
                wrapMode: Text.Wrap
                textFormat: Text.PlainText
                visible: text !== ""
                text: root.emptyText
                color: root.subtle
                font.family: Theme.fontFamily
                font.pixelSize: Theme.font.body
            }

            // Loaded on the first switch to Wallhaven and kept, so switching back
            // and forth keeps the results.
            Loader {
                id: wallhaven

                width: parent.width
                active: root.wallhavenUsed
                visible: root.source === "wallhaven" && !root.quickLookOpen

                sourceComponent: WallhavenGrid {
                    cli: root.cli
                    columns: root.columns
                    cardWidth: root.cardWidth
                    pixelRatio: root.pixelRatio
                    wantLarge: root.quickLookOpen && root.source === "wallhaven"
                    // Back on My wallpapers, a download's notes are not news.
                    onSaid: (text, error) => {
                        if (root.source === "wallhaven")
                            root.say(text, error);
                    }
                    onStarted: root.awaitDownload()
                    onPicked: (path, id) => root.useDownload(path, id)
                    onFailed: root.downloadFailed()
                    Component.onCompleted: search("")
                }
            }
            QuickLook {
                id: quickLook
                anchors.fill: parent
                visible: root.quickLookOpen
                z: 1
                imagePath: root.quickLookOpen ? root.quickLookPath : ""
                placeholderPath: root.quickLookOpen ? root.quickLookPlaceholder : ""
                pixelRatio: root.pixelRatio
            }
        }
    }

    StageFrame {
        x: -pad
        width: parent.width + pad * 2
        active: root.stage === "palette"
        visible: !root.quickLookOpen

        Flow {
            width: parent.width
            spacing: Math.round(Theme.gap / 2)

            Repeater {
                model: Model.SCHEMES

                Pill {
                    required property string modelData

                    text: I18n.tr(Model.schemeLabel(modelData))
                    active: root.scheme === modelData
                    onClicked: root.setScheme(modelData)
                }
            }
        }

        Row {
            anchors.left: parent.left
            spacing: Math.round(Theme.gap / 2)

            Repeater {
                model: Model.MODES

                Pill {
                    required property string modelData

                    text: I18n.tr(Model.schemeLabel(modelData))
                    active: root.mode === modelData
                    onClicked: root.setMode(modelData)
                }
            }

            Item {
                width: Theme.gap
                height: 1
            }

            Rectangle {
                width: Theme.fontSize * 14
                height: Math.round(Theme.fontSize * 2.1)
                radius: Theme.radius
                color: Theme.surfaceAlt
                border.color: nameInput.activeFocus ? Theme.accent : Model.validName(root.name) || root.image === "" ? Theme.border : Theme.urgent
                border.width: Theme.borderWidth

                TextInput {
                    id: nameInput

                    anchors.fill: parent
                    anchors.leftMargin: Theme.gap
                    anchors.rightMargin: Theme.gap
                    verticalAlignment: TextInput.AlignVCenter
                    text: root.name
                    color: Theme.foreground
                    selectionColor: Theme.selection
                    clip: true
                    font.family: Theme.fontMono
                    font.pixelSize: Theme.font.bodySmall
                    // Each valid name is previewed as it is typed, so the note
                    // and Save/Apply speak for it (plan 233); previewQueued
                    // folds a burst of keys into one more run.
                    onTextEdited: {
                        root.nameEdited = text !== "";
                        root.name = text;
                        if (Model.validName(text))
                            root.refresh();
                    }
                    onEditingFinished: root.refresh()
                    // Saved, the keys go back to the palette, as the hint
                    // says; later, so this Return does not reach the panel.
                    // Still previewing, the field keeps them for another Enter.
                    onAccepted: {
                        const saving = root.ready;
                        root.write(false);
                        if (saving)
                            Qt.callLater(() => root.setStage("palette"));
                    }
                }
            }

            Pill {
                text: I18n.tr("Save")
                enabled: root.ready
                onClicked: root.write(false)
            }

            Pill {
                text: I18n.tr("Apply")
                active: true
                enabled: root.ready
                onClicked: root.write(true)
            }
        }
    }

    // Built from a complete preview only: the mock never draws half a palette.
    // Its place is kept while there is none, so the panel keeps its height.
    Loader {
        visible: !root.quickLookOpen
        width: parent.width
        height: Math.round(root.mockWidth / 2)
        active: root.preview.ok

        sourceComponent: Row {
            spacing: Theme.gap

            PaletteMock {
                width: root.mockWidth
                height: Math.round(root.mockWidth / 2)
                colors: root.preview.colors
                image: root.image
                pixelRatio: root.pixelRatio
            }

            Column {
                spacing: Theme.gap

                Swatches {
                    colors: root.preview.colors
                    // Seven swatches (the anchor row) across what the mock leaves.
                    swatch: Math.floor((root.width - root.mockWidth - Theme.gap * 2 - Math.round(Theme.gap / 2) * 6) / 7)
                }

                Text {
                    width: root.width - root.mockWidth - Theme.gap * 2
                    wrapMode: Text.Wrap
                    textFormat: Text.PlainText
                    text: {
                        const parts = [I18n.tr("source %1", root.preview.source)];
                        const note = Model.targetNote(root.preview.target, root.preview.name, (text, ...args) => I18n.tr(text, ...args));
                        if (note !== "")
                            parts.push(note);
                        if (root.preview.clamped.length > 0)
                            parts.push(I18n.tr("clamped: %1", root.preview.clamped.join(", ")));
                        return parts.join(" · ");
                    }
                    color: Model.canWrite(root.preview.target) ? root.subtle : Theme.urgent
                    font.family: Theme.fontFamily
                    font.pixelSize: Theme.font.caption
                }
            }
        }
    }

}
