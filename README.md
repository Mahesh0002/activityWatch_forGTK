# ActivityWatch + OpenCode Usage Frontend for Hyprland/Quickshell

A native Wayland Quickshell UI for ActivityWatch and OpenCode usage tracking — bar indicator, hover popup, and full report panel.

## Features

- **Left-bar indicator** — compact ActivityWatch status with OpenCode token count
- **Hover popup** — quick glance at today's totals, focus score, top apps
- **Full report panel** (`qs ipc call activitywatch usage`) — two modes:
  - **ActivityWatch** — timeline, heatmap, category drill-down, search, CSV export, editable rules, input metrics
  - **OpenCode Usage** — Daily/Weekly/Monthly token charts, heatmaps, token composition (input/output/reasoning/cache), error/429 ledger, provider health, goals with editable targets
- **Period-aware charts** — Daily shows 24 hourly bars (00:00–23:00), Weekly/Monthly keep per-period bars
- **Token metric** — total = input + output + reasoning + cache reads + cache writes
- **Compaction** — manual for Groq, automatic at 60% for other models (via `auto-compact-60` plugin)

## Architecture

- Backend: `aw-server-rust` on `127.0.0.1:5600` (systemd user units)
- Client-side aggregation in QML/JS (no AWQL)
- OpenCode usage aggregated from `~/.local/share/opencode/opencode.db` via `opencode_usage.py`
- Rate-guard ledger from `~/.local/state/rate-guard/requests.jsonl` and `state.json`

## Quick Start

```bash
# Start ActivityWatch server
systemctl --user start aw-server-rust

# Start watchers
systemctl --user start aw-watcher-afk aw-watcher-window aw-watcher-input

# Run Quickshell (single instance)
cd /home/mahesh/Downloads/activitywatch
./restart-qs.sh

# Open usage panel
qs ipc -c ii call activitywatch usage

# Open ActivityWatch panel
qs ipc -c ii call activitywatch activity
```

## Configuration

- Compaction: `~/.config/opencode/opencode.jsonc` → `"auto": false`, handled by plugin
- Goals: persisted to `~/.local/state/quickshell-opencode-usage-goals.json`
- Token target defaults to active-day average of total tokens

## Files

| Path | Purpose |
|------|---------|
| `opencode_usage.py` | Token/period/hourly aggregator + rate-guard counters |
| `restart-qs.sh` | Safe single-instance Quickshell restart |
| `ARCHITECTURE.md` | Design decisions and ADRs |
| `.config/quickshell/ii/services/OpenCodeUsage.qml` | Usage data service, chart series, composition, errors/providers |
| `.config/quickshell/ii/modules/ii/bar/OpenCodeUsagePanel.qml` | Report UI, chart, composition, ledger, provider chips |
| `.config/quickshell/ii/modules/ii/bar/ActivityWatchReport.qml` | Report host, mode toggle, IPC handler |

## Requirements

- Hyprland + Quickshell (Wayland native)
- ActivityWatch (`aw-server-rust`, watchers)
- OpenCode v2.4.2+
- Python 3.9+ (for `opencode_usage.py`)