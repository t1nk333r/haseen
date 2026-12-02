import QtQuick
import qs.Haseen
import qs.Haseen.Widgets
import "Model.js" as Model

// Gestures panel: what each swipe and pinch does, the workspace swipe's reach
// and the touchpad's click and scroll behaviour.
//
// Adapted from omagesture's Panel.qml (github.com/heroesofcode/omagesture,
// MIT, Copyright (c) 2026 Pedro Henrique), rebuilt on haseen's panel host and
// Theme tokens. The panel never writes Lua: every change goes through
// GestureSettings to `haseen gestures apply --set`. Open with
// `haseen shell ipc panel toggle haseen.gestures` or a bar click.
Column {
    id: root

    // Contract (architecture 5.2): every entry component gets these.
    property string pluginId
    property var settings: ({})
    property var screen: null

    readonly property bool on: settings.enabled !== false
    // What each gesture does: the settings, with Omarchy 4.6's set in the
    // slots shell.json leaves open while defaultGestures is on (plan 215).
    readonly property var mapping: Model.effective(settings, Config.pluginEntry(pluginId).settings)

    function save(patch: var): void {
        store.save(patch);
    }

    width: Theme.fontSize * 34
    spacing: Theme.gap

    GestureSettings {
        id: store
        pluginId: root.pluginId
    }

    // Omarchy's panel section caption, Ui/PanelSectionHeader.qml (plan 117):
    // bold, caption size, the foreground darkened 1.4 times.
    component SectionLabel: PanelSectionHeader {
        width: root.width
    }

    component Note: Text {
        width: root.width
        wrapMode: Text.WordWrap
        color: Theme.muted
        font.family: Theme.fontFamily
        font.pixelSize: Theme.font.caption
    }

    // One finger count: both swipe axes and the pinch.
    component FingerColumn: Column {
        id: column

        required property int fingers
        required property string title

        spacing: 2

        SectionLabel {
            width: column.width
            text: column.title
        }
        GestureChoice {
            width: column.width
            label: I18n.tr("Swipe ← →")
            options: Model.ACTIONS
            value: Model.axisValue(root.mapping, column.fingers, "horizontal")
            onPicked: v => root.save(Model.axisPatch(column.fingers, "horizontal", v))
        }
        GestureChoice {
            width: column.width
            label: I18n.tr("Swipe ↑ ↓")
            options: Model.ACTIONS
            value: Model.axisValue(root.mapping, column.fingers, "vertical")
            onPicked: v => root.save(Model.axisPatch(column.fingers, "vertical", v))
        }
        GestureChoice {
            width: column.width
            label: I18n.tr("Pinch")
            options: Model.ACTIONS
            value: Model.axisValue(root.mapping, column.fingers, "pinch")
            onPicked: v => root.save(Model.axisPatch(column.fingers, "pinch", v))
        }
    }

    GestureSwitch {
        width: root.width
        label: I18n.tr("Gestures")
        description: Model.summary(root.mapping, I18n.tr)
        checked: root.on
        onToggled: root.save({
            enabled: !root.on
        })
    }

    // Omarchy 4.6 turned its gestures on by default; haseen asks first. A
    // change here is the same setting as `haseen toggle default-gestures`.
    GestureSwitch {
        width: root.width
        opacity: root.on ? 1 : 0.45
        label: I18n.tr("Omarchy's gestures")
        description: I18n.tr("Three fingers: workspaces, console up, menu down. Four: window to the next workspace, fullscreen down. Swipes you set keep your choice.")
        checked: root.settings.defaultGestures === true
        onToggled: root.save({
            defaultGestures: root.settings.defaultGestures !== true
        })
    }

    Row {
        width: root.width
        spacing: Theme.gap * 2
        opacity: root.on ? 1 : 0.45

        FingerColumn {
            width: (root.width - Theme.gap * 2) / 2
            fingers: 3
            title: I18n.tr("THREE FINGERS")
        }
        FingerColumn {
            width: (root.width - Theme.gap * 2) / 2
            fingers: 4
            title: I18n.tr("FOUR FINGERS")
        }
    }

    // Two fingers get pinch only: their swipes are scroll, and a gesture
    // there would take scrolling away from every application.
    Column {
        width: root.width
        spacing: 2
        opacity: root.on ? 1 : 0.45

        SectionLabel {
            text: I18n.tr("TWO FINGERS")
        }
        GestureChoice {
            width: (root.width - Theme.gap * 2) / 2
            label: I18n.tr("Pinch")
            options: Model.ACTIONS
            value: Model.axisValue(root.mapping, 2, "pinch")
            onPicked: v => root.save(Model.axisPatch(2, "pinch", v))
        }
        Note {
            visible: Model.axisValue(root.mapping, 2, "pinch") !== "none"
            text: I18n.tr("While this is mapped the compositor takes the two-finger pinch first: browsers and image viewers lose their own pinch-to-zoom.")
        }
    }

    // The swipe's reach only matters while some gesture switches workspaces.
    Column {
        width: root.width
        spacing: 2
        visible: Model.workspaceSwipeMapped(root.mapping)

        SectionLabel {
            text: I18n.tr("WORKSPACE SWIPE")
        }
        GestureChoice {
            width: root.width
            label: I18n.tr("Reaches")
            options: Model.SWIPE_RANGES
            value: String(root.settings.swipeRange)
            onPicked: v => root.save({
                    swipeRange: v
                })
        }
        GestureSwitch {
            width: root.width
            label: I18n.tr("Keep swiping without lifting")
            description: I18n.tr("Cross several workspaces in one motion instead of one per swipe.")
            checked: root.settings.swipeForever === true
            onToggled: root.save({
                swipeForever: root.settings.swipeForever !== true
            })
        }
    }

    Column {
        width: root.width
        spacing: 2

        SectionLabel {
            text: I18n.tr("TOUCHPAD")
        }
        GestureSwitch {
            width: root.width
            label: I18n.tr("Natural scrolling")
            description: I18n.tr("Content follows the fingers, on the touchpad and the mouse.")
            checked: root.settings.naturalScroll !== false
            onToggled: root.save({
                naturalScroll: root.settings.naturalScroll === false
            })
        }
        GestureChoice {
            width: root.width
            label: I18n.tr("Click method")
            options: Model.CLICK_METHODS
            value: String(root.settings.clickMethod)
            onPicked: v => root.save({
                    clickMethod: v
                })
        }
        GestureChoice {
            width: root.width
            label: I18n.tr("Middle click")
            options: Model.MIDDLE_BUTTONS
            value: String(root.settings.middleButton)
            onPicked: v => root.save({
                    middleButton: v
                })
        }
        GestureChoice {
            width: root.width
            label: I18n.tr("Multi-finger drag")
            options: Model.DRAG_MODES
            value: String(root.settings.drag)
            onPicked: v => root.save({
                    drag: v
                })
        }
        Note {
            visible: root.settings.middleButton !== "none"
            text: I18n.tr("A three-finger click is the middle button, so applications no longer receive middle click: no paste on middle click, no open-link-in-new-tab.")
        }
        Note {
            visible: Model.dragShadowed(root.mapping)
            text: I18n.tr("Drag stays off while swipes of the same finger count are mapped: libinput can give those fingers to only one of the two.")
        }
    }
}
