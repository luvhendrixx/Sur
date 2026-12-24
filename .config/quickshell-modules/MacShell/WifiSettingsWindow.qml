// WifiSettingsWindow: a centered macOS-style Wi-Fi manager. It is only the pretty
// window — MacBar owns NetworkManager (nmcli) and all actions run through argv
// arrays (never a shell), with passwords passed to nmcli over stdin.
import QtQuick
import Quickshell
import Quickshell.Wayland

PanelWindow {
    id: root

    property bool showing: false
    property bool blocked: false             // password prompt is above this sheet
    property bool darkMode: true
    property string fam: "Inter"
    property color accentColor: "#0A84FF"

    property bool radioOn: true
    property string activeSsid: ""
    property int activeSignal: 0
    property var profiles: []                // [{ uuid, name, ssid, autoconnect, active, device }]
    property var networks: []                // [{ ssid, signal, secure, inUse, saved }]
    property bool scanning: false
    property string busy: ""                 // radio | up:<uuid> | down:<uuid> | delete:<uuid> | auto:<uuid>
    property string joiningSsid: ""
    property string errorText: ""

    signal closeRequested()
    signal refreshRequested()
    signal radioRequested(bool enabled)
    signal connectProfileRequested(string uuid)
    signal disconnectProfileRequested(string uuid)
    signal forgetProfileRequested(string uuid)
    signal autoconnectRequested(string uuid, bool enabled)
    signal joinRequested(string ssid, bool secure)

    anchors { top: true; left: true; right: true; bottom: true }
    color: "transparent"
    exclusionMode: ExclusionMode.Ignore
    mask: Region { item: (root.showing && !root.blocked) ? backdrop : null }

    WlrLayershell.namespace: "macwifisettings"
    WlrLayershell.layer: WlrLayer.Overlay
    WlrLayershell.keyboardFocus: (root.showing && !root.blocked) ? WlrKeyboardFocus.Exclusive : WlrKeyboardFocus.None

    QtObject {
        id: pal
        readonly property bool dark: root.darkMode
        readonly property string fam: root.fam
        readonly property color accent: root.accentColor
        readonly property color fg: dark ? "#F5F5F7" : "#1D1D1F"
        readonly property color fgDim: dark ? Qt.rgba(1, 1, 1, 0.55) : Qt.rgba(0, 0, 0, 0.52)
        readonly property color fgFaint: dark ? Qt.rgba(1, 1, 1, 0.32) : Qt.rgba(0, 0, 0, 0.30)
        readonly property color cardBg: dark ? "#2B2B2D" : "#F5F5F7"
        readonly property color sectionBg: dark ? Qt.rgba(1, 1, 1, 0.055) : Qt.rgba(1, 1, 1, 0.72)
        readonly property color rowHover: dark ? Qt.rgba(1, 1, 1, 0.06) : Qt.rgba(0, 0, 0, 0.045)
        readonly property color hairline: dark ? Qt.rgba(1, 1, 1, 0.10) : Qt.rgba(0, 0, 0, 0.10)
        readonly property color switchOff: dark ? Qt.rgba(1, 1, 1, 0.22) : Qt.rgba(0, 0, 0, 0.15)
        readonly property color danger: "#FF453A"
    }

    component MacSwitch: Item {
        id: sw
        required property var t
        property bool checked: false
        property bool enabled: true
        signal toggled(bool value)
        width: 36; height: 20
        opacity: sw.enabled ? 1 : 0.45
        Rectangle {
            anchors.fill: parent
            radius: 10
            color: sw.checked ? sw.t.accent : sw.t.switchOff
        }
        Rectangle {
            x: sw.checked ? 18 : 2; y: 2
            width: 16; height: 16; radius: 8
            color: "white"
            Behavior on x { NumberAnimation { duration: 140; easing.type: Easing.OutCubic } }
        }
        MouseArea {
            anchors.fill: parent
            enabled: sw.enabled
            cursorShape: Qt.PointingHandCursor
            onClicked: sw.toggled(!sw.checked)
        }
    }

    component SmallButton: Rectangle {
        id: btn
        required property var t
        property string label: ""
        property bool primary: false
        property bool danger: false
        property bool enabled: true
        property real minWidth: 0
        signal clicked()
        width: Math.max(labelText.implicitWidth + 22, minWidth)
        height: 26
        radius: 7
        opacity: enabled ? 1 : 0.4
        color: {
            if (btn.danger) return btnMa.containsMouse ? btn.t.danger : Qt.rgba(1, 0.27, 0.23, 0.18);
            if (btn.primary) return btn.t.accent;
            return btnMa.containsMouse
                ? (btn.t.dark ? Qt.rgba(1, 1, 1, 0.16) : Qt.rgba(0, 0, 0, 0.08))
                : (btn.t.dark ? Qt.rgba(1, 1, 1, 0.10) : Qt.rgba(0, 0, 0, 0.05));
        }
        Behavior on color { ColorAnimation { duration: 90 } }
        Text {
            id: labelText
            anchors.centerIn: parent
            text: btn.label
            color: btn.primary ? "white" : (btn.danger ? (btnMa.containsMouse ? "white" : btn.t.danger) : btn.t.fg)
            font.family: btn.t.fam
            font.pixelSize: 12
            font.weight: btn.primary ? Font.DemiBold : Font.Normal
        }
        MouseArea {
            id: btnMa
            anchors.fill: parent
            hoverEnabled: true
            enabled: btn.enabled
            cursorShape: Qt.PointingHandCursor
            onClicked: btn.clicked()
        }
    }

    readonly property bool anyBusy: busy !== "" || joiningSsid !== ""
    readonly property string statusText: !radioOn
        ? "Off"
        : (activeSsid !== "" ? "Connected to " + activeSsid : "Not connected")
    readonly property var otherNets: {
        var out = [];
        for (var i = 0; i < networks.length; i++)
            if (!networks[i].saved) out.push(networks[i]);
        return out;
    }

    property string armedForget: ""
    function sigLevel(s) { return s > 66 ? 3 : (s > 33 ? 2 : 1); }
    function profileBusyLabel(uuid) {
        if (root.busy === "up:" + uuid) return "Connecting\u2026";
        if (root.busy === "down:" + uuid) return "Disconnecting\u2026";
        if (root.busy === "delete:" + uuid) return "Forgetting\u2026";
        if (root.busy === "auto:" + uuid) return "Saving\u2026";
        return "";
    }

    Timer { id: disarmTimer; interval: 3000; onTriggered: root.armedForget = "" }

    onShowingChanged: {
        armedForget = "";
        if (showing) {
            flick.contentY = 0;
            refreshRequested();
        }
    }
    onBlockedChanged: if (blocked) armedForget = ""

    Shortcut {
        sequence: "Escape"
        enabled: root.showing && !root.blocked
        onActivated: root.closeRequested()
    }

    Rectangle {
        id: backdrop
        anchors.fill: parent
        color: Qt.rgba(0, 0, 0, 0.22)
        opacity: (root.showing && !root.blocked) ? 1 : 0
        Behavior on opacity { NumberAnimation { duration: 160 } }
        MouseArea { anchors.fill: parent; onClicked: root.closeRequested() }
    }

    // soft drop shadow
    Rectangle {
        x: card.x - 3; y: card.y + 4
        width: card.width + 6; height: card.height + 8
        radius: 18
        color: Qt.rgba(0, 0, 0, 0.16)
        opacity: card.opacity
        visible: card.visible
    }
    Rectangle {
        x: card.x - 1; y: card.y + 2
        width: card.width + 2; height: card.height + 4
        radius: 16
        color: Qt.rgba(0, 0, 0, 0.20)
        opacity: card.opacity
        visible: card.visible
    }

    Rectangle {
        id: card
        x: (parent.width - width) / 2
        y: (parent.height - height) / 2
        width: Math.min(640, parent.width - 80)
        height: Math.min(600, parent.height - 100)
        radius: 14
        color: pal.cardBg
        border.width: 1
        border.color: pal.hairline
        opacity: (root.showing && !root.blocked) ? 1 : 0
        scale: (root.showing && !root.blocked) ? 1 : 0.97
        visible: opacity > 0
        Behavior on opacity { NumberAnimation { duration: 160; easing.type: Easing.OutCubic } }
        Behavior on scale { NumberAnimation { duration: 180; easing.type: Easing.OutCubic } }

        MouseArea { anchors.fill: parent }          // swallow clicks on empty card space

        // ── header ──
        Item {
            id: header
            anchors.top: parent.top
            anchors.left: parent.left
            anchors.right: parent.right
            height: 60

            Row {
                x: 20
                anchors.verticalCenter: parent.verticalCenter
                spacing: 10

                WGlyph {
                    anchors.verticalCenter: parent.verticalCenter
                    width: 22; height: 22
                    kind: "wifi"; level: root.radioOn ? 3 : 3; flag: !root.radioOn
                    color: pal.fg
                }
                Column {
                    anchors.verticalCenter: parent.verticalCenter
                    spacing: 1
                    Text {
                        text: "Wi-Fi"
                        color: pal.fg
                        font.family: pal.fam; font.pixelSize: 16; font.weight: Font.DemiBold
                    }
                    Text {
                        text: root.statusText
                        color: pal.fgDim
                        font.family: pal.fam; font.pixelSize: 11
                        elide: Text.ElideRight
                        width: Math.min(implicitWidth, 300)
                    }
                }
            }

            Row {
                anchors.right: parent.right
                anchors.rightMargin: 16
                anchors.verticalCenter: parent.verticalCenter
                spacing: 12

                MacSwitch {
                    t: pal
                    anchors.verticalCenter: parent.verticalCenter
                    checked: root.radioOn
                    enabled: !root.anyBusy
                    onToggled: v => root.radioRequested(v)
                }
                SmallButton {
                    t: pal
                    anchors.verticalCenter: parent.verticalCenter
                    label: "Done"
                    minWidth: 62
                    onClicked: root.closeRequested()
                }
            }
        }

        Rectangle {
            id: headerRule
            anchors.top: header.bottom
            anchors.left: parent.left
            anchors.right: parent.right
            height: 1
            color: pal.hairline
        }

        // ── error strip ──
        Item {
            id: errorBar
            anchors.top: headerRule.bottom
            anchors.left: parent.left
            anchors.right: parent.right
            height: root.errorText !== "" ? 34 : 0
            visible: height > 0
            clip: true
            Rectangle {
                anchors.fill: parent
                color: pal.dark ? Qt.rgba(1, 0.27, 0.23, 0.12) : Qt.rgba(1, 0.27, 0.23, 0.08)
            }
            Text {
                anchors.left: parent.left
                anchors.leftMargin: 22
                anchors.right: parent.right
                anchors.rightMargin: 22
                anchors.verticalCenter: parent.verticalCenter
                text: root.errorText
                color: pal.danger
                font.family: pal.fam; font.pixelSize: 12
                elide: Text.ElideRight
            }
        }

        // ── scrollable content ──
        Flickable {
            id: flick
            anchors.top: errorBar.bottom
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.bottom: parent.bottom
            clip: true
            contentWidth: width
            contentHeight: contentCol.implicitHeight + 24
            boundsBehavior: Flickable.StopAtBounds

            MouseArea {
                anchors.fill: parent
                onWheel: function (wheel) {
                    if (wheel.angleDelta.y === 0) return;
                    var max = Math.max(0, flick.contentHeight - flick.height);
                    flick.contentY = Math.max(0, Math.min(max, flick.contentY - wheel.angleDelta.y));
                    wheel.accepted = true;
                }
            }

            Column {
                id: contentCol
                x: 16; y: 12
                width: flick.width - 32
                spacing: 8

                // ── known networks header ──
                Item {
                    width: parent.width; height: 26
                    Text {
                        x: 4; anchors.verticalCenter: parent.verticalCenter
                        text: "Known Networks"
                        color: pal.fgDim
                        font.family: pal.fam; font.pixelSize: 11; font.weight: Font.DemiBold
                    }
                    Text {
                        anchors.right: parent.right; anchors.rightMargin: 4
                        anchors.verticalCenter: parent.verticalCenter
                        visible: root.profiles.length > 0
                        text: root.profiles.length + (root.profiles.length === 1 ? " saved" : " saved")
                        color: pal.fgFaint
                        font.family: pal.fam; font.pixelSize: 11
                    }
                }

                Rectangle {
                    width: parent.width
                    height: profCol.implicitHeight
                    radius: 12
                    color: pal.sectionBg
                    border.width: 1
                    border.color: pal.hairline

                    Column {
                        id: profCol
                        width: parent.width

                        Repeater {
                            model: root.profiles
                            delegate: Column {
                                id: pRow
                                required property var modelData
                                required property int index
                                readonly property string busyLabel: root.profileBusyLabel(pRow.modelData.uuid)
                                width: profCol.width

                                Item {
                                    width: parent.width; height: 54
                                    Rectangle {
                                        anchors.fill: parent
                                        anchors.leftMargin: 5; anchors.rightMargin: 5
                                        radius: 8
                                        color: pRowHover.containsMouse ? pal.rowHover : "transparent"
                                    }
                                    MouseArea { id: pRowHover; anchors.fill: parent; hoverEnabled: true }

                                    WGlyph {
                                        x: 14
                                        anchors.verticalCenter: parent.verticalCenter
                                        width: 17; height: 17
                                        kind: "wifi"
                                        level: pRow.modelData.active ? root.sigLevel(root.activeSignal) : 3
                                        color: pRow.modelData.active ? pal.accent : pal.fg
                                    }
                                    Column {
                                        x: 42
                                        anchors.verticalCenter: parent.verticalCenter
                                        width: parent.width - 42 - actions.width - 22
                                        spacing: 1
                                        Text {
                                            width: parent.width
                                            elide: Text.ElideRight
                                            text: pRow.modelData.ssid || pRow.modelData.name
                                            color: pal.fg
                                            font.family: pal.fam; font.pixelSize: 13
                                            font.weight: pRow.modelData.active ? Font.DemiBold : Font.Normal
                                        }
                                        Text {
                                            width: parent.width
                                            elide: Text.ElideRight
                                            text: pRow.modelData.active
                                                ? "Connected"
                                                : (pRow.modelData.name !== pRow.modelData.ssid ? pRow.modelData.name : "Saved")
                                            color: pRow.modelData.active ? pal.accent : pal.fgDim
                                            font.family: pal.fam; font.pixelSize: 11
                                        }
                                    }

                                    Row {
                                        id: actions
                                        anchors.right: parent.right
                                        anchors.rightMargin: 14
                                        anchors.verticalCenter: parent.verticalCenter
                                        spacing: 8
                                        visible: pRow.busyLabel === ""

                                        Text {
                                            anchors.verticalCenter: parent.verticalCenter
                                            text: "Auto-Join"
                                            color: pal.fgDim
                                            font.family: pal.fam; font.pixelSize: 11
                                        }
                                        MacSwitch {
                                            t: pal
                                            anchors.verticalCenter: parent.verticalCenter
                                            checked: pRow.modelData.autoconnect
                                            enabled: !root.anyBusy
                                            onToggled: v => root.autoconnectRequested(pRow.modelData.uuid, v)
                                        }
                                        SmallButton {
                                            t: pal
                                            anchors.verticalCenter: parent.verticalCenter
                                            primary: !pRow.modelData.active
                                            enabled: !root.anyBusy && (pRow.modelData.active || root.radioOn)
                                            label: pRow.modelData.active ? "Disconnect" : "Connect"
                                            onClicked: {
                                                if (pRow.modelData.active) root.disconnectProfileRequested(pRow.modelData.uuid);
                                                else root.connectProfileRequested(pRow.modelData.uuid);
                                            }
                                        }
                                        SmallButton {
                                            t: pal
                                            anchors.verticalCenter: parent.verticalCenter
                                            danger: root.armedForget === pRow.modelData.uuid
                                            enabled: !root.anyBusy
                                            label: root.armedForget === pRow.modelData.uuid ? "Forget?" : "Forget"
                                            onClicked: {
                                                if (root.armedForget === pRow.modelData.uuid) {
                                                    root.armedForget = "";
                                                    disarmTimer.stop();
                                                    root.forgetProfileRequested(pRow.modelData.uuid);
                                                } else {
                                                    root.armedForget = pRow.modelData.uuid;
                                                    disarmTimer.restart();
                                                }
                                            }
                                        }
                                    }

                                    Text {
                                        visible: pRow.busyLabel !== ""
                                        anchors.right: parent.right; anchors.rightMargin: 16
                                        anchors.verticalCenter: parent.verticalCenter
                                        text: pRow.busyLabel
                                        color: pal.fgDim
                                        font.family: pal.fam; font.pixelSize: 12
                                    }
                                }

                                Rectangle {
                                    visible: pRow.index < root.profiles.length - 1
                                    x: 12
                                    width: parent.width - 24
                                    height: 1
                                    color: pal.hairline
                                }
                            }
                        }

                        Text {
                            visible: root.profiles.length === 0
                            width: parent.width; height: 46
                            horizontalAlignment: Text.AlignHCenter
                            verticalAlignment: Text.AlignVCenter
                            text: root.scanning ? "Loading\u2026" : "No saved Wi-Fi networks"
                            color: pal.fgDim
                            font.family: pal.fam; font.pixelSize: 12
                        }
                    }
                }

                // ── nearby networks header ──
                Item {
                    width: parent.width; height: 26
                    Text {
                        x: 4; anchors.verticalCenter: parent.verticalCenter
                        text: "Nearby Networks"
                        color: pal.fgDim
                        font.family: pal.fam; font.pixelSize: 11; font.weight: Font.DemiBold
                    }
                    Text {
                        anchors.right: parent.right; anchors.rightMargin: 4
                        anchors.verticalCenter: parent.verticalCenter
                        text: root.scanning ? "Scanning\u2026" : "Rescan"
                        color: root.scanning ? pal.fgFaint : pal.accent
                        font.family: pal.fam; font.pixelSize: 11
                        MouseArea {
                            anchors.fill: parent
                            anchors.margins: -6
                            enabled: !root.scanning && !root.anyBusy
                            cursorShape: Qt.PointingHandCursor
                            onClicked: root.refreshRequested()
                        }
                    }
                }

                Rectangle {
                    width: parent.width
                    height: netCol.implicitHeight
                    radius: 12
                    color: pal.sectionBg
                    border.width: 1
                    border.color: pal.hairline

                    Column {
                        id: netCol
                        width: parent.width

                        Repeater {
                            model: root.otherNets
                            delegate: Column {
                                id: nRow
                                required property var modelData
                                required property int index
                                readonly property bool joining: root.joiningSsid === nRow.modelData.ssid
                                width: netCol.width

                                Item {
                                    width: parent.width; height: 48
                                    Rectangle {
                                        anchors.fill: parent
                                        anchors.leftMargin: 5; anchors.rightMargin: 5
                                        radius: 8
                                        color: nHover.containsMouse ? pal.rowHover : "transparent"
                                    }
                                    MouseArea {
                                        id: nHover
                                        anchors.fill: parent
                                        hoverEnabled: true
                                        onClicked: {
                                            if (!root.anyBusy && root.radioOn && !nRow.joining)
                                                root.joinRequested(nRow.modelData.ssid, nRow.modelData.secure);
                                        }
                                    }

                                    WGlyph {
                                        x: 14
                                        anchors.verticalCenter: parent.verticalCenter
                                        width: 17; height: 17
                                        kind: "wifi"
                                        level: root.sigLevel(nRow.modelData.signal)
                                        color: nRow.joining ? pal.accent : pal.fg
                                    }
                                    Text {
                                        x: 42
                                        anchors.verticalCenter: parent.verticalCenter
                                        width: parent.width - 42 - rightBits.width - 26
                                        elide: Text.ElideRight
                                        text: nRow.modelData.ssid
                                        color: pal.fg
                                        font.family: pal.fam; font.pixelSize: 13
                                    }

                                    Row {
                                        id: rightBits
                                        anchors.right: parent.right; anchors.rightMargin: 14
                                        anchors.verticalCenter: parent.verticalCenter
                                        spacing: 8

                                        WGlyph {
                                            visible: nRow.modelData.secure
                                            anchors.verticalCenter: parent.verticalCenter
                                            width: 12; height: 12
                                            kind: "lock"
                                            color: pal.fgDim
                                        }
                                        SmallButton {
                                            t: pal
                                            anchors.verticalCenter: parent.verticalCenter
                                            primary: true
                                            enabled: !root.anyBusy && root.radioOn && !nRow.joining
                                            label: nRow.joining ? "Joining\u2026" : "Join"
                                            onClicked: root.joinRequested(nRow.modelData.ssid, nRow.modelData.secure)
                                        }
                                    }
                                }

                                Rectangle {
                                    visible: nRow.index < root.otherNets.length - 1
                                    x: 12
                                    width: parent.width - 24
                                    height: 1
                                    color: pal.hairline
                                }
                            }
                        }

                        Item {
                            visible: !root.radioOn
                            width: parent.width; height: 46
                            Text {
                                anchors.centerIn: parent
                                text: "Wi-Fi is off"
                                color: pal.fgDim
                                font.family: pal.fam; font.pixelSize: 12
                            }
                        }

                        Text {
                            visible: root.radioOn && root.otherNets.length === 0
                            width: parent.width; height: 46
                            horizontalAlignment: Text.AlignHCenter
                            verticalAlignment: Text.AlignVCenter
                            text: root.scanning ? "Searching\u2026" : "No other networks found"
                            color: pal.fgDim
                            font.family: pal.fam; font.pixelSize: 12
                        }
                    }
                }
            }
        }
    }
}
