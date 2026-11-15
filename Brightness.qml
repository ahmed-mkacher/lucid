pragma Singleton
import QtQuick
import Quickshell
import Quickshell.Io

// one brightness per display: the built-in panel through its backlight device,
// anything else over ddc/ci on the i2c bus its connector is wired to. the
// ddcutil display index shifts as monitors come and go, the bus does not
Singleton {
    id: root

    // the built-in panel, which there is only one of
    property bool internalKnown: false
    property string internalDevice: ""
    property int internalMax: 0
    // connector -> i2c bus, from one ddcutil look
    property bool busesKnown: false
    property var buses: ({})
    // name -> { internal, device, bus, max }. not a binding source: it only
    // says where to write, the sliders read levels and the panel's own file
    property var targets: ({})
    // name -> percent last known for a ddc/ci display
    property var levels: ({})
    // percent waiting on the wire, name -> value; the last one for a name wins
    property var queued: ({})
    property string writing: ""
    property int writingPct: -1
    property string reading: ""

    function isBuiltIn(name) {
        return /^(eDP|EDP|LVDS|DSI)/.test(String(name));
    }

    // Invalid display blocks are skipped: their connector is a panel nothing
    // answers on, so writing to it would only hang
    function parseBuses(text) {
        const out = {};
        for (const block of String(text).split(/\n\s*\n/)) {
            if (block.indexOf("Invalid display") !== -1)
                continue;

            const bus = /\/dev\/i2c-(\d+)/.exec(block);
            const conn = /card\d+-([A-Za-z0-9-]+)/.exec(block);
            if (!bus || !conn)
                continue;

            out[conn[1]] = parseInt(bus[1], 10);
        }
        return out;
    }

    // the target for a display, resolved the first time it is asked for. null
    // while the probes are out, so nothing moves on a guess
    function target(name) {
        const n = String(name || "");
        if (n === "" || !root.internalKnown || !root.busesKnown)
            return null;

        const kept = root.targets[n];
        if (kept !== undefined)
            return kept;

        let t = null;
        if (root.isBuiltIn(n)) {
            t = {
                "internal": true,
                "device": root.internalDevice,
                "bus": -1,
                "max": root.internalMax
            };
        } else {
            let bus = root.buses[n];
            if (bus === undefined)
                bus = -1;

            t = {
                "internal": false,
                "device": "",
                "bus": bus,
                "max": 100
            };
        }
        // ponytail: probed once, so a display plugged in after the shell started
        // waits for a reload; hook monitoradded if that ever bites
        root.targets[n] = t;
        if (!t.internal && t.bus >= 0)
            root.refresh(n);

        return t;
    }

    // with nothing answering on a display, its slider is a no-op rather than a
    // hand on another panel
    function available(name) {
        const t = root.target(name);
        if (t === null)
            return false;

        if (t.internal)
            return root.internalMax > 0;

        return t.bus >= 0;
    }

    readonly property int internalPercent: {
        const raw = parseInt(internalFile.text());
        if (isNaN(raw) || root.internalMax <= 0)
            return 0;

        return Math.round((raw / root.internalMax) * 100);
    }

    function percentOf(name) {
        const t = root.target(name);
        if (t === null)
            return 0;

        if (t.internal)
            return root.internalPercent;

        const v = root.levels[String(name)];
        if (v === undefined)
            return 0;

        return v;
    }

    // displays waiting on a read, oldest first
    property var reads: []

    function setLevel(name, percent) {
        if (!root.available(name))
            return ;

        const next = {};
        for (const k in root.queued) next[k] = root.queued[k]
        next[String(name)] = Math.max(0, Math.min(100, Math.round(percent)));
        root.queued = next;
        brightDebounce.restart();
    }

    // one ddcutil at a time, so a display asking while another is out queues up
    function refresh(name) {
        const list = root.reads.filter((n) => {
            return n !== name;
        });
        root.reads = list.concat([name]);
        root.pump();
    }

    function pump() {
        if (root.writing !== "" || root.reading !== "")
            return ;

        for (const n in root.queued) {
            root.writing = n;
            root.writingPct = root.queued[n];
            break;
        }
        if (root.writing !== "") {
            writer.running = true;
            return ;
        }
        if (root.reads.length === 0)
            return ;

        root.reading = root.reads[0];
        root.reads = root.reads.slice(1);
        reader.running = true;
    }

    function writeCommand() {
        const t = root.targets[root.writing];
        if (!t)
            return [];

        if (t.internal)
            return ["brightnessctl", "-d", t.device, "set", root.writingPct + "%"];

        if (t.bus < 0)
            return [];

        const abs = Math.round((root.writingPct / 100) * Math.max(1, t.max));
        return ["ddcutil", "--bus", String(t.bus), "setvcp", "10", String(abs)];
    }

    function readCommand() {
        const t = root.targets[root.reading];
        if (!t || t.bus < 0)
            return [];

        return ["ddcutil", "--bus", String(t.bus), "getvcp", "10", "--brief"];
    }

    function dropQueued(name) {
        const next = {};
        for (const k in root.queued) {
            if (k !== name)
                next[k] = root.queued[k];

        }
        root.queued = next;
    }

    // the write landed. a newer value for the same display still waits, so it
    // goes straight back on the wire instead of reading the old one back
    function writeDone() {
        const n = root.writing;
        const pct = root.writingPct;
        const waiting = root.queued[n] !== undefined && root.queued[n] !== pct;
        root.writing = "";
        root.writingPct = -1;
        if (n === "")
            return ;

        if (!waiting)
            root.dropQueued(n);

        const t = root.targets[n];
        if (t && !t.internal && t.bus >= 0 && pct >= 0) {
            // report what was asked before ddc/ci answers, so a drag does not
            // fall back to the level on the wire
            const next = {};
            for (const k in root.levels) next[k] = root.levels[k]
            next[n] = pct;
            root.levels = next;
            if (!waiting)
                root.refresh(n);

        }
        root.pump();
    }

    // VCP 10 C current max
    function readDone(text) {
        const n = root.reading;
        root.reading = "";
        const m = /VCP\s+10\s+\S+\s+(\d+)\s+(\d+)/.exec(String(text));
        if (n !== "" && m) {
            const cur = parseInt(m[1], 10);
            const max = parseInt(m[2], 10);
            const t = root.targets[n];
            if (t && max > 0) {
                t.max = max;
                const next = {};
                for (const k in root.levels) next[k] = root.levels[k]
                next[n] = Math.round((cur / max) * 100);
                root.levels = next;
            }
        }
        root.pump();
    }

    // the keystroke's own debounce: a drag lands as one write, not forty
    Timer {
        id: brightDebounce

        interval: 60
        onTriggered: root.pump()
    }

    Process {
        id: findInternal

        command: ["bash", "-c", "d=$(ls /sys/class/backlight 2>/dev/null | head -1); printf '%s\\n' \"$d\"; cat \"/sys/class/backlight/$d/max_brightness\" 2>/dev/null"]

        stdout: StdioCollector {
            onStreamFinished: {
                const lines = this.text.split("\n");
                root.internalDevice = (lines[0] || "").trim().replace(/[@/*=|]$/, "");
                const v = parseInt(lines[1]);
                root.internalMax = isNaN(v) ? 0 : v;
                root.internalKnown = true;
            }
        }

    }

    Process {
        id: findBuses

        command: ["ddcutil", "detect", "--brief"]

        stdout: StdioCollector {
            onStreamFinished: {
                root.buses = root.parseBuses(this.text);
                root.busesKnown = true;
            }
        }

    }

    Process {
        id: writer

        command: root.writeCommand()

        onExited: root.writeDone()
    }

    Process {
        id: reader

        command: root.readCommand()

        stdout: StdioCollector {
            onStreamFinished: root.readDone(this.text)
        }

    }

    // the built-in panel reports its level through sysfs
    FileView {
        id: internalFile

        path: root.internalDevice !== "" ? "/sys/class/backlight/" + root.internalDevice + "/brightness" : ""
        watchChanges: true
        onFileChanged: reload()
    }

    Component.onCompleted: {
        findInternal.running = true;
        findBuses.running = true;
    }

}
