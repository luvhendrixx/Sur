// Desktop "Image" widget: shows a picture the user chose, cropped to fill the card with the same rounded corners as the
// Weather / Calendar / Clock / Player widgets.
// sizes: Small 168x168 · Medium 358x168 · Large 358x354 (times scaleF, the widget size slider)
//
// Framing is non-destructive: zoom / offX / offY are saved in ~/.config/macwidgets/settings.json and can be reopened
// with "Edit Image…" in widget edit mode. The original file is never rewritten.
import QtQuick
import QtQuick.Effects

pragma ComponentBehavior: Bound

Item {
    id: w

    property string style: "normal"
    property string size: "small"
    property real scaleF: 1.0
    property string fam: "Inter"
    property real screenX: x
    property real screenY: y
    property url source: ""
    property bool editing: false
    property bool darkGlass: true
    // non-destructive crop framing (see ImageCropper.qml)
    property real zoom: 1.0
    property real offX: 0.0               // pan as a fraction of the card width
    property real offY: 0.0               // pan as a fraction of the card height

    readonly property bool isSmall: size === "small"
    readonly property bool isMedium: size === "medium"
    readonly property bool isLarge: size === "large"
    readonly property real s: scaleF * (isSmall ? 168 / 158 : (isMedium ? 358 / 338 : 1.0))
    readonly property real radiusPx: 28 * s

    width: (isSmall ? 158 : (isLarge ? 358 : 338)) * s
    height: (isLarge ? 354 : 168) * scaleF

    // aspect probe (this Quickshell build doesn't expose Image.naturalWidth to QML)
    Image {
        id: probe
        visible: false
        source: w.source
        asynchronous: true
        cache: false
        sourceSize.width: 1024
    }
    readonly property real imgW: probe.width
    readonly property real imgH: probe.height
    readonly property bool ready: imgW > 0 && imgH > 0 && probe.status === Image.Ready
    readonly property real baseScale: ready ? Math.max(width / imgW, height / imgH) : 1
    readonly property real dispW: imgW * baseScale * zoom
    readonly property real dispH: imgH * baseScale * zoom
    readonly property real panPxX: {
        var lim = Math.max(0, (dispW - width) / 2);
        return Math.max(-lim, Math.min(lim, offX * width));
    }
    readonly property real panPxY: {
        var lim = Math.max(0, (dispH - height) / 2);
        return Math.max(-lim, Math.min(lim, offY * height));
    }
    readonly property int decodePx: Math.min(2048, Math.ceil(Math.max(w.width, w.height) * 2 * Math.max(1, w.zoom)))

    // rounded-corner mask for the picture
    Item {
        id: maskItem
        anchors.fill: parent
        visible: false
        layer.enabled: true
        Rectangle { anchors.fill: parent; radius: w.radiusPx; color: "black" }
    }

    // placeholder while nothing is chosen / the file cannot be read
    Rectangle {
        anchors.fill: parent
        radius: w.radiusPx
        visible: !w.ready
        color: w.darkGlass ? Qt.rgba(0.16, 0.16, 0.18, 0.92) : Qt.rgba(0.92, 0.92, 0.94, 0.95)
        border.width: 1
        border.color: Qt.rgba(1, 1, 1, 0.12)
        Text {
            anchors.centerIn: parent
            width: parent.width - 24
            horizontalAlignment: Text.AlignHCenter
            wrapMode: Text.WordWrap
            text: w.source.toString() === "" ? "No image" : (probe.status === Image.Loading ? "" : "Image not found")
            color: w.darkGlass ? Qt.rgba(1, 1, 1, 0.5) : Qt.rgba(0, 0, 0, 0.45)
            font.family: w.fam
            font.pixelSize: 14 * w.s
        }
    }

    Item {
        id: picture
        anchors.fill: parent
        visible: w.ready
        layer.enabled: true
        layer.effect: MultiEffect {
            maskEnabled: true
            maskSource: maskItem
            maskThresholdMin: 0.5
            maskSpreadAtMin: 1.0
        }
        Image {
            id: img
            source: w.source
            x: (w.width - width) / 2 + w.panPxX
            y: (w.height - height) / 2 + w.panPxY
            width: w.dispW
            height: w.dispH
            fillMode: Image.Stretch
            smooth: true
            mipmap: true
            asynchronous: true
            cache: false
            sourceSize.width: w.decodePx
            sourceSize.height: w.decodePx
        }
    }

    // thin rim, like the other cards
    Rectangle {
        anchors.fill: parent
        radius: w.radiusPx
        color: "transparent"
        border.width: 1
        border.color: Qt.rgba(1, 1, 1, 0.14)
    }
}
