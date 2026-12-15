// Four-way pan pad for the image editors (the desktop Image widget's
// "Edit Image…" overlay and the avatar cropper in System Settings).
// Click / tap an arrow to move the picture a few pixels, or hold it down to
// keep nudging. Works with anything exposing nudge(dx, dy) — ImageCropper.
import QtQuick

pragma ComponentBehavior: Bound

Item {
    id: pad

    property var cropper: null
    property real step: 12                 // px per nudge; the cropper clamps to its pan limits
    property color fg: "#F5F5F7"
    property color fill: Qt.rgba(1, 1, 1, 0.10)
    property color fillPressed: Qt.rgba(1, 1, 1, 0.22)
    property color stroke: Qt.rgba(1, 1, 1, 0.16)
    property string fontFamily: "Inter"

    width: 92; height: 88

    function nudge(dx, dy) { if (pad.cropper) pad.cropper.nudge(dx, dy); }

    component Arrow: Rectangle {
        id: btn
        property string glyph: ""
        property real dx: 0
        property real dy: 0
        width: 28; height: 28; radius: 14
        color: mouse.pressed ? pad.fillPressed : pad.fill
        border.width: 1
        border.color: pad.stroke
        Text {
            anchors.centerIn: parent
            text: btn.glyph
            color: pad.fg
            font.family: pad.fontFamily
            font.pixelSize: 15
            font.weight: Font.Medium
        }
        MouseArea {
            id: mouse
            anchors.fill: parent
            hoverEnabled: true
            cursorShape: Qt.PointingHandCursor
            onPressed: pad.nudge(btn.dx, btn.dy)
        }
        // hold to keep panning
        Timer {
            interval: 70
            repeat: true
            running: mouse.pressed
            onTriggered: pad.nudge(btn.dx, btn.dy)
        }
    }

    Arrow { anchors.horizontalCenter: parent.horizontalCenter; y: 0; glyph: "↑"; dy: -pad.step }
    Arrow { x: 0; anchors.verticalCenter: parent.verticalCenter; glyph: "←"; dx: -pad.step }
    Arrow { anchors.right: parent.right; anchors.verticalCenter: parent.verticalCenter; glyph: "→"; dx: pad.step }
    Arrow { anchors.horizontalCenter: parent.horizontalCenter; anchors.bottom: parent.bottom; glyph: "↓"; dy: pad.step }
}
