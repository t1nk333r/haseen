import QtQuick
import qs.Haseen
import "Model.js" as Model
Column {
    id: root
    property var tool: null
    property string entryId: ""
    property bool stale: false
    function focusHeading(): void { title.focusHeading(); }
    readonly property var selected: Model.entry(tool, entryId)
    readonly property bool allowed: !stale && tool && tool.state === "installed" && selected && selected.usage.state === "ready"
    signal pick()
    signal requested(string verb, bool preview)
    spacing: Theme.gap * 2
    Label { id: title; width: parent.width; heading: true; entryHeading: true; text: root.tool ? Model.text(root.tool.id) : I18n.tr("This item changed since it was listed. Refresh and choose again.") }
    Label { width: parent.width; text: root.tool ? I18n.tr(Model.toolState(root.tool)) + "\n" + Model.text(root.tool.reason) + "\n" + I18n.tr("Groups: %1", root.tool.groups.map(Model.text).join(", ")) : "" }
    Repeater { model: root.tool ? root.tool.packages : []; delegate: Label { required property var modelData; width: root.width; text: I18n.tr("%1 %2 • Provenance: %3 • Sources: %4", Model.text(modelData.name), Model.text(modelData.version), Model.text(modelData.provenance), modelData.source.map(Model.text).join(", ")) } }
    Label { width: parent.width; text: root.tool && root.tool.resolution ? I18n.tr("Recorded resolution: %1/%2 (this does not prove it is installed)", Model.text(root.tool.resolution.source), Model.text(root.tool.resolution.target)) : "" }
    SelectableText { width: parent.width; Accessible.name: I18n.tr("Selected entrypoint path"); text: root.selected ? Model.text(root.selected.path) : I18n.tr("No verified executable entrypoint is selected. Its entries are data only, or their details are unavailable.") }
    ActionButton { width: parent.width; visible: root.tool && root.tool.entrypoints.length > 1; text: I18n.tr("Choose entrypoint"); onClicked: root.pick() }
    Label { width: parent.width; text: root.selected ? (root.selected.usage.state === "ready" ? (root.selected.usage.kind === "reviewed-argv" ? I18n.tr("When you ask, haseen runs only the reviewed help command.") : I18n.tr("Documentation from the tool's package is available.")) : I18n.tr("Documentation unavailable. haseen will not guess a help command.") + "\n" + Model.text(root.selected.usage.reason)) : I18n.tr("Choose an entrypoint with verified usage first. Until then, haseen offers no help or shell action.") }
    Repeater { model: root.selected ? root.selected.documentation : []; delegate: SelectableText { required property var modelData; width: root.width; Accessible.name: I18n.tr("Owned documentation path"); text: Model.text(modelData.kind) + ": " + Model.text(modelData.path) } }
    Label { width: parent.width; text: I18n.tr("haseen does not run the selected tool or type it into the shell. The terminal checks the usage and the shell again and can refuse.") }
    ActionButton { width: parent.width; text: I18n.tr("Show documentation"); enabled: root.allowed; explanation: root.selected ? Model.text(root.selected.usage.reason) : I18n.tr("No selected entry"); onClicked: root.requested("tool-help", false) }
    ActionButton { width: parent.width; text: I18n.tr("Open shell after documentation"); enabled: root.allowed; onClicked: root.requested("tool-run", false) }
    ActionButton { width: parent.width; text: I18n.tr("Preview"); enabled: root.allowed; onClicked: root.requested("tool-run", true) }
}
