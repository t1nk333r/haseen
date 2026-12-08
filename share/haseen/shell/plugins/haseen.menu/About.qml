import QtQuick
import Quickshell
import Quickshell.Io
import qs.Haseen
import qs.Haseen.Widgets

// The About view of haseen.menu: facts from `haseen about --facts` (OS,
// kernel, CPU, GPU, memory, uptime, haseen version) under the user's
// branding: ~/.config/haseen/branding/about.png if present, else about.txt,
// else the wordmark of the selected mark (Branding, plan 059). Facts are read
// once per refresh(), never polled.
Column {
    id: root

    required property string binDir
    readonly property string brandingDir: Paths.userConfig + "/branding"
    property var facts: []
    // The fact names `haseen about --facts` prints (bin/haseen-about), for
    // the catalog; "haseen" is a name and stays.
    readonly property var factNames: [I18n.mark("OS"), I18n.mark("Kernel"), I18n.mark("CPU"), I18n.mark("GPU"), I18n.mark("Memory"), I18n.mark("Uptime"), I18n.mark("haseen")]
    property bool hasImage: false
    property string brandText: ""

    function refresh(): void {
        factsProc.running = false;
        factsProc.running = true;
        imageCheck.reload();
        textFile.reload();
    }

    spacing: Theme.gap

    Process {
        id: factsProc

        command: ["bash", "-c", "PATH=\"$1:$PATH\"; haseen about --facts", "bash", root.binDir]
        stdout: StdioCollector {
            onStreamFinished: root.facts = text.split("\n").filter(l => l.indexOf("\t") > 0).map(l => {
                    const i = l.indexOf("\t");
                    return {
                        key: l.slice(0, i),
                        value: l.slice(i + 1)
                    };
                })
        }
    }

    // Existence check only; the Image below loads the file itself. Not
    // preloaded: the menu creates this view on every open, and only refresh()
    // (entering About) needs the answer.
    FileView {
        id: imageCheck

        path: root.brandingDir + "/about.png"
        preload: false
        printErrors: false
        blockLoading: false
        onLoaded: root.hasImage = true
        onLoadFailed: root.hasImage = false
    }

    FileView {
        id: textFile

        path: root.brandingDir + "/about.txt"
        // As imageCheck: refresh() reads it on entering About.
        preload: false
        printErrors: false
        onLoaded: root.brandText = text().replace(/\s+$/, "")
        onLoadFailed: root.brandText = ""
    }

    Image {
        anchors.horizontalCenter: parent.horizontalCenter
        visible: root.hasImage
        source: root.hasImage ? Paths.fileUrl(root.brandingDir + "/about.png") : ""
        cache: false
        fillMode: Image.PreserveAspectFit
        sourceSize.width: root.width
        sourceSize.height: Theme.fontSize * 12
    }

    BrandImage {
        anchors.horizontalCenter: parent.horizontalCenter
        visible: !root.hasImage && root.brandText === ""
        height: Theme.fontSize * 4
        width: Math.min(implicitWidth, root.width)
        path: Branding.wordmarkPath
        color: Theme.menu.selectedText
    }

    Text {
        width: parent.width
        visible: !root.hasImage && root.brandText !== ""
        text: root.brandText
        color: Theme.menu.selectedText
        horizontalAlignment: Text.AlignHCenter
        textFormat: Text.PlainText
        wrapMode: Text.NoWrap
        font.family: Theme.fontMono
        font.pixelSize: root.brandText.indexOf("\n") >= 0 ? Theme.font.caption : Theme.font.display
        font.bold: true
    }

    Grid {
        anchors.horizontalCenter: parent.horizontalCenter
        columns: 2
        columnSpacing: Theme.gap * 2
        rowSpacing: Theme.gap / 2

        Repeater {
            model: root.facts.length * 2

            Text {
                required property int index

                readonly property var fact: root.facts[Math.floor(index / 2)]

                // The keys are `haseen about --facts`' English names
                // (factNames), the values the machine's own. The menu's
                // colours, as the rows around it (plan 223 §3, plan 232).
                text: index % 2 === 0 ? I18n.tr(fact.key) : fact.value
                color: index % 2 === 0 ? Theme.menu.selectedText : Theme.menu.text
                width: index % 2 === 0 ? implicitWidth : Math.min(implicitWidth, root.width * 0.7)
                elide: Text.ElideRight
                textFormat: Text.PlainText
                font.family: Theme.fontFamily
                font.pixelSize: Theme.font.body
            }
        }
    }
}
