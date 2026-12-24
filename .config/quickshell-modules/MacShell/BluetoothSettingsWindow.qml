// BluetoothSettingsWindow: a centered macOS-style Bluetooth manager. It is only
// the pretty window — MacBar owns bluetoothctl and all actions run through argv
// arrays (never interpolating device data into a shell).
import QtQuick
import Quickshell
import Quickshell.Wayland

PanelWindow {
    id: root

    property bool showing: false
    property bool darkMode: true
    property string fam: "Inter"
    property color accentColor: "#0A84FF"

    property bool radioOn: true
    property int connectedCount: 0
    property var devices: []                // [{ address, name, paired, connected, trusted, icon, battery }]
    property bool scanning: false
    property string busyAddress: ""
    property string busyAction: ""         // connect | disconnect | pair | remove
    property string errorText: ""

    signal closeRequested()
    signal refreshRequested()
    signal scanRequested()
    signal radioRequested(bool enabled)
    signal connectRequested(string address)
    signal disconnectRequested(string address)
    signal pairRequested(string address)
    signal forgetRequested(string address)

    anchors { top: true; left: true; right: true; bottom: true }
    color: "transparent"
    exclusionMode: ExclusionMode.Ignore
    mask: Region { item: root.showing ? backdrop : null }

    WlrLayershell.namespace: "macbluetoothsettings"
    WlrLayershell.layer: WlrLayer.Overlay
    WlrLayershell.keyboardFocus: root.showing ? WlrKeyboardFocus.Exclusive : WlrKeyboardFocus.None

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

    readonly property bool anyBusy: busyAddress !== ""
    readonly property var pairedDevices: {
        var out = [];
        for (var i = 0; i < devices.length; i++) {
            var d = devices[i];
            if (d && (d.paired || d.connected)) out.push(d);
        }
        return out;
    }
    readonly property var nearbyDevices: {
        var out = [];
        for (var i = 0; i < devices.length; i++) {
            var d = devices[i];
            if (d && !d.paired && !d.connected) out.push(d);
        }
        return out;
    }
    readonly property string statusText: !radioOn
        ? "Off"
        : (connectedCount > 0
            ? connectedCount + (connectedCount === 1 ? " device connected" : " devices connected")
            : "On \u00b7 Not connected")

    property string armedForget: ""
    Timer { id: disarmTimer; interval: 3000; onTriggered: root.armedForget = "" }

    function deviceName(d) {
        var n = (d && d.name) || "";
        return n !== "" ? n : "Unknown device";
    }
    function deviceAddress(d) { return (d && d.address) || ""; }
    function deviceIcon(d) {
        var icon = String((d && d.icon) || "").toLowerCase();
        var name = String((d && d.name) || "").toLowerCase();
        if (/speaker|soundbar|homepod/.test(name)) return "speaker";
        if (icon.indexOf("headphone") >= 0 || icon.indexOf("headset") >= 0 || icon.indexOf("audio") >= 0
            || /headphone|headset|airpods|buds/.test(name)) return "headphones";
        if (icon.indexOf("phone") >= 0 || /iphone|android|pixel|galaxy|\u2019s? ?phone/.test(name)) return "phone";
        if (icon.indexOf("keyboard") >= 0 || /keyboard/.test(name)) return "keyboard";
        if (icon.indexOf("mouse") >= 0 || /mouse/.test(name)) return "mouse";
        return "bluetooth";
    }
    function busyLabel(address, idle) {
        if (root.busyAddress !== address) return idle;
        if (root.busyAction === "connect") return "Connecting\u2026";
        if (root.busyAction === "disconnect") return "Disconnecting\u2026";
        if (root.busyAction === "pair") return "Pairing\u2026";
        if (root.busyAction === "remove") return "Forgetting\u2026";
        return "Working\u2026";
    }

    onShowingChanged: {
        armedForget = "";
        if (showing) {
            flick.contentY = 0;
            refreshRequested();
        }
    }

    Shortcut {
        sequence: "Escape"
        enabled: root.showing
        onActivated: root.closeRequested()
    }

    Rectangle {
        id: backdrop
        anchors.fill: parent
        color: Qt.rgba(0, 0, 0, 0.22)
        opacity: root.showing ? 1 : 0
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
        opacity: root.showing ? 1 : 0
        scale: root.showing ? 1 : 0.97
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
                    kind: "bluetooth"
                    flag: !root.radioOn
                    color: pal.fg
                }
                Column {
                    anchors.verticalCenter: parent.verticalCenter
                    spacing: 1
                    Text {
                        text: "Bluetooth"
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

                // ── radio off empty state ──
                Item {
                    visible: !root.radioOn
                    width: parent.width
                    height: 190
                    Column {
                        anchors.centerIn: parent
                        spacing: 8
                        WGlyph {
                            anchors.horizontalCenter: parent.horizontalCenter
                            width: 34; height: 34
                            kind: "bluetooth"; flag: true
                            color: pal.fgFaint
                        }
                        Text {
                            anchors.horizontalCenter: parent.horizontalCenter
                            text: "Bluetooth is off"
                            color: pal.fgDim
                            font.family: pal.fam; font.pixelSize: 13; font.weight: Font.DemiBold
                        }
                        Text {
                            anchors.horizontalCenter: parent.horizontalCenter
                            text: "Turn it on above to connect or pair a device."
                            color: pal.fgFaint
                            font.family: pal.fam; font.pixelSize: 11
                        }
                    }
                }

                // ── paired devices header ──
                Item {
                    visible: root.radioOn
                    width: parent.width; height: 26
                    Text {
                        x: 4; anchors.verticalCenter: parent.verticalCenter
                        text: "My Devices"
                        color: pal.fgDim
                        font.family: pal.fam; font.pixelSize: 11; font.weight: Font.DemiBold
                    }
                    Text {
                        anchors.right: parent.right; anchors.rightMargin: 4
                        anchors.verticalCenter: parent.verticalCenter
                        visible: root.pairedDevices.length > 0
                        text: root.pairedDevices.length + " paired"
                        color: pal.fgFaint
                        font.family: pal.fam; font.pixelSize: 11
                    }
                }

                Rectangle {
                    visible: root.radioOn
                    width: parent.width
                    height: myCol.implicitHeight
                    radius: 12
                    color: pal.sectionBg
                    border.width: 1
                    border.color: pal.hairline

                    Column {
                        id: myCol
                        width: parent.width

                        Repeater {
                            model: root.pairedDevices
                            delegate: Column {
                                id: pRow
                                required property var modelData
                                required property int index
                                readonly property bool connected: modelData.connected
                                readonly property bool busy: root.busyAddress === modelData.address
                                width: myCol.width

                                Item {
                                    width: parent.width; height: 58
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
                                        width: 18; height: 18
                                        kind: root.deviceIcon(pRow.modelData)
                                        color: pRow.connected ? pal.accent : pal.fg
                                    }
                                    Column {
                                        x: 44
                                        anchors.verticalCenter: parent.verticalCenter
                                        width: parent.width - 44 - actions.width - 24
                                        spacing: 1
                                        Text {
                                            width: parent.width
                                            elide: Text.ElideRight
                                            text: root.deviceName(pRow.modelData)
                                            color: pal.fg
                                            font.family: pal.fam; font.pixelSize: 13
                                            font.weight: pRow.connected ? Font.DemiBold : Font.Normal
                                        }
                                        Text {
                                            width: parent.width
                                            elide: Text.ElideRight
                                            text: (pRow.modelData.name ? "" : pRow.modelData.address + " \u00b7 ")
                                                + (pRow.connected ? "Connected" : "Paired")
                                                + (pRow.modelData.battery > 0 ? " \u00b7 " + pRow.modelData.battery + "%" : "")
                                            color: pRow.connected ? pal.accent : pal.fgDim
                                            font.family: pal.fam; font.pixelSize: 11
                                        }
                                    }

                                    Row {
                                        id: actions
                                        anchors.right: parent.right
                                        anchors.rightMargin: 14
                                        anchors.verticalCenter: parent.verticalCenter
                                        spacing: 8
                                        SmallButton {
                                            t: pal
                                            anchors.verticalCenter: parent.verticalCenter
                                            primary: !pRow.connected
                                            enabled: !root.anyBusy && root.radioOn
                                            label: root.busyLabel(pRow.modelData.address, pRow.connected ? "Disconnect" : "Connect")
                                            onClicked: {
                                                if (pRow.connected) root.disconnectRequested(pRow.modelData.address);
                                                else root.connectRequested(pRow.modelData.address);
                                            }
                                        }
                                        SmallButton {
                                            t: pal
                                            anchors.verticalCenter: parent.verticalCenter
                                            danger: root.armedForget === pRow.modelData.address
                                            enabled: !root.anyBusy
                                            label: root.busyLabel(pRow.modelData.address, root.armedForget === pRow.modelData.address ? "Forget?" : "Forget")
                                            onClicked: {
                                                if (root.busyAddress === pRow.modelData.address) return;
                                                if (root.armedForget === pRow.modelData.address) {
                                                    root.armedForget = "";
                                                    disarmTimer.stop();
                                                    root.forgetRequested(pRow.modelData.address);
                                                } else {
                                                    root.armedForget = pRow.modelData.address;
                                                    disarmTimer.restart();
                                                }
                                            }
                                        }
                                    }
                                }

                                Rectangle {
                                    visible: pRow.index < root.pairedDevices.length - 1
                                    x: 12
                                    width: parent.width - 24
                                    height: 1
                                    color: pal.hairline
                                }
                            }
                        }

                        Text {
                            visible: root.pairedDevices.length === 0
                            width: parent.width; height: 48
                            horizontalAlignment: Text.AlignHCenter
                            verticalAlignment: Text.AlignVCenter
                            text: "No paired devices yet"
                            color: pal.fgDim
                            font.family: pal.fam; font.pixelSize: 12
                        }
                    }
                }

                // ── nearby devices header ──
                Item {
                    visible: root.radioOn
                    width: parent.width; height: 26
                    Text {
                        x: 4; anchors.verticalCenter: parent.verticalCenter
                        text: "Other Devices"
                        color: pal.fgDim
                        font.family: pal.fam; font.pixelSize: 11; font.weight: Font.DemiBold
                    }
                    Text {
                        anchors.right: parent.right; anchors.rightMargin: 4
                        anchors.verticalCenter: parent.verticalCenter
                        text: root.scanning ? "Scanning\u2026" : "Scan"
                        color: root.scanning ? pal.fgFaint : pal.accent
                        font.family: pal.fam; font.pixelSize: 11
                        MouseArea {
                            anchors.fill: parent
                            anchors.margins: -6
                            enabled: !root.scanning && !root.anyBusy && root.radioOn
                            cursorShape: Qt.PointingHandCursor
                            onClicked: root.scanRequested()
                        }
                    }
                }

                Rectangle {
                    visible: root.radioOn
                    width: parent.width
                    height: nearCol.implicitHeight
                    radius: 12
                    color: pal.sectionBg
                    border.width: 1
                    border.color: pal.hairline

                    Column {
                        id: nearCol
                        width: parent.width

                        Repeater {
                            model: root.nearbyDevices
                            delegate: Column {
                                id: nRow
                                required property var modelData
                                required property int index
                                readonly property bool busy: root.busyAddress === modelData.address
                                width: nearCol.width

                                Item {
                                    width: parent.width; height: 52
                                    Rectangle {
                                        anchors.fill: parent
                                        anchors.leftMargin: 5; anchors.rightMargin: 5
                                        radius: 8
                                        color: nHover.containsMouse ? pal.rowHover : "transparent"
                                    }
                                    MouseArea { id: nHover; anchors.fill: parent; hoverEnabled: true }

                                    WGlyph {
                                        x: 14
                                        anchors.verticalCenter: parent.verticalCenter
                                        width: 18; height: 18
                                        kind: root.deviceIcon(nRow.modelData)
                                        color: nRow.busy ? pal.accent : pal.fg
                                    }
                                    Column {
                                        x: 44
                                        anchors.verticalCenter: parent.verticalCenter
                                        width: parent.width - 44 - pairBtn.width - 30
                                        spacing: 1
                                        Text {
                                            width: parent.width
                                            elide: Text.ElideRight
                                            text: root.deviceName(nRow.modelData)
                                            color: pal.fg
                                            font.family: pal.fam; font.pixelSize: 13
                                        }
                                        Text {
                                            width: parent.width
                                            elide: Text.ElideRight
                                            text: (nRow.modelData.name ? "" : nRow.modelData.address + " \u00b7 ") + "Available to pair"
                                            color: pal.fgDim
                                            font.family: pal.fam; font.pixelSize: 11
                                        }
                                    }

                                    SmallButton {
                                        id: pairBtn
                                        t: pal
                                        anchors.right: parent.right
                                        anchors.rightMargin: 14
                                        anchors.verticalCenter: parent.verticalCenter
                                        primary: true
                                        enabled: !root.anyBusy && root.radioOn
                                        label: root.busyLabel(nRow.modelData.address, "Pair")
                                        onClicked: root.pairRequested(nRow.modelData.address)
                                    }
                                }

                                Rectangle {
                                    visible: nRow.index < root.nearbyDevices.length - 1
                                    x: 12
                                    width: parent.width - 24
                                    height: 1
                                    color: pal.hairline
                                }
                            }
                        }

                        Item {
                            visible: root.nearbyDevices.length === 0
                            width: parent.width; height: 82
                            Column {
                                anchors.centerIn: parent
                                width: parent.width - 30
                                spacing: 4
                                Text {
                                    anchors.horizontalCenter: parent.horizontalCenter
                                    text: root.scanning ? "Searching for devices\u2026" : "No other devices found"
                                    color: pal.fgDim
                                    font.family: pal.fam; font.pixelSize: 12
                                }
                                Text {
                                    anchors.horizontalCenter: parent.horizontalCenter
                                    width: parent.width
                                    horizontalAlignment: Text.AlignHCenter
                                    wrapMode: Text.WordWrap
                                    text: root.scanning
                                        ? "Keep your device in pairing mode nearby."
                                        : "Put your device in pairing mode, then press Scan."
                                    color: pal.fgFaint
                                    font.family: pal.fam; font.pixelSize: 11
                                }
                            }
                        }
                    }
                }
            }
        }
    }
}
