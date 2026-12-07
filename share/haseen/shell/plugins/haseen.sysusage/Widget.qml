import QtQuick
import Quickshell
import qs.Haseen
import qs.Haseen.Widgets

// Compact CPU / RAM / GPU percentages. Samples only while the bar shows it
// (Sampler.active). Click opens the haseen.sysusage panel (details and top
// processes). Values >= warnAt turn warning, >= 95 % urgent. No hover fill,
// a pointing hand, and each glyph's ink at the bar's icon size (OpticalGlyph),
// as the rest of the bar since plan 220.
Item {
    id: root

    // Contract (architecture 5.2): every entry component gets these.
    property string pluginId
    property var settings: ({})
    property var screen: null
    property bool vertical: false

    readonly property int warnAt: typeof settings.warnAt === "number" ? settings.warnAt : 80
    // The model holds only keys, so a new sample updates the texts in place
    // instead of rebuilding the delegates every tick.
    readonly property var keys: sampler.gpuInfo !== null ? ["cpu", "mem", "gpu"] : ["cpu", "mem"]
    readonly property var glyphs: ({
            cpu: "\uf4bc",
            mem: "\u{F035B}",
            gpu: "\u{F08AE}"
        })
    readonly property int cpu: Math.round(sampler.cpu)
    readonly property int mem: sampler.mem ? Math.round(sampler.mem.percent) : -1
    readonly property int gpu: Math.round(sampler.gpu)

    function tone(v: real): color {
        return v >= 95 ? Theme.urgent : v >= root.warnAt ? Theme.warning : Theme.barForeground;
    }

    // Without haseen-sidecar (not installed, older, or killed) there is nothing
    // to show, so the slot takes no room at all rather than showing "?".
    readonly property bool available: sampler.available
    visible: available

    // False while a clipping ancestor has no room for it: the bar parks a
    // widget for the overflow panel in a zero-size clipped cell, where it stays
    // visible but cannot be seen (as haseen.indicators/Widget.qml reads it).
    readonly property bool inView: {
        for (let item = root; item !== null; item = item.parent)
            if (item.clip && (item.width <= 0 || item.height <= 0))
                return false;
        return true;
    }

    // Vertical: the slot is the bar's width anyway; report content width
    // only (depending on the parent's width would loop through BarSection).
    implicitWidth: !available ? 0 : vertical ? grid.implicitWidth : grid.implicitWidth + Theme.gap * 2
    implicitHeight: !available ? 0 : vertical ? grid.implicitHeight + Theme.gap * 2 : Config.barHeight

    Sampler {
        id: sampler
        // Item.visible stays true inside a hidden window, so the window counts
        // too, and in a parked overflow cell, so being in view counts as well.
        active: root.visible && root.inView && (root.QsWindow.window ? root.QsWindow.window.visible : true)
        wantGpu: root.settings.showGpu !== false
        gpuChoice: typeof root.settings.gpu === "string" ? root.settings.gpu : "auto"
    }

    Grid {
        id: grid
        anchors.centerIn: parent
        columns: root.vertical ? 1 : root.keys.length
        columnSpacing: Theme.gap
        rowSpacing: Math.round(Theme.gap / 2)

        Repeater {
            model: root.keys

            delegate: Grid {
                required property string modelData
                readonly property int value: root[modelData]
                readonly property color tint: value < 0 ? Theme.muted : root.tone(value)

                columns: root.vertical ? 1 : 2
                columnSpacing: Math.round(Theme.gap / 2)
                horizontalItemAlignment: Grid.AlignHCenter
                verticalItemAlignment: Grid.AlignVCenter

                OpticalGlyph {
                    width: Theme.barMetrics.iconCanvas
                    height: Theme.barMetrics.iconCanvas
                    text: root.glyphs[parent.modelData]
                    paintedSize: Theme.barMetrics.iconSize
                    color: parent.tint
                }

                Text {
                    // Fixed width per value so the bar does not jitter.
                    text: parent.value < 0 ? "--" : parent.value + (root.vertical ? "" : "%")
                    color: parent.tint
                    font.family: Theme.fontMono
                    font.pixelSize: root.vertical ? Theme.font.caption : Theme.font.body
                    renderType: Text.NativeRendering
                    horizontalAlignment: Text.AlignRight
                    width: Math.ceil(metrics.advanceWidth)
                }
            }
        }
    }

    TextMetrics {
        id: metrics
        font.family: Theme.fontMono
        font.pixelSize: root.vertical ? Theme.font.caption : Theme.font.body
        text: root.vertical ? "100" : "100%"
    }

    MouseArea {
        id: mouse
        anchors.fill: parent
        hoverEnabled: true
        cursorShape: Qt.PointingHandCursor
        onClicked: Quickshell.execDetached(["qs", "ipc", "--pid", String(Quickshell.processId), "call", "panel", "toggle", root.pluginId])
    }
}
