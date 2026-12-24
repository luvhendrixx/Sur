// macbar — a macOS  style menu bar for Hyprland, built on Quickshell.
//
// Part of the combined macbar + macdock shell (see shell.qml). Keep this file, MacDock.qml, shell.qml,
// liquidglass.frag and apple-logo-*.svg together in ~/.config/quickshell-modules/MacShell/ and run:  qs
//
// Settings live in ~/.config/macbar/settings.json (Apple menu → System Settings…, or Control Center → Edit Controls).
// On first run, appearance (dark mode, accent, font, glass tuning, wallpaper) is inherited from macdock's settings.json.
//
// Hyprland (hyprland.conf syntax):
//   windowrule = float, title:^(macbar Settings)$
//   windowrule = center, title:^(macbar Settings)$
//   layerrule  = blur, macspot          (Spotlight is its own layer; the bar itself needs no blur rule)
//   layerrule  = ignorealpha 0.05, macspot
//   # the bar's background is its own layer ("macbarbg", under the bar): blur it with Hyprland like this
//   layerrule  = blur, macbarbg
//   layerrule  = ignorealpha 0.05, macbarbg
// Hyprland (Lua):
//   hl.layer_rule({ name = "macspot", match = { namespace = "macspot" }, blur = true, ignore_alpha = 0.05, no_anim = true })
//   hl.layer_rule({ name = "macbarbg", match = { namespace = "macbarbg" }, blur = true, ignore_alpha = 0.05, no_anim = true })
//
// Optional tools used by the Control Center:
//   nmcli (Wi-Fi / VPN / Ethernet), pactl (audio device routing), hyprctl (keyboard layouts), pw-dump (privacy dots),
//   wf-recorder (screen recording), hyprpicker (color picker), bluetoothctl (Bluetooth), brightnessctl (Display), hyprsunset (Night Shift),
//   systemd-inhibit (Keep Awake), grim + slurp + wl-copy + notify-send (File → Screenshot),
//   man / xdg-open (Help), wl-clipboard + cliphist (Spotlight → Clipboard, Emoji),
//   wtype (only if you set keysViaWtype: true; menu shortcuts are otherwise sent with Hyprland's sendshortcut),
//   rfkill (Airplane mode), dunstctl / makoctl / swaync-client (Focus). Missing tools just do nothing.
//
// Wi-Fi: click the Wi-Fi icon in the bar (or the Wi-Fi tile in Control Center) for a list of nearby networks (nmcli).
// Secured networks without a saved profile open a centered macOS-style password prompt; the passphrase goes to
// NetworkManager over stdin (nmcli --ask), never through argv or a shell command line.
// "Wi-Fi Settings…" opens the built-in Wi-Fi manager (WifiSettingsWindow): connect, disconnect, forget and auto-join
// saved profiles and join nearby networks. All nmcli calls use argv arrays; nothing is interpolated into a shell.
//
// Notifications: the bar is also a notification daemon (org.freedesktop.Notifications). Stop dunst / mako / swaync first,
// e.g. `systemctl --user disable --now dunst`, otherwise only one of them can own the D-Bus name. Popups appear top right in
// Liquid Glass; the bell in the bar opens the "Notification system" panel (history, delete, Clear All, Do Not Disturb).
// Test with: notify-send "Fitness" "Move goal achieved"
//
// Spotlight (the search icon) is built in and drawn in Liquid Glass. Bind it to a key with:
//   bind = ALT, space, exec, qs -c macbar ipc call spotlight toggle
// Hyprland (Lua):
//   hl.bind("ALT + Space", hl.dsp.exec_cmd("qs -c macbar ipc call spotlight toggle"))
// Wallpapers: Ctrl+Alt+W opens the wallpaper picker (Liquid Glass). Bind it with:
//   hl.bind("CTRL + ALT + W", hl.dsp.exec_cmd("qs -c macbar ipc call wallpapers toggle"))
//   (hyprlang:  bind = CTRL ALT, W, exec, qs -c macbar ipc call wallpapers toggle)
// Folder: ~/Pictures/Wallpapers by default (change it inside the picker, or "wallpaperDir" in settings.json).
// Star a wallpaper to pin it to the top. Applied through Noctalia / awww / swww / hyprpaper, or your own "wallpaperCmd" ({} = image path).
// Clipboard history + Emoji live inside Spotlight (the clipboard and smiley buttons next to the search field):
//   needs wl-clipboard + cliphist (this shell starts the `wl-paste --watch cliphist store` watchers itself, unless you already run them).
//   bind = SUPER, V, exec, qs -c macbar ipc call spotlight clipboard       # Clipboard history (replace any default SUPER+V bind)
//   bind = SUPER, period, exec, qs -c macbar ipc call spotlight emoji      # Emoji picker
// Hyprland (Lua):
//   hl.bind("SUPER + V", hl.dsp.exec_cmd("qs -c macbar ipc call spotlight clipboard"))
//   hl.bind("SUPER + period", hl.dsp.exec_cmd("qs -c macbar ipc call spotlight emoji"))
//   (use the same `qs -c <name>` prefix you use for the Spotlight bind; `ipc call spotlight apps` opens the Applications panel)
// Return pastes the entry into the focused app, Shift+Return only copies it, Delete removes it from the history.
// Files runs filesCmd.
//
// Screenshots (Print key): the screen freezes and dims, drag to select an area (a size badge follows the pointer), release to capture.
// Return/Space = whole screen, Esc or right-click = cancel. Where it is saved (and clipboard / notification) is in System Settings → Menu Bar.
//   bind = , Print, exec, qs -c macbar ipc call screenshot region
//   bind = SHIFT, Print, exec, qs -c macbar ipc call screenshot screen
//   bind = ALT, Print, exec, qs -c macbar ipc call screenshot window
// Hyprland (Lua):
//   hl.bind("Print", hl.dsp.exec_cmd("qs -c macbar ipc call screenshot region"))
// Optional (no fade on the picker):  layerrule = noanim, macshot   (Lua: hl.layer_rule({ name = "macshot", match = { namespace = "macshot" }, no_anim = true }))
// Needs grim (and wl-clipboard for the clipboard copy).

import QtQuick
import QtQuick.Effects
import Quickshell
import Quickshell.Hyprland
import Quickshell.Io
import Quickshell.Wayland
import Quickshell.Services.SystemTray
import Quickshell.Services.UPower
import Quickshell.Services.Pipewire
import Quickshell.Services.Mpris
import Quickshell.Services.Notifications
import "EmojiData.js" as EmojiData

Scope {
    id: root

    // shared helpers from shell.qml (window geometry poller, wallpaper lookup)
    property var hub: null
    // true while a screen recording / screen share runs: the glass capture stops refreshing (see shell.qml: hub.captureQuiet)
    readonly property bool captureQuiet: hub ? hub.captureQuiet : recording
    // windows opening / closing: the glass refresh pauses and keeps its last frame (see shell.qml: hub.glassHold)
    readonly property bool captureHeld: hub ? hub.glassHold : false
    // bumped on a workspace switch: the frozen Liquid Glass backdrop is re-captured so an open
    // popover does not keep showing the windows of the workspace you just left (see backdropComp).
    property int glassRefreshRev: 0

    // Edit → Find…: a small in-shell find field. It forwards Ctrl+F and the typed query to the
    // window that was focused when the menu opened (see openFind/submitFind), which is how macOS
    // Find works while the menu itself cannot host the application's own find bar.
    property bool findOpen: false
    property string findQuery: ""
    property string findPending: ""
    property string findWinAddr: ""

    // ───────────── CONFIG (all persisted to settings.json) ─────────────
    property bool barEnabled: true           // false = no menu bar / Spotlight / Control Center at all
    property bool darkMode: true
    property color accent: "#0A84FF"
    property string fontFamily: "Inter"
    property int barHeight: 28
    property string barLogoMode: "apple"      // "arch", "apple", or "custom"
    property string barCustomLogoPath: ""     // absolute path, ~/path, or file URL for the custom menu-bar logo
    // The bar-size slider scales its widget groups while the left/right groups stay pinned to their corners.
    readonly property real barWidgetScale: Math.max(0.8, Math.min(1.55, barHeight / 28))
    readonly property real barPopupScale: Math.max(0.9, Math.min(1.25, 1 + (barHeight - 28) / 88))
    property real glassOpacity: 0.42
    property string barStyle: "liquid"        // "liquid" = Apple Liquid Glass popovers, "blur" = flat translucent
    property real glassRim: 0.45
    property real glassGrain: 0.015
    property real glassLiquid: 1.0
    property real glassBlur: 5
    property real barBgOpacity: 0.10          // fill of the separate "macbarbg" layer (0 = layer hidden). Must stay above the layerrule's ignore_alpha (0.05) for Hyprland to blur it
    property bool glassRealtime: false      // true = refresh the glass backdrop more often, so popovers open on fresher pixels (costs more GPU);
                                            // false = slower refresh while nothing is on screen
    property bool glassDebug: false
    property string wallpaperPath: ""
    property bool use24h: false
    property bool showDate: true
    property bool showSeconds: false
    property bool showWorkspaceNumber: false   // append the active workspace to the end of Help (e.g. "Help 5")
    property bool showBatteryPercent: true
    property string batteryPercentStyle: "beside"   // "beside" = text next to the battery, "inside" = text inside the battery icon
    property bool showTray: true
    property bool showEasyEffects: true         // show the Easy Effects tray glyph in the menu bar
    property bool showSearch: true
    property string webSearchEngine: ""   // optional web-search override: a "?q=" style base URL whose encoded query it appends; "" = the browser's own: Firefox family gets the plain term, URL-based browsers get a built-in DuckDuckGo URL (see browserScript)
    property bool weekStartsMonday: false
    property string terminal: ""              // "" = auto-detect at startup (kitty → ghostty → …, see termProbe); pin a value here or in settings.json to force one
    property string launcher: ""              // "" = built-in Spotlight; set a command (rofi, fuzzel, ...) to use an external launcher instead
    property string filesCmd: "xdg-open \"$HOME\""
    property string clipboardCmd: "cliphist list | (fuzzel --dmenu || wofi --dmenu || rofi -dmenu) | cliphist decode | wl-copy"
    property var appUsage: ({})               // launch counts, feeds the "Suggestions" row in Spotlight
    property var spHiddenApps: []             // desktop ids the user hid from Spotlight search (right-click an app result)
    property int spHiddenRev: 0               // bumped on every hide/show so result bindings re-run immediately (belt and braces against binding-tracking lag)
    property bool clipHistory: true           // keep a clipboard history for Spotlight → Clipboard (needs wl-clipboard + cliphist)
    property bool clipAutoPaste: true         // after picking a clipboard entry / emoji, paste it into the focused app
    property var emojiRecent: []              // recently used emoji, newest first
    property string screenshotDir: ""         // where screenshots are saved ("" = ~/Pictures/Screenshots)
    property bool screenshotSave: true        // save the PNG to screenshotDir
    property bool screenshotClipboard: true   // also copy it to the clipboard
    property bool screenshotNotify: true      // "Screenshot saved" notification
    property int spotRequest: 0
    property string spotWant: "home"          // which Spotlight panel the next request opens: home | clip | emoji | apps
    property int nightTemp: 4000
    // Control Center: ids of the enabled controls, in order (edit with Control Center → Edit Controls)
    property var ccControls: ["wifi", "nowplaying", "bluetooth", "airplane", "focus", "record", "nightshift", "keepawake", "display", "sound"]
    property bool ccMigRec: false              // one-time: add the Screen Recording tile to an existing Control Center layout
    property bool ccMigRem: false              // one-time: add the Reminders tile to an existing Control Center layout
    property bool remMigBar: false             // one-time: add the Reminders item to an existing menu bar
    property bool remShowBadge: true           // red dot on the menu-bar icon while a reminder is due
    property bool recording: false
    property int recSecs: 0
    property var otherConnections: []
    property string keyboardLayout: "EN"      // two-letter label shown in the bar
    property var kbLayouts: []                // configured layouts of the main keyboard: [{ code, name }]
    property int kbIndex: 0                   // index of the active one
    property string kbMain: ""                // name of the main keyboard (Hyprland)
    property string recordFile: ""
    property string fileQuery: ""
    property string fileSearchFor: ""
    property bool fileSearchPending: false
    property var fileHits: []

    readonly property var settingKeys: ["barEnabled", "darkMode", "accent", "fontFamily", "barHeight", "glassOpacity",
        "barStyle", "glassRim", "glassGrain", "glassLiquid", "glassBlur", "barBgOpacity", "glassRealtime", "glassDebug", "wallpaperPath", "use24h", "showDate",
        "showSeconds", "showWorkspaceNumber", "showBatteryPercent", "batteryPercentStyle", "showTray", "showEasyEffects", "showSearch", "webSearchEngine", "barLogoMode", "barCustomLogoPath", "barWidgets", "rightOrder", "weekStartsMonday", "terminal", "launcher",
        "filesCmd", "clipboardCmd", "appUsage", "spHiddenApps", "clipHistory", "clipAutoPaste", "emojiRecent", "powerMode", "screenshotDir", "screenshotSave", "screenshotClipboard", "screenshotNotify", "nightTemp", "ccControls", "ccMigRec", "ccMigRem", "remMigBar", "remShowBadge", "privacyBlocked", "wallpaperDir", "wallpaperFavs", "wallpaperCmd"]
    // Optional bar widgets; tray and Spotlight use their existing showTray/showSearch settings.
    property var barWidgets: ["appleMenu", "appMenus", "volume", "keyboard", "reminders", "notifications", "bluetooth", "privacy", "controlCenter", "clock"]
    // Order of the built-in right-side menu bar icons (drag any of them to rearrange; saved in settings.json).
    // The system tray stays to the left of these.
    property var rightOrder: ["bluetooth", "volume", "keyboard", "battery", "caffeine", "reminders", "notifications", "wifi", "search", "controlCenter", "privacy", "clock"]
    function barWidgetEnabled(id) { return barWidgets.indexOf(id) >= 0; }
    function resolvedBarLogoUrl() {
        var p = String(barCustomLogoPath || "").trim();
        if (p === "") return "";
        if (p.indexOf("://") >= 0) return p;
        var home = Quickshell.env("HOME") || "";
        if (p === "~") p = home;
        else if (p.indexOf("~/") === 0) p = home + p.substring(1);
        else if (p.charAt(0) !== "/") p = home + "/" + p;
        return "file://" + encodeURI(p).replace(/#/g, "%23").replace(/\?/g, "%3F");
    }
    readonly property string barCustomLogoUrl: resolvedBarLogoUrl()
    function setBarWidget(id, enabled) {
        var next = [];
        for (var i = 0; i < barWidgets.length; i++) if (barWidgets[i] !== id) next.push(barWidgets[i]);
        if (enabled) next.push(id);
        barWidgets = next;
    }
    readonly property var accentChoices: [
        { name: "Blue", c: "#0a84ff" }, { name: "Purple", c: "#bf5af2" }, { name: "Pink", c: "#ff375f" },
        { name: "Red", c: "#ff453a" }, { name: "Orange", c: "#ff9f0a" }, { name: "Yellow", c: "#ffd60a" },
        { name: "Green", c: "#30d158" }, { name: "Graphite", c: "#8e8e93" }
    ]

    // ═════════════ CONTROL CENTER LAYOUT ═════════════
    // The Control Center is a 4-column grid. Every control has a size in grid cells; the enabled ones are packed
    // first-fit in the order of `ccControls`, so dragging a control onto another one simply reorders the list.
    readonly property var ccCatalog: [
        { id: "wifi",       label: "Wi-Fi",         glyph: "wifi",       w: 2, h: 1 },
        { id: "bluetooth",  label: "Bluetooth",     glyph: "bluetooth",  w: 1, h: 1 },
        { id: "battery",    label: "Battery",       glyph: "bolt",       w: 2, h: 1 },
        { id: "airplane",   label: "Airplane Mode", glyph: "airplane",   w: 1, h: 1 },
        { id: "focus",      label: "Focus",         glyph: "moon",       w: 2, h: 1 },
        { id: "reminders",  label: "Reminders",     glyph: "reminders",  w: 2, h: 1 },
        { id: "nightshift", label: "Night Shift",   glyph: "nightshift", w: 1, h: 1 },
        { id: "keepawake",  label: "Keep Awake",    glyph: "coffee",     w: 1, h: 1 },
        { id: "darkmode",   label: "Dark Mode",     glyph: "contrast",   w: 1, h: 1 },
        { id: "record",     label: "Screen Recording", glyph: "record",  w: 2, h: 1 },
        { id: "nowplaying", label: "Now Playing",   glyph: "note",       w: 2, h: 2 },
        { id: "display",    label: "Display",       glyph: "sun",        w: 4, h: 1 },
        { id: "sound",      label: "Sound",         glyph: "speaker",    w: 4, h: 1 }
    ]
    readonly property var ccDefault: ["wifi", "nowplaying", "bluetooth", "airplane", "focus", "reminders", "record", "nightshift", "keepawake", "display", "sound", "battery"]
    function ccDef(id) {
        for (var i = 0; i < ccCatalog.length; i++) if (ccCatalog[i].id === id) return ccCatalog[i];
        return null;
    }
    function ccLayout(ids) {
        var cols = 4, occ = [], out = [], seen = {}, rows = 0;
        function isFree(r, c, w, h) {
            for (var y = r; y < r + h; y++) for (var x = c; x < c + w; x++) if (occ[y] && occ[y][x]) return false;
            return true;
        }
        function mark(r, c, w, h) {
            for (var y = r; y < r + h; y++) { if (!occ[y]) occ[y] = []; for (var x = c; x < c + w; x++) occ[y][x] = true; }
        }
        for (var i = 0; i < ids.length; i++) {
            var d = ccDef(ids[i]);
            if (!d || seen[d.id]) continue;
            seen[d.id] = true;
            var placed = false;
            for (var r = 0; !placed; r++) {
                for (var c = 0; c + d.w <= cols; c++) {
                    if (isFree(r, c, d.w, d.h)) {
                        mark(r, c, d.w, d.h);
                        out.push({ id: d.id, col: c, row: r, w: d.w, h: d.h });
                        rows = Math.max(rows, r + d.h);
                        placed = true;
                        break;
                    }
                }
            }
        }
        return { items: out, rows: rows };
    }
    readonly property var ccPlan: ccLayout(ccControls)
    function ccAdd(id) {
        if (ccControls.indexOf(id) < 0) ccControls = ccControls.concat([id]);
    }
    function ccRemove(id) {
        ccControls = ccControls.filter(function (x) { return x !== id; });
    }
    // dropped control `id` with the pointer at (px, py) in grid coordinates: it takes the slot of the nearest control
    function ccDrop(id, px, py, cw, ch, gridH) {
        var order = ccControls.slice(), from = order.indexOf(id);
        if (from < 0) return;
        var to = -1, best = 1e18, it = ccPlan.items;
        for (var i = 0; i < it.length; i++) {
            if (it[i].id === id) continue;
            var o = it[i];
            var cx = o.col * (cw + 10) + (o.w * cw + (o.w - 1) * 10) / 2;
            var cy = o.row * (ch + 10) + (o.h * ch + (o.h - 1) * 10) / 2;
            var dd = (cx - px) * (cx - px) + (cy - py) * (cy - py);
            if (dd < best) { best = dd; to = order.indexOf(o.id); }
        }
        if (py > gridH + 10) to = order.length - 1;
        if (to < 0 || to === from) return;
        order.splice(from, 1);
        order.splice(to, 0, id);
        ccControls = order;
    }

    readonly property string configDir: Quickshell.env("HOME") + "/.config/macbar"
    readonly property string dockConfigDir: Quickshell.env("HOME") + "/.config/macdock"
    readonly property string logDir: Quickshell.env("HOME") + "/.local/state/macbar/logs"
    readonly property int popRoom: 620

    function sh(cmd) { Quickshell.execDetached(["sh", "-c", cmd]); }
    // Append a sanitised line to ~/.local/state/macbar/logs/<scope>.log and echo it to the Quickshell log.
    // Callers must never pass secrets (Wi-Fi passphrases, passphrase lengths, pairing codes) here.
    function logEvent(scope, msg) {
        var line = Qt.formatDateTime(new Date(), "yyyy-MM-dd HH:mm:ss") + " [" + scope + "] " + msg;
        console.log("[" + scope + "]", msg);
        Quickshell.execDetached(["sh", "-c",
            "umask 077; d=\"$1\"; mkdir -p \"$d\" && printf '%s\\n' \"$2\" >> \"$d/$3.log\"",
            "macbar-log", root.logDir, line, scope]);
    }
    // Log out of Hyprland. 0.55+ (Lua) takes a Lua expression; UWSM sessions are stopped through uwsm so the session ends cleanly.
    // `uwsm check is-active` is NOT a reliable gate: it is true whenever graphical-session.target is up,
    // even when uwsm never started this compositor — and a bare `uwsm stop` then *succeeds* with
    // "Compositor is not running" (exit 0) while the session stays alive, so the fallback never runs.
    // Gate on the unit uwsm stop would actually act on instead: if no wayland-wm@.service is active
    // this is not a uwsm session at all, so go straight to the exit dispatcher.
    function logOut() {
        sh('if systemctl --user is-active -q "wayland-wm@*.service"; then uwsm stop && exit 0; fi; '
           + 'exec hyprctl dispatch "hl.dsp.exit()"');
    }

    // ═════════════ PALETTE ═════════════
    QtObject {
        id: pal
        readonly property bool dark: root.darkMode
        readonly property string fam: root.fontFamily
        readonly property color accent: root.accent
        readonly property color fg: dark ? "#FFFFFF" : "#1D1D1F"
        readonly property color fg2: dark ? Qt.rgba(1, 1, 1, 0.62) : Qt.rgba(0, 0, 0, 0.55)
        readonly property color fg3: dark ? Qt.rgba(1, 1, 1, 0.34) : Qt.rgba(0, 0, 0, 0.32)
        readonly property color tile: dark ? Qt.rgba(1, 1, 1, 0.10) : Qt.rgba(1, 1, 1, 0.42)
        readonly property color tileBorder: dark ? Qt.rgba(1, 1, 1, 0.16) : Qt.rgba(1, 1, 1, 0.70)
        readonly property color btnOff: dark ? Qt.rgba(1, 1, 1, 0.20) : Qt.rgba(0, 0, 0, 0.10)
        readonly property color btnHover: dark ? Qt.rgba(1, 1, 1, 0.30) : Qt.rgba(0, 0, 0, 0.16)
        readonly property color hover: dark ? Qt.rgba(1, 1, 1, 0.14) : Qt.rgba(0, 0, 0, 0.09)
        readonly property color sep: dark ? Qt.rgba(1, 1, 1, 0.14) : Qt.rgba(0, 0, 0, 0.12)
        readonly property color track: dark ? Qt.rgba(1, 1, 1, 0.20) : Qt.rgba(0, 0, 0, 0.12)
        readonly property color content: dark ? "#1E1E1E" : "#F5F5F7"
        readonly property color card: dark ? "#2B2B2D" : "#FFFFFF"
        readonly property color cardBorder: dark ? Qt.rgba(1, 1, 1, 0.07) : Qt.rgba(0, 0, 0, 0.08)
        readonly property color switchOff: dark ? Qt.rgba(1, 1, 1, 0.22) : Qt.rgba(0, 0, 0, 0.16)
    }

    // ═════════════ REUSABLE COMPONENTS ═════════════
    // (inline components don't see ids of this file, so everything arrives through properties / `t` = palette)

    // Hand-drawn monochrome glyphs on an 18×18 grid (no icon theme needed)
    component Glyph: Canvas {
        id: gl
        property string kind: ""
        property color color: "white"
        property real level: 3          // speaker / sun intensity 0..3, wifi bars 0..3, battery 0..100
        property bool flag: false       // "disabled" slash for wifi / bluetooth
        width: 18; height: 18
        antialiasing: true
        onKindChanged: requestPaint()
        onColorChanged: requestPaint()
        onLevelChanged: requestPaint()
        onFlagChanged: requestPaint()
        onWidthChanged: requestPaint()
        onHeightChanged: requestPaint()
        onPaint: {
            var ctx = getContext("2d");
            ctx.reset();
            var s = Math.min(width, height) / 18;
            ctx.scale(s, s);
            ctx.strokeStyle = color;
            ctx.fillStyle = color;
            ctx.lineWidth = 1.5;
            ctx.lineCap = "round";
            ctx.lineJoin = "round";
            var PI = Math.PI;
            function circ(x, y, r) { ctx.beginPath(); ctx.arc(x, y, r, 0, PI * 2); }
            function line(x1, y1, x2, y2) { ctx.beginPath(); ctx.moveTo(x1, y1); ctx.lineTo(x2, y2); ctx.stroke(); }
            function poly(p, fill) {
                ctx.beginPath(); ctx.moveTo(p[0], p[1]);
                for (var i = 2; i < p.length; i += 2) ctx.lineTo(p[i], p[i + 1]);
                if (fill) { ctx.closePath(); ctx.fill(); } else ctx.stroke();
            }
            // filled polygon with rounded corners (radius r), used by the media icons
            function rpoly(p, r) {
                var n = p.length / 2;
                ctx.beginPath();
                ctx.moveTo((p[0] + p[2 * (n - 1)]) / 2, (p[1] + p[2 * (n - 1) + 1]) / 2);
                for (var q = 0; q < n; q++) {
                    var x = p[2 * q], y = p[2 * q + 1];
                    var nx = p[2 * ((q + 1) % n)], ny = p[2 * ((q + 1) % n) + 1];
                    ctx.arcTo(x, y, (x + nx) / 2, (y + ny) / 2, r);
                }
                ctx.closePath(); ctx.fill();
            }
            function rrect(x, y, w, h, r) {
                ctx.beginPath(); ctx.moveTo(x + r, y); ctx.lineTo(x + w - r, y); ctx.arcTo(x + w, y, x + w, y + r, r);
                ctx.lineTo(x + w, y + h - r); ctx.arcTo(x + w, y + h, x + w - r, y + h, r);
                ctx.lineTo(x + r, y + h); ctx.arcTo(x, y + h, x, y + h - r, r);
                ctx.lineTo(x, y + r); ctx.arcTo(x, y, x + r, y, r); ctx.closePath();
            }
            var k = kind, i2;

            if (k === "arch") {
                ctx.translate(0.43, 0);
                ctx.beginPath();
                ctx.moveTo(8.54, 0.45);
                ctx.bezierCurveTo(7.78, 2.32, 7.32, 3.54, 6.48, 5.35);
                ctx.bezierCurveTo(7, 5.9, 7.63, 6.54, 8.67, 7.26);
                ctx.bezierCurveTo(7.56, 6.81, 6.8, 6.35, 6.23, 5.87);
                ctx.bezierCurveTo(5.15, 8.13, 3.45, 11.35, 0, 17.55);
                ctx.bezierCurveTo(2.71, 15.98, 4.81, 15.02, 6.77, 14.65);
                ctx.lineTo(6.64, 13.49);
                ctx.lineTo(6.64, 13.4);
                ctx.bezierCurveTo(6.68, 11.67, 7.59, 10.33, 8.66, 10.42);
                ctx.bezierCurveTo(9.72, 10.51, 10.56, 12, 10.51, 13.73);
                ctx.lineTo(10.4, 14.66);
                ctx.bezierCurveTo(12.34, 15.04, 14.44, 16, 17.13, 17.55);
                ctx.bezierCurveTo(16.6, 16.58, 16.12, 15.71, 15.67, 14.88);
                ctx.bezierCurveTo(14.96, 14.33, 14.22, 13.61, 12.75, 12.86);
                ctx.bezierCurveTo(13.77, 13.13, 14.51, 13.44, 15.08, 13.78);
                ctx.bezierCurveTo(10.24, 6.35, 9.4, 3.82, 8.54, 0.45);
                ctx.closePath();
                ctx.fill();
            } else if (k === "wifi") {
                var radii = [3.8, 7.2, 10.6];
                for (i2 = 0; i2 < 3; i2++) {
                    if (i2 >= level) ctx.globalAlpha = 0.3; else ctx.globalAlpha = 1;
                    ctx.beginPath(); ctx.arc(9, 14.6, radii[i2], -PI * 0.75, -PI * 0.25); ctx.stroke();
                }
                ctx.globalAlpha = 1;
                circ(9, 14.6, 1.3); ctx.fill();
                if (flag) line(2.5, 2.5, 15.5, 15.5);
            } else if (k === "ethernet") {
                // RJ45: cable neck on top, plug body, pins rising into the body from below
                ctx.beginPath(); ctx.rect(7.4, 3.6, 3.2, 3.1); ctx.fill();          // cable neck
                ctx.beginPath(); ctx.moveTo(4.2, 6.7); ctx.rect(4.2, 6.7, 9.6, 9.3); ctx.stroke();   // plug shell
                var pinYTop = 13.4;
                for (i2 = 0; i2 < 7; i2++) {
                    var px = 5.4 + i2 * 1.46;
                    line(px, pinYTop, px, 16);
                }
            } else if (k === "bluetooth") {
                poly([5, 5.5, 13, 12.5, 9, 16, 9, 2, 13, 5.5, 5, 12.5], false);
                if (flag) line(2.5, 2.5, 15.5, 15.5);
            } else if (k === "airplane") {
                line(9, 1.8, 9, 16.2);
                poly([2, 10.5, 9, 7, 16, 10.5], false);
                poly([6, 15.5, 9, 13.5, 12, 15.5], false);
            } else if (k === "moon") {
                circ(9, 9, 6.8); ctx.fill();
                ctx.globalCompositeOperation = "destination-out";
                circ(12.2, 6.4, 5.6); ctx.fill();
                ctx.globalCompositeOperation = "source-over";
            } else if (k === "sun") {
                var r = 2.2 + level * 0.5, a = r + 2.2, b = a + 1.2 + level * 0.4;
                circ(9, 9, r); ctx.stroke();
                for (i2 = 0; i2 < 8; i2++) {
                    var ang = i2 * PI / 4;
                    line(9 + Math.cos(ang) * a, 9 + Math.sin(ang) * a, 9 + Math.cos(ang) * b, 9 + Math.sin(ang) * b);
                }
            } else if (k === "nightshift") {
                ctx.beginPath(); ctx.arc(9, 11, 4, PI, PI * 2); ctx.stroke();
                line(2, 11, 16, 11);
                line(5.5, 14.5, 12.5, 14.5);
                line(9, 3.2, 9, 5);
                line(3.6, 5.6, 4.9, 6.9);
                line(14.4, 5.6, 13.1, 6.9);
            } else if (k === "coffee") {
                ctx.beginPath(); ctx.moveTo(3.5, 7.5); ctx.lineTo(12, 7.5); ctx.lineTo(12, 11.5);
                ctx.quadraticCurveTo(12, 15, 7.75, 15); ctx.quadraticCurveTo(3.5, 15, 3.5, 11.5); ctx.closePath(); ctx.stroke();
                ctx.beginPath(); ctx.arc(12.4, 10, 2.2, -PI * 0.5, PI * 0.5); ctx.stroke();
                ctx.beginPath(); ctx.moveTo(6, 2.6); ctx.quadraticCurveTo(7.2, 4, 6, 5.4); ctx.stroke();
                ctx.beginPath(); ctx.moveTo(9.4, 2.6); ctx.quadraticCurveTo(10.6, 4, 9.4, 5.4); ctx.stroke();
            } else if (k === "speaker") {
                poly([2.2, 7, 5.4, 7, 9.2, 3.6, 9.2, 14.4, 5.4, 11, 2.2, 11], true);
                if (level <= 0) {
                    line(12, 6.8, 16, 11.2); line(16, 6.8, 12, 11.2);
                } else {
                    for (i2 = 1; i2 <= Math.min(2, Math.ceil(level / 1.5)); i2++) {
                        ctx.beginPath(); ctx.arc(9.2, 9, 2.4 + i2 * 3.0, -0.62, 0.62); ctx.stroke();
                    }
                }
            } else if (k === "record") {
                circ(9, 9, 7); ctx.stroke();
                circ(9, 9, 3.7); ctx.fill();
            } else if (k === "stoprec") {
                circ(9, 9, 7); ctx.stroke();
                rrect(5.9, 5.9, 6.2, 6.2, 1.6); ctx.fill();
            } else if (k === "mic") {
                rrect(6.5, 1.8, 5, 8.6, 2.5); ctx.stroke();
                ctx.beginPath(); ctx.arc(9, 8.4, 5, 0.12, PI - 0.12, false); ctx.stroke();
                line(9, 13.4, 9, 16); line(6.2, 16, 11.8, 16);
                if (flag) line(2.5, 2.5, 15.5, 15.5);
            } else if (k === "headphones") {
                ctx.beginPath(); ctx.arc(9, 9.8, 5.9, PI, 0, false); ctx.stroke();
                rrect(2.5, 9.4, 3.3, 5.8, 1.5); ctx.fill();
                rrect(12.2, 9.4, 3.3, 5.8, 1.5); ctx.fill();
            } else if (k === "phone") {
                rrect(5.1, 1.8, 7.8, 14.4, 2); ctx.stroke();
                line(7.5, 4.2, 10.5, 4.2);
                line(7.6, 13.7, 10.4, 13.7);
            } else if (k === "easyeffects") {
                // Easy Effects' tray glyph: three sliders (matches its symbolic
                // icon, drawn in the bar's monochrome Mac style).
                line(4.4, 3.2, 4.4, 14.8);
                line(9, 3.2, 9, 14.8);
                line(13.6, 3.2, 13.6, 14.8);
                circ(4.4, 6.6, 1.55); ctx.fill();
                circ(9, 11.4, 1.55); ctx.fill();
                circ(13.6, 8.2, 1.55); ctx.fill();
            } else if (k === "monitor") {
                rrect(2, 3, 14, 9.4, 1.8); ctx.stroke();
                line(6.4, 15.4, 11.6, 15.4); line(9, 12.4, 9, 15.4);
            } else if (k === "camera") {
                rrect(2, 4.6, 14, 9.6, 2.2); ctx.stroke();
                circ(9, 9.4, 2.7); ctx.stroke();
                line(6.8, 3, 11.2, 3);
                if (flag) line(2.5, 2.5, 15.5, 15.5);
            } else if (k === "play") {
                rpoly([5, 3.2, 15, 9, 5, 14.8], 0.8);
            } else if (k === "pause") {
                rrect(4.2, 3.4, 3.4, 11.2, 0.7); ctx.fill();
                rrect(10.4, 3.4, 3.4, 11.2, 0.7); ctx.fill();
            } else if (k === "next") {
                rpoly([1.8, 4, 8.6, 9, 1.8, 14], 0.6);
                rpoly([9.4, 4, 16.2, 9, 9.4, 14], 0.6);
            } else if (k === "prev") {
                rpoly([16.2, 4, 9.4, 9, 16.2, 14], 0.6);
                rpoly([8.6, 4, 1.8, 9, 8.6, 14], 0.6);
            } else if (k === "note") {
                line(7, 12.5, 7, 3.5); line(7, 3.5, 14, 2.2); line(14, 2.2, 14, 11);
                circ(5.2, 13, 2); ctx.fill();
                circ(12.2, 11.6, 2); ctx.fill();
            } else if (k === "search") {
                circ(7.6, 7.6, 4.8); ctx.stroke();
                line(11.2, 11.2, 15.4, 15.4);
            } else if (k === "cc") {
                rrect(2, 3, 14, 5.2, 2.6); ctx.stroke();
                circ(12.4, 5.6, 1.5); ctx.fill();
                rrect(2, 9.8, 14, 5.2, 2.6); ctx.stroke();
                circ(5.6, 12.4, 1.5); ctx.fill();
            } else if (k === "volume") {
                poly([2.2, 7, 5.4, 7, 9.2, 3.6, 9.2, 14.4, 5.4, 11, 2.2, 11], true);
                ctx.beginPath(); ctx.arc(9.2, 9, 4.4, -0.62, 0.62); ctx.stroke();
                ctx.beginPath(); ctx.arc(9.2, 9, 7.4, -0.62, 0.62); ctx.stroke();
            } else if (k === "bolt") {
                poly([10, 1.5, 4.5, 10, 8.4, 10, 7.6, 16.5, 13.5, 7.6, 9.6, 7.6], true);
            } else if (k === "appstore") {
                line(9, 2.8, 3.8, 14.6);
                line(9, 2.8, 14.2, 14.6);
                line(5.4, 11.2, 12.6, 11.2);
            } else if (k === "folder") {
                ctx.beginPath();
                ctx.moveTo(2.2, 13);
                ctx.lineTo(2.2, 5.6);
                ctx.arcTo(2.2, 3.8, 4, 3.8, 1.8);
                ctx.lineTo(6.6, 3.8);
                ctx.lineTo(8.2, 5.8);
                ctx.lineTo(14, 5.8);
                ctx.arcTo(15.8, 5.8, 15.8, 7.6, 1.8);
                ctx.lineTo(15.8, 13);
                ctx.arcTo(15.8, 15.2, 13.6, 15.2, 2.2);
                ctx.lineTo(4.4, 15.2);
                ctx.arcTo(2.2, 15.2, 2.2, 13, 2.2);
                ctx.closePath(); ctx.stroke();
            } else if (k === "layers") {
                ctx.beginPath(); ctx.moveTo(9, 2.4); ctx.lineTo(15.6, 5.8); ctx.lineTo(9, 9.2); ctx.lineTo(2.4, 5.8); ctx.closePath(); ctx.stroke();
                poly([2.4, 9.2, 9, 12.6, 15.6, 9.2], false);
                poly([2.4, 12.4, 9, 15.8, 15.6, 12.4], false);
            } else if (k === "clipboard") {
                rrect(3.6, 3.4, 10.8, 12.6, 2); ctx.stroke();
                rrect(6.4, 1.9, 5.2, 3.4, 1.2); ctx.stroke();
                line(6.4, 9, 11.6, 9);
                line(6.4, 12, 10, 12);
            } else if (k === "smile") {
                circ(9, 9, 6.6); ctx.stroke();
                circ(6.7, 7.5, 0.95); ctx.fill();
                circ(11.3, 7.5, 0.95); ctx.fill();
                ctx.beginPath(); ctx.arc(9, 9.2, 3.7, 0.25, PI - 0.25, false); ctx.stroke();
            } else if (k === "doc") {
                ctx.beginPath(); ctx.moveTo(4.6, 2.2); ctx.lineTo(10.2, 2.2); ctx.lineTo(13.8, 5.8); ctx.lineTo(13.8, 15.8); ctx.lineTo(4.6, 15.8); ctx.closePath(); ctx.stroke();
                poly([10.2, 2.2, 10.2, 5.8, 13.8, 5.8], false);
                line(6.8, 9.6, 11.6, 9.6);
                line(6.8, 12.4, 11.6, 12.4);
            } else if (k === "link") {
                ctx.save(); ctx.translate(9, 9); ctx.rotate(-PI / 4);
                rrect(-7.2, -2.7, 8.2, 5.4, 2.7); ctx.stroke();
                rrect(-1, -2.7, 8.2, 5.4, 2.7); ctx.stroke();
                ctx.restore();
            } else if (k === "photo") {
                rrect(2.4, 3.4, 13.2, 11.2, 2.2); ctx.stroke();
                circ(6.4, 7.4, 1.3); ctx.fill();
                poly([3.2, 13.4, 7.6, 9.4, 10.4, 12, 12.4, 10.2, 14.8, 13.4], false);
            } else if (k === "return") {
                poly([14.5, 4, 14.5, 10, 4.5, 10], false);
                poly([7.5, 7, 4.5, 10, 7.5, 13], false);
            } else if (k === "dots") {
                circ(3.6, 9, 1.35); ctx.fill();
                circ(9, 9, 1.35); ctx.fill();
                circ(14.4, 9, 1.35); ctx.fill();
            } else if (k === "lock") {
                rrect(3.6, 8, 10.8, 7.8, 2); ctx.stroke();
                ctx.beginPath(); ctx.moveTo(6, 8); ctx.lineTo(6, 6); ctx.arc(9, 6, 3, PI, 0, false); ctx.lineTo(12, 8); ctx.stroke();
            } else if (k === "power") {
                ctx.beginPath(); ctx.arc(9, 9.6, 6, -PI / 2 + 0.65, -PI / 2 - 0.65 + PI * 2, false); ctx.stroke();
                line(9, 2.2, 9, 8.4);
            } else if (k === "restart") {
                ctx.beginPath(); ctx.arc(9, 9, 5.8, -1.0, 4.4, false); ctx.stroke();
                poly([9.7, 2.7, 6.6, 1.6, 7.8, 5.4], true);
            } else if (k === "logout") {
                poly([9, 3, 3.5, 3, 3.5, 15, 9, 15], false);
                line(7.5, 9, 15.5, 9);
                poly([12.5, 6, 15.5, 9, 12.5, 12], false);
            } else if (k === "contrast") {
                circ(9, 9, 6.5); ctx.stroke();
                ctx.beginPath(); ctx.arc(9, 9, 6.5, -PI / 2, PI / 2, false); ctx.closePath(); ctx.fill();
            } else if (k === "check") {
                poly([3.5, 9.5, 7.5, 13.5, 14.5, 4.5], false);
            } else if (k === "chevL") {
                poly([11, 3.5, 5.5, 9, 11, 14.5], false);
            } else if (k === "chevR") {
                poly([7, 3.5, 12.5, 9, 7, 14.5], false);
            } else if (k === "bell") {
                ctx.beginPath(); ctx.moveTo(3.4, 12.9);
                ctx.bezierCurveTo(4.6, 11.8, 5.0, 10.6, 5.0, 8.2);
                ctx.bezierCurveTo(5.0, 5.6, 6.8, 3.9, 9.0, 3.9);
                ctx.bezierCurveTo(11.2, 3.9, 13.0, 5.6, 13.0, 8.2);
                ctx.bezierCurveTo(13.0, 10.6, 13.4, 11.8, 14.6, 12.9);
                ctx.closePath(); ctx.stroke();
                line(9, 2.2, 9, 3.9);
                ctx.beginPath(); ctx.arc(9, 14.3, 1.7, 0.25, PI - 0.25); ctx.stroke();
            } else if (k === "reminders") {
                // checklist: three bullets with lines
                for (i2 = 0; i2 < 3; i2++) {
                    var ry = 4.4 + i2 * 4.6;
                    circ(3.8, ry, 1.05); ctx.fill();
                    line(7.2, ry, i2 === 2 ? 11.4 : 14.4, ry);
                }
            } else if (k === "close") {
                line(5, 5, 13, 13); line(13, 5, 5, 13);
            } else if (k === "gear") {
                circ(9, 9, 2.6); ctx.stroke();
                for (i2 = 0; i2 < 8; i2++) {
                    var g2 = i2 * PI / 4;
                    line(9 + Math.cos(g2) * 5.6, 9 + Math.sin(g2) * 5.6, 9 + Math.cos(g2) * 7.6, 9 + Math.sin(g2) * 7.6);
                }
                circ(9, 9, 5.6); ctx.stroke();
            }
        }
    }

    // small pill button used by the Reminders popover (In / At, units, AM / PM, snooze)
    component RemPill: Rectangle {
        id: rp
        required property var t
        property string label: ""
        property bool active: false
        signal clicked()
        width: rpText.implicitWidth + 22
        height: 26
        radius: 13
        color: rp.active ? rp.t.accent : (rpMa.containsMouse ? rp.t.btnHover : rp.t.btnOff)
        Behavior on color { ColorAnimation { duration: 120 } }
        Text {
            id: rpText
            anchors.centerIn: parent
            text: rp.label
            color: rp.active ? "white" : rp.t.fg
            font.family: rp.t.fam
            font.pixelSize: 12
            font.weight: rp.active ? Font.DemiBold : Font.Normal
        }
        MouseArea {
            id: rpMa
            anchors.fill: parent
            hoverEnabled: true
            onClicked: rp.clicked()
        }
    }

    // Liquid Glass slab (liquidglass.frag) or a flat translucent fallback
    component LGlass: Item {
        id: g
        property Item backdrop: null
        property url shaderUrl: ""
        property bool liquid: false
        property bool dark: true
        property real bx: 0                 // position of this slab inside the backdrop item
        property real by: 0
        property real cornerR: 20
        property real tint: 0.4             // 0..1, from the translucency setting
        property real thickness: 30
        property real strength: 1.0         // liquid glass strength multiplier
        property real rim: 0.45
        property real grain: 0.03
        property real blur: 5               // backdrop blur radius, px (settings slider)
        property bool debug: false
        signal shaderError()

        Rectangle {
            visible: !g.liquid
            anchors.fill: parent
            radius: g.cornerR
            color: g.dark ? Qt.rgba(0.12, 0.12, 0.13, 0.30 + g.tint * 0.9) : Qt.rgba(1, 1, 1, 0.30 + g.tint * 0.7)
            border.width: 1
            border.color: g.dark ? Qt.rgba(1, 1, 1, 0.18) : Qt.rgba(1, 1, 1, 0.55)
        }
        Loader {
            anchors.fill: parent
            active: g.liquid && g.backdrop !== null && g.visible
            sourceComponent: Item {
                id: lg
                readonly property real m: 72     // extra backdrop captured around the slab (refraction + blur reach)
                readonly property real p: 10     // shader padding (drop shadow)
                // a Gaussian blur of 8 px or more doesn't need full resolution: blurring at half size is visually identical
                // and costs a quarter of the GPU work, every frame
                readonly property real ds: g.blur >= 8 ? 0.5 : 1.0
                readonly property real bn: g.blur * 1.4 * ds / 64.0     // blur amount in MultiEffect units (at the reduced size)
                ShaderEffectSource {
                    id: bsrc
                    sourceItem: g.backdrop
                    hideSource: true
                    live: true
                    visible: false
                    sourceRect: Qt.rect(g.bx - lg.p - lg.m, g.by - lg.p - lg.m,
                                        g.width + 2 * (lg.p + lg.m), g.height + 2 * (lg.p + lg.m))
                    textureSize: Qt.size(Math.max(1, Math.round(sourceRect.width * lg.ds)), Math.max(1, Math.round(sourceRect.height * lg.ds)))
                }
                MultiEffect {
                    id: bblurFx
                    source: bsrc
                    width: bsrc.sourceRect.width * lg.ds; height: bsrc.sourceRect.height * lg.ds
                    blurEnabled: true
                    blurMax: 64
                    blur: Math.min(1.0, lg.bn)
                    autoPaddingEnabled: false
                    visible: false
                }
                // real Gaussian pre-blur of the backdrop (Qt MultiEffect): the glass shader refracts THIS texture,
                // so there are no sampled copies of the background any more
                ShaderEffectSource {
                    id: bblur
                    sourceItem: bblurFx
                    live: true
                    visible: false
                }
                MultiEffect {
                    id: bblur2Fx
                    source: bblur
                    width: bsrc.sourceRect.width * lg.ds; height: bsrc.sourceRect.height * lg.ds
                    blurEnabled: lg.bn > 1.0
                    blurMax: 64
                    blur: Math.max(0.0, Math.min(1.0, lg.bn - 1.0))
                    autoPaddingEnabled: false
                    visible: false
                }
                // second Gaussian pass: only active when the slider goes past a single pass's 64 px limit
                ShaderEffectSource {
                    id: bblur2
                    // the 2nd pass is a pure copy unless the blur radius exceeds one pass: skip it then (same pixels, one GPU pass less)
                    sourceItem: lg.bn > 1.0 ? bblur2Fx : null
                    live: true
                    visible: false
                }
                ShaderEffect {
                    id: fx
                    x: -lg.p; y: -lg.p
                    width: g.width + 2 * lg.p
                    height: g.height + 2 * lg.p
                    fragmentShader: g.shaderUrl
                    onStatusChanged: {
                        console.log("[macbar-glass] shader status:", status, "(0 = compiled, 1 = uncompiled, 2 = error)", log);
                        if (status === ShaderEffect.Error) g.shaderError();
                    }
                    property variant src: lg.bn > 1.0 ? bblur2 : bblur
                    property real padPx: lg.p
                    property vector2d itemSize: Qt.vector2d(width, height)
                    property vector2d glassSize: Qt.vector2d(g.width, g.height)
                    property vector2d srcSize: Qt.vector2d(bsrc.sourceRect.width, bsrc.sourceRect.height)
                    property vector2d srcOffset: Qt.vector2d(lg.m, lg.m)
                    property real pad: lg.p
                    property real radius: g.cornerR
                    property real bezel: Math.min(g.height * 0.36, 26)
                    property real thickness: g.thickness * g.strength * 1.6      // bar popovers: boosted to match the stronger dock glass
                    property real dispersion: 0.06 * g.strength * 1.3
                    property real magnify: 0.05 * g.strength * 1.6
                    property real rim: g.rim
                    property real grain: g.grain * 0.2
                    property real blurPx: 1.5
                    property real tintMix: g.tint * 0.55
                    property real saturation: 1.25
                    property real dark: g.dark ? 1 : 0
                    property real debug: g.debug ? 1 : 0
                    property real shadowAmt: 1
                }
            }
        }
    }

    // Context for a group of glass slabs that all read ONE shared backdrop texture, so a whole panel full of
    // tiles and buttons costs a single backdrop capture instead of one per slab.
    component GlassCtx: QtObject {
        property var src: null                          // the ShaderEffectSource holding the backdrop
        property rect srcRect: Qt.rect(0, 0, 1, 1)      // where that texture sits, in `frame` coordinates
        property Item frame: null                       // coordinate space of srcRect (the popover layer)
        property bool liquid: false
        property url shaderUrl: ""
        property bool dark: true
        property real tint: 0.4
        property real strength: 1.0
        property real blur: 5               // base backdrop blur radius, px (settings slider)
        property real blurMul: 1.0          // scales the backdrop blur radius of every slab in this context
        property real liquidMul: 1.0        // scales refraction / dispersion / magnify of every slab in this context
        property real paneOpacity: 1.0      // <1 lets the compositor blur show through the shader pane
        property real rim: 0.45
        property real grain: 0.03
        property bool debug: false
        property real outlineW: 0.55        // outlined slabs (Spotlight): border thickness, px
        property real outlineA: 0.9         // border opacity (0..1)
        signal failed()
    }

    // One Liquid Glass slab (tile, button, pill, panel) sampling the shared backdrop of its GlassCtx
    component GGlass: Item {
        id: gg
        required property var gx
        property real cornerR: 22
        property real thickness: 24
        property real strengthMul: 1.0
        property real tintMul: 1.0
        property real shadowAmt: 0.5
        property bool outline: false            // thin border around the slab (used by Spotlight)
        readonly property real outlineW: gx.outlineW    // border thickness in px (set on the GlassCtx)
        readonly property real outlineA: gx.outlineA    // border opacity (set on the GlassCtx)
        readonly property real pad: 10

        // position inside the popover layer; reads every ancestor's x/y so it re-evaluates when anything moves
        function framePos() {
            var px = 0, py = 0, it = gg;
            while (it && it !== gx.frame) { px += it.x; py += it.y; it = it.parent; }
            return Qt.point(px, py);
        }
        readonly property point fp: framePos()

        Rectangle {
            visible: !gg.gx.liquid
            anchors.fill: parent
            radius: gg.cornerR
            // identical to the Dock's "Normal Blur" pane: a translucent tint over the compositor blur
            color: gg.gx.dark ? Qt.rgba(0.10, 0.10, 0.11, gg.gx.tint) : Qt.rgba(1, 1, 1, gg.gx.tint * 0.55)
            border.width: 1
            border.color: gg.gx.dark ? Qt.rgba(0, 0, 0, 0.45) : Qt.rgba(0, 0, 0, 0.12)
            Rectangle {
                anchors.fill: parent
                anchors.margins: 1
                radius: parent.radius - 1
                color: "transparent"
                border.width: 1
                border.color: gg.gx.dark ? Qt.rgba(1, 1, 1, 0.22) : Qt.rgba(1, 1, 1, 0.45)
            }
        }
        Loader {
            anchors.fill: parent
            active: gg.gx.liquid && gg.gx.src !== null && gg.visible
            sourceComponent: Item {
                ShaderEffect {
                    x: -gg.pad; y: -gg.pad
                    width: gg.width + 2 * gg.pad
                    height: gg.height + 2 * gg.pad
                    fragmentShader: gg.gx.shaderUrl
                    onStatusChanged: if (status === ShaderEffect.Error) gg.gx.failed()
                    opacity: gg.gx.paneOpacity
                    property variant src: gg.gx.src
                    property vector2d itemSize: Qt.vector2d(width, height)
                    property vector2d glassSize: Qt.vector2d(gg.width, gg.height)
                    property vector2d srcSize: Qt.vector2d(gg.gx.srcRect.width, gg.gx.srcRect.height)
                    property vector2d srcOffset: Qt.vector2d(gg.fp.x - gg.pad - gg.gx.srcRect.x,
                                                             gg.fp.y - gg.pad - gg.gx.srcRect.y)
                    property real pad: gg.pad
                    property real radius: gg.cornerR
                    property real bezel: Math.min(gg.height * 0.36, 26)
                    property real thickness: gg.thickness * gg.gx.strength * gg.strengthMul * gg.gx.liquidMul * 1.6
                    property real dispersion: 0.06 * gg.gx.strength * gg.strengthMul * gg.gx.liquidMul * 1.3
                    property real magnify: 0.05 * gg.gx.strength * gg.strengthMul * gg.gx.liquidMul * 1.6
                    property real rim: gg.gx.rim
                    property real grain: gg.gx.grain * 0.2
                    property real blurPx: 1.5
                    property real tintMix: gg.gx.tint * 0.55 * gg.tintMul
                    property real saturation: 1.25
                    property real dark: gg.gx.dark ? 1 : 0
                    property real debug: gg.gx.debug ? 1 : 0
                    property real shadowAmt: gg.shadowAmt
                }
            }
        }
        Rectangle {   // the thin outline
            visible: gg.outline
            anchors.fill: parent
            radius: gg.cornerR
            color: "transparent"
            border.width: gg.outlineW
            border.color: Qt.rgba(0.27, 0.27, 0.29, gg.gx.dark ? gg.outlineA : gg.outlineA * 0.75)     // dark gray
        }
    }

    // Control Center tile: its own Liquid Glass slab (children are laid on top of it)
    component CCTile: Item {
        id: tile
        required property var t
        required property var gx
        property real radius: 34
        GGlass { anchors.fill: parent; gx: tile.gx; cornerR: tile.radius; thickness: 22; shadowAmt: 0.45 }
    }

    // small glass pill button ("Edit Controls", "Done", "Reset")
    component CCPill: Item {
        id: pl
        required property var t
        required property var gx
        property string text: ""
        property bool strong: false
        signal clicked()
        width: plText.implicitWidth + 32; height: 28
        GGlass { anchors.fill: parent; gx: pl.gx; cornerR: 14; thickness: 14; strengthMul: 0.6; shadowAmt: 0.4 }
        Rectangle {
            anchors.fill: parent; radius: 14
            color: pla.containsMouse ? (pl.t.dark ? Qt.rgba(1, 1, 1, 0.16) : Qt.rgba(1, 1, 1, 0.34)) : Qt.rgba(1, 1, 1, 0)
        }
        Text {
            id: plText
            anchors.centerIn: parent
            text: pl.text
            color: pl.t.fg; font.family: pl.t.fam; font.pixelSize: 12
            font.weight: pl.strong ? Font.DemiBold : Font.Normal
        }
        MouseArea { id: pla; anchors.fill: parent; hoverEnabled: true; onClicked: pl.clicked() }
    }

    // round glyph button: Liquid Glass disc, accent-coloured glass when "on"
    component CCBtn: Item {
        id: b
        required property var t
        required property var gx
        property string kind: ""
        property bool on: false
        property real level: 3
        property bool flag: false
        property string onTint: ""
        property real d: 40
        property real shadow: 0
        property bool outline: false
        signal clicked()
        property bool bounce: false
        // "jelly" press (Spotlight): jT = how far this button is swollen while held (0..1), jN = how much it is pulled by a
        // swollen neighbour, jDir = which way that neighbour is (-1 left, +1 right)
        property real jT: 0
        property real jN: 0
        property real jDir: 0
        property real gooMix: 0              // 0..1: how much its own glass is replaced by the shared jelly body
        readonly property bool down: bma.pressed
        width: d; height: d
        scale: (bounce && bma.pressed) ? 0.88 : 1
        Behavior on scale { NumberAnimation { duration: 230; easing.type: Easing.OutBack; easing.overshoot: 3.2 } }
        transform: [
            Translate { x: b.jDir * b.jN * 4 },
            Scale {
                origin.x: b.width / 2; origin.y: b.height / 2
                xScale: 1 + b.jT * 0.16 + b.jN * 0.05
                yScale: 1 + b.jT * 0.16 - b.jN * 0.02
            }
        ]
        GGlass { anchors.fill: parent; gx: b.gx; cornerR: b.d / 2; thickness: 14 + b.jT * 18; strengthMul: 0.6 + b.jT * 0.4; shadowAmt: b.shadow + b.jT * 0.25; opacity: 1 - b.gooMix; outline: b.outline }
        Rectangle {
            anchors.fill: parent
            radius: b.d / 2
            color: b.on ? (b.onTint !== "" ? Qt.color(b.onTint) : Qt.rgba(b.t.accent.r, b.t.accent.g, b.t.accent.b, 0.92))
                        : (bma.containsMouse ? (b.t.dark ? Qt.rgba(1, 1, 1, 0.16) : Qt.rgba(1, 1, 1, 0.34)) : Qt.rgba(1, 1, 1, 0))
            Behavior on color { ColorAnimation { duration: 120 } }
        }
        Glyph {
            anchors.centerIn: parent
            width: b.d * 0.46; height: width
            kind: b.kind; level: b.level; flag: b.flag
            color: b.on ? "white" : b.t.fg
        }
        MouseArea { id: bma; anchors.fill: parent; hoverEnabled: true; onClicked: b.clicked() }
    }

    // thin-line slider: icon at each end, slim rounded track between them
    component CCSlider: Item {
        id: s
        required property var t
        property real value: 0
        property string leftKind: "sun"
        property string rightKind: "sun"
        property real leftLevel: 1
        property real rightLevel: 3
        signal moved(real v)
        height: 28
        readonly property real trackX: 28
        readonly property real trackW: Math.max(1, s.width - 28 - 26)
        Glyph {
            x: 4; anchors.verticalCenter: parent.verticalCenter
            width: 16; height: 16
            kind: s.leftKind; level: s.leftLevel
            color: s.t.fg
        }
        Rectangle {
            x: s.trackX; width: s.trackW; height: 4; radius: 2
            anchors.verticalCenter: parent.verticalCenter
            color: s.t.track
        }
        Rectangle {
            x: s.trackX
            width: Math.max(0, Math.min(1, s.value)) * s.trackW
            height: 4; radius: 2
            anchors.verticalCenter: parent.verticalCenter
            color: s.t.fg
        }
        Glyph {
            x: s.width - 20; anchors.verticalCenter: parent.verticalCenter
            width: 16; height: 16
            kind: s.rightKind; level: s.rightLevel
            color: s.t.fg2
        }
        MouseArea {
            anchors.fill: parent
            preventStealing: true
            function setFrom(mx) { s.moved(Math.max(0, Math.min(1, (mx - s.trackX) / s.trackW))); }
            onPressed: mouse => setFrom(mouse.x)
            onPositionChanged: mouse => { if (pressed) setFrom(mouse.x); }
        }
    }

    // one device row of the sound popover: round icon (accent when it is the active device), name, optional second line
    component AudioRow: Item {
        id: ar
        required property var t
        property string title: ""
        property string sub: ""
        property string kind: "speaker"
        property bool selected: false
        signal clicked()
        width: parent ? parent.width : 300
        height: 46
        Rectangle {
            anchors.fill: parent
            radius: 12
            color: ar.t.hover
            opacity: arMa.containsMouse ? 1 : 0
            Behavior on opacity { NumberAnimation { duration: 90 } }
        }
        Rectangle {
            x: 8
            anchors.verticalCenter: parent.verticalCenter
            width: 32; height: 32; radius: 16
            color: ar.selected ? ar.t.accent : ar.t.btnOff
            Behavior on color { ColorAnimation { duration: 120 } }
            Glyph { anchors.centerIn: parent; width: 16; height: 16; kind: ar.kind; level: 3; color: ar.selected ? "white" : ar.t.fg }
        }
        Column {
            x: 50
            anchors.verticalCenter: parent.verticalCenter
            width: parent.width - 50 - 14
            spacing: 1
            Text {
                width: parent.width
                elide: Text.ElideRight
                text: ar.title
                color: ar.t.fg
                font.family: ar.t.fam; font.pixelSize: 13
                font.weight: ar.selected ? Font.DemiBold : Font.Normal
            }
            Text {
                visible: ar.sub !== ""
                width: parent.width
                elide: Text.ElideRight
                text: ar.sub
                color: ar.t.fg2
                font.family: ar.t.fam; font.pixelSize: 11
            }
        }
        MouseArea { id: arMa; anchors.fill: parent; hoverEnabled: true; onClicked: ar.clicked() }
    }

    // ── notification card contents (used by the popups and by the notification centre) ──
    component NotifBody: Item {
        id: nb
        required property var t
        property string app: ""
        property string summary: ""
        property string body: ""
        property string icon: ""
        property int urgency: 1
        property real stamp: 0
        property real nowMs: 0
        property bool showClose: false
        property bool showTime: false
        signal closeClicked()
        width: parent ? parent.width : 340
        height: Math.max(74, textCol.height + 30)

        readonly property string agoText: {
            var m = Math.floor((nb.nowMs - nb.stamp) / 60000);
            return m < 1 ? "now" : (m < 60 ? m + "m ago" : (m < 1440 ? Math.floor(m / 60) + "h ago" : Math.floor(m / 1440) + "d ago"));
        }

        Item {
            x: 14; y: 15; width: 44; height: 44
            Rectangle {
                anchors.fill: parent; radius: 10
                visible: nimg.status !== Image.Ready
                color: nb.t.accent
                Glyph { anchors.centerIn: parent; width: 24; height: 24; kind: "bell"; color: "white" }
            }
            Image {
                id: nimg
                anchors.fill: parent
                visible: status === Image.Ready
                source: nb.icon
                sourceSize.width: 96; sourceSize.height: 96
                fillMode: Image.PreserveAspectFit
                asynchronous: true; smooth: true
            }
        }
        Column {
            id: textCol
            x: 70; y: 14
            width: parent.width - 70 - 44
            spacing: 1
            Text {
                width: parent.width
                text: nb.urgency === 2 ? "TIME SENSITIVE" : nb.app
                horizontalAlignment: /[\u0590-\u08ff]/.test(text) ? Text.AlignRight : Text.AlignLeft
                visible: text !== ""
                color: nb.urgency === 2 ? nb.t.fg2 : nb.t.fg
                font.family: nb.t.fam; font.pixelSize: nb.urgency === 2 ? 12 : 14
                font.weight: Font.DemiBold
                font.letterSpacing: nb.urgency === 2 ? 0.4 : 0
                elide: Text.ElideRight
            }
            Text {
                width: parent.width
                text: nb.summary
                horizontalAlignment: /[\u0590-\u08ff]/.test(text) ? Text.AlignRight : Text.AlignLeft
                visible: text !== ""
                color: nb.t.fg
                font.family: nb.t.fam; font.pixelSize: 14; font.weight: Font.Bold
                wrapMode: Text.Wrap; maximumLineCount: 2; elide: Text.ElideRight
            }
            Text {
                width: parent.width
                text: nb.body
                horizontalAlignment: /[\u0590-\u08ff]/.test(text) ? Text.AlignRight : Text.AlignLeft
                visible: text !== ""
                color: nb.t.fg
                font.family: nb.t.fam; font.pixelSize: 13
                wrapMode: Text.Wrap; maximumLineCount: 3; elide: Text.ElideRight
            }
        }
        Text {
            visible: nb.showTime && !nb.showClose
            anchors.right: parent.right; anchors.rightMargin: 14
            y: 15
            text: nb.agoText
            color: nb.t.fg2
            font.family: nb.t.fam; font.pixelSize: 12
        }
        Rectangle {
            id: xbtn
            visible: nb.showClose
            anchors.right: parent.right; anchors.rightMargin: 10
            y: 10
            width: 22; height: 22; radius: 11
            color: xma.containsMouse ? nb.t.btnHover : nb.t.btnOff
            Glyph { anchors.centerIn: parent; width: 12; height: 12; kind: "close"; color: nb.t.fg }
            MouseArea { id: xma; anchors.fill: parent; hoverEnabled: true; onClicked: nb.closeClicked() }
        }
    }

    // ── settings window pieces ──
    component PRow: Item {
        id: r
        required property var t
        property string title: ""
        default property alias control: slot.data
        width: parent ? parent.width : 0
        height: 42
        Rectangle { visible: r.y > 0.5; x: 14; width: parent.width - 14; height: 1; color: r.t.sep }
        Text {
            x: 14; anchors.verticalCenter: parent.verticalCenter
            text: r.title; color: r.t.dark ? "#F5F5F7" : "#1D1D1F"
            font.family: r.t.fam; font.pixelSize: 13
        }
        Item {
            id: slot
            anchors.right: parent.right; anchors.rightMargin: 14
            anchors.verticalCenter: parent.verticalCenter
            width: childrenRect.width; height: childrenRect.height
        }
    }
    component PCard: Rectangle {
        required property var t
        default property alias content: pcol.data
        width: parent ? parent.width : 0
        height: pcol.implicitHeight
        radius: 10
        color: t.card
        border.width: 1
        border.color: t.cardBorder
        Column { id: pcol; width: parent.width }
    }
    component PSwitch: Item {
        id: sw
        required property var t
        property bool checked: false
        signal toggled(bool value)
        width: 38; height: 22
        Rectangle { anchors.fill: parent; radius: 11; color: sw.checked ? sw.t.accent : sw.t.switchOff }
        Rectangle {
            x: sw.checked ? 18 : 2; y: 2; width: 18; height: 18; radius: 9; color: "white"
            Behavior on x { NumberAnimation { duration: 140; easing.type: Easing.OutCubic } }
        }
        MouseArea { anchors.fill: parent; onClicked: sw.toggled(!sw.checked) }
    }
    component PSlider: Item {
        id: ps
        required property var t
        property real from: 0
        property real to: 1
        property real value: 0
        signal moved(real v)
        width: 190; height: 22
        readonly property real pos: to > from ? Math.max(0, Math.min(1, (value - from) / (to - from))) : 0
        Rectangle { y: 9; width: parent.width; height: 4; radius: 2; color: ps.t.track }
        Rectangle { y: 9; width: ps.pos * (ps.width - 20) + 10; height: 4; radius: 2; color: ps.t.accent }
        Rectangle {
            x: ps.pos * (ps.width - 20); y: 1; width: 20; height: 20; radius: 10; color: "white"
            border.width: 1; border.color: Qt.rgba(0, 0, 0, 0.16)
        }
        MouseArea {
            anchors.fill: parent
            preventStealing: true
            function setFrom(mx) {
                var p = Math.max(0, Math.min(1, (mx - 10) / (ps.width - 20)));
                ps.moved(Math.round((ps.from + p * (ps.to - ps.from)) * 100) / 100);
            }
            onPressed: mouse => setFrom(mouse.x)
            onPositionChanged: mouse => { if (pressed) setFrom(mouse.x); }
        }
    }
    component PSeg: Item {
        id: sg
        required property var t
        property var model: []
        property int current: 0
        property real segWidth: 100
        signal picked(int index)
        width: model.length * segWidth + 4; height: 26
        Rectangle { anchors.fill: parent; radius: 7; color: sg.t.btnOff }
        Rectangle {
            y: 2; x: 2 + sg.current * sg.segWidth; width: sg.segWidth; height: parent.height - 4; radius: 5
            color: sg.t.dark ? "#636366" : "#FFFFFF"
            Behavior on x { NumberAnimation { duration: 140; easing.type: Easing.OutCubic } }
        }
        Row {
            x: 2; y: 2
            Repeater {
                model: sg.model
                delegate: Item {
                    required property var modelData
                    required property int index
                    width: sg.segWidth; height: sg.height - 4
                    Text {
                        anchors.centerIn: parent; text: parent.modelData
                        color: sg.t.dark ? "#F5F5F7" : "#1D1D1F"
                        font.family: sg.t.fam; font.pixelSize: 12
                    }
                    MouseArea { anchors.fill: parent; onClicked: sg.picked(parent.index) }
                }
            }
        }
    }

    // ═════════════ HELP TAB: keybinds sheet (Menu Bar → Help → "Hyprland Keybinds") ═════════════
    KeybindsWindow {
        id: kbWin
        darkMode: root.darkMode
        accentColor: root.accent
        fam: root.fontFamily
    }

    // ═════════════ Wi-Fi settings manager (centered macOS-style sheet) ═════════════
    WifiSettingsWindow {
        id: wifiSetWin
        showing: root.wifiSettingsOpen
        blocked: root.wifiAuthSsid !== ""
        darkMode: root.darkMode
        accentColor: root.accent
        fam: root.fontFamily
        radioOn: root.wifiOn
        activeSsid: root.wifiSsid
        activeSignal: root.wifiSignal
        profiles: root.wifiProfiles
        networks: root.wifiNets
        scanning: root.wifiScanning
        busy: root.wifiSettingsBusy
        joiningSsid: root.wifiBusy
        errorText: root.wifiSettingsError
        onCloseRequested: root.closeWifiSettings()
        onRefreshRequested: root.refreshWifiSettings()
        onRadioRequested: enabled => root.wifiSettingsRadio(enabled)
        onConnectProfileRequested: uuid => root.wifiSettingsConnect(uuid)
        onDisconnectProfileRequested: uuid => root.wifiSettingsDisconnect(uuid)
        onForgetProfileRequested: uuid => root.wifiSettingsForget(uuid)
        onAutoconnectRequested: (uuid, enabled) => root.wifiSettingsAutoconnect(uuid, enabled)
        onJoinRequested: (ssid, secure) => root.wifiSettingsJoin(ssid, secure)
    }

    // ═════════════ Wi-Fi password prompt (centered macOS-style sheet) ═════════════
    WifiPasswordWindow {
        id: wifiPwWin
        showing: root.wifiAuthSsid !== ""
        ssid: root.wifiAuthSsid
        busy: root.wifiAuthBusy
        errorText: root.wifiAuthError
        darkMode: root.darkMode
        accentColor: root.accent
        fam: root.fontFamily
        onSubmitted: pw => root.wifiAuthSubmit(pw)
        onCancelled: root.wifiAuthCancel()
    }

    // ═════════════ Bluetooth settings manager (centered macOS-style sheet) ═════════════
    BluetoothSettingsWindow {
        id: btSetWin
        showing: root.btSettingsOpen
        darkMode: root.darkMode
        accentColor: root.accent
        fam: root.fontFamily
        radioOn: root.btOn
        connectedCount: root.btConnected
        devices: root.btDevices
        scanning: root.btScanning || root.btDiscovering
        busyAddress: root.btBusy
        busyAction: root.btBusyAction
        errorText: root.btError
        onCloseRequested: root.closeBtSettings()
        onRefreshRequested: { root.refreshBt(); root.scanBt(); }
        onScanRequested: { root.btError = ""; root.startBtScan(); }
        onRadioRequested: enabled => root.setBtPower(enabled)
        onConnectRequested: address => root.connectBt(address)
        onDisconnectRequested: address => root.disconnectBt(address)
        onPairRequested: address => root.pairBt(address)
        onForgetRequested: address => root.forgetBt(address)
    }

    // ═════════════ STATE & DATA SOURCES ═════════════
    SystemClock { id: clock; precision: root.showSeconds ? SystemClock.Seconds : SystemClock.Minutes }

    readonly property string clockText: {
        var d = clock.date;
        var tf = root.use24h ? (root.showSeconds ? "HH:mm:ss" : "HH:mm") : (root.showSeconds ? "h:mm:ss AP" : "h:mm AP");
        var t = Qt.formatDateTime(d, tf);
        return root.showDate ? Qt.formatDateTime(d, "ddd d MMM") + "  " + t : t;
    }

    // active app
    function lookup(appId) {
        if (!appId) return null;
        var e = DesktopEntries.byId(appId);
        if (!e && DesktopEntries.heuristicLookup) e = DesktopEntries.heuristicLookup(appId);
        return e;
    }
    readonly property var activeTl: ToplevelManager.activeToplevel
    readonly property string activeAppId: activeTl ? (activeTl.appId || "") : ""
    readonly property string appName: {
        if (activeAppId === "") return "Desktop";
        var e = lookup(activeAppId);
        return e ? e.name : activeAppId;
    }
    // Hyprland's view of the focused window (floating / fullscreen / pinned / pid ...), refreshed when a menu opens
    property var activeWin: null
    function refreshActive() { if (!awProc.running) awProc.running = true; }
    onActiveTlChanged: { refreshActive(); swTrack(); }      // swTrack = window-switcher recent-app order
    Process {
        id: awProc
        command: ["hyprctl", "-j", "activewindow"]
        stdout: StdioCollector {
            onStreamFinished: {
                var o = null;
                try { o = JSON.parse(text); } catch (err) { o = null; }
                root.activeWin = (o && o.address) ? o : null;
            }
        }
    }

    // Terminal auto-detect. settings.json is machine-local and ships its own copy of `terminal`,
    // so a template change (e.g. kitty replacing ghostty) can leave machines configured for a
    // binary they don't have — the default-apps choice then silently no-ops on click.
    // Resolution: honour the configured value while its binary exists; stale (or "") values
    // fall through to the first installed candidate in termChain.
    property string termChain: (terminal && terminal !== "")
        ? JSON.stringify(terminal) + " kitty ghostty alacritty foot wezterm konsole ptyxis terminator tilix xterm"
        : "kitty ghostty alacritty foot wezterm konsole ptyxis terminator tilix xterm"
    function resolveTerm() {
        termProbe.command = ["sh", "-c", "for t in " + root.termChain + "; do command -v \"$t\" >/dev/null 2>&1 && { echo \"$t\"; break; }; done"];
        termProbe.running = true;
    }
    function termStale(from, to) {
        // one-shot heads-up when a configured terminal isn't installed on this machine
        if (!from || from === to) return;
        Quickshell.execDetached(["notify-send", "-a", "macbar", "macbar", "Terminal \"" + from + "\" isn't installed here — using \"" + to + "\""]);
    }
    Process {
        id: termProbe
        stdout: StdioCollector {
            onStreamFinished: {
                var found = text.trim();
                if (!found) found = "kitty";     // last resort so a click always at least opens something
                if (found === root.terminal) return;
                var from = root.terminal;
                root.terminal = found;
                root.termStale(from, found);
            }
        }
    }
    // current Hyprland workspace number (empty on special/unnamed workspaces)
    readonly property string workspaceNumber: {
        var w = Hyprland.focusedWorkspace;
        if (!w || !w.id || w.id <= 0) return "";
        return String(w.id);
    }
    readonly property int menuTitleHPad: 10
    readonly property int menuTitleSpacing: menuTitleHPad * 2
    readonly property var menuTitles: [
        { id: "apple", label: "" },
        { id: "app", label: appName, bold: true },
        { id: "file", label: "File" },
        { id: "edit", label: "Edit" },
        { id: "view", label: "View" },
        { id: "window", label: "Window" },
        { id: "help", label: "Help", suffix: (showWorkspaceNumber && workspaceNumber !== "") ? workspaceNumber : "" }
    ]

    // audio
    readonly property var sink: Pipewire.defaultAudioSink
    PwObjectTracker { objects: [root.sink] }
    readonly property real volume: (sink && sink.audio) ? sink.audio.volume : 0
    readonly property bool muted: (sink && sink.audio) ? sink.audio.muted : false
    // The OSD mirrors hardware-key changes as well as changes made from this shell.
    property bool osdReady: false
    property bool osdVisible: false
    property string osdKind: "volume"
    property real osdValue: 0
    // The OSD is for hardware keys only: changes made from this shell (Control Center, volume popover, bar scroll,
    // device switching) open a short quiet window for their kind, during which the resulting change is not shown.
    property real osdQuietVolUntil: 0
    property real osdQuietBrightUntil: 0
    function osdQuiet(kind, ms) {
        var t = Date.now() + ms;
        if (kind === "brightness") osdQuietBrightUntil = Math.max(osdQuietBrightUntil, t);
        else osdQuietVolUntil = Math.max(osdQuietVolUntil, t);
    }
    function showOsd(kind, value) {
        if (!osdReady) return;
        if (Date.now() < (kind === "brightness" ? osdQuietBrightUntil : osdQuietVolUntil)) return;
        osdKind = kind;
        osdValue = Math.max(0, Math.min(1, value));
        osdVisible = true;
        osdTimer.restart();
    }
    onVolumeChanged: showOsd("volume", muted ? 0 : volume)
    onMutedChanged: showOsd("volume", muted ? 0 : volume)
    Timer { id: osdTimer; interval: 1500; onTriggered: root.osdVisible = false }
    Timer { interval: 1200; running: true; repeat: false; onTriggered: root.osdReady = true }
    function setVolume(v) { osdQuiet("volume", 600); if (sink && sink.audio) { sink.audio.muted = false; sink.audio.volume = Math.max(0, Math.min(1, v)); } }
    function toggleMute() { osdQuiet("volume", 600); if (sink && sink.audio) sink.audio.muted = !sink.audio.muted; }
    readonly property var micSource: Pipewire.defaultAudioSource
    PwObjectTracker { objects: [root.micSource] }
    readonly property bool micMuted: (micSource && micSource.audio) ? micSource.audio.muted : true
    function toggleMicMute() { if (micSource && micSource.audio) micSource.audio.muted = !micSource.audio.muted; }
    readonly property real volLevel: muted || volume <= 0.001 ? 0 : (volume < 0.34 ? 1 : (volume < 0.67 ? 2 : 3))
    readonly property real micVolume: (micSource && micSource.audio) ? micSource.audio.volume : 0
    function setMicVolume(v) { if (micSource && micSource.audio) { micSource.audio.muted = false; micSource.audio.volume = Math.max(0, Math.min(1, v)); } }

    // Device lists come straight from the PipeWire graph, so plugging in headphones / a headset updates the picker at once.
    PwObjectTracker { objects: Pipewire.nodes.values }
    function audioDevices(wantOutput) {
        var ns = Pipewire.nodes.values, out = [];
        for (var i = 0; i < ns.length; i++) {
            var n = ns[i];
            if (!n || !n.audio || n.isStream) continue;
            var isOut = n.type !== undefined ? ((n.type & PwNodeType.Sink) !== 0 && (n.type & PwNodeType.Source) === 0) : n.isSink;
            var isIn = n.type !== undefined ? ((n.type & PwNodeType.Source) !== 0 && (n.type & PwNodeType.Sink) === 0) : !n.isSink;
            if (wantOutput ? isOut : isIn) out.push(n);
        }
        out.sort(function (a, b) { return String(a.description || a.name).localeCompare(String(b.description || b.name)); });
        return out;
    }
    // Group playback streams by application: one control per app, even if it owns multiple output streams.
    property int audioTick: 0
    function audioApps() {
        var tick = audioTick, ns = Pipewire.nodes.values, groups = {}, out = [];
        for (var i = 0; i < ns.length; i++) {
            var n = ns[i];
            if (!n || !n.audio || !n.isStream) continue;
            var playback = n.type !== undefined ? ((n.type & PwNodeType.AudioOutStream) !== 0) : !n.isSink;
            if (!playback) continue;
            var p = n.properties || {};
            var name = String(p["application.name"] || p["node.description"] || n.description || p["application.process.binary"] || p["node.name"] || n.name || "App");
            if (name.toLowerCase() === "peak detect") continue;
            var key = String(p["application.id"] || p["application.process.binary"] || name).toLowerCase();
            if (!groups[key]) groups[key] = { key: key, name: name, nodes: [], volume: 0, muted: true };
            var g = groups[key];
            g.nodes.push(n);
            g.volume += Math.max(0, Math.min(1, Number(n.audio.volume) || 0));
            g.muted = g.muted && !!n.audio.muted;
        }
        for (var k in groups) {
            var g = groups[k];
            g.volume /= Math.max(1, g.nodes.length);
            out.push(g);
        }
        out.sort(function (a, b) { return a.name.localeCompare(b.name); });
        return out;
    }
    readonly property var appAudioStreams: audioApps()
    function setAppVolume(app, v) {
        if (!app || !app.nodes) return;
        osdQuiet("volume", 600);
        var value = Math.max(0, Math.min(1, v));
        for (var i = 0; i < app.nodes.length; i++) {
            var n = app.nodes[i];
            if (n && n.audio) { n.audio.muted = false; n.audio.volume = value; }
        }
    }
    readonly property var audioOutputs: audioDevices(true)
    readonly property var audioInputs: audioDevices(false)
    function audioKind(n, isOut) {
        if (!isOut) return "mic";
        var p = n.properties || {}, f = String(p["device.form-factor"] || "").toLowerCase();
        var t = (String(n.description) + " " + String(n.name)).toLowerCase();
        if (f === "headphone" || f === "headset" || /headphone|headset|airpods|buds|bluez/.test(t)) return "headphones";
        if (f === "hdmi" || f === "tv" || f === "monitor" || /hdmi|displayport|display port/.test(t)) return "monitor";
        return "speaker";
    }
    // "Family 17h HD Audio Controller Analog Stereo" -> ["Family 17h HD Audio Controller", "Analog Stereo"]
    function audioSplit(d) {
        d = String(d || "");
        var m = /^(.*?)\s+((?:Analog|Digital|Pro|Stereo|Mono|Speaker|Headphones|Headset|Microphone|Line|HDMI|DisplayPort|S\/PDIF|Surround)\b.*)$/i.exec(d);
        return (m && m[1].length > 2) ? [m[1], m[2]] : [d, ""];
    }
    function chooseAudio(n) {      // make this device the default; wpctl ships with WirePlumber, pactl is the fallback
        if (!n) return;
        osdQuiet("volume", 1500);
        Quickshell.execDetached(["sh", "-c", "wpctl set-default \"$1\" 2>/dev/null || pactl \"$3\" \"$2\"", "sh", String(n.id), String(n.name),
                                 (n.type !== undefined ? ((n.type & PwNodeType.Sink) !== 0) : n.isSink) ? "set-default-sink" : "set-default-source"]);
    }

    // battery
    readonly property var bat: UPower.displayDevice
    readonly property bool hasBattery: bat !== null && bat !== undefined && bat.isPresent
    readonly property real batPct: {
        if (!hasBattery) return 0;
        var p = bat.percentage;
        return Math.round(p <= 1.0 ? p * 100 : p);
    }
    readonly property bool charging: hasBattery && (bat.state === UPowerDeviceState.Charging
                                                     || bat.state === UPowerDeviceState.FullyCharged)

    // batteries report seconds; "1:23" is the shape macOS shows for battery estimates
    function fmtBatteryTime(s) {
        if (s === undefined || s === null || s <= 0 || s >= 31536000) return "";
        var h = Math.floor(s / 3600), m = Math.round((s % 3600) / 60);
        if (m >= 60) { h += 1; m = 0; }
        if (h === 0 && m === 0) return "";
        return h > 0 ? (h + ":" + String(m).padStart(2, "0") + " h") : (m + " min");
    }
    readonly property string batLine: {
        if (!hasBattery) return "";
        if (bat.state === UPowerDeviceState.FullyCharged) return "Fully Charged";
        if (charging) { var f = fmtBatteryTime(bat.timeToFull); return f !== "" ? "Charging · " + f + " until full" : "Charging"; }
        if (bat.state === UPowerDeviceState.Discharging) { var r = fmtBatteryTime(bat.timeToEmpty); return r !== "" ? r + " remaining" : "On Battery"; }
        return "Power Adapter";
    }
    // extra battery details for the power popover (health / energy / draw / cycles)
    property int batCycles: -1
    function refreshBatteryExtras() { if (!batExtrasProc.running) batExtrasProc.running = true; }
    Process {
        id: batExtrasProc
        command: ["sh", "-c", "for f in /sys/class/power_supply/BAT*/cycle_count /sys/class/power_supply/CMB*/cycle_count; do [ -r \"$f\" ] && { cat \"$f\"; exit 0; }; done"]
        stdout: StdioCollector {
            onStreamFinished: {
                var n = parseInt(text.trim(), 10);
                root.batCycles = isNaN(n) ? -1 : n;
            }
        }
    }
    // the display device has the live energy/rate, but health lives on the physical battery
    readonly property var batHw: {
        var ds = UPower.devices ? UPower.devices.values : [];
        for (var i = 0; i < ds.length; i++) {
            var d = ds[i];
            if (d && d.isPresent && d.type === UPowerDeviceType.Battery) return d;
        }
        return null;
    }
    readonly property var batStats: {
        if (!hasBattery) return [];
        var out = [];
        var hw = batHw || bat;
        var h = hw.healthPercentage || 0;
        if (h > 0 && h <= 1) h *= 100;
        if (h > 0)
            out.push({ label: "Health", value: Math.round(h) + "%", color: h < 70 ? "#FF9F0A" : pal.fg });
        var e = bat.energy || 0, cap = bat.energyCapacity || 0;
        if (cap > 0)
            out.push({ label: "Energy", value: e.toFixed(1) + " / " + cap.toFixed(1) + " Wh" });
        var rate = bat.changeRate;
        if (rate !== undefined && rate !== null && isFinite(rate)) {
            var w = Math.abs(rate);
            var lbl = charging ? "Charge rate" : (bat.state === UPowerDeviceState.Discharging ? "Power draw" : "Power");
            out.push({ label: lbl, value: w.toFixed(1) + " W", color: charging && w > 0.05 ? "#30D158" : pal.fg });
        }
        if (root.batCycles >= 0)
            out.push({ label: "Cycles", value: String(root.batCycles) });
        return out;
    }

    // media
    readonly property var player: {
        var ps = Mpris.players.values, best = null;
        for (var i = 0; i < ps.length; i++) {
            if (ps[i].isPlaying) return ps[i];
            if (!best) best = ps[i];
        }
        return best;
    }

    // wifi
    property bool wifiOn: true
    property string wifiSsid: ""
    property int wifiSignal: 0
    readonly property int wifiLevel: !wifiOn ? 0 : (wifiSsid === "" ? 0 : (wifiSignal > 66 ? 3 : (wifiSignal > 33 ? 2 : 1)))
    function refreshWifi() { if (!wifiProc.running) wifiProc.running = true; }
    Process {
        id: wifiProc
        command: ["sh", "-c", "nmcli radio wifi 2>/dev/null; nmcli -t -f ACTIVE,SSID,SIGNAL dev wifi 2>/dev/null | grep '^yes' | head -n1"]
        stdout: StdioCollector {
            onStreamFinished: {
                var l = text.split("\n");
                root.wifiOn = (l[0] || "").trim() === "enabled";
                var a = (l[1] || "").trim();
                if (a !== "") {
                    var parts = a.split(":");
                    root.wifiSignal = parseInt(parts[parts.length - 1]) || 0;
                    root.wifiSsid = parts.slice(1, parts.length - 1).join(":").replace(/\\/g, "");
                } else { root.wifiSsid = ""; root.wifiSignal = 0; }
            }
        }
    }
    function toggleWifi() {
        root.wifiOn = !root.wifiOn;
        Quickshell.execDetached(["nmcli", "radio", "wifi", root.wifiOn ? "on" : "off"]);
        settleTimer.restart();
    }

    // wifi network list (feeds the Wi-Fi popover and the settings window)
    property var wifiNets: []                  // [{ ssid, signal, secure, inUse, saved, savedUuid }]
    property var wifiProfiles: []              // [{ uuid, name, ssid, autoconnect, active, device }]
    property bool wifiScanning: false
    property string wifiBusy: ""               // ssid currently being joined
    property string wifiError: ""
    // Wi-Fi settings manager (centered WifiSettingsWindow; all actions go through nmcli argv)
    property bool wifiSettingsOpen: false
    property string wifiSettingsBusy: ""       // radio | up:<uuid> | down:<uuid> | delete:<uuid> | auto:<uuid>
    property string wifiSettingsError: ""
    property string _wifiSettingsErr: ""
    function openWifiSettings() {
        wifiSettingsError = "";
        if (!wifiSettingsProc.running) wifiSettingsBusy = "";
        wifiSettingsOpen = true;
        refreshWifiSettings();
        refreshConnections();
    }
    function closeWifiSettings() {
        wifiSettingsOpen = false;
        wifiSettingsError = "";
        if (!wifiSettingsProc.running) wifiSettingsBusy = "";
    }
    function refreshWifiSettings() {
        scanWifi();
        refreshWifi();
    }
    function runWifiSettingsAction(key, cmd) {
        if (wifiSettingsProc.running || wifiConnProc.running) return false;
        wifiSettingsError = "";
        _wifiSettingsErr = "";
        wifiSettingsBusy = key;
        wifiSettingsProc.command = cmd;
        wifiSettingsProc.running = true;
        return true;
    }
    function wifiSettingsRadio(enabled) {
        if (wifiOn === enabled) return;
        runWifiSettingsAction("radio", ["nmcli", "radio", "wifi", enabled ? "on" : "off"]);
    }
    function wifiSettingsConnect(uuid) {
        if (!uuid) return;
        runWifiSettingsAction("up:" + uuid, ["nmcli", "--wait", "25", "connection", "up", "uuid", uuid]);
    }
    function wifiSettingsDisconnect(uuid) {
        if (!uuid) return;
        runWifiSettingsAction("down:" + uuid, ["nmcli", "--wait", "25", "connection", "down", "uuid", uuid]);
    }
    function wifiSettingsForget(uuid) {
        if (!uuid) return;
        runWifiSettingsAction("delete:" + uuid, ["nmcli", "connection", "delete", "uuid", uuid]);
    }
    function wifiSettingsAutoconnect(uuid, enabled) {
        if (!uuid) return;
        runWifiSettingsAction("auto:" + uuid,
            ["nmcli", "connection", "modify", "uuid", uuid, "connection.autoconnect", enabled ? "yes" : "no"]);
    }
    function wifiSettingsJoin(ssid, secure) {
        if (ssid === "" || wifiSettingsProc.running || wifiConnProc.running) return;
        if (secure) { wifiAskPassword(ssid); return; }
        connectWifi(ssid, "");
    }
    // password prompt (centered WifiPasswordWindow; the network handler owns the rest)
    property string wifiAuthSsid: ""
    property bool wifiAuthBusy: false
    property string wifiAuthError: ""
    property string _wifiPendingSecret: ""
    function wifiAskPassword(ssid) {
        wifiAuthError = "";
        wifiAuthBusy = false;
        wifiAuthSsid = ssid;
        root.logEvent("wifi", "password prompt opened for \"" + ssid + "\"");
    }
    function wifiAuthSubmit(pw) {
        if (wifiAuthSsid === "" || wifiAuthBusy || wifiConnProc.running) return;
        if (!pw || pw === "") return;
        wifiAuthBusy = true;
        wifiAuthError = "";
        wifiError = "";
        // Never log the passphrase or its length.
        root.logEvent("wifi", "password submitted for \"" + wifiAuthSsid + "\" (hidden)");
        connectWifi(wifiAuthSsid, pw);
    }
    function wifiAuthCancel() {
        if (wifiAuthBusy) return;
        root.logEvent("wifi", "password prompt cancelled for \"" + wifiAuthSsid + "\"");
        wifiAuthSsid = "";
        wifiAuthError = "";
    }
    function sigLevel(s) { return s > 66 ? 3 : (s > 33 ? 2 : 1); }
    // split an `nmcli -t` line on unescaped colons (and unescape \: and \\)
    function splitNm(line) {
        var out = [], cur = "";
        for (var i = 0; i < line.length; i++) {
            var c = line[i];
            if (c === "\\" && i + 1 < line.length) { cur += line[i + 1]; i++; }
            else if (c === ":") { out.push(cur); cur = ""; }
            else cur += c;
        }
        out.push(cur);
        return out;
    }
    function nmErr(t) {
        var lines = (t || "").trim().split("\n"), s = "";
        for (var i = 0; i < lines.length; i++) {
            var raw = lines[i].trim();
            if (raw === "") continue;
            // ignore nmcli's interactive prompt lines when --ask is used
            if (/^password\b.*:\s*$/i.test(raw)) continue;
            if (/^error:/i.test(raw) || /secrets were required|no secrets|password|no network|not found|failed/i.test(raw)) {
                s = raw.replace(/^Error:\s*/, "");
                break;
            }
            if (s === "") s = raw.replace(/^Error:\s*/, "");
        }
        if (/secrets were required|no secrets|password/i.test(s)) return "Incorrect password.";
        if (/no network with ssid|not found/i.test(s)) return "Network not found.";
        return s !== "" ? s : "Couldn't join the network.";
    }
    function scanWifi() {
        if (wifiListProc.running) return;
        wifiScanning = true;
        wifiListProc.running = true;
    }
    Process {
        id: wifiListProc
        command: ["sh", "-c",
            "nmcli dev wifi rescan >/dev/null 2>&1; "
            + "nmcli -t -f UUID,TYPE,DEVICE connection show 2>/dev/null | sed 's/^/A:/'; "
            + "nmcli -t -f UUID,TYPE connection show 2>/dev/null | while IFS=: read -r uuid type; do "
            + "[ \"$type\" = \"802-11-wireless\" ] || continue; "
            + "printf 'P:\\n'; "
            + "nmcli -t -f connection.uuid,connection.id,connection.autoconnect,802-11-wireless.ssid connection show uuid \"$uuid\" 2>/dev/null | sed 's/^/F:/'; "
            + "done; "
            + "nmcli -t -f IN-USE,SSID,SIGNAL,SECURITY dev wifi list --rescan no 2>/dev/null | sed 's/^/N:/'"]
        stdout: StdioCollector {
            onStreamFinished: {
                var lines = text.split("\n"), active = {}, saved = {}, profiles = [], cur = null, best = {}, i, f;
                for (i = 0; i < lines.length; i++) {
                    var line = lines[i];
                    if (line.indexOf("A:") === 0) {
                        f = root.splitNm(line.substring(2));
                        if (f.length >= 3 && f[1] === "802-11-wireless" && f[2] !== "" && f[2] !== "--")
                            active[f[0]] = f[2];
                    } else if (line.indexOf("P:") === 0) {
                        cur = { uuid: "", name: "", ssid: "", autoconnect: false, active: false, device: "" };
                        profiles.push(cur);
                    } else if (line.indexOf("F:") === 0 && cur) {
                        f = root.splitNm(line.substring(2));
                        if (f.length >= 2) {
                            if (f[0] === "connection.uuid") cur.uuid = f[1];
                            else if (f[0] === "connection.id") cur.name = f[1];
                            else if (f[0] === "connection.autoconnect") cur.autoconnect = (f[1] === "yes");
                            else if (f[0] === "802-11-wireless.ssid") cur.ssid = f[1];
                        }
                    }
                }
                var profs = [];
                for (i = 0; i < profiles.length; i++) {
                    var p = profiles[i];
                    if (!p.uuid) continue;
                    if (!p.ssid) p.ssid = p.name;
                    if (!p.name) p.name = p.ssid;
                    p.active = active[p.uuid] !== undefined;
                    p.device = p.active ? active[p.uuid] : "";
                    saved[p.ssid] = p.uuid;
                    if (saved[p.name] === undefined) saved[p.name] = p.uuid;
                    profs.push(p);
                }
                profs.sort(function (a, b) {
                    if (a.active !== b.active) return a.active ? -1 : 1;
                    return String(a.ssid || a.name).localeCompare(String(b.ssid || b.name));
                });
                if (JSON.stringify(profs) !== JSON.stringify(root.wifiProfiles)) root.wifiProfiles = profs;

                for (i = 0; i < lines.length; i++) {
                    if (lines[i].indexOf("N:") !== 0) continue;
                    f = root.splitNm(lines[i].substring(2));
                    if (f.length < 4 || f[1] === "") continue;
                    var ssid = f[1], sig = parseInt(f[2]) || 0, sec = f[3];
                    var n = { ssid: ssid, signal: sig, secure: (sec !== "" && sec !== "--"),
                              inUse: f[0] === "*", saved: saved[ssid] !== undefined,
                              savedUuid: saved[ssid] || "" };
                    var o = best[ssid];
                    if (!o) best[ssid] = n;
                    else {
                        if (n.signal > o.signal) o.signal = n.signal;
                        if (n.inUse) o.inUse = true;
                    }
                }
                var arr = [];
                for (var k in best) arr.push(best[k]);
                arr.sort(function (a, b) {
                    if (a.inUse !== b.inUse) return a.inUse ? -1 : 1;
                    return b.signal - a.signal;
                });
                if (JSON.stringify(arr) !== JSON.stringify(root.wifiNets)) root.wifiNets = arr;
                root.wifiScanning = false;
            }
        }
        onExited: root.wifiScanning = false
    }
    function connectWifi(ssid, pw) {
        if (wifiConnProc.running) return;
        wifiError = "";
        wifiBusy = ssid;
        var secret = (pw && pw !== "") ? pw : "";
        // never pass the passphrase as an argv element (visible in ps/proc):
        // nmcli reads it from stdin when --ask is set, then we close stdin so it can't hang on a retry prompt
        var cmd = ["nmcli", "--wait", "25"];
        if (secret !== "") cmd.push("--ask");
        cmd.push("dev", "wifi", "connect", ssid);
        root._wifiPendingSecret = secret;
        wifiConnProc.stdinEnabled = secret !== "";
        wifiConnProc.ssid = ssid;
        wifiConnProc.command = cmd;
        wifiConnProc.running = true;
        // Never log the passphrase or its length.
        root.logEvent("wifi", "connecting to \"" + ssid + "\"");
    }
    Process {
        id: wifiConnProc
        property string ssid: ""
        onStarted: {
            if (root._wifiPendingSecret !== "") {
                write(root._wifiPendingSecret + "\n");
                root._wifiPendingSecret = "";
                stdinEnabled = false;       // EOF: nmcli can never wait for a second prompt
            }
        }
        stderr: StdioCollector {
            onStreamFinished: {
                if (text.trim() === "") return;
                var e = root.nmErr(text);
                if (root.wifiAuthSsid !== "") root.wifiAuthError = e;
                else root.wifiError = e;
            }
        }
        onExited: (code, status) => {
            root.wifiBusy = "";
            root._wifiPendingSecret = "";
            wifiConnProc.stdinEnabled = false;
            if (code === 0) {
                root.wifiError = "";
                root.logEvent("wifi", "joined \"" + wifiConnProc.ssid + "\"");
                if (root.wifiAuthSsid !== "") {
                    root.wifiAuthSsid = "";
                    root.wifiAuthBusy = false;
                    root.wifiAuthError = "";
                }
            } else {
                var e = root.wifiAuthSsid !== "" ? root.wifiAuthError : root.wifiError;
                if (e === "") e = "Couldn't join the network.";
                root.logEvent("wifi", "failed to join \"" + wifiConnProc.ssid + "\": " + e);
                if (root.wifiAuthSsid !== "") {
                    root.wifiAuthBusy = false;
                    root.wifiAuthError = e;
                } else {
                    root.wifiError = e;
                }
            }
            wifiAfter.restart();
        }
    }
    function disconnectWifi() {
        sh("nmcli -t -f DEVICE,TYPE dev | grep ':wifi$' | cut -d: -f1 | head -n1 | xargs -r nmcli dev disconnect");
        wifiAfter.restart();
    }
    Timer { id: wifiAfter; interval: 1200; onTriggered: { root.scanWifi(); root.refreshWifi(); root.refreshConnections(); } }
    // keep the settings window fresh while it is open (paused during a modal password prompt or an action)
    Timer {
        interval: 6000; repeat: true
        running: root.wifiSettingsOpen && root.wifiAuthSsid === "" && root.wifiSettingsBusy === "" && root.wifiBusy === ""
        onTriggered: root.scanWifi()
    }
    Process {
        id: wifiSettingsProc
        stderr: StdioCollector {
            onStreamFinished: if (text.trim() !== "") root._wifiSettingsErr = text;
        }
        onExited: (code, status) => {
            root.wifiSettingsBusy = "";
            if (code === 0) {
                root.wifiSettingsError = "";
            } else if (root._wifiSettingsErr.trim() === "") {
                root.wifiSettingsError = "Couldn't update Wi-Fi settings.";
            } else {
                root.wifiSettingsError = root.nmErr(root._wifiSettingsErr);
            }
            root._wifiSettingsErr = "";
            root.scanWifi();
            root.refreshWifi();
            root.refreshConnections();
            wifiAfter.restart();
        }
    }
    function refreshConnections() { if (!connProc.running) connProc.running = true; }
    Process {
        id: connProc
        command: ["sh", "-c", "nmcli -t -f NAME,TYPE,DEVICE connection show 2>/dev/null"]
        stdout: StdioCollector {
            onStreamFinished: {
                var rows = [], lines = text.split("\n");
                for (var i = 0; i < lines.length; i++) {
                    if (!lines[i]) continue;
                    var f = root.splitNm(lines[i]);
                    if (f.length < 3) continue;
                    var type = f[1];
                    if (type !== "vpn" && type !== "802-3-ethernet") continue;
                    rows.push({ name: f[0], type: type, device: f[2] === "--" ? "" : f[2], active: f[2] !== "--" });
                }
                rows.sort(function (a,b) { return (b.active?1:0)-(a.active?1:0); });
                root.otherConnections = rows;
            }
        }
    }
    // ethernet is "on line" whenever an ethernet profile has a live device (cable plugged in)
    readonly property bool ethUp: otherConnections.some(function (r) { return r.type === "802-3-ethernet" && r.active; })
    function toggleConnection(c) {
        if (!c) return;
        var args = c.active ? ["nmcli", "connection", "down", "id", c.name] : ["nmcli", "connection", "up", "id", c.name];
        Quickshell.execDetached(args); connectionRefresh.restart();
    }
    Timer { id: connectionRefresh; interval: 1200; onTriggered: root.refreshConnections() }

    // bluetooth
    property bool btOn: false
    property int btConnected: 0
    function refreshBt() { if (!btProc.running) btProc.running = true; }
    Process {
        id: btProc
        command: ["sh", "-c", "bluetoothctl show 2>/dev/null | grep -i 'Powered:' | head -n1; bluetoothctl devices Connected 2>/dev/null | wc -l"]
        stdout: StdioCollector {
            onStreamFinished: {
                var l = text.split("\n");
                root.btOn = (l[0] || "").toLowerCase().indexOf("yes") >= 0;
                root.btConnected = parseInt(l[1]) || 0;
            }
        }
    }
    function setBtPower(enabled) {
        if (root.btOn === enabled) return;
        root.btOn = enabled;
        root.btError = "";
        root.logEvent("bluetooth", "power " + (enabled ? "on" : "off"));
        Quickshell.execDetached(["bluetoothctl", "power", enabled ? "on" : "off"]);
        if (!enabled) {
            stopBtScan();
        } else {
            btPowerAfter.restart();
        }
        settleTimer.restart();
    }
    function stopBtScan() {
        root.btDiscovering = false;
        btScanRepeat.stop();
        if (btScanRunProc.running) btScanRunProc.running = false;
    }
    Timer { id: btPowerAfter; interval: 1300; onTriggered: if (root.btOn) root.startBtScan() }
    function toggleBt() { root.setBtPower(!root.btOn); }

    // built-in Bluetooth settings manager (centered BluetoothSettingsWindow)
    property bool btSettingsOpen: false
    property string btError: ""
    property string btBusy: ""             // address of device being acted on
    property string btBusyAction: ""       // connect | disconnect | pair | remove
    property bool btDiscovering: false
    property bool btScanning: false
    property var btDevices: []             // [{ name, address, paired, connected, trusted, icon, battery }]
    function openBtSettings() {
        btError = "";
        btSettingsOpen = true;
        refreshBt();
        scanBt();
        startBtScan();
    }
    function closeBtSettings() {
        btSettingsOpen = false;
        btError = "";
        stopBtScan();
    }
    function btNameFor(address) {
        for (var i = 0; i < btDevices.length; i++)
            if (btDevices[i].address === address) return btDevices[i].name || address;
        return address;
    }
    function scanBt() {
        if (!root.btOn) { root.btDevices = []; return; }
        if (root.btScanning) return;
        root.btScanning = true;
        btScanProc.running = true;
    }
    function startBtScan() {
        if (!root.btOn) return;
        root.refreshBt();
        root.scanBt();
        if (!root.btDiscovering && !btScanRunProc.running) {
            root.btDiscovering = true;
            btScanRunProc.running = true;
            root.logEvent("bluetooth", "scan started");
        }
    }
    Process {
        id: btScanProc
        command: ["sh", "-c",
            "bluetoothctl devices 2>/dev/null | while read -r line; do\n"
            + "  line=${line#Device }\n"
            + "  addr=${line%% *}\n"
            + "  name=${line#* }\n"
            + "  info=$(bluetoothctl info \"$addr\" 2>/dev/null)\n"
            + "  paired=$(printf '%s\\n' \"$info\" | awk '$1 == \"Paired:\" { print $2; exit }')\n"
            + "  connected=$(printf '%s\\n' \"$info\" | awk '$1 == \"Connected:\" { print $2; exit }')\n"
            + "  trusted=$(printf '%s\\n' \"$info\" | awk '$1 == \"Trusted:\" { print $2; exit }')\n"
            + "  icon=$(printf '%s\\n' \"$info\" | sed -n 's/^[[:space:]]*Icon:[[:space:]]*//p' | head -n1)\n"
            + "  battery=$(printf '%s\\n' \"$info\" | awk '/^[[:space:]]*Battery Percentage:/ { print; exit }' | sed -n 's/.*(\\([0-9][0-9]*\\)).*/\\1/p')\n"
            + "  devname=$(printf '%s\\n' \"$info\" | sed -n 's/^[[:space:]]*Name:[[:space:]]*//p' | head -n1)\n"
            + "  alias=$(printf '%s\\n' \"$info\" | sed -n 's/^[[:space:]]*Alias:[[:space:]]*//p' | head -n1)\n"
            + "  if [ -n \"$devname\" ]; then name=\"$devname\"; elif [ -n \"$alias\" ]; then name=\"$alias\"; fi\n"
            + "  printf '%s\\037%s\\037%s\\037%s\\037%s\\037%s\\037%s\\n' \"$addr\" \"$name\" \"$paired\" \"$connected\" \"$trusted\" \"$icon\" \"$battery\"\n"
            + "done"
        ]
        stdout: StdioCollector {
            onStreamFinished: {
                var out = [];
                var lines = text.split("\n");
                for (var i = 0; i < lines.length; i++) {
                    var p = lines[i].split("\u001f");
                    if (p.length < 7 || p[0] === "") continue;
                    var nm = (p[1] || "").trim();
                    // BlueZ uses the dashed address as a placeholder when a device
                    // advertises no name; let the UI show a clear unknown-device row.
                    if (nm === "" || nm.toUpperCase() === p[0].replace(/:/g, "-").toUpperCase()
                        || nm.toUpperCase() === p[0].replace(/:/g, "").toUpperCase()) nm = "";
                    out.push({
                        address: p[0], name: nm, paired: p[2] === "yes", connected: p[3] === "yes",
                        trusted: p[4] === "yes", icon: p[5], battery: parseInt(p[6]) || 0
                    });
                }
                out.sort(function(a, b) {
                    if (a.connected !== b.connected) return a.connected ? -1 : 1;
                    if (a.paired !== b.paired) return a.paired ? -1 : 1;
                    var an = String(a.name || a.address).toLowerCase();
                    var bn = String(b.name || b.address).toLowerCase();
                    return an < bn ? -1 : (an > bn ? 1 : 0);
                });
                if (JSON.stringify(out) !== JSON.stringify(root.btDevices)) root.btDevices = out;
                root.btScanning = false;
            }
        }
        onExited: root.btScanning = false
    }
    Process {
        id: btScanRunProc
        command: ["bluetoothctl", "--timeout", "20", "scan", "on"]
        stdout: StdioCollector { }
        stderr: StdioCollector { id: btScanErr }
        onExited: {
            root.btDiscovering = false;
            var err = (btScanErr.text || "").trim();
            if (err !== "" && /error|failed|not ready/i.test(err)) {
                root.btError = root.btErr(err);
                root.logEvent("bluetooth", "scan failed: " + root.btError);
            } else {
                root.logEvent("bluetooth", "scan finished");
            }
            root.scanBt();
            root.refreshBt();
            // Keep discovering while the settings window stays open, so a device
            // switched to pairing mode a few seconds later still shows up. Pause
            // discovery while pair/connect/disconnect/forget is running.
            if (root.btSettingsOpen && root.btOn && root.btBusy === "") btScanRepeat.restart();
        }
    }
    Timer {
        id: btScanRepeat
        interval: 800
        onTriggered: if (root.btSettingsOpen && root.btOn && root.btBusy === "" && !btScanRunProc.running) root.startBtScan()
    }
    Timer {
        interval: 1500; repeat: true
        running: root.btDiscovering
        onTriggered: root.scanBt()
    }
    function btErr(t) {
        var clean = (t || "").replace(/\u001b\[[0-9;]*m/g, "");
        var lines = clean.trim().split("\n"), s = "";
        for (var i = 0; i < lines.length; i++) {
            var raw = lines[i].trim();
            if (raw === "") continue;
            if (/AlreadyExists|already exists/i.test(raw)) { s = raw; break; }
            if (/Failed to (?:pair|connect|disconnect|remove)|org\.bluez\.Error|Device .* not available|not found|not ready|authentication|rejected|blocked|Page Timeout|ConnectionAttemptFailed|No agent|timeout/i.test(raw)) { s = raw; break; }
        }
        if (s === "") return "";
        if (/AlreadyExists|already exists/i.test(s)) return "Already paired.";
        if (/DoesNotExist|not available|not found/i.test(s)) return "Device is no longer available.";
        if (/NotReady|not ready/i.test(s)) return "Bluetooth is off.";
        if (/InProgress|already in progress/i.test(s)) return "Another Bluetooth operation is still running.";
        if (/AuthenticationFailed|AuthenticationRejected|AuthenticationCanceled|authentication|No agent/i.test(s)) return "Pairing failed \u2014 make sure the device is in pairing mode.";
        if (/Failed to connect|ConnectionAttemptFailed|Page Timeout|timeout/i.test(s)) return "Couldn't connect \u2014 check the device is nearby and powered on.";
        s = s.replace(/^Failed to (?:connect|pair|disconnect|remove)[^:]*:\s*/i, "");
        return s;
    }
    function startBtAction(action, address) {
        if (address === "" || root.btBusy !== "") return;
        root.btError = "";
        root.btBusy = address;
        root.btBusyAction = action;
        // Pause discovery while an operation runs: pairing/connecting while the
        // adapter is scanning is slower and can time out on some controllers.
        root.stopBtScan();
        btActionProc.action = action;
        btActionProc.address = address;
        btActionProc.actionOut = "";
        btActionProc.actionErr = "";
        // bluetoothctl --timeout waits the full timeout even after success, so run
        // it in the background and stop as soon as the result line appears.
        var script = [
            'action="$1"; addr="$2"',
            'bt_run() {',
            '  mode="$1"; limit="$2"; shift 2',
            '  f="/tmp/macbar-bt-$$-$mode"',
            '  bluetoothctl --timeout "$limit" "$@" >"$f" 2>&1 &',
            '  p=$!',
            '  while kill -0 "$p" 2>/dev/null; do',
            '    case "$mode" in',
            '      pair) grep -qE "Pairing successful|Failed to pair|Device .* not available|No agent|AlreadyExists|org.bluez.Error" "$f" && break ;;',
            '      connect) grep -qE "Connection successful|Failed to connect|Device .* not available|Page Timeout|ConnectionAttemptFailed|org.bluez.Error" "$f" && break ;;',
            '      disconnect) grep -qE "Disconnection successful|Failed to disconnect|Device .* not available|Not Connected|org.bluez.Error" "$f" && break ;;',
            '      remove) grep -qE "Device has been removed|Failed to remove|Device .* not available|org.bluez.Error" "$f" && break ;;',
            '    esac',
            '    sleep 0.15',
            '  done',
            '  sleep 0.35',
            '  kill "$p" 2>/dev/null',
            '  wait "$p" 2>/dev/null',
            '  cat "$f"',
            '  rm -f "$f"',
            '}',
            'if [ "$action" = "pair" ]; then',
            '  bluetoothctl pairable on >/dev/null 2>&1',
            '  bt_run pair 45 --agent NoInputNoOutput pair "$addr"',
            '  if bluetoothctl info "$addr" 2>/dev/null | grep -q "^[[:space:]]*Paired: yes"; then',
            '    bluetoothctl trust "$addr" >/dev/null 2>&1',
            '    bt_run connect 20 connect "$addr"',
            '    bluetoothctl info "$addr" 2>/dev/null | grep -q "^[[:space:]]*Connected: yes" && exit 0',
            '    exit 2',
            '  fi',
            '  exit 1',
            'elif [ "$action" = "connect" ]; then',
            '  bt_run connect 25 connect "$addr"',
            '  bluetoothctl info "$addr" 2>/dev/null | grep -q "^[[:space:]]*Connected: yes" && exit 0',
            '  exit 1',
            'elif [ "$action" = "disconnect" ]; then',
            '  bt_run disconnect 15 disconnect "$addr"',
            '  bluetoothctl info "$addr" 2>/dev/null | grep -q "^[[:space:]]*Connected: no" && exit 0',
            '  exit 1',
            'else',
            '  bt_run remove 15 remove "$addr"',
            '  if bluetoothctl devices 2>/dev/null | grep -qi "$addr"; then exit 1; fi',
            '  exit 0',
            'fi'
        ].join("\n");
        btActionProc.command = ["sh", "-c", script, "bt-action", action, address];
        root.logEvent("bluetooth", action + " requested for \"" + root.btNameFor(address) + "\"");
        btActionProc.running = true;
    }
    function connectBt(address) { root.startBtAction("connect", address); }
    function disconnectBt(address) { root.startBtAction("disconnect", address); }
    function pairBt(address) { root.startBtAction("pair", address); }
    function forgetBt(address) { root.startBtAction("remove", address); }
    Process {
        id: btActionProc
        property string action: ""
        property string address: ""
        property string actionOut: ""
        property string actionErr: ""
        command: []
        stdout: StdioCollector { onStreamFinished: btActionProc.actionOut = text }
        stderr: StdioCollector { onStreamFinished: btActionProc.actionErr = text }
        onExited: (code, status) => {
            var label = root.btNameFor(btActionProc.address);
            var out = (btActionProc.actionOut || "") + "\n" + (btActionProc.actionErr || "");
            var act = btActionProc.action, addr = btActionProc.address;
            root.btBusy = "";
            root.btBusyAction = "";
            if (act === "pair" && code === 2) {
                root.btError = "Paired, but couldn't connect \u2014 click Connect to retry.";
                root.logEvent("bluetooth", "paired \"" + label + "\" but connect failed");
            } else if (code !== 0 || /(?:^|\n)\s*(?:Failed|Device .* not available|No device|Error|Authentication)/i.test(out)) {
                var msg = root.btErr(out);
                if (msg === "") {
                    if (act === "pair") msg = "Couldn't pair \u2014 make sure the device is in pairing mode.";
                    else if (act === "connect") msg = "Couldn't connect \u2014 check the device is nearby and powered on.";
                    else if (act === "disconnect") msg = "Couldn't disconnect the device.";
                    else msg = "Couldn't forget the device.";
                } else if (act === "pair" && /^Couldn't connect/.test(msg)) {
                    msg = "Couldn't pair \u2014 make sure the device is in pairing mode.";
                }
                root.btError = msg;
                root.logEvent("bluetooth", act + " failed for \"" + label + "\": " + msg);
            } else {
                root.logEvent("bluetooth", act + " succeeded for \"" + label + "\"");
            }
            btAfter.restart();
            root.scanBt();
            root.refreshBt();
            if (root.btSettingsOpen && root.btOn) btScanRepeat.restart();
        }
    }
    Timer { id: btAfter; interval: 1200; onTriggered: { root.scanBt(); root.refreshBt(); } }

    // ── power modes (auto-cpufreq): picked from the battery popover, applied via pkexec ──
    property string powerMode: "balanced"     // balanced = hand control back to the auto-cpufreq daemon (--force reset)
    property bool cpufreqBusy: false          // a mode change is running (pkexec can take a moment)
    property bool cfPopOpen: false
    readonly property var cpufreqModes: [
        { id: "performance", label: "Performance" },
        { id: "balanced", label: "Balanced" },
        { id: "powersave", label: "Power Save" }
    ]
    function setCpufreqMode(m) {
        if (root.cpufreqBusy || m === root.powerMode) return;
        root.cpufreqBusy = true;
        cfModeProc.targetMode = m;
        // balanced intentionally runs --force reset: the daemon then decides by power state,
        // exactly like auto-cpufreq's own "normal mode"
        cfModeProc.command = ["pkexec", "auto-cpufreq", "--force", m === "balanced" ? "reset" : m];
        cfModeProc.running = true;
    }
    Process {
        id: cfModeProc
        command: []
        property string targetMode: ""
        stdout: StdioCollector { }
        onExited: {
            root.cpufreqBusy = false;
            root.cpufreqProbe();                 // turbo may have been reset by the daemon
            if (exitCode === 0) root.powerMode = cfModeProc.targetMode;   // only adopt on success (pkexec declined = non-zero)
            else cpufreqTimerKick.restart();
        }
    }
    function setCpufreqTurbo(t) {
        cfTurboProc.command = ["pkexec", "auto-cpufreq", "--turbo", t ? "always" : "auto"];
        cfTurboProc.running = true;
    }
    Process {
        id: cfTurboProc
        command: []
        stdout: StdioCollector { }
        onExited: root.cpufreqProbe()
    }
    // live state: current governor + whether turbo boost is allowed right now
    property string cpuGov: ""
    property bool turbo: true
    function cpufreqProbe() { if (!cfProbe.running) cfProbe.running = true; }
    Process {
        id: cfProbe
        command: ["sh", "-c",
            "g=$(cat /sys/devices/system/cpu/cpu0/cpufreq/scaling_governor 2>/dev/null); "
            + "b=$(cat /sys/devices/system/cpu/cpufreq/boost 2>/dev/null); "
            + "t=$(cat /sys/devices/system/cpu/intel_pstate/no_turbo 2>/dev/null); "
            + "[ -z \"$b\" ] && [ -n \"$t\" ] && b=$((1 - (t + 0))); "
            + "echo ${g:-?} ${b:-?}"
        ]
        stdout: StdioCollector {
            onStreamFinished: {
                var p = text.trim().split(/\s+/);
                root.cpuGov = p[0] === "?" ? "" : p[0];
                if (p[1] !== undefined && p[1] !== "?") root.turbo = (p[1] === "1");
            }
        }
    }
    Timer { id: cfProbeTimer; interval: 5000; repeat: true; running: root.cfPopOpen; onTriggered: root.cpufreqProbe() }
    Timer { id: cpufreqTimerKick; interval: 1500; onTriggered: root.cpufreqProbe() }
    readonly property bool airplane: !wifiOn && !btOn
    function toggleAirplane() {
        sh(airplane ? "rfkill unblock all" : "rfkill block all");
        wifiOn = airplane; btOn = airplane;
        settleTimer.restart();
    }
    Timer { id: settleTimer; interval: 900; onTriggered: { root.refreshWifi(); root.refreshBt(); } }
    Timer { interval: 6000; repeat: true; running: true; triggeredOnStart: true; onTriggered: { root.refreshWifi(); root.refreshBt(); root.refreshConnections(); } }

    // brightness
    property real brightness: 0.5
    function refreshBrightness() { if (!brightProc.running) brightProc.running = true; }
    Process {
        id: brightProc
        command: ["sh", "-c", "brightnessctl -m 2>/dev/null | head -n1"]
        stdout: StdioCollector {
            onStreamFinished: {
                var f = text.trim().split(",");
                if (f.length >= 4) { var p = parseInt(f[3]); if (!isNaN(p)) root.brightness = p / 100; }
            }
        }
    }
    Timer {
        id: brightApply
        interval: 40
        onTriggered: Quickshell.execDetached(["brightnessctl", "-q", "set", Math.max(1, Math.round(root.brightness * 100)) + "%"])
    }
    function setBrightness(v) { osdQuiet("brightness", 1800); brightness = Math.max(0.01, Math.min(1, v)); brightApply.restart(); }
    // fn-key step: show the OSD immediately with the predicted value (keys step 5%)
    // instead of waiting for the brightnessctl -m refresh round-trip (~100ms of dead
    // time). The refresh lands right after and onBrightnessChanged updates the OSD
    // in place with the exact value.
    function brightnessStep(dir) {
        showOsd("brightness", Math.max(0.01, Math.min(1, brightness + dir * 0.05)));
        refreshBrightness();
    }
    onBrightnessChanged: showOsd("brightness", brightness)
    // ═════════════ KEYBOARD LAYOUT ═════════════
    // Hyprland announces every change with an `activelayout` event, so the label updates immediately (no polling).
    // `hyprctl devices` is only read at start-up and after a config reload, to learn which layouts are configured.
    readonly property var kbNames: ({
        us: "English (US)", gb: "English (UK)", ca: "Canadian", au: "English (Australian)", ie: "Irish", in: "Indian",
        ru: "Russian", ua: "Ukrainian", by: "Belarusian", bg: "Bulgarian", rs: "Serbian", hr: "Croatian", si: "Slovenian", mk: "Macedonian",
        de: "German", at: "German (Austria)", ch: "Swiss", fr: "French", be: "Belgian", es: "Spanish", latam: "Spanish (Latin American)",
        it: "Italian", pt: "Portuguese", br: "Portuguese (Brazil)", nl: "Dutch", se: "Swedish", no: "Norwegian", dk: "Danish", fi: "Finnish",
        is: "Icelandic", pl: "Polish", cz: "Czech", sk: "Slovak", hu: "Hungarian", ro: "Romanian", gr: "Greek", tr: "Turkish",
        il: "Hebrew", ara: "Arabic", ir: "Persian", pk: "Urdu", bd: "Bangla", th: "Thai", vn: "Vietnamese", jp: "Japanese", kr: "Korean",
        cn: "Chinese", tw: "Taiwanese", mn: "Mongolian", ge: "Georgian", am: "Armenian", kz: "Kazakh", ee: "Estonian", lv: "Latvian", lt: "Lithuanian"
    })
    function refreshKeyboardLayout() { if (!kbdProc.running) kbdProc.running = true; }
    Process {
        id: kbdProc
        command: ["hyprctl", "-j", "devices"]
        stdout: StdioCollector {
            onStreamFinished: {
                try {
                    var d = JSON.parse(text), ks = d.keyboards || [], k = null, i;
                    for (i = 0; i < ks.length; i++) if (ks[i].main) { k = ks[i]; break; }
                    if (!k && ks.length) k = ks[0];
                    if (!k) return;
                    var codes = String(k.layout || "").split(",");
                    var list = [];
                    for (i = 0; i < codes.length; i++) {
                        var c = codes[i].trim();
                        if (c !== "") list.push({ code: c, name: root.kbNames[c] || c.toUpperCase() });
                    }
                    root.kbMain = k.name || "";
                    root.kbLayouts = list;
                    root.kbSetActive(k.active_keymap || "", k.active_layout_index);
                } catch (err) { }
            }
        }
    }
    function kbSetActive(name, idx) {
        var L = kbLayouts, found = -1, i;
        var n = String(name || "").toLowerCase();
        if (idx !== undefined && idx !== null && idx >= 0 && idx < L.length) found = idx;
        for (i = 0; found < 0 && i < L.length; i++) if (L[i].name.toLowerCase() === n) found = i;
        for (i = 0; found < 0 && i < L.length; i++) if (n !== "" && n.indexOf(L[i].name.toLowerCase().split(" ")[0]) === 0) found = i;
        if (found >= 0) {
            kbIndex = found;
            keyboardLayout = L[found].code.substring(0, 2).toUpperCase();
        } else if (n !== "") {
            keyboardLayout = String(name).replace(/[^A-Za-z]/g, "").substring(0, 2).toUpperCase() || "??";
        }
    }
    function switchKeyboardLayout(i) {
        var n = kbLayouts.length;
        if (n < 2) return;
        i = ((i % n) + n) % n;
        kbIndex = i; keyboardLayout = kbLayouts[i].code.substring(0, 2).toUpperCase();    // show it right away, the event confirms it
        Quickshell.execDetached(["hyprctl", "switchxkblayout", "all", String(i)]);
    }
    function cycleKeyboardLayout(step) { switchKeyboardLayout(kbIndex + (step === undefined ? 1 : step)); }
    Connections {
        target: Hyprland
        function onRawEvent(event) {
            if (event.name === "activelayout") {
                var d = String(event.data), c = d.indexOf(",");
                if (c < 0) return;
                if (root.kbMain !== "" && d.substring(0, c) !== root.kbMain) return;
                root.kbSetActive(d.substring(c + 1), undefined);
            } else if (event.name === "configreloaded") root.refreshKeyboardLayout();
            else if (/^(workspace|focusedmon|activespecial|moveworkspace)/.test(event.name)) root.glassRefreshRev++;
        }
    }

    // ═════════════ PRIVACY INDICATORS ═════════════
    // Computed from the live PipeWire graph plus direct /dev/video* opens: a link only counts while it is
    // Active, so the dots appear the moment an app starts using the microphone / a camera / a screen-share
    // and vanish as soon as it stops. No polling of the PipeWire graph itself; direct camera opens are
    // watched in /proc because apps that bypass PipeWire (cheese/ffplay/OBS/v4l2 apps) never create a link.
    PwObjectTracker { objects: Pipewire.linkGroups.values }
    property var directCamList: []           // [{pid, app}] for apps holding /dev/video* directly (bypassing PipeWire)

    function nodeMediaClass(n) { return String(((n && n.properties) || {})["media.class"] || ""); }
    function isVideoNode(n) {
        if (!n) return false;
        return ((n.type || 0) & PwNodeType.Video) !== 0 || nodeMediaClass(n).indexOf("Video") >= 0;
    }
    function isCameraSource(n) {
        if (!n) return false;
        var sp = (n && n.properties) || {};
        var nm = String(sp["node.name"] || (n && n.name) || "");
        return sp["device.api"] !== undefined || String(sp["media.role"] || "") === "Camera"
            || nm.indexOf("v4l2") === 0 || nm.indexOf("libcamera") === 0
            || String(sp["object.path"] || "").indexOf("v4l2:") === 0;
    }
    function privacyAppLabel(n) {
        var p = (n && n.properties) || {};
        return String(p["application.name"] || p["application.process.binary"] || p["node.description"]
            || (n && n.description) || p["node.name"] || (n && n.name) || "An app")
            .replace(/\s+(input|output)$/i, "");
    }
    function computePrivacyRaw() {
        var mic = [], cam = [], share = [], streams = [], L = Pipewire.linkGroups.values || [];
        function add(list, name) { if (list.indexOf(name) < 0) list.push(name); }
        for (var i = 0; i < L.length; i++) {
            var g = L[i];
            if (!g || g.state !== PwLinkState.Active) continue;
            var s = g.source, t = g.target;
            if (!s || !t) continue;
            var tp = t.properties || {}, sp = s.properties || {};
            var who = privacyAppLabel(t);
            var pidVal = parseInt(tp["application.process.id"], 10);
            var stream = { app: who, kind: "", nodeId: t.id, pid: isNaN(pidVal) ? 0 : pidVal, direct: false };
            if ((t.type & PwNodeType.AudioInStream) === PwNodeType.AudioInStream) {
                // an app is recording from a real source (a monitor of a sink is "listening to the computer", not a microphone)
                if ((s.type & PwNodeType.Sink) !== 0) continue;
                if (String(tp["media.name"]).toLowerCase() === "peak detect" || String(tp["application.id"]).indexOf("pavucontrol") >= 0) continue;
                add(mic, who);
                stream.kind = "mic";
                streams.push(stream);
            } else if (isVideoNode(s) && isVideoNode(t)) {
                // Quickshell reports PwNode type 0 for application video streams ("Stream/Input/Video"), so use
                // media.class there too. A v4l2/libcamera/role=Camera source is the camera; anything else playing
                // video into an app stream is screen sharing / recording.
                var isCam = isCameraSource(s);
                add(isCam ? cam : share, who);
                stream.kind = isCam ? "cam" : "share";
                streams.push(stream);
            }
        }
        var dc = root.directCamList || [];
        for (var k = 0; k < dc.length; k++) {
            var d = dc[k];
            var dpid = parseInt(d.pid, 10);
            if (!(dpid > 0)) continue;
            var dapp = String(d.app || "An app");
            add(cam, dapp);
            streams.push({ app: dapp, kind: "cam", nodeId: 0, pid: dpid, direct: true });
        }
        return { mic: mic, cam: cam, share: share, streams: streams };
    }
    readonly property var privacyRaw: computePrivacyRaw()
    readonly property var privacyRawStreams: privacyRaw.streams || []
    onPrivacyRawChanged: {
        root.refreshPrivacy();
        if (root.privacyBlocked && root.privacyBlocked.length > 0) root.enforcePrivacyBlocks();
    }
    onPrivacyBlockedChanged: root.refreshPrivacy()
    // What the UI shows: active streams minus anything the user revoked. Blocked apps that keep retrying
    // (browsers/Electron recreate their stream right after a node is destroyed) stay invisible here while
    // enforcePrivacyBlocks tears them down, so rows and the status dot never flicker. The value is only
    // replaced when its visible contents actually change, not on every blocked stream retry.
    property var privacy: ({ mic: [], cam: [], share: [], streams: [] })
    property string _privacySig: ""
    function refreshPrivacy() {
        var ss = root.privacyRawStreams || (root.privacyRaw && root.privacyRaw.streams) || [], bs = root.privacyBlocked || [];
        var mic = [], cam = [], share = [], streams = [];
        function add(list, name) { if (name && list.indexOf(name) < 0) list.push(name); }
        for (var i = 0; i < ss.length; i++) {
            var st = ss[i];
            if (!st) continue;
            var k = privacyKey(st.kind, st.app), blocked = false;
            for (var j = 0; j < bs.length; j++) if (bs[j] && bs[j].key === k) { blocked = true; break; }
            if (blocked) continue;
            if (st.kind === "mic") add(mic, st.app);
            else if (st.kind === "cam") add(cam, st.app);
            else if (st.kind === "share") add(share, st.app);
            streams.push(st);
        }
        var sig = JSON.stringify([mic, cam, share, streams.map(function (s) {
            return [s.kind, s.app, s.nodeId, s.pid, !!s.direct];
        })]);
        if (sig === root._privacySig) return;
        root._privacySig = sig;
        var now = Date.now(), oldSince = root.privacySince || {}, since = {};
        for (var si = 0; si < streams.length; si++) {
            var sk = privacyKey(streams[si].kind, streams[si].app);
            since[sk] = oldSince[sk] || now;
        }
        root.privacySince = since;
        root.privacy = { mic: mic, cam: cam, share: share, streams: streams };
    }
    readonly property bool privacyAny: privacy.mic.length > 0 || privacy.cam.length > 0 || privacy.share.length > 0 || recording
    readonly property bool privacyCamMic: privacy.mic.length > 0 || privacy.cam.length > 0
    readonly property var privacyStreams: privacy.streams || []

    // Direct /dev/video* watcher: prints one JSON line whenever the set of processes holding a video device changes.
    Process {
        id: v4l2Watch
        running: root.barEnabled && root.barWidgetEnabled("privacy")
        command: ["python3", "-u", "-c", [
            "import os, glob, json, time",
            "skip = {'pipewire', 'wireplumber', 'pipewire-media-session', 'pipewire-pulse'}",
            "last = None",
            "while True:",
            "    found = []",
            "    seen = set()",
            "    for p in glob.glob('/proc/[0-9]*/fd/*'):",
            "        try:",
            "            t = os.readlink(p)",
            "        except OSError:",
            "            continue",
            "        if not t.startswith('/dev/video'):",
            "            continue",
            "        pid = p.split('/')[2]",
            "        if pid in seen:",
            "            continue",
            "        try:",
            "            comm = open('/proc/%s/comm' % pid).read().strip()",
            "        except Exception:",
            "            continue",
            "        exe = ''",
            "        try:",
            "            exe = os.path.basename(os.readlink('/proc/%s/exe' % pid))",
            "        except Exception:",
            "            pass",
            "        low = [comm.lower(), exe.lower()]",
            "        if any(x in skip or x.startswith('xdg-desktop-portal') for x in low if x):",
            "            continue",
            "        seen.add(pid)",
            "        name = comm or exe or 'An app'",
            "        found.append({'pid': int(pid), 'app': name})",
            "    found.sort(key=lambda x: x['pid'])",
            "    if found != last:",
            "        last = found",
            "        print(json.dumps(found), flush=True)",
            "    time.sleep(0.7)",
        ].join("\n")]
        stdout: SplitParser {
            onRead: data => {
                try {
                    var a = JSON.parse(data);
                    if (a instanceof Array) root.directCamList = a;
                } catch (err) { }
            }
        }
        onRunningChanged: if (!running) root.directCamList = []
    }

    // blocked/revoked app+capability keys, persisted in settings.json (e.g. {key, app, kind})
    property var privacyBlocked: []
    property var privacyKillAt: ({})
    property var privacyKillCount: ({})
    readonly property bool privacyIndicatorVisible: privacyCamMic || recording || privacyBlocked.length > 0
    function privacyKey(kind, app) { return String(kind) + "|" + String(app || "").trim().toLowerCase(); }
    function privacyBlockedEntry(kind, app) {
        var k = privacyKey(kind, app), bs = privacyBlocked;
        for (var i = 0; i < bs.length; i++) if (bs[i] && bs[i].key === k) return bs[i];
        return null;
    }
    function privacyBlockedApps(kind) {
        var out = [], bs = privacyBlocked || [];
        for (var i = 0; i < bs.length; i++) {
            var e = bs[i];
            if (!e || e.kind !== kind) continue;
            var app = String(e.app || "An app");
            if (out.indexOf(app) < 0) out.push(app);
        }
        return out;
    }
    function privacyKindLabel(kind) { return kind === "mic" ? "Microphone" : (kind === "cam" ? "Camera" : "Screen Sharing"); }
    function privacyDestroyNodes(ids) {
        for (var i = 0; i < ids.length; i++) {
            var id = parseInt(ids[i], 10);
            if (!(id > 0)) continue;
            var now = Date.now();
            if (root.privacyKillAt[id] && now - root.privacyKillAt[id] < 700) continue;
            if ((root.privacyKillCount[id] || 0) >= 4) continue;      // never loop forever on an unkillable node
            root.privacyKillAt[id] = now;
            root.privacyKillCount[id] = (root.privacyKillCount[id] || 0) + 1;
            Quickshell.execDetached(["sh", "-c", "(pw-cli destroy " + id + " 2>/dev/null || /usr/sbin/pw-cli destroy " + id + " 2>/dev/null) || true"]);
        }
    }
    // Direct /dev/video* has no PipeWire link to sever: ask the process to exit (SIGTERM), then SIGKILL if it
    // ignores that while still holding the camera. Throttled so a blocked app cannot spin the shell.
    function privacyStopPids(pids) {
        for (var i = 0; i < pids.length; i++) {
            var pid = parseInt(pids[i], 10);
            if (!(pid > 0)) continue;
            var key = "p:" + pid;
            var now = Date.now();
            if (root.privacyKillAt[key] && now - root.privacyKillAt[key] < 2800) continue;
            var n = root.privacyKillCount[key] || 0;
            if (n >= 3) continue;
            root.privacyKillAt[key] = now;
            root.privacyKillCount[key] = n + 1;
            Quickshell.execDetached(["kill", n === 0 ? "-TERM" : "-KILL", String(pid)]);
        }
    }
    function enforcePrivacyBlocks() {
        var bs = root.privacyBlocked || [], ss = root.privacyRawStreams || [], ids = [], pids = [];
        if (!bs || bs.length === 0) return;
        for (var i = 0; i < ss.length; i++) {
            var st = ss[i], k = privacyKey(st.kind, st.app), blocked = false;
            for (var j = 0; j < bs.length; j++) {
                if (bs[j] && bs[j].key === k) { blocked = true; break; }
            }
            if (!blocked) continue;
            if (st.direct && st.pid > 0) pids.push(st.pid);
            else if (st.nodeId) ids.push(st.nodeId);
        }
        if (ids.length > 0) privacyDestroyNodes(ids);
        if (pids.length > 0) privacyStopPids(pids);
    }
    function privacyRevoke(kind, app, nodeIds) {
        if (!privacyBlockedEntry(kind, app))
            privacyBlocked = privacyBlocked.concat([{ key: privacyKey(kind, app), app: String(app), kind: String(kind) }]);
        var ids = [], pids = [], ss = root.privacyRawStreams || [];
        function pushUnique(list, v) { if (v && list.indexOf(v) < 0) list.push(v); }
        for (var j = 0; j < (nodeIds || []).length; j++) pushUnique(ids, parseInt(nodeIds[j], 10));
        for (var i = 0; i < ss.length; i++) {
            if (ss[i].kind !== kind || ss[i].app !== app) continue;
            if (ss[i].direct && ss[i].pid > 0) pushUnique(pids, ss[i].pid);
            else if (ss[i].nodeId) pushUnique(ids, ss[i].nodeId);
        }
        if (ids.length > 0) privacyDestroyNodes(ids);
        if (pids.length > 0) privacyStopPids(pids);
    }
    function privacyRevokeAll(kind) {
        var ss = root.privacyRawStreams || [], ids = [], pids = [];
        var next = privacyBlocked.slice(), seen = {};
        function pushUnique(list, v) { if (v && list.indexOf(v) < 0) list.push(v); }
        for (var b = 0; b < next.length; b++) if (next[b] && next[b].key) seen[next[b].key] = true;
        for (var i = 0; i < ss.length; i++) {
            var st = ss[i];
            if (!st || st.kind !== kind) continue;
            var k = privacyKey(kind, st.app);
            if (!seen[k]) {
                seen[k] = true;
                next.push({ key: k, app: String(st.app), kind: String(kind) });
            }
            if (st.direct && st.pid > 0) pushUnique(pids, st.pid);
            else if (st.nodeId) pushUnique(ids, st.nodeId);
        }
        if (next.length !== privacyBlocked.length) privacyBlocked = next;
        if (ids.length > 0) privacyDestroyNodes(ids);
        if (pids.length > 0) privacyStopPids(pids);
    }
    function privacyAllow(key) {
        var bs = privacyBlocked || [], next = bs.filter(function (e) { return e && e.key !== key; });
        if (next.length === bs.length) return;
        privacyBlocked = next;
        privacyKillCount = ({});
        privacyKillAt = ({});
    }
    function privacyAllowKind(kind) {
        var bs = privacyBlocked || [], next = bs.filter(function (e) { return e && e.kind !== kind; });
        if (next.length === bs.length) return;
        privacyBlocked = next;
        privacyKillCount = ({});
        privacyKillAt = ({});
    }
    function privacyAllowAll() {
        if (privacyBlocked.length === 0) return;
        privacyBlocked = [];
        privacyKillCount = ({});
        privacyKillAt = ({});
    }
    // when each visible stream started, so the privacy popover can show how long an app has held the device
    property var privacySince: ({})
    property real privacyNow: Date.now()
    Timer { interval: 1000; repeat: true; running: root.privacyCamMic; onTriggered: root.privacyNow = Date.now() }
    function fmtPrivacyElapsed(ms) {
        if (!(ms > 0)) return "";
        var s = Math.floor(ms / 1000), h = Math.floor(s / 3600), m = Math.floor((s % 3600) / 60), sec = s % 60;
        return h > 0 ? (h + ":" + String(m).padStart(2, "0") + ":" + String(sec).padStart(2, "0"))
                     : (m + ":" + String(sec).padStart(2, "0"));
    }
    function privacyElapsed(key) {
        var t = root.privacySince ? root.privacySince[key] : 0;
        if (!t) return "";
        return fmtPrivacyElapsed(root.privacyNow - t);
    }
    Timer {
        id: privacyEnforceTimer
        interval: 650
        repeat: true
        // stay armed for as long as anything is blocked: restarting the timer on every retry would let a
        // fast-reconnecting app keep resetting it before it could tear the new stream down
        running: root.privacyBlocked.length > 0
        onTriggered: root.enforcePrivacyBlocks()
    }
    // one row per app + capability while it is actively using the mic / camera
    readonly property var privacyEntries: {
        var out = [], byKey = {}, ss = privacyStreams;
        for (var i = 0; i < ss.length; i++) {
            var st = ss[i];
            if (st.kind !== "mic" && st.kind !== "cam") continue;
            var key = privacyKey(st.kind, st.app);
            var e = byKey[key];
            if (!e) {
                e = {
                    key: key, kind: st.kind, app: st.app, pid: st.pid,
                    glyph: st.kind === "mic" ? "mic" : "camera",
                    color: st.kind === "mic" ? "#FF9F0A" : "#30D158",
                    label: privacyKindLabel(st.kind),
                    direct: !!st.direct,
                    nodeIds: []
                };
                byKey[key] = e;
                out.push(e);
            }
            if (st.nodeId) e.nodeIds.push(st.nodeId);
            if (st.pid) e.pid = st.pid;
            if (st.direct) e.direct = true;
        }
        return out;
    }
    readonly property var privacyDots: {
        var a = [];
        if (privacy.share.length > 0 || recording) a.push("#BF5AF2");
        return a;
    }
    readonly property var privacyRows: {
        var a = [];
        var bm = privacyBlockedApps("mic"), bc = privacyBlockedApps("cam");
        if (privacy.mic.length > 0)
            a.push({ k: "mic", glyph: "mic", flag: false, c: "#FF9F0A", title: "Microphone", sub: privacy.mic.join(", "), revoked: false });
        else if (bm.length > 0)
            a.push({ k: "mic", glyph: "mic", flag: true, c: "#FF9F0A", title: "Microphone", sub: "Revoked \u00b7 " + bm.join(", "), revoked: true });
        if (privacy.cam.length > 0)
            a.push({ k: "cam", glyph: "camera", flag: false, c: "#30D158", title: "Camera", sub: privacy.cam.join(", "), revoked: false });
        else if (bc.length > 0)
            a.push({ k: "cam", glyph: "camera", flag: true, c: "#30D158", title: "Camera", sub: "Revoked \u00b7 " + bc.join(", "), revoked: true });
        if (privacy.share.length > 0) a.push({ k: "share", glyph: "monitor", flag: false, c: "#BF5AF2", title: "Screen Sharing", sub: privacy.share.join(", "), revoked: false });
        if (recording) a.push({ k: "rec", glyph: "monitor", flag: false, c: "#BF5AF2", title: "Screen Recording", sub: "Recording " + recTime(), revoked: false });
        return a;
    }
    // ── screen recording ──
    // A recorder and the glass's screencopy all pull frames from Hyprland; together they made it cut our Wayland connection
    // ("invalid object NN") and the shell died. So the glass capture pauses while recording (hub.captureQuiet), the recorder
    // starts only after it has settled, and it can never outlive the shell: before, every crash left a wf-recorder behind
    // that kept recording (that is where the extra wf-recorder processes came from).
    property bool recRun: false                 // wf-recorder is allowed to run (it follows `recording` after a short delay)
    property real recGuardUntil: 0
    Timer { id: recStartDelay; interval: 900; onTriggered: if (root.recording) root.recRun = true }
    Process {
        id: recordProc
        command: ["sh", "-c", [
            'f="$1"; pf="${XDG_RUNTIME_DIR:-/tmp}/macbar-recorder.pid"',
            'mkdir -p "$(dirname "$f")"',
            '# a recorder left behind by an earlier crash would record forever: finish it first',
            'if [ -f "$pf" ]; then op=$(cat "$pf" 2>/dev/null); if [ -n "$op" ] && [ "$(cat /proc/$op/comm 2>/dev/null)" = wf-recorder ]; then kill -INT "$op" 2>/dev/null; sleep 0.6; fi; fi',
            'echo $$ > "$pf"',
            'set -- -f "$f" -p preset=veryfast -p crf=20',
            '# wf-recorder records at the monitor refresh rate (144 fps on a 144 Hz screen): cap it at 60',
            'if wf-recorder --help 2>&1 | grep -q -- "--framerate"; then set -- "$@" -r 60; fi',
            '# --pdeathsig: if the shell dies, the recorder is told to finish (and close the file) instead of running on',
            'if command -v setpriv >/dev/null 2>&1; then exec setpriv --pdeathsig INT wf-recorder "$@"; fi',
            'exec wf-recorder "$@"'
        ].join("\n"), "sh", root.recordFile]
        running: root.recRun
        onExited: (code, status) => {
            root.recRun = false;
            if (root.recording) root.recording = false;
            Quickshell.execDetached(["sh", "-c", "rm -f \"${XDG_RUNTIME_DIR:-/tmp}/macbar-recorder.pid\"; if [ -s \"$1\" ]; then notify-send -a macbar 'Screen Recording Saved' \"$1\"; "
                + "else notify-send -a macbar 'Screen Recording Failed' 'Is wf-recorder installed?'; fi", "sh", root.recordFile]);
        }
    }
    function toggleRecording() {
        if (Date.now() < recGuardUntil) return;          // a double click must not start two recorders
        recGuardUntil = Date.now() + 1500;
        if (!recording) {
            recordFile = Quickshell.env("HOME") + "/Pictures/Screenrecordings/Screen-Recording-" + Qt.formatDateTime(new Date(), "yyyyMMdd-HHmmss") + ".mp4";
            recSecs = 0;
            recording = true;                            // the glass captures go quiet right away ...
            recStartDelay.restart();                     // ... and the recorder follows once they have
        } else {
            recStartDelay.stop();
            recording = false;
            if (recRun) {
                // ask the recorder to finish (SIGINT: it writes the end of the file); recRun goes false when it has exited
                Quickshell.execDetached(["sh", "-c", "kill -INT \"$(cat \"${XDG_RUNTIME_DIR:-/tmp}/macbar-recorder.pid\" 2>/dev/null)\" 2>/dev/null || pkill -INT -x wf-recorder"]);
                recKill.restart();
            }
        }
    }
    Timer { id: recKill; interval: 10000; onTriggered: root.recRun = false }      // it did not finish by itself: stop the process
    Timer { interval: 1000; repeat: true; running: root.recRun; onTriggered: root.recSecs++ }
    // recorders orphaned by an earlier crash of this shell (their parent is gone) would keep recording: finish them once at start-up
    Process {
        running: true
        command: ["sh", "-c", "for p in $(pgrep -x wf-recorder); do pp=$(ps -o ppid= -p \"$p\" | tr -d ' '); c=$(cat /proc/$pp/comm 2>/dev/null); case \"$c\" in systemd|init) kill -INT \"$p\";; esac; done; exit 0"]
    }
    function recTime() {
        var m = Math.floor(recSecs / 60), r = recSecs % 60;
        return m + ":" + (r < 10 ? "0" : "") + r;
    }
    function pickColor() {
        sh("if command -v hyprpicker >/dev/null 2>&1; then c=$(hyprpicker -a) && [ -n \"$c\" ] && notify-send -a macbar 'Color copied' \"$c\"; "
            + "else notify-send -a macbar 'Color picker not available'; fi");
    }
    Process {
        id: fileSearchProc
        command: ["sh", "-c", "find \"$HOME\" -type f -iname \"*$1*\" -not -path '*/.cache/*' -not -path '*/.local/share/Trash/*' 2>/dev/null | head -n 8", "sh", root.fileQuery]
        stdout: StdioCollector { onStreamFinished: {
            var a=text.trim().split("\n").filter(function(x){return x!=="";});
            if (root.fileSearchFor === root.fileQuery) { root.fileHits=a; root.fileSearchPending=false; }
            else fileDebounce.restart();
        } }
        onExited: if (root.fileSearchFor !== root.fileQuery) fileDebounce.restart()
    }
    Timer { id: fileDebounce; interval: 260; onTriggered: {
        if (root.fileQuery.length > 0 && !fileSearchProc.running) { root.fileSearchFor=root.fileQuery; root.fileSearchPending=true; fileSearchProc.running=true; }
    } }
    function updateFileSearch(q) { fileQuery=q; fileHits=[]; fileSearchPending=true; fileDebounce.restart(); }

    // focus / night shift / keep awake
    property bool dnd: false
    function toggleDnd() {
        dnd = !dnd;
        if (dnd) sh("dunstctl set-paused true 2>/dev/null || makoctl mode -a do-not-disturb 2>/dev/null || swaync-client -dn 2>/dev/null");
        else sh("dunstctl set-paused false 2>/dev/null || makoctl mode -r do-not-disturb 2>/dev/null || swaync-client -df 2>/dev/null");
    }
    property bool nightOn: false
    Process { id: nightProc; command: ["hyprsunset", "-t", String(root.nightTemp)]; running: root.nightOn }
    property bool keepAwake: false
    Process {
        id: awakeProc
        command: ["systemd-inhibit", "--what=idle:sleep", "--who=macbar", "--why=Keep Awake", "sleep", "infinity"]
        running: root.keepAwake
    }

    // ═════════════ MENUS ═════════════
    function mi(label, shortcut, run) { return { kind: "item", label: label, shortcut: shortcut || "", run: run }; }
    function mc(label, run) { return { kind: "item", label: label, shortcut: "", run: run, confirm: true }; }
    function msep() { return { kind: "sep" }; }
    // Hyprland 0.55+ is configured and driven in Lua: `hyprctl dispatch` takes a Lua expression (the old "killactive" style strings fail).
    function hlx(expr) { Quickshell.execDetached(["hyprctl", "dispatch", expr]); }
    function disp(expr) { return function () { root.hlx(expr); }; }
    // Menu shortcuts are sent to the focused window with Hyprland's sendshortcut (no extra tool needed).
    // The click that opened the menu may leave the bar's layer-surface with keyboard focus for a
    // moment, so we pass the window that was focused when the menu opened ("activeWin", refreshed
    // by openPop) as sendshortcut's window target — the shortcut then lands on the right window
    // regardless of who holds focus at click time.
    // If some app ignores them, set this to true to type them with wtype instead.
    readonly property bool keysViaWtype: false
    function keys(mods, k) {
        return function () {
            var aw = root.activeWin;
            var wsel = (aw && aw.address) ? ', window = "address:' + aw.address + '"' : "";
            if (root.keysViaWtype) {
                var a = ["wtype"], i;
                for (i = 0; i < mods.length; i++) a.push("-M", mods[i]);
                a.push("-k", k);
                for (i = mods.length - 1; i >= 0; i--) a.push("-m", mods[i]);
                Quickshell.execDetached(a);
            } else {
                var m = mods.map(function (x) { return x.toUpperCase(); }).join(" + ");
                root.hlx('hl.dsp.send_shortcut({ mods = "' + m + '", key = "' + k + '"' + wsel + ' })');
            }
        };
    }
    // Edit → Find…: the menu cannot draw another application's find bar, so ask the application
    // to open its own (Ctrl+F) and type the query into it with wtype. The shortcut is sent from
    // the shell's process after the layer surface has released the keyboard: Hyprland's
    // send_shortcut can be swallowed by some apps while an exclusive layer still holds focus.
    function openFind() {
        var aw = root.activeWin;
        root.findWinAddr = (aw && aw.address) ? aw.address : "";
        root.findQuery = "";
        root.findPending = "";
        root.findOpen = true;
    }
    function cancelFind() {
        root.findOpen = false;
        root.findQuery = "";
        root.findPending = "";
    }
    function submitFind() {
        var q = root.findQuery;
        root.findOpen = false;
        root.findPending = q;
        findSendTimer.restart();
    }
    Timer {
        id: findSendTimer
        interval: 200
        onTriggered: {
            var q = root.findPending;
            var addr = root.findWinAddr;
            root.findPending = "";
            // wtype types into the focused window, so put focus back on the window that was
            // frontmost when Edit was opened before sending the shortcut. The short sleep in
            // the shell command gives Hyprland time to apply the focus change.
            if (addr !== "") Quickshell.execDetached(["hyprctl", "eval",
                'hl.dispatch(hl.dsp.focus({ window = "address:' + addr + '" }))']);
            var cmd = 'sleep 0.15; wtype -M ctrl -k f -m ctrl';
            if (q !== "") cmd += '; sleep 0.28; wtype -- "$1"';
            Quickshell.execDetached(["sh", "-c", cmd, "sh", q]);
        }
    }
    function mchk(label, shortcut, checked, run) { return { kind: "item", label: label, shortcut: shortcut || "", run: run, checked: checked === true }; }
    function dis(item, off) { if (off) item.disabled = true; return item; }

    // what kind of app is focused, so the menus can offer the right shortcuts
    function appKind(id) {
        var c = (id || "").toLowerCase();
        function any(list) { for (var i = 0; i < list.length; i++) if (c.indexOf(list[i]) >= 0) return true; return false; }
        if (any(["kitty", "alacritty", "foot", "wezterm", "ghostty", "konsole", "terminal", "xterm", "urxvt", "terminator", "tilix", "ptyxis"])) return "terminal";
        if (c === "zen" || any(["firefox", "chromium", "chrome", "brave", "zen-browser", "zen_browser", "vivaldi", "librewolf", "floorp", "waterfox", "opera", "epiphany", "falkon", "helium", "thorium", "microsoft-edge", "qutebrowser"])) return "browser";
        if (any(["nautilus", "dolphin", "thunar", "nemo", "pcmanfm", "caja", "krusader"])) return "files";
        if (any(["code", "codium", "cursor", "dev.zed", "kate", "gedit", "sublime", "geany", "neovide", "emacs", "jetbrains", "pycharm", "intellij", "clion", "webstorm"])) return "editor";
        return "";
    }
    function shot(region) {      // "" = whole screen, "sel" = pick an area (frozen-screen picker), otherwise "x,y WxH"
        if (region === "sel") shotStart();
        else shotFinish(region, "");
    }
    function shotWindow(aw) {
        if (!aw || !aw.at || !aw.size) return;
        shot(Math.round(aw.at[0]) + "," + Math.round(aw.at[1]) + " " + Math.round(aw.size[0]) + "x" + Math.round(aw.size[1]));
    }
    function aboutLinux() {
        // run fastfetch in the user's terminal and let them read the output
        sh(terminal + " -e sh -c 'fastfetch || neofetch; echo; read -p \"Press Enter\" _'");
    }
    function aboutActive(aw, n) {
        var l = [];
        if (aw) {
            l.push("Class: " + aw["class"]);
            l.push("PID: " + aw.pid);
            if (aw.workspace) l.push("Workspace: " + aw.workspace.name);
            if (aw.title) l.push("Title: " + aw.title);
        } else l.push("Class: " + activeAppId);
        Quickshell.execDetached(["notify-send", "-a", "macbar", "About " + n, l.join("\n")]);
    }
    function forceQuitActive(aw) {
        if (aw && aw.pid > 0) Quickshell.execDetached(["kill", "-9", String(Math.floor(aw.pid))]);
    }
    function helpFor(id, n) {    // man page if there is one, otherwise hand the browser the query
        var c = (id || "").toLowerCase().replace(/[^a-z0-9._+-]/g, "");
        if (c === "") return;
        helpQuery = n + " linux help";           // raw text: browsers build their own encoded URL
        helpManPage = c;
        manProbe.running = true;
    }

    // "Help → <app> Help": the man probe below exits 3 when there is no man page, and the
    // browser hand-off takes over from QML — so the search engine stays the user's.
    property string helpQuery: ""
    property string helpManPage: ""            // sanitized name the man probe tests
    Process {
        id: manProbe
        // man page in the user's terminal if one exists; otherwise exit 3 → browser hand-off
        command: ["sh", "-c",
            "if man -w \"$1\" >/dev/null 2>&1; then " + root.terminal + " -e man \"$1\"; else exit 3; fi",
            "sh", helpManPage]
        onExited: if (exitCode === 3) webSearch(helpQuery);
    }

    // Hand a web query to the user's browser, so the search runs on the default engine they
    // already configured. Firefox-family browsers understand `--search <term>` and get the
    // plain search term. Chromium-family browsers cannot be told "search this" from the CLI:
    // they "URL-fix" a bare argument themselves and navigating a one-word query turns it into
    // `http://<word>/` — a dead, unencrypted URL the browser flags instead of searching
    // (exactly the broken "Search the web for …" behaviour). So for them the query is resolved
    // into a real search-engine URL (DuckDuckGo by default) that always parses.
    // (Settings · webSearchEngine still wins when the user set an engine explicitly.)
    readonly property string browserScript: [
        "q=\"$1\"",
        "case \"$q\" in *'://'*|'www.'*) exec xdg-open \"$q\";; esac",
        "# spot's built-in engine for the URL-building browsers",
        "enc() { python3 -c 'import sys,urllib.parse;sys.stdout.write(urllib.parse.quote(sys.argv[1]))' \"$1\"; }",
        "se=\"https://duckduckgo.com/?q=\"",
        "# the default browser's own desktop entry, if resolvable",
        "b=$(xdg-settings get default-web-browser 2>/dev/null | sed 's/\\.desktop$//')",
        "for d in \"$HOME/.local/share/applications/$b.desktop\" \"${XDG_DATA_HOME:-$HOME/.local/share}/applications/$b.desktop\" /usr/share/applications/$b.desktop /usr/local/share/applications/$b.desktop; do",
        "  [ -r \"$d\" ] || continue",
        "  c=$(sed -n 's/^Exec=//p' \"$d\" | head -n1 | sed 's/%[a-zA-Z]//g' | awk '{print $1}')",
        "  c=${c##*/}",
        "  command -v \"$c\" >/dev/null 2>&1 || continue",
        "  case \"$c\" in *firefox*|*zen*|*librewolf*|*waterfox*|*floorp*) exec \"$c\" --search \"$q\";; esac",
        "  # URL-based browser: give it a well-formed search URL, never a bare term",
        "  exec \"$c\" \"$se$(enc \"$q\")\"",
        "done",
        "for c in firefox zen-browser zen librewolf waterfox floorp chromium chromium-browser google-chrome chrome vivaldi brave; do",
        "  command -v \"$c\" >/dev/null 2>&1 || continue",
        "  case \"$c\" in *firefox*|*zen*|*librewolf*|*waterfox*|*floorp*) exec \"$c\" --search \"$q\";; esac",
        "  exec \"$c\" \"$se$(enc \"$q\")\"",
        "done",
        "exec xdg-open \"$se$(enc \"$q\")\" 2>/dev/null || true"
    ].join("\n")

    function webSearch(q) {
        if ((webSearchEngine || "").indexOf("http") === 0 && webSearchEngine !== "https://duckduckgo.com/?q=")
            return Quickshell.execDetached(["xdg-open", webSearchEngine + encodeURIComponent(q)]);
        Quickshell.execDetached(["sh", "-c", browserScript, "sh", q]);
    }
    function emoji() {
        sh("for c in emote bemoji smile rofimoji wofi-emoji; do command -v $c >/dev/null 2>&1 && exec $c; done");
    }
    function quitActive() {
        var tls = ToplevelManager.toplevels.values;
        for (var i = 0; i < tls.length; i++) if (tls[i].appId === activeAppId) tls[i].close();
    }
    function launchActive() {
        var e = lookup(activeAppId);
        if (e) e.execute();
        else sh(terminal);      // no matching .desktop: fall back to a terminal so the click still does something
    }
    function search() {
        spotWant = "home";
        if (launcher !== "") sh(launcher);
        else spotRequest++;                       // every bar window listens and the focused screen opens Spotlight
    }
    function spotOpen(mode) { spotWant = mode; spotRequest++; }
    // NOTE: "spotlight" / "notification" IPC targets are registered once in shell.qml — do not duplicate them here.

    // ═════════════ CLIPBOARD HISTORY + EMOJI (Spotlight panels) ═════════════
    // History comes from cliphist; its `wl-paste --watch` watchers are started here (unless you already run them), and every
    // new entry also gets a timestamp in ~/.cache/macbar/clip-times so the list can say "Copied 4:11 pm".
    property string clipState: "unknown"      // unknown | ok | external | missing
    property var clipEntries: []              // newest first
    property bool clipLoading: false
    readonly property string clipDir: Quickshell.env("HOME") + "/.cache/macbar"
    // the system's default colour emoji font (asked from fontconfig); Noto Color Emoji until that answers
    property string emojiFont: "Noto Color Emoji"
    Process {
        running: true
        command: ["sh", "-c", "fc-match -f '%{family[0]}|%{color}' emoji 2>/dev/null"]
        stdout: StdioCollector {
            onStreamFinished: {
                var p = text.trim().split("|");
                if (p.length === 2 && p[0] !== "" && p[1].toLowerCase() === "true") root.emojiFont = p[0];
            }
        }
    }

    readonly property string clipStoreCmd: "cliphist store; id=$(cliphist list | head -n1 | cut -f1); t=\"$HOME/.cache/macbar/clip-times\"; "
        + "[ -n \"$id\" ] && [ \"$id\" != \"$(tail -n1 \"$t\" 2>/dev/null | cut -f1)\" ] && printf '%s\\t%s\\n' \"$id\" \"$(date +%s)\" >> \"$t\""
    readonly property string clipListCmd: [
        "if ! command -v cliphist >/dev/null 2>&1; then echo '@@MISSING@@'; exit 0; fi",
        "d=\"$HOME/.cache/macbar\"; mkdir -p \"$d/clip\"; t=\"$d/clip-times\"; touch \"$t\"",
        "l=$(mktemp); cliphist list 2>/dev/null | head -n 300 > \"$l\"",
        "awk -F'\\t' -v now=\"$(date +%s)\" 'FILENAME==ARGV[1]{s[$1]=1;next} !($1 in s){print $1\"\\t\"now}' \"$t\" \"$l\" >> \"$t\"",
        "tail -n 3000 \"$t\" > \"$t.tmp\" && mv \"$t.tmp\" \"$t\"",
        "awk -F'\\t' '$2 ~ /^\\[\\[ binary data/ {print $1}' \"$l\" | head -n 30 | while read -r id; do [ -s \"$d/clip/$id.img\" ] || cliphist decode \"$id\" > \"$d/clip/$id.img\" 2>/dev/null; done",
        "find \"$d/clip\" -type f -mtime +3 -delete 2>/dev/null",
        "cat \"$l\"; echo '@@TIMES@@'; cat \"$t\"; rm -f \"$l\""
    ].join("\n")

    function clipStart() {
        if (clipHistory && barEnabled && settingsReady) clipProbe.running = true;
        else { clipWatchText.running = false; clipWatchImg.running = false; }
    }
    onSettingsReadyChanged: { clipStart(); emojiEnsure(); }
    onClipHistoryChanged: clipStart()
    Process {
        id: clipProbe
        command: ["sh", "-c",
            "if ! command -v wl-paste >/dev/null 2>&1 || ! command -v cliphist >/dev/null 2>&1; then echo missing; exit 0; fi; "
            + "mkdir -p \"$HOME/.cache/macbar/clip\"; "
            // look at real wl-paste processes only (`pgrep -f` also matched this very shell, so it always answered "external"
            // and the watchers below never started)
            + "ext=0; for p in $(pgrep -x wl-paste 2>/dev/null); do "
            + "if tr '\\0' ' ' < /proc/$p/cmdline 2>/dev/null | grep -q cliphist; then ext=1; fi; done; "
            + "if [ $ext = 1 ]; then echo external; else echo ok; fi"]
        stdout: StdioCollector {
            onStreamFinished: {
                root.clipState = text.trim();
                if (root.clipState === "ok") { clipWatchText.running = true; clipWatchImg.running = true; }
            }
        }
    }
    Process { id: clipWatchText; command: ["wl-paste", "--type", "text", "--watch", "sh", "-c", root.clipStoreCmd, "sh"] }
    Process { id: clipWatchImg; command: ["wl-paste", "--type", "image", "--watch", "sh", "-c", root.clipStoreCmd, "sh"] }

    function clipRefresh() {
        if (clipLoading) return;
        clipLoading = true;
        clipListProc.running = true;
    }
    Process {
        id: clipListProc
        command: ["sh", "-c", root.clipListCmd]
        stdout: StdioCollector {
            onStreamFinished: {
                root.clipLoading = false;
                if (text.indexOf("@@MISSING@@") === 0) { root.clipState = "missing"; root.clipEntries = []; return; }
                root.clipEntries = root.clipParse(text);
            }
        }
    }
    function clipWhen(ts) {
        if (!ts) return "";
        var d = new Date(ts * 1000), n = new Date();
        var tm = Qt.formatDateTime(d, root.use24h ? "HH:mm" : "h:mm ap");
        var today = new Date(n.getFullYear(), n.getMonth(), n.getDate()).getTime();
        var day = new Date(d.getFullYear(), d.getMonth(), d.getDate()).getTime();
        if (day === today) return "Copied " + tm;
        if (day === today - 86400000) return "Copied Yesterday, " + tm;
        return "Copied " + Qt.formatDateTime(d, "d MMM") + ", " + tm;
    }
    function clipEntry(id, txt, ts) {
        var en = { id: id, text: txt, kind: "text", title: txt, label: "Text", host: "", thumb: "", color: "" };
        var m = /^\[\[ binary data ([\d.]+ \w+) (\w+) (\d+x\d+) \]\]$/.exec(txt);
        if (m) {
            en.kind = "image";
            en.title = "Image " + m[3].replace("x", "\u00D7");
            en.label = "Image \u2022 " + m[2].toUpperCase() + " \u2022 " + m[1];
            en.thumb = "file://" + clipDir + "/clip/" + id + ".img";
        } else if (/^(https?|ftp):\/\/\S+$/i.test(txt) || /^www\.\S+\.\S+$/i.test(txt)) {
            en.kind = "url";
            en.host = txt.replace(/^[a-z]+:\/\//i, "").split(/[\/?#]/)[0];
            en.label = "URL \u2022 " + en.host;
        } else if (/^#([0-9a-f]{3}|[0-9a-f]{6}|[0-9a-f]{8})$/i.test(txt)) {
            en.kind = "color";
            en.color = txt;
            en.label = "Color";
        }
        var w = clipWhen(ts);
        en.sub = en.label + (w !== "" ? " \u2022 " + w : "");
        return en;
    }
    function clipParse(out) {
        var parts = out.split("@@TIMES@@\n");
        var lines = parts[0].split("\n"), tl = (parts[1] || "").split("\n"), times = {}, res = [], i;
        for (i = 0; i < tl.length; i++) {
            var p = tl[i].split("\t");
            if (p.length >= 2) times[p[0]] = parseInt(p[1]);
        }
        for (i = 0; i < lines.length; i++) {
            var tab = lines[i].indexOf("\t");
            if (tab < 1) continue;
            var id = lines[i].substring(0, tab);
            res.push(clipEntry(id, lines[i].substring(tab + 1), times[id] || 0));
        }
        return res;
    }
    function clipRunner(en) { return function () { root.clipPick(en, undefined); }; }
    function clipFiltered(q) {
        q = (q || "").trim().toLowerCase();
        var src = clipEntries, out = [];
        for (var i = 0; i < src.length && out.length < 150; i++) {
            var en = src[i];
            if (q !== "" && en.text.toLowerCase().indexOf(q) < 0 && en.label.toLowerCase().indexOf(q) < 0) continue;
            var it = {};
            for (var k in en) it[k] = en[k];
            it.confirm = false;
            it.run = clipRunner(en);
            out.push(it);
        }
        return out;
    }
    function clipPick(en, paste) {
        var id = parseInt(en.id);
        if (isNaN(id)) return;
        sh("cliphist decode " + id + " | wl-copy");
        if (paste === undefined ? clipAutoPaste : paste) pasteSoon();
    }
    function clipDelete(en) {
        if (!en) return;
        var id = parseInt(en.id);
        if (isNaN(id)) return;
        clipEntries = clipEntries.filter(function (x) { return x.id !== en.id; });
        sh("printf '%s\\t\\n' " + id + " | cliphist delete; rm -f \"$HOME/.cache/macbar/clip/" + id + ".img\"");
    }
    function clipClear() {
        clipEntries = [];
        sh("cliphist wipe; rm -f \"$HOME/.cache/macbar/clip-times\" \"$HOME/.cache/macbar/clip/\"*");
    }
    // paste into the app that had focus before Spotlight (terminals paste with Ctrl+Shift+V)
    property var pasteFn: null
    function pasteSoon() {
        pasteFn = appKind(activeAppId) === "terminal" ? keys(["ctrl", "shift"], "v") : keys(["ctrl"], "v");
        pasteTimer.restart();
    }
    Timer { id: pasteTimer; interval: 230; onTriggered: if (root.pasteFn) root.pasteFn() }

    // emoji: search by name / keyword, categories, recents
    // Data comes from the system's own Unicode files when they exist (emoji-test.txt = every emoji with its official name and
    // category, CLDR annotations = search keywords), so it always matches your installed emoji font. EmojiData.js is the fallback.
    property var emojiList: EmojiData.list
    property string emojiSource: "bundled"
    property bool emojiTried: false
    readonly property var emojiIndex: {
        var m = {}, L = root.emojiList;
        for (var i = 0; i < L.length; i++) m[L[i][0]] = L[i];
        return m;
    }
    function emojiEnsure() {
        if (emojiTried) return;
        emojiTried = true;
        emojiLoadProc.running = true;
    }
    readonly property string emojiLoadCmd: [
        "t=''; for f in /usr/share/unicode/emoji/emoji-test.txt /usr/share/unicode/ucd/emoji/emoji-test.txt /usr/share/unicode-emoji/emoji-test.txt /usr/local/share/unicode/emoji/emoji-test.txt \"$HOME/.local/share/unicode/emoji-test.txt\"; do [ -r \"$f\" ] && { t=\"$f\"; break; }; done",
        "[ -z \"$t\" ] && t=$(find /usr/share /usr/local/share -maxdepth 6 -name emoji-test.txt 2>/dev/null | head -n1)",
        "[ -z \"$t\" ] && { echo '@@NONE@@'; exit 0; }",
        "echo '@@TEST@@'; grep -E '^(# (sub)?group:|[0-9A-F])' \"$t\"",
        "echo '@@CLDR@@'",
        "for d in annotations annotationsDerived; do f=''; for b in /usr/share/unicode/cldr/common /usr/share/unicode-cldr/common /usr/share/cldr/common /usr/share/unicode/cldr; do [ -r \"$b/$d/en.xml\" ] && { f=\"$b/$d/en.xml\"; break; }; done",
        "  [ -z \"$f\" ] && f=$(find /usr/share /usr/local/share -maxdepth 7 -path \"*/$d/en.xml\" 2>/dev/null | head -n1)",
        "  [ -n \"$f\" ] && grep -h '<annotation ' \"$f\"; done; true"
    ].join("\n")
    Process {
        id: emojiLoadProc
        command: ["sh", "-c", root.emojiLoadCmd]
        stdout: StdioCollector { onStreamFinished: root.emojiLoad(text) }
    }
    function emojiLoad(out) {
        var iT = out.indexOf("@@TEST@@\n"), iC = out.indexOf("@@CLDR@@\n");
        if (iT < 0 || iC < iT) return;                                  // no emoji-test.txt on this system: keep EmojiData.js
        var testTxt = out.substring(iT + 9, iC), cldrTxt = out.substring(iC + 9), m, i;
        function unesc(x) { return x.replace(/&quot;/g, "\"").replace(/&apos;/g, "'").replace(/&lt;/g, "<").replace(/&gt;/g, ">").replace(/&amp;/g, "&"); }
        var kw = {}, re = /<annotation cp="([^"]+)"( type="tts")?>([^<]*)<\/annotation>/g;
        while ((m = re.exec(cldrTxt)) !== null) {
            if (m[2]) continue;
            var key = m[1].replace(/\uFE0F/g, "");
            kw[key] = (kw[key] ? kw[key] + " | " : "") + unesc(m[3]);
        }
        var cats = { "Smileys & Emotion": 0, "People & Body": 1, "Animals & Nature": 2, "Food & Drink": 3, "Travel & Places": 4,
                     "Activities": 5, "Objects": 6, "Symbols": 7, "Flags": 8 };
        var cat = -1, list = [], lines = testTxt.split("\n");
        for (i = 0; i < lines.length; i++) {
            var ln = lines[i];
            if (ln.charAt(0) === "#") {
                m = /^# group: (.+)$/.exec(ln);
                if (m) cat = cats[m[1].trim()] !== undefined ? cats[m[1].trim()] : -1;      // "Component" (skin tones, hair) -> skipped
                continue;
            }
            if (cat < 0) continue;
            m = /^[0-9A-F ]+;\s*(\S+)\s*#\s*(\S+)\s+E\d+(?:\.\d+)?\s+(.+)$/.exec(ln);
            if (!m || m[1] !== "fully-qualified") continue;
            var name = m[3].trim();
            if (name.indexOf("skin tone") >= 0) continue;                  // tone variants would triple the grid; the base emoji is kept
            var extra = (kw[m[2].replace(/\uFE0F/g, "")] || "").replace(/ \| /g, " ");
            list.push([m[2], name, extra, cat, (name + " " + extra).toLowerCase()]);
        }
        if (list.length < 800) return;                                  // looks wrong, keep the bundled list
        root.emojiList = list;
        root.emojiSource = "system";
    }
    function emojiItems(q, cat) {
        var L = root.emojiList, out = [], i;
        q = (q || "").trim().toLowerCase();
        if (q !== "") {
            var hits = [];
            for (i = 0; i < L.length; i++) {
                var p = L[i][4].indexOf(q);
                if (p < 0) continue;
                var nm = L[i][1].toLowerCase();
                // exact name, name starts with it, exact keyword (e.g. "smile" -> grinning face), a word of the name, anything else
                hits.push([nm === q ? 0 : (nm.indexOf(q) === 0 ? 1 : ((" " + L[i][2] + " ").indexOf(" " + q + " ") >= 0 ? 2
                           : (nm.indexOf(" " + q) >= 0 ? 3 : (p === 0 ? 4 : 5)))), i]);
            }
            hits.sort(function (a, b) { return a[0] - b[0] || a[1] - b[1]; });
            for (i = 0; i < hits.length && i < 240; i++) out.push(L[hits[i][1]]);
            return out;
        }
        if (cat === 0) {
            for (i = 0; i < emojiRecent.length; i++) if (emojiIndex[emojiRecent[i]]) out.push(emojiIndex[emojiRecent[i]]);
            return out;
        }
        for (i = 0; i < L.length; i++) if (L[i][3] === cat - 1) out.push(L[i]);
        return out;
    }
    function emojiPick(en) {
        if (!en) return;
        var r = [en[0]];
        for (var i = 0; i < emojiRecent.length && r.length < 24; i++) if (emojiRecent[i] !== en[0]) r.push(emojiRecent[i]);
        emojiRecent = r;
        Quickshell.execDetached(["sh", "-c", "printf %s \"$1\" | wl-copy", "sh", en[0]]);
        if (clipAutoPaste) pasteSoon();
    }

    // ── applications for Spotlight ──
    function iconSrc(name) {
        var fb = Quickshell.iconPath("application-x-executable", true);
        if (!name) return fb;
        if (name.indexOf("/") === 0) return "file://" + name;
        var p = Quickshell.iconPath(name, true);
        return p !== "" ? p : fb;
    }
    // Spotlight knows apps through their .desktop files, but this shell's own Settings
    // window has none of its own (org.quickshell.desktop is NoDisplay). Give it a
    // synthetic entry so it can be searched and opened from Spotlight (the menu bar
    // and the keyboard shortcut keep working exactly as before).
    readonly property string settingsIconPath: {
        var u = Qt.resolvedUrl("assets/settings.png").toString();
        return u.indexOf("file://") === 0 ? u.substring(7) : u;
    }
    readonly property var shellSettingsEntry: ({
        id: "org.quickshell",
        name: "System Settings",
        genericName: "Settings",
        comment: "Appearance, Dock, Menu Bar, widgets and the rest of the shell's options",
        keywords: ["settings", "preferences", "macshell", "dock", "menu bar", "appearance", "wallpaper"],
        categories: ["Settings"],
        icon: settingsIconPath,
        noDock: true,                           // not pinnable: the dock has no .desktop entry to pin
        execute: function () { root.openSettings("general"); }
    })
    readonly property var appList: {
        var vals = DesktopEntries.applications.values, out = [];
        for (var i = 0; i < vals.length; i++) if (!vals[i].noDisplay) out.push(vals[i]);
        out.push(root.shellSettingsEntry);
        out.sort(function (a, b) { return a.name.localeCompare(b.name); });
        return out;
    }
    readonly property var appCats: [
        ["Game", "Games"], ["Office", "Productivity & Finance"], ["Finance", "Productivity & Finance"],
        ["Network", "Internet & Social"], ["WebBrowser", "Internet & Social"], ["Development", "Developer Tools"],
        ["Graphics", "Graphics & Design"], ["AudioVideo", "Music & Video"], ["Audio", "Music & Video"],
        ["Video", "Music & Video"], ["Education", "Education & Science"], ["Science", "Education & Science"],
        ["Settings", "System"], ["System", "System"], ["Utility", "Utilities"]
    ]
    readonly property var catOrder: ["Games", "Productivity & Finance", "Internet & Social", "Developer Tools",
                                     "Graphics & Design", "Music & Video", "Education & Science", "Utilities", "System"]
    function appCategory(e) {
        var c = e.categories || [];
        for (var i = 0; i < appCats.length; i++)
            for (var j = 0; j < c.length; j++)
                if (c[j] === appCats[i][0]) return appCats[i][1];
        return "Utilities";
    }
    readonly property var appSections: {
        var hidden = root.spHiddenApps;                 // binding-level read: the grid refilters the moment the hidden list changes
        var list = appList, usage = appUsage, i, j;
        var used = list.filter(function (e) { return (usage[e.id] || 0) > 0 && hidden.indexOf(String(e.id)) < 0; });
        used.sort(function (a, b) { return (usage[b.id] || 0) - (usage[a.id] || 0); });
        var sug = used.slice(0, 10);
        for (i = 0; i < list.length && sug.length < 5; i++) {
            var dup = false;
            if (hidden.indexOf(String(list[i].id)) >= 0) continue;              // hidden apps don't get suggested either
            for (j = 0; j < sug.length; j++) if (sug[j].id === list[i].id) { dup = true; break; }
            if (!dup) sug.push(list[i]);
        }
        var map = {};
        for (i = 0; i < list.length; i++) {
            if (hidden.indexOf(String(list[i].id)) >= 0) continue;              // hidden apps are invisible in the All Apps grid too
            var cat = appCategory(list[i]);
            if (!map[cat]) map[cat] = [];
            map[cat].push(list[i]);
        }
        var secs = [{ name: "Suggestions", apps: sug }];
        for (i = 0; i < catOrder.length; i++) if (map[catOrder[i]]) secs.push({ name: catOrder[i], apps: map[catOrder[i]] });
        return secs;
    }
    function searchApps(q) {
        q = (q || "").trim().toLowerCase();
        var hidden = root.spHiddenApps;       // local read of the live list
        if (q === "") return [];
        var list = appList, hits = [];
        for (var i = 0; i < list.length; i++) {
            var e = list[i], n = e.name.toLowerCase(), sc = 0;
            if (hidden.indexOf(String(e.id)) >= 0) continue;    // hidden from Spotlight via right-click
            if (n === q) sc = 100;
            else if (n.indexOf(q) === 0) sc = 80;
            else if (n.indexOf(" " + q) >= 0) sc = 60;
            else if (n.indexOf(q) >= 0) sc = 40;
            else if ((e.genericName || "").toLowerCase().indexOf(q) >= 0) sc = 25;
            else if ((e.comment || "").toLowerCase().indexOf(q) >= 0) sc = 10;
            else {
                var kw = e.keywords || [];
                for (var k = 0; k < kw.length; k++) if (String(kw[k]).toLowerCase().indexOf(q) >= 0) { sc = 15; break; }
            }
            if (sc > 0) hits.push({ e: e, s: sc + Math.min(appUsage[e.id] || 0, 20) });
        }
        hits.sort(function (a, b) { return b.s - a.s; });
        return hits.map(function (h) { return h.e; });
    }
    function appSearchSection(q) {
        var r = searchApps(q);
        return r.length > 0 ? [{ name: "Top Hits", apps: r }] : [];
    }
    function launchApp(e) {
        var u = {};
        for (var k in appUsage) u[k] = appUsage[k];
        u[e.id] = (u[e.id] || 0) + 1;
        appUsage = u;
        saveTimer.restart();
        e.execute();
    }
    function appRunner(e) { return function () { launchApp(e); }; }

    // ── Spotlight right-click menu: Hide App / Pin to Dock ──
    function spotIsHidden(e) { return root.spHiddenApps.indexOf(String(e.id)) >= 0; }
    function spotToggleHidden(e) {
        var id = String(e.id), out = root.spHiddenApps.slice(), p = out.indexOf(id);
        if (p >= 0) out.splice(p, 1); else out.push(id);
        root.spHiddenApps = out;
        root.spHiddenRev++;                   // nudge every binding that read searchApps(): instant re-filter
        root.saveTimer.restart();
    }
    function spotIsPinned(e) {
        if (!e || e.noDock) return false;
        var d = root.hub && root.hub.dock ? root.hub.dock : null;
        if (!d) return false;
        var id = String(e.id).replace(/\.desktop$/, "").toLowerCase(), p = (d.pinned || []), i;
        for (i = 0; i < p.length; i++)
            if (String(p[i]).replace(/\.desktop$/, "").toLowerCase() === id) return true;
        return false;
    }
    function spotPin(e) {
        if (!e || e.noDock) return;           // synthetic entries have no desktop file to pin
        var d = root.hub && root.hub.dock ? root.hub.dock : null;
        if (!d) return;                       // no dock instantiated: nothing to pin into
        d.togglePin({ key: String(e.id).replace(/\.desktop$/, "").toLowerCase(), entry: e });
    }
    // used by the Settings → Menu Bar → Hidden Apps card (the escape hatch once apps are
    // invisible everywhere in Spotlight itself)
    function spotEntryById(id) {
        var list = appList;
        for (var i = 0; i < list.length; i++) if (String(list[i].id) === String(id)) return list[i];
        return null;
    }
    function spotRestore(id) {
        var p = root.spHiddenApps.indexOf(String(id));
        if (p < 0) return;
        var out = root.spHiddenApps.slice();
        out.splice(p, 1);
        root.spHiddenApps = out;
        root.spHiddenRev++;
        root.saveTimer.restart();
    }
    // Settings → Spotlight → Hidden Apps card resolves each hidden id to its desktop
    // entry for the name + icon (was calling a missing function → TypeError storm).
    function spEntryById(id) { return root.lookup(String(id)); }
    function appItems(q, limit) {
        var r = searchApps(q), out = [];
        for (var i = 0; i < r.length && i < limit; i++)
            out.push({ title: r[i].name, sub: r[i].genericName || "Application", icon: iconSrc(r[i].icon),
                       glyph: "", confirm: false, entry: r[i], run: appRunner(r[i]) });
        return out;
    }
    function actionItems(q) {
        var all = [
            { title: "Lock Screen", glyph: "lock", run: function () { sh("~/.config/quickshell/MacLock/lock-via-ipc.sh"); } },
            { title: "Sleep", glyph: "moon", run: function () { sh("systemctl suspend"); } },
            { title: "Hyprland Settings\u2026", glyph: "gear", run: function () { sh("hyprmod"); } },
            { title: "Log Out", glyph: "logout", confirm: true, run: function () { root.logOut(); } },
            { title: "Restart", glyph: "restart", confirm: true, run: function () { sh("systemctl reboot"); } },
            { title: "Shut Down", glyph: "power", confirm: true, run: function () { sh("systemctl poweroff"); } }
        ];
        var s = (q || "").trim().toLowerCase(), out = [];
        for (var i = 0; i < all.length; i++) {
            if (s !== "" && all[i].title.toLowerCase().indexOf(s) < 0) continue;
            out.push({ title: all[i].title, sub: "Action", icon: "", glyph: all[i].glyph,
                       confirm: all[i].confirm === true, run: all[i].run });
        }
        return out;
    }
    function calcValue(expr) {
        var t=String(expr || "").replace(/[xX×]/g, "*").replace(/÷/g, "/");
        if (!/^[0-9+\-*/%.()\s]+$/.test(t) || !/[0-9]/.test(t)) return null;
        var i=0;
        function ws(){ while(i<t.length && /\s/.test(t[i])) i++; }
        function atom(){ ws(); if(t[i]==="+"){i++;return atom();} if(t[i]==="-"){i++;return -atom();} if(t[i]==="("){i++;var v=sum();ws();if(t[i]!==")")throw 0;i++;return v;} var m=t.substring(i).match(/^(?:\d+(?:\.\d*)?|\.\d+)/);if(!m)throw 0;i+=m[0].length;return Number(m[0]); }
        function term(){ var v=atom(); for(;;){ws();var op=t[i];if(op!=="*"&&op!=="/"&&op!=="%")break;i++;var r=atom();if((op==="/"||op==="%")&&r===0)throw 0;v=op==="*"?v*r:(op==="/"?v/r:v%r);}return v; }
        function sum(){var v=term();for(;;){ws();var op=t[i];if(op!=="+"&&op!=="-")break;i++;var r=term();v=op==="+"?v+r:v-r;}return v;}
        try { var v=sum(); ws(); return i===t.length && isFinite(v) ? v : null; } catch(e){ return null; }
    }
    function conversion(q) {
        var m=(q||"").trim().match(/^(-?\d+(?:\.\d+)?)\s*([a-z°]+)\s+(?:to|in)\s+([a-z°]+)$/i); if(!m)return null;
        var val=Number(m[1]), a=m[2].toLowerCase(), b=m[3].toLowerCase();
        var units={mm:["len",.001],cm:["len",.01],m:["len",1],km:["len",1000],in:["len",.0254],ft:["len",.3048],mi:["len",1609.344],g:["mass",.001],kg:["mass",1],lb:["mass",.45359237],oz:["mass",.0283495],ml:["vol",.001],l:["vol",1],gal:["vol",3.78541],ms:["time",.001],s:["time",1],min:["time",60],h:["time",3600],c:["temp",1],"°c":["temp",1],f:["temp",1],"°f":["temp",1]};
        if(!units[a]||!units[b]||units[a][0]!==units[b][0])return null;
        var result;
        if(units[a][0]==="temp") result=(a==="f"||a==="°f")?(val-32)*5/9:val, result=(b==="f"||b==="°f")?result*9/5+32:result;
        else result=val*units[a][1]/units[b][1];
        return {title:Number(result.toPrecision(7))+" "+b,sub:"Unit conversion",glyph:"link",run:function(){Quickshell.execDetached(["wl-copy",String(result)]);}};
    }
    function windowItems(q) {
        var out=[], s=(q||"").trim().toLowerCase(); if(!s)return out;
        var ts=Hyprland.toplevels.values;
        for(var i=0;i<ts.length&&out.length<4;i++){
            var t=ts[i], o=t.lastIpcObject||{}, title=String(o.title||t.title||""), cls=String(o["class"]||t.appId||""), app=root.lookup(cls), label=title||app&&app.name||cls;
            if((label+" "+cls+" "+(app?app.name:" ")).toLowerCase().indexOf(s)<0)continue;
            var addr=String(o.address||t.address||""); if(addr!=="" && addr.indexOf("0x")!==0) addr="0x"+addr;
            (function(win,addr,workspace,cl,name,icon){out.push({title:name,sub:"Open Window",icon:icon||"",glyph:"layers",run:function(){root.swPending={addr:addr,ws:workspace,cls:cl};swFocusTimer.restart();}});})(t,addr,o.workspace&&o.workspace.id>0?o.workspace.id:0,cls,label,app?root.iconSrc(app.icon):"");
        }
        return out;
    }
    function fileItems(q) {
        var out=[]; for(var i=0;i<fileHits.length&&out.length<5;i++){var path=fileHits[i];out.push({title:path.substring(path.lastIndexOf("/")+1)||path,sub:path,glyph:"folder",run:(function(p){return function(){Quickshell.execDetached(["xdg-open",p]);};})(path)});} return out;
    }
    function homeItems(q) {
        var out = [], s = (q || "").trim().toLowerCase();
        if (s.indexOf("file ") === 0 || s.indexOf("find ") === 0) {
            var fq=s.replace(/^(file|find)\s+/,"").trim(); if(fq!=="" && fileQuery!==fq) updateFileSearch(fq);
            out=fileItems(fq); if(out.length===0) out.push({title:fileSearchPending?"Searching files…":"No matching files",sub:"Files",glyph:"folder",run:function(){}});
            return out;
        }
        if(s.length>0) out=appItems(q,4);
        var cv=conversion(s); if(cv) out.unshift(cv);
        else { var expr=s.replace(/^=\s*/,""); var v=calcValue(expr); if(v!==null && (s.charAt(0)==="=" || /[+*/%xX×÷()]/.test(s))) out.unshift({title:String(Number(v.toPrecision(10))),sub:"Calculator · Return to copy",glyph:"search",run:function(){Quickshell.execDetached(["wl-copy",String(v)]);}}); }
        var wins=windowItems(q); for(var j=0;j<wins.length&&out.length<6;j++)out.push(wins[j]);
        var acts=actionItems(q); for(var k=0;k<acts.length&&out.length<6;k++)if(acts[k].title.toLowerCase().indexOf(s)===0)out.push(acts[k]);
        if(s.length>0 && out.length<7) out.push({title:"Search the web for “"+q.trim()+"”",sub:"Web Search · Return to open",glyph:"search",run:function(){root.webSearch(q.trim());}});
        return out.slice(0,8);
    }

    function menuModelFor(name) {
        var m = [], i;
        if (name === "apple") {
            m.push(mi("About This Linux", "", function () { root.aboutLinux(); }));
            m.push(msep());
            m.push(mi("System Settings\u2026", "", function () { root.openSettings("general"); }));
            m.push(mi("Bar Settings\u2026", "", function () { root.openSettings("menubar"); }));
            m.push(msep());
            m.push(mi("Lock Screen", "", function () { sh("~/.config/quickshell/MacLock/lock-via-ipc.sh"); }));
            m.push(mi("Sleep", "", function () { sh("systemctl suspend"); }));
            m.push(msep());
            m.push(mc("Restart\u2026", function () { sh("systemctl reboot"); }));
            m.push(mc("Shut Down\u2026", function () { sh("systemctl poweroff"); }));
            m.push(msep());
            m.push(mc("Log Out\u2026", function () { root.logOut(); }));
        } else {
            var id = activeAppId.toLowerCase(), kind = appKind(id), has = activeAppId !== "";
            var aw = (has && activeWin && String(activeWin["class"]).toLowerCase() === id) ? activeWin : null;
            var term = kind === "terminal", browser = kind === "browser", files = kind === "files", editor = kind === "editor";
            var floating = aw ? aw.floating === true : false, fsMode = aw ? Number(aw.fullscreen) : 0;
            var n = appName;

            if (name === "app") {
                if (!has) {
                    m.push(mi("New Terminal", "", function () { sh(terminal); }));
                    m.push(mi("Open Home Folder", "", function () { sh(filesCmd); }));
                    m.push(msep());
                    m.push(mi("Search\u2026", "", function () { root.search(); }));
                } else {
                    m.push(mi("About " + n, "", function () { root.aboutActive(aw, n); }));
                    if (editor || files) {
                        m.push(msep());
                        m.push(mi("Preferences\u2026", "Ctrl+,", keys(["ctrl"], "comma")));
                    }
                    m.push(msep());
                    m.push(mi("Hide " + n, "", disp('hl.dsp.window.move({ workspace = "special:hidden", follow = false })')));
                    m.push(mi("Show Hidden Windows", "", disp('hl.dsp.workspace.toggle_special("hidden")')));
                    m.push(msep());
                    m.push(mi("Quit " + n, "Ctrl+Q", function () { root.quitActive(); }));
                    m.push(mc("Force Quit " + n, function () { root.forceQuitActive(aw); }));
                }
            } else if (name === "file") {
                if (!has) {
                    m.push(mi("New Terminal", "", function () { sh(terminal); }));
                    m.push(mi("New Files Window", "", function () { sh(filesCmd); }));
                } else {
                    m.push(mi("New Window", "", function () { root.launchActive(); }));
                    if (browser) {
                        var ff = /firefox|librewolf|floorp|zen|waterfox/.test(id);
                        m.push(mi("New Private Window", ff ? "Ctrl+Shift+P" : "Ctrl+Shift+N", keys(["ctrl", "shift"], ff ? "p" : "n")));
                    }
                    if (browser || files) m.push(mi("New Tab", "Ctrl+T", keys(["ctrl"], "t")));
                    if (term) m.push(mi("New Tab", "Ctrl+Shift+T", keys(["ctrl", "shift"], "t")));
                    if (browser) m.push(mi("Reopen Closed Tab", "Ctrl+Shift+T", keys(["ctrl", "shift"], "t")));
                    if (!term && !files) m.push(mi("Open\u2026", "Ctrl+O", keys(["ctrl"], "o")));
                    if (!term && !files) {
                        m.push(msep());
                        m.push(mi(browser ? "Save Page As\u2026" : "Save", "Ctrl+S", keys(["ctrl"], "s")));
                        if (!browser) m.push(mi("Save As\u2026", "Ctrl+Shift+S", keys(["ctrl", "shift"], "s")));
                        m.push(mi("Print\u2026", "Ctrl+P", keys(["ctrl"], "p")));
                    }
                    m.push(msep());
                    if (browser || files || editor) m.push(mi("Close Tab", "Ctrl+W", keys(["ctrl"], "w")));
                    if (term) m.push(mi("Close Tab", "Ctrl+Shift+W", keys(["ctrl", "shift"], "w")));
                    // Target the exact window that was focused when the menu opened; a bare
                    // window.close() follows focus, and the bar may hold it during the click.
                    m.push(mi("Close Window", "", function () {
                        var aw = root.activeWin;
                        if (aw && aw.address) root.hlx('hl.dsp.window.close({ window = "address:' + aw.address + '" })');
                        else root.hlx("hl.dsp.window.close()");
                    }));
                }
                m.push(msep());
                if (aw) m.push(mi("Screenshot Window", "", function () { root.shotWindow(aw); }));
                m.push(mi("Screenshot Selection\u2026", "", function () { root.shot("sel"); }));
                m.push(mi("Screenshot Screen", "", function () { root.shot(""); }));
                m.push(mi(root.recording ? "Stop Screen Recording" : "Start Screen Recording", "", function () { root.toggleRecording(); }));
                m.push(mi("Pick Color", "", function () { root.pickColor(); }));
            } else if (name === "edit") {
                if (has && term) {
                    m.push(mi("Copy", "Ctrl+Shift+C", keys(["ctrl", "shift"], "c")));
                    m.push(mi("Paste", "Ctrl+Shift+V", keys(["ctrl", "shift"], "v")));
                } else if (has) {
                    m.push(mi("Undo", "Ctrl+Z", keys(["ctrl"], "z")));
                    m.push(mi("Redo", "Ctrl+Shift+Z", keys(["ctrl", "shift"], "z")));
                    m.push(msep());
                    m.push(mi("Cut", "Ctrl+X", keys(["ctrl"], "x")));
                    m.push(mi("Copy", "Ctrl+C", keys(["ctrl"], "c")));
                    m.push(mi("Paste", "Ctrl+V", keys(["ctrl"], "v")));
                    if (browser || editor) m.push(mi("Paste and Match Style", "Ctrl+Shift+V", keys(["ctrl", "shift"], "v")));
                    m.push(mi("Select All", "Ctrl+A", keys(["ctrl"], "a")));
                    m.push(msep());
                    m.push(mi("Find\u2026", "Ctrl+F", function () { root.openFind(); }));
                }
                if (has) m.push(msep());
                m.push(mi("Clipboard History\u2026", "", function () { root.spotOpen("clip"); }));
                m.push(mi("Emoji & Symbols", "", function () { root.spotOpen("emoji"); }));
            } else if (name === "view") {
                if (has) {
                    m.push(mi(fsMode === 2 ? "Exit Full Screen" : "Enter Full Screen", "", disp('hl.dsp.window.fullscreen({ mode = "fullscreen", action = "toggle" })')));
                    m.push(msep());
                    m.push(mchk("Floating", "", floating, disp('hl.dsp.window.float({ action = "toggle" })')));
                    m.push(dis(mchk("Pin to All Workspaces", "", aw && aw.pinned === true, disp('hl.dsp.window.pin({ action = "toggle" })')), !floating));
                    m.push(dis(mi("Center Window", "", disp('hl.dsp.window.center()')), !floating));
                    m.push(dis(mi("Toggle Split Direction", "", disp('hl.dsp.layout("togglesplit")')), floating));
                    if (!term) {
                        m.push(msep());
                        m.push(mi("Actual Size", "Ctrl+0", keys(["ctrl"], "0")));
                        m.push(mi("Zoom In", "Ctrl+=", keys(["ctrl"], "equal")));
                        m.push(mi("Zoom Out", "Ctrl+-", keys(["ctrl"], "minus")));
                    }
                    if (browser || files) {
                        m.push(msep());
                        m.push(mi("Reload", "F5", keys([], "F5")));
                        if (browser) {
                            m.push(mi("Reload Ignoring Cache", "Ctrl+Shift+R", keys(["ctrl", "shift"], "r")));
                            m.push(mi("Developer Tools", "F12", keys([], "F12")));
                        }
                    }
                    m.push(msep());
                }
                m.push(mchk("Dark Mode", "", root.darkMode, function () { root.darkMode = !root.darkMode; }));
            } else if (name === "window") {
                if (has) {
                    m.push(mi("Minimize", "", disp('hl.dsp.window.move({ workspace = "special:minimized", follow = false })')));
                    m.push(mchk("Zoom", "", fsMode === 1, disp('hl.dsp.window.fullscreen({ mode = "maximized", action = "toggle" })')));
                    m.push(mi(floating ? "Tile Window" : "Float Window", "", disp('hl.dsp.window.float({ action = "toggle" })')));
                    m.push(msep());
                    m.push(mi("Move Window Left", "", disp('hl.dsp.window.move({ direction = "left" })')));
                    m.push(mi("Move Window Right", "", disp('hl.dsp.window.move({ direction = "right" })')));
                    m.push(mi("Make Wider", "", disp('hl.dsp.window.resize({ x = 100, y = 0, relative = true })')));
                    m.push(mi("Make Narrower", "", disp('hl.dsp.window.resize({ x = -100, y = 0, relative = true })')));
                    if (Quickshell.screens.length > 1) m.push(mi("Move to Next Monitor", "", disp('hl.dsp.window.move({ monitor = "+1" })')));
                    m.push(mi("Move to Next Workspace", "", disp('hl.dsp.window.move({ workspace = "+1" })')));
                    m.push(mi("Move to Previous Workspace", "", disp('hl.dsp.window.move({ workspace = "-1" })')));
                    m.push(msep());
                }
                m.push(mi("Show Hidden Windows", "", disp('hl.dsp.workspace.toggle_special("hidden")')));
                m.push(mi("Show Minimized Windows", "", disp('hl.dsp.workspace.toggle_special("minimized")')));
                var tls = ToplevelManager.toplevels.values;
                if (tls.length > 0) m.push(msep());
                for (i = 0; i < tls.length && i < 8; i++) {
                    (function (w) {
                        var t = (w.title && w.title.length > 0) ? w.title : w.appId;
                        m.push(mchk(t, "", w.activated, function () { w.activate(); }));
                    })(tls[i]);
                }
            } else if (name === "help") {
                m.push(mi("Search\u2026", "", function () { root.search(); }));
                if (has) m.push(mi(n + " Help", "", function () { root.helpFor(id, n); }));
                m.push(msep());
                m.push(mi("Hyprland Keybinds", "", function () { kbWin.open(); }));
                m.push(mi("Reload Hyprland Config", "", function () { Quickshell.execDetached(["hyprctl", "reload"]); }));
                m.push(msep());
                m.push(mi("Hyprland Wiki", "", function () { Quickshell.execDetached(["xdg-open", "https://wiki.hypr.land"]); }));
                m.push(mi("Quickshell Documentation", "", function () { Quickshell.execDetached(["xdg-open", "https://quickshell.org/docs/v0.3.0/"]); }));
            }
        }
        return m;
    }

    // ═════════════ SCREENSHOT (Print key) ═════════════
    // Same flow as Noctalia: every output is snapshotted first (grim), the frozen frame is shown dimmed, you drag a region and
    // the final PNG is cropped from that frozen frame, so nothing that moves while you select ends up in the picture.
    property bool shotOpen: false             // the picker overlay is showing
    property bool shotBusy: false             // taking the snapshots
    property int shotId: 0
    readonly property string shotTmp: Quickshell.env("XDG_RUNTIME_DIR") || "/tmp"
    readonly property string shotFinishScript: [
        "d=\"$1\"; sv=\"$2\"; cl=\"$3\"; nt=\"$4\"; tmp=\"$5\"; g=\"$6\"",
        "if [ \"$g\" = '@' ]; then :; elif [ -n \"$g\" ]; then grim -g \"$g\" \"$tmp\"; else grim \"$tmp\"; fi || exit 1",
        "[ -s \"$tmp\" ] || exit 1",
        "f=\"$tmp\"",
        "if [ \"$sv\" = 1 ]; then",
        "  [ -z \"$d\" ] && d=\"$HOME/Pictures/Screenshots\"",
        "  case \"$d\" in '~') d=\"$HOME\";; '~/'*) d=\"$HOME/${d#'~/'}\";; esac",
        "  n=\"$d/Screenshot-$(date +%F_%H-%M-%S).png\"",
        "  mkdir -p \"$d\" && mv -f \"$tmp\" \"$n\" && f=\"$n\"",
        "fi",
        "[ \"$cl\" = 1 ] && wl-copy --type image/png < \"$f\"",
        "if [ \"$nt\" = 1 ]; then if [ \"$f\" = \"$tmp\" ]; then notify-send -a macbar 'Screenshot copied' 'Copied to the clipboard'; else notify-send -a macbar 'Screenshot saved' \"$f\"; fi; fi",
        "[ \"$f\" = \"$tmp\" ] && rm -f \"$tmp\"",
        "true"
    ].join("\n")
    // geom: "" = whole screen, "x,y WxH" = that area, "@" = `tmpPath` already holds the finished PNG (from the picker)
    function shotFinish(geom, tmpPath) {
        var tmp = tmpPath || (shotTmp + "/macshot-out-" + Date.now() + ".png");
        var save = screenshotSave || !screenshotClipboard;          // never end up with nowhere to put it
        Quickshell.execDetached(["sh", "-c", shotFinishScript, "sh", screenshotDir, save ? "1" : "0", screenshotClipboard ? "1" : "0",
                                 screenshotNotify ? "1" : "0", tmp, geom]);
    }
    function shotStart() {
        if (shotOpen) { shotClose(); return; }
        if (shotBusy) return;
        var scr = Quickshell.screens, names = [];
        for (var i = 0; i < scr.length; i++) names.push(scr[i].name);
        if (names.length === 0) return;
        shotBusy = true;
        shotId++;
        shotSnap.command = ["sh", "-c",
            "d=\"$1\"; i=\"$2\"; shift 2; for n in \"$@\"; do grim -t ppm -o \"$n\" \"$d/macshot-$i-$n.ppm\" & done; wait; "
            + "for n in \"$@\"; do [ -s \"$d/macshot-$i-$n.ppm\" ] || exit 1; done", "sh", shotTmp, String(shotId)].concat(names);
        shotSnap.running = true;
    }
    function shotClose() {
        shotOpen = false;
        Quickshell.execDetached(["sh", "-c", "rm -f \"$1\"/macshot-*.ppm", "sh", shotTmp]);
    }
    Process {
        id: shotSnap
        onExited: (code, status) => {
            root.shotBusy = false;
            if (code === 0) root.shotOpen = true;
            else root.shotClose();
        }
    }
    IpcHandler {
        target: "screenshot"
        function region(): void { root.shotStart(); }
        function screen(): void { root.shotFinish("", ""); }
        function window(): void { root.shotWindow(root.activeWin); }
    }
    // Hyprland's XF86MonBrightness binds call `qs ipc call brightnessosd up|down` right
    // after changing brightness. This handler used to live in the old BrightnessOsd
    // and was never re-wired, so fn-key feedback silently depended on the poll.
    // The step functions predict the new value (the keys step 5%) so the OSD pops
    // instantly; the async refresh then corrects it to the exact hardware value.
    // `show` stays for manual calls: refresh only, OSD pops when the value lands.
    IpcHandler {
        target: "brightnessosd"
        function show(): void { root.refreshBrightness(); }
        function up(): void { root.brightnessStep(1); }
        function down(): void { root.brightnessStep(-1); }
    }
    Variants {
        model: root.shotOpen ? Quickshell.screens : []
        PanelWindow {
            id: shw
            required property var modelData
            screen: modelData
            anchors { left: true; right: true; top: true; bottom: true }
            color: "transparent"
            exclusionMode: ExclusionMode.Ignore

            WlrLayershell.namespace: "macshot"
            WlrLayershell.layer: WlrLayer.Overlay
            WlrLayershell.keyboardFocus: WlrKeyboardFocus.Exclusive

            readonly property url snap: "file://" + root.shotTmp + "/macshot-" + root.shotId + "-" + modelData.name + ".ppm"
            readonly property real k: frozen.implicitWidth > 0 ? frozen.implicitWidth / width : 1     // snapshot pixels per logical pixel
            property real ax: 0
            property real ay: 0
            property real px: 0
            property real py: 0
            property real selX: 0
            property real selY: 0
            property real selW: 0
            property real selH: 0
            property bool dragging: false
            property bool grabbing: false
            readonly property bool hasSel: selW > 1 && selH > 1

            function capture(x, y, w, h) {
                if (grabbing) return;
                grabbing = true;
                selX = Math.round(x); selY = Math.round(y); selW = Math.round(w); selH = Math.round(h);
                grabTimer.restart();
            }
            Timer {
                id: grabTimer
                interval: 40                         // let the cut-out settle at its final size before it is grabbed
                onTriggered: {
                    var out = root.shotTmp + "/macshot-out-" + Date.now() + ".png";
                    var kk = shw.k;
                    var ok = cut.grabToImage(function (res) {
                        var saved = res.saveToFile(out);
                        root.shotClose();
                        if (saved) root.shotFinish("@", out);
                    }, Qt.size(Math.max(1, Math.round(shw.selW * kk)), Math.max(1, Math.round(shw.selH * kk))));
                    if (!ok) root.shotClose();
                }
            }

            Item {
                id: sroot
                anchors.fill: parent
                focus: true
                Component.onCompleted: forceActiveFocus()
                NumberAnimation on opacity { from: 0; to: 1; duration: 120 }
                Keys.onPressed: event => {
                    if (event.key === Qt.Key_Escape) { root.shotClose(); event.accepted = true; }
                    else if (event.key === Qt.Key_Return || event.key === Qt.Key_Enter || event.key === Qt.Key_Space) {
                        shw.capture(0, 0, shw.width, shw.height);
                        event.accepted = true;
                    }
                }

                Image { id: frozen; anchors.fill: parent; source: shw.snap; fillMode: Image.Stretch; smooth: true }
                Rectangle { anchors.fill: parent; color: "black"; opacity: 0.42 }

                // the selected area, undimmed. This item is what gets cropped, so nothing else may be drawn inside it
                Item {
                    id: cut
                    visible: shw.hasSel
                    x: shw.selX; y: shw.selY; width: shw.selW; height: shw.selH
                    clip: true
                    Image { x: -cut.x; y: -cut.y; width: shw.width; height: shw.height; source: shw.snap; fillMode: Image.Stretch; smooth: true }
                }
                Rectangle {
                    visible: shw.hasSel && !shw.grabbing
                    x: cut.x - 1; y: cut.y - 1; width: cut.width + 2; height: cut.height + 2
                    color: "transparent"
                    border.width: 1.5
                    border.color: "white"
                }

                // size badge follows the pointer while selecting
                Rectangle {
                    visible: shw.hasSel && !shw.grabbing
                    x: Math.max(8, Math.min(shw.width - width - 8, shw.px + 14))
                    y: Math.max(8, Math.min(shw.height - height - 8, shw.py + 18))
                    width: sizeTxt.implicitWidth + 18; height: 24; radius: 12
                    color: Qt.rgba(0, 0, 0, 0.72)
                    Text {
                        id: sizeTxt
                        anchors.centerIn: parent
                        text: Math.round(shw.selW * shw.k) + " \u00D7 " + Math.round(shw.selH * shw.k)
                        color: "white"
                        font.family: root.fontFamily; font.pixelSize: 12; font.weight: Font.Medium
                    }
                }
                Rectangle {
                    visible: !shw.hasSel && !shw.grabbing
                    anchors.horizontalCenter: parent.horizontalCenter
                    y: 56
                    width: hintTxt.implicitWidth + 28; height: 32; radius: 16
                    color: Qt.rgba(0, 0, 0, 0.72)
                    Text {
                        id: hintTxt
                        anchors.centerIn: parent
                        text: "Drag to select an area   \u2022   Return: whole screen   \u2022   Esc: cancel"
                        color: "white"
                        font.family: root.fontFamily; font.pixelSize: 13
                    }
                }

                MouseArea {
                    anchors.fill: parent
                    hoverEnabled: true
                    acceptedButtons: Qt.LeftButton | Qt.RightButton
                    cursorShape: Qt.CrossCursor
                    onPressed: m => {
                        if (m.button === Qt.RightButton) { root.shotClose(); return; }
                        if (shw.grabbing) return;
                        shw.dragging = true;
                        shw.ax = m.x; shw.ay = m.y; shw.px = m.x; shw.py = m.y;
                        shw.selX = m.x; shw.selY = m.y; shw.selW = 0; shw.selH = 0;
                    }
                    onPositionChanged: m => {
                        shw.px = m.x; shw.py = m.y;
                        if (!shw.dragging) return;
                        var x2 = Math.max(0, Math.min(shw.width, m.x)), y2 = Math.max(0, Math.min(shw.height, m.y));
                        shw.selX = Math.min(shw.ax, x2); shw.selY = Math.min(shw.ay, y2);
                        shw.selW = Math.abs(x2 - shw.ax); shw.selH = Math.abs(y2 - shw.ay);
                    }
                    onReleased: m => {
                        if (!shw.dragging) return;
                        shw.dragging = false;
                        if (shw.selW >= 4 && shw.selH >= 4) shw.capture(shw.selX, shw.selY, shw.selW, shw.selH);
                        else { shw.selW = 0; shw.selH = 0; }
                    }
                }
            }
        }
    }

    // ═════════════ SETTINGS PERSISTENCE ═════════════
    readonly property string settingsSig: settingKeys.map(function (k) { return String(root[k]); }).join("|")
    property bool settingsReady: false
    onSettingsSigChanged: if (settingsReady) saveTimer.restart()
    Timer { id: saveTimer; interval: 400; onTriggered: root.saveSettings() }

    function saveSettings() {
        var o = {};
        for (var i = 0; i < settingKeys.length; i++) {
            var k = settingKeys[i];
            o[k] = (k === "accent") ? String(root[k]) : root[k];
        }
        store.setText(JSON.stringify(o, null, 2));
    }
    function applySettings(o, keysToApply) {
        if (!o || typeof o !== "object") return;
        for (var i = 0; i < keysToApply.length; i++) {
            var k = keysToApply[i];
            if (o[k] === undefined) continue;
            try { root[k] = o[k]; } catch (err) { }
        }
    }
    function resetSettings() {
        barEnabled = true;
        darkMode = true; accent = "#0a84ff"; fontFamily = "Inter"; glassOpacity = 0.42; glassBlur = 5; barBgOpacity = 0.10; glassRealtime = false;
        barStyle = "liquid"; use24h = false; showDate = true; showSeconds = false; showWorkspaceNumber = false; showBatteryPercent = true; batteryPercentStyle = "beside";
        powerMode = "balanced";
        showTray = true; showEasyEffects = true; showSearch = true;
        barLogoMode = "apple"; barCustomLogoPath = "";
        terminal = "";                          // back to auto-detect
        barWidgets = ["appleMenu", "appMenus", "volume", "keyboard", "reminders", "notifications", "wifi", "bluetooth", "privacy", "controlCenter", "clock"];
        rightOrder = ["bluetooth", "volume", "keyboard", "battery", "caffeine", "reminders", "notifications", "wifi", "search", "controlCenter", "privacy", "clock"];
        ccControls = ccDefault.slice();
        remShowBadge = true;
        privacyBlocked = [];
    }
    readonly property var rightIconIds: ["bluetooth", "volume", "keyboard", "battery", "caffeine", "reminders", "notifications", "wifi", "search", "controlCenter", "privacy", "clock"]
    // keep a saved order usable when an icon is added/removed between versions: drop unknown ids, append missing ones
    function normalizedRightOrder(list) {
        var src = (list instanceof Array) ? list : [], out = [], seen = {};
        for (var i = 0; i < src.length; i++) {
            var id = String(src[i]);
            if (rightIconIds.indexOf(id) >= 0 && !seen[id]) { seen[id] = true; out.push(id); }
        }
        for (var j = 0; j < rightIconIds.length; j++) {
            var missing = rightIconIds[j];
            if (seen[missing]) continue;
            // the privacy indicator slots in beside the clock/calendar, not at the far end after it
            if (missing === "privacy" && out.indexOf("clock") >= 0) out.splice(out.indexOf("clock"), 0, missing);
            else out.push(missing);
        }
        return out;
    }
    // "Reset order" in Settings → Menu Bar
    function resetRightOrder() { rightOrder = rightIconIds.slice(); }

    // inherit look from macdock first, then macbar's own file wins
    FileView {
        id: dockStore
        path: root.dockConfigDir + "/settings.json"
        printErrors: false
        onLoaded: {
            try {
                var o = JSON.parse(text());
                root.applySettings(o, ["darkMode", "accent", "fontFamily", "glassOpacity", "glassRim", "glassGrain", "glassLiquid", "glassBlur", "wallpaperPath"]);
                if (o.dockStyle !== undefined) root.barStyle = (o.dockStyle === "liquid") ? "liquid" : "blur";
            } catch (err) { }
            store.path = root.configDir + "/settings.json";
        }
        onLoadFailed: store.path = root.configDir + "/settings.json"
    }
    FileView {
        id: store
        path: ""
        printErrors: false
        onLoaded: {
            try { root.applySettings(JSON.parse(text()), root.settingKeys); } catch (err) { }
            root.rightOrder = root.normalizedRightOrder(root.rightOrder);
            var migrated = false;
            if (!root.ccMigRec) {
                root.ccMigRec = true;
                var cl = root.ccControls.slice();
                if (cl.indexOf("record") < 0) { var fi = cl.indexOf("focus"); cl.splice(fi >= 0 ? fi + 1 : cl.length, 0, "record"); root.ccControls = cl; }
                migrated = true;
            }
            // Reminders arrived after the first layouts were saved: surface them once, without overriding a later removal.
            if (!root.ccMigRem) {
                root.ccMigRem = true;
                if (root.ccControls.indexOf("reminders") < 0) root.ccControls = root.ccControls.concat(["reminders"]);
                migrated = true;
            }
            if (!root.remMigBar) {
                root.remMigBar = true;
                if (root.barWidgets.indexOf("reminders") < 0) root.barWidgets = root.barWidgets.concat(["reminders"]);
                migrated = true;
            }
            root.settingsReady = true;
            if (migrated) saveTimer.restart();      // persist the new widget/tile once, even if nothing else changes
            if (root.barStyle === "liquid") root.startGlass();
            root.resolveTerm();                     // see termChain: honour a working configured terminal, fall back otherwise
        }
        onLoadFailed: { root.ccMigRec = true; root.settingsReady = true; root.resolveTerm(); if (root.barStyle === "liquid") root.startGlass(); }
    }

    // ═════════════ LIQUID GLASS BACKEND (same pipeline as macdock) ═════════════
    property string glassState: "idle"       // idle → building → ready | failed
    readonly property bool liquidActive: barStyle === "liquid" && glassState === "ready"
    readonly property string glassShaderSrc: decodeURIComponent(Qt.resolvedUrl("liquidglass.frag").toString().replace("file://", ""))
    readonly property string glassShaderOut: configDir + "/liquidglass.frag.qsb"
    readonly property url glassShaderUrl: "file://" + glassShaderOut

    onBarStyleChanged: if (barStyle === "liquid") startGlass()
    onGlassStateChanged: console.log("[macbar-glass] state:", glassState)
    function startGlass() {
        if (glassState === "ready" || glassState === "building") return;
        glassState = "building";
        qsbProc.running = true;
        hub.refreshWallpaper();
    }
    Process {
        id: qsbProc
        command: ["sh", "-c",
            "mkdir -p \"$(dirname \"$2\")\"; "
            + "for q in qsb qsb6 qsb-qt6 /usr/lib/qt6/bin/qsb /usr/lib64/qt6/bin/qsb /usr/lib/qt/bin/qsb; do "
            + "  if command -v \"$q\" >/dev/null 2>&1; then \"$q\" --qt6 -o \"$2\" \"$1\" && exit 0; fi; "
            + "done; "
            + "[ -f \"$1.qsb\" ] && cp \"$1.qsb\" \"$2\" && exit 0; "
            + "[ -f \"$HOME/.config/macdock/liquidglass.frag.qsb\" ] && cp \"$HOME/.config/macdock/liquidglass.frag.qsb\" \"$2\" && exit 0; "
            + "exit 1",
            "sh", root.glassShaderSrc, root.glassShaderOut]
        stderr: StdioCollector { onStreamFinished: if (text.trim() !== "") console.log("[macbar-glass] qsb:", text.trim()) }
        onExited: (code, status) => root.glassState = (code === 0 ? "ready" : "failed")
    }

    // wallpaper the glass refracts (override → Noctalia settings.toml → awww/swww/hyprpaper)
    readonly property var wallpaperMap: hub ? hub.wallpaperMap : ({})
    Binding { target: root.hub; property: "barWantsWallpaper"; value: root.liquidActive }
    function wallpaperFor(screenName) {
        var p = wallpaperPath !== "" ? wallpaperPath
              : (wallpaperMap["wallpaper.monitors." + screenName] || wallpaperMap["wallpaper.last"]
                 || wallpaperMap["wallpaper.default"] || "");
        if (p.indexOf("~/") === 0) p = Quickshell.env("HOME") + p.substring(1);
        return p;
    }
    function fileUrl(p) {
        if (p === "") return "";
        if (p.indexOf("file://") === 0) return p;
        return "file://" + encodeURI(p).replace(/#/g, "%23").replace(/\?/g, "%3F");
    }

    property int popCount: 0
    onBarEnabledChanged: { if (!barEnabled) popCount = 0; clipStart(); }
    // The Liquid Glass backdrop is a monitor capture now, so the shared window-geometry poller is not needed here.

    Component.onCompleted: {
        Quickshell.execDetached(["mkdir", "-p", configDir]);
        Quickshell.execDetached(["mkdir", "-p", Quickshell.env("HOME") + "/.cache/macshell"]);
        refreshBrightness();
        refreshWifi();
        refreshKeyboardLayout();
        refreshConnections();
        refreshPrivacy();
        Qt.callLater(root.notifSyncLock);
    }

    // ═════════════ SETTINGS ═════════════
    // The settings window now lives in MacDock.qml (one window for the whole shell).
    function openSettings(pane) { if (hub) hub.openSettings(pane || "menubar"); }

    // ═════════════ THE BAR ═════════════
    // ═════════════ NOTIFICATIONS ═════════════
    // Receives org.freedesktop.Notifications on D-Bus (stop dunst / mako / swaync first — only one daemon can own the name).
    property bool notifDnd: false            // Do Not Disturb: still stored in the centre, but no popups
    property real notifBlur: 14              // blur of the notification glass (smooth two-pass Gaussian, same method as the Blur slider)
    property int notifUnread: 0
    property int notifSeq: 0
    property var notifRefs: ({})
    ListModel { id: notifHist }              // notification centre history, newest first
    ListModel { id: notifToasts }            // popups currently on screen, newest first

    // MacLock reads this small private copy (app, icon, time only) while the session is locked.
    // It intentionally does not contain the notification summary/body: the lock screen keeps the
    // same "previews when unlocked" privacy as macOS.
    readonly property string lockNotifPath: Quickshell.env("HOME") + "/.cache/macshell/lock-notifs.json"
    FileView {
        id: lockNotifStore
        path: root.lockNotifPath
        printErrors: false
    }
    function notifSyncLock() {
        var out = [];
        for (var i = 0; i < notifHist.count && i < 8; i++) {
            var r = notifHist.get(i);
            out.push({ id: r.nid, app: r.app, icon: r.icon, time: r.time });
        }
        lockNotifStore.setText(JSON.stringify(out));
    }
    // Clear stale cards from an earlier session once the bar has started.
    Timer { interval: 450; running: true; onTriggered: root.notifSyncLock() }

    NotificationServer {
        id: notifServer
        keepOnReload: false
        bodySupported: true
        bodyMarkupSupported: false
        imageSupported: true
        actionsSupported: true
        persistenceSupported: true
        onNotification: n => root.notifReceive(n)
    }
    function notifIndex(model, id) {
        for (var i = 0; i < model.count; i++) if (model.get(i).nid === id) return i;
        return -1;
    }
    function notifReceive(n) {
        n.tracked = true;
        var id = ++root.notifSeq;
        root.notifRefs[id] = n;
        var ic = "";
        if (n.image && n.image !== "") ic = n.image;
        else if (n.appIcon && n.appIcon !== "") ic = Quickshell.iconPath(n.appIcon, true);
        var urg = 1;
        if (n.urgency === NotificationUrgency.Critical) urg = 2;
        else if (n.urgency === NotificationUrgency.Low) urg = 0;
        var rec = {
            nid: id, app: n.appName || "", summary: n.summary || "", body: n.body || "",
            icon: ic || "", urgency: urg, time: Date.now(),
            timeout: n.expireTimeout > 0 ? Math.round(n.expireTimeout * 1000) : 0
        };
        notifHist.insert(0, rec);
        while (notifHist.count > 60) {
            var old = notifHist.get(notifHist.count - 1).nid;
            notifHist.remove(notifHist.count - 1);
            delete root.notifRefs[old];
        }
        if (!root.notifDnd || urg === 2) {
            notifToasts.insert(0, rec);
            while (notifToasts.count > 4) notifToasts.remove(notifToasts.count - 1);
        }
        if (!root.notifOpen) root.notifUnread++;
        root.notifSyncLock();
        try { n.closed.connect(function () { root.notifToastRemove(id); }); } catch (e) {}
    }
    property bool notifOpen: false
    function notifToastRemove(id) {
        var i = notifIndex(notifToasts, id);
        if (i >= 0) notifToasts.remove(i);
    }
    function notifDelete(id) {
        notifToastRemove(id);
        var i = notifIndex(notifHist, id);
        if (i >= 0) notifHist.remove(i);
        var n = root.notifRefs[id];
        if (n) { try { n.dismiss(); } catch (e) {} delete root.notifRefs[id]; }
        root.notifSyncLock();
    }
    function notifClear() {
        notifToasts.clear();
        for (var i = 0; i < notifHist.count; i++) {
            var n = root.notifRefs[notifHist.get(i).nid];
            if (n) { try { n.dismiss(); } catch (e) {} }
        }
        notifHist.clear();
        root.notifRefs = ({});
        root.notifUnread = 0;
        root.notifSyncLock();
    }
    function notifActivate(id) {
        var n = root.notifRefs[id];
        if (n) {
            try {
                for (var i = 0; i < n.actions.length; i++)
                    if (n.actions[i].identifier === "default") { n.actions[i].invoke(); break; }
            } catch (e) {}
        }
        notifToastRemove(id);
    }

    // ═════════════ REMINDERS (ALT + R) ═════════════
    //   hl.bind("ALT + R", hl.dsp.exec_cmd("qs ipc call reminders toggle"))
    //
    // One-shot reminders live in ~/.config/macbar/reminders.json (kept apart from settings.json, so resetting the
    // look never deletes them). The menu bar icon, Control Center tile, Settings → Reminders pane and the
    // top-right popover all read the same list.
    property var reminders: []                 // [{ id, title, due, done, notified, created }], soonest first
    property int remRevision: 0                // bumped on every change (Settings/CC bindings re-read the list)
    property int remRequest: 0                 // IPC → the per-screen UI opens/closes the popover
    property bool remWantShow: true
    property bool remOpen: false
    property bool remLoaded: false
    property string remBoot: ""                // /proc/sys/kernel/random/boot_id: distinguishes a real login from a hot reload
    property bool remBootReady: false
    property real remNow: Date.now()
    property var remAlerts: []                 // reminders that just came due: [{ id, title, due }]
    property string remDraftTitle: ""
    property string remMode: "in"              // "in" = after a duration, "at" = at a clock time
    property string remAmount: "10"
    property string remUnit: "min"             // sec | min | hour
    property string remHour: "9"
    property string remMinute: "00"
    property string remSecond: ""
    property bool remPM: false
    property string remError: ""

    readonly property int remPending: {
        var n = 0;
        for (var i = 0; i < reminders.length; i++) if (!reminders[i].done) n++;
        return n;
    }
    readonly property int remOverdue: {
        var n = 0, now = remNow;                  // remNow dependency: the badge updates while the clock ticks
        for (var i = 0; i < reminders.length; i++) if (!reminders[i].done && reminders[i].due <= now) n++;
        return n;
    }
    readonly property int remDoneCount: reminders.length - remPending
    readonly property var remNext: {
        for (var i = 0; i < reminders.length; i++) if (!reminders[i].done) return reminders[i];
        return null;
    }

    function remPad(n) { return (n < 10 ? "0" : "") + n; }
    function remNewId() { return Date.now().toString(36) + "-" + Math.floor(Math.random() * 1e6).toString(36); }
    function remCopy(r) {
        return { id: r.id, title: r.title, due: r.due, done: r.done, notified: r.notified,
                 notifiedBoot: r.notifiedBoot || "", created: r.created };
    }
    function remSorted(a) {
        a.sort(function (x, y) {
            if (x.done !== y.done) return x.done ? 1 : -1;
            return x.due - y.due;
        });
        return a;
    }
    function remFmt(t) {
        var d = new Date(t), h = d.getHours(), m = d.getMinutes(), s = d.getSeconds(), out;
        if (root.use24h) out = root.remPad(h) + ":" + root.remPad(m);
        else {
            var hh = h % 12;
            if (hh === 0) hh = 12;
            out = hh + ":" + root.remPad(m);
        }
        if (s !== 0) out += ":" + root.remPad(s);
        if (!root.use24h) out += (h < 12 ? " AM" : " PM");
        return out;
    }
    function remRel(t) {
        var diff = Math.round((t - root.remNow) / 1000), future = diff >= 0;
        diff = Math.abs(diff);
        var s;
        if (diff < 60) s = diff + "s";
        else if (diff < 3600) s = Math.round(diff / 60) + " min";
        else if (diff < 86400) {
            var h = Math.floor(diff / 3600), m = Math.round((diff % 3600) / 60);
            s = h + "h" + (m > 0 ? " " + m + "m" : "");
        } else s = Math.floor(diff / 86400) + "d";
        return future ? "in " + s : s + " ago";
    }
    function remDueLabel(t) {
        var now = new Date(root.remNow), d = new Date(t);
        if (d.toDateString() === now.toDateString()) return root.remFmt(t);
        var tm = new Date(now.getTime() + 86400000);
        if (d.toDateString() === tm.toDateString()) return "Tomorrow \u00B7 " + root.remFmt(t);
        return Qt.formatDateTime(d, "d MMM") + " \u00B7 " + root.remFmt(t);
    }
    function remSave() {
        if (!root.remLoaded) return;
        var out = [];
        for (var i = 0; i < root.reminders.length; i++) out.push(root.remCopy(root.reminders[i]));
        remStore.setText(JSON.stringify(out, null, 2));
    }
    function remCommit(a) {
        root.reminders = root.remSorted(a);
        root.remRevision++;
        root.remSave();
    }
    // A reminder that was already alerted in an earlier boot is re-armed once after login, so
    // "due while the machine was off" is never silently lost. A hot reload in the same boot keeps
    // the current notified state, so it does not pop the same alert again.
    function remRearmOverdue() {
        if (!root.remLoaded || !root.remBootReady) return;
        var now = Date.now(), a = root.reminders.slice(), changed = false;
        for (var i = 0; i < a.length; i++) {
            if (a[i].done || a[i].due > now || !a[i].notified) continue;
            if ((a[i].notifiedBoot || "") === root.remBoot) continue;
            var o = root.remCopy(a[i]);
            o.notified = false;
            o.notifiedBoot = "";
            a[i] = o;
            changed = true;
        }
        if (changed) root.remCommit(a);
    }
    function remBootDone(s) {
        if (root.remBootReady) return;
        root.remBoot = String(s || "").trim() || "unknown";
        root.remBootReady = true;
        if (root.remLoaded) {
            root.remRearmOverdue();
            root.remCheck();
        }
    }
    function remLoad(txt) {
        var a = [];
        try {
            var o = JSON.parse(txt);
            if (Array.isArray(o)) {
                for (var i = 0; i < o.length; i++) {
                    var r = o[i], due = Number(r && r.due);
                    if (!r || typeof r.title !== "string" || !isFinite(due)) continue;
                    a.push({
                        id: typeof r.id === "string" && r.id !== "" ? r.id : root.remNewId(),
                        title: r.title,
                        due: due,
                        done: r.done === true,
                        notified: r.notified === true,
                        notifiedBoot: typeof r.notifiedBoot === "string" ? r.notifiedBoot : "",
                        created: Number(r.created) || Date.now()
                    });
                }
            }
        } catch (e) {
            console.warn("reminders: could not read saved state:", e);
        }
        root.reminders = root.remSorted(a);
        root.remLoaded = true;
        root.remRevision++;
        root.remNow = Date.now();
        if (root.remBootReady) {
            root.remRearmOverdue();
            Qt.callLater(root.remCheck);
        }
    }
    function remAdd(title, due) {
        title = String(title).trim();
        if (title === "" || !isFinite(due)) return "";
        var a = root.reminders.slice();
        var r = { id: root.remNewId(), title: title, due: due, done: false, notified: false,
                  notifiedBoot: "", created: Date.now() };
        a.push(r);
        root.remCommit(a);
        return r.id;
    }
    function remDelete(id) {
        var a = root.reminders.filter(function (r) { return r.id !== id; });
        root.remAlerts = root.remAlerts.filter(function (r) { return r.id !== id; });
        root.remCommit(a);
    }
    function remDone(id) {
        var a = root.reminders.slice();
        for (var i = 0; i < a.length; i++) if (a[i].id === id) {
            var o = root.remCopy(a[i]);
            o.done = true;
            o.notified = true;
            o.notifiedBoot = root.remBoot;
            a[i] = o;
        }
        root.remAlerts = root.remAlerts.filter(function (r) { return r.id !== id; });
        root.remCommit(a);
    }
    function remToggle(id) {
        var a = root.reminders.slice();
        for (var i = 0; i < a.length; i++) if (a[i].id === id) {
            var o = root.remCopy(a[i]);
            o.done = !o.done;
            o.notified = o.done;
            o.notifiedBoot = o.done ? root.remBoot : "";
            a[i] = o;
        }
        root.remAlerts = root.remAlerts.filter(function (r) {
            for (var j = 0; j < a.length; j++) if (a[j].id === r.id) return !a[j].done;
            return true;
        });
        root.remCommit(a);
    }
    function remSnooze(id, minutes) {
        var a = root.reminders.slice(), due = Date.now() + Math.max(1, minutes) * 60000;
        for (var i = 0; i < a.length; i++) if (a[i].id === id) {
            var o = root.remCopy(a[i]);
            o.due = due;
            o.done = false;
            o.notified = false;
            o.notifiedBoot = "";
            a[i] = o;
        }
        root.remAlerts = root.remAlerts.filter(function (r) { return r.id !== id; });
        root.remCommit(a);
    }
    function remClearCompleted() {
        root.remCommit(root.reminders.filter(function (r) { return !r.done; }));
    }
    function remCheck() {
        if (!root.remBootReady) return;
        var now = Date.now();
        root.remNow = now;
        var a = root.reminders.slice(), changed = false, hits = [];
        for (var i = 0; i < a.length; i++) {
            if (a[i].done || a[i].notified || a[i].due > now) continue;
            var o = root.remCopy(a[i]);
            o.notified = true;
            o.notifiedBoot = root.remBoot;
            a[i] = o;
            hits.push({ id: o.id, title: o.title, due: o.due });
            changed = true;
        }
        if (changed) root.remCommit(a);
        if (hits.length > 0) root.remAlerts = root.remAlerts.concat(hits);
    }
    function remResetDraft() {
        root.remDraftTitle = "";
        root.remError = "";
        root.remAmount = "10";
        root.remUnit = "min";
        var d = new Date(Date.now() + 3600000);
        d.setSeconds(0, 0);
        root.remHour = root.use24h ? root.remPad(d.getHours()) : String((d.getHours() % 12) || 12);
        root.remMinute = root.remPad(d.getMinutes());
        root.remSecond = "";
        root.remPM = d.getHours() >= 12;
    }
    function remBuildDue() {
        root.remError = "";
        if (root.remDraftTitle.trim() === "") { root.remError = "Give the reminder a name."; return -1; }
        if (root.remMode === "in") {
            var n = Number(root.remAmount);
            if (!isFinite(n) || n <= 0) { root.remError = "Enter a duration greater than zero."; return -1; }
            var mul = root.remUnit === "sec" ? 1 : (root.remUnit === "hour" ? 3600 : 60);
            return Date.now() + Math.round(n * mul * 1000);
        }
        var h = parseInt(root.remHour, 10), m = parseInt(root.remMinute, 10);
        var s = root.remSecond.trim() === "" ? 0 : parseInt(root.remSecond, 10);
        if (!isFinite(h) || !isFinite(m) || !isFinite(s)) { root.remError = "Enter a valid time."; return -1; }
        if (root.use24h) {
            if (h < 0 || h > 23) { root.remError = "Hour must be between 0 and 23."; return -1; }
        } else {
            if (h < 1 || h > 12) { root.remError = "Hour must be between 1 and 12."; return -1; }
            h = (h % 12) + (root.remPM ? 12 : 0);
        }
        if (m < 0 || m > 59 || s < 0 || s > 59) { root.remError = "Minutes and seconds must be between 0 and 59."; return -1; }
        var d = new Date();
        d.setHours(h, m, s, 0);
        if (d.getTime() <= Date.now()) d.setDate(d.getDate() + 1);   // a time that already passed means tomorrow
        return d.getTime();
    }
    function remSubmit() {
        var due = root.remBuildDue();
        if (due < 0) return false;
        root.remAdd(root.remDraftTitle, due);
        root.remResetDraft();
        return true;
    }
    function remAsk(show) {
        root.remWantShow = show;
        root.remRequest++;
    }

    FileView {
        id: remStore
        path: root.configDir + "/reminders.json"
        printErrors: false
        onLoaded: root.remLoad(text())
        onLoadFailed: {
            root.reminders = [];
            root.remAlerts = [];
            root.remRevision++;
            root.remLoaded = true;
            root.remCheck();
        }
    }
    Process {
        id: remBootProc
        command: ["cat", "/proc/sys/kernel/random/boot_id"]
        running: true
        property string out: ""
        stdout: StdioCollector { onStreamFinished: remBootProc.out = text }
        onExited: root.remBootDone(remBootProc.out)
    }
    Timer {
        interval: 1000
        repeat: true
        running: root.remLoaded
        onTriggered: root.remCheck()
    }
    IpcHandler {
        target: "reminders"
        function toggle(): void { root.remAsk(!root.remOpen); }
        function open(): void { root.remAsk(true); }
        function close(): void { root.remAsk(false); }
        function add(title: string, minutes: int): void {
            if (String(title).trim() === "") return;
            root.remAdd(String(title), Date.now() + Math.max(1, minutes) * 60000);
        }
        function done(id: string): void { root.remDone(String(id)); }
        function snooze(id: string, minutes: int): void { root.remSnooze(String(id), Math.max(1, minutes)); }
    }

    // ═════════════ WALLPAPER PICKER (CTRL + ALT + W) ═════════════
    //   hl.bind("CTRL + ALT + W", hl.dsp.exec_cmd("qs -c macbar ipc call wallpapers toggle"))
    property string wallpaperDir: ""          // "" = ~/Pictures/Wallpapers
    property var wallpaperFavs: []            // favourite image paths, shown first
    property string wallpaperCmd: ""          // "" = auto (awww / swww / hyprpaper); or your own command, {} = the image path
    property real wpBlur: 40                  // blur of the picker glass
    property bool wpOpen: false
    property string wpStatus: ""
    property var wpDirList: []                // images found in the folder
    property var wpFavOk: ({})                // favourites that still exist on disk
    property var wpFiles: []                  // favourites first, then the rest { path, name, fav }
    property string wpQuery: ""               // search filter
    readonly property var wpShown: {          // what the grid shows (wpFiles filtered by the search)
        var q = root.wpQuery.trim().toLowerCase(), f = root.wpFiles;
        if (q === "") return f;
        var out = [];
        for (var i = 0; i < f.length; i++) if (f[i].name.toLowerCase().indexOf(q) >= 0) out.push(f[i]);
        return out;
    }
    function wpResolveDir() {
        var d = (root.wallpaperDir || "").trim();
        if (d === "") d = "~/Pictures/Wallpapers";
        if (d.indexOf("~") === 0) d = Quickshell.env("HOME") + d.substring(1);
        while (d.length > 1 && d.charAt(d.length - 1) === "/") d = d.substring(0, d.length - 1);
        return d;
    }
    readonly property string wpDirEff: { root.wallpaperDir; return root.wpResolveDir(); }
    function wpName(path) {
        var n = path.substring(path.lastIndexOf("/") + 1);
        var k = n.lastIndexOf(".");
        return k > 0 ? n.substring(0, k) : n;
    }
    function wpRebuild() {
        var favs = root.wallpaperFavs || [], inDir = {}, seen = {}, out = [], i;
        for (i = 0; i < root.wpDirList.length; i++) inDir[root.wpDirList[i]] = true;
        for (i = 0; i < favs.length; i++) {
            if (!(inDir[favs[i]] || root.wpFavOk[favs[i]]) || seen[favs[i]]) continue;
            seen[favs[i]] = true;
            out.push({ path: favs[i], name: root.wpName(favs[i]), fav: true });
        }
        for (i = 0; i < root.wpDirList.length; i++) {
            var f = root.wpDirList[i];
            if (seen[f]) continue;
            out.push({ path: f, name: root.wpName(f), fav: false });
        }
        root.wpFiles = out;
    }
    function wpParse(text) {
        var lines = text.split("\n"), dir = [], ok = {};
        for (var i = 0; i < lines.length; i++) {
            var l = lines[i];
            if (l.indexOf("A:") === 0) dir.push(l.substring(2));
            else if (l.indexOf("F:") === 0) ok[l.substring(2)] = true;
        }
        root.wpDirList = dir;
        root.wpFavOk = ok;
        root.wpRebuild();
    }
    function wpRefresh() {
        if (wpScan.running) return;
        var script = [
            'd="$1"; mk="$2"; shift 2',
            '[ "$mk" = "1" ] && [ ! -d "$d" ] && mkdir -p "$d" 2>/dev/null',
            'if [ -d "$d" ]; then find -L "$d" -maxdepth 3 -type f 2>/dev/null | grep -iE "[.](jpe?g|png|webp|bmp|gif)$" | sort -V | sed "s/^/A:/"; fi',
            'for f in "$@"; do [ -f "$f" ] && echo "F:$f"; done',
            'exit 0'
        ].join("\n");
        wpScan.command = ["sh", "-c", script, "sh", root.wpDirEff, (root.wallpaperDir || "").trim() === "" ? "1" : "0"].concat(root.wallpaperFavs || []);
        wpScan.running = true;
    }
    function wpSetDir(d) {
        root.wallpaperDir = (d || "").trim();
        root.wpStatus = "";
        root.wpRefresh();
    }
    function wpToggleFav(path) {
        var f = (root.wallpaperFavs || []).slice(), i = f.indexOf(path);
        if (i >= 0) f.splice(i, 1); else f.push(path);
        root.wallpaperFavs = f;
        root.wpRebuild();
    }
    function wpApply(path) {
        root.wallpaperPath = path;                                            // the glass refracts the new image straight away
        try { if (root.hub && root.hub.dock) root.hub.dock.wallpaperPath = path; } catch (e) {}
        var cmd = (root.wallpaperCmd || "").trim();
        var script = cmd !== "" ? cmd.split("{}").join('"$1"') : [
            'p="$1"',
            // Noctalia (its settings.toml is where the glass wallpaper is read from): `noctalia msg wallpaper-set <path>`
            'if command -v noctalia >/dev/null 2>&1 && noctalia msg wallpaper-set "$p" >/dev/null 2>&1; then echo "applied with: noctalia"; exit 0; fi',
            // awww needs its daemon; start it if it is installed but not running yet
            'if command -v awww >/dev/null 2>&1; then',
            '  if ! awww query >/dev/null 2>&1; then',
            '    if command -v awww-daemon >/dev/null 2>&1; then setsid awww-daemon >/dev/null 2>&1 & fi',
            '    for i in 1 2 3 4 5 6 7 8 9 10; do awww query >/dev/null 2>&1 && break; sleep 0.3; done',
            '  fi',
            '  if awww img "$p" --transition-type fade --transition-duration 0.7; then echo "applied with: awww"; exit 0; fi',
            'fi',            'if command -v swww >/dev/null 2>&1 && swww query >/dev/null 2>&1 && swww img "$p" --transition-type fade --transition-duration 0.7; then echo "applied with: swww"; exit 0; fi',
            'if pgrep -x hyprpaper >/dev/null 2>&1; then',
            '  if hyprctl hyprpaper wallpaper ",$p" >/dev/null 2>&1 || { hyprctl hyprpaper preload "$p" >/dev/null 2>&1; hyprctl hyprpaper wallpaper ",$p" >/dev/null 2>&1; }; then echo "applied with: hyprpaper"; exit 0; fi',
            'fi',
            // older Noctalia (QML): qs -c noctalia-shell ipc call wallpaper set <path> <monitor>
            'if pgrep -f noctalia-shell >/dev/null 2>&1 && qs -c noctalia-shell ipc call wallpaper set "$p" "" >/dev/null 2>&1; then echo "applied with: noctalia-shell (qs ipc)"; exit 0; fi',
            'if pgrep -x swaybg >/dev/null 2>&1; then pkill -x swaybg; setsid swaybg -i "$p" -m fill >/dev/null 2>&1 & echo "applied with: swaybg"; exit 0; fi',
            'echo "no wallpaper daemon accepted the image (tried noctalia, awww, swww, hyprpaper, noctalia-shell, swaybg)" >&2',
            'echo "running: $(ps -eo comm= | grep -E "^(noctalia|noctalia-shell|awww-daemon|swww-daemon|hyprpaper|swaybg|wpaperd)$" | sort -u | tr "\\n" " ")" >&2',
            'notify-send "Wallpaper" "Could not set it: no supported wallpaper daemon found. Set wallpaperCmd in settings.json." 2>/dev/null',
            'exit 1'
        ].join("\n");
        wpApplyProc.command = ["sh", "-c", script, "sh", path];
        wpApplyProc.running = true;
    }
    Process {
        id: wpApplyProc
        stdout: StdioCollector { onStreamFinished: if (text.trim() !== "") console.log("[wallpaper]", text.trim()) }
        stderr: StdioCollector { onStreamFinished: if (text.trim() !== "") console.log("[wallpaper] error:", text.trim()) }
    }
    function wpToggle() {
        root.wpOpen = !root.wpOpen;
        if (root.wpOpen) root.wpRefresh();
    }
    function wpPickFolder() {
        var script = [
            'd="$1"; [ -d "$d" ] || d="$HOME"',
            'if command -v zenity >/dev/null 2>&1; then zenity --file-selection --directory --filename="$d/" --title="Wallpaper folder" 2>/dev/null',
            'elif command -v kdialog >/dev/null 2>&1; then kdialog --getexistingdirectory "$d" 2>/dev/null',
            'elif command -v yad >/dev/null 2>&1; then yad --file --directory --filename="$d/" 2>/dev/null',
            'else echo "!nopicker"; fi',
            'exit 0'
        ].join("\n");
        wpPick.command = ["sh", "-c", script, "sh", root.wpDirEff];
        root.wpOpen = false;                       // the overlay would sit on top of the dialog, so hide it meanwhile
        wpPick.running = true;
    }
    Process { id: wpScan; stdout: StdioCollector { onStreamFinished: root.wpParse(text) } }
    Process {
        id: wpPick
        stdout: StdioCollector {
            onStreamFinished: {
                var r = text.trim();
                if (r === "!nopicker") root.wpStatus = "No folder dialog found (install zenity or kdialog) - type the path instead.";
                else if (r !== "") root.wpSetDir(r);
                root.wpOpen = true;
                root.wpRefresh();
            }
        }
    }
    onWallpaperFavsChanged: if (wpOpen) wpRebuild()
    IpcHandler {
        target: "wallpapers"
        function toggle(): void { root.wpToggle(); }
        function open(): void { if (!root.wpOpen) root.wpToggle(); }
        function close(): void { root.wpOpen = false; }
    }

    // ═════════════ WINDOW SWITCHER (ALT + TAB) ═════════════
    // Hyprland binds (put these in hyprland.conf, and remove any existing ALT+TAB bind):
    //   bind   = ALT, TAB, exec, qs -c macshell ipc call switcher next
    //   bind   = ALT SHIFT, TAB, exec, qs -c macshell ipc call switcher prev
    //   bindrt = ALT, Alt_L, exec, qs -c macshell ipc call switcher commit     # optional safety net: switch on ALT release
    // (use the same `qs ...` prefix you use for the Spotlight bind). Hold ALT, tap TAB to cycle, release ALT to switch.
    // Layer namespace: "macswitch" (only needed for a blur layerrule if you are NOT using the Liquid Glass style).
    property real switcherBlur: 15           // blur of the switcher glass (smooth Gaussian; less than Spotlight / notifications)
    property bool swOpen: false
    property var swApps: []                  // open apps, most recently used first: { appId, name, icon, win, count }
    property int swIndex: 0
    property var swMru: []                   // recently focused toplevels, newest first
    function swTrack() {
        var t = root.activeTl;
        if (!t) return;
        var a = [t];
        for (var i = 0; i < root.swMru.length && a.length < 60; i++) if (root.swMru[i] !== t) a.push(root.swMru[i]);
        root.swMru = a;
    }
    function swIcon(a) {
        if (a.icon) return root.iconSrc(a.icon);
        var p = Quickshell.iconPath(a.appId, true);
        if (p === "") p = Quickshell.iconPath(a.appId.toLowerCase(), true);
        return p !== "" ? p : root.iconSrc("");
    }
    function swBuild() {
        var vals = ToplevelManager.toplevels.values, all = [];
        for (var i = 0; i < vals.length; i++) all.push(vals[i]);
        var order = [];
        if (root.activeTl && all.indexOf(root.activeTl) >= 0) order.push(root.activeTl);       // the app you are in comes first
        for (var m = 0; m < root.swMru.length; m++) if (all.indexOf(root.swMru[m]) >= 0 && order.indexOf(root.swMru[m]) < 0) order.push(root.swMru[m]);
        for (var j = 0; j < all.length; j++) if (order.indexOf(all[j]) < 0) order.push(all[j]);
        var seen = {}, apps = [];
        for (var k = 0; k < order.length; k++) {
            var t = order[k], id = t.appId || "";
            if (id === "") continue;
            if (seen[id] !== undefined) { apps[seen[id]].count++; continue; }
            var e = root.lookup(id);
            seen[id] = apps.length;
            apps.push({ appId: id, name: e ? e.name : id, icon: e ? e.icon : "", win: t, count: 1 });
        }
        return apps;
    }
    function swNext(dir) {
        if (!root.swOpen) {
            var apps = root.swBuild();
            if (apps.length === 0) return;
            root.swApps = apps;
            root.swIndex = 0;                // 0 = the app you are in, so the first TAB lands on the previous one
            root.swOpen = true;
        }
        var n = root.swApps.length;
        root.swIndex = (root.swIndex + (dir >= 0 ? 1 : n - 1)) % n;
    }
    // The switcher layer holds EXCLUSIVE keyboard focus while open, and Hyprland can refuse to focus / switch
    // workspace while an exclusive layer is up. So: close the layer first, then dispatch a moment later.
    property var swPending: null
    Timer {
        id: swFocusTimer
        interval: 60
        onTriggered: {
            var t = root.swPending;
            root.swPending = null;
            if (!t) return;
            // Hyprland 0.55+ is Lua: `hyprctl dispatch` takes a Lua expression, the old "focuswindow ..." strings fail.
            var lua = "";
            if (t.ws > 0) lua += "hl.dispatch(hl.dsp.focus({ workspace = \"" + t.ws + "\" })); ";
            lua += "hl.dispatch(hl.dsp.focus({ window = \"" + (t.addr !== "" ? "address:" + t.addr : "class:^(" + t.cls + ")$") + "\" }))";
            console.log("[switcher] hyprctl eval '" + lua + "'");
            Quickshell.execDetached(["hyprctl", "eval", lua]);
        }
    }
    function swCommit() {
        if (!root.swOpen) return;
        var a = root.swApps[root.swIndex];
        root.swOpen = false;
        if (!a || !a.win) return;
        try { Hyprland.refreshToplevels(); } catch (e) {}
        var ts = Hyprland.toplevels.values, hit = null, i;
        for (i = 0; i < ts.length; i++) if (ts[i].wayland === a.win) { hit = ts[i]; break; }
        if (!hit) {                                   // handle did not match: fall back to class (+ title)
            var cls = (a.appId || "").toLowerCase(), ttl = a.win.title || "", loose = null;
            for (i = 0; i < ts.length; i++) {
                var o = ts[i].lastIpcObject || {};
                if (("" + (o["class"] || "")).toLowerCase() !== cls) continue;
                if (("" + (o.title || "")) === ttl) { hit = ts[i]; break; }
                if (!loose) loose = ts[i];
            }
            if (!hit) hit = loose;
        }
        var addr = "", ws = 0;
        if (hit) {
            addr = "" + hit.address;
            if (addr.indexOf("0x") !== 0) addr = "0x" + addr;
            var w = hit.workspace;
            if (w && w.id > 0) ws = w.id;
            else if (hit.lastIpcObject && hit.lastIpcObject.workspace && hit.lastIpcObject.workspace.id > 0) ws = hit.lastIpcObject.workspace.id;
        }
        console.log("[switcher] app=" + a.appId + " matched=" + (hit ? "yes" : "no") + " addr=" + addr + " ws=" + ws);
        if (!hit && !a.appId) { try { a.win.activate(); } catch (e2) {} return; }
        root.swPending = { addr: addr, ws: ws, cls: (a.appId || "").replace(/[\\"']/g, "") };
        swFocusTimer.restart();
    }
    function swCancel() { root.swOpen = false; }
    IpcHandler {
        target: "switcher"
        function next(): void { root.swNext(1); }
        function prev(): void { root.swNext(-1); }
        function commit(): void { root.swCommit(); }
        function cancel(): void { root.swCancel(); }
    }

    Variants {
        model: (root.settingsReady && root.barEnabled) ? Quickshell.screens : []

        Scope {
            id: perScreen
            required property var modelData

        PanelWindow {
            id: win
            property var modelData: perScreen.modelData
            screen: perScreen.modelData

            anchors { left: true; right: true; top: true }
            implicitHeight: root.barHeight + root.popRoom
            color: "transparent"

            exclusionMode: ExclusionMode.Normal
            exclusiveZone: root.barHeight

            WlrLayershell.namespace: "macbar"
            WlrLayershell.layer: WlrLayer.Top
            WlrLayershell.keyboardFocus: (root.findOpen || (ui.pop !== "" && ui.pop !== "spot")) ? WlrKeyboardFocus.Exclusive : WlrKeyboardFocus.None

            mask: Region {
                item: maskItem
                Region { item: toastMask }
                Region { item: remToastMask }
                Region { item: findMask }
            }

            Keys.onPressed: event => {
                if (event.key === Qt.Key_Escape) {
                    if (root.findOpen) { root.cancelFind(); }
                    else if (ui.pop !== "") { ui.pop = ""; }
                    event.accepted = true;
                }
            }

            Item {
                id: ui
                anchors.fill: parent

                // briefly hide the bar + open popovers while a workspace-switch backdrop refresh is
                // captured, so the fresh frame contains the new workspace and not the shell itself.
                // Fades instead of a hard cut so the momentary blank reads as the space transition.
                property bool glassRefreshing: false
                opacity: glassRefreshing ? 0 : 1
                Behavior on opacity { NumberAnimation { duration: 80; easing.type: Easing.OutCubic } }

                property string pop: ""          // "", apple, app, file, edit, view, window, help, cc, cal
                property real menuX: 0
                property var popAnchor: ({})
                function setPopAnchor(name, x) {
                    var a = {};
                    for (var k in popAnchor) a[k] = popAnchor[k];
                    a[name] = x;
                    popAnchor = a;
                }
                function anchorFor(name) {
                    var v = popAnchor[name];
                    if (v !== undefined && v !== null) return v;
                    // never let a right-side popover fall back to x = 0 (which would flash it by the logo)
                    return name === "menu" ? 0 : ui.width;
                }
                property var menuModel: []
                property string armed: ""
                property int calYear: 2026
                property int calMonth: 0
                property bool ccEdit: false         // Control Center is in "Edit Controls" mode
                property var trayItem: null         // SystemTrayItem whose menu is open in the tray popover
                property var trayStack: []          // submenu path (QsMenuEntry objects) inside that menu
                Timer { interval: 400; repeat: true; running: ui.pop === "vol"; onTriggered: root.audioTick++ }
                // brightness poll: safety net for changes made outside the shell (rare) - fn keys
                // announce themselves via the brightnessosd IPC handler and the control-center
                // slider drives the value itself. Slow 5s baseline, fast while the Display tile
                // is on screen; was a `brightnessctl -m` spawn every 850ms, forever.
                Timer { interval: ui.pop === "cc" ? 850 : 5000; repeat: true; running: true; onTriggered: root.refreshBrightness() }
                readonly property bool toastScreen: Quickshell.screens.length === 1 || (Hyprland.focusedMonitor !== null && Hyprland.focusedMonitor.name === win.modelData.name)
                readonly property bool toastsShown: toastScreen && notifToasts.count > 0

                function openTray(item, x) {
                    if (!item || !item.hasMenu) return;
                    if (pop === "tray" && trayItem === item) { pop = ""; return; }
                    trayStack = [];
                    trayItem = item;
                    menuX = x;
                    setPopAnchor("tray", x);
                    pop = "tray";
                }

                function wifiPick(n) {
                    if (n.inUse) { root.disconnectWifi(); return; }
                    if (root.wifiBusy !== "") return;
                    if (n.secure && !n.saved) {
                        pop = "";
                        root.wifiAskPassword(n.ssid);
                        return;
                    }
                    root.connectWifi(n.ssid, "");
                }
                Timer {
                    interval: 4000; repeat: true
                    running: ui.pop === "wifi"
                    onTriggered: root.scanWifi()
                }

                // Spotlight state
                property string spMode: "home"          // home | actions | apps
                property string spQuery: ""
                property string spHoverLabel: ""
                property int spSel: 0
                property var spExpanded: ({})
                property bool clipMenu: false           // the round "..." menu of the Clipboard panel
                property bool spCalm: false             // Spotlight was opened by the clipboard / emoji shortcut: plain fade, no springy pop
                property bool spReqCalm: false
                property int emCat: 0                   // emoji category tab (0 = recents)
                property bool spHover: false            // spSel was just changed by the pointer, so lists must not scroll to it
                property var spMenuEntry: null         // app the Spotlight right-click mini menu is open for; null = menu closed
                property real spMenuX: 0               // where the menu was opened (spot-local coordinates)
                property real spMenuY: 0
                readonly property int emCols: 12
                readonly property bool spFull: spMode === "apps" || spMode === "clip" || spMode === "emoji"
                property var spResults: {
                    var rev = root.spHiddenRev;   // direct read at binding level: hiding/showing an app re-filters the results instantly
                    if (spMode === "actions") return root.actionItems(spQuery);
                    if (spMode === "clip") return root.clipFiltered(spQuery);
                    if (spMode === "emoji") return root.emojiItems(spQuery, emCat);
                    return spQuery.trim() === "" ? [] : root.homeItems(spQuery);
                }

                function spSetMode(m) {
                    spMode = m; spQuery = ""; spHoverLabel = ""; spSel = 0; armed = ""; clipMenu = false;
                    spInput.text = ""; appsInput.text = ""; clipInput.text = ""; emojiInput.text = "";
                    if (m === "clip") root.clipRefresh();
                    if (m === "emoji") emCat = root.emojiRecent.length > 0 ? 0 : 1;
                    spFocusTimer.restart();
                }
                function spEscape() {
                    if (clipMenu) clipMenu = false;
                    else if (spQuery !== "") { spInput.text = ""; appsInput.text = ""; clipInput.text = ""; emojiInput.text = ""; spQuery = ""; }
                    else if (spMode !== "home") spSetMode("home");
                    else pop = "";
                }
                function spMove(d) {
                    var n = spResults.length;
                    if (n > 0) spSel = (Math.min(spSel, n - 1) + d + n) % n;
                }
                function spActivate(i) {
                    var it = spResults[i];
                    if (!it) return;
                    if (it.confirm === true && armed !== it.title) { armed = it.title; return; }
                    pop = "";
                    if (it.run) it.run();
                }
                function spEnter() {
                    if (spMode === "apps") {
                        var r = root.searchApps(spQuery);
                        if (r.length > 0) { pop = ""; root.launchApp(r[0]); }
                    } else if (spMode === "emoji") {
                        var em = spResults[Math.min(spSel, spResults.length - 1)];
                        if (em) { pop = ""; root.emojiPick(em); }
                    } else spActivate(Math.min(spSel, spResults.length - 1));
                }
                function spKey(ev) {
                    var k = ev.key, n = spResults.length;
                    if (k === Qt.Key_Escape) { if (ui.spMenuEntry) ui.spMenuEntry = null; else spEscape(); ev.accepted = true; }
                    else if (spMode === "emoji" && (k === Qt.Key_Left || k === Qt.Key_Right || k === Qt.Key_Up || k === Qt.Key_Down)) {
                        var d = k === Qt.Key_Left ? -1 : (k === Qt.Key_Right ? 1 : (k === Qt.Key_Up ? -emCols : emCols));
                        if (n > 0) spSel = Math.max(0, Math.min(n - 1, Math.min(spSel, n - 1) + d));
                        ev.accepted = true;
                    }
                    else if (spMode === "emoji" && (k === Qt.Key_Tab || k === Qt.Key_Backtab)) {
                        if (spQuery.trim() === "") { emCat = (emCat + (k === Qt.Key_Tab ? 1 : 9)) % 10; spSel = 0; }
                        ev.accepted = true;
                    }
                    else if (k === Qt.Key_Down) { spMove(1); ev.accepted = true; }
                    else if (k === Qt.Key_Up) { spMove(-1); ev.accepted = true; }
                    else if (spMode === "clip" && k === Qt.Key_Delete) {
                        if (n > 0) root.clipDelete(spResults[Math.min(spSel, n - 1)]);
                        ev.accepted = true;
                    }
                    else if (k === Qt.Key_Return || k === Qt.Key_Enter) {
                        if (spMode === "clip" && (ev.modifiers & Qt.ShiftModifier) && n > 0) {
                            var it = spResults[Math.min(spSel, n - 1)];
                            pop = "";
                            root.clipPick(it, false);       // Shift+Return: copy only, don't paste
                        } else spEnter();
                        ev.accepted = true;
                    }
                }
                function spToggleSection(name) {
                    var o = {};
                    for (var k in spExpanded) o[k] = spExpanded[k];
                    o[name] = !o[name];
                    spExpanded = o;
                }
                // open the right-click mini menu for an app; the position is the pointer in
                // fromItem's coordinates, mapped into this item's space for anchoring
                function spOpenAppMenu(entry, fromItem, fx, fy) {
                    if (!entry) return;
                    var p = fromItem.mapToItem(spot, fx, fy);
                    ui.spMenuEntry = entry;
                    ui.spMenuX = p.x;
                    ui.spMenuY = p.y;
                }
                // gutter for check marks when any entry of the open menu has one
                readonly property bool menuLead: {
                    for (var i = 0; i < menuModel.length; i++) if (menuModel[i].checked !== undefined) return true;
                    return false;
                }
                Connections {
                    target: root
                    function onActiveWinChanged() { if (ui.isMenu) ui.menuModel = root.menuModelFor(ui.pop); }
                }
                // bounding box of all glass that is on screen right now (popovers, notification popups) + a refraction margin
                readonly property rect glassRect: {
                    var items = [menuPop, cc, cal, wifiPop, btPop, batPop, privPop, trayPop, notifPop, toastArea, remPop, remToastArea, volPop, kbPop, levelOsd, findBar], x0 = 1e9, y0 = 1e9, x1 = -1e9, y1 = -1e9, any = false;
                    for (var i = 0; i < items.length; i++) {
                        var it = items[i];
                        if (!it.visible) continue;
                        any = true;
                        x0 = Math.min(x0, it.x); y0 = Math.min(y0, it.y); x1 = Math.max(x1, it.x + it.width); y1 = Math.max(y1, it.y + it.height);
                    }
                    return any ? Qt.rect(x0 - 64, y0 - 64, x1 - x0 + 128, y1 - y0 + 128) : Qt.rect(0, 0, 0, 0);
                }
                // true while any Liquid Glass surface is on screen (bar popovers, Spotlight, switcher, wallpaper picker).
                // The glass backdrops refresh their capture only while this is false, so they never capture the shell itself.
                readonly property bool glassOnScreen: glassRect.width > 0 || spotWin.visible || swWin.visible || wpWin.visible
                readonly property bool isMenu: ["apple", "app", "file", "edit", "view", "window", "help"].indexOf(pop) >= 0
                readonly property bool anyVisible: menuPop.visible || cc.visible || cal.visible || wifiPop.visible || btPop.visible || batPop.visible || privPop.visible || trayPop.visible || notifPop.visible || toastArea.visible || remPop.visible || remToastArea.visible || volPop.visible || kbPop.visible
                onAnyVisibleChanged: root.popCount += (anyVisible ? 1 : -1)
                onPopChanged: {
                    armed = "";
                    spHoverLabel = "";
                    if (pop !== "" && root.findOpen) root.cancelFind();
                    if (pop !== "cc") ccEdit = false;
                    root.notifOpen = (pop === "notif");
                    if (root.notifOpen) root.notifUnread = 0;
                    root.remOpen = (pop === "rem");
                    if (pop === "rem") root.remResetDraft();
                    if (pop === "wifi") { root.wifiError = ""; root.scanWifi(); root.refreshConnections(); }
                    root.cfPopOpen = (pop === "bat");
                    if (pop === "bat") { root.cpufreqProbe(); root.refreshBatteryExtras(); }
                    if (pop === "spot") {
                        spMode = "home"; spQuery = ""; spSel = 0; spExpanded = ({}); clipMenu = false;
                        spMenuEntry = null;
                        spInput.text = ""; appsInput.text = ""; clipInput.text = ""; emojiInput.text = "";
                        spFocusTimer.restart();
                    }
                }
                Connections {
                    target: root
                    function onSpotRequestChanged() {
                        var fm = Hyprland.focusedMonitor;
                        if (!(!fm || fm.name === win.modelData.name || Quickshell.screens.length === 1)) return;
                        var want = root.spotWant;
                        if (ui.pop === "spot") {
                            if (want === "home" || want === ui.spMode) ui.pop = "";    // same key again closes it
                            else ui.spSetMode(want);
                        } else {
                            ui.spReqCalm = (want === "clip" || want === "emoji");
                            ui.openPop("spot", 0);
                            if (want !== "home") ui.spSetMode(want);
                        }
                    }
                    function onRemRequestChanged() {
                        var fm = Hyprland.focusedMonitor;
                        if (!(!fm || fm.name === win.modelData.name || Quickshell.screens.length === 1)) return;
                        if (!root.remWantShow) { if (ui.pop === "rem") ui.pop = ""; return; }
                        if (ui.pop !== "rem") ui.openPop("rem", 0);
                    }
                }

                function openPop(name, x) {
                    if (pop === name) { pop = ""; return; }
                    if (name === "spot") { spCalm = spReqCalm; spReqCalm = false; }
                    menuX = x;
                    setPopAnchor(["apple", "app", "file", "edit", "view", "window", "help"].indexOf(name) >= 0 ? "menu" : name, x);
                    if (["apple", "app", "file", "edit", "view", "window", "help"].indexOf(name) >= 0) root.refreshActive();
                    if (["apple", "app", "file", "edit", "view", "window", "help"].indexOf(name) >= 0) menuModel = root.menuModelFor(name);
                    if (name === "cal") { var d = new Date(); calYear = d.getFullYear(); calMonth = d.getMonth(); }
                    pop = name;
                }
                function hoverPop(name, x) {
                    if (!isMenu || name === pop) return;
                    menuX = x;
                    setPopAnchor("menu", x);
                    menuModel = root.menuModelFor(name);
                    pop = name;
                }
                function calCells() {
                    var first = new Date(calYear, calMonth, 1);
                    var off = (first.getDay() - (root.weekStartsMonday ? 1 : 0) + 7) % 7;
                    var today = new Date(), out = [];
                    for (var i = 0; i < 42; i++) {
                        var d = new Date(calYear, calMonth, 1 - off + i);
                        out.push({ n: d.getDate(), cur: d.getMonth() === calMonth,
                                   today: d.getFullYear() === today.getFullYear() && d.getMonth() === today.getMonth() && d.getDate() === today.getDate() });
                    }
                    return out;
                }
                function shiftMonth(delta) {
                    var d = new Date(calYear, calMonth + delta, 1);
                    calYear = d.getFullYear(); calMonth = d.getMonth();
                }
                readonly property var calData: { clock.date; return calCells(); }

                // ── Liquid Glass backdrop: wallpaper + one screen capture behind the popovers, in screen coordinates ──
                // This used to compose the desktop from one live toplevel capture per window. On Hyprland 0.57.x those
                // captures die ("Ending recording due to screencopy failure") when a captured window closes, which took
                // the whole shell down, and hidden special-workspace windows could leak into the glass. A single output /
                // monitor capture only contains what is actually composited on that monitor, so closed and hidden windows
                // simply disappear from it instead of breaking the capture. Frames are refreshed only while no glass is
                // visible anywhere (see ui.glassOnScreen), then frozen, so the glass never refracts the shell's own panels.
                Loader {
                    id: glassBackdrop
                    active: root.liquidActive
                    sourceComponent: backdropComp
                    onLoaded: item.hostShown = true
                }
                // keeps the (otherwise unseen) backdrop rendering so its capture stays valid; draws one 1%-opaque pixel
                ShaderEffectSource {
                    sourceItem: glassBackdrop.item
                    hideSource: true
                    live: true
                    width: 1; height: 1
                    opacity: 0.01
                    sourceRect: Qt.rect(0, 0, 1, 1)
                }
                Component {
                    id: backdropComp
                    Item {
                        id: bd
                        property bool hostShown: true      // false while the window hosting this backdrop is hidden (set by its Loader)
                        readonly property bool glassOnScreen: ui.glassOnScreen
                        property bool armed: true          // false for one event loop turn to rebuild a dead capture context
                        property bool gotFrame: false      // a context that has produced at least one frame is worth rearming
                        x: 0; y: 0
                        width: win.modelData.width
                        height: win.modelData.height

                        // placeholder until the first capture arrives: deliberately colourful so a failure is obvious
                        Rectangle {
                            anchors.fill: parent
                            gradient: Gradient {
                                orientation: Gradient.Horizontal
                                GradientStop { position: 0.0; color: "#2f6bff" }
                                GradientStop { position: 0.5; color: "#b44cff" }
                                GradientStop { position: 1.0; color: "#ff8a3d" }
                            }
                        }
                        Image {
                            anchors.fill: parent
                            visible: status === Image.Ready
                            source: root.fileUrl(root.wallpaperFor(win.modelData.name))
                            fillMode: Image.PreserveAspectCrop
                            asynchronous: true
                            sourceSize.width: bd.width
                            smooth: true
                        }

                        ScreencopyView {
                            id: sv
                            anchors.fill: parent
                            // One capture of the whole output. Monitor captures do not die when a window closes and never
                            // contain hidden workspaces / the scratchpad, unlike the per-toplevel captures this replaced.
                            captureSource: (bd.hostShown && bd.armed) ? win.modelData : null
                            live: false
                            onCaptureSourceChanged: {
                                bd.gotFrame = false;
                                if (captureSource !== null) grace.restart();   // let the new context deliver its first frame
                            }
                            onHasContentChanged: {
                                if (hasContent) bd.gotFrame = true;
                                else if (bd.gotFrame) rearm.restart();         // a failed capture destroyed the context
                            }
                        }

                        // Single captures. While some glass is on screen the frame is frozen; while nothing is visible it is
                        // refreshed periodically, so the next popover opens on current pixels. Skipped during screen sharing.
                        Timer {
                            id: tick
                            // slightly different phase per backdrop: never start several monitor captures in the same instant
                            interval: (root.glassRealtime ? 500 : 1500) + Math.round(Math.random() * 300)
                            repeat: true
                            // paused while windows churn and during screen recording / sharing; the last frame stays visible
                            running: bd.hostShown && !bd.glassOnScreen && !root.captureHeld && !root.captureQuiet
                                     && sv.captureSource !== null
                            onTriggered: {
                                if (sv.hasContent) { if (typeof sv.captureFrame === "function") sv.captureFrame(); }
                                else if (!grace.running) rearm.restart();
                            }
                        }
                        // A stopped / failed output capture leaves a context-less view that rejects every captureFrame().
                        // Detach the source for one turn and attach it again to build a fresh context.
                        Timer {
                            id: rearm
                            interval: bd.gotFrame ? 600 : 1600
                            onTriggered: { bd.armed = false; Qt.callLater(function () { bd.armed = true; }); }
                        }
                        // grace period before the watchdog may rebuild a context that has not delivered its first frame yet
                        Timer { id: grace; interval: 1200 }

                        // A workspace switch while a bar popover is open used to leave the frozen capture
                        // showing the previous workspace ("lag" until the menu was closed and reopened).
                        // Refresh it in place: hide ALL shell glass (bar + popovers here, and the Spotlight /
                        // switcher / wallpaper-picker overlays, which fade via ui.glassRefreshing too) for a
                        // moment, grab two clean frames of the new workspace, then show the glass again on
                        // top of the second one. The hide is delayed past the start of the workspace slide,
                        // which runs ~700 ms ("slidefade"), so the second frame lands after it is fully done —
                        // macOS hides the menu bar while switching Spaces as well.
                        Connections {
                            target: root
                            function onGlassRefreshRevChanged() { bd.refreshForWorkspace(); }
                        }
                        function refreshForWorkspace() {
                            if (!bd.hostShown || root.captureHeld || root.captureQuiet) return;
                            if (ui.glassRect.width <= 0 || sv.captureSource === null) return;
                            wsRefreshDelay.restart();
                        }
                        Timer {
                            id: wsRefreshDelay
                            interval: 180
                            onTriggered: {
                                // the popover may have been closed during the delay: don't
                                // hide the shell for nothing
                                if (!bd.hostShown || root.captureHeld || root.captureQuiet) return;
                                if (ui.glassRect.width <= 0 || sv.captureSource === null) return;
                                ui.glassRefreshing = true; wsShot.restart(); wsShot2.restart(); wsRestore.restart();
                            }
                        }
                        Timer {
                            id: wsShot
                            // after the 80 ms fade-out has fully finished: the frame must not catch the shell half-faded
                            interval: 170
                            onTriggered: if (sv.hasContent && typeof sv.captureFrame === "function") sv.captureFrame();
                        }
                        // the second grab lands ~1 s after the switch: past any workspace slide animation,
                        // so the final refraction is the settled new workspace, never a mid-slide frame
                        Timer {
                            id: wsShot2
                            interval: 760
                            onTriggered: if (sv.hasContent && typeof sv.captureFrame === "function") sv.captureFrame();
                        }
                        Timer {
                            id: wsRestore
                            interval: 900
                            onTriggered: ui.glassRefreshing = false;
                        }

                        // the last glass just closed: grab a fresh frame so the next popover is not one refresh interval stale
                        onGlassOnScreenChanged: {
                            if (!glassOnScreen && bd.hostShown && !root.captureHeld && !root.captureQuiet) refreshSoon.restart();
                        }
                        Timer {
                            id: refreshSoon
                            interval: 300 + Math.round(Math.random() * 300)
                            onTriggered: if (sv.hasContent && typeof sv.captureFrame === "function") sv.captureFrame();
                        }
                    }
                }

                Item {
                    id: maskItem
                    x: 0; y: 0
                    width: ui.width
                    height: (ui.pop !== "" && ui.pop !== "spot") ? ui.height : root.barHeight
                }

                // click-away layer (under the popovers and the bar)
                MouseArea {
                    anchors.fill: parent
                    z: 5
                    visible: ui.pop !== "" && ui.pop !== "spot"
                    acceptedButtons: Qt.AllButtons
                    onPressed: ui.pop = ""
                }

                // ═════════ Edit → Find… (find field) ═════════
                // A small Liquid Glass field under the menu bar. Return sends Ctrl+F and the query to
                // the application that was focused when Edit was opened; Escape closes it.
                // The layer's input mask must only reserve this area while the field is visible,
                // otherwise a closed find bar would swallow clicks in the top centre of the screen.
                Item {
                    id: findMask
                    x: findBar.x; y: findBar.y
                    width: root.findOpen ? findBar.width : 0
                    height: root.findOpen ? findBar.height : 0
                }
                Item {
                    id: findBar
                    z: 20
                    width: Math.min(460, ui.width - 40)
                    height: 46
                    x: (ui.width - width) / 2
                    y: root.barHeight + 8
                    visible: opacity > 0
                    opacity: root.findOpen ? 1 : 0
                    scale: root.findOpen ? 1 : 0.96
                    transformOrigin: Item.Top
                    Behavior on opacity { NumberAnimation { duration: 140; easing.type: Easing.OutCubic } }
                    Behavior on scale { NumberAnimation { duration: 180; easing.type: Easing.OutCubic } }

                    LGlass {
                        anchors.fill: parent
                        backdrop: glassBackdrop.item
                        shaderUrl: root.glassShaderUrl
                        liquid: root.liquidActive
                        dark: root.darkMode
                        bx: findBar.x; by: findBar.y
                        cornerR: 23
                        tint: root.glassOpacity
                        thickness: 22
                        strength: 0.7 * root.glassLiquid
                        rim: root.glassRim
                        grain: root.glassGrain
                        blur: root.glassBlur
                        debug: root.glassDebug
                        onShaderError: root.glassState = "failed"
                    }
                    // swallow clicks inside the field so they never reach the desktop
                    MouseArea { anchors.fill: parent }
                    Glyph {
                        x: 16; anchors.verticalCenter: parent.verticalCenter
                        width: 18; height: 18
                        kind: "search"; color: pal.fg2
                    }
                    Text {
                        x: 44
                        anchors.verticalCenter: parent.verticalCenter
                        visible: findInput.text === ""
                        text: root.appName !== "" ? "Find in " + root.appName : "Find…"
                        color: pal.fg3
                        font.family: pal.fam; font.pixelSize: 15
                    }
                    TextInput {
                        id: findInput
                        x: 44
                        width: parent.width - 44 - 44
                        anchors.verticalCenter: parent.verticalCenter
                        clip: true
                        color: pal.fg
                        selectionColor: root.accent
                        selectedTextColor: "white"
                        font.family: pal.fam; font.pixelSize: 15
                        onTextChanged: if (root.findOpen) root.findQuery = text
                        Keys.onPressed: event => {
                            if (event.key === Qt.Key_Escape) { root.cancelFind(); event.accepted = true; }
                            else if (event.key === Qt.Key_Return || event.key === Qt.Key_Enter) { root.submitFind(); event.accepted = true; }
                        }
                    }
                    // close
                    Item {
                        anchors.right: parent.right; anchors.rightMargin: 8
                        anchors.verticalCenter: parent.verticalCenter
                        width: 26; height: 26
                        Rectangle {
                            anchors.fill: parent; radius: width / 2
                            color: Qt.rgba(1, 1, 1, findCloseMa.containsMouse ? 0.18 : 0.10)
                        }
                        Glyph {
                            anchors.centerIn: parent
                            width: 15; height: 15
                            kind: "close"; color: pal.fg2
                        }
                        MouseArea {
                            id: findCloseMa
                            anchors.fill: parent
                            hoverEnabled: true
                            cursorShape: Qt.PointingHandCursor
                            onClicked: root.cancelFind()
                        }
                    }
                    Timer {
                        id: findFocus
                        interval: 60
                        onTriggered: findInput.forceActiveFocus()
                    }
                    Connections {
                        target: root
                        function onFindOpenChanged() {
                            if (root.findOpen) {
                                findInput.text = "";
                                root.findQuery = "";
                                findFocus.restart();
                            } else {
                                findInput.text = "";
                                root.findQuery = "";
                            }
                        }
                    }
                }

                // Hardware-key feedback (volume / brightness): a Liquid Glass capsule at the top right, a little below the
                // menu bar like macOS Tahoe. It refracts the live backdrop through the same shader as the popovers.
                Item {
                    id: levelOsd
                    z: 1000
                    width: 256; height: 67
                    x: ui.width - width - 22
                    y: root.barHeight + 14
                    visible: ui.toastScreen && opacity > 0
                    opacity: root.osdVisible ? 1 : 0
                    scale: root.osdVisible ? 1 : 0.94
                    transformOrigin: Item.TopRight
                    Behavior on opacity { NumberAnimation { duration: 160 } }
                    Behavior on scale { NumberAnimation { duration: 200; easing.type: Easing.OutCubic } }
                    LGlass {
                        anchors.fill: parent
                        backdrop: glassBackdrop.item
                        shaderUrl: root.glassShaderUrl
                        liquid: root.liquidActive
                        dark: root.darkMode
                        bx: levelOsd.x; by: levelOsd.y
                        cornerR: height / 2
                        tint: root.glassOpacity
                        thickness: 22
                        strength: 0.8 * root.glassLiquid
                        rim: root.glassRim
                        grain: root.glassGrain
                        blur: root.glassBlur
                        debug: root.glassDebug
                        onShaderError: root.glassState = "failed"
                    }
                    Glyph {
                        x: 20; anchors.verticalCenter: parent.verticalCenter
                        width: 24; height: 24
                        kind: root.osdKind === "brightness" ? "sun" : "speaker"
                        level: root.osdKind === "brightness" ? 3 : (root.osdValue < 0.34 ? 1 : (root.osdValue < 0.67 ? 2 : 3))
                        color: "white"
                    }
                    // segmented level bar: bright segments are filled, the rest are dim
                    Row {
                        id: osdBar
                        x: 62; anchors.verticalCenter: parent.verticalCenter
                        readonly property int n: 22
                        readonly property real segW: (levelOsd.width - 62 - 24 - (n - 1) * 3) / n
                        spacing: 3
                        Repeater {
                            model: osdBar.n
                            Rectangle {
                                required property int index
                                width: osdBar.segW; height: 4; radius: 2
                                color: "white"
                                // partial last segment fades proportionally
                                opacity: Math.max(0.28, Math.min(1, root.osdValue * osdBar.n - index) * 0.95)
                                Behavior on opacity { NumberAnimation { duration: 90 } }
                            }
                        }
                    }
                }
                // ═════════ the bar itself ═════════
                Rectangle {
                    id: barBg
                    z: 20
                    x: 0; y: 0
                    width: ui.width
                    height: root.barHeight
                    color: "transparent"      // Tahoe: the bar is fully clear, no fill and no border on any side
                    MouseArea { anchors.fill: parent; onClicked: ui.pop = "" }

                    // ── left: Apple menu + app menus ──
                    Row {
                        id: leftRow
                        x: 8
                        height: 28
                        anchors.verticalCenter: parent.verticalCenter
                        transformOrigin: Item.Left
                        scale: root.barWidgetScale
                        Repeater {
                            model: root.menuTitles.filter(function (item) {
                                return item.id === "apple" ? root.barWidgetEnabled("appleMenu") : root.barWidgetEnabled("appMenus");
                            })
                            delegate: Item {
                                id: mt
                                required property var modelData
                                readonly property bool open: ui.pop === modelData.id
                                width: modelData.id === "apple" ? 30 : tl.implicitWidth + root.menuTitleHPad * 2
                                height: 28
                                Rectangle {
                                    anchors.centerIn: parent
                                    width: parent.width - 2
                                    height: parent.height - 6
                                    radius: 6
                                    color: mt.open ? pal.hover : "transparent"
                                }
                                Glyph {
                                    visible: mt.modelData.id === "apple" && root.barLogoMode === "arch"
                                    anchors.centerIn: parent
                                    width: 15; height: 15
                                    kind: "arch"
                                    color: pal.fg
                                }
                                Image {
                                    visible: mt.modelData.id === "apple" && root.barLogoMode === "apple"
                                    anchors.centerIn: parent
                                    width: 15; height: 15
                                    source: root.darkMode ? Qt.resolvedUrl("apple-logo-white.svg") : Qt.resolvedUrl("apple-logo-black.svg")
                                    sourceSize: Qt.size(128, 160)
                                    fillMode: Image.PreserveAspectFit
                                    smooth: true
                                    mipmap: true
                                }
                                Image {
                                    id: customBarLogo
                                    visible: mt.modelData.id === "apple" && root.barLogoMode === "custom" && root.barCustomLogoUrl !== ""
                                    anchors.centerIn: parent
                                    width: 17; height: 17
                                    source: root.barCustomLogoUrl
                                    sourceSize: Qt.size(64, 64)
                                    fillMode: Image.PreserveAspectFit
                                    smooth: true
                                    mipmap: true
                                }
                                Glyph {
                                    visible: mt.modelData.id === "apple" && root.barLogoMode === "custom"
                                             && (root.barCustomLogoUrl === "" || customBarLogo.status === Image.Error)
                                    anchors.centerIn: parent
                                    width: 15; height: 15
                                    kind: "arch"
                                    color: pal.fg
                                }
                                Row {
                                    id: tl
                                    visible: mt.modelData.id !== "apple"
                                    anchors.centerIn: parent
                                    spacing: root.menuTitleSpacing
                                    Text {
                                        text: mt.modelData.label
                                        color: pal.fg
                                        font.family: pal.fam
                                        font.pixelSize: 13
                                        font.weight: mt.modelData.bold ? Font.Bold : Font.Normal
                                    }
                                    Text {
                                        visible: mt.modelData.suffix !== undefined && mt.modelData.suffix !== ""
                                        text: mt.modelData.suffix !== undefined ? mt.modelData.suffix : ""
                                        color: pal.fg
                                        font.family: pal.fam
                                        font.pixelSize: 13
                                        font.weight: mt.modelData.bold ? Font.Bold : Font.Normal
                                    }
                                }
                                MouseArea {
                                    anchors.fill: parent
                                    hoverEnabled: true
                                    onClicked: ui.openPop(mt.modelData.id, mt.mapToItem(ui, 0, 0).x)
                                    onEntered: ui.hoverPop(mt.modelData.id, mt.mapToItem(ui, 0, 0).x)
                                }
                            }
                        }
                    }

                    // ── right: tray, status items, control center, clock ──
                    Item {
                        id: rightRow
                        anchors.right: parent.right
                        anchors.rightMargin: 6
                        anchors.verticalCenter: parent.verticalCenter
                        height: 28
                        width: trayRow.width + rightRow.builtinWidth()
                        transformOrigin: Item.Right
                        scale: root.barWidgetScale
                        property string dragId: ""

                        function rightItem(id) {
                            if (id === "bluetooth") return btBtn;
                            if (id === "volume") return volBtn;
                            if (id === "keyboard") return kbBtn;
                            if (id === "battery") return batBtn;
                            if (id === "caffeine") return caffBtn;
                            if (id === "reminders") return remBtn;
                            if (id === "notifications") return bellBtn;
                            if (id === "wifi") return wifiBtn;
                            if (id === "search") return searchBtn;
                            if (id === "controlCenter") return ccBtn;
                            if (id === "privacy") return privBtn;
                            if (id === "clock") return clockBtn;
                            return null;
                        }
                        function builtinWidth() {
                            var n = 0;
                            for (var i = 0; i < root.rightOrder.length; i++) {
                                var it = rightRow.rightItem(root.rightOrder[i]);
                                if (it) n += it.width;
                            }
                            return n;
                        }
                        function iconX(id) {
                            var x = 0;
                            for (var i = 0; i < root.rightOrder.length; i++) {
                                var rid = root.rightOrder[i];
                                if (rid === id) return x;
                                var it = rightRow.rightItem(rid);
                                if (it) x += it.width;
                            }
                            return x;
                        }
                        function slotX(id) { return trayRow.width + rightRow.iconX(id); }
                        function beginDrag(id) { dragId = id; }
                        function dragTo(id, sceneX) {
                            if (dragId !== id) return;
                            var localX = rightRow.mapFromItem(null, sceneX, 0).x;
                            var order = root.rightOrder;
                            var from = order.indexOf(id);
                            if (from < 0) return;
                            // insertion index in the current row, then compensate for removing the dragged icon
                            var x = trayRow.width, to = order.length;
                            for (var i = 0; i < order.length; i++) {
                                var it = rightRow.rightItem(order[i]);
                                var w = it ? it.width : 0;
                                if (localX < x + w / 2) { to = i; break; }
                                x += w;
                            }
                            if (to > from) to--;
                            to = Math.max(0, Math.min(order.length - 1, to));
                            if (to !== from) {
                                var arr = order.slice();
                                arr.splice(from, 1);
                                arr.splice(to, 0, id);
                                root.rightOrder = arr;
                            }
                            // follow the pointer, but keep the dragged icon inside the cluster so it
                            // cannot be flung across the screen when the pointer wanders off
                            var item = rightRow.rightItem(id);
                            if (item) {
                                var left = trayRow.width;
                                var right = trayRow.width + rightRow.builtinWidth() - item.width;
                                var want = Math.max(left, Math.min(right, localX - item.width / 2));
                                item.dragOffset = want - item.x;
                            }
                        }
                        function endDrag(id) {
                            if (dragId !== id) return;
                            var it = rightRow.rightItem(id);
                            if (it) it.dragOffset = 0;
                            dragId = "";
                        }

                        // The system tray stays at the left edge of the right cluster; the built-in
                        // status icons after it are the draggable, reorderable ones.
                        Row {
                            id: trayRow
                            height: 28
                            spacing: 0
                            // tray
                            Repeater {
                                model: root.showTray ? SystemTray.items : null
                                delegate: Item {
                                    id: tray
                                    required property var modelData
                                    readonly property bool trayIsEasyEffects:
                                        String(tray.modelData.id || "").toLowerCase().indexOf("easyeffects") >= 0
                                    readonly property bool trayHidden: tray.trayIsEasyEffects && !root.showEasyEffects
                                    width: tray.trayHidden ? 0 : 26
                                    height: 28
                                    visible: !tray.trayHidden

                                    // SystemTrayItem.icon is an image://icon/<name> URL. Quickshell
                                    // paints a magenta/black checkerboard for names missing from the
                                    // icon theme (Easy Effects' "dialog-information" attention icon is
                                    // one), so fall back to one of our own monochrome glyphs instead.
                                    readonly property string trayIconUrl: tray.modelData.icon || ""
                                    readonly property bool trayPathIcon: tray.trayIconUrl.indexOf("?path=") !== -1
                                    readonly property string trayIconName: {
                                        var p = "image://icon/";
                                        if (tray.trayIconUrl.indexOf(p) !== 0) return "";
                                        var rest = tray.trayIconUrl.substring(p.length);
                                        var q = rest.indexOf("?");
                                        return q < 0 ? rest : rest.substring(0, q);
                                    }
                                    readonly property bool trayIconKnown: tray.trayPathIcon ||
                                        (tray.trayIconName !== "" && Quickshell.hasThemeIcon(tray.trayIconName))
                                    readonly property string trayFallback: tray.trayIsEasyEffects
                                        ? "easyeffects" : "appstore"

                                    Rectangle {
                                        anchors.centerIn: parent
                                        width: parent.width - 2
                                        height: parent.height - 6
                                        radius: 6
                                        color: (ui.pop === "tray" && ui.trayItem === tray.modelData) ? pal.hover : "transparent"
                                    }
                                    Image {
                                        anchors.centerIn: parent
                                        width: 16; height: 16
                                        visible: tray.trayIconKnown
                                        source: tray.trayIconKnown ? tray.trayIconUrl : ""
                                        sourceSize: Qt.size(32, 32)
                                        fillMode: Image.PreserveAspectFit
                                        smooth: true
                                    }
                                    Glyph {
                                        anchors.centerIn: parent
                                        width: 15; height: 15
                                        visible: !tray.trayIconKnown
                                        kind: tray.trayFallback
                                        color: pal.fg
                                    }
                                    MouseArea {
                                        anchors.fill: parent
                                        acceptedButtons: Qt.LeftButton | Qt.RightButton | Qt.MiddleButton
                                        onClicked: mouse => {
                                            var p = tray.mapToItem(ui, 0, 0);
                                            if (mouse.button === Qt.RightButton || (mouse.button === Qt.LeftButton && tray.modelData.onlyMenu))
                                                ui.openTray(tray.modelData, p.x);
                                            else if (mouse.button === Qt.MiddleButton)
                                                tray.modelData.secondaryActivate();
                                            else
                                                tray.modelData.activate();
                                        }
                                    }
                                }
                            }
                        }

                        // Bluetooth has its own optional widget; it remains visible when the radio is off.
                        Item {
                            id: btBtn
                            x: rightRow.slotX("bluetooth")
                            property real dragOffset: 0
                            z: rightRow.dragId === "bluetooth" ? 50 : 0
                            scale: rightRow.dragId === "bluetooth" ? 1.08 : 1
                            transform: Translate { x: btBtn.dragOffset }
                            Behavior on scale { NumberAnimation { duration: 120; easing.type: Easing.OutCubic } }
                            visible: root.barWidgetEnabled("bluetooth")
                            width: root.barWidgetEnabled("bluetooth") ? 26 : 0; height: 28
                            Glyph { anchors.centerIn: parent; width: 15; height: 15; kind: "bluetooth"; color: root.btOn && root.btConnected > 0 ? pal.fg : pal.fg2 }
                            MouseArea { anchors.fill: parent; onClicked: { if (ui.pop === "bt") { ui.pop = ""; } else { root.btError = ""; root.startBtScan(); ui.openPop("bt", btBtn.mapToItem(ui, 0, 0).x); } } }
                            DragHandler {
                                target: null
                                xAxis.enabled: true
                                yAxis.enabled: false
                                acceptedButtons: Qt.LeftButton
                                onActiveChanged: {
                                    if (active) rightRow.beginDrag("bluetooth");
                                    else rightRow.endDrag("bluetooth");
                                }
                                onCentroidChanged: if (active) rightRow.dragTo("bluetooth", centroid.scenePosition.x)
                            }
                        }
                        // volume (opens a popover with just the volume slider)
                        Item {
                            id: volBtn
                            x: rightRow.slotX("volume")
                            property real dragOffset: 0
                            z: rightRow.dragId === "volume" ? 50 : 0
                            scale: rightRow.dragId === "volume" ? 1.08 : 1
                            transform: Translate { x: volBtn.dragOffset }
                            Behavior on scale { NumberAnimation { duration: 120; easing.type: Easing.OutCubic } }
                            visible: root.barWidgetEnabled("volume")
                            width: root.barWidgetEnabled("volume") ? 28 : 0; height: 28
                            Rectangle {
                                anchors.centerIn: parent
                                width: parent.width - 2; height: parent.height - 6; radius: 6
                                color: ui.pop === "vol" ? pal.hover : "transparent"
                            }
                            Glyph { anchors.centerIn: parent; width: 16; height: 16; kind: "speaker"; level: root.volLevel; color: pal.fg }
                            MouseArea {
                                anchors.fill: parent
                                onClicked: ui.openPop("vol", volBtn.mapToItem(ui, 0, 0).x + volBtn.width / 2)
                                onWheel: wheel => root.setVolume(root.volume + (wheel.angleDelta.y > 0 ? 0.03 : -0.03))
                            }
                            DragHandler {
                                target: null
                                xAxis.enabled: true
                                yAxis.enabled: false
                                acceptedButtons: Qt.LeftButton
                                onActiveChanged: {
                                    if (active) rightRow.beginDrag("volume");
                                    else rightRow.endDrag("volume");
                                }
                                onCentroidChanged: if (active) rightRow.dragTo("volume", centroid.scenePosition.x)
                            }
                        }
                        // keyboard layout: click = next layout, right-click = pick from a list, scroll = cycle
                        Item {
                            id: kbBtn
                            x: rightRow.slotX("keyboard")
                            property real dragOffset: 0
                            z: rightRow.dragId === "keyboard" ? 50 : 0
                            scale: rightRow.dragId === "keyboard" ? 1.08 : 1
                            transform: Translate { x: kbBtn.dragOffset }
                            Behavior on scale { NumberAnimation { duration: 120; easing.type: Easing.OutCubic } }
                            visible: root.barWidgetEnabled("keyboard") && root.kbLayouts.length !== 1
                            width: root.barWidgetEnabled("keyboard") && root.kbLayouts.length !== 1 ? 34 : 0; height: 28
                            Rectangle {
                                anchors.centerIn: parent
                                width: parent.width - 2; height: parent.height - 6; radius: 6
                                color: (ui.pop === "kb" || kbMouse.containsMouse) ? pal.hover : "transparent"
                            }
                            Text {
                                anchors.centerIn: parent
                                text: root.keyboardLayout
                                color: pal.fg
                                font.family: pal.fam; font.pixelSize: 12; font.weight: Font.DemiBold
                            }
                            MouseArea {
                                id: kbMouse
                                anchors.fill: parent
                                hoverEnabled: true
                                acceptedButtons: Qt.LeftButton | Qt.RightButton
                                onClicked: mouse => {
                                    if (mouse.button === Qt.RightButton) ui.openPop("kb", kbBtn.mapToItem(ui, 0, 0).x + kbBtn.width / 2);
                                    else root.cycleKeyboardLayout(1);
                                }
                                onWheel: wheel => root.cycleKeyboardLayout(wheel.angleDelta.y > 0 ? -1 : 1)
                            }
                            DragHandler {
                                target: null
                                xAxis.enabled: true
                                yAxis.enabled: false
                                acceptedButtons: Qt.LeftButton
                                onActiveChanged: {
                                    if (active) rightRow.beginDrag("keyboard");
                                    else rightRow.endDrag("keyboard");
                                }
                                onCentroidChanged: if (active) rightRow.dragTo("keyboard", centroid.scenePosition.x)
                            }
                        }
                        // battery
                        Item {
                            id: batBtn
                            x: rightRow.slotX("battery")
                            property real dragOffset: 0
                            z: rightRow.dragId === "battery" ? 50 : 0
                            scale: rightRow.dragId === "battery" ? 1.08 : 1
                            transform: Translate { x: batBtn.dragOffset }
                            Behavior on scale { NumberAnimation { duration: 120; easing.type: Easing.OutCubic } }
                            readonly property bool pctInside: root.showBatteryPercent && root.batteryPercentStyle === "inside"
                            readonly property bool pctBeside: root.showBatteryPercent && !pctInside
                            visible: root.hasBattery
                            width: root.hasBattery ? batRow.width + 14 : 0; height: 28
                            Rectangle {
                                anchors.centerIn: parent
                                width: parent.width - 2; height: parent.height - 6; radius: 6
                                color: batMouse.containsMouse || ui.pop === "bat" ? pal.hover : "transparent"
                            }
                            Row {
                                id: batRow
                                anchors.centerIn: parent
                                spacing: 5
                                Text {
                                    visible: batBtn.pctBeside
                                    anchors.verticalCenter: parent.verticalCenter
                                    text: root.batPct + "%"
                                    color: root.batPct <= 15 && !root.charging ? "#FF453A" : pal.fg
                                    font.family: pal.fam; font.pixelSize: 12
                                }
                                Item {
                                    anchors.verticalCenter: parent.verticalCenter
                                    width: batBtn.pctInside ? 41 : 25
                                    height: batBtn.pctInside ? 18 : 12
                                    Rectangle {
                                        id: bbody
                                        width: batBtn.pctInside ? 36 : 22
                                        height: batBtn.pctInside ? 18 : 12
                                        radius: batBtn.pctInside ? 4.5 : 3.5
                                        color: "transparent"
                                        border.width: 1
                                        border.color: pal.fg2
                                        readonly property color fillColor: root.charging ? "#30D158" : (root.batPct <= 15 ? "#FF453A" : pal.fg)
                                        Rectangle {
                                            id: bfill
                                            x: batBtn.pctInside ? 2 : 1.5
                                            y: batBtn.pctInside ? 2 : 1.5
                                            width: Math.max(2, (bbody.width - (batBtn.pctInside ? 4 : 3)) * Math.min(1, root.batPct / 100))
                                            height: bbody.height - (batBtn.pctInside ? 4 : 3)
                                            radius: batBtn.pctInside ? 2.5 : 2
                                            color: bbody.fillColor
                                        }
                                        // percentage inside the icon: two-tone text so it stays legible
                                        // over the filled part (contrasting colour) and the empty part (pal.fg)
                                        Text {
                                            id: bpctBase
                                            visible: batBtn.pctInside
                                            anchors.centerIn: bbody
                                            text: root.batPct + "%"
                                            color: pal.fg
                                            font.family: pal.fam
                                            font.pixelSize: 11
                                            font.weight: Font.DemiBold
                                        }
                                        Item {
                                            visible: batBtn.pctInside
                                            x: bfill.x; y: 0
                                            width: bfill.width; height: bbody.height
                                            clip: true
                                            Text {
                                                x: bpctBase.x - parent.x
                                                y: bpctBase.y
                                                text: bpctBase.text
                                                color: {
                                                    var c = bbody.fillColor;
                                                    var lum = 0.299 * c.r + 0.587 * c.g + 0.114 * c.b;
                                                    return lum > 0.5 ? "#111111" : "#FFFFFF";
                                                }
                                                font.family: pal.fam
                                                font.pixelSize: bpctBase.font.pixelSize
                                                font.weight: bpctBase.font.weight
                                            }
                                        }
                                    }
                                    Rectangle {
                                        x: batBtn.pctInside ? 37 : 23
                                        y: batBtn.pctInside ? 5.5 : 4
                                        width: batBtn.pctInside ? 3 : 2
                                        height: batBtn.pctInside ? 7 : 4
                                        radius: 1; color: pal.fg2
                                    }
                                    Glyph {
                                        visible: root.charging && !batBtn.pctInside
                                        anchors.centerIn: bbody
                                        width: 9; height: 9
                                        kind: "bolt"
                                        color: pal.dark ? "#111" : "#fff"
                                    }
                                }
                            }
                            MouseArea {
                                id: batMouse
                                anchors.fill: parent
                                hoverEnabled: true
                                cursorShape: Qt.PointingHandCursor
                                onClicked: { root.cpufreqProbe(); root.refreshBatteryExtras(); ui.openPop("bat", batBtn.mapToItem(ui, 0, 0).x + batBtn.width / 2); }
                            }
                            DragHandler {
                                target: null
                                xAxis.enabled: true
                                yAxis.enabled: false
                                acceptedButtons: Qt.LeftButton
                                onActiveChanged: {
                                    if (active) rightRow.beginDrag("battery");
                                    else rightRow.endDrag("battery");
                                }
                                onCentroidChanged: if (active) rightRow.dragTo("battery", centroid.scenePosition.x)
                            }
                        }
                        // Caffeine: opt-in coffee cup in the status cluster. Click toggles the same state
                        // as the Control Center's Keep Awake tile (systemd-inhibit), so the two stay in sync.
                        Item {
                            id: caffBtn
                            x: rightRow.slotX("caffeine")
                            property real dragOffset: 0
                            z: rightRow.dragId === "caffeine" ? 50 : 0
                            scale: rightRow.dragId === "caffeine" ? 1.08 : 1
                            transform: Translate { x: caffBtn.dragOffset }
                            Behavior on scale { NumberAnimation { duration: 120; easing.type: Easing.OutCubic } }
                            visible: root.barWidgetEnabled("caffeine")
                            width: root.barWidgetEnabled("caffeine") ? 28 : 0
                            height: 28

                            // subtle macOS-style active state: a quiet warm capsule, no halo or breathing
                            Rectangle {
                                anchors.centerIn: parent
                                width: parent.width - 4; height: parent.height - 6; radius: 6
                                color: root.keepAwake
                                       ? (caffMouse.containsMouse ? Qt.rgba(1.0, 0.624, 0.039, 0.21) : Qt.rgba(1.0, 0.624, 0.039, 0.11))
                                       : (caffMouse.containsMouse ? pal.hover : "transparent")
                                border.width: root.keepAwake ? 1 : 0
                                border.color: Qt.rgba(1.0, 0.624, 0.039, 0.22)
                                Behavior on color { ColorAnimation { duration: 180 } }
                            }
                            Glyph {
                                anchors.centerIn: parent
                                width: 16; height: 16
                                kind: "coffee"
                                color: root.keepAwake ? (pal.dark ? "#FFB340" : "#B86E00") : pal.fg2
                                Behavior on color { ColorAnimation { duration: 200 } }
                            }
                            MouseArea {
                                id: caffMouse
                                anchors.fill: parent
                                hoverEnabled: true
                                cursorShape: Qt.PointingHandCursor
                                onClicked: root.keepAwake = !root.keepAwake
                            }
                            DragHandler {
                                target: null
                                xAxis.enabled: true
                                yAxis.enabled: false
                                acceptedButtons: Qt.LeftButton
                                onActiveChanged: {
                                    if (active) rightRow.beginDrag("caffeine");
                                    else rightRow.endDrag("caffeine");
                                }
                                onCentroidChanged: if (active) rightRow.dragTo("caffeine", centroid.scenePosition.x)
                            }
                        }
                        // reminders (click, or ALT + R from anywhere)
                        Item {
                            id: remBtn
                            x: rightRow.slotX("reminders")
                            property real dragOffset: 0
                            z: rightRow.dragId === "reminders" ? 50 : 0
                            scale: rightRow.dragId === "reminders" ? 1.08 : 1
                            transform: Translate { x: remBtn.dragOffset }
                            Behavior on scale { NumberAnimation { duration: 120; easing.type: Easing.OutCubic } }
                            visible: root.barWidgetEnabled("reminders")
                            width: root.barWidgetEnabled("reminders") ? 28 : 0; height: 28
                            Rectangle {
                                anchors.centerIn: parent
                                width: parent.width - 2; height: parent.height - 6; radius: 6
                                color: ui.pop === "rem" ? pal.hover : "transparent"
                            }
                            Glyph { anchors.centerIn: parent; width: 16; height: 16; kind: "reminders"; color: pal.fg }
                            Rectangle {
                                visible: root.remShowBadge && root.remOverdue > 0
                                x: parent.width / 2 + 2; y: parent.height / 2 - 8
                                width: 7; height: 7; radius: 3.5
                                color: "#FF9F0A"
                            }
                            MouseArea { anchors.fill: parent; onClicked: ui.openPop("rem", 0) }
                            DragHandler {
                                target: null
                                xAxis.enabled: true
                                yAxis.enabled: false
                                acceptedButtons: Qt.LeftButton
                                onActiveChanged: {
                                    if (active) rightRow.beginDrag("reminders");
                                    else rightRow.endDrag("reminders");
                                }
                                onCentroidChanged: if (active) rightRow.dragTo("reminders", centroid.scenePosition.x)
                            }
                        }
                        // notification system (bell)
                        Item {
                            id: bellBtn
                            x: rightRow.slotX("notifications")
                            property real dragOffset: 0
                            z: rightRow.dragId === "notifications" ? 50 : 0
                            scale: rightRow.dragId === "notifications" ? 1.08 : 1
                            transform: Translate { x: bellBtn.dragOffset }
                            Behavior on scale { NumberAnimation { duration: 120; easing.type: Easing.OutCubic } }
                            visible: root.barWidgetEnabled("notifications")
                            width: root.barWidgetEnabled("notifications") ? 28 : 0; height: 28
                            Rectangle {
                                anchors.centerIn: parent
                                width: parent.width - 2; height: parent.height - 6; radius: 6
                                color: ui.pop === "notif" ? pal.hover : "transparent"
                            }
                            Glyph { anchors.centerIn: parent; width: 16; height: 16; kind: "bell"; color: root.notifDnd ? pal.fg2 : pal.fg }
                            Rectangle {
                                visible: root.notifUnread > 0 && !root.notifDnd
                                x: parent.width / 2 + 2; y: parent.height / 2 - 8
                                width: 7; height: 7; radius: 3.5
                                color: "#FF453A"
                            }
                            MouseArea { anchors.fill: parent; onClicked: ui.openPop("notif", 0) }
                            DragHandler {
                                target: null
                                xAxis.enabled: true
                                yAxis.enabled: false
                                acceptedButtons: Qt.LeftButton
                                onActiveChanged: {
                                    if (active) rightRow.beginDrag("notifications");
                                    else rightRow.endDrag("notifications");
                                }
                                onCentroidChanged: if (active) rightRow.dragTo("notifications", centroid.scenePosition.x)
                            }
                        }
                        // wifi
                        Item {
                            id: wifiBtn
                            x: rightRow.slotX("wifi")
                            property real dragOffset: 0
                            z: rightRow.dragId === "wifi" ? 50 : 0
                            scale: rightRow.dragId === "wifi" ? 1.08 : 1
                            transform: Translate { x: wifiBtn.dragOffset }
                            Behavior on scale { NumberAnimation { duration: 120; easing.type: Easing.OutCubic } }
                            visible: root.barWidgetEnabled("wifi")
                            width: root.barWidgetEnabled("wifi") ? 28 : 0; height: 28
                            Rectangle {
                                anchors.centerIn: parent
                                width: parent.width - 2; height: parent.height - 6; radius: 6
                                color: ui.pop === "wifi" ? pal.hover : "transparent"
                            }
                            Glyph { visible: !root.ethUp; anchors.centerIn: parent; width: 16; height: 16; kind: "wifi"; level: root.wifiOn ? (root.wifiLevel || 1) : 3; flag: !root.wifiOn; color: root.wifiOn ? pal.fg : pal.fg2 }
                            Glyph { visible: root.ethUp; anchors.centerIn: parent; width: 16; height: 16; kind: "ethernet"; color: pal.fg }
                            MouseArea { anchors.fill: parent; onClicked: ui.openPop("wifi", wifiBtn.mapToItem(ui, 0, 0).x) }
                            DragHandler {
                                target: null
                                xAxis.enabled: true
                                yAxis.enabled: false
                                acceptedButtons: Qt.LeftButton
                                onActiveChanged: {
                                    if (active) rightRow.beginDrag("wifi");
                                    else rightRow.endDrag("wifi");
                                }
                                onCentroidChanged: if (active) rightRow.dragTo("wifi", centroid.scenePosition.x)
                            }
                        }
                        // search
                        Item {
                            id: searchBtn
                            x: rightRow.slotX("search")
                            property real dragOffset: 0
                            z: rightRow.dragId === "search" ? 50 : 0
                            scale: rightRow.dragId === "search" ? 1.08 : 1
                            transform: Translate { x: searchBtn.dragOffset }
                            Behavior on scale { NumberAnimation { duration: 120; easing.type: Easing.OutCubic } }
                            visible: root.showSearch
                            width: root.showSearch ? 28 : 0; height: 28
                            Glyph { anchors.centerIn: parent; width: 15; height: 15; kind: "search"; color: pal.fg }
                            MouseArea { anchors.fill: parent; onClicked: { if (root.launcher !== "") { ui.pop = ""; root.search(); } else ui.openPop("spot", 0); } }
                            DragHandler {
                                target: null
                                xAxis.enabled: true
                                yAxis.enabled: false
                                acceptedButtons: Qt.LeftButton
                                onActiveChanged: {
                                    if (active) rightRow.beginDrag("search");
                                    else rightRow.endDrag("search");
                                }
                                onCentroidChanged: if (active) rightRow.dragTo("search", centroid.scenePosition.x)
                            }
                        }
                        // control center
                        Item {
                            id: ccBtn
                            x: rightRow.slotX("controlCenter")
                            property real dragOffset: 0
                            z: rightRow.dragId === "controlCenter" ? 50 : 0
                            scale: rightRow.dragId === "controlCenter" ? 1.08 : 1
                            transform: Translate { x: ccBtn.dragOffset }
                            Behavior on scale { NumberAnimation { duration: 120; easing.type: Easing.OutCubic } }
                            visible: root.barWidgetEnabled("controlCenter")
                            // the widget grows to the right while a screen-share dot is showing, so the dot sits beside the icon
                            readonly property bool dotsOn: (root.privacy.share.length > 0 || root.recording) && root.barWidgetEnabled("privacy")
                            width: root.barWidgetEnabled("controlCenter") ? 30 + (dotsOn ? ccDots.width + 2 : 0) : 0; height: 28
                            Behavior on width { NumberAnimation { duration: 140; easing.type: Easing.OutCubic } }
                            Rectangle {
                                anchors.centerIn: parent
                                width: parent.width - 2; height: parent.height - 6; radius: 6
                                color: ui.pop === "cc" || ccMouse.containsMouse ? pal.hover : "transparent"
                            }
                            Glyph { x: 7; anchors.verticalCenter: parent.verticalCenter; width: 16; height: 16; kind: "cc"; color: pal.fg }
                            // privacy dots like macOS: orange = microphone, green = camera, purple = screen sharing / recording
                            Row {
                                id: ccDots
                                visible: ccBtn.dotsOn
                                x: 27
                                anchors.verticalCenter: parent.verticalCenter
                                spacing: 3
                                Repeater {
                                    model: root.privacyDots
                                    delegate: Rectangle {
                                        required property string modelData
                                        width: 7; height: 7; radius: 3.5
                                        color: modelData
                                        border.width: 0.5
                                        border.color: Qt.rgba(0, 0, 0, 0.35)
                                    }
                                }
                            }
                            MouseArea {
                                id: ccMouse
                                anchors.fill: parent
                                hoverEnabled: true
                                cursorShape: Qt.PointingHandCursor
                                onClicked: ui.openPop("cc", 0)
                            }
                            DragHandler {
                                target: null
                                xAxis.enabled: true
                                yAxis.enabled: false
                                acceptedButtons: Qt.LeftButton
                                onActiveChanged: {
                                    if (active) rightRow.beginDrag("controlCenter");
                                    else rightRow.endDrag("controlCenter");
                                }
                                onCentroidChanged: if (active) rightRow.dragTo("controlCenter", centroid.scenePosition.x)
                            }
                        }
                        // privacy: green dot beside the clock/calendar while an app uses the mic or camera,
                        // orange when access is revoked/blocked and nothing is currently active. Click to manage.
                        Item {
                            id: privBtn
                            x: rightRow.slotX("privacy")
                            property real dragOffset: 0
                            z: rightRow.dragId === "privacy" ? 50 : 0
                            scale: rightRow.dragId === "privacy" ? 1.08 : 1
                            transform: Translate { x: privBtn.dragOffset }
                            Behavior on scale { NumberAnimation { duration: 120; easing.type: Easing.OutCubic } }
                            readonly property bool active: root.privacyCamMic
                            readonly property bool micOn: root.privacy.mic.length > 0
                            readonly property bool camOn: root.privacy.cam.length > 0
                            visible: root.barWidgetEnabled("privacy") && root.privacyIndicatorVisible
                            width: visible ? 20 : 0; height: 28
                            Behavior on width { NumberAnimation { duration: 140; easing.type: Easing.OutCubic } }
                            // plain dots only: green while microphone/camera/screen recording is active,
                            // orange while an app is blocked (no halos, strokes or hover highlight)
                            Row {
                                anchors.centerIn: parent
                                spacing: 3
                                Rectangle {
                                    visible: privBtn.active || root.recording
                                    width: visible ? 7 : 0; height: 7; radius: 3.5
                                    color: "#30D158"
                                }
                                Rectangle {
                                    visible: root.privacyBlocked.length > 0
                                    width: visible ? 7 : 0; height: 7; radius: 3.5
                                    color: "#FF9F0A"
                                }
                            }
                            MouseArea {
                                id: privMouse
                                anchors.fill: parent
                                cursorShape: Qt.PointingHandCursor
                                onClicked: ui.openPop("priv", privBtn.mapToItem(ui, 0, 0).x + privBtn.width / 2)
                            }
                            DragHandler {
                                target: null
                                xAxis.enabled: true
                                yAxis.enabled: false
                                acceptedButtons: Qt.LeftButton
                                onActiveChanged: {
                                    if (active) rightRow.beginDrag("privacy");
                                    else rightRow.endDrag("privacy");
                                }
                                onCentroidChanged: if (active) rightRow.dragTo("privacy", centroid.scenePosition.x)
                            }
                        }
                        // clock
                        Item {
                            id: clockBtn
                            x: rightRow.slotX("clock")
                            property real dragOffset: 0
                            z: rightRow.dragId === "clock" ? 50 : 0
                            scale: rightRow.dragId === "clock" ? 1.08 : 1
                            transform: Translate { x: clockBtn.dragOffset }
                            Behavior on scale { NumberAnimation { duration: 120; easing.type: Easing.OutCubic } }
                            visible: root.barWidgetEnabled("clock")
                            width: root.barWidgetEnabled("clock") ? clockText.implicitWidth + 16 : 0
                            height: 28
                            Rectangle {
                                anchors.centerIn: parent
                                width: parent.width - 2; height: parent.height - 6; radius: 6
                                color: ui.pop === "cal" ? pal.hover : "transparent"
                            }
                            Text {
                                id: clockText
                                anchors.centerIn: parent
                                text: root.clockText
                                color: pal.fg
                                font.family: pal.fam
                                font.pixelSize: 13
                            }
                            MouseArea { anchors.fill: parent; onClicked: ui.openPop("cal", 0) }
                            DragHandler {
                                target: null
                                xAxis.enabled: true
                                yAxis.enabled: false
                                acceptedButtons: Qt.LeftButton
                                onActiveChanged: {
                                    if (active) rightRow.beginDrag("clock");
                                    else rightRow.endDrag("clock");
                                }
                                onCentroidChanged: if (active) rightRow.dragTo("clock", centroid.scenePosition.x)
                            }
                        }
                    }
                }

                Item {
                    id: volPop
                    z: 10
                    width: 330
                    height: Math.min(volCol.height + 28, ui.height - root.barHeight - 40)
                    x: Math.max(6, Math.min(ui.width - width * root.barPopupScale - 8, ui.anchorFor("vol") - width / 2))
                    y: root.barHeight + 6
                    opacity: ui.pop === "vol" ? 1 : 0
                    visible: opacity > 0
                    scale: root.barPopupScale * (ui.pop === "vol" ? 1 : 0.96)
                    transformOrigin: Item.Top
                    Behavior on opacity { NumberAnimation { duration: 110 } }
                    Behavior on scale { NumberAnimation { duration: 140; easing.type: Easing.OutCubic } }
                    LGlass {
                        anchors.fill: parent
                        backdrop: glassBackdrop.item
                        shaderUrl: root.glassShaderUrl
                        liquid: root.liquidActive
                        dark: root.darkMode
                        bx: volPop.x; by: volPop.y
                        cornerR: 26
                        tint: root.glassOpacity
                        thickness: 22
                        strength: 0.7 * root.glassLiquid
                        rim: root.glassRim
                        grain: root.glassGrain
                        blur: root.glassBlur
                        debug: root.glassDebug
                        onShaderError: root.glassState = "failed"
                    }
                    MouseArea { anchors.fill: parent }      // clicks inside don't close the popover
                    Flickable {
                        id: volFlick
                        x: 0; y: 14
                        width: parent.width
                        height: parent.height - 28
                        contentWidth: width
                        contentHeight: volCol.height
                        clip: true
                        boundsBehavior: Flickable.StopAtBounds
                        interactive: contentHeight > height
                        Column {
                            id: volCol
                            x: 14
                            width: volFlick.width - 28
                            spacing: 3

                            Text { x: 4; text: "Output"; color: pal.fg2; font.family: pal.fam; font.pixelSize: 12; font.weight: Font.DemiBold; bottomPadding: 3 }
                            Item {
                                width: parent.width; height: 32
                                CCSlider {
                                    t: pal
                                    anchors.verticalCenter: parent.verticalCenter
                                    width: parent.width
                                    value: root.muted ? 0 : root.volume
                                    leftKind: "speaker"; leftLevel: root.volLevel
                                    rightKind: "speaker"; rightLevel: 3
                                    onMoved: v => root.setVolume(v)
                                }
                                MouseArea { width: 28; height: parent.height; onClicked: root.toggleMute() }     // the left speaker icon mutes
                            }
                            Repeater {
                                model: root.audioOutputs
                                delegate: AudioRow {
                                    required property var modelData
                                    t: pal
                                    readonly property var parts: root.audioSplit(modelData.description || modelData.name)
                                    title: parts[0]
                                    sub: parts[1]
                                    kind: root.audioKind(modelData, true)
                                    selected: root.sink !== null && root.sink !== undefined && root.sink.id === modelData.id
                                    onClicked: root.chooseAudio(modelData)
                                }
                            }
                            Text { visible: root.audioOutputs.length === 0; x: 4; text: "No output devices"; color: pal.fg2; font.family: pal.fam; font.pixelSize: 12; topPadding: 4; bottomPadding: 4 }
                            Item { width: 1; height: 5 }
                            Text { x: 4; text: "Apps"; color: pal.fg2; font.family: pal.fam; font.pixelSize: 12; font.weight: Font.DemiBold; bottomPadding: 2 }
                            Repeater {
                                model: root.appAudioStreams
                                delegate: Item {
                                    required property var modelData
                                    width: volCol.width - 28; height: 54
                                    Text {
                                        x: 4; y: 0; width: parent.width - 8
                                        text: modelData.name + "  ·  " + Math.round(modelData.volume * 100) + "%"
                                        color: pal.fg; elide: Text.ElideRight
                                        font.family: pal.fam; font.pixelSize: 12
                                    }
                                    CCSlider {
                                        t: pal; x: 0; y: 20; width: parent.width
                                        value: modelData.volume
                                        leftKind: "speaker"; leftLevel: modelData.volume < 0.34 ? 1 : (modelData.volume < 0.67 ? 2 : 3)
                                        rightKind: "speaker"; rightLevel: 3
                                        onMoved: v => root.setAppVolume(modelData, v)
                                    }
                                }
                            }
                            Text { visible: root.appAudioStreams.length === 0; x: 4; text: "No apps are playing audio"; color: pal.fg2; font.family: pal.fam; font.pixelSize: 11; topPadding: 2; bottomPadding: 4 }
                            Item { width: 1; height: 5 }
                            Rectangle { width: parent.width; height: 1; color: pal.sep }
                            Item { width: 1; height: 5 }
                            Item {
                                width: parent.width; height: 32
                                Text { x: 4; anchors.verticalCenter: parent.verticalCenter; text: "Input"; color: pal.fg2; font.family: pal.fam; font.pixelSize: 12; font.weight: Font.DemiBold }
                                Rectangle {
                                    anchors.right: parent.right
                                    anchors.verticalCenter: parent.verticalCenter
                                    width: 30; height: 30; radius: 15
                                    color: root.micMuted ? pal.btnOff : pal.accent
                                    Behavior on color { ColorAnimation { duration: 120 } }
                                    Glyph { anchors.centerIn: parent; width: 16; height: 16; kind: "mic"; flag: root.micMuted; color: root.micMuted ? pal.fg : "white" }
                                    MouseArea { anchors.fill: parent; onClicked: root.toggleMicMute() }
                                }
                            }
                            Item {
                                width: parent.width; height: 32
                                CCSlider {
                                    t: pal
                                    anchors.verticalCenter: parent.verticalCenter
                                    width: parent.width
                                    value: root.micMuted ? 0 : root.micVolume
                                    leftKind: "mic"; rightKind: "mic"
                                    onMoved: v => root.setMicVolume(v)
                                }
                            }
                            Repeater {
                                model: root.audioInputs
                                delegate: AudioRow {
                                    required property var modelData
                                    t: pal
                                    readonly property var parts: root.audioSplit(modelData.description || modelData.name)
                                    title: parts[0]
                                    sub: parts[1]
                                    kind: "mic"
                                    selected: root.micSource !== null && root.micSource !== undefined && root.micSource.id === modelData.id
                                    onClicked: root.chooseAudio(modelData)
                                }
                            }
                            Text { visible: root.audioInputs.length === 0; x: 4; text: "No input devices"; color: pal.fg2; font.family: pal.fam; font.pixelSize: 12; topPadding: 4; bottomPadding: 4 }
                        }
                    }
                }

                // ═════════ keyboard layout popover (right-click the layout label) ═════════
                Item {
                    id: kbPop
                    z: 10
                    width: 250
                    height: kbCol.height + 16
                    x: Math.max(6, Math.min(ui.width - width * root.barPopupScale - 8, ui.anchorFor("kb") - width / 2))
                    y: root.barHeight + 6
                    opacity: ui.pop === "kb" ? 1 : 0
                    visible: opacity > 0
                    scale: root.barPopupScale * (ui.pop === "kb" ? 1 : 0.96)
                    transformOrigin: Item.Top
                    Behavior on opacity { NumberAnimation { duration: 110 } }
                    Behavior on scale { NumberAnimation { duration: 140; easing.type: Easing.OutCubic } }
                    LGlass {
                        anchors.fill: parent
                        backdrop: glassBackdrop.item
                        shaderUrl: root.glassShaderUrl
                        liquid: root.liquidActive
                        dark: root.darkMode
                        bx: kbPop.x; by: kbPop.y
                        cornerR: 22
                        tint: root.glassOpacity
                        thickness: 22
                        strength: 0.7 * root.glassLiquid
                        rim: root.glassRim
                        grain: root.glassGrain
                        blur: root.glassBlur
                        debug: root.glassDebug
                        onShaderError: root.glassState = "failed"
                    }
                    MouseArea { anchors.fill: parent }
                    Column {
                        id: kbCol
                        x: 8; y: 8
                        width: parent.width - 16
                        Repeater {
                            model: root.kbLayouts
                            delegate: Item {
                                id: kr
                                required property var modelData
                                required property int index
                                width: parent.width; height: 40
                                Rectangle { anchors.fill: parent; radius: 12; color: pal.hover; opacity: krMa.containsMouse ? 1 : 0 }
                                Text {
                                    x: 12
                                    anchors.verticalCenter: parent.verticalCenter
                                    width: parent.width - 84
                                    elide: Text.ElideRight
                                    text: kr.modelData.name
                                    color: pal.fg
                                    font.family: pal.fam; font.pixelSize: 13
                                    font.weight: kr.index === root.kbIndex ? Font.DemiBold : Font.Normal
                                }
                                Text {
                                    anchors.right: parent.right; anchors.rightMargin: 40
                                    anchors.verticalCenter: parent.verticalCenter
                                    text: kr.modelData.code.toUpperCase()
                                    color: pal.fg2
                                    font.family: pal.fam; font.pixelSize: 11
                                }
                                Glyph {
                                    visible: kr.index === root.kbIndex
                                    anchors.right: parent.right; anchors.rightMargin: 12
                                    anchors.verticalCenter: parent.verticalCenter
                                    width: 16; height: 16
                                    kind: "check"; color: pal.fg
                                }
                                MouseArea { id: krMa; anchors.fill: parent; hoverEnabled: true; onClicked: { root.switchKeyboardLayout(kr.index); ui.pop = ""; } }
                            }
                        }
                    }
                }

                // ═════════ notification popups (top right, under the bar) ═════════
                Item {
                    id: toastMask
                    x: toastArea.x; y: toastArea.y
                    width: ui.toastsShown ? toastArea.width : 0
                    height: ui.toastsShown ? toastArea.height : 0
                }
                Item {
                    id: toastArea
                    z: 12
                    width: 364
                    x: ui.width - width - 10
                    y: root.barHeight + 8
                    height: toastCol.height
                    visible: ui.toastsShown
                    Column {
                        id: toastCol
                        width: parent.width
                        spacing: 10
                        Repeater {
                            model: notifToasts
                            delegate: Item {
                                id: toast
                                required property int nid
                                required property string app
                                required property string summary
                                required property string body
                                required property string icon
                                required property int urgency
                                required property real time
                                required property int timeout
                                property bool shown: false
                                property bool leaving: false
                                readonly property int life: timeout > 0 ? timeout : (urgency === 2 ? 10000 : 6000)
                                width: toastCol.width
                                height: tbody.height
                                opacity: (shown && !leaving) ? 1 : 0
                                scale: (shown && !leaving) ? 1 : 0.96
                                transformOrigin: Item.Top
                                Behavior on opacity { NumberAnimation { duration: 180 } }
                                Behavior on scale { NumberAnimation { duration: 220; easing.type: Easing.OutCubic } }
                                Component.onCompleted: shown = true
                                function dismiss() { leaving = true; goneTimer.restart(); }
                                Timer { interval: 200; id: goneTimer; onTriggered: root.notifToastRemove(toast.nid) }
                                Timer {
                                    interval: toast.life
                                    running: toast.shown && !toast.leaving && !thov.hovered
                                    onTriggered: toast.dismiss()
                                }
                                HoverHandler { id: thov }

                                LGlass {
                                    anchors.fill: parent
                                    backdrop: glassBackdrop.item
                                    shaderUrl: root.glassShaderUrl
                                    liquid: root.liquidActive
                                    dark: root.darkMode
                                    bx: toastArea.x + toast.x; by: toastArea.y + toast.y
                                    cornerR: 24
                                    tint: root.glassOpacity
                                    thickness: 22
                                    strength: 0.7 * root.glassLiquid
                                    rim: root.glassRim
                                    grain: root.glassGrain
                                    blur: root.notifBlur
                                    debug: root.glassDebug
                                    onShaderError: root.glassState = "failed"
                                }
                                MouseArea {
                                    anchors.fill: parent
                                    onClicked: { root.notifActivate(toast.nid); toast.dismiss(); }
                                }
                                NotifBody {
                                    id: tbody
                                    t: pal
                                    width: parent.width
                                    app: toast.app; summary: toast.summary; body: toast.body; icon: toast.icon
                                    urgency: toast.urgency; stamp: toast.time; nowMs: clock.date.getTime()
                                    showClose: thov.hovered
                                    onCloseClicked: toast.dismiss()
                                }
                            }
                        }
                    }
                }

                // ═════════ notification centre (bell) r ═════════
                Item {
                    id: notifPop
                    z: 10
                    width: 380
                    height: 92 + (notifHist.count === 0 ? 70 : nfl.height) + 14
                    x: Math.max(6, ui.width - width - 8)
                    y: root.barHeight + 6
                    opacity: ui.pop === "notif" ? 1 : 0
                    visible: opacity > 0
                    scale: root.barPopupScale * (ui.pop === "notif" ? 1 : 0.96)
                    transformOrigin: Item.TopRight
                    Behavior on opacity { NumberAnimation { duration: 110 } }
                    Behavior on scale { NumberAnimation { duration: 140; easing.type: Easing.OutCubic } }

                    LGlass {
                        anchors.fill: parent
                        backdrop: glassBackdrop.item
                        shaderUrl: root.glassShaderUrl
                        liquid: root.liquidActive
                        dark: root.darkMode
                        bx: notifPop.x; by: notifPop.y
                        cornerR: 26
                        tint: root.glassOpacity
                        thickness: 26
                        strength: 0.8 * root.glassLiquid
                        rim: root.glassRim
                        grain: root.glassGrain
                        blur: root.notifBlur
                        debug: root.glassDebug
                        onShaderError: root.glassState = "failed"
                    }
                    MouseArea { anchors.fill: parent }      // clicks inside the panel don't close it

                    Item {
                        x: 18; y: 14; width: parent.width - 36; height: 26
                        Text {
                            anchors.verticalCenter: parent.verticalCenter
                            text: "Notification system"
                            color: pal.fg
                            font.family: pal.fam; font.pixelSize: 17; font.weight: Font.DemiBold
                        }
                        Rectangle {
                            visible: notifHist.count > 0
                            anchors.right: parent.right; anchors.verticalCenter: parent.verticalCenter
                            width: clrText.implicitWidth + 20; height: 24; radius: 12
                            color: clrMa.containsMouse ? pal.btnHover : pal.btnOff
                            Text {
                                id: clrText
                                anchors.centerIn: parent
                                text: "Clear All"
                                color: pal.fg
                                font.family: pal.fam; font.pixelSize: 12; font.weight: Font.Medium
                            }
                            MouseArea { id: clrMa; anchors.fill: parent; hoverEnabled: true; onClicked: root.notifClear() }
                        }
                    }
                    Item {
                        x: 12; y: 46; width: parent.width - 24; height: 36
                        Rectangle { anchors.fill: parent; radius: 12; color: pal.tile; border.width: 1; border.color: pal.tileBorder }
                        Glyph { x: 12; anchors.verticalCenter: parent.verticalCenter; width: 15; height: 15; kind: "moon"; color: pal.fg }
                        Text {
                            x: 36; anchors.verticalCenter: parent.verticalCenter
                            text: "Do Not Disturb"
                            color: pal.fg
                            font.family: pal.fam; font.pixelSize: 13
                        }
                        Rectangle {
                            anchors.right: parent.right; anchors.rightMargin: 10; anchors.verticalCenter: parent.verticalCenter
                            width: 38; height: 22; radius: 11
                            color: root.notifDnd ? pal.accent : pal.switchOff
                            Behavior on color { ColorAnimation { duration: 120 } }
                            Rectangle {
                                y: 2; width: 18; height: 18; radius: 9; color: "white"
                                x: root.notifDnd ? 18 : 2
                                Behavior on x { NumberAnimation { duration: 140; easing.type: Easing.OutCubic } }
                            }
                            MouseArea { anchors.fill: parent; onClicked: root.notifDnd = !root.notifDnd }
                        }
                    }
                    Text {
                        visible: notifHist.count === 0
                        x: 0; y: 96; width: parent.width; height: 60
                        horizontalAlignment: Text.AlignHCenter; verticalAlignment: Text.AlignVCenter
                        text: "No Notifications"
                        color: pal.fg2
                        font.family: pal.fam; font.pixelSize: 14
                    }
                    Flickable {
                        id: nfl
                        x: 12; y: 92
                        width: parent.width - 24
                        height: Math.min(ncol.height, 440)
                        contentHeight: ncol.height
                        clip: true
                        boundsBehavior: Flickable.StopAtBounds
                        Column {
                            id: ncol
                            width: nfl.width
                            spacing: 8
                            Repeater {
                                model: notifHist
                                delegate: Rectangle {
                                    id: hc
                                    required property int nid
                                    required property string app
                                    required property string summary
                                    required property string body
                                    required property string icon
                                    required property int urgency
                                    required property real time
                                    width: ncol.width
                                    height: hbody.height
                                    radius: 18
                                    color: pal.tile
                                    border.width: 1; border.color: pal.tileBorder
                                    HoverHandler { id: hhov }
                                    MouseArea {
                                        anchors.fill: parent
                                        onClicked: { root.notifActivate(hc.nid); ui.pop = ""; }
                                    }
                                    NotifBody {
                                        id: hbody
                                        t: pal
                                        width: parent.width
                                        app: hc.app; summary: hc.summary; body: hc.body; icon: hc.icon
                                        urgency: hc.urgency; stamp: hc.time; nowMs: clock.date.getTime()
                                        showTime: true
                                        showClose: hhov.hovered
                                        onCloseClicked: root.notifDelete(hc.nid)
                                    }
                                }
                            }
                        }
                    }
                }

                // ═════════ reminders (ALT + R) ═════════
                Item {
                    id: remPop
                    z: 10
                    width: 380
                    height: Math.min(remCol.height + 28, ui.height - root.barHeight - 20)
                    x: Math.max(6, ui.width - width - 8)
                    y: root.barHeight + 6
                    opacity: ui.pop === "rem" ? 1 : 0
                    visible: opacity > 0
                    scale: root.barPopupScale * (ui.pop === "rem" ? 1 : 0.96)
                    transformOrigin: Item.TopRight
                    Behavior on opacity { NumberAnimation { duration: 110 } }
                    Behavior on scale { NumberAnimation { duration: 140; easing.type: Easing.OutCubic } }

                    LGlass {
                        anchors.fill: parent
                        backdrop: glassBackdrop.item
                        shaderUrl: root.glassShaderUrl
                        liquid: root.liquidActive
                        dark: root.darkMode
                        bx: remPop.x; by: remPop.y
                        cornerR: 26
                        tint: root.glassOpacity
                        thickness: 26
                        strength: 0.8 * root.glassLiquid
                        rim: root.glassRim
                        grain: root.glassGrain
                        blur: root.glassBlur
                        debug: root.glassDebug
                        onShaderError: root.glassState = "failed"
                    }
                    MouseArea { anchors.fill: parent }      // clicks inside the panel don't close it

                    Timer {
                        id: remFocusTimer
                        interval: 60
                        onTriggered: if (ui.pop === "rem") remTitle.forceActiveFocus()
                    }
                    Connections {
                        target: ui
                        function onPopChanged() {
                            if (ui.pop === "rem") { remFlick.contentY = 0; remFocusTimer.restart(); }
                        }
                    }

                    Flickable {
                        id: remFlick
                        x: 0; y: 14
                        width: parent.width
                        height: parent.height - 28
                        contentWidth: width
                        contentHeight: remCol.height
                        clip: true
                        boundsBehavior: Flickable.StopAtBounds
                        interactive: contentHeight > height

                        Column {
                            id: remCol
                            x: 16
                            width: remFlick.width - 32
                            spacing: 10

                            // ── header ──
                            Item {
                                width: parent.width; height: 24
                                Text {
                                    anchors.verticalCenter: parent.verticalCenter
                                    text: "Reminders"
                                    color: pal.fg
                                    font.family: pal.fam; font.pixelSize: 17; font.weight: Font.DemiBold
                                }
                                Text {
                                    anchors.right: parent.right
                                    anchors.verticalCenter: parent.verticalCenter
                                    text: root.remPending === 0 ? "All caught up"
                                          : (root.remOverdue > 0 ? root.remOverdue + " due" : root.remPending + " upcoming")
                                    color: root.remOverdue > 0 ? "#FF9F0A" : pal.fg2
                                    font.family: pal.fam; font.pixelSize: 12
                                }
                            }

                            // ── add form ──
                            Rectangle {
                                width: parent.width
                                height: formCol.height + 24
                                radius: 18
                                color: pal.tile
                                border.width: 1; border.color: pal.tileBorder

                                Column {
                                    id: formCol
                                    x: 12; y: 12
                                    width: parent.width - 24
                                    spacing: 8

                                    // name
                                    Rectangle {
                                        width: parent.width; height: 34; radius: 9
                                        color: pal.dark ? Qt.rgba(0, 0, 0, 0.26) : Qt.rgba(255, 255, 255, 0.5)
                                        border.width: remTitle.activeFocus ? 1 : 0
                                        border.color: root.accent
                                        TextInput {
                                            id: remTitle
                                            anchors.fill: parent
                                            anchors.leftMargin: 10; anchors.rightMargin: 10
                                            verticalAlignment: TextInput.AlignVCenter
                                            color: pal.fg
                                            selectionColor: root.accent
                                            selectedTextColor: "white"
                                            font.family: pal.fam; font.pixelSize: 13
                                            selectByMouse: true
                                            clip: true
                                            text: root.remDraftTitle
                                            onTextChanged: if (root.remDraftTitle !== text) root.remDraftTitle = text
                                            Connections {
                                                target: root
                                                function onRemDraftTitleChanged() {
                                                    if (remTitle.text !== root.remDraftTitle) remTitle.text = root.remDraftTitle;
                                                }
                                            }
                                            Keys.onPressed: function (e) {
                                                if (e.key === Qt.Key_Return || e.key === Qt.Key_Enter) { e.accepted = true; root.remSubmit(); }
                                                else if (e.key === Qt.Key_Escape) { e.accepted = true; ui.pop = ""; }
                                            }
                                        }
                                        Text {
                                            visible: remTitle.text === ""
                                            x: 10
                                            anchors.verticalCenter: parent.verticalCenter
                                            text: "Reminder name"
                                            color: pal.fg3
                                            font.family: pal.fam; font.pixelSize: 13
                                        }
                                    }

                                    // In / At
                                    Row {
                                        spacing: 6
                                        RemPill { t: pal; label: "In"; active: root.remMode === "in"; onClicked: root.remMode = "in" }
                                        RemPill { t: pal; label: "At"; active: root.remMode === "at"; onClicked: root.remMode = "at" }
                                        Text {
                                            anchors.verticalCenter: parent.verticalCenter
                                            text: root.remMode === "in" ? "from now" : "a clock time"
                                            color: pal.fg3
                                            font.family: pal.fam; font.pixelSize: 11
                                        }
                                    }

                                    // duration
                                    Row {
                                        visible: root.remMode === "in"
                                        spacing: 6
                                        Rectangle {
                                            width: 64; height: 32; radius: 9
                                            color: pal.dark ? Qt.rgba(0, 0, 0, 0.26) : Qt.rgba(255, 255, 255, 0.5)
                                            border.width: remAmount.activeFocus ? 1 : 0
                                            border.color: root.accent
                                            TextInput {
                                                id: remAmount
                                                anchors.fill: parent
                                                horizontalAlignment: TextInput.AlignHCenter
                                                verticalAlignment: TextInput.AlignVCenter
                                                color: pal.fg
                                                selectionColor: root.accent
                                                selectedTextColor: "white"
                                                font.family: pal.fam; font.pixelSize: 13
                                                selectByMouse: true
                                                inputMethodHints: Qt.ImhFormattedNumbersOnly
                                                validator: DoubleValidator { bottom: 0; top: 99999; decimals: 2 }
                                                text: root.remAmount
                                                onTextChanged: if (root.remAmount !== text) root.remAmount = text
                                                Connections {
                                                    target: root
                                                    function onRemAmountChanged() {
                                                        if (remAmount.text !== root.remAmount) remAmount.text = root.remAmount;
                                                    }
                                                }
                                                Keys.onPressed: function (e) {
                                                    if (e.key === Qt.Key_Return || e.key === Qt.Key_Enter) { e.accepted = true; root.remSubmit(); }
                                                    else if (e.key === Qt.Key_Escape) { e.accepted = true; ui.pop = ""; }
                                                }
                                            }
                                        }
                                        RemPill { t: pal; label: "sec"; active: root.remUnit === "sec"; onClicked: root.remUnit = "sec" }
                                        RemPill { t: pal; label: "min"; active: root.remUnit === "min"; onClicked: root.remUnit = "min" }
                                        RemPill { t: pal; label: "hour"; active: root.remUnit === "hour"; onClicked: root.remUnit = "hour" }
                                    }

                                    // clock time
                                    Row {
                                        visible: root.remMode === "at"
                                        spacing: 4
                                        Rectangle {
                                            width: 42; height: 32; radius: 9
                                            color: pal.dark ? Qt.rgba(0, 0, 0, 0.26) : Qt.rgba(255, 255, 255, 0.5)
                                            border.width: remHour.activeFocus ? 1 : 0
                                            border.color: root.accent
                                            TextInput {
                                                id: remHour
                                                anchors.fill: parent
                                                horizontalAlignment: TextInput.AlignHCenter
                                                verticalAlignment: TextInput.AlignVCenter
                                                color: pal.fg
                                                font.family: pal.fam; font.pixelSize: 13
                                                selectByMouse: true
                                                inputMethodHints: Qt.ImhDigitsOnly
                                                validator: IntValidator { bottom: 0; top: 23 }
                                                text: root.remHour
                                                onTextChanged: if (root.remHour !== text) root.remHour = text
                                                Keys.onPressed: function (e) {
                                                    if (e.key === Qt.Key_Return || e.key === Qt.Key_Enter) { e.accepted = true; root.remSubmit(); }
                                                    else if (e.key === Qt.Key_Escape) { e.accepted = true; ui.pop = ""; }
                                                }
                                                Connections {
                                                    target: root
                                                    function onRemHourChanged() {
                                                        if (remHour.text !== root.remHour) remHour.text = root.remHour;
                                                    }
                                                }
                                            }
                                        }
                                        Text {
                                            anchors.verticalCenter: parent.verticalCenter
                                            text: ":"
                                            color: pal.fg2
                                            font.family: pal.fam; font.pixelSize: 14; font.weight: Font.DemiBold
                                        }
                                        Rectangle {
                                            width: 42; height: 32; radius: 9
                                            color: pal.dark ? Qt.rgba(0, 0, 0, 0.26) : Qt.rgba(255, 255, 255, 0.5)
                                            border.width: remMinute.activeFocus ? 1 : 0
                                            border.color: root.accent
                                            TextInput {
                                                id: remMinute
                                                anchors.fill: parent
                                                horizontalAlignment: TextInput.AlignHCenter
                                                verticalAlignment: TextInput.AlignVCenter
                                                color: pal.fg
                                                font.family: pal.fam; font.pixelSize: 13
                                                selectByMouse: true
                                                inputMethodHints: Qt.ImhDigitsOnly
                                                validator: IntValidator { bottom: 0; top: 59 }
                                                text: root.remMinute
                                                onTextChanged: if (root.remMinute !== text) root.remMinute = text
                                                Keys.onPressed: function (e) {
                                                    if (e.key === Qt.Key_Return || e.key === Qt.Key_Enter) { e.accepted = true; root.remSubmit(); }
                                                    else if (e.key === Qt.Key_Escape) { e.accepted = true; ui.pop = ""; }
                                                }
                                                Connections {
                                                    target: root
                                                    function onRemMinuteChanged() {
                                                        if (remMinute.text !== root.remMinute) remMinute.text = root.remMinute;
                                                    }
                                                }
                                            }
                                        }
                                        Text {
                                            anchors.verticalCenter: parent.verticalCenter
                                            text: ":"
                                            color: pal.fg2
                                            font.family: pal.fam; font.pixelSize: 14; font.weight: Font.DemiBold
                                        }
                                        Rectangle {
                                            width: 42; height: 32; radius: 9
                                            color: pal.dark ? Qt.rgba(0, 0, 0, 0.26) : Qt.rgba(255, 255, 255, 0.5)
                                            border.width: remSecond.activeFocus ? 1 : 0
                                            border.color: root.accent
                                            TextInput {
                                                id: remSecond
                                                anchors.fill: parent
                                                horizontalAlignment: TextInput.AlignHCenter
                                                verticalAlignment: TextInput.AlignVCenter
                                                color: pal.fg
                                                font.family: pal.fam; font.pixelSize: 13
                                                selectByMouse: true
                                                inputMethodHints: Qt.ImhDigitsOnly
                                                validator: IntValidator { bottom: 0; top: 59 }
                                                text: root.remSecond
                                                onTextChanged: if (root.remSecond !== text) root.remSecond = text
                                                Keys.onPressed: function (e) {
                                                    if (e.key === Qt.Key_Return || e.key === Qt.Key_Enter) { e.accepted = true; root.remSubmit(); }
                                                    else if (e.key === Qt.Key_Escape) { e.accepted = true; ui.pop = ""; }
                                                }
                                                Connections {
                                                    target: root
                                                    function onRemSecondChanged() {
                                                        if (remSecond.text !== root.remSecond) remSecond.text = root.remSecond;
                                                    }
                                                }
                                            }
                                            Text {
                                                visible: remSecond.text === ""
                                                anchors.centerIn: parent
                                                text: "ss"
                                                color: pal.fg3
                                                font.family: pal.fam; font.pixelSize: 12
                                            }
                                        }
                                        Item { width: 2; height: 1 }
                                        RemPill {
                                            visible: !root.use24h
                                            t: pal; label: "AM"; active: !root.remPM
                                            onClicked: root.remPM = false
                                        }
                                        RemPill {
                                            visible: !root.use24h
                                            t: pal; label: "PM"; active: root.remPM
                                            onClicked: root.remPM = true
                                        }
                                    }

                                    // quick presets
                                    Row {
                                        visible: root.remMode === "in"
                                        spacing: 6
                                        Text {
                                            anchors.verticalCenter: parent.verticalCenter
                                            text: "Quick"
                                            color: pal.fg3
                                            font.family: pal.fam; font.pixelSize: 11
                                        }
                                        RemPill {
                                            t: pal; label: "5 min"
                                            onClicked: { root.remAmount = "5"; root.remUnit = "min"; }
                                        }
                                        RemPill {
                                            t: pal; label: "15 min"
                                            onClicked: { root.remAmount = "15"; root.remUnit = "min"; }
                                        }
                                        RemPill {
                                            t: pal; label: "30 min"
                                            onClicked: { root.remAmount = "30"; root.remUnit = "min"; }
                                        }
                                        RemPill {
                                            t: pal; label: "1 hour"
                                            onClicked: { root.remAmount = "1"; root.remUnit = "hour"; }
                                        }
                                    }

                                    Text {
                                        visible: root.remError !== ""
                                        width: parent.width
                                        text: root.remError
                                        color: "#FF453A"
                                        wrapMode: Text.WordWrap
                                        font.family: pal.fam; font.pixelSize: 11
                                    }

                                    Item {
                                        width: parent.width; height: 30
                                        Text {
                                            anchors.left: parent.left
                                            anchors.verticalCenter: parent.verticalCenter
                                            text: "Return to add"
                                            color: pal.fg3
                                            font.family: pal.fam; font.pixelSize: 11
                                        }
                                        Rectangle {
                                            anchors.right: parent.right
                                            anchors.verticalCenter: parent.verticalCenter
                                            width: addLbl.implicitWidth + 26; height: 30; radius: 15
                                            color: root.accent
                                            opacity: remAddMa.pressed ? 0.82 : 1
                                            Behavior on opacity { NumberAnimation { duration: 90 } }
                                            Text {
                                                id: addLbl
                                                anchors.centerIn: parent
                                                text: "Add Reminder"
                                                color: "white"
                                                font.family: pal.fam; font.pixelSize: 12; font.weight: Font.DemiBold
                                            }
                                            MouseArea { id: remAddMa; anchors.fill: parent; onClicked: root.remSubmit() }
                                        }
                                    }
                                }
                            }

                            // ── list ──
                            Item {
                                width: parent.width; height: 20
                                Text {
                                    anchors.left: parent.left
                                    anchors.verticalCenter: parent.verticalCenter
                                    text: "All Reminders"
                                    color: pal.fg2
                                    font.family: pal.fam; font.pixelSize: 12; font.weight: Font.DemiBold
                                }
                                Text {
                                    visible: root.remDoneCount > 0
                                    anchors.right: parent.right
                                    anchors.verticalCenter: parent.verticalCenter
                                    text: "Clear completed"
                                    color: clearMa.containsMouse ? pal.fg : pal.fg2
                                    font.family: pal.fam; font.pixelSize: 11
                                    MouseArea { id: clearMa; anchors.fill: parent; hoverEnabled: true; onClicked: root.remClearCompleted() }
                                }
                            }

                            Text {
                                visible: root.reminders.length === 0
                                width: parent.width; height: 58
                                horizontalAlignment: Text.AlignHCenter
                                verticalAlignment: Text.AlignVCenter
                                text: "No reminders yet"
                                color: pal.fg2
                                font.family: pal.fam; font.pixelSize: 13
                            }

                            Rectangle {
                                visible: root.reminders.length > 0
                                width: parent.width
                                height: remListCol.height + 8
                                radius: 18
                                color: pal.tile
                                border.width: 1; border.color: pal.tileBorder

                                Column {
                                    id: remListCol
                                    x: 6; y: 4
                                    width: parent.width - 12

                                    Repeater {
                                        model: root.reminders
                                        delegate: Item {
                                            id: remRow
                                            required property var modelData
                                            required property int index
                                            readonly property bool overdue: !modelData.done && modelData.due <= root.remNow
                                            width: remListCol.width; height: 50

                                            Rectangle {
                                                visible: remRow.index > 0
                                                x: 12; width: parent.width - 24; height: 1
                                                color: pal.sep
                                            }
                                            HoverHandler { id: remHover }

                                            Rectangle {
                                                id: remCheck
                                                x: 8
                                                anchors.verticalCenter: parent.verticalCenter
                                                width: 22; height: 22; radius: 11
                                                color: remRow.modelData.done ? root.accent : "transparent"
                                                border.width: 1
                                                border.color: remRow.modelData.done ? root.accent : pal.fg3
                                                Text {
                                                    anchors.centerIn: parent
                                                    visible: remRow.modelData.done
                                                    text: "\u2713"
                                                    color: "white"
                                                    font.pixelSize: 12; font.bold: true
                                                }
                                                MouseArea { anchors.fill: parent; onClicked: root.remToggle(remRow.modelData.id) }
                                            }
                                            Column {
                                                anchors.left: remCheck.right
                                                anchors.leftMargin: 10
                                                anchors.right: remDel.left
                                                anchors.rightMargin: 6
                                                anchors.verticalCenter: parent.verticalCenter
                                                spacing: 1
                                                Text {
                                                    width: parent.width
                                                    elide: Text.ElideRight
                                                    text: remRow.modelData.title
                                                    color: remRow.modelData.done ? pal.fg3 : pal.fg
                                                    font.family: pal.fam; font.pixelSize: 13
                                                    font.strikeout: remRow.modelData.done
                                                }
                                                Text {
                                                    width: parent.width
                                                    elide: Text.ElideRight
                                                    text: root.remDueLabel(remRow.modelData.due) + "  \u00B7  " + root.remRel(remRow.modelData.due)
                                                    color: remRow.overdue ? "#FF9F0A" : pal.fg2
                                                    font.family: pal.fam; font.pixelSize: 11
                                                }
                                            }
                                            Item {
                                                id: remDel
                                                width: 22; height: 22
                                                anchors.right: parent.right
                                                anchors.rightMargin: 8
                                                anchors.verticalCenter: parent.verticalCenter
                                                opacity: remHover.hovered ? 1 : 0
                                                Behavior on opacity { NumberAnimation { duration: 120 } }
                                                Text {
                                                    anchors.centerIn: parent
                                                    text: "\u2715"
                                                    color: remDelMa.containsMouse ? "#FF453A" : pal.fg2
                                                    font.pixelSize: 12
                                                }
                                                MouseArea { id: remDelMa; anchors.fill: parent; hoverEnabled: true; onClicked: root.remDelete(remRow.modelData.id) }
                                            }
                                        }
                                    }
                                }
                            }
                        }
                    }
                }

                // ═════════ due-reminder alerts (top right, under the notifications) ═════════
                Item {
                    id: remToastMask
                    x: remToastArea.x; y: remToastArea.y
                    width: remToastArea.visible ? remToastArea.width : 0
                    height: remToastArea.visible ? remToastArea.height : 0
                }
                Item {
                    id: remToastArea
                    z: 13
                    width: 364
                    x: ui.width - width - 10
                    y: root.barHeight + 8 + (ui.toastsShown ? toastArea.height + 10 : 0)
                    height: remToastCol.height
                    visible: ui.toastScreen && root.remAlerts.length > 0 && ui.pop !== "rem"
                    Behavior on y { NumberAnimation { duration: 180; easing.type: Easing.OutCubic } }

                    Column {
                        id: remToastCol
                        width: parent.width
                        spacing: 10
                        Repeater {
                            model: root.remAlerts
                            delegate: Item {
                                id: remAlert
                                required property var modelData
                                width: remToastCol.width
                                height: remAlertBody.height + 28

                                LGlass {
                                    anchors.fill: parent
                                    backdrop: glassBackdrop.item
                                    shaderUrl: root.glassShaderUrl
                                    liquid: root.liquidActive
                                    dark: root.darkMode
                                    bx: remToastArea.x + remAlert.x; by: remToastArea.y + remAlert.y
                                    cornerR: 24
                                    tint: root.glassOpacity
                                    thickness: 22
                                    strength: 0.75 * root.glassLiquid
                                    rim: root.glassRim
                                    grain: root.glassGrain
                                    blur: root.notifBlur
                                    debug: root.glassDebug
                                    onShaderError: root.glassState = "failed"
                                }

                                Column {
                                    id: remAlertBody
                                    x: 16; y: 14
                                    width: parent.width - 32
                                    spacing: 6

                                    Row {
                                        spacing: 6
                                        Glyph {
                                            width: 14; height: 14
                                            anchors.verticalCenter: parent.verticalCenter
                                            kind: "reminders"; color: "#FF9F0A"
                                        }
                                        Text {
                                            anchors.verticalCenter: parent.verticalCenter
                                            text: "Reminder"
                                            color: pal.fg2
                                            font.family: pal.fam; font.pixelSize: 12; font.weight: Font.DemiBold
                                        }
                                    }
                                    Text {
                                        width: parent.width
                                        elide: Text.ElideRight
                                        text: remAlert.modelData.title
                                        color: pal.fg
                                        font.family: pal.fam; font.pixelSize: 15; font.weight: Font.DemiBold
                                    }
                                    Text {
                                        width: parent.width
                                        text: "Due " + root.remFmt(remAlert.modelData.due) + "  \u00B7  " + root.remRel(remAlert.modelData.due)
                                        color: "#FF9F0A"
                                        font.family: pal.fam; font.pixelSize: 12
                                    }
                                    Row {
                                        spacing: 6
                                        RemPill { t: pal; label: "Snooze 10 min"; onClicked: root.remSnooze(remAlert.modelData.id, 10) }
                                        RemPill { t: pal; label: "1 hour"; onClicked: root.remSnooze(remAlert.modelData.id, 60) }
                                        RemPill { t: pal; label: "Done"; active: true; onClicked: root.remDone(remAlert.modelData.id) }
                                    }
                                }
                            }
                        }
                    }
                }

                // ═════════ dropdown menu (Apple / app / File / Edit / …) ═════════
                Item {
                    id: menuPop
                    z: 10
                    width: 260
                    height: menuCol.height + 14
                    x: Math.max(6, Math.min(ui.width - width * root.barPopupScale - 6, ui.anchorFor("menu") - 4))
                    y: root.barHeight + 3
                    opacity: ui.isMenu ? 1 : 0
                    visible: opacity > 0
                    scale: root.barPopupScale * (ui.isMenu ? 1 : 0.97)
                    transformOrigin: Item.TopLeft
                    Behavior on opacity { NumberAnimation { duration: 90 } }
                    Behavior on scale { NumberAnimation { duration: 110; easing.type: Easing.OutCubic } }

                    LGlass {
                        anchors.fill: parent
                        backdrop: glassBackdrop.item
                        shaderUrl: root.glassShaderUrl
                        liquid: root.liquidActive
                        dark: root.darkMode
                        bx: menuPop.x; by: menuPop.y
                        cornerR: 14
                        tint: root.glassOpacity
                        thickness: 22
                        strength: 0.55 * root.glassLiquid
                        rim: root.glassRim
                        grain: root.glassGrain
                        blur: root.glassBlur
                        debug: root.glassDebug
                        onShaderError: root.glassState = "failed"
                    }
                    Column {
                        id: menuCol
                        x: 6; y: 7
                        width: parent.width - 12
                        Repeater {
                            model: ui.menuModel
                            delegate: Item {
                                id: it
                                required property var modelData
                                readonly property bool isSep: modelData.kind === "sep"
                                readonly property bool armedNow: !isSep && modelData.confirm === true && ui.armed === modelData.label
                                readonly property bool off: !isSep && modelData.disabled === true
                                readonly property bool hot: !isSep && !off && ima.containsMouse
                                width: menuCol.width
                                height: isSep ? 11 : 26

                                Rectangle {
                                    visible: it.isSep
                                    anchors.verticalCenter: parent.verticalCenter
                                    x: 8; width: parent.width - 16; height: 1
                                    color: pal.sep
                                }
                                Rectangle {
                                    visible: it.hot
                                    anchors.fill: parent
                                    radius: 6
                                    color: it.armedNow ? "#FF453A" : root.accent
                                }
                                Text {
                                    visible: !it.isSep && it.modelData.checked === true
                                    x: 11
                                    anchors.verticalCenter: parent.verticalCenter
                                    text: "\u2713"
                                    color: it.hot ? "white" : pal.fg
                                    font.family: pal.fam
                                    font.pixelSize: 13
                                }
                                Text {
                                    visible: !it.isSep
                                    x: ui.menuLead ? 28 : 12
                                    anchors.verticalCenter: parent.verticalCenter
                                    width: parent.width - x - 12 - (sc.visible ? sc.implicitWidth + 12 : 0)
                                    elide: Text.ElideRight
                                    text: it.isSep ? "" : (it.armedNow ? "Click again to confirm" : it.modelData.label)
                                    color: it.hot ? "white" : (it.off ? pal.fg2 : pal.fg)
                                    font.family: pal.fam
                                    font.pixelSize: 13
                                }
                                Text {
                                    id: sc
                                    visible: !it.isSep && it.modelData.shortcut !== undefined && it.modelData.shortcut !== ""
                                    anchors.right: parent.right
                                    anchors.rightMargin: 12
                                    anchors.verticalCenter: parent.verticalCenter
                                    text: it.isSep ? "" : (it.modelData.shortcut || "")
                                    color: it.hot ? Qt.rgba(1, 1, 1, 0.8) : pal.fg2
                                    font.family: pal.fam
                                    font.pixelSize: 12
                                }
                                MouseArea {
                                    id: ima
                                    anchors.fill: parent
                                    enabled: !it.isSep && !it.off
                                    hoverEnabled: true
                                    onClicked: {
                                        if (it.modelData.confirm === true && ui.armed !== it.modelData.label) {
                                            ui.armed = it.modelData.label;
                                            return;
                                        }
                                        var run = it.modelData.run;
                                        ui.pop = "";
                                        if (run) run();
                                    }
                                }
                            }
                        }
                    }
                }

                // ═════════ system tray menu (right-click a tray icon) ═════════
                Item {
                    id: trayPop
                    z: 10
                    readonly property bool shown: ui.pop === "tray"
                    readonly property var cur: ui.trayStack.length > 0 ? ui.trayStack[ui.trayStack.length - 1]
                                               : (ui.trayItem ? ui.trayItem.menu : null)
                    readonly property bool hasLead: {
                        var v = trayOpener.children ? trayOpener.children.values : [];
                        for (var i = 0; i < v.length; i++)
                            if (v[i].buttonType !== QsMenuButtonType.None) return true;
                        return false;
                    }
                    function clean(t) {     // dbusmenu mnemonics: "_File" -> "File", "__" -> "_"
                        return (t || "").replace(/__/g, "\u0001").replace(/_/g, "").replace(/\u0001/g, "_");
                    }
                    width: 260
                    height: Math.min(trayCol.height + 14, root.popRoom - 20)
                    x: Math.max(6, Math.min(ui.width - width * root.barPopupScale - 6, ui.anchorFor("tray") - 4))
                    y: root.barHeight + 3
                    opacity: shown ? 1 : 0
                    visible: opacity > 0
                    scale: root.barPopupScale * (shown ? 1 : 0.97)
                    transformOrigin: Item.TopLeft
                    Behavior on opacity { NumberAnimation { duration: 90 } }
                    Behavior on scale { NumberAnimation { duration: 110; easing.type: Easing.OutCubic } }

                    QsMenuOpener { id: trayOpener; menu: trayPop.cur }

                    LGlass {
                        anchors.fill: parent
                        backdrop: glassBackdrop.item
                        shaderUrl: root.glassShaderUrl
                        liquid: root.liquidActive
                        dark: root.darkMode
                        bx: trayPop.x; by: trayPop.y
                        cornerR: 14
                        tint: root.glassOpacity
                        thickness: 22
                        strength: 0.55 * root.glassLiquid
                        rim: root.glassRim
                        grain: root.glassGrain
                        blur: root.glassBlur
                        debug: root.glassDebug
                        onShaderError: root.glassState = "failed"
                    }

                    Flickable {
                        id: trayFlick
                        x: 6; y: 7
                        width: parent.width - 12
                        height: parent.height - 14
                        contentWidth: width
                        contentHeight: trayCol.height
                        clip: true
                        boundsBehavior: Flickable.StopAtBounds
                        interactive: contentHeight > height
                        Connections { target: trayPop; function onCurChanged() { trayFlick.contentY = 0; } }

                        Column {
                            id: trayCol
                            width: trayFlick.width

                            // submenu header: click to go back one level
                            Item {
                                id: trayBack
                                visible: ui.trayStack.length > 0
                                width: trayCol.width
                                height: visible ? 26 : 0
                                Rectangle {
                                    anchors.fill: parent
                                    radius: 6
                                    color: backMa.containsMouse ? root.accent : "transparent"
                                }
                                Text {
                                    x: 12
                                    anchors.verticalCenter: parent.verticalCenter
                                    width: parent.width - 24
                                    elide: Text.ElideRight
                                    text: "\u2039  " + (ui.trayStack.length > 0 ? trayPop.clean(ui.trayStack[ui.trayStack.length - 1].text) : "")
                                    color: backMa.containsMouse ? "white" : pal.fg
                                    font.family: pal.fam; font.pixelSize: 13; font.weight: Font.DemiBold
                                }
                                MouseArea {
                                    id: backMa
                                    anchors.fill: parent
                                    hoverEnabled: true
                                    onClicked: ui.trayStack = ui.trayStack.slice(0, ui.trayStack.length - 1)
                                }
                            }
                            Item {
                                visible: trayBack.visible
                                width: trayCol.width; height: visible ? 11 : 0
                                Rectangle { anchors.verticalCenter: parent.verticalCenter; x: 8; width: parent.width - 16; height: 1; color: pal.sep }
                            }

                            Repeater {
                                model: trayOpener.children
                                delegate: Item {
                                    id: te
                                    required property var modelData
                                    readonly property bool isSep: modelData.isSeparator
                                    readonly property bool live: !isSep && modelData.enabled
                                    readonly property bool hot: live && tma.containsMouse
                                    width: trayCol.width
                                    height: isSep ? 11 : 26

                                    Rectangle {
                                        visible: te.isSep
                                        anchors.verticalCenter: parent.verticalCenter
                                        x: 8; width: parent.width - 16; height: 1
                                        color: pal.sep
                                    }
                                    Rectangle {
                                        visible: te.hot
                                        anchors.fill: parent
                                        radius: 6
                                        color: root.accent
                                    }
                                    // check mark / radio dot (app-provided icons are intentionally not drawn)
                                    Text {
                                        visible: !te.isSep && te.modelData.buttonType !== QsMenuButtonType.None && te.modelData.checkState === Qt.Checked
                                        x: 10
                                        anchors.verticalCenter: parent.verticalCenter
                                        text: te.modelData.buttonType === QsMenuButtonType.RadioButton ? "\u25CF" : "\u2713"
                                        color: te.hot ? "white" : (te.live ? pal.fg : pal.fg2)
                                        font.family: pal.fam
                                        font.pixelSize: te.modelData.buttonType === QsMenuButtonType.RadioButton ? 8 : 13
                                    }
                                    Text {
                                        visible: !te.isSep
                                        x: trayPop.hasLead ? 32 : 12
                                        anchors.verticalCenter: parent.verticalCenter
                                        width: parent.width - x - 12 - (te.modelData.hasChildren ? 14 : 0)
                                        elide: Text.ElideRight
                                        text: te.isSep ? "" : trayPop.clean(te.modelData.text)
                                        color: te.hot ? "white" : (te.live ? pal.fg : pal.fg2)
                                        font.family: pal.fam
                                        font.pixelSize: 13
                                    }
                                    Text {
                                        visible: !te.isSep && te.modelData.hasChildren
                                        anchors.right: parent.right
                                        anchors.rightMargin: 10
                                        anchors.verticalCenter: parent.verticalCenter
                                        text: "\u203A"
                                        color: te.hot ? "white" : pal.fg2
                                        font.family: pal.fam; font.pixelSize: 15
                                    }
                                    MouseArea {
                                        id: tma
                                        anchors.fill: parent
                                        enabled: te.live
                                        hoverEnabled: true
                                        onClicked: {
                                            if (te.modelData.hasChildren) {
                                                ui.trayStack = ui.trayStack.concat([te.modelData]);
                                            } else {
                                                te.modelData.triggered();
                                                ui.pop = "";
                                            }
                                        }
                                    }
                                }
                            }
                        }
                    }
                }

                // ═════════ Wi-Fi networks ═════════
                Item {
                    id: wifiPop
                    z: 10
                    width: 320
                    height: wifiCol.height + 24
                    x: Math.max(6, Math.min(ui.width - width * root.barPopupScale - 8, ui.anchorFor("wifi") + 14 - width / 2))
                    y: root.barHeight + 6
                    opacity: ui.pop === "wifi" ? 1 : 0
                    visible: opacity > 0
                    scale: root.barPopupScale * (ui.pop === "wifi" ? 1 : 0.96)
                    transformOrigin: Item.Top
                    Behavior on opacity { NumberAnimation { duration: 110 } }
                    Behavior on scale { NumberAnimation { duration: 140; easing.type: Easing.OutCubic } }

                    LGlass {
                        anchors.fill: parent
                        backdrop: glassBackdrop.item
                        shaderUrl: root.glassShaderUrl
                        liquid: root.liquidActive
                        dark: root.darkMode
                        bx: wifiPop.x; by: wifiPop.y
                        cornerR: 22
                        tint: root.glassOpacity
                        thickness: 24
                        strength: 0.7 * root.glassLiquid
                        rim: root.glassRim
                        grain: root.glassGrain
                        blur: root.glassBlur
                        debug: root.glassDebug
                        onShaderError: root.glassState = "failed"
                    }
                    MouseArea { anchors.fill: parent }          // swallow clicks on empty glass so the popover doesn't close

                    Column {
                        id: wifiCol
                        x: 12; y: 12
                        width: parent.width - 24
                        spacing: 6

                        // header: title + on/off switch
                        Item {
                            width: parent.width; height: 32
                            Text {
                                x: 6; anchors.verticalCenter: parent.verticalCenter
                                text: "Wi-Fi"
                                color: pal.fg
                                font.family: pal.fam; font.pixelSize: 15; font.weight: Font.DemiBold
                            }
                            PSwitch {
                                t: pal
                                anchors.right: parent.right; anchors.rightMargin: 4
                                anchors.verticalCenter: parent.verticalCenter
                                checked: root.wifiOn
                                onToggled: { root.toggleWifi(); wifiAfter.restart(); }
                            }
                        }
                        Rectangle { width: parent.width; height: 1; color: pal.sep }
                        Text { visible: root.otherConnections.length>0; width:parent.width; leftPadding:6; text:"Ethernet & VPN"; color:pal.fg2; font.family:pal.fam; font.pixelSize:11; font.weight:Font.DemiBold }
                        Column {
                            width: parent.width
                            Repeater {
                                model: root.otherConnections.slice(0,5)
                                delegate: Item {
                                    required property var modelData
                                    width: parent.width; height: 30
                                    Rectangle { anchors.fill:parent; radius:8; color:connMa.containsMouse?pal.hover:"transparent" }
                                    Glyph { x:8; anchors.verticalCenter:parent.verticalCenter; width:14; height:14; kind:modelData.type==="vpn"?"lock":"wifi"; color:pal.fg }
                                    Text { x:30; anchors.verticalCenter:parent.verticalCenter; width:parent.width-42; elide:Text.ElideRight; text:modelData.name+(modelData.active?" · Connected":""); color:pal.fg; font.family:pal.fam; font.pixelSize:12 }
                                    MouseArea { id:connMa; anchors.fill:parent; hoverEnabled:true; onClicked:root.toggleConnection(modelData) }
                                }
                            }
                        }

                        Text {
                            visible: !root.wifiOn
                            width: parent.width; height: 56
                            horizontalAlignment: Text.AlignHCenter; verticalAlignment: Text.AlignVCenter
                            text: "Wi-Fi is turned off"
                            color: pal.fg2
                            font.family: pal.fam; font.pixelSize: 13
                        }
                        Text {
                            visible: root.wifiOn && root.wifiNets.length === 0
                            width: parent.width; height: 56
                            horizontalAlignment: Text.AlignHCenter; verticalAlignment: Text.AlignVCenter
                            text: root.wifiScanning ? "Searching\u2026" : "No networks found"
                            color: pal.fg2
                            font.family: pal.fam; font.pixelSize: 13
                        }
                        Text {
                            visible: root.wifiOn && root.wifiNets.length > 0
                            leftPadding: 6
                            text: "Networks"
                            color: pal.fg2
                            font.family: pal.fam; font.pixelSize: 11; font.weight: Font.DemiBold
                        }

                        // the list
                        Flickable {
                            id: wifiFlick
                            visible: root.wifiOn && root.wifiNets.length > 0
                            width: parent.width
                            height: Math.min(wifiList.height, 300)
                            contentWidth: width
                            contentHeight: wifiList.height
                            clip: true
                            boundsBehavior: Flickable.StopAtBounds

                            Column {
                                id: wifiList
                                width: wifiFlick.width
                                Repeater {
                                    model: root.wifiNets
                                    delegate: Column {
                                        id: nr
                                        required property var modelData
                                        readonly property bool busy: root.wifiBusy === modelData.ssid
                                        width: wifiList.width

                                        Item {
                                            width: parent.width; height: 38
                                            Rectangle {
                                                anchors.fill: parent
                                                radius: 8
                                                color: root.accent
                                                visible: wma.containsMouse
                                            }
                                            Glyph {
                                                visible: nr.modelData.inUse
                                                x: 9; anchors.verticalCenter: parent.verticalCenter
                                                width: 14; height: 14
                                                kind: "check"
                                                color: wma.containsMouse ? "white" : pal.fg
                                            }
                                            Text {
                                                x: 30
                                                anchors.verticalCenter: parent.verticalCenter
                                                width: parent.width - 30 - 96
                                                elide: Text.ElideRight
                                                text: nr.modelData.ssid
                                                color: wma.containsMouse ? "white" : pal.fg
                                                font.family: pal.fam; font.pixelSize: 13
                                                font.weight: nr.modelData.inUse ? Font.DemiBold : Font.Normal
                                            }
                                            Text {
                                                visible: nr.busy
                                                anchors.right: parent.right; anchors.rightMargin: 12
                                                anchors.verticalCenter: parent.verticalCenter
                                                text: "Connecting\u2026"
                                                color: pal.fg2
                                                font.family: pal.fam; font.pixelSize: 12
                                            }
                                            Text {
                                                visible: !nr.busy && nr.modelData.inUse && wma.containsMouse
                                                anchors.right: parent.right; anchors.rightMargin: 12
                                                anchors.verticalCenter: parent.verticalCenter
                                                text: "Disconnect"
                                                color: "white"
                                                font.family: pal.fam; font.pixelSize: 12
                                            }
                                            Row {
                                                visible: !nr.busy && !(nr.modelData.inUse && wma.containsMouse)
                                                anchors.right: parent.right; anchors.rightMargin: 10
                                                anchors.verticalCenter: parent.verticalCenter
                                                spacing: 7
                                                Glyph {
                                                    visible: nr.modelData.secure
                                                    anchors.verticalCenter: parent.verticalCenter
                                                    width: 13; height: 13
                                                    kind: "lock"
                                                    color: wma.containsMouse ? "white" : pal.fg2
                                                }
                                                Glyph {
                                                    anchors.verticalCenter: parent.verticalCenter
                                                    width: 16; height: 16
                                                    kind: "wifi"; level: root.sigLevel(nr.modelData.signal)
                                                    color: wma.containsMouse ? "white" : pal.fg
                                                }
                                            }
                                            MouseArea {
                                                id: wma
                                                anchors.fill: parent
                                                hoverEnabled: true
                                                enabled: !nr.busy
                                                onClicked: ui.wifiPick(nr.modelData)
                                            }
                                        }
                                    }
                                }
                            }
                        }

                        Text {
                            visible: root.wifiError !== ""
                            width: parent.width
                            leftPadding: 6; rightPadding: 6
                            wrapMode: Text.WordWrap
                            text: root.wifiError
                            color: "#FF6961"
                            font.family: pal.fam; font.pixelSize: 12
                        }

                        Rectangle { width: parent.width; height: 1; color: pal.sep }
                        Item {
                            width: parent.width; height: 30
                            Rectangle {
                                anchors.fill: parent; radius: 8
                                color: root.accent
                                visible: wsa.containsMouse
                            }
                            Text {
                                x: 10; anchors.verticalCenter: parent.verticalCenter
                                text: "Wi-Fi Settings\u2026"
                                color: wsa.containsMouse ? "white" : pal.fg
                                font.family: pal.fam; font.pixelSize: 13
                            }
                            MouseArea {
                                id: wsa
                                anchors.fill: parent
                                hoverEnabled: true
                                onClicked: { ui.pop = ""; root.openWifiSettings(); }
                            }
                        }
                    }
                }

                // ═════════ Bluetooth devices ═════════
                Item {
                    id: btPop
                    z: 10
                    width: 320
                    height: btCol.height + 24
                    x: Math.max(6, Math.min(ui.width - width * root.barPopupScale - 8, ui.anchorFor("bt") + 14 - width / 2))
                    y: root.barHeight + 6
                    opacity: ui.pop === "bt" ? 1 : 0
                    visible: opacity > 0
                    scale: root.barPopupScale * (ui.pop === "bt" ? 1 : 0.96)
                    transformOrigin: Item.Top
                    Behavior on opacity { NumberAnimation { duration: 110 } }
                    Behavior on scale { NumberAnimation { duration: 140; easing.type: Easing.OutCubic } }

                    LGlass {
                        anchors.fill: parent
                        backdrop: glassBackdrop.item
                        shaderUrl: root.glassShaderUrl
                        liquid: root.liquidActive
                        dark: root.darkMode
                        bx: btPop.x; by: btPop.y
                        cornerR: 22
                        tint: root.glassOpacity
                        thickness: 24
                        strength: 0.7 * root.glassLiquid
                        rim: root.glassRim
                        grain: root.glassGrain
                        blur: root.glassBlur
                        debug: root.glassDebug
                        onShaderError: root.glassState = "failed"
                    }
                    MouseArea { anchors.fill: parent }

                    Column {
                        id: btCol
                        x: 12; y: 12
                        width: parent.width - 24
                        spacing: 6

                        // header: title + settings gear + on/off switch
                        Item {
                            width: parent.width; height: 32
                            Text {
                                x: 6; anchors.verticalCenter: parent.verticalCenter
                                text: "Bluetooth"
                                color: pal.fg
                                font.family: pal.fam; font.pixelSize: 15; font.weight: Font.DemiBold
                            }
                            Row {
                                anchors.right: parent.right; anchors.rightMargin: 4
                                anchors.verticalCenter: parent.verticalCenter
                                spacing: 4
                                Rectangle {
                                    width: 26; height: 26; radius: 7
                                    anchors.verticalCenter: parent.verticalCenter
                                    color: btGearMa.containsMouse ? pal.hover : "transparent"
                                    Glyph {
                                        anchors.centerIn: parent
                                        width: 14; height: 14
                                        kind: "gear"
                                        color: btGearMa.containsMouse ? pal.fg : pal.fg2
                                    }
                                    MouseArea {
                                        id: btGearMa
                                        anchors.fill: parent
                                        hoverEnabled: true
                                        cursorShape: Qt.PointingHandCursor
                                        onClicked: { ui.pop = ""; root.openBtSettings(); }
                                    }
                                }
                                PSwitch {
                                    t: pal
                                    anchors.verticalCenter: parent.verticalCenter
                                    checked: root.btOn
                                    onToggled: { root.setBtPower(!root.btOn); btAfter.restart(); }
                                }
                            }
                        }
                        Rectangle { width: parent.width; height: 1; color: pal.sep }

                        Text {
                            visible: root.btError !== ""
                            width: parent.width
                            wrapMode: Text.WordWrap
                            leftPadding: 6; rightPadding: 6
                            text: root.btError
                            color: "#FF453A"
                            font.family: pal.fam; font.pixelSize: 11
                        }

                        // device list
                        Text {
                            visible: root.btOn && root.btDevices.length === 0
                            width: parent.width; height: 56
                            horizontalAlignment: Text.AlignHCenter; verticalAlignment: Text.AlignVCenter
                            text: (root.btScanning || root.btDiscovering) ? "Searching\u2026" : "No devices found"
                            color: pal.fg2
                            font.family: pal.fam; font.pixelSize: 13
                        }
                        Text {
                            visible: root.btOn && root.btDevices.length > 0
                            leftPadding: 6
                            text: "Devices"
                            color: pal.fg2
                            font.family: pal.fam; font.pixelSize: 11; font.weight: Font.DemiBold
                        }

                        Flickable {
                            id: btFlick
                            visible: root.btOn && root.btDevices.length > 0
                            width: parent.width
                            height: Math.min(btList.height, 300)
                            contentWidth: width
                            contentHeight: btList.height
                            clip: true
                            boundsBehavior: Flickable.StopAtBounds

                            Column {
                                id: btList
                                width: btFlick.width
                                Repeater {
                                    model: root.btDevices
                                    delegate: Item {
                                        id: btDev
                                        required property var modelData
                                        width: btList.width; height: 38
                                        readonly property bool busy: root.btBusy === modelData.address

                                        Rectangle { anchors.fill: parent; radius: 8; color: btMa.containsMouse ? pal.hover : "transparent" }
                                        Glyph {
                                            x: 8; anchors.verticalCenter: parent.verticalCenter
                                            width: 14; height: 14
                                            kind: modelData.icon.indexOf("audio") >= 0 || modelData.icon.indexOf("headphone") >= 0 ? "headphones"
                                                : modelData.icon.indexOf("phone") >= 0 ? "phone"
                                                : modelData.icon.indexOf("keyboard") >= 0 ? "keyboard"
                                                : modelData.icon.indexOf("mouse") >= 0 ? "mouse"
                                                : "bluetooth"
                                            color: modelData.connected ? pal.accent : pal.fg
                                        }
                                        Text {
                                            x: 30; anchors.verticalCenter: parent.verticalCenter; width: parent.width - 126
                                            elide: Text.ElideRight
                                            text: modelData.name || modelData.address
                                            color: pal.fg; font.family: pal.fam; font.pixelSize: 12
                                        }
                                        Text {
                                            property string busyText: btDev.busy
                                                ? (root.btBusyAction === "pair" ? "Pairing\u2026"
                                                   : root.btBusyAction === "disconnect" ? "Disconnecting\u2026"
                                                   : root.btBusyAction === "remove" ? "Forgetting\u2026" : "Connecting\u2026")
                                                : ""
                                            anchors.right: parent.right; anchors.rightMargin: 8
                                            anchors.verticalCenter: parent.verticalCenter
                                            width: 86
                                            horizontalAlignment: Text.AlignRight
                                            elide: Text.ElideRight
                                            text: btDev.busy ? busyText : (modelData.connected ? "Disconnect" : (modelData.paired ? "Connect" : "Pair"))
                                            color: btMa.containsMouse ? pal.accent : pal.fg2
                                            font.family: pal.fam; font.pixelSize: 11
                                        }
                                        MouseArea {
                                            id: btMa
                                            anchors.fill: parent
                                            hoverEnabled: true
                                            onClicked: {
                                                if (btDev.busy) return;
                                                if (modelData.connected) root.disconnectBt(modelData.address);
                                                else if (modelData.paired) root.connectBt(modelData.address);
                                                else root.pairBt(modelData.address);
                                            }
                                        }
                                    }
                                }
                            }
                        }

                        // settings link
                        Rectangle {
                            visible: root.btOn
                            width: parent.width; height: 30
                            color: "transparent"
                            Rectangle {
                                anchors.fill: parent; radius: 8
                                color: root.accent
                                visible: btsa.containsMouse
                            }
                            Glyph {
                                x: 10; anchors.verticalCenter: parent.verticalCenter
                                width: 14; height: 14
                                kind: "gear"
                                color: btsa.containsMouse ? "white" : pal.fg
                            }
                            Text {
                                x: 32; anchors.verticalCenter: parent.verticalCenter
                                text: "Bluetooth Settings\u2026"
                                color: btsa.containsMouse ? "white" : pal.fg
                                font.family: pal.fam; font.pixelSize: 13
                            }
                            MouseArea {
                                id: btsa
                                anchors.fill: parent
                                hoverEnabled: true
                                cursorShape: Qt.PointingHandCursor
                                onClicked: { ui.pop = ""; root.openBtSettings(); }
                            }
                        }
                    }
                }

                // ═════════ power: battery + auto-cpufreq modes (Performance / Balanced / Power Save) ═════════
                Item {
                    id: batPop
                    z: 10
                    width: 264
                    height: batCol.height + 24
                    x: Math.max(6, Math.min(ui.width - width * root.barPopupScale - 8, ui.anchorFor("bat") + 14 - width / 2))
                    y: root.barHeight + 6
                    opacity: ui.pop === "bat" ? 1 : 0
                    visible: opacity > 0
                    scale: root.barPopupScale * (ui.pop === "bat" ? 1 : 0.96)
                    transformOrigin: Item.Top
                    Behavior on opacity { NumberAnimation { duration: 110 } }
                    Behavior on scale { NumberAnimation { duration: 140; easing.type: Easing.OutCubic } }

                    LGlass {
                        anchors.fill: parent
                        backdrop: glassBackdrop.item
                        shaderUrl: root.glassShaderUrl
                        liquid: root.liquidActive
                        dark: root.darkMode
                        bx: batPop.x; by: batPop.y
                        cornerR: 22
                        tint: root.glassOpacity
                        thickness: 24
                        strength: 0.7 * root.glassLiquid
                        rim: root.glassRim
                        grain: root.glassGrain
                        blur: root.glassBlur
                        debug: root.glassDebug
                        onShaderError: root.glassState = "failed"
                    }
                    MouseArea { anchors.fill: parent }          // swallow clicks on empty glass so the popover doesn't close

                    Column {
                        id: batCol
                        x: 12; y: 12
                        width: parent.width - 24
                        spacing: 10

                        // minimal, macOS-style: charge level + state
                        Item {
                            width: parent.width; height: 44
                            Row {
                                anchors.verticalCenter: parent.verticalCenter
                                spacing: 11
                                Item {
                                    width: 36; height: 20
                                    Rectangle {
                                        width: 31; height: 17; radius: 4.5
                                        color: "transparent"
                                        border.width: 1.2; border.color: pal.fg2
                                        Rectangle {
                                            x: 2; y: 2
                                            width: Math.max(2, (parent.width - 4) * Math.min(1, root.batPct / 100))
                                            height: parent.height - 4; radius: 2.5
                                            color: root.charging ? "#30D158" : (root.batPct <= 15 ? "#FF453A" : pal.fg)
                                        }
                                    }
                                    Rectangle { x: 33; y: 6; width: 3; height: 8; radius: 1.5; color: pal.fg2 }
                                }
                                Column {
                                    spacing: 1
                                    Text {
                                        text: root.hasBattery ? root.batPct + "%" : "No battery"
                                        color: root.batPct <= 15 && !root.charging ? "#FF453A" : pal.fg
                                        font.family: pal.fam; font.pixelSize: 20; font.weight: Font.DemiBold
                                    }
                                    Text {
                                        text: root.hasBattery ? root.batLine : "No battery detected"
                                        color: pal.fg2
                                        font.family: pal.fam; font.pixelSize: 12
                                    }
                                }
                            }
                        }

                        Rectangle { width: parent.width; height: 1; color: pal.sep }

                        // everything verbose (health, cycles, power modes, turbo) lives in System Settings → Battery
                        Rectangle {
                            width: parent.width; height: 32; radius: 9
                            color: batSetMa.containsMouse ? pal.hover : "transparent"
                            Row {
                                anchors.left: parent.left; anchors.leftMargin: 8
                                anchors.verticalCenter: parent.verticalCenter
                                spacing: 7
                                Glyph { anchors.verticalCenter: parent.verticalCenter; width: 14; height: 14; kind: "gear"; color: pal.fg2 }
                                Text {
                                    anchors.verticalCenter: parent.verticalCenter
                                    text: "Battery Settings\u2026"
                                    color: pal.fg
                                    font.family: pal.fam; font.pixelSize: 13
                                }
                            }
                            Glyph { anchors.right: parent.right; anchors.rightMargin: 8; anchors.verticalCenter: parent.verticalCenter; width: 12; height: 12; kind: "chevR"; color: pal.fg2 }
                            MouseArea {
                                id: batSetMa
                                anchors.fill: parent
                                hoverEnabled: true
                                cursorShape: Qt.PointingHandCursor
                                onClicked: { ui.pop = ""; root.openSettings("battery"); }
                            }
                        }
                    }
                }

                // ═════════ privacy: active microphone / camera access + revoke permissions ═════════
                Item {
                    id: privPop
                    z: 10
                    width: 368
                    height: Math.min(privCol.height + 28, ui.height - root.barHeight - 20)
                    x: Math.max(6, Math.min(ui.width - width * root.barPopupScale - 8, ui.anchorFor("priv") + 14 - width / 2))
                    y: root.barHeight + 6
                    opacity: ui.pop === "priv" ? 1 : 0
                    visible: opacity > 0
                    scale: root.barPopupScale * (ui.pop === "priv" ? 1 : 0.96)
                    transformOrigin: Item.Top
                    Behavior on opacity { NumberAnimation { duration: 110 } }
                    Behavior on scale { NumberAnimation { duration: 140; easing.type: Easing.OutCubic } }

                    LGlass {
                        anchors.fill: parent
                        backdrop: glassBackdrop.item
                        shaderUrl: root.glassShaderUrl
                        liquid: root.liquidActive
                        dark: root.darkMode
                        bx: privPop.x; by: privPop.y
                        cornerR: 24
                        tint: root.glassOpacity
                        thickness: 24
                        strength: 0.7 * root.glassLiquid
                        rim: root.glassRim
                        grain: root.glassGrain
                        blur: root.glassBlur
                        debug: root.glassDebug
                        onShaderError: root.glassState = "failed"
                    }
                    MouseArea { anchors.fill: parent }

                    Flickable {
                        id: privFlick
                        x: 0; y: 14
                        width: parent.width
                        height: parent.height - 28
                        contentWidth: width
                        contentHeight: privCol.height
                        clip: true
                        boundsBehavior: Flickable.StopAtBounds
                        interactive: contentHeight > height

                        Column {
                            id: privCol
                            x: 16
                            width: privFlick.width - 32
                            spacing: 8

                            // header
                            Item {
                                width: parent.width; height: 30
                                Row {
                                    anchors.verticalCenter: parent.verticalCenter
                                    spacing: 7
                                    Rectangle {
                                        anchors.verticalCenter: parent.verticalCenter
                                        width: 8; height: 8; radius: 4
                                        color: root.privacyCamMic ? "#30D158" : (root.privacyBlocked.length > 0 ? "#FF9F0A" : pal.fg3)
                                    }
                                    Text {
                                        anchors.verticalCenter: parent.verticalCenter
                                        text: "Privacy"
                                        color: pal.fg
                                        font.family: pal.fam; font.pixelSize: 17; font.weight: Font.DemiBold
                                    }
                                }
                                Rectangle {
                                    anchors.right: parent.right; anchors.rightMargin: 2
                                    anchors.verticalCenter: parent.verticalCenter
                                    width: privStatusText.implicitWidth + 18; height: 22; radius: 11
                                    color: pal.tile
                                    border.width: 1; border.color: pal.tileBorder
                                    Text {
                                        id: privStatusText
                                        anchors.centerIn: parent
                                        text: root.privacyCamMic ? (root.privacyEntries.length + " active")
                                              : (root.privacyBlocked.length > 0 ? root.privacyBlocked.length + " blocked" : "Nothing active")
                                        color: root.privacyCamMic ? "#30D158" : (root.privacyBlocked.length > 0 ? "#FF9F0A" : pal.fg2)
                                        font.family: pal.fam; font.pixelSize: 11; font.weight: Font.DemiBold
                                    }
                                }
                            }

                            // active microphone / camera streams
                            Text {
                                visible: root.privacyEntries.length === 0
                                width: parent.width
                                topPadding: 2
                                wrapMode: Text.WordWrap
                                text: "No app is using your microphone or camera."
                                color: pal.fg2
                                font.family: pal.fam; font.pixelSize: 12
                            }
                            Text {
                                visible: root.privacyEntries.length > 0
                                width: parent.width
                                topPadding: 2
                                text: "Active now"
                                color: pal.fg2
                                font.family: pal.fam; font.pixelSize: 11; font.weight: Font.DemiBold
                            }
                            Repeater {
                                model: root.privacyEntries
                                delegate: Rectangle {
                                    id: pRow
                                    required property var modelData
                                    readonly property string elapsed: root.privacyElapsed(pRow.modelData.key)
                                    width: privCol.width
                                    height: 56
                                    radius: 16
                                    color: pal.tile
                                    border.width: 1; border.color: pal.tileBorder

                                    Rectangle {
                                        x: 10; anchors.verticalCenter: parent.verticalCenter
                                        width: 32; height: 32; radius: 16
                                        color: pRow.modelData.color
                                        Glyph { anchors.centerIn: parent; width: 16; height: 16; kind: pRow.modelData.glyph; color: "white" }
                                    }
                                    Column {
                                        x: 52
                                        anchors.verticalCenter: parent.verticalCenter
                                        width: parent.width - 52 - 88
                                        spacing: 2
                                        Text {
                                            width: parent.width; elide: Text.ElideRight
                                            text: pRow.modelData.app
                                            color: pal.fg
                                            font.family: pal.fam; font.pixelSize: 13; font.weight: Font.DemiBold
                                        }
                                        Text {
                                            width: parent.width; elide: Text.ElideRight
                                            text: pRow.modelData.label + (pRow.elapsed !== "" ? " \u00b7 " + pRow.elapsed : "")
                                                + (pRow.modelData.pid > 0 ? " \u00b7 PID " + pRow.modelData.pid : "")
                                                + (pRow.modelData.direct ? " \u00b7 direct device" : "")
                                            color: pal.fg2
                                            font.family: pal.fam; font.pixelSize: 11
                                        }
                                    }
                                    Rectangle {
                                        anchors.right: parent.right; anchors.rightMargin: 10
                                        anchors.verticalCenter: parent.verticalCenter
                                        width: 70; height: 26; radius: 13
                                        color: Qt.rgba(1.0, 0.271, 0.227, 0.16)
                                        border.width: 1; border.color: Qt.rgba(1.0, 0.271, 0.227, 0.35)
                                        Text {
                                            anchors.centerIn: parent
                                            text: "Revoke"
                                            color: "#FF453A"
                                            font.family: pal.fam; font.pixelSize: 11; font.weight: Font.DemiBold
                                        }
                                        MouseArea {
                                            anchors.fill: parent
                                            cursorShape: Qt.PointingHandCursor
                                            onClicked: root.privacyRevoke(pRow.modelData.kind, pRow.modelData.app, pRow.modelData.nodeIds)
                                        }
                                    }
                                }
                            }

                            // quick microphone mute while something is recording
                            Rectangle {
                                visible: root.privacy.mic.length > 0
                                width: privCol.width; height: 44
                                radius: 14
                                color: pal.tile
                                border.width: 1; border.color: pal.tileBorder
                                Glyph {
                                    x: 12; anchors.verticalCenter: parent.verticalCenter
                                    width: 15; height: 15
                                    kind: "mic"; flag: root.micMuted
                                    color: pal.fg
                                }
                                Text {
                                    x: 38; anchors.verticalCenter: parent.verticalCenter
                                    text: root.micMuted ? "Microphone muted" : "Microphone live"
                                    color: pal.fg
                                    font.family: pal.fam; font.pixelSize: 12
                                }
                                Rectangle {
                                    anchors.right: parent.right; anchors.rightMargin: 10
                                    anchors.verticalCenter: parent.verticalCenter
                                    width: 68; height: 26; radius: 13
                                    color: Qt.rgba(1.0, 0.624, 0.039, 0.16)
                                    border.width: 1; border.color: Qt.rgba(1.0, 0.624, 0.039, 0.32)
                                    Text {
                                        anchors.centerIn: parent
                                        text: root.micMuted ? "Unmute" : "Mute"
                                        color: "#FF9F0A"
                                        font.family: pal.fam; font.pixelSize: 11; font.weight: Font.DemiBold
                                    }
                                    MouseArea {
                                        anchors.fill: parent
                                        cursorShape: Qt.PointingHandCursor
                                        onClicked: root.toggleMicMute()
                                    }
                                }
                            }

                            // revoked apps (stay blocked until allowed again)
                            Item {
                                visible: root.privacyBlocked.length > 0
                                width: parent.width; height: 22
                                Text {
                                    anchors.left: parent.left; anchors.leftMargin: 2
                                    anchors.verticalCenter: parent.verticalCenter
                                    text: "Blocked"
                                    color: pal.fg2
                                    font.family: pal.fam; font.pixelSize: 11; font.weight: Font.DemiBold
                                }
                                Rectangle {
                                    visible: root.privacyBlocked.length > 1
                                    anchors.right: parent.right; anchors.rightMargin: 2
                                    anchors.verticalCenter: parent.verticalCenter
                                    width: allowAllText.implicitWidth + 16; height: 22; radius: 11
                                    color: Qt.rgba(0.188, 0.820, 0.345, 0.14)
                                    border.width: 1; border.color: Qt.rgba(0.188, 0.820, 0.345, 0.32)
                                    Text {
                                        id: allowAllText
                                        anchors.centerIn: parent
                                        text: "Allow all"
                                        color: "#30D158"
                                        font.family: pal.fam; font.pixelSize: 10; font.weight: Font.DemiBold
                                    }
                                    MouseArea {
                                        anchors.fill: parent
                                        cursorShape: Qt.PointingHandCursor
                                        onClicked: root.privacyAllowAll()
                                    }
                                }
                            }
                            Repeater {
                                model: root.privacyBlocked
                                delegate: Rectangle {
                                    id: bRow
                                    required property var modelData
                                    width: privCol.width; height: 44
                                    radius: 14
                                    color: pal.tile
                                    border.width: 1; border.color: pal.tileBorder
                                    Glyph {
                                        x: 12; anchors.verticalCenter: parent.verticalCenter
                                        width: 15; height: 15
                                        kind: bRow.modelData.kind === "mic" ? "mic" : "camera"
                                        flag: true
                                        color: pal.fg2
                                    }
                                    Column {
                                        x: 38
                                        anchors.verticalCenter: parent.verticalCenter
                                        width: parent.width - 38 - 82
                                        spacing: 1
                                        Text {
                                            width: parent.width; elide: Text.ElideRight
                                            text: bRow.modelData.app
                                            color: pal.fg
                                            font.family: pal.fam; font.pixelSize: 12
                                        }
                                        Text {
                                            width: parent.width; elide: Text.ElideRight
                                            text: root.privacyKindLabel(bRow.modelData.kind) + " \u00b7 blocked"
                                            color: pal.fg2
                                            font.family: pal.fam; font.pixelSize: 10
                                        }
                                    }
                                    Rectangle {
                                        anchors.right: parent.right; anchors.rightMargin: 10
                                        anchors.verticalCenter: parent.verticalCenter
                                        width: 62; height: 26; radius: 13
                                        color: Qt.rgba(0.188, 0.820, 0.345, 0.14)
                                        border.width: 1; border.color: Qt.rgba(0.188, 0.820, 0.345, 0.32)
                                        Text {
                                            anchors.centerIn: parent
                                            text: "Allow"
                                            color: "#30D158"
                                            font.family: pal.fam; font.pixelSize: 11; font.weight: Font.DemiBold
                                        }
                                        MouseArea {
                                            anchors.fill: parent
                                            cursorShape: Qt.PointingHandCursor
                                            onClicked: root.privacyAllow(bRow.modelData.key)
                                        }
                                    }
                                }
                            }

                            Text {
                                width: parent.width
                                topPadding: 2
                                wrapMode: Text.WordWrap
                                text: "Revoke disconnects the app from the device and keeps it blocked until you choose Allow. Apps using the camera directly (not through PipeWire) are closed when revoked."
                                color: pal.fg3
                                font.family: pal.fam; font.pixelSize: 11
                            }
                        }
                    }
                }

                // ═════════ calendar ═════════
                Item {
                    id: cal
                    z: 10
                    width: 310
                    height: calCol.height + 28
                    x: Math.max(6, ui.width - width - 8)
                    y: root.barHeight + 6
                    opacity: ui.pop === "cal" ? 1 : 0
                    visible: opacity > 0
                    scale: root.barPopupScale * (ui.pop === "cal" ? 1 : 0.96)
                    transformOrigin: Item.TopRight
                    Behavior on opacity { NumberAnimation { duration: 110 } }
                    Behavior on scale { NumberAnimation { duration: 140; easing.type: Easing.OutCubic } }

                    LGlass {
                        anchors.fill: parent
                        backdrop: glassBackdrop.item
                        shaderUrl: root.glassShaderUrl
                        liquid: root.liquidActive
                        dark: root.darkMode
                        bx: cal.x; by: cal.y
                        cornerR: 24
                        tint: root.glassOpacity
                        thickness: 26
                        strength: 0.8 * root.glassLiquid
                        rim: root.glassRim
                        grain: root.glassGrain
                        blur: root.glassBlur
                        debug: root.glassDebug
                        onShaderError: root.glassState = "failed"
                    }
                    Column {
                        id: calCol
                        x: 16; y: 14
                        width: parent.width - 32
                        spacing: 8

                        Text {
                            text: Qt.formatDateTime(clock.date, "dddd")
                            color: pal.fg2
                            font.family: pal.fam; font.pixelSize: 12; font.weight: Font.DemiBold
                        }
                        Text {
                            text: Qt.formatDateTime(clock.date, "d MMMM yyyy")
                            color: pal.fg
                            font.family: pal.fam; font.pixelSize: 22; font.weight: Font.DemiBold
                        }
                        Item { width: 1; height: 2 }
                        Item {
                            width: parent.width; height: 26
                            Text {
                                anchors.verticalCenter: parent.verticalCenter
                                text: Qt.locale().monthName(ui.calMonth, Locale.LongFormat) + " " + ui.calYear
                                color: pal.fg
                                font.family: pal.fam; font.pixelSize: 14; font.weight: Font.DemiBold
                            }
                            Row {
                                anchors.right: parent.right
                                anchors.verticalCenter: parent.verticalCenter
                                spacing: 2
                                Repeater {
                                    model: [{ k: "chevL", d: -1 }, { k: "chevR", d: 1 }]
                                    delegate: Rectangle {
                                        required property var modelData
                                        width: 26; height: 26; radius: 13
                                        color: cna.containsMouse ? pal.hover : "transparent"
                                        Glyph { anchors.centerIn: parent; width: 13; height: 13; kind: parent.modelData.k; color: pal.fg }
                                        MouseArea { id: cna; anchors.fill: parent; hoverEnabled: true; onClicked: ui.shiftMonth(parent.modelData.d) }
                                    }
                                }
                            }
                        }
                        Row {
                            Repeater {
                                model: 7
                                delegate: Text {
                                    required property int index
                                    width: calCol.width / 7
                                    horizontalAlignment: Text.AlignHCenter
                                    text: Qt.locale().dayName((index + (root.weekStartsMonday ? 1 : 0)) % 7, Locale.ShortFormat).substring(0, 2)
                                    color: pal.fg2
                                    font.family: pal.fam; font.pixelSize: 11; font.weight: Font.DemiBold
                                }
                            }
                        }
                        Grid {
                            columns: 7
                            Repeater {
                                model: ui.calData
                                delegate: Item {
                                    required property var modelData
                                    width: calCol.width / 7
                                    height: 32
                                    Rectangle {
                                        anchors.centerIn: parent
                                        width: 28; height: 28; radius: 14
                                        color: parent.modelData.today ? root.accent : "transparent"
                                    }
                                    Text {
                                        anchors.centerIn: parent
                                        text: parent.modelData.n
                                        color: parent.modelData.today ? "white" : (parent.modelData.cur ? pal.fg : pal.fg3)
                                        font.family: pal.fam
                                        font.pixelSize: 13
                                        font.weight: parent.modelData.today ? Font.DemiBold : Font.Normal
                                    }
                                }
                            }
                        }
                    }
                }

                // ═════════ Control Center ═════════
                // No panel behind it: every tile and every button is its own piece of Liquid Glass.
                Item {
                    id: cc
                    z: 10
                    width: 340
                    height: ccCol.height
                    x: Math.max(8, ui.width - width - 10)
                    y: root.barHeight + 6
                    opacity: ui.pop === "cc" ? 1 : 0
                    visible: opacity > 0
                    scale: root.barPopupScale * (ui.pop === "cc" ? 1 : 0.96)
                    transformOrigin: Item.TopRight
                    Behavior on opacity { NumberAnimation { duration: 110 } }
                    Behavior on scale { NumberAnimation { duration: 140; easing.type: Easing.OutCubic } }
                    onVisibleChanged: if (visible) { root.refreshWifi(); root.refreshBt(); root.refreshBrightness(); }

                    ShaderEffectSource {
                        id: ccSrc
                        sourceItem: glassBackdrop.item
                        hideSource: true
                        live: true
                        visible: false
                        sourceRect: Qt.rect(cc.x - 64 * root.barPopupScale, cc.y - 64 * root.barPopupScale,
                                            cc.width + 128 * root.barPopupScale, cc.height + 128 * root.barPopupScale)
                    }
                    MultiEffect {
                        id: ccBlurFx
                        source: ccSrc
                        width: ccSrc.sourceRect.width; height: ccSrc.sourceRect.height
                        blurEnabled: true
                        blurMax: 64
                        blur: Math.min(1.0, (ccg.blur * ccg.blurMul) * 1.4 / 64.0)
                        autoPaddingEnabled: false
                        visible: false
                    }
                    // real Gaussian pre-blur of the backdrop (Qt MultiEffect): the glass shader refracts THIS texture,
                    // so there are no sampled copies of the background any more
                    ShaderEffectSource {
                        id: ccBlur
                        sourceItem: ccBlurFx
                        live: true
                        visible: false
                    }
                    MultiEffect {
                        id: ccBlur2Fx
                        source: ccBlur
                        width: ccSrc.sourceRect.width; height: ccSrc.sourceRect.height
                        blurEnabled: (ccg.blur * ccg.blurMul) * 1.4 / 64.0 > 1.0
                        blurMax: 64
                        blur: Math.max(0.0, Math.min(1.0, (ccg.blur * ccg.blurMul) * 1.4 / 64.0 - 1.0))
                        autoPaddingEnabled: false
                        visible: false
                    }
                    // second Gaussian pass: only active when the slider goes past a single pass's 64 px limit
                    ShaderEffectSource {
                        id: ccBlur2
                        sourceItem: (ccg.blur * ccg.blurMul) * 1.4 / 64.0 > 1.0 ? ccBlur2Fx : null
                        live: true
                        visible: false
                    }
                    GlassCtx {
                        id: ccg
                        src: (blur * blurMul) * 1.4 / 64.0 > 1.0 ? ccBlur2 : ccBlur
                        srcRect: ccSrc.sourceRect
                        frame: ui
                        liquid: root.liquidActive
                        shaderUrl: root.glassShaderUrl
                        dark: root.darkMode
                        tint: root.glassOpacity
                        strength: root.glassLiquid
                        rim: root.glassRim
                        grain: root.glassGrain
                        blur: root.glassBlur
                        debug: root.glassDebug
                        onFailed: root.glassState = "failed"
                    }

                    // ── the controls themselves (instantiated by the grid below) ──
                    function ccComp(id) {
                        switch (id) {
                        case "wifi": return cWifi;
                        case "bluetooth": return cBt;
                        case "battery": return cBattery;
                        case "airplane": return cAirplane;
                        case "focus": return cFocus;
                        case "reminders": return cReminders;
                        case "nightshift": return cNight;
                        case "keepawake": return cAwake;
                        case "darkmode": return cDark;
                        case "nowplaying": return cNowPlaying;
                        case "display": return cDisplay;
                        case "sound": return cSound;
                        case "record": return cRecord;
                        }
                        return null;
                    }
                    Component {
                        id: cWifi
                        CCTile {
                            t: pal; gx: ccg
                            CCBtn {
                                t: pal; gx: ccg
                                x: 12; anchors.verticalCenter: parent.verticalCenter
                                kind: "wifi"; level: root.wifiOn ? (root.wifiLevel || 3) : 3
                                on: root.wifiOn
                                onClicked: root.toggleWifi()
                            }
                            MouseArea {
                                x: 56; width: parent.width - 56; height: parent.height
                                onClicked: ui.openPop("wifi", ui.width)
                            }
                            Glyph {
                                x: parent.width - 22; anchors.verticalCenter: parent.verticalCenter
                                width: 12; height: 12
                                kind: "chevR"; color: pal.fg2
                            }
                            Column {
                                x: 62; anchors.verticalCenter: parent.verticalCenter
                                width: parent.width - 62 - 24
                                spacing: 1
                                Text { text: "Wi-Fi"; color: pal.fg; font.family: pal.fam; font.pixelSize: 13; font.weight: Font.DemiBold }
                                Text {
                                    width: parent.width; elide: Text.ElideRight
                                    text: !root.wifiOn ? "Off" : (root.wifiSsid !== "" ? root.wifiSsid : "Not Connected")
                                    color: pal.fg2; font.family: pal.fam; font.pixelSize: 12
                                }
                            }
                        }
                    }
                    Component {
                        id: cBt
                        CCTile {
                            t: pal; gx: ccg
                            CCBtn {
                                t: pal; gx: ccg; anchors.centerIn: parent
                                kind: "bluetooth"; on: root.btOn
                                onClicked: root.toggleBt()
                            }
                        }
                    }
                    Component {
                        id: cBattery
                        CCTile {
                            t: pal; gx: ccg
                            Item {
                                x: 12; anchors.verticalCenter: parent.verticalCenter
                                width: 34; height: 34
                                Rectangle {
                                    anchors.centerIn: parent
                                    width: 27; height: 14; radius: 4
                                    color: "transparent"; border.width: 1.2; border.color: pal.fg2
                                    Rectangle {
                                        x: 2; y: 2
                                        width: Math.max(2, (parent.width - 4) * Math.min(1, root.batPct / 100))
                                        height: parent.height - 4; radius: 2.5
                                        color: root.charging ? "#30D158" : (root.batPct <= 15 ? "#FF453A" : pal.fg)
                                    }
                                }
                                Rectangle {
                                    x: 29; y: 10; width: 3; height: 6; radius: 1.5; color: pal.fg2
                                }
                            }
                            Column {
                                x: 62; anchors.verticalCenter: parent.verticalCenter
                                width: parent.width - 62 - 24
                                spacing: 1
                                Text { text: "Battery"; color: pal.fg; font.family: pal.fam; font.pixelSize: 13; font.weight: Font.DemiBold }
                                Text {
                                    width: parent.width; elide: Text.ElideRight
                                    text: !root.hasBattery ? "No battery"
                                          : root.bat.state === UPowerDeviceState.FullyCharged ? root.batPct + "% \u00b7 Fully Charged"
                                          : root.bat.state === UPowerDeviceState.Charging ? root.batPct + "% \u00b7 Charging"
                                          : root.bat.state === UPowerDeviceState.Discharging ? root.batPct + "% \u00b7 " + root.batLine
                                          : root.batPct + "% \u00b7 Plugged in"
                                    color: root.hasBattery && root.batPct <= 15 && !root.charging ? "#FF453A" : pal.fg2
                                    font.family: pal.fam; font.pixelSize: 12
                                }
                            }
                            Glyph { x: parent.width - 22; anchors.verticalCenter: parent.verticalCenter; width: 12; height: 12; kind: "chevR"; color: pal.fg2 }
                            MouseArea {
                                anchors.fill: parent
                                onClicked: { root.cpufreqProbe(); root.refreshBatteryExtras(); ui.openPop("bat", ui.width); }
                            }
                        }
                    }
                    Component {
                        id: cAirplane
                        CCTile {
                            t: pal; gx: ccg
                            CCBtn {
                                t: pal; gx: ccg; anchors.centerIn: parent
                                kind: "airplane"; on: root.airplane
                                onClicked: root.toggleAirplane()
                            }
                        }
                    }
                    Component {
                        id: cFocus
                        CCTile {
                            t: pal; gx: ccg
                            CCBtn {
                                t: pal; gx: ccg
                                x: 12; anchors.verticalCenter: parent.verticalCenter
                                kind: "moon"; on: root.dnd
                                onClicked: root.toggleDnd()
                            }
                            Column {
                                x: 62; anchors.verticalCenter: parent.verticalCenter
                                spacing: 1
                                Text { text: "Focus"; color: pal.fg; font.family: pal.fam; font.pixelSize: 13; font.weight: Font.DemiBold }
                                Text { text: root.dnd ? "Do Not Disturb" : "Off"; color: pal.fg2; font.family: pal.fam; font.pixelSize: 12 }
                            }
                        }
                    }
                    Component {
                        id: cReminders
                        CCTile {
                            t: pal; gx: ccg
                            CCBtn {
                                t: pal; gx: ccg
                                x: 12; anchors.verticalCenter: parent.verticalCenter
                                kind: "reminders"
                                on: root.remOverdue > 0
                                onTint: "#FF9F0A"
                                onClicked: ui.openPop("rem", 0)
                            }
                            Column {
                                x: 62; anchors.verticalCenter: parent.verticalCenter
                                width: parent.width - 62 - 24
                                spacing: 1
                                Text {
                                    text: "Reminders"
                                    color: pal.fg
                                    font.family: pal.fam; font.pixelSize: 13; font.weight: Font.DemiBold
                                }
                                Text {
                                    width: parent.width
                                    elide: Text.ElideRight
                                    text: root.remPending === 0 ? "None scheduled"
                                          : (root.remOverdue > 0 ? root.remOverdue + " due now"
                                          : (root.remNext ? root.remRel(root.remNext.due) : ""))
                                    color: root.remOverdue > 0 ? "#FF9F0A" : pal.fg2
                                    font.family: pal.fam; font.pixelSize: 12
                                }
                            }
                            Glyph {
                                x: parent.width - 22; anchors.verticalCenter: parent.verticalCenter
                                width: 12; height: 12
                                kind: "chevR"; color: pal.fg2
                            }
                            MouseArea {
                                x: 56; width: parent.width - 56; height: parent.height
                                onClicked: ui.openPop("rem", 0)
                            }
                        }
                    }
                    Component {
                        id: cRecord
                        CCTile {
                            t: pal; gx: ccg
                            CCBtn {
                                t: pal; gx: ccg
                                x: 12; anchors.verticalCenter: parent.verticalCenter
                                kind: root.recording ? "stoprec" : "record"; on: root.recording; onTint: "#FF453A"
                                onClicked: root.toggleRecording()
                            }
                            Column {
                                x: 62; anchors.verticalCenter: parent.verticalCenter
                                width: parent.width - 62 - 10
                                spacing: 1
                                Text { width: parent.width; elide: Text.ElideRight; text: root.recording ? "Stop" : "Record"; color: pal.fg; font.family: pal.fam; font.pixelSize: 13; font.weight: Font.DemiBold }
                                Text { width: parent.width; elide: Text.ElideRight; text: root.recording ? root.recTime() : "Screen"; color: root.recording ? "#FF453A" : pal.fg2; font.family: pal.fam; font.pixelSize: 12 }
                            }
                        }
                    }
                    Component {
                        id: cNight
                        CCTile {
                            t: pal; gx: ccg
                            CCBtn {
                                t: pal; gx: ccg; anchors.centerIn: parent
                                kind: "nightshift"; on: root.nightOn
                                onClicked: root.nightOn = !root.nightOn
                            }
                        }
                    }
                    Component {
                        id: cAwake
                        CCTile {
                            t: pal; gx: ccg
                            CCBtn {
                                t: pal; gx: ccg; anchors.centerIn: parent
                                kind: "coffee"; on: root.keepAwake
                                onClicked: root.keepAwake = !root.keepAwake
                            }
                        }
                    }
                    Component {
                        id: cDark
                        CCTile {
                            t: pal; gx: ccg
                            CCBtn {
                                t: pal; gx: ccg; anchors.centerIn: parent
                                kind: "contrast"; on: root.darkMode
                                onClicked: root.darkMode = !root.darkMode
                            }
                        }
                    }
                    Component {
                        id: cNowPlaying
                        CCTile {
                            id: np
                            t: pal; gx: ccg
                            readonly property var pl: root.player
                            Rectangle {
                                id: art
                                x: 12; y: 12
                                width: 52; height: 52; radius: 10
                                color: pal.btnOff
                                Glyph { visible: artImg.status !== Image.Ready; anchors.centerIn: parent; width: 22; height: 22; kind: "note"; color: pal.fg2 }
                                // `clip: true` only clips to a plain rectangle, so the cover is masked with a rounded shape instead
                                Item {
                                    id: artMask
                                    anchors.fill: parent
                                    visible: false
                                    layer.enabled: true
                                    layer.smooth: true
                                    Rectangle { anchors.fill: parent; radius: art.radius; color: "black" }
                                }
                                Image {
                                    id: artImg
                                    anchors.fill: parent
                                    source: np.pl && np.pl.trackArtUrl ? np.pl.trackArtUrl : ""
                                    fillMode: Image.PreserveAspectCrop
                                    asynchronous: true
                                    smooth: true
                                    layer.enabled: true
                                    layer.smooth: true
                                    layer.effect: MultiEffect {
                                        maskEnabled: true
                                        maskSource: artMask
                                        maskThresholdMin: 0.5
                                        maskSpreadAtMin: 1.0
                                    }
                                }
                                // hairline edge like the macOS cover art
                                Rectangle {
                                    anchors.fill: parent
                                    radius: art.radius
                                    color: "transparent"
                                    border.width: 1
                                    border.color: pal.dark ? Qt.rgba(1, 1, 1, 0.12) : Qt.rgba(0, 0, 0, 0.10)
                                }
                            }
                            Column {
                                x: 12; y: 66
                                width: parent.width - 24
                                spacing: 1
                                Text {
                                    width: parent.width; elide: Text.ElideRight
                                    text: np.pl && np.pl.trackTitle ? np.pl.trackTitle : "Now Playing"
                                    color: np.pl ? pal.fg : pal.fg2
                                    font.family: pal.fam; font.pixelSize: 13; font.weight: Font.DemiBold
                                }
                                Text {
                                    visible: np.pl !== null && np.pl !== undefined
                                    width: parent.width; elide: Text.ElideRight
                                    text: np.pl && np.pl.trackArtist ? np.pl.trackArtist : ""
                                    color: pal.fg2; font.family: pal.fam; font.pixelSize: 12
                                }
                            }
                            Row {
                                anchors.horizontalCenter: parent.horizontalCenter
                                y: parent.height - 38
                                spacing: 2
                                opacity: np.pl ? 1 : 0.4
                                Repeater {
                                    model: ["prev", "play", "next"]
                                    delegate: Item {
                                        id: pbtn
                                        required property string modelData
                                        width: 32; height: 30
                                        Glyph {
                                            anchors.centerIn: parent
                                            width: 26; height: 26
                                            kind: pbtn.modelData === "play" ? (np.pl && np.pl.isPlaying ? "pause" : "play") : pbtn.modelData
                                            color: pal.fg
                                            scale: pma.pressed ? 0.88 : 1
                                            Behavior on scale { NumberAnimation { duration: 230; easing.type: Easing.OutBack; easing.overshoot: 3.2 } }
                                        }
                                        MouseArea {
                                            id: pma
                                            anchors.fill: parent
                                            enabled: np.pl !== null && np.pl !== undefined
                                            onClicked: {
                                                if (pbtn.modelData === "prev") np.pl.previous();
                                                else if (pbtn.modelData === "next") np.pl.next();
                                                else np.pl.togglePlaying();
                                            }
                                        }
                                    }
                                }
                            }
                        }
                    }
                    Component {
                        id: cDisplay
                        CCTile {
                            t: pal; gx: ccg
                            radius: 26
                            Text {
                                x: 14; y: 8
                                text: "Display"
                                color: pal.fg; font.family: pal.fam; font.pixelSize: 12; font.weight: Font.DemiBold
                            }
                            CCSlider {
                                t: pal
                                x: 12; y: 28
                                width: parent.width - 24
                                value: root.brightness
                                leftKind: "sun"; leftLevel: 1
                                rightKind: "sun"; rightLevel: 3
                                onMoved: v => root.setBrightness(v)
                            }
                        }
                    }
                    Component {
                        id: cSound
                        CCTile {
                            t: pal; gx: ccg
                            radius: 26
                            Text {
                                x: 14; y: 8
                                text: "Sound"
                                color: pal.fg; font.family: pal.fam; font.pixelSize: 12; font.weight: Font.DemiBold
                            }
                            CCSlider {
                                t: pal
                                x: 12; y: 28
                                width: parent.width - 24 - 36
                                value: root.muted ? 0 : root.volume
                                leftKind: "speaker"; leftLevel: 1
                                rightKind: "speaker"; rightLevel: 3
                                onMoved: v => root.setVolume(v)
                            }
                            CCBtn {
                                t: pal; gx: ccg
                                d: 28
                                x: parent.width - 12 - 28; y: 28
                                kind: "speaker"; level: root.muted ? 0 : 3
                                on: root.muted
                                onClicked: root.toggleMute()
                            }
                        }
                    }

                    Column {
                        id: ccCol
                        x: 0; y: 0
                        width: parent.width
                        spacing: 10

                        // ── privacy: which apps use the microphone / camera / screen (only while something is active) ──
                        Item {
                            id: ccPriv
                            visible: (root.privacyAny || root.privacyBlocked.length > 0) && root.barWidgetEnabled("privacy")
                            width: parent.width
                            height: visible ? 36 + root.privacyRows.length * 46 + 4 : 0
                            CCTile { anchors.fill: parent; t: pal; gx: ccg; radius: 22 }
                            Item {
                                id: ccPrivHead
                                x: 14; y: 9
                                width: parent.width - 28; height: 20
                                Row {
                                    anchors.verticalCenter: parent.verticalCenter
                                    spacing: 6
                                    Rectangle {
                                        anchors.verticalCenter: parent.verticalCenter
                                        width: 7; height: 7; radius: 3.5
                                        color: root.privacyCamMic ? "#30D158" : (root.privacyBlocked.length > 0 ? "#FF9F0A" : "#BF5AF2")
                                    }
                                    Text {
                                        anchors.verticalCenter: parent.verticalCenter
                                        text: "Privacy"
                                        color: pal.fg
                                        font.family: pal.fam; font.pixelSize: 12; font.weight: Font.DemiBold
                                    }
                                }
                            }
                            Column {
                                x: 8; y: 36
                                width: parent.width - 16
                                Repeater {
                                    model: root.privacyRows
                                    delegate: Item {
                                        id: pr
                                        required property var modelData
                                        readonly property bool canToggle: modelData.k === "mic" || modelData.k === "cam"
                                        readonly property bool denied: !!modelData.revoked
                                        width: parent.width; height: 46
                                        // the device icon itself is the toggle: green when allowed, orange with a slash when denied
                                        Rectangle {
                                            x: 4
                                            anchors.verticalCenter: parent.verticalCenter
                                            width: 30; height: 30; radius: 15
                                            color: pr.canToggle ? (pr.denied ? "#FF9F0A" : "#30D158") : "#BF5AF2"
                                            Glyph {
                                                anchors.centerIn: parent
                                                width: 15; height: 15
                                                kind: pr.modelData.glyph
                                                flag: pr.canToggle ? pr.denied : false
                                                color: "white"
                                            }
                                            MouseArea {
                                                anchors.fill: parent
                                                enabled: pr.canToggle
                                                cursorShape: pr.canToggle ? Qt.PointingHandCursor : Qt.ArrowCursor
                                                onClicked: {
                                                    if (!pr.canToggle) return;
                                                    if (pr.denied) root.privacyAllowKind(pr.modelData.k);
                                                    else root.privacyRevokeAll(pr.modelData.k);
                                                }
                                            }
                                        }
                                        Column {
                                            x: 44
                                            anchors.verticalCenter: parent.verticalCenter
                                            width: parent.width - 44 - (pr.modelData.k === "rec" ? 64 : 6)
                                            spacing: 1
                                            Text { width: parent.width; elide: Text.ElideRight; text: pr.modelData.title; color: pal.fg; font.family: pal.fam; font.pixelSize: 13; font.weight: Font.DemiBold }
                                            Text { width: parent.width; elide: Text.ElideRight; text: pr.modelData.sub; color: pal.fg2; font.family: pal.fam; font.pixelSize: 11 }
                                        }
                                        Rectangle {
                                            visible: pr.modelData.k === "rec"
                                            anchors.right: parent.right; anchors.rightMargin: 4
                                            anchors.verticalCenter: parent.verticalCenter
                                            width: 54; height: 24; radius: 12
                                            color: "#FF453A"
                                            Text { anchors.centerIn: parent; text: "Stop"; color: "white"; font.family: pal.fam; font.pixelSize: 12; font.weight: Font.DemiBold }
                                            MouseArea { anchors.fill: parent; onClicked: root.toggleRecording() }
                                        }
                                    }
                                }
                            }
                        }

                        // ── the control grid ──
                        Item {
                            id: ccGrid
                            width: parent.width
                            height: Math.max(66, root.ccPlan.rows * 76 - 10)
                            readonly property real cw: (width - 30) / 4
                            readonly property real chh: 66

                            Text {
                                visible: root.ccPlan.items.length === 0
                                anchors.centerIn: parent
                                text: "No controls. Use Edit Controls to add some."
                                color: pal.fg2; font.family: pal.fam; font.pixelSize: 12
                            }

                            Repeater {
                                model: root.ccCatalog
                                delegate: Item {
                                    id: ct
                                    required property var modelData
                                    readonly property var slot: {
                                        var it = root.ccPlan.items;
                                        for (var i = 0; i < it.length; i++) if (it[i].id === modelData.id) return it[i];
                                        return null;
                                    }
                                    property real dx: 0
                                    property real dy: 0
                                    property bool dragging: false

                                    visible: slot !== null
                                    x: (slot ? slot.col * (ccGrid.cw + 10) : 0) + dx
                                    y: (slot ? slot.row * (ccGrid.chh + 10) : 0) + dy
                                    width: slot ? slot.w * ccGrid.cw + (slot.w - 1) * 10 : 0
                                    height: slot ? slot.h * ccGrid.chh + (slot.h - 1) * 10 : 0
                                    z: dragging ? 100 : 0
                                    scale: dragging ? 1.04 : 1
                                    Behavior on x { enabled: !ct.dragging; NumberAnimation { duration: 180; easing.type: Easing.OutCubic } }
                                    Behavior on y { enabled: !ct.dragging; NumberAnimation { duration: 180; easing.type: Easing.OutCubic } }
                                    Behavior on scale { NumberAnimation { duration: 110; easing.type: Easing.OutCubic } }

                                    Loader {
                                        anchors.fill: parent
                                        active: ct.slot !== null
                                        sourceComponent: cc.ccComp(ct.modelData.id)
                                    }

                                    // edit mode: this layer sits above the control, so clicks drag it instead of using it
                                    MouseArea {
                                        id: dragArea
                                        anchors.fill: parent
                                        z: 50
                                        enabled: ui.ccEdit
                                        visible: ui.ccEdit      // a hidden area can't leave the grab cursor behind
                                        preventStealing: true
                                        cursorShape: !ui.ccEdit ? Qt.ArrowCursor : (ct.dragging ? Qt.ClosedHandCursor : Qt.OpenHandCursor)
                                        property point startP: Qt.point(0, 0)
                                        onPressed: mouse => {
                                            var q = mapToItem(ccGrid, mouse.x, mouse.y);
                                            startP = Qt.point(q.x, q.y);
                                            ct.dragging = true;
                                        }
                                        onPositionChanged: mouse => {
                                            if (!pressed) return;
                                            var q = mapToItem(ccGrid, mouse.x, mouse.y);
                                            ct.dx = q.x - startP.x;
                                            ct.dy = q.y - startP.y;
                                        }
                                        onReleased: mouse => {
                                            var q = mapToItem(ccGrid, mouse.x, mouse.y);
                                            ct.dragging = false;
                                            ct.dx = 0; ct.dy = 0;
                                            root.ccDrop(ct.modelData.id, q.x, q.y, ccGrid.cw, ccGrid.chh, ccGrid.height);
                                        }
                                        onCanceled: { ct.dragging = false; ct.dx = 0; ct.dy = 0; }
                                    }

                                    // remove badge
                                    Rectangle {
                                        visible: ui.ccEdit
                                        z: 60
                                        x: -5; y: -5
                                        width: 22; height: 22; radius: 11
                                        color: pal.dark ? "#636366" : "#8E8E93"
                                        border.width: 1.5
                                        border.color: pal.dark ? Qt.rgba(1, 1, 1, 0.35) : "white"
                                        Rectangle { anchors.centerIn: parent; width: 10; height: 2; radius: 1; color: "white" }
                                        MouseArea {
                                            anchors.fill: parent; anchors.margins: -3
                                            onClicked: root.ccRemove(ct.modelData.id)
                                        }
                                    }
                                }
                            }
                        }

                        // ── edit mode: controls that are not on the grid yet ──
                        Column {
                            visible: ui.ccEdit && ccAddRep.count > 0
                            width: parent.width
                            spacing: 8
                            Text {
                                leftPadding: 4
                                text: "Add Controls"
                                color: pal.fg2
                                font.family: pal.fam; font.pixelSize: 12; font.weight: Font.DemiBold
                            }
                            Flow {
                                width: parent.width
                                spacing: 8
                                Repeater {
                                    id: ccAddRep
                                    model: root.ccCatalog.filter(function (d) { return root.ccControls.indexOf(d.id) < 0; })
                                    delegate: CCTile {
                                        id: chip
                                        required property var modelData
                                        t: pal; gx: ccg
                                        radius: 17
                                        width: chipRow.implicitWidth + 24; height: 34
                                        Row {
                                            id: chipRow
                                            anchors.centerIn: parent
                                            spacing: 7
                                            Rectangle {
                                                width: 18; height: 18; radius: 9
                                                color: "#30D158"
                                                anchors.verticalCenter: parent.verticalCenter
                                                Text { anchors.centerIn: parent; text: "+"; color: "white"; font.pixelSize: 14; font.weight: Font.Bold }
                                            }
                                            Glyph {
                                                width: 16; height: 16
                                                anchors.verticalCenter: parent.verticalCenter
                                                kind: chip.modelData.glyph; color: pal.fg
                                            }
                                            Text {
                                                anchors.verticalCenter: parent.verticalCenter
                                                text: chip.modelData.label
                                                color: pal.fg; font.family: pal.fam; font.pixelSize: 12
                                            }
                                        }
                                        MouseArea { anchors.fill: parent; onClicked: root.ccAdd(chip.modelData.id) }
                                    }
                                }
                            }
                        }

                        // ── edit controls / done ──
                        Item {
                            width: parent.width; height: 28
                            Row {
                                anchors.centerIn: parent
                                spacing: 8
                                CCPill {
                                    visible: ui.ccEdit
                                    t: pal; gx: ccg
                                    text: "Reset"
                                    onClicked: root.ccControls = root.ccDefault.slice()
                                }
                                CCPill {
                                    t: pal; gx: ccg
                                    text: ui.ccEdit ? "Done" : "Edit Controls"
                                    strong: ui.ccEdit
                                    onClicked: ui.ccEdit = !ui.ccEdit
                                }
                            }
                        }
                    }
                }
            }
        }

        // ═════════ Window switcher (ALT + TAB) lives in its OWN layer (namespace "macswitch") ═════════
        PanelWindow {
            id: swWin
            screen: perScreen.modelData
            visible: (root.swOpen && ui.toastScreen) || swPanel.opacity > 0
            onVisibleChanged: root.popCount += (visible ? 1 : -1)     // keeps the window-geometry poller running while it is open
            anchors { left: true; right: true; top: true; bottom: true }
            color: "transparent"
            exclusionMode: ExclusionMode.Ignore

            WlrLayershell.namespace: "macswitch"
            WlrLayershell.layer: WlrLayer.Overlay
            WlrLayershell.keyboardFocus: (root.swOpen && ui.toastScreen) ? WlrKeyboardFocus.Exclusive : WlrKeyboardFocus.None

            Item {
                id: swRoot
                anchors.fill: parent
                focus: true
                // a workspace-switch backdrop refresh blanks the whole shell while it grabs a clean
                // frame; the switcher glass must not appear in that frame either
                opacity: ui.glassRefreshing ? 0 : 1
                Behavior on opacity { NumberAnimation { duration: 80; easing.type: Easing.OutCubic } }

                // releasing ALT switches to the selected app; TAB / SHIFT+TAB / arrows cycle; ESC cancels
                Keys.onPressed: event => {
                    if (event.key === Qt.Key_Tab || event.key === Qt.Key_Right) { root.swNext(1); event.accepted = true; }
                    else if (event.key === Qt.Key_Backtab || event.key === Qt.Key_Left) { root.swNext(-1); event.accepted = true; }
                    else if (event.key === Qt.Key_Escape) { root.swCancel(); event.accepted = true; }
                    else if (event.key === Qt.Key_Return || event.key === Qt.Key_Enter) { root.swCommit(); event.accepted = true; }
                }
                Keys.onReleased: event => {
                    if (event.key === Qt.Key_Alt && !event.isAutoRepeat) { root.swCommit(); event.accepted = true; }
                }

                Loader {
                    id: swBackdrop
                    active: root.liquidActive          // stays loaded (warm) so the window opens on ready-made frames
                    sourceComponent: backdropComp
                    onLoaded: item.hostShown = Qt.binding(function () { return swWin.visible; })
                }
                MouseArea { anchors.fill: parent; onPressed: root.swCancel() }      // click outside cancels

                Item {
                    id: swPanel
                    z: 10
                    readonly property int n: root.swApps.length
                    readonly property real cw: Math.min(92, (swRoot.width - 160) / Math.max(n, 1))
                    readonly property real ico: Math.round(cw * 0.7)
                    readonly property real pad: 14
                    readonly property real cellH: Math.round(cw * 0.8)
                    readonly property real padY: 9
                    width: n * cw + 2 * pad
                    height: padY + cellH + 25
                    x: Math.round((swRoot.width - width) / 2)
                    y: Math.round(swRoot.height * 0.42 - height / 2)
                    opacity: (root.swOpen && ui.toastScreen) ? 1 : 0
                    visible: opacity > 0
                    scale: (root.swOpen && ui.toastScreen) ? 1 : 0.94
                    transformOrigin: Item.Center
                    Behavior on opacity { NumberAnimation { duration: 120 } }
                    Behavior on scale { NumberAnimation { duration: 170; easing.type: Easing.OutCubic } }

                    LGlass {
                        anchors.fill: parent
                        backdrop: swBackdrop.item
                        shaderUrl: root.glassShaderUrl
                        liquid: root.liquidActive
                        dark: root.darkMode
                        bx: swPanel.x; by: swPanel.y
                        cornerR: 26
                        tint: root.glassOpacity
                        thickness: 20
                        strength: 0.75 * root.glassLiquid
                        rim: root.glassRim
                        grain: root.glassGrain
                        blur: root.switcherBlur
                        debug: root.glassDebug
                        onShaderError: root.glassState = "failed"
                    }

                    // selection highlight (slides between apps)
                    Rectangle {
                        visible: swPanel.n > 0
                        x: swPanel.pad + root.swIndex * swPanel.cw
                        y: swPanel.padY
                        width: swPanel.cw; height: swPanel.cellH
                        radius: 17
                        color: root.darkMode ? Qt.rgba(1, 1, 1, 0.20) : Qt.rgba(0, 0, 0, 0.11)
                        border.width: 1
                        border.color: root.darkMode ? Qt.rgba(1, 1, 1, 0.12) : Qt.rgba(0, 0, 0, 0.06)
                        Behavior on x { NumberAnimation { duration: 150; easing.type: Easing.OutCubic } }
                    }
                    Repeater {
                        model: root.swApps
                        delegate: Item {
                            id: swCell
                            required property int index
                            required property var modelData
                            x: swPanel.pad + index * swPanel.cw
                            y: swPanel.padY
                            width: swPanel.cw; height: swPanel.cellH
                            Image {
                                anchors.centerIn: parent
                                width: swPanel.ico; height: swPanel.ico
                                source: root.swIcon(swCell.modelData)
                                sourceSize.width: 128; sourceSize.height: 128
                                fillMode: Image.PreserveAspectFit
                                smooth: true; mipmap: true
                                asynchronous: true
                            }
                            MouseArea {
                                anchors.fill: parent
                                hoverEnabled: true
                                onPositionChanged: root.swIndex = swCell.index      // only on real mouse movement, so TAB keeps control
                                onClicked: { root.swIndex = swCell.index; root.swCommit(); }
                            }
                        }
                    }
                    // name of the selected app, under its icon
                    Text {
                        visible: swPanel.n > 0
                        text: root.swApps.length > root.swIndex ? root.swApps[root.swIndex].name : ""
                        color: pal.fg
                        font.family: pal.fam; font.pixelSize: 13; font.weight: Font.Medium
                        elide: Text.ElideRight
                        width: Math.min(implicitWidth, swPanel.width - 20)
                        x: Math.max(10, Math.min(swPanel.width - width - 10, swPanel.pad + root.swIndex * swPanel.cw + swPanel.cw / 2 - width / 2))
                        y: swPanel.padY + swPanel.cellH + 3
                        Behavior on x { NumberAnimation { duration: 150; easing.type: Easing.OutCubic } }
                    }
                }
            }
        }

        // ═════════ Wallpaper picker (CTRL + ALT + W) lives in its OWN layer (namespace "macwall") ═════════
        PanelWindow {
            id: wpWin
            screen: perScreen.modelData
            visible: (root.wpOpen && ui.toastScreen) || wpPanel.opacity > 0
            onVisibleChanged: root.popCount += (visible ? 1 : -1)     // keeps the window-geometry poller running while it is open
            anchors { left: true; right: true; top: true; bottom: true }
            color: "transparent"
            exclusionMode: ExclusionMode.Ignore

            WlrLayershell.namespace: "macwall"
            WlrLayershell.layer: WlrLayer.Overlay
            WlrLayershell.keyboardFocus: (root.wpOpen && ui.toastScreen) ? WlrKeyboardFocus.Exclusive : WlrKeyboardFocus.None

            Item {
                id: wpRoot
                anchors.fill: parent
                focus: true
                // a workspace-switch backdrop refresh blanks the whole shell while it grabs a clean
                // frame; the wallpaper-picker glass must not appear in that frame either
                opacity: ui.glassRefreshing ? 0 : 1
                Behavior on opacity { NumberAnimation { duration: 80; easing.type: Easing.OutCubic } }
                Keys.onEscapePressed: event => { if (root.wpQuery !== "") root.wpQuery = ""; else root.wpOpen = false; event.accepted = true; }
                Connections {
                    target: root
                    function onWpOpenChanged() { if (root.wpOpen) { root.wpQuery = ""; wpGrid.currentIndex = 0; wpGrid.forceActiveFocus(); } }
                    function onWpQueryChanged() {
                        if (wpSearch.text !== root.wpQuery) wpSearch.text = root.wpQuery;
                        wpGrid.currentIndex = 0;
                        wpGrid.positionViewAtBeginning();
                    }
                }

                Loader {
                    id: wpBackdrop
                    active: root.liquidActive          // stays loaded (warm) so the window opens on ready-made frames
                    sourceComponent: backdropComp
                    onLoaded: item.hostShown = Qt.binding(function () { return wpWin.visible; })
                }
                MouseArea { anchors.fill: parent; onPressed: root.wpOpen = false }      // click outside closes

                Item {
                    id: wpPanel
                    z: 10
                    width: Math.min(980, wpRoot.width - 120)
                    height: Math.min(640, wpRoot.height - 160)
                    x: Math.round((wpRoot.width - width) / 2)
                    y: Math.round((wpRoot.height - height) / 2)
                    opacity: (root.wpOpen && ui.toastScreen) ? 1 : 0
                    visible: opacity > 0
                    scale: (root.wpOpen && ui.toastScreen) ? 1 : 0.96
                    transformOrigin: Item.Center
                    Behavior on opacity { NumberAnimation { duration: 120 } }
                    Behavior on scale { NumberAnimation { duration: 180; easing.type: Easing.OutCubic } }

                    LGlass {
                        anchors.fill: parent
                        backdrop: wpBackdrop.item
                        shaderUrl: root.glassShaderUrl
                        liquid: root.liquidActive
                        dark: root.darkMode
                        bx: wpPanel.x; by: wpPanel.y
                        cornerR: 28
                        tint: root.glassOpacity
                        thickness: 22
                        strength: 0.75 * root.glassLiquid
                        rim: root.glassRim
                        grain: root.glassGrain
                        blur: root.wpBlur
                        debug: root.glassDebug
                        onShaderError: root.glassState = "failed"
                    }

                    // ── header: title, folder path, Choose… ──
                    Item {
                        id: wpHead
                        x: 22; y: 14
                        width: parent.width - 44; height: 34
                        Text {
                            id: wpTitle
                            anchors.verticalCenter: parent.verticalCenter
                            text: "Wallpapers"
                            color: pal.fg
                            font.family: pal.fam; font.pixelSize: 15; font.weight: Font.DemiBold
                        }
                        Rectangle {
                            id: wpChoose
                            anchors.right: parent.right
                            anchors.verticalCenter: parent.verticalCenter
                            width: 84; height: 30; radius: 10
                            color: wpChooseMa.containsMouse ? pal.btnHover : pal.btnOff
                            Text { anchors.centerIn: parent; text: "Choose\u2026"; color: pal.fg; font.family: pal.fam; font.pixelSize: 12; font.weight: Font.Medium }
                            MouseArea { id: wpChooseMa; anchors.fill: parent; hoverEnabled: true; onClicked: root.wpPickFolder() }
                        }
                        Rectangle {
                            anchors.left: wpTitle.right; anchors.leftMargin: 18
                            anchors.right: wpChoose.left; anchors.rightMargin: 10
                            anchors.verticalCenter: parent.verticalCenter
                            height: 30; radius: 10
                            color: pal.tile
                            border.width: 1
                            border.color: dirInput.activeFocus ? pal.accent : pal.tileBorder
                            TextInput {
                                id: dirInput
                                anchors.fill: parent
                                anchors.leftMargin: 10; anchors.rightMargin: 10
                                verticalAlignment: TextInput.AlignVCenter
                                clip: true
                                selectByMouse: true
                                color: pal.fg
                                selectionColor: pal.accent
                                font.family: pal.fam; font.pixelSize: 12
                                text: root.wpDirEff
                                onAccepted: { root.wpSetDir(text); wpGrid.forceActiveFocus(); }
                                Connections { target: root; function onWpDirEffChanged() { dirInput.text = root.wpDirEff; } }
                            }
                        }
                    }
                    // ── search + status ──
                    Rectangle {
                        id: wpSearchBox
                        x: 22; y: 54
                        width: Math.min(260, parent.width * 0.4); height: 28; radius: 10
                        color: pal.tile
                        border.width: 1
                        border.color: wpSearch.activeFocus ? pal.accent : pal.tileBorder
                        Glyph { x: 9; anchors.verticalCenter: parent.verticalCenter; width: 13; height: 13; kind: "search"; color: pal.fg2 }
                        TextInput {
                            id: wpSearch
                            anchors.fill: parent
                            anchors.leftMargin: 30; anchors.rightMargin: 26
                            verticalAlignment: TextInput.AlignVCenter
                            clip: true
                            selectByMouse: true
                            color: pal.fg
                            selectionColor: pal.accent
                            font.family: pal.fam; font.pixelSize: 12
                            onTextChanged: if (root.wpQuery !== text) root.wpQuery = text
                            Keys.onDownPressed: wpGrid.forceActiveFocus()
                            Keys.onReturnPressed: {
                                if (root.wpShown.length > 0) { root.wpApply(root.wpShown[Math.max(0, wpGrid.currentIndex)].path); root.wpOpen = false; }
                            }
                            Text {
                                visible: wpSearch.text === "" && !wpSearch.activeFocus
                                anchors.verticalCenter: parent.verticalCenter
                                text: "Search"
                                color: pal.fg3
                                font.family: pal.fam; font.pixelSize: 12
                            }
                        }
                        Rectangle {
                            visible: root.wpQuery !== ""
                            anchors.right: parent.right; anchors.rightMargin: 6
                            anchors.verticalCenter: parent.verticalCenter
                            width: 16; height: 16; radius: 8
                            color: pal.btnOff
                            Text { anchors.centerIn: parent; text: "\u00d7"; color: pal.fg; font.pixelSize: 12 }
                            MouseArea { anchors.fill: parent; onClicked: { root.wpQuery = ""; wpGrid.forceActiveFocus(); } }
                        }
                    }
                    Text {
                        id: wpSub
                        anchors.left: wpSearchBox.right; anchors.leftMargin: 14
                        anchors.right: parent.right; anchors.rightMargin: 22
                        y: 54; height: 28
                        verticalAlignment: Text.AlignVCenter
                        elide: Text.ElideRight
                        text: root.wpStatus !== "" ? root.wpStatus
                              : (root.wpShown.length + (root.wpShown.length === 1 ? " image" : " images")
                                 + ((root.wallpaperFavs || []).length > 0 ? "  \u00b7  \u2605 first" : "")
                                 + "  \u00b7  Type to search, Enter apply, Space favourite")
                        color: pal.fg3
                        font.family: pal.fam; font.pixelSize: 11
                    }

                    // ── grid ──
                    GridView {
                        id: wpGrid
                        x: 16; y: 94
                        width: parent.width - 38; height: parent.height - 94 - 14
                        clip: true
                        readonly property int cols: Math.max(2, Math.floor(width / 210))
                        cellWidth: Math.floor(width / cols)
                        cellHeight: Math.round(cellWidth * 0.64)
                        model: root.wpShown
                        currentIndex: 0
                        keyNavigationEnabled: true
                        highlightMoveDuration: 0
                        Keys.onPressed: event => {
                            var ok = currentIndex >= 0 && currentIndex < root.wpShown.length;
                            if ((event.key === Qt.Key_Return || event.key === Qt.Key_Enter) && ok) {
                                root.wpApply(root.wpShown[currentIndex].path); root.wpOpen = false; event.accepted = true;
                            } else if (event.key === Qt.Key_Space && ok) {
                                root.wpToggleFav(root.wpShown[currentIndex].path); event.accepted = true;
                            } else if (event.key === Qt.Key_Slash || (event.text.length === 1 && event.text > " " && event.text !== "\u007f"
                                       && !(event.modifiers & (Qt.ControlModifier | Qt.AltModifier | Qt.MetaModifier)))) {
                                // typing anywhere starts a search
                                wpSearch.forceActiveFocus();
                                if (event.key !== Qt.Key_Slash) root.wpQuery += event.text;
                                wpSearch.cursorPosition = wpSearch.length;
                                event.accepted = true;
                            }
                        }

                        delegate: Item {
                            id: wc
                            required property int index
                            required property var modelData
                            width: wpGrid.cellWidth; height: wpGrid.cellHeight
                            readonly property bool sel: wpGrid.currentIndex === index
                            readonly property bool cur: root.wallpaperPath === modelData.path
                            Item {
                                id: wcBox
                                anchors.fill: parent
                                anchors.margins: 5
                                Item {
                                    id: wcMask
                                    anchors.fill: parent
                                    visible: false
                                    layer.enabled: true
                                    layer.smooth: true
                                    Rectangle { anchors.fill: parent; radius: 12; color: "black" }
                                }
                                Item {
                                    anchors.fill: parent
                                    layer.enabled: true
                                    layer.smooth: true
                                    layer.effect: MultiEffect {
                                        maskEnabled: true
                                        maskSource: wcMask
                                        maskThresholdMin: 0.5
                                        maskSpreadAtMin: 1.0
                                    }
                                    Rectangle { anchors.fill: parent; color: pal.btnOff }
                                    Image {
                                        anchors.fill: parent
                                        source: root.fileUrl(wc.modelData.path)
                                        sourceSize.width: 420
                                        fillMode: Image.PreserveAspectCrop
                                        asynchronous: true
                                        cache: true
                                        smooth: true
                                    }
                                    Rectangle {
                                        anchors.left: parent.left; anchors.right: parent.right; anchors.bottom: parent.bottom
                                        height: 26
                                        color: Qt.rgba(0, 0, 0, 0.5)
                                        opacity: (wc.sel || wcMa.containsMouse) ? 1 : 0
                                        Behavior on opacity { NumberAnimation { duration: 120 } }
                                        Text {
                                            anchors.fill: parent
                                            anchors.leftMargin: 10; anchors.rightMargin: 36
                                            verticalAlignment: Text.AlignVCenter
                                            elide: Text.ElideRight
                                            text: wc.modelData.name
                                            color: "white"
                                            font.family: pal.fam; font.pixelSize: 11
                                        }
                                    }
                                }
                                // selection / current-wallpaper ring
                                Rectangle {
                                    anchors.fill: parent
                                    radius: 12
                                    color: "transparent"
                                    border.width: wc.sel ? 3 : (wc.cur ? 2 : 0)
                                    border.color: wc.sel ? pal.accent : "white"
                                }
                                MouseArea {
                                    id: wcMa
                                    anchors.fill: parent
                                    hoverEnabled: true
                                    onPositionChanged: wpGrid.currentIndex = wc.index      // real mouse movement only, so the keyboard keeps control
                                    onClicked: { root.wpApply(wc.modelData.path); root.wpOpen = false; }
                                }
                                // favourite star
                                Rectangle {
                                    anchors.right: parent.right; anchors.top: parent.top
                                    anchors.margins: 7
                                    width: 26; height: 26; radius: 13
                                    visible: wc.modelData.fav || wcMa.containsMouse || wcStarMa.containsMouse
                                    color: Qt.rgba(0, 0, 0, wcStarMa.containsMouse ? 0.62 : 0.45)
                                    Text {
                                        anchors.centerIn: parent
                                        text: wc.modelData.fav ? "\u2605" : "\u2606"
                                        color: wc.modelData.fav ? "#ffd60a" : "white"
                                        font.pixelSize: 15
                                    }
                                    MouseArea {
                                        id: wcStarMa
                                        anchors.fill: parent
                                        hoverEnabled: true
                                        onClicked: root.wpToggleFav(wc.modelData.path)
                                    }
                                }
                            }
                        }
                    }
                    // ── scrollbar ──
                    Item {
                        id: wpTrack
                        visible: wpGrid.contentHeight > wpGrid.height + 1
                        x: parent.width - 16; y: wpGrid.y + 2
                        width: 10; height: wpGrid.height - 4
                        readonly property real ratio: Math.min(1, wpGrid.visibleArea.heightRatio)
                        readonly property real thumbH: Math.max(32, ratio * height)
                        readonly property real maxY: Math.max(1, height - thumbH)
                        Rectangle { anchors.horizontalCenter: parent.horizontalCenter; width: 4; height: parent.height; radius: 2; color: pal.track; opacity: 0.6 }
                        MouseArea {                      // click the track to jump
                            anchors.fill: parent
                            onPressed: mouse => wpTrack.jumpTo(mouse.y - wpTrack.thumbH / 2)
                        }
                        function jumpTo(ty) {
                            var f = Math.max(0, Math.min(1, ty / wpTrack.maxY));
                            wpGrid.contentY = wpGrid.originY + f * Math.max(0, wpGrid.contentHeight - wpGrid.height);
                        }
                        Rectangle {
                            id: wpThumb
                            anchors.horizontalCenter: parent.horizontalCenter
                            width: wpThumbMa.containsMouse || wpThumbMa.drag.active ? 7 : 5
                            height: wpTrack.thumbH
                            radius: width / 2
                            color: wpThumbMa.drag.active ? pal.fg2 : pal.fg3
                            Behavior on width { NumberAnimation { duration: 100 } }
                            Binding {
                                target: wpThumb; property: "y"
                                when: !wpThumbMa.drag.active
                                value: (1 - wpTrack.ratio) > 0.0001 ? Math.max(0, Math.min(wpTrack.maxY, wpGrid.visibleArea.yPosition / (1 - wpTrack.ratio) * wpTrack.maxY)) : 0
                            }
                            MouseArea {
                                id: wpThumbMa
                                anchors.fill: parent
                                anchors.margins: -4
                                hoverEnabled: true
                                drag.target: wpThumb
                                drag.axis: Drag.YAxis
                                drag.minimumY: 0
                                drag.maximumY: wpTrack.maxY
                                onPositionChanged: if (drag.active) wpTrack.jumpTo(wpThumb.y)
                            }
                        }
                    }
                    Text {
                        visible: root.wpShown.length === 0
                        anchors.centerIn: parent
                        width: parent.width - 80
                        horizontalAlignment: Text.AlignHCenter
                        wrapMode: Text.WordWrap
                        text: root.wpQuery !== "" ? "No wallpapers match \u201c" + root.wpQuery + "\u201d"
                              : "No images in " + root.wpDirEff + "\nDrop some in, or pick another folder with Choose\u2026"
                        color: pal.fg2
                        font.family: pal.fam; font.pixelSize: 13
                    }
                }
            }
        }

        // ═════════ the bar's background lives in its OWN layer (namespace "macbarbg") ═════════
        // Hyprland blurs a whole layer or none of it, and the bar window also carries the popovers, so the bar strip is a separate
        // layer just under the bar: it paints a translucent fill (Settings → Menu Bar → Bar background) and takes no input.
        // Blur it with:  layerrule = blur, macbarbg   +   layerrule = ignorealpha 0.05, macbarbg
        PanelWindow {
            id: barBgWin
            screen: perScreen.modelData
            visible: root.barBgOpacity > 0.001
            anchors { left: true; right: true; top: true }
            implicitHeight: root.barHeight
            color: "transparent"
            exclusionMode: ExclusionMode.Ignore
            mask: Region { }

            WlrLayershell.namespace: "macbarbg"
            WlrLayershell.layer: WlrLayer.Bottom
            WlrLayershell.keyboardFocus: WlrKeyboardFocus.None

            Rectangle {
                anchors.fill: parent
                color: root.darkMode ? Qt.rgba(0.10, 0.10, 0.11, root.barBgOpacity) : Qt.rgba(1, 1, 1, root.barBgOpacity)
            }
        }

        // ═════════ Spotlight lives in its OWN layer (namespace "macspot") ═════════
        // Hyprland blurs a whole layer or none of it, so Spotlight has its own layer: put the blur layerrule on
        // "macspot" and leave "macbar" without blur.
        PanelWindow {
            id: spotWin
            screen: perScreen.modelData
            visible: (ui.pop === "spot" && lumHub.readyFor === "spot") || spot.opacity > 0     // waits for the first brightness reading, so the colours are right from the very first frame
            onVisibleChanged: root.popCount += (visible ? 1 : -1)     // keeps the window-geometry poller running while Spotlight is open
            anchors { left: true; right: true; top: true; bottom: true }
            color: "transparent"
            exclusionMode: ExclusionMode.Ignore

            WlrLayershell.namespace: "macspot"
            WlrLayershell.layer: WlrLayer.Top
            WlrLayershell.keyboardFocus: ui.pop === "spot" ? WlrKeyboardFocus.Exclusive : WlrKeyboardFocus.None

            Item {
                id: spotRoot
                anchors.fill: parent
                // a workspace-switch backdrop refresh blanks the whole shell while it grabs a clean
                // frame; the Spotlight glass must not appear in that frame either
                opacity: ui.glassRefreshing ? 0 : 1
                Behavior on opacity { NumberAnimation { duration: 80; easing.type: Easing.OutCubic } }

                Loader {
                    id: spotBackdrop
                    active: root.liquidActive          // stays loaded (warm) so the window opens on ready-made frames
                    sourceComponent: backdropComp
                    onLoaded: item.hostShown = Qt.binding(function () { return spotWin.visible; })
                }

                // click outside Spotlight closes it
                MouseArea {
                    anchors.fill: parent
                    acceptedButtons: Qt.AllButtons
                    onPressed: ui.pop = ""
                }

                // ── backdrop brightness sensor for Spotlight's adaptive colours ──
                // lives OUTSIDE the Spotlight item on purpose: that item is invisible / layered while it opens, which starved the sensor
                Item {
                    id: lumHub
                    width: 1; height: 1
                    z: -1
                    // brightness probe: a tiny downscaled copy of the blurred backdrop right behind Spotlight, grabbed and averaged a few times a second
                    Item {
                        id: lumProbeHost
                        width: 24; height: 12
                        opacity: 0.01
                        enabled: false
                        Item {
                            id: lumProbe
                            width: 24; height: 12
                            ShaderEffectSource {
                                anchors.fill: parent
                                sourceItem: spBlur2Fx
                                sourceRect: Qt.rect(128, 128, spot.width, Math.max(48, spot.height))
                                textureSize: Qt.size(24, 12)
                                live: spotWin.visible
                            }
                        }
                        Canvas {
                            id: lumCv
                            width: 24; height: 12
                            renderTarget: Canvas.Image
                            property string pend: ""
                            property var keep: null                 // holds the grab result alive until its image is read (otherwise it can be garbage-collected mid-load)
                            function measure() {
                                if (pend === "" || !isImageLoaded(pend)) return;
                                var ctx = getContext("2d");
                                if (!ctx) { requestPaint(); return; }
                                ctx.clearRect(0, 0, width, height);
                                ctx.drawImage(pend, 0, 0, width, height);
                                var d = ctx.getImageData(0, 0, width, height).data;
                                var sum = 0, n = 0;
                                for (var i = 0; i + 3 < d.length; i += 4) {
                                    if (d[i + 3] < 8) continue;
                                    sum += (0.2126 * d[i] + 0.7152 * d[i + 1] + 0.0722 * d[i + 2]) / 255;
                                    n++;
                                }
                                unloadImage(pend); pend = ""; keep = null;
                                if (lumHub.adaptiveDebug) console.log("[spotlight] backdrop luminance", (n > 0 ? (sum / n).toFixed(3) : "empty"), "tick", lumHub.probeTicks);
                                if (n > 0 && (lumHub.probeTicks > 15 || !lumHub.grimOk)) {     // first frames after opening can be stale: trust grim until the backdrop has settled
                                    var lum = sum / n;
                                    spot.bgLum = lum;
                                }
                            }
                            onImageLoaded: measure()
                            onPaint: measure()
                        }
                    }
                    // right after opening, measure very quickly (the backdrop needs a moment to render), then settle to a slow poll
                    property bool adaptiveDebug: false                  // true = print each brightness reading to the log
                    property int probeTicks: 0
                    // opening is held back (a few tens of ms) until the screen behind Spotlight has been measured while Spotlight is still hidden,
                    // so the very first toggle already shows the right text colour
                    property string readyFor: ""
                    property bool grimOk: false
                    Timer { id: gateTimer; interval: 350; onTriggered: lumHub.markReady() }       // safety net: never block Spotlight longer than this
                    function markReady() {
                        gateTimer.stop();
                        if (ui.pop === "spot" && readyFor !== "spot") { readyFor = "spot"; spFocusTimer.restart(); }
                    }
                    Connections {
                        target: ui
                        function onPopChanged() {
                            if (ui.pop === "spot") {
                                lumHub.probeTicks = 0;
                                if (!spot.adaptive || lumHub.warned) lumHub.markReady();
                                else { gateTimer.restart(); lumHub.sampleNow(); }
                            } else { lumHub.readyFor = ""; gateTimer.stop(); }
                        }
                    }
                    Connections { target: spotWin; function onVisibleChanged() { if (spotWin.visible) lumHub.probeTicks = 0; } }
                    // ── grim sampler: while Spotlight is HIDDEN, take a tiny screenshot of the area it will cover, so the colour is already right on the first toggle ──
                    // (re-sampled whenever windows / workspaces change, plus a slow safety poll; needs grim, which the screenshot feature already requires)
                    property bool warned: false
                    readonly property bool useProbe: true               // also read the blurred backdrop while Spotlight is open (backup, keeps it right if the screen changes)
                    Process {
                        id: lumGrim
                        stdout: StdioCollector {
                            onStreamFinished: {
                                var v = parseInt(text.trim(), 10) / 1000;
                                if (lumHub.adaptiveDebug) console.log("[spotlight] grim luminance:", text.trim());
                                if (isNaN(v)) {
                                    if (!lumHub.warned) { lumHub.warned = true; console.warn("[spotlight] adaptive colours: grim returned no data (is grim installed and allowed to capture?)"); }
                                } else {
                                    lumHub.grimOk = true;
                                    if (!spotWin.visible) spot.applyLum(v);
                                }
                                lumHub.markReady();
                            }
                        }
                    }
                    function sampleNow() {
                        if (!spot.adaptive || spotWin.visible || lumGrim.running) return;
                        var sc = perScreen.modelData;
                        if (!sc) return;
                        var gx = Math.round(sc.x + (sc.width - 640) / 2), gy = Math.round(sc.y + sc.height * 0.4) - 24;
                        lumGrim.command = ["sh", "-c",
                            "grim -g \"$1\" -s 0.1 -t ppm - 2>/dev/null | { read -r _a; read -r _b; read -r _c; od -An -v -tu1 | "
                            + "LC_ALL=C awk '{for(i=1;i<=NF;i++){c=(c+1)%3;v=$i;if(c==1)r=v;else if(c==2)g=v;else{s+=0.2126*r+0.7152*g+0.0722*v;n++}}}"
                            + "END{if(n>0)printf \"%d\",s/n*1000/255}'; }",
                            "sh", gx + "," + gy + " 640x200"];
                        lumGrim.running = true;
                    }
                    Timer { id: lumDebounce; interval: 500; onTriggered: lumHub.sampleNow() }
                    Timer { interval: 1500; running: true; onTriggered: lumHub.sampleNow() }                       // once after start-up
                    // slow safety poll only: wallpaper changes don't emit Hyprland events, so the hidden
                    // pre-measurement needs some poll. Opening Spotlight samples fresh anyway (onPopChanged
                    // above), and window/workspace changes no longer trigger pre-samples - they fired on
                    // every 500ms-debounced geometry change (constant grim spawns while dragging windows).
                    Timer { interval: 30000; repeat: true; running: spot.adaptive && !spotWin.visible; onTriggered: lumHub.sampleNow() }
                    Connections { target: spotWin; function onVisibleChanged() { if (!spotWin.visible) lumDebounce.restart(); } }
                    Timer {
                        interval: lumHub.probeTicks < 25 ? 40 : 300; repeat: true; triggeredOnStart: true
                        running: lumHub.useProbe && spot.adaptive && spotWin.visible
                        onTriggered: {
                            lumHub.probeTicks++;
                            var ok = lumProbe.grabToImage(function (res) { lumCv.keep = res; lumCv.pend = res.url; lumCv.loadImage(res.url); }, Qt.size(24, 12));
                            if (lumHub.adaptiveDebug && !ok) console.log("[spotlight] grab refused, tick", lumHub.probeTicks);
                        }
                    }
                }

                // ═════════ Spotlight (Liquid Glass) ═════════
                Item {
                    id: spot
                    z: 10
                    width: 640
                    readonly property var curPanel: ui.spMode === "apps" ? appsPanel : (ui.spMode === "clip" ? clipPanel : emojiPanel)
                    height: ui.spFull ? curPanel.height : (resPanel.visible ? resPanel.y + resPanel.height : spRow.height)
                    x: Math.round((spotRoot.width - width) / 2)
                    // the search pill sits a little above the vertical centre of the screen (0.4 of the height; 0.5 = dead centre); the Applications panel centres itself instead
                    y: Math.round(spotRoot.height * 0.4 - (ui.spFull ? curPanel.height / 2 : 24))
                    Behavior on y { enabled: spot.opacity > 0.99; NumberAnimation { duration: 240; easing.type: Easing.OutCubic } }
                    // opens with a springy pop; dismiss: quick fade + shrink
                    opacity: 0
                    visible: opacity > 0
                    scale: ui.spCalm ? 0.97 : 0.8
                    transformOrigin: Item.Center
                    // 0 = closed, 1 = open: drives the blur, so Spotlight comes into focus as it pops in and melts out of focus as it leaves
                    property real shown: 0
                    // ── adaptive colours: Spotlight reads how bright the stuff behind it is and flips its text / icons / glass ──
                    // light backdrop -> black text on light glass, dark backdrop -> white text on dark glass
                    property real bgLum: root.darkMode ? 0.1 : 0.9            // measured brightness of the backdrop, 0 (black) .. 1 (white)
                    property bool bgDark: root.darkMode                      // result, with hysteresis so it does not flicker
                    readonly property bool adaptive: true                    // false = always follow the system light / dark mode
                    onBgLumChanged: { if (bgLum > 0.58) bgDark = false; else if (bgLum < 0.44) bgDark = true; }
                    readonly property bool useDark: adaptive ? bgDark : root.darkMode
                    function applyLum(v) {                    // a fresh brightness reading of the screen behind Spotlight
                        bgLum = v;
                        if (v > 0.55) bgDark = false; else if (v < 0.45) bgDark = true;      // in between: keep the current look
                    }
                    QtObject {
                        id: spPal
                        readonly property bool dark: spot.useDark
                        readonly property string fam: root.fontFamily
                        readonly property color accent: root.accent
                        readonly property color fg: dark ? "#FFFFFF" : "#4A4A4E"
                        readonly property color fg2: dark ? Qt.rgba(1, 1, 1, 0.62) : Qt.rgba(0.29, 0.29, 0.31, 0.78)
                        readonly property color fg3: dark ? Qt.rgba(1, 1, 1, 0.34) : Qt.rgba(0.29, 0.29, 0.31, 0.50)
                        readonly property color tile: dark ? Qt.rgba(1, 1, 1, 0.10) : Qt.rgba(1, 1, 1, 0.42)
                        readonly property color tileBorder: dark ? Qt.rgba(1, 1, 1, 0.16) : Qt.rgba(1, 1, 1, 0.70)
                        readonly property color btnOff: dark ? Qt.rgba(1, 1, 1, 0.20) : Qt.rgba(0, 0, 0, 0.10)
                        readonly property color btnHover: dark ? Qt.rgba(1, 1, 1, 0.30) : Qt.rgba(0, 0, 0, 0.16)
                        readonly property color hover: dark ? Qt.rgba(1, 1, 1, 0.14) : Qt.rgba(0, 0, 0, 0.09)
                        readonly property color sep: dark ? Qt.rgba(1, 1, 1, 0.14) : Qt.rgba(0, 0, 0, 0.12)
                        readonly property color track: dark ? Qt.rgba(1, 1, 1, 0.20) : Qt.rgba(0, 0, 0, 0.12)
                        readonly property color content: dark ? "#1E1E1E" : "#F5F5F7"
                        readonly property color card: dark ? "#2B2B2D" : "#FFFFFF"
                        readonly property color cardBorder: dark ? Qt.rgba(1, 1, 1, 0.07) : Qt.rgba(0, 0, 0, 0.08)
                        readonly property color switchOff: dark ? Qt.rgba(1, 1, 1, 0.22) : Qt.rgba(0, 0, 0, 0.16)
                    }
                    // jelly press on the round buttons: which one is held, and a springy 0..1 "how swollen" value
                    property int jIdx: -1
                    property bool jDown: false
                    property real jT: jDown ? 1 : 0
                    readonly property real pillMix: jIdx === 0 ? Math.min(1, Math.max(0, jT) * 3) : 0     // pill hands its glass to the body
                    Behavior on jT { NumberAnimation { duration: 460; easing.type: Easing.OutBack; easing.overshoot: 2.4 } }
                    onJTChanged: if (jT <= 0.001 && !jDown) jIdx = -1
                    layer.enabled: shown > 0.001 && shown < 0.999       // only rendered into a texture while it animates
                    layer.sourceRect: Qt.rect(-40, -40, width + 80, height + 80)
                    layer.effect: MultiEffect { blurEnabled: true; blurMax: 48; blur: Math.min(1, (1 - spot.shown) * 0.85) }
                    states: State {
                        name: "open"
                        when: ui.pop === "spot" && lumHub.readyFor === "spot"
                        PropertyChanges { target: spot; opacity: 1; scale: 1; shown: 1 }
                    }
                    transitions: [
                        Transition {
                            from: ""; to: "open"
                            ParallelAnimation {
                                NumberAnimation { property: "opacity"; duration: 140 }
                                NumberAnimation { property: "shown"; duration: ui.spCalm ? 240 : 480; easing.type: Easing.OutCubic }
                                NumberAnimation { property: "scale"; duration: ui.spCalm ? 160 : 360; easing.type: ui.spCalm ? Easing.OutCubic : Easing.OutBack; easing.overshoot: 3.4 }
                            }
                        },
                        Transition {
                            from: "open"; to: ""
                            NumberAnimation { properties: "opacity,scale,shown"; duration: 130; easing.type: Easing.InCubic }
                        }
                    ]

                    ShaderEffectSource {
                        id: spSrc
                        sourceItem: spotBackdrop.item     // wallpaper + live windows, captured inside this layer
                        hideSource: true
                        live: spotWin.visible
                        visible: false
                        sourceRect: Qt.rect(spot.x - 128, spot.y - 128, spot.width + 256, 684)
                    }
                    MultiEffect {
                        id: spBlurFx
                        source: spSrc
                        width: spSrc.sourceRect.width; height: spSrc.sourceRect.height
                        blurEnabled: true
                        blurMax: 6
                        blur: Math.min(1.0, (spg.blur * spg.blurMul) * 1.4 / 6.0)
                        autoPaddingEnabled: false
                        visible: false
                    }
                    // real Gaussian pre-blur of the backdrop (Qt MultiEffect): the glass shader refracts THIS texture,
                    // so there are no sampled copies of the background any more
                    ShaderEffectSource {
                        id: spBlur
                        sourceItem: spBlurFx
                        live: spotWin.visible
                        visible: false
                    }
                    MultiEffect {
                        id: spBlur2Fx
                        source: spBlur
                        width: spSrc.sourceRect.width; height: spSrc.sourceRect.height
                        blurEnabled: true
                        blurMax: 64
                        blur: Math.max(0.0, Math.min(1.0, (spg.blur * spg.blurMul) * 1.4 / 64.0 - 1.0))
                        autoPaddingEnabled: false
                        visible: false
                    }
                    // second Gaussian pass: stacks on the first one so Spotlight can blur past a single pass's 64 px limit
                    ShaderEffectSource {
                        id: spBlur2
                        sourceItem: spBlur2Fx
                        live: spotWin.visible
                        visible: false
                    }
                    GlassCtx {
                        id: spg
                        src: spBlur2
                        srcRect: spSrc.sourceRect
                        frame: spotRoot
                        liquid: root.liquidActive
                        shaderUrl: root.glassShaderUrl
                        dark: spot.useDark
                        tint: root.glassOpacity
                        strength: root.glassLiquid
                        rim: root.glassRim
                        grain: root.glassGrain
                        blur: root.glassBlur
                        blurMul: 12.0                   // Spotlight: strong smooth blur (two stacked Gaussian passes); lower to soften, raise to blur more
                        debug: root.glassDebug
                        onFailed: root.glassState = "failed"
                    }
                    Timer {
                        id: spFocusTimer
                        interval: 60
                        onTriggered: (ui.spMode === "apps" ? appsInput : (ui.spMode === "clip" ? clipInput : (ui.spMode === "emoji" ? emojiInput : spInput))).forceActiveFocus()
                    }

                    // ── jelly body: the held button and its neighbours fuse into ONE smooth glass shape ──
                    // (circles -> blur -> threshold = metaballs; that shape cuts a single Liquid Glass slab out)
                    Item {
                        id: goo
                        readonly property real t: Math.max(0, Math.min(1.15, spot.jT))
                        readonly property int pi: spot.jIdx
                        readonly property bool hasP: pi === 0                      // the search pill is the left neighbour
                        readonly property bool hasL: pi >= 1
                        readonly property bool hasR: pi >= 0 && pi <= 3
                        function cx(k) { return spPill.width + 8 + k * 56 + 24; }
                        readonly property real cP: cx(pi)
                        readonly property real cL: cx(pi - 1) + 4 * t           // neighbours are pulled toward the held button
                        readonly property real cR: cx(pi + 1) - 4 * t
                        readonly property real dd: 48 * (1 + 0.16 * t)           // held button's diameter
                        readonly property real x0: hasP ? -6 : ((hasL ? cL : cP) - 48 * 0.9)
                        readonly property real x1: (hasR ? cR : cP) + 48 * 0.9
                        visible: !ui.spFull && pi >= 0 && t > 0.01
                        opacity: Math.min(1, t * 3) * spRow.opacity
                        x: x0
                        width: Math.max(1, x1 - x0)
                        height: 48 * 1.5
                        y: 24 - height / 2

                        Item {   // the shape: three discs
                            id: gooSrc
                            anchors.fill: parent
                            Rectangle {   // the search pill (it bulges a little toward the held button)
                                visible: goo.hasP
                                width: spPill.width + 5 * goo.t; height: 48; radius: 24; color: "white"
                                x: -goo.x0; y: (parent.height - height) / 2
                            }
                            Rectangle {
                                width: goo.dd; height: goo.dd; radius: width / 2; color: "white"
                                x: goo.cP - goo.x0 - width / 2; y: (parent.height - height) / 2
                            }
                            Rectangle {
                                visible: goo.hasL
                                width: 48 * (1 + 0.05 * goo.t); height: 48 * (1 - 0.02 * goo.t); radius: height / 2; color: "white"
                                x: goo.cL - goo.x0 - width / 2; y: (parent.height - height) / 2
                            }
                            Rectangle {
                                visible: goo.hasR
                                width: 48 * (1 + 0.05 * goo.t); height: 48 * (1 - 0.02 * goo.t); radius: height / 2; color: "white"
                                x: goo.cR - goo.x0 - width / 2; y: (parent.height - height) / 2
                            }
                        }
                        ShaderEffectSource { id: gooTex; sourceItem: gooSrc; hideSource: true; live: goo.visible; visible: false }
                        MultiEffect {
                            id: gooBlur
                            source: gooTex
                            width: goo.width; height: goo.height
                            blurEnabled: true; blurMax: 32; blur: 0.46
                            autoPaddingEnabled: false
                            visible: false
                        }
                        ShaderEffectSource { id: gooMask; sourceItem: gooBlur; live: goo.visible; visible: false }

                        Item {   // one glass slab, cut to the fused shape
                            anchors.fill: parent
                            layer.enabled: true
                            layer.effect: MultiEffect { maskEnabled: true; maskSource: gooMask; maskThresholdMin: 0.5; maskSpreadAtMin: 0.12 }
                            GGlass {
                                x: 0
                                width: parent.width
                                height: goo.dd + 3
                                y: (parent.height - height) / 2
                                gx: spg; cornerR: height / 2; thickness: 26; strengthMul: 1.0; shadowAmt: 0
                            }
                        }
                        // ── ONE border around the fused shape ──
                        // The same discs again, each shrunk by the border width, through the identical blur + 0.5 threshold.
                        // border = (fused shape) minus (shrunk fused shape).
                        Item {
                            id: gooSrcIn
                            anchors.fill: parent
                            readonly property real w: spg.outlineW
                            Rectangle {
                                visible: goo.hasP
                                width: spPill.width + 5 * goo.t - 2 * gooSrcIn.w; height: 48 - 2 * gooSrcIn.w; radius: height / 2; color: "white"
                                x: -goo.x0 + gooSrcIn.w; y: (parent.height - height) / 2
                            }
                            Rectangle {
                                width: goo.dd - 2 * gooSrcIn.w; height: width; radius: width / 2; color: "white"
                                x: goo.cP - goo.x0 - width / 2; y: (parent.height - height) / 2
                            }
                            Rectangle {
                                visible: goo.hasL
                                width: 48 * (1 + 0.05 * goo.t) - 2 * gooSrcIn.w; height: 48 * (1 - 0.02 * goo.t) - 2 * gooSrcIn.w; radius: height / 2; color: "white"
                                x: goo.cL - goo.x0 - width / 2; y: (parent.height - height) / 2
                            }
                            Rectangle {
                                visible: goo.hasR
                                width: 48 * (1 + 0.05 * goo.t) - 2 * gooSrcIn.w; height: 48 * (1 - 0.02 * goo.t) - 2 * gooSrcIn.w; radius: height / 2; color: "white"
                                x: goo.cR - goo.x0 - width / 2; y: (parent.height - height) / 2
                            }
                        }
                        ShaderEffectSource { id: gooTexIn; sourceItem: gooSrcIn; hideSource: true; live: goo.visible; visible: false }
                        MultiEffect {
                            id: gooBlurIn
                            source: gooTexIn
                            width: goo.width; height: goo.height
                            blurEnabled: true; blurMax: 32; blur: 0.46
                            autoPaddingEnabled: false
                            visible: false
                        }
                        ShaderEffectSource { id: gooMaskIn; sourceItem: gooBlurIn; live: goo.visible; visible: false }

                        Item {   // the border: outer fused shape with the shrunk fused shape cut out of it
                            anchors.fill: parent
                            layer.enabled: true
                            layer.effect: MultiEffect { maskEnabled: true; maskInverted: true; maskSource: gooMaskIn; maskThresholdMin: 0.5; maskSpreadAtMin: 0.12 }
                            Item {
                                anchors.fill: parent
                                layer.enabled: true
                                layer.effect: MultiEffect { maskEnabled: true; maskSource: gooMask; maskThresholdMin: 0.5; maskSpreadAtMin: 0.12 }
                                Rectangle { anchors.fill: parent; color: Qt.rgba(0.27, 0.27, 0.29, spPal.dark ? spg.outlineA : spg.outlineA * 0.75) }
                            }
                        }
                    }

                    // ── jelly "necks": liquid-glass bridge to the search pill (button-to-button joins use the body above) ──
                    Repeater {
                        model: 0
                        delegate: Item {
                            id: neck
                            required property int index
                            readonly property int nb: spot.jIdx + (index === 0 ? -1 : 1)       // neighbour: -1 = the search pill, 5 = nothing
                            readonly property real t: Math.max(0, Math.min(1.15, spot.jT))
                            readonly property real cP: spPill.width + 8 + spot.jIdx * 56 + 24     // centre of the held button
                            readonly property real cN: nb < 0 ? spPill.width / 2 : spPill.width + 8 + nb * 56 + 24
                            visible: !ui.spFull && spot.jIdx >= 0 && nb === -1 && t > 0.01     // button-to-button joins are the goo body below
                            opacity: Math.min(1, t * 2.2) * spRow.opacity
                            x: Math.min(cP, cN)
                            width: Math.abs(cP - cN)
                            height: 48 * 0.62 * Math.min(1, t * 1.3)
                            y: (48 - height) / 2
                            GGlass { anchors.fill: parent; gx: spg; outline: true; cornerR: height / 2; thickness: 18; strengthMul: 0.8; shadowAmt: 0.3 }
                        }
                    }

                    // ── search pill + the four round buttons ──
                    Row {
                        id: spRow
                        spacing: 8
                        opacity: !ui.spFull ? 1 : 0
                        visible: opacity > 0
                        scale: !ui.spFull ? 1 : 0.94
                        transformOrigin: Item.Center
                        Behavior on opacity { NumberAnimation { duration: 260; easing.type: Easing.OutCubic } }
                        Behavior on scale { NumberAnimation { duration: 320; easing.type: Easing.OutCubic } }
                        layer.enabled: opacity > 0 && opacity < 0.999
                        layer.sourceRect: Qt.rect(-24, -24, width + 48, height + 48)
                        layer.effect: MultiEffect { blurEnabled: true; blurMax: 32; blur: Math.min(1, (1 - spRow.opacity) * 0.9) }

                        Item {
                            id: spPill
                            width: spot.width - 5 * 56
                            height: 48
                            GGlass { anchors.fill: parent; gx: spg; outline: true; cornerR: 24; thickness: 20; strengthMul: 0.7; shadowAmt: 0.7; opacity: 1 - spot.pillMix }
                            Glyph {
                                x: 18; anchors.verticalCenter: parent.verticalCenter
                                width: 18; height: 18
                                kind: "search"; color: spPal.fg2
                            }
                            // placeholder / hover label: the old text blurs out while the new one sharpens in
                            Item {
                                id: phMorph
                                x: spInput.x + 3
                                width: spInput.width
                                height: 24
                                anchors.verticalCenter: parent.verticalCenter
                                visible: spInput.text === ""
                                readonly property string want: ui.spHoverLabel !== "" ? ui.spHoverLabel : "Spotlight Search"
                                property bool useA: true
                                property string tA: want
                                property string tB: want
                                property real mt: 1
                                readonly property real vA: useA ? mt : 1 - mt
                                readonly property real vB: 1 - vA
                                onWantChanged: {
                                    if (useA) tB = want; else tA = want;
                                    useA = !useA;
                                    phAnim.restart();
                                }
                                NumberAnimation { id: phAnim; target: phMorph; property: "mt"; from: 0; to: 1; duration: 280; easing.type: Easing.OutCubic }
                                Text {
                                    width: parent.width
                                    anchors.verticalCenter: parent.verticalCenter
                                    text: phMorph.tA
                                    color: spPal.fg2
                                    font.family: spPal.fam; font.pixelSize: 17
                                    elide: Text.ElideRight
                                    opacity: phMorph.vA
                                    scale: 0.94 + 0.06 * phMorph.vA
                                    transformOrigin: Item.Left
                                    visible: opacity > 0.01
                                    layer.enabled: phMorph.vA < 0.999
                                    layer.sourceRect: Qt.rect(-12, -8, width + 24, height + 16)
                                    layer.effect: MultiEffect { blurEnabled: true; blurMax: 16; blur: Math.min(1, (1 - phMorph.vA) * 0.9) }
                                }
                                Text {
                                    width: parent.width
                                    anchors.verticalCenter: parent.verticalCenter
                                    text: phMorph.tB
                                    color: spPal.fg2
                                    font.family: spPal.fam; font.pixelSize: 17
                                    elide: Text.ElideRight
                                    opacity: phMorph.vB
                                    scale: 0.94 + 0.06 * phMorph.vB
                                    transformOrigin: Item.Left
                                    visible: opacity > 0.01
                                    layer.enabled: phMorph.vB < 0.999
                                    layer.sourceRect: Qt.rect(-12, -8, width + 24, height + 16)
                                    layer.effect: MultiEffect { blurEnabled: true; blurMax: 16; blur: Math.min(1, (1 - phMorph.vB) * 0.9) }
                                }
                            }
                            TextInput {
                                id: spInput
                                x: 46
                                width: parent.width - 46 - 18
                                anchors.verticalCenter: parent.verticalCenter
                                clip: true
                                color: spPal.fg
                                selectionColor: root.accent
                                selectedTextColor: "white"
                                font.family: spPal.fam; font.pixelSize: 17
                                horizontalAlignment: /[\u0590-\u08ff]/.test(text) ? Text.AlignRight : Text.AlignLeft
                                onTextChanged: { if (!ui.spFull) { ui.spQuery = text; ui.spSel = 0; ui.armed = ""; if (/^(file|find)\s+/i.test(text)) root.updateFileSearch(text.replace(/^(file|find)\s+/i, "").trim()); } }
                                Keys.onPressed: event => ui.spKey(event)
                            }
                        }
                        Repeater {
                            model: [
                                { k: "appstore", id: "apps", label: "Apps" }, { k: "folder", id: "files", label: "Files" },
                                { k: "layers", id: "actions", label: "Actions" }, { k: "clipboard", id: "clip", label: "Clipboard" }, { k: "smile", id: "emoji", label: "Emoji" }
                            ]
                            delegate: CCBtn {
                                id: sbtn
                                required property var modelData
                                required property int index
                                t: spPal; gx: spg
                                outline: true
                                d: 48
                                shadow: 0.7
                                kind: modelData.k
                                on: ui.spMode === modelData.id
                                readonly property int dIdx: index - spot.jIdx
                                jT: (spot.jIdx >= 0 && dIdx === 0) ? Math.max(0, spot.jT) : 0
                                jN: (spot.jIdx >= 0 && Math.abs(dIdx) === 1) ? Math.max(0, spot.jT) : 0
                                jDir: dIdx > 0 ? -1 : 1
                                gooMix: (spot.jIdx >= 0 && Math.abs(dIdx) <= 1) ? Math.min(1, Math.max(0, spot.jT) * 3) : 0
                                z: (spot.jIdx >= 0 && dIdx === 0) ? 5 : 0
                                onDownChanged: {
                                    if (down) { spot.jIdx = index; spot.jDown = true; }
                                    else if (spot.jIdx === index) spot.jDown = false;
                                }
                                HoverHandler {
                                    onHoveredChanged: {
                                        if (hovered) ui.spHoverLabel = modelData.label;
                                        else if (ui.spHoverLabel === modelData.label) ui.spHoverLabel = "";
                                    }
                                }
                                onClicked: {
                                    if (modelData.id === "apps") ui.spSetMode(ui.spMode === "apps" ? "home" : "apps");
                                    else if (modelData.id === "actions") ui.spSetMode(ui.spMode === "actions" ? "home" : "actions");
                                    else if (modelData.id === "files") { ui.pop = ""; root.sh("dolphin \"$HOME\""); }
                                    else if (modelData.id === "clip") ui.spSetMode(ui.spMode === "clip" ? "home" : "clip");
                                    else ui.spSetMode(ui.spMode === "emoji" ? "home" : "emoji");
                                }
                            }
                        }
                    }

                    // ── results under the pill ──
                    Item {
                        id: resPanel
                        y: spRow.height + 10
                        width: spot.width
                        readonly property var items: ui.spFull ? [] : ui.spResults      // clipboard / emoji / apps have their own panels
                        property int keep: 1                         // last non-empty row count, so the panel shrinks while it fades out
                        onItemsChanged: if (items.length > 0) keep = items.length
                        readonly property int selIdx: Math.max(0, Math.min(ui.spSel, items.length - 1))
                        opacity: (!ui.spFull && items.length > 0) ? 1 : 0
                        visible: opacity > 0
                        Behavior on opacity { NumberAnimation { duration: 240; easing.type: Easing.OutCubic } }
                        layer.enabled: opacity > 0 && opacity < 0.999
                        layer.sourceRect: Qt.rect(-24, -24, width + 48, height + 48)
                        layer.effect: MultiEffect { blurEnabled: true; blurMax: 32; blur: Math.min(1, (1 - resPanel.opacity) * 0.9) }
                        height: (items.length > 0 ? items.length : keep) * 46 + 16
                        Behavior on height { NumberAnimation { duration: 280; easing.type: Easing.OutBack; easing.overshoot: 2.2 } }
                        GGlass { anchors.fill: parent; gx: spg; outline: true; cornerR: 26; thickness: 26; strengthMul: 0.8; shadowAmt: 0.5 }
                        Item {
                            x: 8; y: 8
                            width: parent.width - 16
                            height: parent.height - 16
                            clip: true
                            Rectangle {
                                y: resPanel.selIdx * 46
                                width: parent.width; height: 46; radius: 16
                                color: (resPanel.items[resPanel.selIdx] && resPanel.items[resPanel.selIdx].confirm === true
                                        && ui.armed === resPanel.items[resPanel.selIdx].title) ? "#FF453A" : root.accent
                                Behavior on y { NumberAnimation { duration: 140; easing.type: Easing.OutCubic } }
                                Behavior on color { ColorAnimation { duration: 120 } }
                            }
                        Column {
                            width: parent.width
                            Repeater {
                                model: resPanel.items
                                delegate: Item {
                                    id: rr
                                    required property var modelData
                                    required property int index
                                    readonly property string ico: (modelData && modelData.icon) ? String(modelData.icon) : ""
                                    readonly property bool sel: index === Math.min(ui.spSel, resPanel.items.length - 1)
                                    readonly property bool armedNow: modelData.confirm === true && ui.armed === modelData.title
                                    width: parent.width
                                    height: 46
                                    Item {
                                        x: 12
                                        anchors.verticalCenter: parent.verticalCenter
                                        width: 30; height: 30
                                        Image {
                                            visible: rr.ico !== ""
                                            anchors.fill: parent
                                            source: rr.ico
                                            sourceSize: Qt.size(64, 64)
                                            fillMode: Image.PreserveAspectFit
                                            asynchronous: true
                                            smooth: true
                                        }
                                        Glyph {
                                            visible: rr.ico === ""
                                            anchors.centerIn: parent
                                            width: 20; height: 20
                                            kind: (rr.modelData && rr.modelData.glyph) ? rr.modelData.glyph : ""
                                            color: rr.sel ? "white" : spPal.fg
                                        }
                                    }
                                    Text {
                                        x: 54
                                        anchors.verticalCenter: parent.verticalCenter
                                        width: parent.width - 54 - 140
                                        elide: Text.ElideRight
                                        text: rr.armedNow ? "Press Return again to confirm" : (rr.modelData ? rr.modelData.title : "")
                                        color: rr.sel ? "white" : spPal.fg
                                        font.family: spPal.fam; font.pixelSize: 14
                                    }
                                    Text {
                                        anchors.right: parent.right
                                        anchors.rightMargin: 16
                                        anchors.verticalCenter: parent.verticalCenter
                                        text: rr.modelData ? rr.modelData.sub : ""
                                        color: rr.sel ? Qt.rgba(1, 1, 1, 0.8) : spPal.fg2
                                        font.family: spPal.fam; font.pixelSize: 12
                                    }
                                    MouseArea {
                                        anchors.fill: parent
                                        hoverEnabled: true
                                        acceptedButtons: Qt.LeftButton | Qt.RightButton
                                        onEntered: ui.spSel = rr.index
                                        onClicked: mouse => {
                                            if (mouse.button === Qt.RightButton) {
                                                ui.spSel = rr.index;
                                                // right-click on an app result: the little macOS options menu
                                                ui.spOpenAppMenu(rr.modelData.entry, rr, mouse.x, mouse.y);
                                            } else ui.spActivate(rr.index);
                                        }
                                    }
                                }
                            }
                        }
                        }
                    }

                    // ── right-click mini menu on an app result (the macOS options menu) ──
                    // Small warm-glass popup anchored at the pointer, reusing the panels'
                    // glass (gx: spg) and the Spotlight palette. Hide App only excludes the
                    // app from Spotlight *search* (it stays installed & launchable — the
                    // Applications panel still lists it, where the menu offers "Show App");
                    // Pin to Dock talks to the dock's own pinned list.
                    Item {
                        id: spMenu
                        z: 30
                        readonly property bool open: ui.spMenuEntry !== null
                        width: 212
                        height: 12 + spMenuCol.height
                        x: Math.max(8, Math.min(spot.width - width - 8, ui.spMenuX - width + 26))
                        y: Math.max(8, Math.min(spot.height - height - 8, ui.spMenuY + 6))
                        opacity: open ? 1 : 0
                        scale: open ? 1 : 0.9
                        transformOrigin: Item.TopLeft
                        Behavior on opacity { NumberAnimation { duration: 90 } }
                        Behavior on scale { NumberAnimation { duration: 110; easing.type: Easing.OutCubic } }
                        GGlass { anchors.fill: parent; gx: spg; outline: true; cornerR: 14; thickness: 22; strengthMul: 0.55; shadowAmt: 0.5 }
                        Column {
                            id: spMenuCol
                            x: 6; y: 6
                            width: parent.width - 12
                            Repeater {
                                model: {
                                    if (!spMenu.open) return [];
                                    var m = [{ label: ui.spMenuEntry && root.spotIsHidden(ui.spMenuEntry) ? "Show App" : "Hide App",
                                               run: function (e) { if (e) root.spotToggleHidden(e); } }];
                                    if (!(ui.spMenuEntry && ui.spMenuEntry.noDock))
                                        m.push({ label: ui.spMenuEntry && root.spotIsPinned(ui.spMenuEntry) ? "Remove from Dock" : "Pin to Dock",
                                                 run: function (e) { if (e) root.spotPin(e); } });
                                    return m;
                                }
                                delegate: Item {
                                    id: smi
                                    required property var modelData
                                    width: spMenuCol.width
                                    height: 26
                                    Rectangle {
                                        anchors.fill: parent
                                        radius: 6
                                        color: sma.containsMouse ? root.accent : "transparent"
                                    }
                                    Text {
                                        x: 12
                                        anchors.verticalCenter: parent.verticalCenter
                                        width: parent.width - 24
                                        elide: Text.ElideRight
                                        text: smi.modelData.label
                                        color: sma.containsMouse ? "white" : spPal.fg
                                        font.family: spPal.fam; font.pixelSize: 13
                                    }
                                    MouseArea {
                                        id: sma
                                        anchors.fill: parent
                                        hoverEnabled: true
                                        onClicked: {
                                            // the entry must be read BEFORE closing: the run() bodies
                                            // take it as an argument, so order never matters
                                            var e = ui.spMenuEntry;
                                            ui.spMenuEntry = null;
                                            if (e && smi.modelData.run) smi.modelData.run(e);
                                        }
                                    }
                                }
                            }
                        }
                        // any press elsewhere closes the menu: this sits over the whole panel
                        // but BELOW the menu row Column (z: -1), so it is still topmost for
                        // the rows underneath while the menu is open — without stealing the
                        // menu's own clicks
                        MouseArea {
                            anchors.fill: spot
                            z: -1
                            enabled: spMenu.open
                            onClicked: ui.spMenuEntry = null
                        }
                    }

                    // ── Clipboard history panel (macOS Tahoe style) ──
                    Item {
                        id: clipPanel
                        opacity: ui.spMode === "clip" ? 1 : 0
                        visible: opacity > 0
                        scale: ui.spMode === "clip" ? 1 : 0.94
                        transformOrigin: Item.Top
                        Behavior on opacity { NumberAnimation { duration: 280; easing.type: Easing.OutCubic } }
                        Behavior on scale { NumberAnimation { duration: 340; easing.type: Easing.OutCubic } }
                        layer.enabled: opacity > 0 && opacity < 0.999
                        layer.sourceRect: Qt.rect(-24, -24, width + 48, height + 48)
                        layer.effect: MultiEffect { blurEnabled: true; blurMax: 32; blur: Math.min(1, (1 - clipPanel.opacity) * 0.9) }
                        width: spot.width
                        readonly property var items: ui.spMode === "clip" ? ui.spResults : []
                        readonly property int rowH: 56
                        readonly property int shown: Math.min(items.length, 7)
                        readonly property string emptyTitle: root.clipState === "missing" ? "Clipboard history isn't set up"
                            : (!root.clipHistory ? "Clipboard history is off"
                            : (root.clipLoading && root.clipEntries.length === 0 ? "Loading\u2026"
                            : (ui.spQuery.trim() !== "" ? "No Results" : "Nothing copied yet")))
                        readonly property string emptySub: root.clipState === "missing" ? "Install cliphist and wl-clipboard, then open this tab again"
                            : (!root.clipHistory ? "Turn it on in System Settings \u2192 Menu Bar"
                            : (ui.spQuery.trim() === "" && !root.clipLoading ? "Copy some text or an image and it will show up here" : ""))
                        height: 64 + (items.length > 0 ? shown * rowH + 14 : 118)
                        Behavior on height { NumberAnimation { duration: 220; easing.type: Easing.OutCubic } }
                        GGlass { anchors.fill: parent; gx: spg; outline: true; cornerR: 32; thickness: 30; strengthMul: 0.85; shadowAmt: 0.5 }

                        Item {
                            id: clipHeader
                            x: 20
                            width: parent.width - 40
                            height: 64
                            Rectangle {
                                id: clipChip
                                anchors.verticalCenter: parent.verticalCenter
                                width: 34; height: 34; radius: 10
                                color: root.accent
                                Glyph { anchors.centerIn: parent; width: 20; height: 20; kind: "clipboard"; color: "white" }
                            }
                            Text {
                                id: clipLabel
                                x: 46
                                anchors.verticalCenter: parent.verticalCenter
                                text: "Clipboard"
                                color: spPal.fg
                                font.family: spPal.fam; font.pixelSize: 24; font.weight: Font.Medium
                            }
                            TextInput {
                                id: clipInput
                                x: clipLabel.x + clipLabel.width + 14
                                width: parent.width - x - 48
                                anchors.verticalCenter: parent.verticalCenter
                                clip: true
                                color: spPal.fg
                                selectionColor: root.accent
                                selectedTextColor: "white"
                                font.family: spPal.fam; font.pixelSize: 24
                                onTextChanged: { if (ui.spMode === "clip") { ui.spQuery = text; ui.spSel = 0; } }
                                Keys.onPressed: event => ui.spKey(event)
                            }
                            CCBtn {
                                t: spPal; gx: spg
                                outline: true
                                d: 34
                                bounce: true
                                anchors.right: parent.right
                                anchors.verticalCenter: parent.verticalCenter
                                kind: "dots"
                                on: ui.clipMenu
                                onClicked: ui.clipMenu = !ui.clipMenu
                            }
                        }

                        ListView {
                            id: clipListView
                            x: 8; y: 64
                            width: parent.width - 16
                            height: clipPanel.shown * clipPanel.rowH
                            visible: clipPanel.items.length > 0
                            clip: true
                            boundsBehavior: Flickable.StopAtBounds
                            model: clipPanel.items
                            // 2× mouse wheel / 2.4× touchpad: the native Qt 6.6 scroll is too slow here
                            WheelHandler {
                                acceptedDevices: PointerDevice.Mouse | PointerDevice.TouchPad
                                onWheel: (event) => {
                                    var max = Math.max(0, clipListView.contentHeight - clipListView.height);
                                    var d = event.pixelDelta.y !== 0 ? event.pixelDelta.y * 2.4 : event.angleDelta.y * 2.0;
                                    clipListView.contentY = Math.max(0, Math.min(max, clipListView.contentY - d));
                                    event.accepted = true;
                                }
                            }
                            Connections {
                                target: ui
                                function onSpSelChanged() {
                                    if (ui.spHover) { ui.spHover = false; return; }
                                    if (ui.spMode === "clip" && clipPanel.items.length > 0)
                                        clipListView.positionViewAtIndex(Math.min(ui.spSel, clipPanel.items.length - 1), ListView.Contain);
                                }
                            }
                            delegate: Item {
                                id: cr
                                required property var modelData
                                required property int index
                                readonly property bool sel: index === Math.min(ui.spSel, clipPanel.items.length - 1)
                                width: ListView.view.width
                                height: clipPanel.rowH
                                Rectangle {
                                    anchors.fill: parent
                                    anchors.topMargin: 2; anchors.bottomMargin: 2
                                    radius: 16
                                    color: root.accent
                                    opacity: cr.sel ? 1 : 0
                                    Behavior on opacity { NumberAnimation { duration: 90 } }
                                }
                                Item {
                                    x: 14
                                    anchors.verticalCenter: parent.verticalCenter
                                    width: 36; height: 36
                                    Rectangle {
                                        visible: cr.modelData.kind === "text" || cr.modelData.kind === "url"
                                        anchors.fill: parent
                                        radius: 10
                                        color: cr.sel ? Qt.rgba(1, 1, 1, 0.22) : (spPal.dark ? Qt.rgba(1, 1, 1, 0.10) : Qt.rgba(0, 0, 0, 0.06))
                                        Glyph {
                                            anchors.centerIn: parent
                                            width: 20; height: 20
                                            kind: cr.modelData.kind === "url" ? "link" : "doc"
                                            color: cr.sel ? "white" : spPal.fg2
                                        }
                                    }
                                    Rectangle {
                                        visible: cr.modelData.kind === "color"
                                        anchors.fill: parent
                                        radius: 10
                                        color: cr.modelData.kind === "color" ? cr.modelData.color : "transparent"
                                        border.width: 1; border.color: Qt.rgba(0, 0, 0, 0.25)
                                    }
                                    Item {
                                        visible: cr.modelData.kind === "image"
                                        anchors.fill: parent
                                        Rectangle { anchors.fill: parent; radius: 10; color: spPal.dark ? Qt.rgba(1, 1, 1, 0.10) : Qt.rgba(0, 0, 0, 0.06) }
                                        Image {
                                            anchors.fill: parent
                                            source: cr.modelData.kind === "image" ? cr.modelData.thumb : ""
                                            sourceSize: Qt.size(72, 72)
                                            fillMode: Image.PreserveAspectCrop
                                            asynchronous: true
                                            layer.enabled: true
                                            layer.effect: MultiEffect {
                                                maskEnabled: true
                                                maskSource: thMask
                                                maskThresholdMin: 0.5
                                                maskSpreadAtMin: 1.0
                                            }
                                        }
                                        Item {
                                            id: thMask
                                            anchors.fill: parent
                                            visible: false
                                            layer.enabled: true
                                            Rectangle { anchors.fill: parent; radius: 10; color: "black" }
                                        }
                                    }
                                }
                                Text {
                                    x: 62; y: 9
                                    width: parent.width - 62 - 56
                                    elide: Text.ElideRight
                                    text: cr.modelData ? cr.modelData.title : ""
                                    color: cr.sel ? "white" : spPal.fg
                                    font.family: spPal.fam; font.pixelSize: 14
                                }
                                Text {
                                    x: 62; y: 31
                                    width: parent.width - 62 - 56
                                    elide: Text.ElideRight
                                    text: cr.modelData ? cr.modelData.sub : ""
                                    color: cr.sel ? Qt.rgba(1, 1, 1, 0.8) : spPal.fg2
                                    font.family: spPal.fam; font.pixelSize: 12
                                }
                                Glyph {
                                    visible: cr.sel
                                    anchors.right: parent.right
                                    anchors.rightMargin: 18
                                    anchors.verticalCenter: parent.verticalCenter
                                    width: 18; height: 18
                                    kind: "return"; color: "white"
                                }
                                MouseArea {
                                    anchors.fill: parent
                                    hoverEnabled: true
                                    onEntered: { if (ui.spSel !== cr.index) { ui.spHover = true; ui.spSel = cr.index; } }
                                    onClicked: ui.spActivate(cr.index)
                                }
                            }
                        }

                        Column {
                            visible: clipPanel.items.length === 0
                            x: 20; y: 64
                            width: parent.width - 40
                            height: 118
                            spacing: 6
                            topPadding: 30
                            Text {
                                width: parent.width
                                horizontalAlignment: Text.AlignHCenter
                                text: clipPanel.emptyTitle
                                color: spPal.fg
                                font.family: spPal.fam; font.pixelSize: 15; font.weight: Font.Medium
                            }
                            Text {
                                width: parent.width
                                horizontalAlignment: Text.AlignHCenter
                                wrapMode: Text.WordWrap
                                text: clipPanel.emptySub
                                color: spPal.fg2
                                font.family: spPal.fam; font.pixelSize: 12
                            }
                        }

                        // the round "..." menu
                        MouseArea { anchors.fill: parent; z: 4; visible: ui.clipMenu; onClicked: ui.clipMenu = false }
                        Item {
                            id: clipMenuPop
                            z: 5
                            visible: ui.clipMenu
                            x: parent.width - width - 20
                            y: 58
                            width: 250
                            height: 3 * 40 + 12
                            GGlass { anchors.fill: parent; gx: spg; outline: true; cornerR: 20; thickness: 22; strengthMul: 0.8; shadowAmt: 0.6 }
                            Column {
                                x: 6; y: 6
                                width: parent.width - 12
                                Repeater {
                                    model: ["auto", "del", "clear"]
                                    delegate: Item {
                                        id: cm
                                        required property string modelData
                                        width: parent.width; height: 40
                                        readonly property bool armedNow: modelData === "clear" && ui.armed === "clipclear"
                                        Rectangle {
                                            anchors.fill: parent
                                            radius: 14
                                            color: cm.armedNow ? "#FF453A" : root.accent
                                            opacity: cmMa.containsMouse ? 1 : 0
                                        }
                                        Glyph {
                                            visible: cm.modelData === "auto" && root.clipAutoPaste
                                            x: 12; anchors.verticalCenter: parent.verticalCenter
                                            width: 16; height: 16
                                            kind: "check"; color: cmMa.containsMouse ? "white" : spPal.fg
                                        }
                                        Text {
                                            x: 38
                                            anchors.verticalCenter: parent.verticalCenter
                                            text: cm.modelData === "auto" ? "Paste Automatically"
                                                  : (cm.modelData === "del" ? "Delete Selected"
                                                  : (cm.armedNow ? "Click again to confirm" : "Clear History"))
                                            color: cmMa.containsMouse ? "white" : ((cm.modelData === "clear") ? "#FF453A" : spPal.fg)
                                            font.family: spPal.fam; font.pixelSize: 14
                                        }
                                        MouseArea {
                                            id: cmMa
                                            anchors.fill: parent
                                            hoverEnabled: true
                                            onClicked: {
                                                if (cm.modelData === "auto") root.clipAutoPaste = !root.clipAutoPaste;
                                                else if (cm.modelData === "del") {
                                                    var n = clipPanel.items.length;
                                                    if (n > 0) root.clipDelete(clipPanel.items[Math.min(ui.spSel, n - 1)]);
                                                    ui.clipMenu = false;
                                                } else {
                                                    if (ui.armed === "clipclear") { ui.armed = ""; root.clipClear(); ui.clipMenu = false; }
                                                    else ui.armed = "clipclear";
                                                }
                                            }
                                        }
                                    }
                                }
                            }
                        }
                    }

                    // ── Emoji panel ──
                    Item {
                        id: emojiPanel
                        opacity: ui.spMode === "emoji" ? 1 : 0
                        visible: opacity > 0
                        scale: ui.spMode === "emoji" ? 1 : 0.94
                        transformOrigin: Item.Top
                        Behavior on opacity { NumberAnimation { duration: 280; easing.type: Easing.OutCubic } }
                        Behavior on scale { NumberAnimation { duration: 340; easing.type: Easing.OutCubic } }
                        layer.enabled: opacity > 0 && opacity < 0.999
                        layer.sourceRect: Qt.rect(-24, -24, width + 48, height + 48)
                        layer.effect: MultiEffect { blurEnabled: true; blurMax: 32; blur: Math.min(1, (1 - emojiPanel.opacity) * 0.9) }
                        width: spot.width
                        readonly property int cell: 50
                        readonly property int gridRows: 6
                        readonly property var items: ui.spMode === "emoji" ? ui.spResults : []
                        readonly property var cur: items[Math.min(ui.spSel, items.length - 1)]
                        height: 64 + 42 + gridRows * cell + 46
                        GGlass { anchors.fill: parent; gx: spg; outline: true; cornerR: 32; thickness: 30; strengthMul: 0.85; shadowAmt: 0.5 }

                        Item {
                            x: 20
                            width: parent.width - 40
                            height: 64
                            Rectangle {
                                id: emojiChip
                                anchors.verticalCenter: parent.verticalCenter
                                width: 34; height: 34; radius: 10
                                color: root.accent
                                Glyph { anchors.centerIn: parent; width: 20; height: 20; kind: "smile"; color: "white" }
                            }
                            Text {
                                id: emojiLabel
                                x: 46
                                anchors.verticalCenter: parent.verticalCenter
                                text: "Emoji"
                                color: spPal.fg
                                font.family: spPal.fam; font.pixelSize: 24; font.weight: Font.Medium
                            }
                            TextInput {
                                id: emojiInput
                                x: emojiLabel.x + emojiLabel.width + 14
                                width: parent.width - x
                                anchors.verticalCenter: parent.verticalCenter
                                clip: true
                                color: spPal.fg
                                selectionColor: root.accent
                                selectedTextColor: "white"
                                font.family: spPal.fam; font.pixelSize: 24
                                onTextChanged: { if (ui.spMode === "emoji") { ui.spQuery = text; ui.spSel = 0; } }
                                Keys.onPressed: event => ui.spKey(event)
                            }
                        }

                        // category tabs
                        Row {
                            x: 20; y: 64
                            opacity: ui.spQuery.trim() === "" ? 1 : 0.35
                            Repeater {
                                model: ["\uD83D\uDD58", "\uD83D\uDE00", "\uD83E\uDDD1", "\uD83D\uDC3B", "\uD83C\uDF54", "\u2708\uFE0F", "\u26BD", "\uD83D\uDCA1", "\uD83D\uDD23", "\uD83C\uDFF3\uFE0F"]
                                delegate: Item {
                                    id: tab
                                    required property string modelData
                                    required property int index
                                    width: 60; height: 36
                                    Rectangle {
                                        anchors.centerIn: parent
                                        width: 48; height: 32; radius: 12
                                        color: root.accent
                                        opacity: (ui.emCat === tab.index && ui.spQuery.trim() === "") ? 0.9 : (tabMa.containsMouse ? 0.25 : 0)
                                        Behavior on opacity { NumberAnimation { duration: 100 } }
                                    }
                                    Text {
                                        anchors.centerIn: parent
                                        text: tab.modelData
                                        font.family: root.emojiFont; font.pixelSize: 22
                                    }
                                    MouseArea {
                                        id: tabMa
                                        anchors.fill: parent
                                        hoverEnabled: true
                                        onClicked: {
                                            emojiInput.text = "";
                                            ui.emCat = tab.index; ui.spSel = 0;
                                            emojiInput.forceActiveFocus();
                                        }
                                    }
                                }
                            }
                        }

                        GridView {
                            id: emojiGrid
                            x: 20; y: 64 + 42
                            width: ui.emCols * emojiPanel.cell
                            height: emojiPanel.gridRows * emojiPanel.cell
                            cellWidth: emojiPanel.cell
                            cellHeight: emojiPanel.cell
                            clip: true
                            boundsBehavior: Flickable.StopAtBounds
                            model: emojiPanel.items
                            // 2× mouse wheel / 2.4× touchpad: the native Qt 6.6 scroll is too slow here
                            WheelHandler {
                                acceptedDevices: PointerDevice.Mouse | PointerDevice.TouchPad
                                onWheel: (event) => {
                                    var max = Math.max(0, emojiGrid.contentHeight - emojiGrid.height);
                                    var d = event.pixelDelta.y !== 0 ? event.pixelDelta.y * 2.4 : event.angleDelta.y * 2.0;
                                    emojiGrid.contentY = Math.max(0, Math.min(max, emojiGrid.contentY - d));
                                    event.accepted = true;
                                }
                            }
                            Connections {
                                target: ui
                                function onSpSelChanged() {
                                    if (ui.spHover) { ui.spHover = false; return; }
                                    if (ui.spMode === "emoji" && emojiPanel.items.length > 0)
                                        emojiGrid.positionViewAtIndex(Math.min(ui.spSel, emojiPanel.items.length - 1), GridView.Contain);
                                }
                            }
                            delegate: Item {
                                id: ec
                                required property var modelData
                                required property int index
                                readonly property bool sel: index === Math.min(ui.spSel, emojiPanel.items.length - 1)
                                width: emojiPanel.cell; height: emojiPanel.cell
                                Rectangle {
                                    anchors.centerIn: parent
                                    width: parent.width - 4; height: parent.height - 4
                                    radius: 14
                                    color: root.accent
                                    opacity: ec.sel ? 1 : 0
                                }
                                Text {
                                    anchors.centerIn: parent
                                    text: ec.modelData ? ec.modelData[0] : ""
                                    font.family: root.emojiFont; font.pixelSize: 36
                                }
                                MouseArea {
                                    anchors.fill: parent
                                    hoverEnabled: true
                                    onEntered: { if (ui.spSel !== ec.index) { ui.spHover = true; ui.spSel = ec.index; } }
                                    onClicked: { ui.pop = ""; root.emojiPick(ec.modelData); }
                                }
                            }
                        }
                        Text {
                            visible: emojiPanel.items.length === 0
                            x: 20; y: 64 + 42
                            width: parent.width - 40
                            height: emojiPanel.gridRows * emojiPanel.cell
                            horizontalAlignment: Text.AlignHCenter
                            verticalAlignment: Text.AlignVCenter
                            text: ui.spQuery.trim() !== "" ? "No Results" : "No recently used emoji"
                            color: spPal.fg2
                            font.family: spPal.fam; font.pixelSize: 14
                        }

                        // footer: name of the highlighted emoji
                        Item {
                            x: 20; y: parent.height - 46
                            width: parent.width - 40; height: 46
                            Rectangle { width: parent.width; height: 1; color: spPal.sep }
                            Text {
                                x: 4
                                anchors.verticalCenter: parent.verticalCenter
                                width: parent.width - 180
                                elide: Text.ElideRight
                                text: emojiPanel.cur ? (emojiPanel.cur[0] + "  " + emojiPanel.cur[1]) : ""
                                color: spPal.fg2
                                font.family: spPal.fam; font.pixelSize: 13
                            }
                            Text {
                                anchors.right: parent.right
                                anchors.rightMargin: 4
                                anchors.verticalCenter: parent.verticalCenter
                                text: root.clipAutoPaste ? "Return to insert" : "Return to copy"
                                color: spPal.fg3
                                font.family: spPal.fam; font.pixelSize: 12
                            }
                        }
                    }

                    // ── Applications panel ──
                    Item {
                        id: appsPanel
                        opacity: ui.spMode === "apps" ? 1 : 0
                        visible: opacity > 0
                        scale: ui.spMode === "apps" ? 1 : 0.94
                        transformOrigin: Item.Top
                        Behavior on opacity { NumberAnimation { duration: 280; easing.type: Easing.OutCubic } }
                        Behavior on scale { NumberAnimation { duration: 340; easing.type: Easing.OutCubic } }
                        layer.enabled: opacity > 0 && opacity < 0.999
                        layer.sourceRect: Qt.rect(-24, -24, width + 48, height + 48)
                        layer.effect: MultiEffect { blurEnabled: true; blurMax: 32; blur: Math.min(1, (1 - appsPanel.opacity) * 0.9) }
                        width: spot.width
                        height: Math.min(64 + appsCol.height + 14, 520)
                        GGlass { anchors.fill: parent; gx: spg; outline: true; cornerR: 32; thickness: 30; strengthMul: 0.85; shadowAmt: 0.5 }

                        Item {
                            id: appsHeader
                            x: 24
                            width: parent.width - 48
                            height: 64
                            Glyph {
                                anchors.verticalCenter: parent.verticalCenter
                                width: 24; height: 24
                                kind: "appstore"; color: spPal.fg2
                            }
                            Text {
                                x: 40 + 3
                                anchors.verticalCenter: parent.verticalCenter
                                visible: appsInput.text === ""
                                text: "Applications"
                                color: spPal.fg3
                                font.family: spPal.fam; font.pixelSize: 24
                            }
                            TextInput {
                                id: appsInput
                                x: 40
                                width: parent.width - 40 - 48
                                anchors.verticalCenter: parent.verticalCenter
                                clip: true
                                color: spPal.fg
                                selectionColor: root.accent
                                selectedTextColor: "white"
                                font.family: spPal.fam; font.pixelSize: 24
                                onTextChanged: { if (ui.spMode === "apps") { ui.spQuery = text; ui.spSel = 0; } }
                                Keys.onPressed: event => ui.spKey(event)
                            }
                            CCBtn {
                                t: spPal; gx: spg
                                outline: true
                                d: 34
                                bounce: true
                                anchors.right: parent.right
                                anchors.verticalCenter: parent.verticalCenter
                                kind: "dots"
                                onClicked: ui.spSetMode("home")
                            }
                        }

                        Flickable {
                            id: appsFlick
                            y: 64
                            width: parent.width
                            height: parent.height - 64 - 6
                            contentWidth: width
                            contentHeight: appsCol.height + 8
                            clip: true
                            boundsBehavior: Flickable.StopAtBounds

                            // Qt's native wheel scrolling advances only ~60 px per notch, and since Qt 6.6
                            // touchpads feel sluggish too. Scroll 2× on a mouse wheel and 2.4× on a
                            // touchpad (which reports a fine-grained pixelDelta).
                            WheelHandler {
                                acceptedDevices: PointerDevice.Mouse | PointerDevice.TouchPad
                                onWheel: (event) => {
                                    var max = Math.max(0, appsFlick.contentHeight - appsFlick.height);
                                    var d = event.pixelDelta.y !== 0 ? event.pixelDelta.y * 2.4 : event.angleDelta.y * 2.0;
                                    appsFlick.contentY = Math.max(0, Math.min(max, appsFlick.contentY - d));
                                    event.accepted = true;
                                }
                            }

                            Column {
                                id: appsCol
                                x: 24
                                width: appsFlick.width - 48

                                Repeater {
                                    id: appsRep
                                    model: {
                                        var rev = root.spHiddenRev;   // binding-level read: hiding/showing an app rebuilds the grid instantly
                                        return ui.spQuery.trim() === "" ? root.appSections : root.appSearchSection(ui.spQuery);
                                    }
                                    delegate: Column {
                                        id: sec
                                        required property var modelData
                                        readonly property bool searching: ui.spQuery.trim() !== ""
                                        readonly property bool expanded: searching || ui.spExpanded[modelData.name] === true
                                        readonly property int shown: expanded ? modelData.apps.length : Math.min(5, modelData.apps.length)
                                        width: appsCol.width

                                        Rectangle { width: parent.width; height: 1; color: spPal.sep }
                                        Item {
                                            width: parent.width
                                            height: 38
                                            Text {
                                                anchors.verticalCenter: parent.verticalCenter
                                                text: sec.modelData.name
                                                color: spPal.fg
                                                font.family: spPal.fam; font.pixelSize: 13; font.weight: Font.Bold
                                            }
                                            Text {
                                                visible: !sec.searching && sec.modelData.apps.length > 5
                                                anchors.right: parent.right
                                                anchors.verticalCenter: parent.verticalCenter
                                                text: sec.expanded ? "Show Less" : "Show More"
                                                color: root.accent
                                                font.family: spPal.fam; font.pixelSize: 12; font.weight: Font.Bold
                                                MouseArea {
                                                    anchors.fill: parent
                                                    anchors.margins: -6
                                                    onClicked: ui.spToggleSection(sec.modelData.name)
                                                }
                                            }
                                        }
                                        Grid {
                                            columns: 5
                                            Repeater {
                                                model: sec.shown
                                                delegate: Item {
                                                    id: cell
                                                    required property int index
                                                    readonly property var e: sec.modelData.apps[index]
                                                    width: appsCol.width / 5
                                                    height: 96
                                                                                                                                                            Rectangle {
                                                        anchors.fill: parent
                                                        anchors.margins: 2
                                                        radius: 16
                                                        color: cma.containsMouse ? spPal.hover : "transparent"
                                                    }
                                                    Image {
                                                        anchors.horizontalCenter: parent.horizontalCenter
                                                        y: 10
                                                        width: 56; height: 56
                                                        source: root.iconSrc(cell.e.icon)
                                                        sourceSize: Qt.size(128, 128)
                                                        fillMode: Image.PreserveAspectFit
                                                        asynchronous: true
                                                        smooth: true
                                                    }
                                                    Text {
                                                        y: 72
                                                        width: parent.width - 8
                                                        x: 4
                                                        horizontalAlignment: Text.AlignHCenter
                                                        elide: Text.ElideRight
                                                        text: cell.e.name
                                                        color: spPal.fg
                                                        font.family: spPal.fam; font.pixelSize: 12
                                                    }
                                                    MouseArea {
                                                        id: cma
                                                        anchors.fill: parent
                                                        hoverEnabled: true
                                                        acceptedButtons: Qt.LeftButton | Qt.RightButton
                                                        onClicked: mouse => {
                                                            if (mouse.button === Qt.RightButton) ui.spOpenAppMenu(cell.e, cell, mouse.x, mouse.y);
                                                            else { ui.pop = ""; root.launchApp(cell.e); }
                                                        }
                                                    }
                                                }
                                            }
                                        }
                                        Item { width: 1; height: 10 }
                                    }
                                }
                                Text {
                                    visible: ui.spQuery.trim() !== "" && appsRep.count === 0
                                    width: parent.width
                                    height: 90
                                    horizontalAlignment: Text.AlignHCenter
                                    verticalAlignment: Text.AlignVCenter
                                    text: "No Results"
                                    color: spPal.fg2
                                    font.family: spPal.fam; font.pixelSize: 14
                                }
                            }
                        }
                    }
                }

            }
        }
        }
    }
}
