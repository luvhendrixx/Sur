// Shared crop + zoom viewport for the profile avatar (circle) and the desktop
// Image widget (rounded rect). Drag to reposition, scroll / pinch to zoom
// toward the pointer, double-click to reset. The parent reads zoom / panX /
// panY / imgW / imgH / baseScale (e.g. to bake the avatar crop with Pillow).
import QtQuick
import QtQuick.Effects

pragma ComponentBehavior: Bound

Item {
    id: c

    property url source: ""
    property real cropW: 200
    property real cropH: 200
    property string shape: "rect"        // "rect" | "circle"
    property real cornerRadius: 0
    property color borderColor: Qt.rgba(1, 1, 1, 0.28)
    property real minZoom: 1.0
    property real maxZoom: 5.0
    property real wheelStep: 1.08
    property bool interactive: true

    width: cropW
    height: cropH

    readonly property bool circle: shape === "circle"
    readonly property real maskRadius: circle ? Math.min(width, height) / 2 : cornerRadius

    property real zoom: 1.0
    property real panX: 0.0               // px; 0 = centered in the crop
    property real panY: 0.0
    property real nudgeStep: 12           // px per arrow / keyboard nudge
    property real baseScale: 0            // cover-fit scale at zoom 1
    readonly property real imgW: probe.width
    readonly property real imgH: probe.height
    readonly property bool hasImage: imgW > 0 && imgH > 0 && baseScale > 0

    signal framingChanged()

    // pending framing: applied as soon as the offscreen probe knows the size
    property real _pendingZoom: 1.0
    property real _pendingOffX: 0.0
    property real _pendingOffY: 0.0
    property bool _hasPending: false

    function clampZoom(z) { return Math.max(minZoom, Math.min(maxZoom, z)); }

    function refit() {
        if (imgW > 0 && imgH > 0 && cropW > 0 && cropH > 0)
            baseScale = Math.max(cropW / imgW, cropH / imgH);
        applyPending();
    }
    // the image must always keep covering the crop viewport
    function clampPan() {
        if (!hasImage) { panX = 0; panY = 0; return; }
        var dw = imgW * baseScale * zoom;
        var dh = imgH * baseScale * zoom;
        var limX = Math.max(0, (dw - cropW) / 2);
        var limY = Math.max(0, (dh - cropH) / 2);
        panX = Math.max(-limX, Math.min(limX, panX));
        panY = Math.max(-limY, Math.min(limY, panY));
    }
    function applyPending() {
        if (!_hasPending || !hasImage) return;
        _hasPending = false;
        zoom = clampZoom(_pendingZoom);
        panX = _pendingOffX * cropW;
        panY = _pendingOffY * cropH;
        clampPan();
        framingChanged();
    }
    // parent-facing initial framing, stored as fractions of the crop size so it
    // survives the preview being resized (settings pane / editor overlay)
    function setFraming(z, offX, offY) {
        _pendingZoom = clampZoom(z);
        _pendingOffX = offX;
        _pendingOffY = offY;
        _hasPending = true;
        applyPending();
    }
    // zoom toward a point in crop-local coordinates (the mouse / pinch centre)
    function setZoom(z, pivotX, pivotY) {
        var nz = clampZoom(z);
        if (Math.abs(nz - zoom) < 0.0001) return;
        var px = (pivotX === undefined) ? cropW / 2 : pivotX;
        var py = (pivotY === undefined) ? cropH / 2 : pivotY;
        var relX = px - cropW / 2;
        var relY = py - cropH / 2;
        var r = nz / zoom;
        panX = relX - (relX - panX) * r;
        panY = relY - (relY - panY) * r;
        zoom = nz;
        clampPan();
        framingChanged();
    }
    function zoomBy(factor, pivotX, pivotY) { setZoom(zoom * factor, pivotX, pivotY); }
    function zoomIn() { zoomBy(1.25); }
    function zoomOut() { zoomBy(1 / 1.25); }
    // arrow-pad / keyboard panning: move the picture in that direction, clamped
    // so the crop stays fully covered (same limits as dragging)
    function nudge(dx, dy) {
        if (!hasImage) return;
        panX += dx;
        panY += dy;
        clampPan();
        framingChanged();
    }
    function nudgeLeft() { nudge(-nudgeStep, 0); }
    function nudgeRight() { nudge(nudgeStep, 0); }
    function nudgeUp() { nudge(0, -nudgeStep); }
    function nudgeDown() { nudge(0, nudgeStep); }
    function resetFraming() {
        _hasPending = false;
        zoom = minZoom;
        panX = 0;
        panY = 0;
        clampPan();
        framingChanged();
    }

    onSourceChanged: { _hasPending = false; zoom = minZoom; panX = 0; panY = 0; baseScale = 0; }
    onCropWChanged: { refit(); clampPan(); }
    onCropHChanged: { refit(); clampPan(); }

    // this Quickshell build doesn't expose Image.naturalWidth to QML (reads
    // come back undefined), so decode one downscaled copy for the pixel size.
    // Setting only ONE sourceSize dimension keeps the natural aspect exact.
    Image {
        id: probe
        visible: false
        source: c.source
        asynchronous: true
        cache: false
        sourceSize.width: 1024
        onStatusChanged: if (status === Image.Ready) { c.refit(); c.clampPan(); c.applyPending(); }
    }

    Item {
        id: viewport
        anchors.fill: parent
        layer.enabled: true
        layer.smooth: true
        layer.effect: MultiEffect {
            maskEnabled: true
            maskSource: mask
            maskThresholdMin: 0.5
            maskSpreadAtMin: 1.0
        }
        Image {
            id: picture
            source: c.source
            visible: c.hasImage
            x: (c.width - width) / 2 + c.panX
            y: (c.height - height) / 2 + c.panY
            width: c.imgW * c.baseScale * c.zoom
            height: c.imgH * c.baseScale * c.zoom
            fillMode: Image.Stretch
            smooth: true
            mipmap: true
            asynchronous: true
            cache: false
        }
    }

    Item {
        id: mask
        anchors.fill: parent
        visible: false
        layer.enabled: true
        layer.smooth: true
        Rectangle { anchors.fill: parent; radius: c.maskRadius; color: "black" }
    }

    Rectangle {
        anchors.fill: parent
        radius: c.maskRadius
        color: "transparent"
        border.width: 1
        border.color: c.borderColor
        antialiasing: true
    }

    MouseArea {
        anchors.fill: parent
        enabled: c.interactive && c.hasImage
        hoverEnabled: true
        acceptedButtons: Qt.LeftButton
        cursorShape: pressed ? Qt.ClosedHandCursor : Qt.OpenHandCursor
        property real lastX: 0
        property real lastY: 0
        onPressed: mouse => { lastX = mouse.x; lastY = mouse.y; }
        onPositionChanged: mouse => {
            if (!pressed) return;
            c.panX += mouse.x - lastX;
            c.panY += mouse.y - lastY;
            lastX = mouse.x;
            lastY = mouse.y;
            c.clampPan();
            c.framingChanged();
        }
        onWheel: wheel => {
            var up = wheel.angleDelta.y > 0 || wheel.pixelDelta.y > 0;
            c.zoomBy(up ? c.wheelStep : 1 / c.wheelStep, wheel.x, wheel.y);
            wheel.accepted = true;
        }
        onDoubleClicked: c.resetFraming()
    }

    // touchscreen pinch; touchpad pinch is handled by the compositor
    MultiPointTouchArea {
        anchors.fill: parent
        enabled: c.interactive && c.hasImage
        minimumTouchPoints: 2
        maximumTouchPoints: 2
        property real startDistance: 0
        property real startZoom: 1
        onPressed: points => {
            if (points.length < 2) return;
            var dx = points[0].x - points[1].x;
            var dy = points[0].y - points[1].y;
            startDistance = Math.max(1, Math.sqrt(dx * dx + dy * dy));
            startZoom = c.zoom;
        }
        onUpdated: points => {
            if (points.length < 2 || startDistance <= 0) return;
            var dx = points[0].x - points[1].x;
            var dy = points[0].y - points[1].y;
            var d = Math.max(1, Math.sqrt(dx * dx + dy * dy));
            c.setZoom(startZoom * d / startDistance,
                      (points[0].x + points[1].x) / 2,
                      (points[0].y + points[1].y) / 2);
        }
    }
}
