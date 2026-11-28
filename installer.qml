import "lucidprefs"
import "lucidupdate"
import "support/installer"
import QtQuick
import QtQuick.Controls.Basic
import Quickshell
import Quickshell.Io
import qs
import qs.lucidui

// the graphical installer, opened by ./install.sh. its switches become install.sh's own flags
// and the run is the updater's (updater.py --src), so it asks exactly what the terminal would
//
//   qs -p ./installer.qml
ShellRoot {
    id: root

    readonly property string home: Quickshell.env("HOME")
    readonly property bool running: Updates.flow !== ""
    readonly property var choices: [{
        "flag": "--no-hypr",
        "icon": "keyboard",
        "label": I18n.tr("Hyprland config"),
        "sub": I18n.tr("Binds, window rules, blur and autostart")
    }, {
        "flag": "--no-theming",
        "icon": "palette",
        "label": I18n.tr("Colours from your wallpaper"),
        "sub": I18n.tr("Palettes, and the hook that recolours it all")
    }, {
        "flag": "--no-look",
        "icon": "terminal",
        "label": I18n.tr("The Lucid look"),
        "sub": "fastfetch, the foot palette and the kitty config"
    }, {
        "flag": "--no-apps",
        "icon": "dock",
        "label": I18n.tr("Apps"),
        "sub": "Pick a browser, terminal, editor and more: Apps below"
    }, {
        "flag": "--no-wallpapers",
        "icon": "wallpaper",
        "label": I18n.tr("Wallpapers"),
        "sub": "Copied to ~/Pictures/wallpapers"
    }, {
        "flag": "--no-sddm",
        "onFlag": "--login-screen",
        "icon": "login",
        "label": I18n.tr("Login screen"),
        "sub": I18n.tr("The SDDM theme, from your next login"),
        "needs": "--no-theming",
        "needsText": I18n.tr("Comes with the colours from your wallpaper")
    }]
    // what install.sh was given besides --gui
    readonly property var given: (Quickshell.env("LUCID_INSTALL_ARGS") || "").split(" ").filter((a) => {
        return a !== "";
    })
    // the flags of whatever was switched off, starting from the command line
    property var off: root.choices.filter((c) => {
        return root.given.indexOf(c.flag) !== -1;
    }).map((c) => {
        return c.flag;
    })
    // sddm installed, and the display manager that actually starts ("" none). when it
    // is not sddm, install.sh asks to switch to it
    property bool sddmThere: false
    property string dm: ""
    readonly property string dmName: ({
        "gdm": "GDM",
        "lxdm": "LXDM",
        "xdm": "XDM",
        "lightdm": "LightDM",
        "plasmalogin": I18n.tr("Plasma Login"),
        "ly": I18n.tr("Ly")
    })[root.dm] || root.dm
    // the Hyprland config already in place: "" none, "lucid" from an earlier
    // install (refreshed without asking), "lua" or "conf" someone else's
    property string hyprNow: ""
    // install.sh did not put Lucid's Hyprland config in, so nothing starts it at login
    readonly property bool hyprKept: !!Updates.result && Updates.result.hyprKept === true
    readonly property string launcher: "~/.config/lucid/launch-shell.sh"
    // the desktop the window opened on when it is not Hyprland: Lucid waits for a login into Hyprland
    readonly property string desktop: Quickshell.env("XDG_CURRENT_DESKTOP") || ""
    readonly property string elsewhere: Quickshell.env("HYPRLAND_INSTANCE_SIGNATURE") ? "" : (root.desktop.split(":").pop() || "another desktop")

    // "light" or "dark" from the button, one of two schemes made with matugen; "" is the one in use
    property string mode: ""

    // the app and look pickers, opened from the two buttons under the switches.
    // "" is the switches, "app" or "look" is that list
    property string page: ""
    // the two lists, straight from install.sh --list, so the window offers
    // exactly what the terminal picker would and no list lives twice
    property var catalog: []
    // the ticked packages and look items; they become --apps and --look
    property var appSel: []
    property var lookSel: []

    function loadCatalog(text) {
        var out = [];
        text.trim().split("\n").forEach((line) => {
            var f = line.split("|");
            if (f.length < 6)
                return;

            out.push({
                "kind": f[0],
                "section": f[1],
                "id": f[2],
                "label": f[3],
                "value": f[4],
                "extra": f[5],
                "installed": f[6] === "1"
            });
        });
        root.catalog = out;
        // an app that is already there starts ticked and locked, as in the
        // terminal picker, so it is counted and passed along in --apps
        root.appSel = out.filter((r) => {
            return r.kind === "app" && r.installed;
        }).map((r) => {
            return r.value;
        });
    }

    // the open page's rows, with a heading wherever the section changes
    function pageRows() {
        var out = [];
        var seen = "";
        root.catalog.forEach((r) => {
            if (r.kind !== root.page)
                return;

            if (r.section !== seen) {
                seen = r.section;
                out.push({
                    "kind": "head",
                    "section": r.section,
                    "value": r.section
                });
            }
            out.push(r);
        });
        return out;
    }

    function picked(r) {
        if (r.kind === "app")
            return root.appSel.indexOf(r.value) !== -1;

        return root.lookSel.indexOf(r.value) !== -1;
    }

    function pick(r) {
        if (root.pickLocked(r))
            return;

        var list = root.appSel;
        if (r.kind !== "app")
            list = root.lookSel;

        var next = list.indexOf(r.value) === -1 ? list.concat([r.value]) : list.filter((v) => {
            return v !== r.value;
        });
        if (r.kind === "app")
            root.appSel = next;
        else
            root.lookSel = next;
    }

    // a row that cannot be ticked: an app already installed, or a look item
    // whose tool is not there, so it can neither be ticked nor sent --look
    function pickLocked(r) {
        if (r.kind === "app")
            return r.installed;

        return !r.installed;
    }

    // a switch by its flag, for the two whose picks ride along with it
    function choice(flag) {
        return root.choices.find((c) => {
            return c.flag === flag;
        });
    }

    // animated, so a new picture fades the accent over rather than snapping
    property color seed: tour.seed

    function toggle(flag) {
        root.off = root.off.indexOf(flag) === -1 ? root.off.concat([flag]) : root.off.filter((f) => {
            return f !== flag;
        });
    }

    function locked(c) {
        return !!c.needs && root.off.indexOf(c.needs) !== -1;
    }

    function subOf(c) {
        if (c.flag === "--no-sddm" && root.dm !== "sddm") {
            var other = root.dmName;
            if (root.sddmThere)
                return (other !== "" ? I18n.tr("Swaps %1 for SDDM", other) : I18n.tr("Makes SDDM your login screen")) + I18n.tr(", asked first");

            return (other !== "" ? I18n.tr("Installs SDDM over %1", other) : I18n.tr("Installs SDDM as your login screen")) + I18n.tr(", asked first");
        }
        if (c.flag !== "--no-hypr" || root.hyprNow === "")
            return c.sub;

        return root.hyprNow === "lucid" ? I18n.tr("Refreshed from your last install, backed up") : I18n.tr("Yours is backed up, and you are asked first");
    }

    function isOn(c) {
        return root.off.indexOf(c.flag) === -1 && !root.locked(c);
    }

    // each switch is its flag when off, or its onFlag when on; anything else
    // from the command line (-y, --skip-deps, --with-hypr) rides along
    function install() {
        var mine = [];
        root.choices.forEach((c) => {
            mine.push(c.flag);
            if (c.onFlag)
                mine.push(c.onFlag);

        });
        var args = root.given.filter((a) => {
            return mine.indexOf(a) === -1;
        });
        root.choices.forEach((c) => {
            if (!root.isOn(c))
                args.push(c.flag);
            else if (c.onFlag)
                args.push(c.onFlag);
        });
        // what was ticked in the pickers, as the flags install.sh takes instead
        // of asking. nothing ticked installs nothing, as in the terminal
        if (root.appSel.length > 0 && root.isOn(root.choice("--no-apps")))
            args.push("--apps", root.appSel.join(","));

        if (root.lookSel.length > 0 && root.isOn(root.choice("--no-look")))
            args.push("--look", root.lookSel.join(","));

        Updates.installHere(args);
    }

    // reload puts the new binds live; the shell starts through its launcher, as at login
    function leave(start) {
        if (start && root.elsewhere !== "") {
            logOut();
            return ;
        }
        if (start) {
            if (!root.hyprKept)
                Quickshell.execDetached(["hyprctl", "reload"]);

            Updates.restartNow(root.home + "/.config/quickshell");
        }
        Qt.quit();
    }

    // the desktop's own logout asks about unsaved work; the window stays if it is cancelled.
    // loginctl, for the rest, just ends the session
    function logOut() {
        Quickshell.execDetached(["sh", "-c", 'case "$1" in\n' + '*GNOME*) exec gnome-session-quit --logout ;;\n' + '*KDE*) exec gdbus call --session --dest org.kde.LogoutPrompt --object-path /LogoutPrompt --method org.kde.LogoutPrompt.promptLogout ;;\n' + '*XFCE*) exec xfce4-session-logout --logout ;;\n' + '*Cinnamon*) exec cinnamon-session-quit --logout ;;\n' + '*MATE*) exec mate-session-save --logout-dialog ;;\n' + '*) exec loginctl terminate-session "${XDG_SESSION_ID:-auto}" ;;\n' + 'esac', "sh", root.desktop]);
    }

    // the same tests install.sh makes, so the switches can say what will happen
    // the run outlives the window, but a question from the installer waits for it
    function windowClosed() {
        if (Updates.installing) {
            var body = "Open the installer again (./install.sh) to see it. If it asks something, it waits there for your answer.";
            console.log("Lucid is still installing. " + body);
            Quickshell.execDetached(["sh", "-c", "command -v notify-send >/dev/null && notify-send -a Lucid -i \"$1\" \"$2\" \"$3\"", "sh", Updates.iconPath, "Lucid is still installing", body]);
        }
        Qt.quit();
    }

    Process {
        running: true
        command: ["bash", Qt.resolvedUrl("install.sh").toString().replace("file://", ""), "--list"]

        stdout: StdioCollector {
            onStreamFinished: root.loadCatalog(this.text)
        }

    }

    Process {
        running: true
        command: ["sh", "-c", "test -d /usr/share/sddm/themes && echo sddm; dm=$(readlink /etc/systemd/system/display-manager.service); [ -n \"$dm\" ] || for u in /etc/systemd/system/multi-user.target.wants/ly@*.service /etc/systemd/system/graphical.target.wants/xdm.service; do [ -L \"$u\" ] && dm=${u%%@*} && break; done; dm=${dm##*/}; echo \"dm:${dm%.service}\"; h=$HOME/.config/hypr; if grep -qs 'qs ipc call' \"$h/modules/binds.lua\"; then echo lucid; elif [ -f \"$h/hyprland.lua\" ]; then echo lua; elif [ -f \"$h/hyprland.conf\" ]; then echo conf; fi"]

        stdout: StdioCollector {
            onStreamFinished: {
                var got = this.text.split("\n");
                root.dm = (got.find((l) => {
                    return l.startsWith("dm:");
                }) || "dm:").slice(3);
                root.sddmThere = got.indexOf("sddm") !== -1;
                root.hyprNow = ["lucid", "lua", "conf"].find((k) => {
                    return got.indexOf(k) !== -1;
                }) || "";
            }
        }

    }

    Binding {
        target: Theme
        property: "seed"
        value: root.seed
    }

    Binding {
        target: Theme
        property: "palettePath"
        value: Qt.resolvedUrl("support/installer/scheme-" + root.mode + ".json").toString().replace("file://", "")
        when: root.mode !== ""
    }

    FloatingWindow {
        id: win

        title: I18n.tr("Install Lucid")
        // as tall as the choices, and as wide as a 16:9 picture that tall, up to the screen
        implicitHeight: Math.min(welcome.implicitHeight + Theme.dp(64), (win.screen ? win.screen.height : 1080) - Theme.dp(80))
        implicitWidth: Math.min(side.width + Theme.dp(32) + Math.round((win.implicitHeight - Theme.dp(32) - tour.footHeight) * 16 / 9), (win.screen ? win.screen.width : 1920) - Theme.dp(80))
        // one size: Hyprland floats a window that cannot be resized
        minimumSize: Qt.size(win.implicitWidth, win.implicitHeight)
        maximumSize: Qt.size(win.implicitWidth, win.implicitHeight)
        color: Theme.alpha(Theme.bg, 1)
        onClosed: root.windowClosed()

        Tour {
            id: tour

            anchors.left: parent.left
            anchors.top: parent.top
            anchors.bottom: parent.bottom
            anchors.right: side.left
            anchors.margins: Theme.dp(16)
            live: root.page === "" && !root.running
        }

        Item {
            id: side

            anchors.right: parent.right
            anchors.top: parent.top
            anchors.bottom: parent.bottom
            width: Theme.dp(460)
            focus: true
            Keys.onEscapePressed: {
                if (root.page !== "")
                    root.page = "";
                else if (root.running)
                    card.dismiss();
                else
                    Qt.quit();
            }

            // a taste of the shell: the whole window goes light or dark
            IconButton {
                anchors.top: parent.top
                anchors.right: parent.right
                anchors.margins: Theme.dp(28)
                z: 0
                enabled: !root.running
                icon: Theme.isLight ? "dark_mode" : "light_mode"
                tooltip: Theme.isLight ? I18n.tr("Dark mode") : I18n.tr("Light mode")
                onClicked: root.mode = Theme.isLight ? "dark" : "light"
            }

            // the choices, until Install. scrolls when the screen is too short for them
            Flickable {
                id: welcomeScroll

                anchors.left: parent.left
                anchors.right: parent.right
                anchors.top: parent.top
                anchors.bottom: parent.bottom
                anchors.margins: Theme.dp(32)
                contentHeight: welcome.implicitHeight
                clip: true
                boundsBehavior: Flickable.StopAtBounds
                opacity: root.running || root.page !== "" ? 0 : 1
                visible: opacity > 0
                enabled: !root.running && root.page === ""

                Behavior on opacity {
                    NumberAnimation {
                        duration: Theme.durShort
                    }

                }

                Column {
                    id: welcome

                    width: welcomeScroll.width

                    Row {
                        spacing: Theme.dp(14)

                        Image {
                            anchors.verticalCenter: parent.verticalCenter
                            width: Theme.dp(44)
                            height: Theme.dp(44)
                            source: Qt.resolvedUrl("assets/logo-mark.svg")
                            sourceSize: Qt.size(width * 2, height * 2)
                        }

                        Text {
                            anchors.verticalCenter: parent.verticalCenter
                            text: I18n.tr("Welcome to Lucid")
                            color: Theme.text
                            font.family: Theme.fontFamily
                            font.pixelSize: Theme.fontHeadlineLg
                            font.variableAxes: Theme.axes(Theme.fontHeadlineLg, 560, 0)
                            font.weight: Font.DemiBold
                        }

                    }

                    // one spacer per gap: the column itself adds no spacing
                    Item {
                        width: 1
                        height: Theme.dp(10)
                    }

                    Text {
                        width: parent.width
                        text: I18n.tr("%1Pick what comes with it. The installer asks before anything big, and all of it can be changed later in Settings.", (Updates.current !== "" ? "v" + Updates.current + " · " : ""))
                        color: Theme.subtext
                        font.family: Theme.fontFamily
                        font.pixelSize: Theme.fontBodyMd
                        font.variableAxes: Theme.axes(Theme.fontBodyMd, 420, 0)
                        lineHeight: 1.35
                        wrapMode: Text.WordWrap
                    }

                    Item {
                        width: 1
                        height: Theme.dp(18)
                    }

                    // the rows keep their 6 dp gap here, so the spacers above and
                    // below are the only source of the gaps around them
                    Column {
                        width: parent.width
                        spacing: Theme.dp(6)

                        Repeater {
                            model: root.choices

                            Rectangle {
                                id: row

                                required property var modelData
                                required property int index
                                readonly property bool locked: root.locked(modelData)

                                width: parent.width
                                height: Theme.dp(54)
                                radius: {
                                    if (index === 0 || index === root.choices.length - 1)
                                        return Theme.rad(20);

                                    return Theme.rad(6);
                                }
                                color: rowArea.containsMouse && !row.locked ? Theme.bgHigh : Theme.bgTile
                                border.width: row.activeFocus ? 2 : 0
                                border.color: Theme.accent
                                activeFocusOnTab: !row.locked
                                Keys.onSpacePressed: root.toggle(row.modelData.flag)

                                MouseArea {
                                    id: rowArea

                                    anchors.fill: parent
                                    hoverEnabled: true
                                    cursorShape: row.locked ? Qt.ArrowCursor : Qt.PointingHandCursor
                                    onClicked: {
                                        if (!row.locked)
                                            root.toggle(row.modelData.flag);

                                    }
                                }

                                Icon {
                                    id: rowIcon

                                    anchors.left: parent.left
                                    anchors.leftMargin: Theme.dp(18)
                                    anchors.verticalCenter: parent.verticalCenter
                                    name: row.modelData.icon
                                    size: Theme.dp(20)
                                    color: root.isOn(row.modelData) ? Theme.accent : Theme.subtextDim
                                }

                                Column {
                                    anchors.left: rowIcon.right
                                    anchors.leftMargin: Theme.dp(14)
                                    anchors.right: sw.left
                                    anchors.rightMargin: Theme.dp(12)
                                    anchors.verticalCenter: parent.verticalCenter
                                    spacing: Theme.dp(2)

                                    Text {
                                        width: parent.width
                                        text: row.modelData.label
                                        color: Theme.text
                                        font.family: Theme.fontFamily
                                        font.pixelSize: Theme.fontBodyLg
                                        font.variableAxes: Theme.axes(Theme.fontBodyLg, 480, 0)
                                        elide: Text.ElideRight
                                    }

                                    Text {
                                        width: parent.width
                                        text: !row.locked ? root.subOf(row.modelData) : row.modelData.needsText
                                        color: Theme.subtextDim
                                        font.family: Theme.fontFamily
                                        font.pixelSize: Theme.fontBodySm
                                        font.variableAxes: Theme.axes(Theme.fontBodySm, 420, 0)
                                        elide: Text.ElideRight
                                    }

                                }

                                Switch {
                                    id: sw

                                    anchors.right: parent.right
                                    anchors.rightMargin: Theme.dp(16)
                                    anchors.verticalCenter: parent.verticalCenter
                                    checked: root.isOn(row.modelData)
                                    disabled: row.locked
                                    onToggled: root.toggle(row.modelData.flag)
                                }

                            }

                        }

                    }

                    Item {
                        width: 1
                        height: Theme.dp(6)
                    }

                    Row {
                        width: parent.width
                        spacing: Theme.dp(8)

                        M3Button {
                            text: root.appSel.length > 0 ? "Apps · " + root.appSel.length : "Choose apps"
                            variant: "tonal"
                            iconPath: "dock"
                            onClicked: root.page = "app"
                        }

                        M3Button {
                            text: root.lookSel.length > 0 ? "Look · " + root.lookSel.length : "Choose your look"
                            variant: "tonal"
                            iconPath: "terminal"
                            onClicked: root.page = "look"
                        }

                    }

                    Item {
                        width: 1
                        height: Theme.dp(8)
                    }

                    Item {
                        width: parent.width
                        height: Theme.dp(64)

                        Row {
                            anchors.right: parent.right
                            anchors.bottom: parent.bottom
                            spacing: Theme.dp(8)

                            M3Button {
                                text: I18n.tr("Quit")
                                variant: "text"
                                onClicked: Qt.quit()
                            }

                            M3Button {
                                text: I18n.tr("Install")
                                variant: "filled"
                                iconPath: "download"
                                onClicked: root.install()
                            }

                        }

                    }

                }

            }

            // the app and look lists, the rows install.sh draws in its own
            // picker. what is ticked here rides along as --apps and --look, so
            // one list and one code path serve the window and the terminal
            Item {
                id: picker

                anchors.fill: parent
                anchors.topMargin: Theme.dp(26)
                anchors.bottomMargin: Theme.dp(26)
                anchors.leftMargin: Theme.dp(32)
                anchors.rightMargin: Theme.dp(32)
                opacity: root.page !== "" && !root.running ? 1 : 0
                visible: opacity > 0

                Behavior on opacity {
                    NumberAnimation {
                        duration: Theme.durShort
                    }

                }

                Text {
                    id: pickHead

                    text: root.page === "look" ? "The Lucid look" : "Apps"
                    color: Theme.text
                    font.family: Theme.fontFamily
                    font.pixelSize: Theme.fontHeadlineLg
                    font.variableAxes: Theme.axes(Theme.fontHeadlineLg, 560, 0)
                    font.weight: Font.DemiBold
                }

                Text {
                    id: pickNote

                    anchors.left: parent.left
                    anchors.right: parent.right
                    anchors.top: pickHead.bottom
                    anchors.topMargin: Theme.dp(4)
                    text: "Optional: tick nothing and none of it is installed. All of it can be changed later."
                    color: Theme.subtext
                    font.family: Theme.fontFamily
                    font.pixelSize: Theme.fontBodySm
                    font.variableAxes: Theme.axes(Theme.fontBodySm, 420, 0)
                    wrapMode: Text.WordWrap
                }

                Flickable {
                    id: pickList

                    anchors.left: parent.left
                    anchors.right: parent.right
                    anchors.top: pickNote.bottom
                    anchors.topMargin: Theme.dp(12)
                    anchors.bottom: pickFoot.top
                    anchors.bottomMargin: Theme.dp(10)
                    clip: true
                    contentHeight: pickCol.implicitHeight
                    boundsBehavior: Flickable.StopAtBounds

                    // a new list starts at its top, not where the other one was left
                    Connections {
                        target: root

                        function onPageChanged() {
                            pickList.contentY = 0;
                        }
                    }

                    ScrollBar.vertical: ScrollBar {
                        id: scrollBar

                        policy: ScrollBar.AsNeeded
                        width: Theme.dp(10)

                        contentItem: Rectangle {
                            implicitWidth: scrollBar.pressed ? Theme.dp(8) : Theme.dp(5)
                            radius: width / 2
                            color: scrollBar.pressed ? Theme.accent : (scrollBar.hovered ? Theme.alpha(Theme.text, 0.4) : Theme.alpha(Theme.text, 0.2))

                            Behavior on implicitWidth {
                                NumberAnimation {
                                    duration: Theme.durQuick
                                }

                            }

                        }

                        background: Rectangle {
                            color: "transparent"
                        }

                    }

                    Column {
                        id: pickCol

                        width: pickList.width
                        spacing: Theme.dp(4)

                        Repeater {
                            model: root.pageRows()

                            Rectangle {
                                id: pickRow

                                required property var modelData
                                readonly property bool head: modelData.kind === "head"

                                width: parent.width
                                height: pickRow.head ? Theme.dp(32) : Theme.dp(40)
                                radius: Theme.rad(8)
                                clip: true
                                color: !pickRow.head && pickArea.containsMouse ? Theme.bgHigh : (pickRow.head ? "transparent" : Theme.bgTile)
                                border.width: pickRow.activeFocus ? 2 : 0
                                border.color: Theme.accent
                                activeFocusOnTab: !pickRow.head && !root.pickLocked(pickRow.modelData)
                                Keys.onSpacePressed: root.pick(pickRow.modelData)

                                MouseArea {
                                    id: pickArea

                                    anchors.fill: parent
                                    enabled: !pickRow.head && !root.pickLocked(pickRow.modelData)
                                    hoverEnabled: true
                                    cursorShape: pickArea.enabled ? Qt.PointingHandCursor : Qt.ArrowCursor
                                    onClicked: root.pick(pickRow.modelData)
                                }

                                Text {
                                    anchors.left: parent.left
                                    anchors.leftMargin: Theme.dp(14)
                                    anchors.right: parent.right
                                    anchors.verticalCenter: parent.verticalCenter
                                    visible: pickRow.head
                                    text: pickRow.modelData.section
                                    color: Theme.subtext
                                    font.family: Theme.fontFamily
                                    font.pixelSize: Theme.fontBodySm
                                    font.variableAxes: Theme.axes(Theme.fontBodySm, 560, 0)
                                }

                                Text {
                                    anchors.left: pickCheck.right
                                    anchors.leftMargin: Theme.dp(10)
                                    anchors.right: pickChip.visible ? pickChip.left : parent.right
                                    anchors.rightMargin: pickChip.visible ? Theme.dp(8) : Theme.dp(24)
                                    anchors.verticalCenter: parent.verticalCenter
                                    visible: !pickRow.head
                                    text: pickRow.modelData.label
                                    color: Theme.text
                                    font.family: Theme.fontFamily
                                    font.pixelSize: Theme.fontBodyLg
                                    font.variableAxes: Theme.axes(Theme.fontBodyLg, 480, 0)
                                    elide: Text.ElideRight
                                    // the check dims itself; the text dims once here
                                    opacity: root.pickLocked(pickRow.modelData) ? Theme.disabledContent : 1
                                }

                                // a status, not a control. pinned to the row, clear of the bar
                                Chip {
                                    id: pickChip

                                    anchors.right: parent.right
                                    anchors.rightMargin: Theme.dp(24)
                                    anchors.verticalCenter: parent.verticalCenter
                                    visible: pickRow.modelData.installed === true
                                    kind: "assist"
                                    text: "Installed"
                                    disabled: true
                                }

                                CheckLine {
                                    id: pickCheck

                                    anchors.left: parent.left
                                    anchors.leftMargin: Theme.dp(14)
                                    anchors.verticalCenter: parent.verticalCenter
                                    visible: !pickRow.head
                                    checked: !pickRow.head && root.picked(pickRow.modelData)
                                    enabled: !pickRow.head && !root.pickLocked(pickRow.modelData)
                                    onToggled: root.pick(pickRow.modelData)
                                }

                            }

                        }

                    }

                }

                Row {
                    id: pickFoot

                    anchors.right: parent.right
                    anchors.bottom: parent.bottom
                    spacing: Theme.dp(8)

                    M3Button {
                        text: I18n.tr("Back")
                        variant: "filled"
                        onClicked: root.page = ""
                    }

                }

            }

            // from the password on: the updater's own card
            UpdateCard {
                id: card

                anchors.left: parent.left
                anchors.right: parent.right
                anchors.verticalCenter: parent.verticalCenter
                anchors.margins: Theme.dp(4)
                color: "transparent"
                shown: root.running
                elsewhere: root.elsewhere
                note: !root.hyprKept ? "" : root.hyprNow === "conf" ? "exec-once = " + root.launcher : I18n.tr("hl.on(\"hyprland.start\", function () hl.exec_cmd(\"%1\") end)", root.launcher)
                visible: opacity > 0.01
                onLeave: (start) => {
                    return root.leave(start);
                }
            }

        }

    }

    Behavior on seed {
        ColorAnimation {
            duration: 1200
            easing.type: Easing.InOutQuad
        }

    }

}
