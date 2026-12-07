import QtQuick
import Quickshell
import Quickshell.Io
import qs.Haseen
import qs.Haseen.Widgets
import "Images.js" as Images

// haseen.imagepicker: the images in a few directories in Omarchy's image
// picker carousel (SkewCarousel, plan 223), over the desktop with no dim, as
// the background and theme pickers draw it. Type to filter by name, Left and
// Right (or Tab) move, Enter or a click on the selected image runs the
// configured command with the image's path appended and closes; Escape
// clears the filter, then closes. Open with
// `haseen shell ipc panel toggle haseen.imagepicker`.
//
// Adapted from Omarchy shell/plugins/image-picker (MIT, Copyright (c) David
// Heinemeier Hansson): a directory of images, picked by name, handed to
// whoever asked for one. haseen drops the thumbnail cache: Qt decodes each
// image on screen or next to it once, at the selected item's size, and the
// default action is `haseen theme bg set`, so the picked image goes through
// the same background state as the CLI. With that default the scan lists
// only the types the command takes (no AVIF).
//
// Nothing runs until the panel opens: one `find` over the configured
// directories, then one asynchronous decode per slice on screen or next to
// it.
Item {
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

    property var images: []
    property string notice: ""
    readonly property var paths: images.map(i => i.path)

    readonly property bool customCommand: Array.isArray(settings.command) && settings.command.length > 0

    // The argv a pick runs, with the image appended. Empty settings.command
    // means the background the CLI and swaybg already agree on.
    function applyCommand(path: string): var {
        const argv = customCommand ? settings.command.map(a => String(a)) : [cli, "theme", "bg", "set"];
        argv.push(path);
        return argv;
    }

    function close(): void {
        const win = QsWindow.window;
        if (win && typeof win.closeRequested === "function")
            win.closeRequested();
    }

    function apply(index: int): void {
        const image = images[index];
        if (!image)
            return;
        const argv = applyCommand(image.path);
        // A configured command may be an app (a viewer, an editor), so it gets
        // its own scope like every app the shell starts (Apps.qml); the
        // default is a haseen CLI write, which stays with the shell.
        if (customCommand)
            Apps.launch(argv);
        else
            Quickshell.execDetached(argv);
        close();
    }

    implicitWidth: carousel.implicitWidth
    implicitHeight: carousel.implicitHeight

    Component.onCompleted: {
        if (dirs.length === 0)
            notice = I18n.tr("no directories configured");
        else
            scanProc.running = true;
        carousel.forceActiveFocus();
    }

    // Test hook (settings.debugIpc): filter, move and accept over IPC while
    // the panel is open, so a smoke test never injects keys into the session.
    IpcHandler {
        target: "haseen.imagepicker"
        enabled: root.settings.debugIpc === true

        function setQuery(text: string): void {
            carousel.setFilter(text);
        }

        function move(delta: int): void {
            carousel.move(delta < 0 ? -1 : 1);
        }

        function accept(): void {
            if (carousel.hasSelection)
                root.apply(carousel.currentIndex);
        }

        function state(): string {
            const image = carousel.hasSelection ? root.images[carousel.currentIndex] : null;
            return JSON.stringify({
                dirs: root.dirs,
                count: root.images.length,
                shown: carousel.shown.length,
                current: image ? image.path : "",
                command: image ? root.applyCommand(image.path) : [],
                notice: root.notice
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
            const extensions = Images.extensionsFor(root.customCommand);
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
                root.notice = I18n.tr("no images in %1", root.dirs.join(", "));
            else if (found.length > root.limit)
                root.notice = I18n.tr("showing %1 of %2", root.limit, found.length);
        }
    }

    // A click away from the picker closes it. The carousel's card takes the
    // clicks that land on it.
    MouseArea {
        anchors.fill: parent
        onClicked: root.close()
    }

    SkewCarousel {
        id: carousel

        anchors.left: parent.left
        anchors.right: parent.right
        anchors.verticalCenter: parent.verticalCenter
        screen: root.screen
        // A narrower carousel in a panel card, for the `center` and `bar`
        // placements.
        compact: (root.settings.placement || "overlay") !== "overlay"
        names: root.paths
        filterable: true
        showLabels: root.settings.labels !== false
        notice: root.notice
        onActivated: index => root.apply(index)
        onDismissed: root.close()

        // One image, decoded at the selected item's size, so selecting a
        // slice needs no second decode. The theme's background colour fills
        // the slice until the decode finishes.
        slice: Component {
            Item {
                id: picture

                // The Loader that holds this item has the model index.
                readonly property string path: root.paths[parent ? parent.modelIndex : -1] || ""
                // Decoded, failed or nothing to decode: the carousel shows
                // itself once every slice on screen says so.
                readonly property bool ready: path === "" || photo.status === Image.Ready || photo.status === Image.Error

                Rectangle {
                    anchors.fill: parent
                    color: Theme.background
                }

                Image {
                    id: photo

                    anchors.fill: parent
                    source: picture.path !== "" ? Paths.fileUrl(picture.path) : ""
                    sourceSize.width: Math.round(carousel.geometry.expandedWidth * carousel.pixelRatio)
                    sourceSize.height: Math.round(carousel.geometry.expandedHeight * carousel.pixelRatio)
                    fillMode: Image.PreserveAspectCrop
                    asynchronous: true
                    cache: false
                }
            }
        }
    }
}
