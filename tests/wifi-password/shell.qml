// Standalone preview harness for WifiPasswordWindow.
//
// Run from this folder:
//   ./run.sh
//   (run.sh puts ~/dotfiles/.config/quickshell-modules on QML_IMPORT_PATH)
//
// Try it:
//   1. Type a password. It is masked with bullets.
//   2. Tick the box beside "Show password" to reveal it; untick to hide it again.
//   3. Press Return / Join to submit (nothing is joined). Only a sanitised event
//      is logged — never the password or its length.
//   4. Press Escape / Cancel to exit the harness.
import QtQuick
import Quickshell
import MacShell 1.0

ShellRoot {
    id: root
    readonly property string logDir: Quickshell.env("HOME") + "/.local/state/macbar/logs"

    function logEvent(msg) {
        var line = Qt.formatDateTime(new Date(), "yyyy-MM-dd HH:mm:ss") + " [wifi-test] " + msg;
        console.log("[wifi-password-test]", msg);
        Quickshell.execDetached(["sh", "-c",
            "umask 077; d=\"$1\"; mkdir -p \"$d\" && printf '%s\\n' \"$2\" >> \"$d/wifi-test.log\"",
            "wifi-test-log", root.logDir, line]);
    }

    WifiPasswordWindow {
        id: prompt
        ssid: "Sunrise Wi-Fi"
        darkMode: true
        accentColor: "#0A84FF"
        fam: "Inter"

        Component.onCompleted: {
            root.logEvent("prompt opened for \"Sunrise Wi-Fi\"");
            showing = true;
        }

        onSubmitted: password => {
            // Never log the password itself, its length, or any derived hint.
            root.logEvent("password submitted for \"Sunrise Wi-Fi\" (hidden)");
            prompt.errorText = "";
            prompt.busy = true;
            resetTimer.restart();
        }
        onCancelled: {
            root.logEvent("prompt cancelled");
            Qt.quit();
        }
    }

    Timer {
        id: resetTimer
        interval: 900
        onTriggered: {
            prompt.busy = false;
            prompt.errorText = "Test only — nothing was joined.";
        }
    }
}
