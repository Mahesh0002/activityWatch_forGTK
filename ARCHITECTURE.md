# ActivityWatch → Native Quickshell Widget
## Detailed Architecture & Implementation Plan

**Version:** 1.0  
**Date:** 2026-11-25  
**Target environment:** Arch Linux · Hyprland (Wayland) · Quickshell `ii` panel family  
**Scope:** Replace the web-based ActivityWatch dashboard with a headless local backend and a native QML widget inside the existing desktop shell.

---

## Table of Contents

1. [Executive Summary](#1-executive-summary)
2. [Current State Analysis](#2-current-state-analysis)
3. [Problem Statement & Goals](#3-problem-statement--goals)
4. [Design Principles](#4-design-principles)
5. [High-Level Architecture](#5-high-level-architecture)
6. [Backend Subsystem](#6-backend-subsystem)
7. [Data Model & Storage](#7-data-model--storage)
8. [API Contract](#8-api-contract)
9. [Frontend Subsystem (Quickshell)](#9-frontend-subsystem-quickshell)
10. [Process Lifecycle & Startup Order](#10-process-lifecycle--startup-order)
11. [Network & Security Model](#11-network--security-model)
12. [Failure Modes & Resilience](#12-failure-modes--resilience)
13. [Implementation Phases](#13-implementation-phases)
14. [File-by-File Specification](#14-file-by-file-specification)
15. [Configuration Reference](#15-configuration-reference)
16. [Testing & Verification](#16-testing--verification)
17. [Operations & Maintenance](#17-operations--maintenance)
18. [Decision Log (ADRs)](#18-decision-log-adrs)
19. [OpenCode efficiency view](#19-opencode-efficiency-view)
20. [Future Extensions](#20-future-extensions)
20. [Appendix A: REST API Reference](#appendix-a-rest-api-reference)
21. [Appendix B: AWQL Cookbook](#appendix-b-awql-cookbook)

---

## 1. Executive Summary

### 1.1 What ActivityWatch Is

ActivityWatch is a privacy-focused, open-source time tracker. It consists of:

- **Watchers** — background processes that observe the active window, AFK/idle state, and input activity.
- **A server** — a local REST API that stores observations ("events") in a time-series SQLite database.
- **A UI** — conventionally a Qt window (`aw-qt`) that embeds an HTML/JS dashboard (`aw-webui`) and a system tray icon.

The bundle at `/home/mahesh/Downloads/activitywatch/` is a **PyInstaller-packaged distribution** of v0.14.3 containing both Python and Rust implementations of the server.

### 1.2 The Core Realization

The performance-critical backend is **already fast** — `aw-server-rust` is a 38 MB single binary, and `aw-awatcher` is a Wayland-native unified watcher. The sluggish, "not-native" feeling comes **entirely from the UI layer**:

| Problem | Root Cause |
|---------|-----------|
| Separate window to open | `aw-qt` runs an independent GUI process |
| Web-looking interface | HTML/CSS rendered in Qt WebEngine |
| Context switching | Data is not ambient — you must go look at it |
| Heavy resource usage | Python + WebEngine + tray manager (~100 MB+) |

### 1.3 The Proposed Solution

**Decouple backend from UI completely:**

1. Run the server and watchers as **headless systemd user services** — no GUI, no tray, no WebEngine.
2. Build a **QML singleton service** in Quickshell that reads data over `XMLHttpRequest` to `127.0.0.1:5600`.
3. Render a **compact native widget** in the existing Quickshell sidebar using the shell's own Material You theming.

### 1.4 Expected Outcome

| Metric | Before | After |
|--------|--------|-------|
| UI location | Separate window | Inside existing sidebar |
| UI technology | HTML/JS in WebEngine | Native QML |
| Memory footprint | ~100 MB+ | ~20–30 MB |
| Backend survives shell reload | No | Yes |
| Requires browser/web server | Optional but typical | Never |
| Autostart | Manual / desktop entry | systemd user services |

---

## 2. Current State Analysis

### 2.1 Filesystem Inventory

**Application bundle:** `/home/mahesh/Downloads/activitywatch/`

| Path | Type | Size | Role |
|------|------|------|------|
| `aw-qt` | ELF (PyInstaller) | 3.0 MB | GUI tray + service manager |
| `aw-server/aw-server` | ELF (PyInstaller) | 4.5 MB | Flask REST server (Python) |
| `aw-server-rust/aw-server-rust` | ELF (native Rust) | 38 MB | Fast REST server |
| `aw-server-rust/aw-sync` | ELF (native Rust) | 21 MB | Data sync/export tool |
| `aw-awatcher` | ELF (PyInstaller/Rust) | 14 MB | Unified Wayland watcher |
| `aw-watcher-window/` | dir | — | X11 active-window watcher (Python) |
| `aw-watcher-afk/` | dir | — | X11 AFK watcher (Python, evdev) |
| `aw-watcher-input/` | dir | — | Keyboard/mouse activity watcher (Python) |
| `aw-notify/` | dir | — | Notification integration |
| `aw-qt.desktop` | text | 320 B | Desktop entry (currently points to `aw-qt`) |

**Configuration:** `~/.config/activitywatch/` — two empty subdirectories (`aw-qt/`, `aw-server/`), no active config files.

**Data:** `~/.local/share/activitywatch/aw-server/peewee-sqlite.v2.db` — 28 KB SQLite database with existing buckets.

### 2.2 Observed Runtime Behavior

From test runs on 2026-11-25:

```
aw-qt --no-gui --verbose
  → Detected Wayland session
  → Substituted aw-watcher-window + aw-watcher-afk with aw-awatcher
  → Started aw-server (Python) on port 5600
  → Started aw-awatcher
  → aw-notify not enabled (skipped)
```

The server responded correctly:

```json
GET /api/0/info
{
  "hostname": "archlinux",
  "version": "v0.14.3",
  "testing": false,
  "device_id": "54c93f1b-2282-4ecb-a1b6-dbedbe9e0f02",
  "profile": "default"
}
```

Two buckets existed with live events:

- `aw-watcher-window_archlinux` — type `currentwindow`, events with `{app, title}`
- `aw-watcher-afk_archlinux` — type `afkstatus`, events with `{status}`

### 2.3 Quickshell Environment

**Location:** `~/.config/quickshell/ii/`

Key structural facts:

- `shell.qml` — root `ShellRoot`, imports `services`, `modules/common`, `panelFamilies`
- **Services** are `pragma Singleton` QML files auto-discovered from `services/` (no `qmldir` needed).
- **HTTP pattern already exists in the codebase:** `services/Booru.qml` uses `XMLHttpRequest` successfully (lines 372–405). This proves we need **no new dependencies**.
- **Panel family:** `ii` (IllogicalImpulse) is active via `Config.options.panelFamily`.
- **Sidebar right:** `modules/ii/sidebarRight/` contains `pomodoro/`, `todo/`, `calendar/`, etc. — our widget's natural home.
- **Startup:** Quickshell is launched via Hyprland `exec-once` (see `~/.config/hypr/configs/Startup_Apps.conf`), separate from any ActivityWatch process.

### 2.4 Current Data Sample

Recent window events (from live API):

```json
[
  {"app": "kitty", "title": "cd ~/Downloads/activitywatch"},
  {"app": "firefox", "title": "Linux Digital Wellbeing Tools — Mozilla Firefox"},
  {"app": "thunar", "title": "activitywatch - Thunar"}
]
```

AFK events:

```json
[
  {"status": "not-afk"}
]
```

---

## 3. Problem Statement & Goals

### 3.1 Problem

The current ActivityWatch setup requires a **separate GUI application** with an embedded web dashboard. This breaks the user's workflow, looks visually inconsistent with the Hyprland/Quickshell desktop, and consumes unnecessary resources.

### 3.2 Goals

| ID | Goal | Measurable Success |
|----|------|-------------------|
| G1 | Backend runs headlessly | No `aw-qt` process; no GUI window |
| G2 | Tracking survives UI restarts | Kill Quickshell → data keeps flowing |
| G3 | Native look | Widget uses `Appearance`/`StyledText` from shell theme |
| G4 | Zero new dependencies | Only existing binaries + QML + XHR |
| G5 | Local only | No external network, no cloud, no browser |
| G6 | Resilient | Server down → widget shows offline, no crash |
| G7 | Maintainable | Clear separation: backend services / UI service / UI widget |

### 3.3 Non-Goals

- Rewriting watchers or server in a new language
- Adding cloud sync or remote access
- Replacing the existing pomodoro/stopwatch (they coexist)
- Modifying ActivityWatch source code

---

## 4. Design Principles

1. **Separation of concerns** — Backend collects/stores. Frontend displays. Neither manages the other.
2. **Loose coupling via HTTP** — The API is the contract. Any UI can be swapped in later.
3. **Systemd as supervisor** — Proven auto-restart, logging, and dependency ordering. No custom daemons.
4. **Graceful degradation** — Every network call has a failure path. Offline ≠ crash.
5. **Ambient information** — Data should be glanceable, not requiring navigation.
6. **Use what exists** — `XMLHttpRequest`, QML singletons, and Material You widgets are already proven in this shell.
7. **Loopback only** — Server binds to `127.0.0.1`, never exposed to LAN.
8. **Ambient visuals over raw numbers** — Ring progress, category mix, and proportional bars make patterns glanceable without adding text.

### 4.1 Derived metrics

- `activeTotal = todayTotal - afkTotal` — time actually spent at the computer.
- `focusScore = activeTotal / todayTotal` — active share of tracked time (0–1), shown as a ring around the bar icon. Works for all ranges.
- `timeline` is range-aware: **24 hourly buckets** for Today, **7 daily buckets** for 7d, **30 daily buckets** for 30d. `timelineLabels`, `timelineMax`, and `timelineTitle` keep axes and tooltips consistent.
- Comparisons use the **equivalent previous period** (yesterday / previous 7 days / previous 30 days), not always yesterday.
- Every panel title includes `rangeLabel`, so the selected range is never ambiguous.
- Category donut in the full report visualizes the distribution of `categoryStats`; proportional bars show category/app share.

---

## 5. High-Level Architecture

### 5.1 Component Diagram

```
╔═══════════════════════════════════════════════════════════════════╗
║                     SYSTEMD USER SESSION                          ║
║                                                                   ║
║  ┌────────────────────┐                                           ║
║  │   graphical-session.target                                     ║
║  └─────────┬──────────┘                                           ║
║            │                                                      ║
║  ┌─────────▼──────────┐   ┌────────────────────┐                 ║
║  │ aw-server-rust     │◀──│ aw-awatcher        │                 ║
║  │ .service           │   │ .service           │                 ║
║  │                    │   │                    │                 ║
║  │ • REST API :5600   │   │ • Wayland toplevel │                 ║
║  │ • SQLite store     │   │ • AFK/idle state   │                 ║
║  │ • AWQL engine      │   │ • Heartbeat ~5s    │                 ║
║  └─────────┬──────────┘   └─────────┬──────────┘                 ║
║            │                        │                            ║
║  ┌─────────▼──────────┐             │                            ║
║  │ aw-watcher-input   │─────────────┘                            ║
║  │ .service (opt.)    │   HTTP POST heartbeats                   ║
║  └────────────────────┘                                           ║
╚═══════════════════════╪═══════════════════════════════════════════╝
                        │ 127.0.0.1:5600 (loopback HTTP)
                        │ XMLHttpRequest
╔═══════════════════════▼═══════════════════════════════════════════╗
║                     QUICKSHELL PROCESS                            ║
║                                                                   ║
║  ┌───────────────────────────────────────────────────────────┐   ║
║  │ ActivityWatch.qml  (pragma Singleton)                     │   ║
║  │  • connected: bool                                        │   ║
║  │  • currentApp / currentTitle / isAfk                      │   ║
║  │  • todayStats: object                                     │   ║
║  │  • Timer(5s): fetch live events                           │   ║
║  │  • Timer(5min): fetch aggregated stats                    │   ║
║  └─────────────────────────┬─────────────────────────────────┘   ║
║                            │ property bindings                   ║
║  ┌─────────────────────────▼─────────────────────────────────┐   ║
║  │ ActivityWatchWidget.qml                                   │   ║
║  │  • Loaded in sidebarRight                                 │   ║
║  │  • Renders status dot, current app, AFK, time breakdown   │   ║
║  └───────────────────────────────────────────────────────────┘   ║
╚═══════════════════════════════════════════════════════════════════╝
```

### 5.2 Deployment Boundaries

| Boundary | Technology | Failure isolation |
|----------|-----------|-------------------|
| Backend ↔ OS | systemd | Service restarts independently |
| Watcher ↔ Server | HTTP loopback | Watcher buffers/retries on server restart |
| Server ↔ Storage | SQLite file | DB survives all process restarts |
| Server ↔ UI | HTTP loopback | UI degrades to "offline", retries |
| UI service ↔ UI widget | QML property bindings | Compile-time safe, no runtime protocol |

---

## 6. Backend Subsystem

### 6.1 Server Selection: Rust vs Python

| Criterion | Python `aw-server` | Rust `aw-server-rust` |
|-----------|-------------------|----------------------|
| Binary | 4.5 MB + 15 MB libpython | 38 MB single ELF |
| Cold start | ~1.0 s | ~50 ms |
| Steady-state RSS | ~70–90 MB | ~15–25 MB |
| DB format | Peewee SQLite v2 | Same (compatible by design) |
| API compatibility | Reference implementation | Drop-in compatible |
| Currently active | ✅ Yes (auto-started by aw-qt) | ❌ Bundled but unused |
| Maintenance | Legacy | Upstream's future |

**Decision:** Prefer Rust. Validate DB compatibility in Phase 0. Fall back to Python if any incompatibility is found — no data loss either way.

### 6.2 Watcher Selection

On Wayland, `aw-qt` already substitutes `aw-watcher-window` + `aw-watcher-afk` with `aw-awatcher`. We replicate this directly:

- Use **`aw-awatcher`** as the primary (and initially only) watcher.
- It provides both `currentwindow` and `afkstatus` buckets.
- `aw-watcher-input` is optional (adds keyboard/mouse metrics) — deferred by default.

Rationale: On Hyprland, X11-based watchers cannot see all Wayland windows correctly. `aw-awatcher` uses Wayland protocols (`ext_foreign_toplevel_list_v1`, idle protocol).

### 6.3 Systemd Unit Design

Three units, ordered by dependencies:

```
graphical-session.target
        │
        ▼
aw-server-rust.service   (binds 127.0.0.1:5600)
        │
        ▼
aw-awatcher.service      (needs Wayland + server)
        │
        ▼
aw-watcher-input.service (optional, needs server)
```

**Unit file conventions:**

- `Type=simple` for server (or `Type=notify` if Rust binary supports sd_notify).
- `Restart=on-failure` with `RestartSec=5`.
- `After=graphical-session.target` for watchers (need `WAYLAND_DISPLAY`).
- `Environment` imported from Hyprland's `systemctl --user import-environment` line already present in `Startup_Apps.conf`.
- No `[Install]` `WantedBy=multi-user.target` — use `default.target` (user session).

### 6.4 Why Not `aw-qt`?

`aw-qt` is a **service manager + GUI**. Removing it:

- Eliminates the WebEngine process (~50 MB)
- Eliminates the tray icon we don't need (widget replaces it)
- Removes a layer of indirection (aw-qt spawns watchers → we spawn them directly)
- Makes systemd the single source of truth for process lifecycle

`aw-qt` remains in the bundle as a fallback for troubleshooting (e.g. `./aw-qt --no-gui -v`).

---

## 7. Data Model & Storage

### 7.1 Storage Location

```
~/.local/share/activitywatch/
└── aw-server/
    ├── device_id                      (UUID)
    └── peewee-sqlite.v2.db            (28 KB, shared by both servers)
```

Both Python and Rust servers use the same schema. The Rust server reads/writes this file directly.

### 7.2 Bucket Schema

A "bucket" is a named event stream:

```json
{
  "id": "aw-watcher-window_archlinux",
  "created": "2026-11-24T10:49:29.061351+00:00",
  "name": null,
  "type": "currentwindow",
  "client": "awatcher",
  "hostname": "archlinux",
  "data": {},
  "last_updated": "2026-11-25T12:59:58.329000+00:00"
}
```

### 7.3 Event Schema

Each event is a point-in-time observation with a duration:

```json
{
  "id": 22,
  "timestamp": "2026-11-24T11:31:03.778000+00:00",
  "duration": 25.287,
  "data": {
    "app": "firefox",
    "title": "Linux Digital Wellbeing Tools — Mozilla Firefox"
  }
}
```

**Key semantics:**
- `duration` is seconds until the *next* event replaced it.
- Consecutive events with the same `data` are merged by the server's heartbeat logic.
- An event with `duration: 0` is the latest, still-active observation.

### 7.4 Heartbeat Mechanism

Watchers send heartbeats rather than discrete events:

```
POST /api/0/buckets/{bucket}/heartbeat?pulsetime=30
Body: {"data": {"app": "kitty", "title": "..."}}
```

Server logic:
- If last event has same `data` and `timestamp + duration` overlaps → extend duration.
- Otherwise → insert new event.

This keeps the DB compact: hours of continuous work in one app = one event.

### 7.5 AFK Data

```json
{"data": {"status": "not-afk"}}
```

Possible values: `"afk"`, `"not-afk"`. Used to subtract idle time from productivity stats.

---

## 8. API Contract

### 8.1 Endpoints Used by the Widget

| Method | Endpoint | Purpose | Frequency |
|--------|----------|---------|-----------|
| GET | `/api/0/info` | Health check / connection state | On load + on retry |
| GET | `/api/0/buckets/{id}/events?limit=1` | Latest window event | 5 s |
| GET | `/api/0/buckets/{id}/events?limit=1` | Latest AFK event | 5 s |
| POST | `/api/0/query/` | Aggregated statistics | 5 min |

### 8.2 Query Request Format

```json
{
  "timeperiods": ["2026-11-25"],
  "query": [
    "RETURN = query_bucket(\"aw-watcher-window_archlinux\");"
  ]
}
```

`timeperiods` accepts date strings (`YYYY-MM-DD`), datetime ranges (`start/end`), or relative tokens (`today`, `yesterday`, `lastweek`).

### 8.3 Query Response Format

```json
[
  [
    {"data": {"app": "kitty"}, "duration": 3600.5, "timestamp": "..."},
    {"data": {"app": "firefox"}, "duration": 7200.0, "timestamp": "..."}
  ]
]
```

Outer array = one element per timeperiod. Inner array = events/aggregates.

### 8.4 Bucket ID Derivation

Bucket IDs include hostname: `aw-watcher-window_<hostname>`.

In our case: `aw-watcher-window_archlinux` and `aw-watcher-afk_archlinux`.

The QML service must construct these dynamically or read them from `GET /api/0/buckets/` on startup. **Preferred:** fetch bucket list once, find keys starting with `aw-watcher-window_` and `aw-watcher-afk_` — resilient to hostname changes.

---

## 9. Frontend Subsystem (Quickshell)

> **Final placement:** The widget lives in the **left vertical bar** (`VerticalBarContent.qml`),
> NOT in the right sidebar. It follows the `VerticalClockWidget.qml` reference pattern:
> compact digits in the bar + a rich `StyledPopup` on hover. This is a true Wayland
> layer-shell widget — no browser, no WebEngine, no web UI of any kind.

### 9.1 Service Layer: `ActivityWatch.qml`

**Pattern:** `pragma Singleton`, matching `Weather.qml`, `TimerService.qml`, `ResourceUsage.qml`.

**State (exposed properties):**

```qml
property bool connected: false
property string currentApp: ""
property string currentTitle: ""
property bool isAfk: false
property string lastUpdated: ""
property var todayStats: ({})      // { "kitty": 3600, "firefox": 7200, ... }
property var buckets: ({})         // { window: "...", afk: "..." }
property string errorMessage: ""
```

**Behavior:**

1. `Component.onCompleted` → `discoverBuckets()` + `checkConnection()`.
2. Live timer (5 s):
   - Fetch latest window event → update `currentApp`, `currentTitle`, `lastUpdated`.
   - Fetch latest AFK event → update `isAfk`.
   - On any HTTP error → set `connected = false`, keep last-known values.
3. Stats timer (5 min):
   - POST AWQL query grouping by `app`.
   - Store result in `todayStats`.
4. Retry timer (10 s, active only when `connected === false`):
   - Re-attempt `GET /api/0/info`.
   - On success → `connected = true`, immediately refresh live data.

**HTTP helper (using proven XHR pattern from Booru.qml):**

```qml
function request(method, path, body, callback) {
    const xhr = new XMLHttpRequest();
    xhr.open(method, baseUrl + path);
    if (body) xhr.setRequestHeader("Content-Type", "application/json");
    xhr.onreadystatechange = function() {
        if (xhr.readyState !== XMLHttpRequest.DONE) return;
        if (xhr.status >= 200 && xhr.status < 300) {
            callback(null, xhr.responseText);
        } else {
            callback("HTTP " + xhr.status, null);
        }
    };
    xhr.send(body ? JSON.stringify(body) : null);
}
```

### 9.2 Widget Layer: `ActivityWatchIndicator.qml` + `ActivityWatchPopup.qml`

**Location:** `modules/ii/bar/` (alongside `VerticalClockWidget.qml`, `Resources.qml`)

**Reference:** `VerticalClockWidget.qml` — compact vertical display + `StyledPopup` on hover.

**In-bar display (vertical, stacked like the clock):**

```
┌──────────────┐
│   📊 icon    │  ← status-aware icon (query_stats / bedtime)
│   00         │  ← hours
│   11         │  ← minutes
│   Today      │  ← label (or AFK / Offline)
└──────────────┘
```

**On-hover popup (separate Wayland layer window):**

```
┌──────────────────────────────────┐
│ 📊 ActivityWatch                 │  header
│ 🔗 Status: Tracking              │
│ 📱 Current: kitty                │
│    OC | Quickshell ii time monitor│
│ 🕐 Today: 11m                    │
│ 📊 Breakdown:                    │
│    firefox — 5m                  │
│    kitty — 4m                    │
│    ...                           │
└──────────────────────────────────┘
```

**Registration:** In `VerticalBarContent.qml`, inside the first `Bar.BarGroup`:

```qml
Bar.ActivityWatchIndicator {
    Layout.fillWidth: true
    Layout.fillHeight: false
}
```

**Theming rules (follows shell conventions):**

- Uses `StyledPopup`, `StyledPopupHeaderRow`, `StyledPopupValueRow` — same as clock popup
- Uses `Appearance.colors.*` and `Appearance.font.pixelSize.*` tokens
- `Bar.ActivityWatchPopup` uses `hoverTarget: mouseArea` — popup opens on hover, auto-positions
- Extensible: new sections (charts, goals, categories) are added as rows in the popup column

### 9.3 Registration

**In `services/qmldir` equivalent:** None needed — Quickshell auto-discovers `services/*.qml` as `qs.services.<Name>`.

**In sidebar:** The correct integration point is **`BottomWidgetGroup.qml`** (the tabbed container with Calendar / To Do / Timer), not `SidebarRightContent.qml`.

Two edits:

```qml
// 1. Add import at top:
import qs.modules.ii.sidebarRight.activitywatch

// 2. Add entry to the `tabs` array (after Timer):
{
    "type": "activity",
    "name": Translation.tr("Activity"),
    "icon": "monitoring",
    "widget": "activitywatch/ActivityWatchWidget.qml"
}
```

The tab is loaded via a `Loader` using the relative `widget` path, and its index is persisted in `Persistent.states.sidebar.bottomGroup.tab` — no changes to `Persistent.qml` required.

### 9.4 Independence Guarantee

The widget **never** starts, stops, or manages the backend. It only reads HTTP. This means:

- `killall quickshell` → backend keeps tracking
- `systemctl --user restart aw-server-rust` → widget reconnects automatically
- Switching panel families → no data loss

---

## 10. Process Lifecycle & Startup Order

### 10.1 Boot Timeline

```
T+0s   Hyprland starts
T+0s   exec-once: dbus-update-activation-environment --systemd ...
T+0s   exec-once: systemctl --user import-environment WAYLAND_DISPLAY XDG_CURRENT_DESKTOP
T+0s   graphical-session.target reached
T+0.1s aw-server-rust.service starts → binds 127.0.0.1:5600
T+0.2s aw-awatcher.service starts → begins heartbeats
T+0.3s Quickshell starts (existing exec-once)
T+0.4s ActivityWatch.qml singleton loads → discovers buckets → starts timers
T+0.5s Widget renders with last-known data from DB
```

### 10.2 Restart Matrix

| Event | Backend affected? | Widget behavior |
|-------|-------------------|-----------------|
| Quickshell reload (`qs -c ii` restart) | ❌ No | Fresh singleton, reconnects in <1s |
| `aw-awatcher` crash | Watchers stop | Widget shows stale timestamp; systemd restarts watcher |
| `aw-server-rust` crash | Data in DB safe | Widget shows "Offline"; systemd restarts; reconnect |
| Logout/reboot | All stop | systemd user services restart at next login |
| Panel family switch | ❌ No | Widget unloaded; backend unaffected |

---

## 11. Network & Security Model

### 11.1 Binding

Server must bind to **loopback only**:

```bash
aw-server-rust --host 127.0.0.1 --port 5600
```

This ensures:
- No LAN access to your activity data
- No firewall rules needed
- No authentication required (local-only is sufficient for a single-user desktop)

### 11.2 Threat Model

| Threat | Mitigation |
|--------|-----------|
| LAN eavesdropping | Loopback binding — traffic never leaves kernel |
| Malicious local process | Same-user trust model; acceptable for personal desktop |
| Data exfiltration | No sync software enabled; DB stays on disk |
| Browser cross-origin requests | CORS defaults deny external origins |

### 11.3 Data Sovereignty

- All data stays in `~/.local/share/activitywatch/`.
- No account, no cloud, no telemetry.
- `aw-sync` tool exists but will **not** be used.

---

## 12. Failure Modes & Resilience

### 12.1 Failure Catalog

| ID | Failure | Detection | Response | User-visible |
|----|---------|-----------|----------|--------------|
| F1 | Server not running | HTTP error on `/info` | `connected=false`, retry every 10s | "○ Offline" |
| F2 | Watcher dead, server alive | `last_updated` timestamp ages >60s | Show warning icon | "⚠ Stale data" |
| F3 | DB locked/corrupt | Server logs error, API 500 | Server restarts via systemd | Temporary offline |
| F4 | Port 5600 conflict | Server exits with error | systemd restart loop (5s backoff) | Offline until resolved |
| F5 | Hostname changed | Bucket IDs differ | Re-discover buckets on reconnect | Brief empty state |
| F6 | Malformed API response | JSON.parse throws | Catch, keep last-known values | Silent degrade |

### 12.2 Retry Strategy

```
On load:       checkConnection() → immediate
On failure:    retryTimer starts (10s interval)
On success:    retryTimer stops, liveTimer starts (5s)
On 3 failures: errorMessage = "Server unreachable — check systemctl --user status aw-server-rust"
```

### 12.3 Staleness Detection

Compare `last_updated` from bucket metadata to current time:

```qml
property int secondsSinceUpdate: ...
property bool isStale: secondsSinceUpdate > 60
```

If stale → widget dims the current-app card and shows "Last seen: 12:34".

---

## 13. Implementation Phases

### Phase 0 — Validation (30 min)

| Step | Command | Success criteria |
|------|---------|-----------------|
| 1 | `./aw-server-rust/aw-server-rust --help` | Binary runs, help output |
| 2 | `./aw-server-rust/aw-server-rust --host 127.0.0.1 --port 5600` | Starts without error |
| 3 | `curl localhost:5600/api/0/buckets/` | Shows both existing buckets with data |
| 4 | `curl localhost:5600/api/0/info` | Returns version + hostname |
| 5 | Stop test server | Clean shutdown |

**If step 3 fails** → abort Rust, use Python server instead. No data loss.

### Phase 1 — Backend Services (1 hour)

1. Create `~/.config/systemd/user/aw-server-rust.service`
2. Create `~/.config/systemd/user/aw-awatcher.service`
3. Create `~/.config/systemd/user/aw-watcher-input.service` (optional, initially disabled)
4. `systemctl --user daemon-reload`
5. `systemctl --user enable --now aw-server-rust aw-awatcher`
6. Verify: `systemctl --user status aw-server-rust aw-awatcher`
7. Verify: heartbeats arriving (`curl events?limit=1` twice, 10s apart, newer timestamp)

### Phase 2 — QML Service (1–2 hours) ✅ COMPLETE

1. ✅ Created `~/.config/quickshell/ii/services/ActivityWatch.qml`
2. ✅ Bucket discovery, live polling, **client-side aggregation** (no AWQL dependency), retry logic
3. ✅ **Phase A+B expanded:** time ranges (today/7d/30d), categories, hourly timeline, top titles, AFK totals, yesterday comparison
4. ✅ `qmllint` clean; shell loads without ActivityWatch-related errors

### Phase 3 — Widget (1–2 hours) ✅ COMPLETE

1. ✅ Created `modules/ii/bar/ActivityWatchIndicator.qml` — compact vertical bar indicator
2. ✅ Created `modules/ii/bar/ActivityWatchPopup.qml` — rich hover popup (Phase A+B content)
3. ✅ Created `modules/ii/bar/ActivityWatchReport.qml` — full-screen PanelWindow report
4. ✅ Registered in `VerticalBarContent.qml` + `IllogicalImpulseFamily.qml`
5. ✅ Added `GlobalStates.activityWatchReportOpen` for report toggle
6. ✅ `qmllint` clean, shell loads without errors

### Phase 4 — Polish (1 hour)

1. Add progress bars for time breakdown
2. Add tooltips with full window titles
3. Add click-to-refresh
4. Add settings toggle in `Config.options` (optional)
5. Document in this file

### Phase 5 — Cleanup (15 min)

1. Disable `aw-qt` autostart if any
2. Remove stale `.desktop` autostart entries
3. Add comment in Hyprland config noting backend is systemd-managed

---

## 14. File-by-File Specification

### 14.1 New Files

| File | Purpose |
|------|---------|
| `~/.config/systemd/user/aw-server-rust.service` | Headless server unit |
| `~/.config/systemd/user/aw-awatcher.service` | Wayland watcher unit |
| `~/.config/systemd/user/aw-watcher-input.service` | Input watcher unit (disabled by default) |
| `~/.config/quickshell/ii/services/ActivityWatch.qml` | API client singleton |
| `~/.config/quickshell/ii/modules/ii/sidebarRight/activitywatch/ActivityWatchWidget.qml` | Sidebar widget |

### 14.2 Modified Files

| File | Change |
|------|--------|
| `~/.config/quickshell/ii/modules/ii/sidebarRight/BottomWidgetGroup.qml` | Add import + 4th tab entry (Activity) |
| `~/.config/hypr/configs/Startup_Apps.conf` | *(Optional)* Add comment about systemd-managed backend |
| This document | Update with final decisions |

### 14.3 Untouched Files

| File | Reason |
|------|--------|
| `aw-qt.desktop` | Kept for fallback use |
| All binaries in bundle | No modifications |
| SQLite DB | No schema changes |
| Quickshell `shell.qml` | No changes needed — auto-discovered singleton |

---

## 15. Configuration Reference

### 15.1 Server Arguments

```bash
aw-server-rust \
  --host 127.0.0.1 \
  --port 5600 \
  --storage sqlite \
  --verbose          # optional, for debugging
```

### 15.2 Watcher Arguments

`aw-awatcher` typically needs no arguments — it auto-detects Wayland and finds the server on default port.

Check with: `./aw-awatcher --help`

### 15.3 QML Constants

```qml
readonly property string baseUrl: "http://127.0.0.1:5600/api/0"
readonly property int liveInterval: 5000       // 5 seconds
readonly property int statsInterval: 300000    // 5 minutes
readonly property int retryInterval: 10000     // 10 seconds
readonly property int staleThreshold: 60000    // 60 seconds
```

---

## 16. Testing & Verification

### 16.1 Backend Tests

```bash
# Server responds
curl -s http://127.0.0.1:5600/api/0/info | jq .

# Buckets exist
curl -s http://127.0.0.1:5600/api/0/buckets/ | jq 'keys'

# Events are fresh (run twice, 10s apart)
curl -s 'http://127.0.0.1:5600/api/0/buckets/aw-watcher-window_archlinux/events?limit=1' | jq '.[0].timestamp'

# Query works
curl -s -X POST http://127.0.0.1:5600/api/0/query/ \
  -H 'Content-Type: application/json' \
  -d '{"timeperiods":["2026-11-25"],"query":["RETURN = query_bucket(\"aw-watcher-window_archlinux\");"]}' | jq .
```

### 16.2 Resilience Tests

| Test | Steps | Expected |
|------|-------|----------|
| Shell reload | `killall quickshell; qs -c ii` | Tracking continues, widget reconnects |
| Server restart | `systemctl --user restart aw-server-rust` | Widget shows offline → online within 10s |
| Watcher restart | `systemctl --user restart aw-awatcher` | New events appear after ~5s |
| Offline mode | `systemctl --user stop aw-server-rust` | Widget shows "○ Offline", no crash |
| Fresh boot | Log out, log in | All services auto-start, widget populated |

### 16.3 Visual Tests

- Widget renders correctly at default sidebar width
- Text elides properly for long window titles
- Colors adapt when Material You theme changes
- AFK indicator switches within 5s of going idle
- No layout jumps when data updates

---

## 17. Operations & Maintenance

### 17.1 Daily Use

Nothing required. Services run automatically. Widget is always visible in sidebar.

### 17.2 Monitoring

```bash
# Service health
systemctl --user status aw-server-rust aw-awatcher

# Server logs
journalctl --user -u aw-server-rust -f

# Watcher logs
journalctl --user -u aw-awatcher -f

# DB size
du -h ~/.local/share/activitywatch/aw-server/peewee-sqlite.v2.db
```

### 17.3 Backup

```bash
cp ~/.local/share/activitywatch/aw-server/peewee-sqlite.v2.db ~/backups/
```

### 17.4 Updates

When ActivityWatch updates:
1. Replace binaries in bundle
2. Restart services: `systemctl --user restart aw-server-rust aw-awatcher`
3. DB schema migrations are handled by the server automatically

---

## 18. Decision Log (ADRs)

### ADR-001: Use systemd user services instead of aw-qt
**Status:** Accepted  
**Rationale:** Decouples backend from GUI. Proven supervisor with auto-restart. Removes ~100 MB of WebEngine/tray overhead.

### ADR-002: Prefer aw-server-rust over Python aw-server
**Status:** Accepted (pending Phase 0 validation)  
**Rationale:** 10× faster startup, 4× less memory, upstream's future. Shared DB format means fall-back is safe.

### ADR-003: Use aw-awatcher as sole watcher initially
**Status:** Accepted  
**Rationale:** Wayland-native. Replaces two X11 watchers. Already confirmed working by aw-qt's auto-detection.

### ADR-004: Use XMLHttpRequest in QML instead of a native bridge
**Status:** Accepted  
**Rationale:** Already proven in `Booru.qml`. Zero new dependencies. REST API is stable and language-agnostic.

### ADR-005: Widget only reads — never manages backend
**Status:** Accepted  
**Rationale:** True separation of concerns. Shell crash cannot affect tracking. Simpler failure modes.

### ADR-008: Client-side aggregation instead of AWQL queries
**Status:** Accepted (deviation from original §8.1/§8.3 plan)  
**Rationale:** AWQL function names (`categorize`, `summarize`) differ between Python and Rust server builds. Fetching raw events and aggregating in QML/JS guarantees identical behaviour on both, with no query-language compatibility risk. Drawback: fetches up to 10k events every 5 min (~100 KB), acceptable on loopback.

### ADR-006: Skip input watcher at launch
**Status:** Accepted (reversible)  
**Rationale:** Window + AFK covers 90% of use cases. Input data adds complexity and privacy considerations. Unit file prepared but disabled.

### ADR-007: Bind server to 127.0.0.1 only
**Status:** Accepted  
**Rationale:** Single-user desktop. No remote access needed. Eliminates entire network attack surface.

---

## 19. OpenCode efficiency view

A second view inside the same report panel (`AI usage` toggle) reads OpenCode usage read-only. It can also be opened directly with `qs ipc call activitywatch usage` (or `... activity` for the ActivityWatch view):

- `opencode_usage.py` aggregates `~/.local/share/opencode/opencode.db` without reading prompts or file contents. Token fields are read from assistant step records and attributed to the step timestamp, so long sessions land on the correct day/month.
- `services/OpenCodeUsage.qml` polls that script plus `GET /api/experimental/session/stats` every 60 seconds.
- **Primary token metric:** total tokens = input + output + reasoning + cache reads + cache writes. This matches OpenCode's headline usage (currently ~4.3B all time). Daily/weekly/monthly charts, heatmaps, targets and model breakdown use total tokens.
- Secondary efficiency details still report fresh tokens (input + output + reasoning), cache reads, output tokens, cost, sessions, replies and tool success rate.
- **Token composition:** a stacked bar and legend show input, output, reasoning, cache read and cache write shares for the selected Daily/Weekly/Monthly period; hovered tooltips appear only on the hovered segment. Period total, fresh vs cached tokens stay visible as labels.
- **Period chart:** `opencode_usage.py` emits `todayHourly` / `todayHourlyReplies`; `services/OpenCodeUsage.qml` derives `chartSeries`, `chartLabels`, `chartBudget`, `chartPeak`, `chartAxisStep` and `chartAxisMax` from the selected period. Daily shows 24 hourly bars (`00:00`–`23:00`) summing to today's total; weekly/monthly keep per-period bars. The scale follows visible bars, and the red threshold is `tokenBudget / 24` for Daily or the full period target otherwise.
- **Error / 429 ledger:** `~/.local/state/rate-guard/requests.jsonl` is scanned for `request`, `response` and `cooldown` counters only. The panel reports total requests/responses, error rate, 429 and 5xx counts, cooldown count, average wait and the eight most recent errors (provider, status, local timestamp). No request content is read; the script emits these counters as `errors`.
- **Provider health:** `~/.local/state/rate-guard/state.json` supplies `baseRpm`, `adaptiveRpm`, strikes, ok-streak and cooldown deadline; response counters are joined by provider name. Health is `healthy` (responses, low error rate), `degraded` (≥2 strikes or ≥20% errors), `cooling` (active cooldown deadline) or `idle`. Hovered chips expose request/error/cooldown counts; the script emits them as `providers`.
- **Palette / layout:** status chips use matched Material container + on-container color pairs so light text never sits on a light status background. Token composition uses distinct theme accents instead of `Qt.lighter()`, which washed the large cache-read segment to white. Card heights are sized so the legend, eight error rows and two provider-chip rows are visible without clipping.
- **Goals / criteria:** token target defaults to the active-day average of total tokens; cost, cache-hit and tool-success targets remain editable and are persisted to `~/.local/state/quickshell-opencode-usage-goals.json`.
- Trends compare the current period with the previous one; the report never claims causality, only direction.

---

## 20. Future Extensions

| Idea | Status | Value |
|------|--------|-------|
| Weekly/monthly charts in widget | ✅ Implemented — range-aware timelines | High — trend awareness |
| Category color-coding (browser/terminal/editor) | ✅ Implemented | Medium |
| App/category drill-down + heatmap | ✅ Implemented | High — web-UI parity |
| Search + CSV export | ✅ Implemented | Medium |
| Editable category rules (persisted JSON) | ✅ Implemented | Medium |
| Input metrics (clicks / key presses) | ✅ Implemented — `aw-watcher-input` enabled | Medium |
| Desktop notifications on daily goal | Planned | Medium |
| Bar widget showing today's total | ✅ Implemented | High — ambient glance |
| Keyboard shortcut to open full report | Planned | Medium |
| Integration with pomodoro (tag focus sessions) | Planned | High |
| Multi-monitor aware widget placement | Planned | Low |

---

## Appendix A: REST API Reference

### Endpoints

| Method | Path | Description |
|--------|------|-------------|
| GET | `/api/0/info` | Server version, hostname, device ID |
| GET | `/api/0/buckets/` | List all event buckets |
| GET | `/api/0/buckets/{id}` | Bucket metadata |
| GET | `/api/0/buckets/{id}/events?limit=N&start=...&end=...` | Query events |
| POST | `/api/0/buckets/{id}/events` | Insert events |
| POST | `/api/0/buckets/{id}/heartbeat?pulsetime=30` | Send heartbeat |
| POST | `/api/0/query/` | Execute AWQL query |
| GET | `/api/0/settings` | Server settings |

### Bucket Types in Use

| Type | Bucket pattern | Data shape |
|------|---------------|------------|
| `currentwindow` | `aw-watcher-window_*` | `{app: string, title: string}` |
| `afkstatus` | `aw-watcher-afk_*` | `{status: "afk"\|"not-afk"}` |
| `currentinput` | `aw-watcher-input_*` | `{total_keystrokes, total_mouse_clicks, ...}` |

---

## Appendix B: AWQL Cookbook

### B1. Fetch all events for a bucket today

```json
{
  "timeperiods": ["2026-11-25"],
  "query": ["RETURN = query_bucket(\"aw-watcher-window_archlinux\");"]
}
```

### B2. Merge consecutive identical events

```
RETURN = query_bucket("aw-watcher-window_archlinux");
RETURN = merge_events_by_keys(RETURN, ["app"]);
```

### B3. Sort by duration descending

```
RETURN = query_bucket("aw-watcher-window_archlinux");
RETURN = sort_by_duration(RETURN);
```

### B4. Filter out AFK periods (requires two buckets)

```
window_events = query_bucket("aw-watcher-window_archlinux");
afk_events = query_bucket("aw-watcher-afk_archlinux");
not_afk = filter_period_intersect(window_events, filter_keyvals(afk_events, "status", ["not-afk"]));
RETURN = not_afk;
```

### B5. Categorize apps

```
events = query_bucket("aw-watcher-window_archlinux");
RETURN = categorize(events, {
  categories: {
    terminal: {app: ["kitty", "alacritty", "gnome-terminal", "konsole"]},
    browser:  {app: ["firefox", "chrome", "chromium", "brave"]},
    editor:   {app: ["code", "nvim", "vim", "emacs"]},
    files:    {app: ["thunar", "nautilus", "dolphin"]},
    other:    {}
  }
});
```

> **Note:** Some AWQL functions (e.g. `categorize`, `summarize`) may have different names in the Rust implementation. Validate queries against the running server in Phase 0. If a function fails, simpler client-side aggregation in QML is always a fallback.

---

## Appendix C: Reference Commands

```bash
# Start backend manually (for testing)
/home/mahesh/Downloads/activitywatch/aw-server-rust/aw-server-rust --host 127.0.0.1 --port 5600 &
/home/mahesh/Downloads/activitywatch/aw-awatcher &

# Systemd service management
systemctl --user daemon-reload
systemctl --user enable --now aw-server-rust aw-awatcher
systemctl --user restart aw-server-rust
systemctl --user status aw-server-rust aw-awatcher
journalctl --user -u aw-server-rust --since "5 min ago"

# Quickshell management
qs -c ii                      # start
killall quickshell            # stop
# reload: via keybind or kill + restart

# Useful curl one-liners
curl -s localhost:5600/api/0/buckets/ | jq 'keys'
curl -s localhost:5600/api/0/buckets/aw-watcher-window_archlinux/events?limit=3 | jq '.[].data.app'
```

---

**End of Document**
