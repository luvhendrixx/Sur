// Standalone preview harness for BluetoothSettingsWindow with sample devices.
//
// Run from this folder:
//   ./run.sh
//
// Click Connect / Disconnect / Pair / Forget to see the busy + result states.
// The Scan button simulates a short discovery pass. Nothing touches bluetoothctl.
import QtQuick
import Quickshell
import MacShell 1.0

ShellRoot {
    id: root

    property bool radioOn: true
    property bool scanning: false
    property string busyAddress: ""
    property string busyAction: ""
    property string errorText: ""
    property var devices: [
        { address: "AA:00:00:00:00:01", name: "AirPods Pro", paired: true, connected: true, trusted: true, icon: "audio-headphones", battery: 82 },
        { address: "AA:00:00:00:00:02", name: "MX Master 3S", paired: true, connected: false, trusted: true, icon: "input-mouse", battery: 0 },
        { address: "AA:00:00:00:00:03", name: "Pixel 9", paired: false, connected: false, trusted: false, icon: "phone", battery: 0 },
        { address: "AA:00:00:00:00:04", name: "JBL Flip 6", paired: false, connected: false, trusted: false, icon: "audio-card", battery: 0 },
        { address: "AA:00:00:00:00:05", name: "", paired: false, connected: false, trusted: false, icon: "", battery: 0 }
    ]

    property string pendingAction: ""
    property string pendingAddress: ""

    function labelFor(address) {
        for (var i = 0; i < devices.length; i++)
            if (devices[i].address === address) return devices[i].name || address;
        return address;
    }
    function startAction(action, address) {
        if (busyAddress !== "") return;
        busyAddress = address;
        busyAction = action;
        errorText = "";
        pendingAction = action;
        pendingAddress = address;
        console.log("[bt-test] " + action + " requested for " + labelFor(address));
        actionTimer.restart();
    }
    function finishAction() {
        var next = [], addr = pendingAddress, act = pendingAction;
        for (var i = 0; i < devices.length; i++) {
            var d = devices[i];
            if (d.address !== addr) { next.push(d); continue; }
            if (act === "remove") continue;
            if (act === "pair") next.push({ address: d.address, name: d.name, paired: true, connected: true, trusted: true, icon: d.icon, battery: d.battery });
            else if (act === "connect") next.push({ address: d.address, name: d.name, paired: d.paired, connected: true, trusted: d.trusted, icon: d.icon, battery: d.battery });
            else if (act === "disconnect") next.push({ address: d.address, name: d.name, paired: d.paired, connected: false, trusted: d.trusted, icon: d.icon, battery: d.battery });
            else next.push(d);
        }
        devices = next;
        busyAddress = "";
        busyAction = "";
        console.log("[bt-test] " + act + " finished for " + labelFor(addr));
    }

    BluetoothSettingsWindow {
        id: win
        showing: true
        darkMode: true
        accentColor: "#0A84FF"
        fam: "Inter"
        radioOn: root.radioOn
        connectedCount: {
            var n = 0;
            for (var i = 0; i < root.devices.length; i++) if (root.devices[i].connected) n++;
            return n;
        }
        devices: root.devices
        scanning: root.scanning
        busyAddress: root.busyAddress
        busyAction: root.busyAction
        errorText: root.errorText

        onCloseRequested: Qt.quit()
        onRefreshRequested: console.log("[bt-test] refresh")
        onScanRequested: {
            if (root.scanning) return;
            root.scanning = true;
            console.log("[bt-test] scan requested");
            scanTimer.restart();
        }
        onRadioRequested: enabled => {
            root.radioOn = enabled;
            console.log("[bt-test] power " + (enabled ? "on" : "off"));
        }
        onConnectRequested: address => root.startAction("connect", address)
        onDisconnectRequested: address => root.startAction("disconnect", address)
        onPairRequested: address => root.startAction("pair", address)
        onForgetRequested: address => root.startAction("remove", address)
    }

    Timer {
        id: scanTimer
        interval: 1600
        onTriggered: {
            root.scanning = false;
            console.log("[bt-test] scan finished");
        }
    }
    Timer {
        id: actionTimer
        interval: 700
        onTriggered: root.finishAction()
    }
}
