pragma Singleton
pragma ComponentBehavior: Bound

import Quickshell
import Quickshell.Io
import QtQuick
import QtCore

/**
 * Read-only OpenCode usage metrics from the local SQLite DB and the official
 * session-stats API. No prompts, file contents, or message text are read.
 */
Singleton {
    id: root

    readonly property string scriptPath: "/home/mahesh/Downloads/activitywatch/opencode_usage.py"
    readonly property string goalsFile: StandardPaths.standardLocations(StandardPaths.StateLocation)[0]
                                        + "/quickshell-opencode-usage-goals.json"

    property var totals: ({})
    property real lifetimeTotal: 0
    property var daily: []
    property var history: []
    property var weekly: []
    property var monthly: []
    property var models: []
    property var hourly: []
    property var todayHourly: []
    property var todayHourlyReplies: []
    property var weekdayWeeks: []
    property var dayMonths: []
    property var weekLabels: []
    property var monthLabels: []
    property var errors: ({})
    property var providers: []
    property string lastUpdated: ""
    property bool loading: false

    // "daily" | "weekly" | "monthly" — drives chart, heatmap and goal period.
    property string period: "daily"
    readonly property string periodLabel: root.period === "weekly" ? "Weekly" : root.period === "monthly" ? "Monthly" : "Daily"
    readonly property int periodDays: root.period === "weekly" ? 7 : root.period === "monthly" ? 30 : 1

    // Editable targets. The token target defaults to the active-day average of
    // total tokens (input + output + reasoning + cache reads/writes).
    property real customFreshBudget: 0
    property bool freshBudgetCustom: false
    property real costBudget: 1.0
    property real cacheTarget: 0.90
    property real toolTarget: 0.98

    readonly property real activeDayAverage: {
        let sum = 0, count = 0;
        for (const d of root.daily) {
            const v = d.total || 0;
            if (v > 0 || (d.fresh || 0) > 0) { sum += v; count++; }
        }
        return count > 0 ? sum / count : 1000000;
    }
    readonly property real freshBudget: root.freshBudgetCustom ? root.customFreshBudget : root.activeDayAverage
    readonly property real tokenBudget: root.freshBudget

    // Tool stats from the OpenCode API
    property int toolCalls: 0
    property int toolSucceeded: 0
    property int toolFailed: 0

    readonly property int freshTokens: (root.totals.input || 0) + (root.totals.output || 0) + (root.totals.reasoning || 0)
    readonly property real totalTokens: root.lifetimeTotal > 0
        ? root.lifetimeTotal
        : root.freshTokens + (root.totals.cache_read || 0) + (root.totals.cache_write || 0)
    readonly property real cacheRead: root.totals.cache_read || 0
    readonly property int outputTokens: root.totals.output || 0
    readonly property real cost: root.totals.cost || 0
    readonly property int sessions: root.totals.sessions || 0
    readonly property int replies: root.totals.replies || 0

    // Token composition follows the selected Daily/Weekly/Monthly period and
    // always includes cache reads/writes, which dominate total usage. Fresh
    // tokens remain visible as a separate summary.
    readonly property var tokenComposition: [
        { key: "input", label: "Input", value: root.periodData.input || 0 },
        { key: "output", label: "Output", value: root.periodData.output || 0 },
        { key: "reasoning", label: "Reasoning", value: root.periodData.reasoning || 0 },
        { key: "cacheRead", label: "Cache read", value: root.periodData.cache_read || 0 },
        { key: "cacheWrite", label: "Cache write", value: root.periodData.cache_write || 0 }
    ]
    readonly property real compositionTotal: {
        let sum = 0;
        for (const part of root.tokenComposition) sum += part.value || 0;
        return sum;
    }

    // Rate-guard error ledger and provider health (counters/statuses only).
    readonly property var errorLedger: root.errors || {}
    readonly property var errorRecent: root.errorLedger.recent || []
    readonly property var errorByStatus: root.errorLedger.byStatus || {}
    readonly property var providerHealth: root.providers || []
    readonly property int errorCount: root.errorLedger.errors || 0
    readonly property int responseCount: root.errorLedger.responses || 0
    readonly property real errorRate: root.errorLedger.errorRate || 0
    readonly property int rateLimitErrors: root.errorByStatus["429"] || 0
    readonly property int serverErrors: {
        let n = 0;
        for (const k in root.errorByStatus) if (/^5/.test(k)) n += root.errorByStatus[k];
        return n;
    }

    readonly property real cacheHitRate: {
        const cached = root.cacheRead;
        const total = cached + (root.totals.input || 0) + (root.totals.cache_write || 0);
        return total > 0 ? cached / total : 0;
    }
    readonly property real toolSuccessRate: root.toolCalls > 0 ? root.toolSucceeded / root.toolCalls : 0
    readonly property real freshPerReply: root.replies > 0 ? root.freshTokens / root.replies : 0

    readonly property var todayData: root.daily.length ? root.daily[root.daily.length - 1] : ({})
    readonly property int todayFresh: root.todayData.fresh || 0
    readonly property real todayTotal: root.todayData.total || 0
    readonly property real todayCost: root.todayData.cost || 0

    // ── Period aggregation ─────────────────────────────────────────────────
    readonly property var periodSeries: root.period === "weekly" ? root.weekly
                                       : root.period === "monthly" ? root.monthly : root.daily
    readonly property var periodData: root.periodSeries.length ? root.periodSeries[root.periodSeries.length - 1] : ({})
    readonly property var previousData: root.periodSeries.length > 1 ? root.periodSeries[root.periodSeries.length - 2] : ({})
    readonly property real periodTotal: root.periodData.total || 0
    readonly property real periodFresh: root.periodData.fresh || 0
    readonly property real periodCached: (root.periodData.cache_read || 0) + (root.periodData.cache_write || 0)
    readonly property real periodCost: root.periodData.cost || 0
    readonly property real periodBudget: root.tokenBudget * root.periodDays
    readonly property real costPeriodBudget: root.costBudget * root.periodDays
    readonly property real periodTrend: root.previousData.total > 0
        ? (root.periodTotal - root.previousData.total) / root.previousData.total : 0
    readonly property real periodCostTrend: root.previousData.cost > 0
        ? (root.periodCost - root.previousData.cost) / root.previousData.cost : 0
    readonly property bool tokenGoalMet: root.periodTotal <= root.periodBudget
    readonly property bool costGoalMet: root.periodCost <= root.costPeriodBudget
    readonly property bool cacheGoalMet: root.cacheHitRate >= root.cacheTarget
    readonly property bool toolGoalMet: root.toolCalls === 0 || root.toolSuccessRate >= root.toolTarget

    readonly property var periodAxisLabels: {
        const out = [];
        const n = root.periodSeries.length;
        if (root.period === "daily") {
            for (let i = 0; i < n; i += 5) out.push(String(root.periodSeries[i].date || "").slice(5));
        } else {
            const step = n > 8 ? 2 : 1;
            for (let i = 0; i < n; i += step) out.push(String(root.periodSeries[i].label || ""));
        }
        return out;
    }

    // Daily bars are today's tokens per hour; weekly/monthly keep their
    // per-period bars. The scale follows the visible series, not the 30-day
    // daily history, so hourly spikes remain readable.
    readonly property var chartSeries: {
        if (root.period !== "daily") return root.periodSeries;
        const out = [];
        for (let h = 0; h < 24; h++) {
            out.push({
                label: String(h).padStart(2, "0") + ":00",
                total: root.todayHourly[h] || 0,
                replies: root.todayHourlyReplies[h] || 0
            });
        }
        return out;
    }
    readonly property var chartLabels: root.period === "daily"
        ? ["00", "04", "08", "12", "16", "20"] : root.periodAxisLabels
    readonly property real chartBudget: root.period === "daily"
        ? root.tokenBudget / 24 : root.periodBudget
    readonly property real chartPeak: {
        let peak = root.chartBudget;
        for (const d of root.chartSeries) if ((d.total || 0) > peak) peak = d.total;
        return peak;
    }
    readonly property real chartAxisStep: root.tokenStep(root.chartPeak)
    readonly property real chartAxisMax: root.chartAxisStep * 4

    // ── Heatmap by period ──────────────────────────────────────────────────
    readonly property var weekdayNames: ["Mon", "Tue", "Wed", "Thu", "Fri", "Sat", "Sun"]
    readonly property var heatmapMatrix: root.period === "weekly" ? root.weekdayWeeks
                                       : root.period === "monthly" ? root.dayMonths : root.hourly
    readonly property var heatmapRowLabels: {
        if (root.period !== "monthly") return root.weekdayNames;
        const labels = [];
        for (let d = 1; d <= 31; d++) labels.push(d % 4 === 1 ? String(d).padStart(2, "0") : "");
        return labels;
    }
    readonly property var heatmapColLabels: root.period === "weekly" ? root.weekLabels
                                          : root.period === "monthly" ? root.monthLabels
                                          : ["00", "04", "08", "12", "16", "20"]
    readonly property real heatmapPeak: {
        let peak = 1;
        for (const row of root.heatmapMatrix) for (const v of row) if ((v || 0) > peak) peak = v;
        return peak;
    }

    Component.onCompleted: {
        root.loadGoals();
        root.refresh();
    }

    Timer {
        interval: 60000
        running: true
        repeat: true
        onTriggered: root.refresh()
    }

    Process {
        id: usageProc
        stdout: StdioCollector {
            onStreamFinished: {
                try {
                    const data = JSON.parse(text);
                    root.totals = data.totals || {};
                    root.lifetimeTotal = data.totalTokens || 0;
                    root.daily = data.daily || [];
                    root.history = data.history || [];
                    root.weekly = data.weekly || [];
                    root.monthly = data.monthly || [];
                    root.models = data.models || [];
                    root.hourly = data.hourly || [];
                    root.todayHourly = data.todayHourly || [];
                    root.todayHourlyReplies = data.todayHourlyReplies || [];
                    root.weekdayWeeks = data.weekdayWeeks || [];
                    root.dayMonths = data.dayMonths || [];
                    root.weekLabels = data.weekLabels || [];
                    root.monthLabels = data.monthLabels || [];
                    root.errors = data.errors || {};
                    root.providers = data.providers || [];
                    root.lastUpdated = data.generatedAt || new Date().toISOString();
                } catch (e) { /* keep last good data */ }
                root.loading = false;
            }
        }
    }

    Process {
        id: statsProc
        stdout: StdioCollector {
            onStreamFinished: {
                try {
                    const wrapper = JSON.parse(text);
                    const tools = (((wrapper.data || {}).tools || {}).totals || {});
                    root.toolCalls = tools.calls || 0;
                    root.toolSucceeded = tools.succeeded || 0;
                    root.toolFailed = tools.failed || 0;
                } catch (e) { /* keep last good data */ }
            }
        }
    }

    Process {
        id: readGoalsProc
        stdout: StdioCollector {
            onStreamFinished: {
                try {
                    const g = JSON.parse(text);
                    if (!g || typeof g !== "object") return;
                    root.freshBudgetCustom = !!g.freshBudgetCustom;
                    if (isFinite(g.freshBudget)) root.customFreshBudget = Number(g.freshBudget);
                    if (isFinite(g.costBudget)) root.costBudget = Number(g.costBudget);
                    if (isFinite(g.cacheTarget)) root.cacheTarget = Number(g.cacheTarget);
                    if (isFinite(g.toolTarget)) root.toolTarget = Number(g.toolTarget);
                } catch (e) { /* keep defaults */ }
            }
        }
    }
    Process {
        id: writeGoalsProc
        stdout: StdioCollector {
            onStreamFinished: { if (text.trim() === "ok") root.loadGoals(); }
        }
    }

    function writeGoals() {
        const g = {
            freshBudgetCustom: root.freshBudgetCustom,
            freshBudget: root.customFreshBudget,
            costBudget: root.costBudget,
            cacheTarget: root.cacheTarget,
            toolTarget: root.toolTarget
        };
        writeGoalsProc.exec(["python3", "-c",
            "import sys;open(sys.argv[1],'w').write(sys.argv[2]);print('ok')",
            root.goalsFile, JSON.stringify(g)]);
    }

    function refresh() {
        root.loading = true;
        usageProc.exec(["python3", root.scriptPath]);
        statsProc.exec(["opencode", "api", "get", "/api/experimental/session/stats"]);
    }

    function loadGoals() { readGoalsProc.exec(["cat", root.goalsFile]); }

    function saveGoals(fresh, cost, cache, tools) {
        root.customFreshBudget = Math.max(0, Number(fresh) || 0);
        root.freshBudgetCustom = true;
        root.costBudget = Math.max(0, Number(cost) || 0);
        root.cacheTarget = Math.min(1, Math.max(0, Number(cache) || 0));
        root.toolTarget = Math.min(1, Math.max(0, Number(tools) || 0));
        root.writeGoals();
    }

    function useAutoTarget() {
        root.freshBudgetCustom = false;
        root.customFreshBudget = 0;
        root.writeGoals();
    }

    function setPeriod(p) {
        if (["daily", "weekly", "monthly"].includes(p)) root.period = p;
    }

    function tokenStep(maxValue) {
        const steps = [];
        for (const m of [1, 2, 5]) for (let e = 0; e <= 13; e++) steps.push(m * Math.pow(10, e));
        steps.sort(function (a, b) { return a - b; });
        for (const s of steps) if (s * 4 >= Math.max(0, maxValue)) return s;
        return 1e14;
    }

    function formatTokens(n) {
        n = Number(n) || 0;
        if (n >= 1e9) return (n / 1e9).toFixed(2) + "B";
        if (n >= 1e6) return (n / 1e6).toFixed(1) + "M";
        if (n >= 1e3) return (n / 1e3).toFixed(1) + "k";
        return String(Math.round(n));
    }

    function formatMoney(n) { return "$" + (Number(n) || 0).toFixed(3); }

    function formatPercent(n) { return ((Number(n) || 0) * 100).toFixed(1) + "%"; }

    function formatDuration(ms) {
        ms = Math.max(0, Number(ms) || 0);
        if (ms < 1000) return Math.round(ms) + "ms";
        if (ms < 60000) return (ms / 1000).toFixed(1) + "s";
        return (ms / 60000).toFixed(1) + "m";
    }

    function trendText(value) {
        const pct = Math.round((Number(value) || 0) * 100);
        return (pct >= 0 ? "▲ +" : "▼ ") + pct + "%";
    }
}
