pragma Singleton
pragma ComponentBehavior: Bound

import Quickshell
import Quickshell.Io
import QtQuick
import QtCore

/**
 * Read-only ActivityWatch REST client with client-side analytics.
 * Talks to local aw-server on 127.0.0.1:5600. Never manages the backend.
 *
 * Provides:
 *  - Live window/AFK status
 *  - Per-app stats with time ranges (today, 7d, 30d)
 *  - Hourly timeline (24 buckets)
 *  - Category grouping
 *  - Top titles
 *  - AFK-aware totals
 */
Singleton {
    id: root

    readonly property string baseUrl: "http://127.0.0.1:5600/api/0"
    readonly property int liveInterval: 5000
    readonly property int statsInterval: 60000
    readonly property int retryInterval: 10000
    readonly property int staleThreshold: 60000

    // ── Connection & buckets ────────────────────────────────────────────────
    property bool connected: false
    property string errorMessage: ""
    property string windowBucket: ""
    property string afkBucket: ""

    // ── Live state ──────────────────────────────────────────────────────────
    property string currentApp: ""
    property string currentTitle: ""
    property string lastUpdated: ""
    property bool isAfk: false

    // ── Analytics state ─────────────────────────────────────────────────────
    property string range: "today"  // "today" | "7d" | "30d"
    readonly property string rangeLabel: root.range === "7d" ? "Last 7 days"
                                       : root.range === "30d" ? "Last 30 days"
                                       : "Today"

    property var todayStats: ({})       // { app: seconds }
    property var titleStats: ({})       // { title: seconds }
    property var categoryStats: ({})    // { category: seconds }

    // Range-aware timeline: 24 hourly buckets for today, 7/30 daily buckets otherwise.
    property var timeline: []
    property var timelineLabels: []
    property int timelineMax: 1
    readonly property string timelineTitle: root.range === "today" ? "By hour · Today"
                                          : root.range === "7d" ? "By day · 7 days"
                                          : "By day · 30 days"

    property int todayTotal: 0
    property int afkTotal: 0
    property int comparisonTotal: 0
    readonly property string comparisonLabel: root.range === "7d" ? "vs previous 7 days"
                                            : root.range === "30d" ? "vs previous 30 days"
                                            : "vs yesterday"
    readonly property int activeTotal: Math.max(0, root.todayTotal - root.afkTotal)
    property real focusScore: 0       // 0-1, active share of tracked time
    property var rawEvents: []           // normalized events for drill-down/search/export
    property var heatmap: []             // 7x24 seconds by weekday/hour
    property real heatmapMax: 1          // peak cell, used for the color legend
    property string inputBucket: ""
    property int inputClicks: 0
    property int inputPresses: 0
    property string exportPath: ""
    property bool statsLoading: false

    // Categories — extensible rules. Add more apps to any category.
    property var categories: ({
        "Browser":  ["firefox", "chrome", "chromium", "brave", "webkit", "firefox-bin"],
        "Terminal": ["kitty", "alacritty", "gnome-terminal", "konsole", "wezterm", "foot", "xterm"],
        "Editor":   ["code", "nvim", "vim", "emacs", "gedit", "kate", "sublime_text"],
        "Files":    ["thunar", "nautilus", "dolphin", "pcmanfm", "ranger"],
        "Media":    ["mpv", "vlc", "spotify", "com.lollypop.cpp", "sidra", "cmus"],
        "Other":    []
    })

    readonly property var categoryColors: ({
        "Browser":  "#42a5f5",
        "Terminal": "#66bb6a",
        "Editor":   "#ab47bc",
        "Files":    "#ffa726",
        "Media":    "#ec407a",
        "Other":    "#78909c"
    })

    readonly property bool isStale: {
        if (!lastUpdated) return true;
        const ms = Date.parse(lastUpdated);
        return isNaN(ms) || (Date.now() - ms) > staleThreshold;
    }

    // ── Persistence, heatmap, drill-down, export ────────────────────────────
    readonly property string categoriesFile: StandardPaths.standardLocations(StandardPaths.StateLocation)[0]
                                             + "/quickshell-activitywatch-categories.json"

    Process {
        id: readCategoriesProc
        stdout: StdioCollector {
            onStreamFinished: {
                try {
                    const saved = JSON.parse(text);
                    if (!saved || typeof saved !== "object") return;
                    const rules = {};
                    for (const k of Object.keys(root.categories))
                        rules[k] = Array.isArray(saved[k]) ? saved[k] : root.categories[k];
                    root.categories = rules;
                } catch (e) { /* keep built-in defaults */ }
            }
        }
    }
    Process {
        id: writeCategoriesProc
        stdout: StdioCollector {
            onStreamFinished: { if (text.trim() === "ok") root.loadCategoryRules(); }
        }
    }
    Process {
        id: exportProc
        stdout: StdioCollector {
            onStreamFinished: { if (text.trim() === "ok") root.exportPath = root.pendingExportPath; }
        }
    }
    property string pendingExportPath: ""

    function loadCategoryRules() { readCategoriesProc.exec(["cat", root.categoriesFile]); }

    function saveCategoryRules(rules) {
        const clean = {};
        for (const k of Object.keys(rules))
            clean[k] = Array.isArray(rules[k]) ? rules[k].map(x => String(x).trim()).filter(x => x.length > 0) : [];
        root.categories = clean;
        writeCategoriesProc.exec(["python3", "-c",
            "import sys;open(sys.argv[1],'w').write(sys.argv[2]);print('ok')",
            root.categoriesFile, JSON.stringify(clean)]);
    }

    function buildHeatmap() {
        const grid = [];
        for (let d = 0; d < 7; d++) grid.push(new Array(24).fill(0));
        for (const e of root.rawEvents) {
            const t = Date.parse(e.timestamp);
            if (isNaN(t)) continue;
            const d = new Date(t);
            grid[d.getDay()][d.getHours()] += e.duration || 0;
        }
        let peak = 1;
        for (const row of grid) for (const v of row) if (v > peak) peak = v;
        root.heatmapMax = peak;
        root.heatmap = grid;
    }

    // Same bucketing rules as the main timeline, for an arbitrary event subset.
    function timelineFor(events) {
        const now = new Date();
        const days = root.range === "7d" ? 7 : root.range === "30d" ? 30 : 1;
        const start = new Date(root.startOfToday());
        start.setDate(start.getDate() - (days - 1));
        const daily = root.range !== "today";
        const buckets = new Array(daily ? days : 24).fill(0);
        for (const e of events || []) {
            const t = Date.parse(e.timestamp);
            if (isNaN(t)) continue;
            const d = new Date(t);
            let i = -1;
            if (daily) {
                d.setHours(0, 0, 0, 0);
                i = Math.floor((d.getTime() - start.getTime()) / 86400000);
            } else i = d.getHours();
            if (i >= 0 && i < buckets.length) buckets[i] += e.duration || 0;
        }
        const labels = [];
        if (daily) {
            const weekdays = ["Sun", "Mon", "Tue", "Wed", "Thu", "Fri", "Sat"];
            for (let i = 0; i < buckets.length; i++) {
                const d = new Date(start.getTime() + i * 86400000);
                labels.push(days === 7 ? weekdays[d.getDay()] : String(d.getDate()));
            }
        } else {
            for (let h = 0; h < 24; h++) labels.push(String(h).padStart(2, "0") + ":00");
        }
        let max = 1;
        for (const b of buckets) if (b > max) max = b;
        return { buckets: buckets, labels: labels, max: max };
    }

    function exportCsv() {
        const dir = StandardPaths.standardLocations(StandardPaths.DownloadLocation)[0];
        const path = dir + "/activitywatch-" + root.range + ".csv";
        let csv = "timestamp,app,title,category,duration\n";
        for (const e of root.rawEvents) {
            const esc = v => '"' + String(v || "").replace(/"/g, '""') + '"';
            csv += esc(e.timestamp) + "," + esc(e.app) + "," + esc(e.title) + "," +
                   esc(e.category) + "," + (e.duration || 0).toFixed(2) + "\n";
        }
        root.pendingExportPath = path;
        exportProc.exec(["python3", "-c",
            "import sys;open(sys.argv[1],'w').write(sys.argv[2]);print('ok')", path, csv]);
    }

    // ── Lifecycle ───────────────────────────────────────────────────────────
    Component.onCompleted: {
        root.loadCategoryRules();
        root.discoverBuckets();
        root.checkConnection();
    }

    onRangeChanged: root.fetchStats()

    // Active share of tracked time — meaningful for every range.
    function updateFocusScore() {
        root.focusScore = root.todayTotal > 0
            ? Math.max(0, Math.min(1, root.activeTotal / root.todayTotal))
            : 0;
    }

    // ── HTTP helper ─────────────────────────────────────────────────────────
    function request(method, path, body, callback) {
        const xhr = new XMLHttpRequest();
        xhr.open(method, root.baseUrl + path);
        if (body !== undefined && body !== null)
            xhr.setRequestHeader("Content-Type", "application/json");
        xhr.onreadystatechange = function () {
            if (xhr.readyState !== XMLHttpRequest.DONE) return;
            if (xhr.status >= 200 && xhr.status < 300)
                callback(null, xhr.responseText);
            else
                callback("HTTP " + xhr.status, null);
        };
        try {
            xhr.send(body !== undefined && body !== null ? JSON.stringify(body) : null);
        } catch (e) { callback(String(e), null); }
    }

    function parseJson(text) {
        try { return JSON.parse(text); } catch (e) { return null; }
    }

    function rfc3339(date) {
        return encodeURIComponent(date.toISOString().replace(/\.\d{3}Z$/, "Z"));
    }

    function startOfToday() {
        const d = new Date();
        d.setHours(0, 0, 0, 0);
        return d;
    }

    // ── Bucket discovery ────────────────────────────────────────────────────
    function discoverBuckets(done) {
        request("GET", "/buckets/", null, function (err, text) {
            if (!err) {
                const buckets = parseJson(text);
                if (buckets) {
                    for (const key of Object.keys(buckets)) {
                        if (key.startsWith("aw-watcher-window_") && !root.windowBucket)
                            root.windowBucket = key;
                        if (key.startsWith("aw-watcher-afk_") && !root.afkBucket)
                            root.afkBucket = key;
                        if (key.startsWith("aw-watcher-input_") && !root.inputBucket)
                            root.inputBucket = key;
                    }
                }
            }
            if (done) done();
        });
    }

    // ── Health check ────────────────────────────────────────────────────────
    function checkConnection() {
        request("GET", "/info", null, function (err, text) {
            if (err) {
                root.connected = false;
                root.errorMessage = err;
                retryTimer.start();
                return;
            }
            const info = parseJson(text);
            if (!info || !info.version) {
                root.connected = false;
                root.errorMessage = "Invalid server response";
                retryTimer.start();
                return;
            }
            const wasConnected = root.connected;
            root.connected = true;
            root.errorMessage = "";
            retryTimer.stop();
            // Buckets are discovered asynchronously; fetch only after they exist.
            root.discoverBuckets(function () {
                if (!wasConnected) {
                    root.fetchLive();
                    root.fetchStats();
                }
            });
        });
    }

    // ── Live data ───────────────────────────────────────────────────────────
    function fetchLive() {
        if (!root.connected) return;
        if (root.windowBucket) {
            request("GET", "/buckets/" + root.windowBucket + "/events?limit=1", null, function (err, text) {
                if (err) { root.checkConnection(); return; }
                const ev = parseJson(text);
                if (ev && ev.length) {
                    const d = ev[0].data || {};
                    root.currentApp = d.app || "";
                    root.currentTitle = d.title || "";
                    root.lastUpdated = ev[0].timestamp || "";
                }
            });
        }
        if (root.afkBucket) {
            request("GET", "/buckets/" + root.afkBucket + "/events?limit=1", null, function (err, text) {
                if (err) return;
                const ev = parseJson(text);
                if (ev && ev.length)
                    root.isAfk = (ev[0].data || {}).status === "afk";
            });
        }
    }

    // ── Categorization ──────────────────────────────────────────────────────
    function categorize(app) {
        for (const cat of Object.keys(root.categories)) {
            if (root.categories[cat].some(a => app.toLowerCase().includes(a.toLowerCase())))
                return cat;
        }
        return "Other";
    }

    // ── Analytics ───────────────────────────────────────────────────────────
    function fetchStats() {
        if (!root.connected || !root.windowBucket) return;
        root.statsLoading = true;

        const now = new Date();
        const start = new Date(root.startOfToday());
        if (root.range === "7d") start.setDate(start.getDate() - 6);
        if (root.range === "30d") start.setDate(start.getDate() - 29);

        const startParam = rfc3339(start);
        const endParam = rfc3339(now);

        request("GET", "/buckets/" + root.windowBucket +
                "/events?start=" + startParam + "&end=" + endParam + "&limit=50000",
            null, function (err, text) {
                if (err) { root.statsLoading = false; return; }
                const ev = parseJson(text);
                if (!ev || !Array.isArray(ev)) { root.statsLoading = false; return; }

                const apps = {};
                const titles = {};
                const cats = {};
                const raw = [];
                const daily = root.range === "7d" || root.range === "30d";
                const buckets = new Array(daily ? (root.range === "7d" ? 7 : 30) : 24).fill(0);
                let total = 0;

                for (const e of ev) {
                    const dur = e.duration || 0;
                    if (dur <= 0) continue;
                    const app = e.data && e.data.app ? e.data.app : "unknown";
                    const title = e.data && e.data.title ? e.data.title : "";

                    apps[app] = (apps[app] || 0) + dur;
                    if (title) titles[title] = (titles[title] || 0) + dur;

                    const cat = root.categorize(app);
                    cats[cat] = (cats[cat] || 0) + dur;
                    raw.push({ timestamp: e.timestamp || "", duration: dur, app: app, title: title, category: cat });

                    // Range-aware bucket: hour for today, day for 7d/30d.
                    const ts = Date.parse(e.timestamp);
                    if (!isNaN(ts)) {
                        const d = new Date(ts);
                        let idx = -1;
                        if (daily) {
                            d.setHours(0, 0, 0, 0);
                            idx = Math.floor((d.getTime() - start.getTime()) / 86400000);
                        } else {
                            idx = d.getHours();
                        }
                        if (idx >= 0 && idx < buckets.length) buckets[idx] += dur;
                    }
                    total += dur;
                }

                let labels;
                if (daily) {
                    const weekdays = ["Sun", "Mon", "Tue", "Wed", "Thu", "Fri", "Sat"];
                    labels = [];
                    for (let i = 0; i < buckets.length; i++) {
                        const d = new Date(start.getTime() + i * 86400000);
                        labels.push(root.range === "7d" ? weekdays[d.getDay()] : String(d.getDate()));
                    }
                } else {
                    labels = [];
                    for (let h = 0; h < 24; h++) labels.push(String(h).padStart(2, "0") + ":00");
                }
                let peak = 1;
                for (const b of buckets) if (b > peak) peak = b;

                root.todayStats = apps;
                root.titleStats = titles;
                root.categoryStats = cats;
                root.timeline = buckets;
                root.timelineLabels = labels;
                root.timelineMax = peak;
                root.rawEvents = raw;
                root.buildHeatmap();
                root.todayTotal = total;
                root.updateFocusScore();
                root.statsLoading = false;
            });

        // Input watcher metrics (clicks / key presses) for the same range.
        if (root.inputBucket) {
            request("GET", "/buckets/" + root.inputBucket +
                    "/events?start=" + startParam + "&end=" + endParam + "&limit=50000",
                null, function (err, text) {
                    if (err) return;
                    const ev = parseJson(text);
                    if (!ev || !Array.isArray(ev)) return;
                    let clicks = 0, presses = 0;
                    for (const e of ev) {
                        const d = e.data || {};
                        clicks += d.clicks || 0;
                        presses += d.presses || 0;
                    }
                    root.inputClicks = clicks;
                    root.inputPresses = presses;
                });
        }

        // Comparison against the equivalent previous period.
        const cmpStart = new Date(start);
        const spanDays = root.range === "7d" ? 7 : root.range === "30d" ? 30 : 1;
        cmpStart.setDate(cmpStart.getDate() - spanDays);
        const cmpEnd = new Date(start);
        request("GET", "/buckets/" + root.windowBucket +
                "/events?start=" + rfc3339(cmpStart) + "&end=" + rfc3339(cmpEnd) + "&limit=50000",
            null, function (err, text) {
                if (err) return;
                const ev = parseJson(text);
                if (!ev || !Array.isArray(ev)) return;
                let t = 0;
                for (const e of ev) t += e.duration || 0;
                root.comparisonTotal = t;
            });

        // AFK total
        if (root.afkBucket) {
            request("GET", "/buckets/" + root.afkBucket +
                    "/events?start=" + startParam + "&end=" + endParam + "&limit=50000",
                null, function (err, text) {
                    if (err) return;
                    const ev = parseJson(text);
                    if (!ev || !Array.isArray(ev)) return;
                    let t = 0;
                    for (const e of ev) {
                        if ((e.data || {}).status === "afk") t += e.duration || 0;
                    }
                    root.afkTotal = t;
                    root.updateFocusScore();
                });
        }
    }

    // ── Timers ──────────────────────────────────────────────────────────────
    Timer {
        interval: root.liveInterval
        running: root.connected
        repeat: true
        onTriggered: root.fetchLive()
    }
    Timer {
        interval: root.statsInterval
        running: root.connected
        repeat: true
        onTriggered: root.fetchStats()
    }
    Timer {
        id: retryTimer
        interval: root.retryInterval
        repeat: true
        onTriggered: root.checkConnection()
    }

    // ── Utilities ───────────────────────────────────────────────────────────
    function formatMinutes(seconds) {
        return Math.floor(seconds / 60) + "m";
    }
    function formatDuration(seconds) {
        const m = Math.floor(seconds / 60);
        const h = Math.floor(m / 60);
        return h > 0 ? h + "h " + (m % 60).toString().padStart(2, "0") + "m" : m + "m";
    }

    // Chart/heatmap axis helpers. Steps are chosen so the full range fits in
    // three intervals, giving readable labels like 20m, 40m, 60m or 1h, 2h, 3h.
    function durationStep(seconds) {
        const steps = [300, 600, 900, 1200, 1800, 2700, 3600, 7200, 10800, 21600, 43200, 86400];
        for (const s of steps) if (s * 3 >= Math.max(0, seconds)) return s;
        return 172800;
    }
    function axisDuration(seconds) {
        if (seconds <= 0) return "0";
        if (seconds >= 3600) {
            const h = seconds / 3600;
            return (Number.isInteger(h) ? h : h.toFixed(1)) + "h";
        }
        return Math.round(seconds / 60) + "m";
    }
    function setRange(r) {
        if (["today", "7d", "30d"].includes(r)) root.range = r;
    }
    function refresh() {
        root.checkConnection();
        root.fetchLive();
        root.fetchStats();
    }
}