import QtQuick
import qs.Haseen
import qs.Haseen.Widgets

import "Layout.js" as Layout
import "Markup.js" as Markup
import "Security.js" as Security

// One notification card, in every state it has.
//
// Adapted from omapager (https://github.com/njpatel/omapager), MIT,
// Copyright (c) 2026 Neil Jagdish Patel. haseen changes: Theme tokens instead
// of Omarchy's Style/Color/Border kit, no MultiEffect masks (no shaders), and
// a single-shot expiry timer instead of a 100 ms ticker.
//
// The card is drawn as Omarchy 4.6 draws its toast (shell/plugins/
// notifications/Toast.qml at v4.6.0-rc2, MIT, Copyright (c) David Heinemeier
// Hansson; plan 221): the [notifications] surface and its border spec
// max(1, space(2)) wide, gradient included and the same for a critical card
// (:244-252); 12 px sides, 10 px above and below a body, 7 px without one
// (:87, :275-279); a 40 px mark (:290), the title at font.title, bold, up to
// three lines (:427-440), the body at the same size, a shade darker
// (Qt.darker 1.15), and the time darker still (1.4) at bodySmall (:76-77,
// :493-501, :545-562); a close mark only under the pointer (:505-531); and
// the buttons as a bar along the bottom edge, hairline-split segments three
// to a line (:567-625, DeedButton.qml). One font: Omarchy sets "Liberation Sans"
// for the title and body; haseen uses the theme's font (owner, plan 141).
//
// The card never decides where it goes - Layout.js does that and the scene
// hands it a placement. What the card owns is how long it lives and what is
// inside its own edges.
Item {
    id: card

    property real fontScale: 1
    property bool showCountdown: false
    property var row: ({})
    // Image URLs to try for the source icon, best first (Service.iconsFor).
    property var icons: []
    property int iconRevision: 0
    property var place: ({
            y: 0,
            scale: 1,
            opacity: 1,
            z: 1,
            front: true,
            hidden: false
        })
    property var scene: null
    property bool expanded: false
    property bool sole: false                  // the only card on screen
    property int bulkCount: 0
    property bool paused: false
    property bool hovered: false
    property double now: Date.now()
    property real cardWidth: 380

    signal expired
    signal activated
    signal dismissed
    signal dismissAllRequested
    signal snoozeRequested(int seconds)
    signal silenceRequested
    signal offerTaken(string kind, string value)
    signal actionInvoked(string identifier)
    signal replyRequested
    signal replySent(string text)
    signal replyCancelled

    // "now" for the first minute, then minutes, then the clock time, then
    // the day.
    function ago() {
        const ts = Number(row.ts || 0) * 1000;
        if (!ts)
            return "";
        const s = Math.max(0, (now - ts) / 1000);
        if (s < 50)
            return I18n.tr("now");
        if (s < 3600)
            return I18n.tr("%1m", Math.round(s / 60));
        const then = new Date(ts);
        if (new Date(now).toDateString() === then.toDateString())
            return Qt.formatDateTime(then, "HH:mm");
        if (new Date(now - 86400000).toDateString() === then.toDateString())
            return I18n.tr("yesterday");
        // The day's name in the interface language (plan 109).
        return I18n.formatDate(then, "ddd");
    }

    readonly property int fade: Theme.duration(150)
    readonly property bool critical: row.urgency === 2
    readonly property color textColor: Theme.notifications.text
    readonly property color dimColor: Qt.darker(textColor, 1.4)
    readonly property color bodyColor: Qt.darker(textColor, 1.15)
    readonly property color accentColor: critical ? Theme.urgent : (row.urgency === 0 ? dimColor : Theme.notifications.countdown)
    // The pager's own fontScale setting (manifest.json) multiplies the theme's
    // tokens; at its default of 1 they are the tokens.
    // fonts-ignore: scaled by the pager's fontScale setting
    readonly property int titleSize: Math.round(Theme.font.title * fontScale)
    // fonts-ignore: scaled by the pager's fontScale setting
    readonly property int bodySize: Math.round(Theme.font.body * fontScale)
    // fonts-ignore: scaled by the pager's fontScale setting
    readonly property int smallSize: Math.round(Theme.font.bodySmall * fontScale)
    // fonts-ignore: scaled by the pager's fontScale setting
    readonly property int captionSize: Math.round(Theme.font.caption * fontScale)
    readonly property bool hasBody: String(row.body || "").length > 0
    readonly property real contentPaddingY: hasBody ? Theme.space(10) : Theme.space(7)
    readonly property int sidePadding: Theme.space(12)
    // A card behind the front one in a collapsed deck is a shape, not a message.
    readonly property bool showsContent: expanded || place.front === true
    // Two lines while scanning; the body opens when the deck is open, or on
    // hover when this is the only card.
    readonly property bool bodyOpen: expanded || (hovered && sole)
    readonly property int bodyLines: bodyOpen ? 8 : 2
    readonly property int stands: place.count || 1

    readonly property var foundCodes: String(row.codes || row.code || "").split(" ").filter(c => !!c)

    // Everything this card can do, spelled out: what it found in its own text
    // first, then what the sender said it supports. Labels are display text
    // (kind and value are what a press acts on), so they are translated here;
    // a sender's own action names are shown as it sent them.
    readonly property var allDeeds: {
        const out = [];
        for (const c of foundCodes)
            out.push({
                kind: "code",
                value: c,
                label: foundCodes.length > 1 ? I18n.tr("Copy %1", c) : I18n.tr("Copy code")
            });
        if (String(row.link || ""))
            out.push({
                kind: row.meeting ? "meeting" : "link",
                label: row.meeting ? I18n.tr("Join") : I18n.tr("Open link"),
                value: String(row.link)
            });
        if (String(row.phone || ""))
            out.push({
                kind: "phone",
                label: I18n.tr("Copy number"),
                value: String(row.phone)
            });
        if (String(row.replyPath || ""))
            out.push({
                kind: "reply",
                label: I18n.tr("Reply"),
                value: ""
            });
        for (const a of actions) {
            // The phone's own "Reply" opens a window elsewhere; ours types here.
            if (String(row.replyPath || "") && /^reply$/i.test(String(a.text || "")))
                continue;
            out.push({
                kind: "action",
                label: String(a.text || ""),
                value: String(a.id)
            });
        }
        return out;
    }

    // Marks on the headline. The bar says for itself that a card can be
    // acted on; a verification code is marked even where the bar is hidden
    // (Omarchy, Toast.qml:131-137).
    readonly property var marks: String(row.code || "") ? ["\u{f0306}"] : []

    property bool menuOpen: false
    // The pager's actionsAlign setting and `align` verb: the bar now spans
    // the card, so where its buttons start no longer changes (plan 221).
    // Kept so the setting and the verb still answer.
    property string actionsAlign: "right"
    property var snoozeOptions: []

    // Middle-click asks about the source rather than the message.
    readonly property var menuDeeds: {
        const out = snoozeOptions.map(o => ({
                    kind: "snooze",
                    label: String(o.menuLabel),
                    value: Number(o.seconds)
                }));
        out.push({
            kind: "silence",
            label: I18n.tr("Enable Do Not Disturb"),
            value: 0
        });
        return out;
    }

    // The pointer, in the deck's coordinates, converted to the card's.
    property real hoverX: -1
    property real hoverY: -1
    readonly property real localHoverX: hoverX - x
    readonly property real localHoverY: hoverY - y

    property var actions: []
    property string replyError: ""
    property bool replying: false

    function doDeed(deed) {
        const kind = String(deed.kind || "");
        if (kind === "snooze") {
            menuOpen = false;
            snoozeRequested(Number(deed.value));
            return;
        }
        if (kind === "silence") {
            menuOpen = false;
            silenceRequested();
            return;
        }
        if (kind === "reply") {
            menuOpen = false;
            replyRequested();
            return;
        }
        if (kind === "action") {
            actionInvoked(String(deed.value));
            return;
        }
        offerTaken(kind, String(deed.value));
        takenKind = kind + ":" + String(deed.value);
        tick.restart();
    }

    function hoverOn(item) {
        if (!hovered)
            return false;
        const origin = item.mapToItem(card, 0, 0);
        return localHoverX >= origin.x && localHoverX <= origin.x + item.width && localHoverY >= origin.y && localHoverY <= origin.y + item.height;
    }

    // Which one was just pressed, so its label can say so for a moment.
    property string takenKind: ""

    // haseen:ui-timeout
    Timer {
        id: tick

        interval: 1400
        repeat: false
        onTriggered: card.takenKind = ""
    }

    // ------------------------------------------------------------- expiry
    //
    // One single-shot timer for the time left. Pausing banks what has run, so
    // a card you stopped to read keeps the seconds you spent reading it.
    readonly property int duration: Number(row.duration || 0)
    property real remaining: duration
    property double _since: 0
    readonly property bool ticking: duration > 0 && !paused && !replying

    function _bank() {
        if (_since > 0)
            remaining = Math.max(0, remaining - (Date.now() - _since));
        _since = ticking ? Date.now() : 0;
    }

    onTickingChanged: _bank()
    // An update (replaces_id) rewrites the row in place with a new arrival
    // time: it gets a fresh display period of its own duration, even when that
    // duration is the old one, and its picture is read again, since a sender
    // may write the new one to the same path (upstream 2952b1c00, 773a1fd6c).
    readonly property string arrival: String(row.ts) + ":" + String(row.duration)
    property bool reloading: false
    onArrivalChanged: {
        remaining = duration;
        _since = ticking ? Date.now() : 0;
        // Restarted even when it has fired: a card revived from its expiry
        // fade-out (Service.showRow) must expire again (plan 234).
        if (ticking && remaining > 0)
            expiry.restart();
        thumb.pick = 0;
        reloading = true;
        Qt.callLater(() => card.reloading = false);
    }
    Component.onCompleted: _since = ticking ? Date.now() : 0

    // haseen:ui-timeout
    Timer {
        id: expiry

        interval: Math.max(1, card.remaining)
        repeat: false
        running: card.ticking && card.remaining > 0
        onTriggered: card.expired()
    }

    // The optional countdown line, animated only while it is shown.
    property real countdown: 1

    NumberAnimation {
        target: card
        property: "countdown"
        running: card.showCountdown && card.ticking && card.remaining > 0
        from: card.remaining / Math.max(1, card.duration)
        to: 0
        duration: Math.max(1, card.remaining)
    }

    width: cardWidth
    height: body.height

    // ---------------------------------------------------- what the scene reads
    readonly property real textBlock: headline.height + (hasBody ? column.spacing + bodyBox.height : 0)
    readonly property real restingBlock: headline.height + (hasBody ? column.spacing + bodyBox.restHeight : 0)
    readonly property real fixedHeight: plate.inset * 2 + contentPaddingY * 2 + Math.max(thumb.height, textBlock)
    // The height this card's *state* implies; the deck lays out from this.
    readonly property real targetHeight: fixedHeight + deedArea.wanted
    // And the height the scene says it is right now, on the way there.
    property real drawnHeight: targetHeight

    onHoveredChanged: {
        if (!hovered)
            menuOpen = false;
    }
    onExpandedChanged: {
        if (!expanded)
            menuOpen = false;
    }
    // Sent, cancelled or closed with the card: only then is the typed
    // reply let go of (plan 234).
    onReplyingChanged: {
        if (!replying)
            replyInput.text = "";
    }

    // Position, size and opacity all come from the scene clock. The scene's y
    // counts from the edge the deck stacks against (plan 157): against a
    // bottom bar the card is turned over and shrinks towards that edge.
    y: scene ? Layout.fromEdge(scene.at(row.key, "y"), drawnHeight, scene.deckHeight, scene.atBottom === true) : 0
    z: place.z
    scale: scene ? scene.at(row.key, "scale") : 1
    opacity: place.hidden ? 0 : (scene ? scene.at(row.key, "opacity") : 1)
    transformOrigin: scene && scene.atBottom === true ? Item.Bottom : Item.Top
    // `visible` is deliberately not bound: anything the layout produces is the
    // wrong side of that fence (binding loops). `enabled` refuses the pointer.
    enabled: !place.hidden

    // PanelSurface draws Omarchy's BorderSurface: a flat border on the
    // rectangle, a gradient one as a ring above it.
    PanelSurface {
        id: plate

        readonly property int inset: borderInset

        width: body.width
        height: body.height
        padding: 0
        color: Theme.notifications.background
        borderSpec: Theme.notifications.borderSpec
    }

    Item {
        id: body

        width: parent.width
        height: card.drawnHeight

        Row {
            id: layoutRow

            // Anchored to the top: a card grows downwards when its buttons or
            // reply field appear, and the words must not move. Against a
            // bottom bar the card's bottom is what stays put (plan 157), so
            // the card grows upwards and its words rise with it.
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.top: parent.top
            anchors.leftMargin: plate.inset + card.sidePadding
            anchors.rightMargin: plate.inset + card.sidePadding
            anchors.topMargin: plate.inset + card.contentPaddingY
            spacing: Theme.space(12)

            // Every notification gets a mark: the sender's image, else the
            // resolved icon, else the first letter of its source.
            Item {
                id: thumb

                // The sender's picture wins while it works (a contact photo
                // beats any app icon); then the resolved candidates in order.
                readonly property var candidates: {
                    const out = [];
                    const sent = String(card.row.image || "");
                    if (/^image:\/\/qsimage\/[0-9]+\/[0-9]+$/.test(sent) || sent.indexOf("image://icon//") === 0)
                        out.push(sent);
                    return out.concat(card.icons || []);
                }
                property int pick: 0

                width: Theme.space(40)
                height: width
                y: Math.max(0, (card.restingBlock - height) / 2)
                opacity: card.showsContent ? 1 : 0
                onCandidatesChanged: pick = 0

                Behavior on opacity {
                    NumberAnimation {
                        duration: card.fade
                    }
                }

                Connections {
                    target: card
                    function onIconRevisionChanged() {
                        thumb.pick = 0;
                    }
                }

                // The lettered tile: Omarchy's normal fill, no outline.
                Rectangle {
                    anchors.fill: parent
                    radius: Theme.radius
                    visible: picture.status !== Image.Ready
                    color: Theme.normalFillFor(card.textColor, card.accentColor, Theme.urgent)

                    Text {
                        anchors.centerIn: parent
                        textFormat: Text.PlainText
                        text: String(card.row.source || card.row.app || "?").substring(0, 1).toUpperCase()
                        color: card.dimColor
                        font.family: Theme.fontFamily
                        font.pixelSize: card.bodySize
                        font.weight: Font.DemiBold
                    }
                }

                Image {
                    id: picture

                    objectName: "picture"
                    anchors.fill: parent
                    visible: status === Image.Ready
                    source: card.reloading ? "" : (thumb.pick < thumb.candidates.length ? thumb.candidates[thumb.pick] : "")
                    // A file or handle that will not draw: try the next one.
                    onStatusChanged: {
                        if (status === Image.Error && thumb.pick < thumb.candidates.length)
                            thumb.pick += 1;
                    }
                    fillMode: Image.PreserveAspectFit
                    asynchronous: true
                    // A sender's own file may be rewritten at the same path
                    // (cover art), which a cached copy would hide.
                    cache: String(source).indexOf("image://icon//") !== 0
                    sourceSize.width: thumb.width * 2
                    sourceSize.height: thumb.height * 2
                }
            }

            Column {
                id: column

                width: layoutRow.width - thumb.width - layoutRow.spacing
                spacing: Theme.space(3)

                // Title, how many this one stands for, when it arrived.
                Item {
                    id: headline

                    width: parent.width
                    height: Math.max(title.implicitHeight, rightSide.height, badge.visible ? badge.height : 0)
                    opacity: card.showsContent ? 1 : 0

                    Behavior on opacity {
                        NumberAnimation {
                            duration: card.fade
                        }
                    }

                    Text {
                        id: title

                        anchors.left: parent.left
                        anchors.verticalCenter: parent.verticalCenter
                        width: Math.max(1, parent.width - rightSide.width - (badge.visible ? badge.width + 6 : 0) - (titleMarks.visible ? titleMarks.width + Theme.space(7) : 0) - Theme.space(8))
                        textFormat: Text.PlainText
                        text: String(card.row.summary || "")
                        color: card.textColor
                        font.family: Theme.fontFamily
                        font.pixelSize: card.titleSize
                        font.bold: true
                        wrapMode: Text.Wrap
                        maximumLineCount: card.bodyOpen ? 8 : 3
                        elide: Text.ElideRight
                    }

                    Row {
                        id: titleMarks

                        visible: card.marks.length > 0
                        anchors.verticalCenter: title.verticalCenter
                        // Just right of the text, in the room the title's width
                        // leaves. An Arabic title aligns right, so its text
                        // reaches the box's edge however short it is. In a
                        // mirrored card (plan 109) that room is left of the box,
                        // and the marks sit left of where the title starts.
                        x: {
                            const inset = Math.min(title.implicitWidth, title.width);
                            if (LayoutMirroring.enabled)
                                return title.effectiveHorizontalAlignment === Text.AlignRight ? title.x + title.width - inset - 7 - width : title.x - 7 - width;
                            return title.effectiveHorizontalAlignment === Text.AlignRight ? title.x + title.width + 7 : title.x + inset + 7;
                        }
                        spacing: 5

                        Repeater {
                            model: card.marks

                            Text {
                                required property var modelData

                                textFormat: Text.PlainText
                                text: modelData
                                color: card.textColor
                                opacity: 0.9
                                font.family: Theme.fontMono
                                font.pixelSize: card.bodySize
                            }
                        }
                    }

                    Rectangle {
                        id: badge

                        anchors.right: rightSide.left
                        anchors.rightMargin: 6
                        anchors.verticalCenter: title.verticalCenter
                        visible: card.stands > 1
                        width: badgeText.implicitWidth + 10
                        height: badgeText.implicitHeight + 2
                        radius: Theme.radius
                        color: Theme.normalFillFor(card.textColor, card.accentColor, Theme.urgent)

                        Text {
                            id: badgeText

                            anchors.centerIn: parent
                            textFormat: Text.PlainText
                            text: String(card.stands)
                            color: card.dimColor
                            font.family: Theme.fontFamily
                            font.pixelSize: card.captionSize
                        }
                    }

                    // Timestamp and the close control share one slot, so hover
                    // crossfades between them without moving the headline.
                    Row {
                        id: rightSide

                        anchors.right: parent.right
                        anchors.verticalCenter: title.verticalCenter
                        spacing: 5

                        PagerButton {
                            id: clearAll

                            visible: card.bulkCount > 1
                            enabled: visible
                            anchors.verticalCenter: parent.verticalCenter
                            text: I18n.tr("Clear all %1", card.bulkCount)
                            horizontalPadding: 4
                            verticalPadding: 2
                            fontSize: card.captionSize
                            hot: card.hoverOn(clearAll)
                            onClicked: card.dismissAllRequested()
                            onRightClicked: card.dismissed()
                        }

                        Item {
                            width: Math.max(stamp.implicitWidth, shut.implicitWidth)
                            height: Math.max(stamp.implicitHeight, shut.implicitHeight)
                            anchors.verticalCenter: parent.verticalCenter

                            Text {
                                id: stamp

                                anchors.centerIn: parent
                                textFormat: Text.PlainText
                                text: card.ago()
                                color: card.dimColor
                                opacity: card.hovered ? 0 : 1
                                visible: opacity > 0.01
                                font.family: Theme.fontFamily
                                font.pixelSize: card.smallSize

                                Behavior on opacity {
                                    NumberAnimation {
                                        duration: card.fade
                                        easing.type: Easing.InOutQuad
                                    }
                                }
                            }

                            // Omarchy's close mark: a plain cross that
                            // crossfades in under the pointer. Right-click
                            // opens the sender menu, as before.
                            Item {
                                id: shut

                                readonly property bool hot: card.hoverOn(shut)

                                anchors.right: parent.right
                                anchors.verticalCenter: parent.verticalCenter
                                implicitWidth: closeMark.implicitWidth + Theme.space(6)
                                implicitHeight: closeMark.implicitHeight
                                width: implicitWidth
                                height: implicitHeight
                                enabled: card.hovered
                                opacity: card.hovered ? 1 : 0
                                visible: opacity > 0.01

                                Behavior on opacity {
                                    NumberAnimation {
                                        duration: card.fade
                                        easing.type: Easing.InOutQuad
                                    }
                                }

                                Text {
                                    id: closeMark

                                    anchors.centerIn: parent
                                    textFormat: Text.PlainText
                                    text: "\u2715"
                                    color: shut.hot ? card.textColor : card.dimColor
                                    font.family: Theme.fontFamily
                                    // fonts-ignore: Omarchy's close mark, caption * 1.44 (Toast.qml:522)
                                    font.pixelSize: Math.round(card.captionSize * 1.44)
                                }

                                MouseArea {
                                    anchors.fill: parent
                                    anchors.margins: -Theme.space(3)
                                    acceptedButtons: Qt.LeftButton | Qt.RightButton
                                    cursorShape: Qt.PointingHandCursor
                                    onClicked: mouse => {
                                        if (mouse.button === Qt.RightButton)
                                            card.menuOpen = !card.menuOpen;
                                        else
                                            card.dismissed();
                                    }
                                }
                            }
                        }
                    }
                }

                FontMetrics {
                    id: metrics

                    font.family: Theme.fontFamily
                    font.pixelSize: card.titleSize
                }

                // Rich text cannot elide, so a body beyond the current line cap
                // is flattened into the plain rendering that can.
                Item {
                    id: bodyBox

                    readonly property real lineH: Math.max(1, metrics.height)
                    readonly property real cap: lineH * card.bodyLines
                    readonly property bool overflow: rich.contentHeight > cap + lineH * 0.4
                    readonly property real shown: overflow ? plain.contentHeight : rich.contentHeight
                    readonly property real restHeight: Math.min(Math.ceil(lineH * 2), Math.ceil(rich.contentHeight))

                    clip: true
                    width: parent.width
                    height: Math.ceil(shown)
                    visible: card.hasBody
                    opacity: card.showsContent ? 1 : 0

                    Behavior on opacity {
                        NumberAnimation {
                            duration: card.fade
                        }
                    }

                    Text {
                        id: rich

                        width: parent.width
                        visible: !bodyBox.overflow
                        textFormat: Text.RichText
                        text: Markup.colourLinks(String(card.row.bodyRich || ""), String(Theme.notifications.countdown))
                        color: card.bodyColor
                        font.family: Theme.fontFamily
                        font.pixelSize: card.titleSize
                        wrapMode: Text.Wrap
                        // Second gate on the same rule as Markup.js; the
                        // browser gets its own scope, not the shell's (plan 074).
                        onLinkActivated: url => {
                            const argv = Security.openArgv(url);
                            if (argv.length > 0)
                                Apps.launch(argv, {
                                    desktopId: "xdg-open"
                                });
                        }
                    }

                    Text {
                        id: plain

                        width: parent.width
                        visible: bodyBox.overflow
                        textFormat: Text.PlainText
                        text: String(card.row.bodyLine || "")
                        color: card.bodyColor
                        font.family: Theme.fontFamily
                        font.pixelSize: card.titleSize
                        wrapMode: Text.Wrap
                        maximumLineCount: card.bodyLines
                        elide: Text.ElideRight
                    }
                }

            }
        }

        // The space along the bottom edge does one job at a time: the button
        // bar, the middle-click menu, or the reply field. Omarchy's bar
        // (Toast.qml:567-625): a hairline above, equal segments split by
        // hairlines, three to a line, a short last line stretched across. On
        // the front card of a collapsed deck, or under the pointer in an open
        // one. A critical card keeps its bar up in an open deck as well: its
        // action can be the only way to stop what it announces (the
        // battery's Cancel), so it must never hide behind a hover.
        Item {
            id: deedArea

            readonly property bool rowShown: card.allDeeds.length > 0 && card.showsContent && (card.expanded ? (card.hovered || card.critical) : card.place.front === true)
            readonly property string mode: card.replying ? "reply" : card.menuOpen ? "menu" : rowShown ? "row" : ""
            readonly property int columns: Math.max(1, Math.min(3, card.allDeeds.length))
            readonly property int rows: Math.ceil(card.allDeeds.length / columns)
            readonly property real rule: 1
            readonly property color ruleColor: Qt.rgba(card.dimColor.r, card.dimColor.g, card.dimColor.b, 0.35)
            readonly property real segmentHeight: Theme.spacing.controlHeight + Theme.space(6)
            readonly property real barHeight: rows * (rule + segmentHeight)
            readonly property real menuHeight: card.menuDeeds.length * (rule + segmentHeight)
            readonly property real wanted: mode === "reply" ? replyBox.wanted : mode === "menu" ? menuHeight : mode === "row" ? barHeight : 0

            anchors.left: parent.left
            anchors.right: parent.right
            anchors.bottom: parent.bottom
            anchors.leftMargin: plate.inset
            anchors.rightMargin: plate.inset
            anchors.bottomMargin: plate.inset
            height: Math.max(0, card.drawnHeight - card.fixedHeight)
            visible: height > 0
            clip: true

            Item {
                id: deedRow

                anchors.bottom: parent.bottom
                width: parent.width
                height: deedArea.barHeight
                opacity: deedArea.mode === "row" ? 1 : 0
                visible: opacity > 0.01

                Behavior on opacity {
                    NumberAnimation {
                        duration: card.fade
                        easing.type: Easing.InOutQuad
                    }
                }

                Repeater {
                    model: card.allDeeds

                    DeedButton {
                        required property var modelData
                        required property int index

                        readonly property int line: Math.floor(index / deedArea.columns)
                        readonly property int slot: index % deedArea.columns
                        readonly property int perLine: line < deedArea.rows - 1 ? deedArea.columns : card.allDeeds.length - line * deedArea.columns
                        // Where the segment starts in reading order; the first
                        // action sits on the right in a right-to-left card.
                        readonly property real start: Math.round(slot * deedRow.width / perLine)

                        deed: modelData
                        toast: card
                        rule: deedArea.rule
                        ruleColor: deedArea.ruleColor
                        leftRule: slot > 0
                        width: Math.round((slot + 1) * deedRow.width / perLine) - start
                        x: card.LayoutMirroring.enabled ? deedRow.width - start - width : start
                        y: line * (deedArea.rule + deedArea.segmentHeight)
                        height: deedArea.rule + deedArea.segmentHeight
                    }
                }
            }

            // Middle-click: what to do about this sender, one full-width
            // segment per choice. Drawn in the card, not as a popup: the
            // surface is clipped.
            Column {
                id: menuColumn

                anchors.bottom: parent.bottom
                width: parent.width
                opacity: deedArea.mode === "menu" ? 1 : 0
                visible: opacity > 0.01

                Behavior on opacity {
                    NumberAnimation {
                        duration: card.fade
                        easing.type: Easing.InOutQuad
                    }
                }

                Repeater {
                    model: card.menuOpen ? card.menuDeeds : []

                    DeedButton {
                        required property var modelData

                        deed: modelData
                        toast: card
                        rule: deedArea.rule
                        ruleColor: deedArea.ruleColor
                        width: menuColumn.width
                        height: deedArea.rule + deedArea.segmentHeight
                    }
                }
            }

            // Typing an answer, in the card the message arrived in.
            Item {
                id: replyBox

                readonly property real wanted: replyField.implicitHeight + card.contentPaddingY

                anchors.bottom: parent.bottom
                anchors.left: parent.left
                anchors.right: parent.right
                anchors.leftMargin: card.sidePadding
                anchors.rightMargin: card.sidePadding
                height: card.replying ? wanted : 0
                visible: height > 0
                clip: true
                onVisibleChanged: {
                    if (visible)
                        replyInput.forceActiveFocus();
                }

                Rectangle {
                    id: replyField

                    anchors.left: parent.left
                    anchors.right: parent.right
                    anchors.top: parent.top
                    height: implicitHeight
                    implicitHeight: replyInput.implicitHeight + Theme.space(10)
                    radius: Theme.radius
                    color: Theme.normalFillFor(card.textColor, Theme.accent, Theme.urgent)
                    // The error is the placeholder, hidden once there is
                    // text: kept text that failed to send shows it here.
                    border.color: card.replyError ? Theme.urgent : replyInput.activeFocus ? Theme.notifications.countdown : card.dimColor
                    border.width: 1

                    Text {
                        anchors.fill: replyInput
                        visible: replyInput.text.length === 0
                        textFormat: Text.PlainText
                        text: card.replyError ? I18n.tr(card.replyError) : I18n.tr("Reply to %1", String(card.row.replyTo || card.row.summary || ""))
                        color: card.replyError ? Theme.urgent : card.dimColor
                        font: replyInput.font
                        elide: Text.ElideRight
                    }

                    TextInput {
                        id: replyInput

                        objectName: "replyInput"

                        // Trailing edge is left for right-to-left text.
                        readonly property bool isRtl: {
                            const t = text;
                            for (let i = 0; i < t.length;) {
                                const c = t.codePointAt(i);
                                i += c > 0xFFFF ? 2 : 1;
                                if (c <= 0x7F && !(c >= 0x41 && c <= 0x5A) && !(c >= 0x61 && c <= 0x7A))
                                    continue;
                                if (c <= 0x024F)
                                    return false;
                                if ((c >= 0x0590 && c <= 0x08FF) || (c >= 0xFB50 && c <= 0xFDFF) || (c >= 0xFE70 && c <= 0xFEFF))
                                    return true;
                                return false;
                            }
                            return false;
                        }

                        anchors.verticalCenter: parent.verticalCenter
                        x: 8 + (sendButton.visible && isRtl ? sendButton.width + 6 : 0)
                        width: parent.width - 16 - (sendButton.visible ? sendButton.width + 6 : 0)
                        color: card.textColor
                        selectionColor: Theme.selection
                        font.family: Theme.fontFamily
                        font.pixelSize: card.bodySize
                        clip: true
                        // The text stays until the field closes, so a reply that
                        // fails can be sent again (plan 234).
                        onAccepted: card.replySent(text)
                        Keys.onEscapePressed: {
                            text = "";
                            card.replyCancelled();
                        }
                    }

                    PagerButton {
                        id: sendButton

                        x: replyInput.isRtl ? 4 : parent.width - width - 4
                        anchors.verticalCenter: parent.verticalCenter
                        visible: replyInput.text.length > 0
                        text: I18n.tr("Send")
                        bordered: false
                        trackHover: true
                        fontSize: card.bodySize
                        onClicked: card.replySent(replyInput.text)
                    }
                }
            }
        }

        // Optional countdown line. Expiry runs whether or not it is shown.
        Rectangle {
            visible: card.showCountdown && card.duration > 0 && card.place.front === true && card.remaining > 0 && !card.expanded
            anchors.left: parent.left
            anchors.bottom: parent.bottom
            anchors.leftMargin: plate.inset + 7
            anchors.bottomMargin: plate.inset
            height: 2
            radius: 1
            color: card.accentColor
            width: visible ? Math.max(0, (body.width - plate.inset * 2 - 14) * card.countdown) : 0
        }

        // Clicks on the card, underneath its own controls. Right dismisses,
        // middle opens the snooze menu (the owner's luna patch, kept), left
        // activates. Not hoverEnabled: the deck's own region needs hover.
        MouseArea {
            anchors.fill: parent
            z: -1
            hoverEnabled: false
            acceptedButtons: Qt.LeftButton | Qt.MiddleButton | Qt.RightButton
            cursorShape: Qt.PointingHandCursor
            onClicked: mouse => {
                if (mouse.button === Qt.MiddleButton) {
                    card.menuOpen = !card.menuOpen;
                    return;
                }
                if (card.menuOpen) {
                    card.menuOpen = false;
                    return;
                }
                if (mouse.button === Qt.RightButton)
                    card.dismissed();
                else
                    card.activated();
            }
        }
    }
}
