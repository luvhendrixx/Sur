// WifiPasswordWindow: a small centered macOS-style prompt that only collects the
// Wi-Fi passphrase. The network handler in MacBar owns the connection attempt;
// this window just emits submitted(password) / cancelled().
import QtQuick
import Quickshell
import Quickshell.Wayland

PanelWindow {
    id: root

    property bool showing: false
    property string ssid: ""
    property bool busy: false
    property bool showPassword: false
    property string errorText: ""
    property bool darkMode: true
    property string fam: "Inter"
    property color accentColor: "#0A84FF"

    signal submitted(string password)
    signal cancelled()

    anchors { top: true; left: true; right: true; bottom: true }
    color: "transparent"
    exclusionMode: ExclusionMode.Ignore
    mask: Region { item: root.showing ? backdrop : null }

    WlrLayershell.namespace: "macwifi"
    WlrLayershell.layer: WlrLayer.Overlay
    WlrLayershell.keyboardFocus: root.showing ? WlrKeyboardFocus.Exclusive : WlrKeyboardFocus.None

    readonly property color fg: darkMode ? "#F5F5F7" : "#1D1D1F"
    readonly property color fgDim: darkMode ? Qt.rgba(1, 1, 1, 0.55) : Qt.rgba(0, 0, 0, 0.5)
    readonly property color cardBg: darkMode ? "#2B2B2D" : "#F5F5F7"
    readonly property color fieldBg: darkMode ? Qt.rgba(1, 1, 1, 0.08) : Qt.rgba(1, 1, 1, 0.78)
    readonly property color hairline: darkMode ? Qt.rgba(1, 1, 1, 0.14) : Qt.rgba(0, 0, 0, 0.12)

    function submit() {
        if (root.busy || field.text.length === 0) return;
        root.submitted(field.text);
    }
    function cancel() {
        if (!root.busy) root.cancelled();
    }

    onShowingChanged: {
        showPassword = false;
        if (showing) {
            field.text = "";
            Qt.callLater(function() { field.forceActiveFocus(); });
        } else {
            field.text = "";
        }
    }
    onBusyChanged: {
        if (!busy && showing) {
            Qt.callLater(function() { field.forceActiveFocus(); field.selectAll(); });
        }
    }

    Shortcut {
        sequence: "Escape"
        enabled: root.showing && !root.busy
        onActivated: root.cancel()
    }

    Rectangle {
        id: backdrop
        anchors.fill: parent
        color: Qt.rgba(0, 0, 0, 0.16)
        opacity: root.showing ? 1 : 0
        Behavior on opacity { NumberAnimation { duration: 140 } }
        MouseArea { anchors.fill: parent }
    }

    Item {
        id: cardWrap
        width: 360
        height: card.height
        x: (parent.width - width) / 2
        y: (parent.height - height) / 2
        opacity: root.showing ? 1 : 0
        scale: root.showing ? 1 : 0.96
        visible: opacity > 0
        Behavior on opacity { NumberAnimation { duration: 140; easing.type: Easing.OutCubic } }
        Behavior on scale { NumberAnimation { duration: 160; easing.type: Easing.OutCubic } }

        // soft drop shadow
        Rectangle {
            anchors.fill: card
            anchors.topMargin: 3
            anchors.bottomMargin: -5
            anchors.leftMargin: -1
            anchors.rightMargin: -1
            radius: 16
            color: Qt.rgba(0, 0, 0, 0.22)
        }
        Rectangle {
            anchors.fill: card
            anchors.topMargin: 7
            anchors.bottomMargin: -9
            anchors.leftMargin: -3
            anchors.rightMargin: -3
            radius: 18
            color: Qt.rgba(0, 0, 0, 0.14)
        }

        Rectangle {
            id: card
            width: parent.width
            height: content.implicitHeight + 44
            radius: 14
            color: root.cardBg
            border.width: 1
            border.color: root.hairline

            Column {
                id: content
                x: 22; y: 22
                width: parent.width - 44
                spacing: 14

                Row {
                    spacing: 10
                    WGlyph {
                        anchors.verticalCenter: parent.verticalCenter
                        width: 22; height: 22
                        kind: "wifi"; level: 3
                        color: root.fg
                    }
                    Text {
                        width: content.width - 32
                        anchors.verticalCenter: parent.verticalCenter
                        text: "Enter the password for \u201C" + root.ssid + "\u201D"
                        color: root.fg
                        font.family: root.fam; font.pixelSize: 14; font.weight: Font.DemiBold
                        wrapMode: Text.WordWrap
                        maximumLineCount: 2
                        elide: Text.ElideRight
                    }
                }

                Rectangle {
                    width: parent.width
                    height: 32
                    radius: 8
                    color: root.fieldBg
                    border.width: field.activeFocus ? 2 : 1
                    border.color: field.activeFocus ? root.accentColor : root.hairline

                    TextInput {
                        id: field
                        anchors.fill: parent
                        anchors.leftMargin: 10; anchors.rightMargin: 10
                        verticalAlignment: TextInput.AlignVCenter
                        clip: true
                        enabled: !root.busy
                        echoMode: root.showPassword ? TextInput.Normal : TextInput.Password
                        passwordCharacter: "\u2022"
                        selectByMouse: true
                        color: root.fg
                        selectionColor: root.accentColor
                        selectedTextColor: "white"
                        font.family: root.fam; font.pixelSize: 13
                        onAccepted: root.submit()
                        Keys.onPressed: event => {
                            if (event.key === Qt.Key_Escape) { root.cancel(); event.accepted = true; }
                        }
                    }
                    Text {
                        anchors.left: parent.left; anchors.leftMargin: 10
                        anchors.verticalCenter: parent.verticalCenter
                        visible: field.text === ""
                        text: "Password"
                        color: root.fgDim
                        font.family: root.fam; font.pixelSize: 13
                    }
                }

                Item {
                    id: showRow
                    width: parent.width; height: 20
                    Rectangle {
                        id: showBox
                        anchors.left: parent.left
                        anchors.verticalCenter: parent.verticalCenter
                        width: 15; height: 15; radius: 4
                        color: root.showPassword ? root.accentColor
                             : (showMa.containsMouse
                                ? (root.darkMode ? Qt.rgba(1, 1, 1, 0.12) : Qt.rgba(0, 0, 0, 0.05))
                                : "transparent")
                        border.width: 1
                        border.color: root.showPassword ? root.accentColor
                                    : (showMa.containsMouse ? root.fg : root.fgDim)
                        Behavior on color { ColorAnimation { duration: 100 } }
                        Behavior on border.color { ColorAnimation { duration: 100 } }
                        WGlyph {
                            anchors.centerIn: parent
                            width: 11; height: 11
                            kind: "check"
                            color: "white"
                            visible: root.showPassword
                        }
                    }
                    Text {
                        anchors.left: showBox.right
                        anchors.leftMargin: 8
                        anchors.verticalCenter: parent.verticalCenter
                        text: root.showPassword ? "Hide password" : "Show password"
                        color: showMa.containsMouse ? root.fg : root.fgDim
                        font.family: root.fam; font.pixelSize: 12
                        Behavior on color { ColorAnimation { duration: 100 } }
                    }
                    MouseArea {
                        id: showMa
                        anchors.fill: parent
                        hoverEnabled: true
                        enabled: !root.busy
                        cursorShape: Qt.PointingHandCursor
                        onClicked: {
                            root.showPassword = !root.showPassword;
                            field.forceActiveFocus();
                        }
                    }
                }

                Text {
                    visible: root.errorText !== ""
                    width: parent.width
                    text: root.errorText
                    color: "#FF453A"
                    font.family: root.fam; font.pixelSize: 11
                    wrapMode: Text.WordWrap
                }

                Item {
                    width: parent.width; height: 28
                    Row {
                        anchors.right: parent.right
                        anchors.verticalCenter: parent.verticalCenter
                        spacing: 8

                        Rectangle {
                            width: 76; height: 28; radius: 7
                            color: cancelMa.containsMouse
                                   ? (root.darkMode ? Qt.rgba(1, 1, 1, 0.18) : Qt.rgba(0, 0, 0, 0.08))
                                   : (root.darkMode ? Qt.rgba(1, 1, 1, 0.11) : Qt.rgba(1, 1, 1, 0.90))
                            border.width: root.darkMode ? 0 : 1
                            border.color: root.hairline
                            opacity: root.busy ? 0.45 : 1
                            Text {
                                anchors.centerIn: parent
                                text: "Cancel"
                                color: root.fg
                                font.family: root.fam; font.pixelSize: 12
                            }
                            MouseArea {
                                id: cancelMa
                                anchors.fill: parent
                                hoverEnabled: true
                                enabled: !root.busy
                                cursorShape: Qt.PointingHandCursor
                                onClicked: root.cancel()
                            }
                        }

                        Rectangle {
                            width: 76; height: 28; radius: 7
                            color: root.accentColor
                            opacity: (field.text.length === 0 || root.busy) ? 0.45 : 1
                            Behavior on opacity { NumberAnimation { duration: 120 } }
                            Text {
                                anchors.centerIn: parent
                                text: root.busy ? "Joining\u2026" : "Join"
                                color: "white"
                                font.family: root.fam; font.pixelSize: 12; font.weight: Font.DemiBold
                            }
                            MouseArea {
                                anchors.fill: parent
                                hoverEnabled: true
                                enabled: !root.busy && field.text.length > 0
                                cursorShape: Qt.PointingHandCursor
                                onClicked: root.submit()
                            }
                        }
                    }
                }
            }
        }
    }
}
