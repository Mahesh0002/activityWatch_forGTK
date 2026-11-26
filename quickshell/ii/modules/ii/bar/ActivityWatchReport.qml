import qs
import qs.modules.common
import qs.modules.common.widgets
import qs.services
import qs.modules.ii.bar as Bar
import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import Quickshell
import Quickshell.Io
import Quickshell.Wayland
import Quickshell.Hyprland

/**
 * Full ActivityWatch report — a dedicated Wayland layer-shell panel.
 * Opens on click from the bar indicator. Follows the shell's overlay patterns.
 * Phase A+B: range selector, timeline, categories, top apps, top titles, AFK.
 * Extensible: search, export, settings can be added as additional sections.
 */
PanelWindow {
    id: root

    property string mode: "activity"      // "activity" | "usage"
    property string selectedType: ""      // "app" | "category"
    property string selectedValue: ""
    property bool showCategoryEditor: false

    readonly property string searchQuery: searchField ? searchField.text.trim().toLowerCase() : ""
    readonly property var filteredEvents: ActivityWatch.rawEvents.filter(function (e) {
        if (root.selectedType === "app") return e.app === root.selectedValue;
        if (root.selectedType === "category") return e.category === root.selectedValue;
        return true;
    })
    readonly property var filteredTimeline: ActivityWatch.timelineFor(root.filteredEvents)
    readonly property var filteredTitles: {
        const t = {};
        for (const e of root.filteredEvents) if (e.title) t[e.title] = (t[e.title] || 0) + e.duration;
        return t;
    }

    // ── Axis scales ───────────────────────────────────────────────────────
    readonly property real timelineAxisMax: ActivityWatch.durationStep(ActivityWatch.timelineMax) * 3
    readonly property real drillAxisMax: ActivityWatch.durationStep(root.filteredTimeline.max) * 3
    readonly property real heatmapAxisMax: ActivityWatch.durationStep(ActivityWatch.heatmapMax) * 3
    readonly property var heatmapHourLabels: ["00", "04", "08", "12", "16", "20"]
    readonly property var heatmapDayLabels: ["Sun", "Mon", "Tue", "Wed", "Thu", "Fri", "Sat"]

    function axisLabelSet(labels) {
        const n = labels.length;
        if (n <= 8) return labels.slice();
        const step = Math.ceil(n / 6);
        const out = [];
        for (let i = 0; i < n; i += step) out.push(labels[i]);
        return out;
    }
    function openApp(app) { root.selectedType = "app"; root.selectedValue = app; }
    function openCategory(category) { root.selectedType = "category"; root.selectedValue = category; }
    function closeDrilldown() { root.selectedType = ""; root.selectedValue = ""; }

    visible: GlobalStates.activityWatchReportOpen

    WlrLayershell.namespace: "quickshell:activitywatch"
    WlrLayershell.layer: WlrLayer.Overlay
    WlrLayershell.keyboardFocus: WlrKeyboardFocus.Exclusive
    exclusionMode: ExclusionMode.Ignore

    anchors { top: true; bottom: true; left: true; right: true }
    color: "transparent"

    mask: Region { item: reportCard }

    // Keyboard focus for Escape handling
    FocusScope {
        anchors.fill: parent
        focus: true
        Keys.onPressed: event => {
            if (event.key === Qt.Key_Escape) {
                GlobalStates.activityWatchReportOpen = false;
                event.accepted = true;
            }
        }

        // Scrim
    Rectangle {
        anchors.fill: parent
        color: Appearance.colors.colScrim
        opacity: 0.7
        MouseArea {
            anchors.fill: parent
            onClicked: GlobalStates.activityWatchReportOpen = false
        }
    }

    // Report card
    Rectangle {
        id: reportCard
        anchors.centerIn: parent
        width: Math.min(1160, parent.width - 64)
        height: Math.min(1280, parent.height - 64)
        radius: Appearance.rounding.windowRounding
        color: Appearance.m3colors.m3surfaceContainer
        border.width: 1
        border.color: Appearance.colors.colLayer0Border

        // Absorb pointer events inside the card so they never reach the bar/pip below.
        MouseArea {
            anchors.fill: parent
            z: -1
            onClicked: {}
        }

        StyledRectangularShadow { target: reportCard }

        ColumnLayout {
            anchors.fill: parent
            anchors.margins: 28
            spacing: 18

            // ── Header ────────────────────────────────────────────────────
            RowLayout {
                Layout.fillWidth: true
                spacing: 12

                MaterialSymbol {
                    text: "query_stats"
                    iconSize: Appearance.font.pixelSize.huge
                    color: Appearance.colors.colPrimary
                }
                StyledText {
                    Layout.fillWidth: true
                    text: Translation.tr("ActivityWatch Report") + " · " + ActivityWatch.rangeLabel
                    font.pixelSize: Appearance.font.pixelSize.title
                    font.bold: true
                    color: Appearance.m3colors.m3onSurface
                }

                RippleButton {
                    implicitHeight: 34
                    implicitWidth: root.mode === "activity" ? 100 : 100
                    colBackground: root.mode === "usage"
                                   ? Appearance.colors.colSecondaryContainer
                                   : Appearance.colors.colLayer2
                    colBackgroundHover: Appearance.colors.colLayer2Hover
                    colRipple: Appearance.colors.colLayer2Active
                    contentItem: StyledText {
                        anchors.centerIn: parent
                        text: root.mode === "activity" ? Translation.tr("AI usage") : Translation.tr("Activity")
                        font.pixelSize: Appearance.font.pixelSize.small
                        color: root.mode === "usage"
                               ? Appearance.colors.colOnSecondaryContainer
                               : Appearance.colors.colOnLayer2
                    }
                    onClicked: root.mode = root.mode === "activity" ? "usage" : "activity"
                }

                // Range selector
                RowLayout {
                    spacing: 4
                    Repeater {
                        model: [
                            { id: "today", label: Translation.tr("Today") },
                            { id: "7d", label: Translation.tr("7 days") },
                            { id: "30d", label: Translation.tr("30 days") }
                        ]
                        delegate: RippleButton {
                            required property var modelData
                            implicitHeight: 32
                            implicitWidth: 70
                            colBackground: ActivityWatch.range === modelData.id
                                           ? Appearance.colors.colSecondaryContainer
                                           : Appearance.colors.colLayer2
                            colBackgroundHover: Appearance.colors.colLayer2Hover
                            colRipple: Appearance.colors.colLayer2Active
                            contentItem: StyledText {
                                anchors.centerIn: parent
                                text: modelData.label
                                font.pixelSize: Appearance.font.pixelSize.small
                                color: ActivityWatch.range === modelData.id
                                       ? Appearance.colors.colOnSecondaryContainer
                                       : Appearance.colors.colOnLayer2
                            }
                            onClicked: ActivityWatch.setRange(modelData.id)
                        }
                    }
                }

                // Close button
                RippleButton {
                    implicitHeight: 32
                    implicitWidth: 32
                    colBackground: "transparent"
                    colRipple: Appearance.colors.colLayer2Active
                    contentItem: MaterialSymbol {
                        anchors.centerIn: parent
                        text: "close"
                        iconSize: Appearance.font.pixelSize.normal
                        color: Appearance.m3colors.m3onSurface
                    }
                    onClicked: GlobalStates.activityWatchReportOpen = false
                }
            }

            // ── Summary row ────────────────────────────────────────────────
            GridLayout {
                Layout.fillWidth: true
                columns: 3
                rowSpacing: 12
                columnSpacing: 14

                SummaryCard {
                    Layout.fillWidth: true
                    Layout.preferredHeight: 74
                    icon: "schedule"
                    label: Translation.tr("Tracked time")
                    value: ActivityWatch.formatDuration(ActivityWatch.todayTotal)
                    accent: Appearance.colors.colPrimary
                }
                SummaryCard {
                    Layout.fillWidth: true
                    Layout.preferredHeight: 74
                    icon: "bolt"
                    label: Translation.tr("Active time")
                    value: ActivityWatch.formatDuration(ActivityWatch.activeTotal)
                    accent: "#4caf50"
                }
                SummaryCard {
                    Layout.fillWidth: true
                    Layout.preferredHeight: 74
                    icon: "bedtime"
                    label: Translation.tr("Away")
                    value: ActivityWatch.formatDuration(ActivityWatch.afkTotal)
                    accent: "#ffb74d"
                }
                SummaryCard {
                    Layout.fillWidth: true
                    Layout.preferredHeight: 74
                    icon: "trending_up"
                    label: ActivityWatch.comparisonLabel
                    value: {
                        const diff = ActivityWatch.todayTotal - ActivityWatch.comparisonTotal;
                        const sign = diff >= 0 ? "+" : "-";
                        return sign + ActivityWatch.formatDuration(Math.abs(diff));
                    }
                    accent: ActivityWatch.todayTotal >= ActivityWatch.comparisonTotal ? "#4caf50" : "#f44336"
                }
                SummaryCard {
                    Layout.fillWidth: true
                    Layout.preferredHeight: 74
                    icon: "donut_large"
                    label: Translation.tr("Active share")
                    value: Math.round(ActivityWatch.focusScore * 100) + "%"
                    accent: "#42a5f5"
                }
                SummaryCard {
                    Layout.fillWidth: true
                    Layout.preferredHeight: 74
                    icon: "mouse"
                    label: Translation.tr("Clicks / keys")
                    value: ActivityWatch.inputClicks + " / " + ActivityWatch.inputPresses
                    accent: "#26c6da"
                }
            }

            // ── Tools ────────────────────────────────────────────────────────
            RowLayout {
                Layout.fillWidth: true
                spacing: 8

                ToolbarTextField {
                    id: searchField
                    Layout.fillWidth: true
                    implicitHeight: 32
                    placeholderText: Translation.tr("Search apps or titles…")
                }
                RippleButton {
                    implicitHeight: 32
                    implicitWidth: 90
                    colBackground: Appearance.colors.colLayer2
                    colBackgroundHover: Appearance.colors.colLayer2Hover
                    colRipple: Appearance.colors.colLayer2Active
                    contentItem: StyledText {
                        anchors.centerIn: parent
                        text: Translation.tr("Export")
                        font.pixelSize: Appearance.font.pixelSize.smaller
                        color: Appearance.colors.colOnLayer2
                    }
                    onClicked: ActivityWatch.exportCsv()
                }
                RippleButton {
                    implicitHeight: 32
                    implicitWidth: 110
                    colBackground: Appearance.colors.colLayer2
                    colBackgroundHover: Appearance.colors.colLayer2Hover
                    colRipple: Appearance.colors.colLayer2Active
                    contentItem: StyledText {
                        anchors.centerIn: parent
                        text: Translation.tr("Edit categories")
                        font.pixelSize: Appearance.font.pixelSize.smaller
                        color: Appearance.colors.colOnLayer2
                    }
                    onClicked: root.showCategoryEditor = true
                }
            }
            StyledText {
                Layout.fillWidth: true
                visible: ActivityWatch.exportPath.length > 0
                font.pixelSize: Appearance.font.pixelSize.smaller
                color: Appearance.colors.colSubtext
                text: Translation.tr("Exported:") + " " + ActivityWatch.exportPath
            }

            // ── Timeline ───────────────────────────────────────────────────
            Rectangle {
                Layout.fillWidth: true
                Layout.preferredHeight: 190
                radius: Appearance.rounding.small
                color: Appearance.colors.colLayer1

                ColumnLayout {
                    anchors.fill: parent
                    anchors.margins: 14
                    spacing: 8

                    StyledText {
                        text: ActivityWatch.timelineTitle
                        font.pixelSize: Appearance.font.pixelSize.normal
                        font.bold: true
                        color: Appearance.colors.colOnLayer1
                    }

                    RowLayout {
                        Layout.fillWidth: true
                        Layout.fillHeight: true
                        spacing: 8

                        // Y axis — duration ticks, scaled to the current data.
                        ColumnLayout {
                            Layout.preferredWidth: 42
                            Layout.fillHeight: true
                            spacing: 0
                            Repeater {
                                model: [1, 0.6666667, 0.3333333, 0]
                                delegate: StyledText {
                                    required property var modelData
                                    Layout.fillWidth: true
                                    Layout.fillHeight: true
                                    horizontalAlignment: Text.AlignRight
                                    verticalAlignment: Text.AlignVCenter
                                    text: ActivityWatch.axisDuration(modelData * root.timelineAxisMax)
                                    font.pixelSize: Appearance.font.pixelSize.smaller
                                    color: Appearance.colors.colSubtext
                                }
                            }
                        }

                        ColumnLayout {
                            Layout.fillWidth: true
                            Layout.fillHeight: true
                            spacing: 4

                            Row {
                                Layout.fillWidth: true
                                Layout.fillHeight: true
                                spacing: 2
                                Repeater {
                                    model: ActivityWatch.timeline
                                    delegate: Rectangle {
                                        required property var modelData
                                        required property int index
                                        width: Math.max(1, parent.width / ActivityWatch.timeline.length - 2)
                                        height: Math.max(2, parent.height * Math.min(1, modelData / root.timelineAxisMax))
                                        anchors.bottom: parent.bottom
                                        radius: 2
                                        color: index === ActivityWatch.timeline.length - 1
                                               ? Appearance.colors.colSecondary
                                               : Appearance.colors.colPrimary
                                        opacity: 0.4 + 0.6 * Math.min(1, modelData / root.timelineAxisMax)
                                        border.width: index === ActivityWatch.timeline.length - 1 ? 1 : 0
                                        border.color: Appearance.colors.colOnPrimary

                                        MouseArea {
                                            id: barHover
                                            anchors.fill: parent
                                            anchors.topMargin: -10
                                            hoverEnabled: true
                                        }
                                        StyledToolTip {
                                            extraVisibleCondition: barHover.containsMouse
                                            text: (ActivityWatch.timelineLabels[index] || "") + " — " +
                                                  ActivityWatch.formatDuration(modelData)
                                        }
                                    }
                                }
                            }

                            // X axis — hours for today, weekdays/dates for longer ranges.
                            Row {
                                Layout.fillWidth: true
                                Layout.preferredHeight: 16
                                Repeater {
                                    model: root.axisLabelSet(ActivityWatch.timelineLabels)
                                    delegate: StyledText {
                                        required property var modelData
                                        width: parent.width / root.axisLabelSet(ActivityWatch.timelineLabels).length
                                        horizontalAlignment: Text.AlignHCenter
                                        verticalAlignment: Text.AlignVCenter
                                        text: modelData
                                        font.pixelSize: Appearance.font.pixelSize.smaller
                                        color: Appearance.colors.colSubtext
                                        elide: Text.ElideRight
                                    }
                                }
                            }
                        }
                    }
                }
            }

            // ── Two-column: categories + top apps ────────────────────────
            RowLayout {
                Layout.fillWidth: true
                Layout.fillHeight: true
                Layout.minimumHeight: 240
                spacing: 14

                // Categories
                Rectangle {
                    Layout.fillWidth: true
                    Layout.fillHeight: true
                    radius: Appearance.rounding.small
                    color: Appearance.colors.colLayer1

                    ColumnLayout {
                        anchors.fill: parent
                        anchors.margins: 14
                        spacing: 8

                        StyledText {
                            text: Translation.tr("Categories") + " · " + ActivityWatch.rangeLabel
                            font.pixelSize: Appearance.font.pixelSize.normal
                            font.bold: true
                            color: Appearance.colors.colOnLayer1
                        }

                        // Category mix donut — visual summary of time distribution
                        Canvas {
                            id: categoryDonut
                            Layout.preferredWidth: 84
                            Layout.preferredHeight: 84
                            Layout.alignment: Qt.AlignHCenter
                            onPaint: {
                                const ctx = getContext("2d");
                                ctx.reset();
                                const cx = width / 2, cy = height / 2;
                                const outer = Math.min(width, height) / 2 - 2;
                                const inner = outer * 0.62;
                                const stats = ActivityWatch.categoryStats || {};
                                const keys = Object.keys(stats).filter(k => stats[k] > 0)
                                    .sort((a, b) => stats[b] - stats[a]);
                                const sum = keys.reduce((s, k) => s + stats[k], 0);
                                if (sum <= 0) {
                                    ctx.beginPath();
                                    ctx.arc(cx, cy, outer, 0, Math.PI * 2);
                                    ctx.arc(cx, cy, inner, 0, Math.PI * 2, true);
                                    ctx.fillStyle = Appearance.colors.colLayer2;
                                    ctx.fill();
                                    return;
                                }
                                let a0 = -Math.PI / 2;
                                for (const k of keys) {
                                    const a1 = a0 + Math.PI * 2 * (stats[k] / sum);
                                    ctx.beginPath();
                                    ctx.arc(cx, cy, outer, a0, a1);
                                    ctx.arc(cx, cy, inner, a1, a0, true);
                                    ctx.closePath();
                                    ctx.fillStyle = ActivityWatch.categoryColors[k] || ActivityWatch.categoryColors["Other"];
                                    ctx.fill();
                                    a0 = a1;
                                }
                            }
                            Component.onCompleted: categoryDonut.requestPaint()
                            Connections {
                                target: ActivityWatch
                                function onCategoryStatsChanged() { categoryDonut.requestPaint() }
                            }
                        }

                        Repeater {
                            model: Object.keys(ActivityWatch.categoryStats)
                                   .sort((a, b) => ActivityWatch.categoryStats[b] - ActivityWatch.categoryStats[a])
                            delegate: Item {
                                id: categoryRow
                                required property var modelData
                                property bool rowHovered: false
                                Layout.fillWidth: true
                                Layout.preferredHeight: 34

                                RowLayout {
                                    anchors.fill: parent
                                    spacing: 8
                                    Rectangle {
                                        width: 12; height: 12; radius: 3
                                        color: ActivityWatch.categoryColors[categoryRow.modelData] || ActivityWatch.categoryColors["Other"]
                                    }
                                    StyledText {
                                        Layout.fillWidth: true
                                        Layout.preferredHeight: 20
                                        text: categoryRow.modelData
                                        font.pixelSize: Appearance.font.pixelSize.small
                                        font.bold: categoryRow.rowHovered
                                        color: categoryRow.rowHovered ? Appearance.colors.colPrimary : Appearance.colors.colOnLayer1
                                        elide: Text.ElideRight
                                    }
                                    StyledText {
                                        Layout.preferredHeight: 20
                                        font.pixelSize: Appearance.font.pixelSize.smaller
                                        color: Appearance.colors.colSubtext
                                        text: ActivityWatch.formatDuration(ActivityWatch.categoryStats[categoryRow.modelData])
                                    }
                                }
                                MouseArea {
                                    anchors.fill: parent
                                    cursorShape: Qt.PointingHandCursor
                                    hoverEnabled: true
                                    onEntered: categoryRow.rowHovered = true
                                    onExited: categoryRow.rowHovered = false
                                    onClicked: root.openCategory(categoryRow.modelData)
                                }
                            }
                        }
                    }
                }

                // Top apps
                Rectangle {
                    Layout.fillWidth: true
                    Layout.fillHeight: true
                    radius: Appearance.rounding.small
                    color: Appearance.colors.colLayer1

                    ColumnLayout {
                        anchors.fill: parent
                        anchors.margins: 14
                        spacing: 8

                        StyledText {
                            text: Translation.tr("Top Apps") + " · " + ActivityWatch.rangeLabel
                            font.pixelSize: Appearance.font.pixelSize.normal
                            font.bold: true
                            color: Appearance.colors.colOnLayer1
                        }

                        Flickable {
                            Layout.fillWidth: true
                            Layout.fillHeight: true
                            clip: true
                            contentHeight: appsColumn.implicitHeight
                            ScrollBar.vertical: ScrollBar { policy: ScrollBar.AsNeeded }

                            ColumnLayout {
                                id: appsColumn
                                width: parent.width
                                spacing: 6

                                Repeater {
                                    model: Object.keys(ActivityWatch.todayStats)
                                           .filter(k => k.toLowerCase().indexOf(root.searchQuery) >= 0)
                                           .sort((a, b) => ActivityWatch.todayStats[b] - ActivityWatch.todayStats[a])
                                           .slice(0, 12)
                                    delegate: Item {
                                        id: appRow
                                        required property var modelData
                                        property bool rowHovered: false
                                        Layout.fillWidth: true
                                        Layout.preferredHeight: 48

                                        ColumnLayout {
                                            anchors.fill: parent
                                            spacing: 6
                                            RowLayout {
                                                Layout.fillWidth: true
                                                Layout.preferredHeight: 24
                                                StyledText {
                                                    Layout.fillWidth: true
                                                    Layout.preferredHeight: 20
                                                    text: appRow.modelData
                                                    font.pixelSize: Appearance.font.pixelSize.small
                                                    font.bold: appRow.rowHovered
                                                    color: appRow.rowHovered ? Appearance.colors.colPrimary : Appearance.colors.colOnLayer1
                                                    elide: Text.ElideRight
                                                }
                                                StyledText {
                                                    Layout.preferredHeight: 20
                                                    font.pixelSize: Appearance.font.pixelSize.smaller
                                                    color: Appearance.colors.colSubtext
                                                    text: ActivityWatch.formatDuration(ActivityWatch.todayStats[appRow.modelData])
                                                }
                                            }
                                            Rectangle {
                                                Layout.fillWidth: true
                                                Layout.preferredHeight: 4
                                                radius: 2
                                                color: Appearance.colors.colLayer2
                                                Rectangle {
                                                    anchors.left: parent.left
                                                    anchors.top: parent.top
                                                    anchors.bottom: parent.bottom
                                                    width: parent.width * Math.min(1, ActivityWatch.todayStats[appRow.modelData] / Math.max(1, ActivityWatch.todayTotal))
                                                    radius: 2
                                                    color: Appearance.colors.colPrimary
                                                }
                                            }
                                        }
                                        MouseArea {
                                            anchors.fill: parent
                                            cursorShape: Qt.PointingHandCursor
                                            hoverEnabled: true
                                            onEntered: appRow.rowHovered = true
                                            onExited: appRow.rowHovered = false
                                            onClicked: root.openApp(appRow.modelData)
                                        }
                                    }
                                }
                            }
                        }
                    }
                }
            }

            // ── Heatmap + top titles ────────────────────────────────────────
            RowLayout {
                Layout.fillWidth: true
                Layout.preferredHeight: 220
                Layout.minimumHeight: 220
                Layout.maximumHeight: 220
                spacing: 14

                Rectangle {
                    Layout.fillWidth: true
                    Layout.fillHeight: true
                    radius: Appearance.rounding.small
                    color: Appearance.colors.colLayer1

                    ColumnLayout {
                        anchors.fill: parent
                        anchors.margins: 12
                        spacing: 8
                        StyledText {
                            Layout.preferredHeight: 24
                            text: Translation.tr("Activity heatmap") + " · " + ActivityWatch.rangeLabel
                            font.pixelSize: Appearance.font.pixelSize.normal
                            font.bold: true
                            color: Appearance.colors.colOnLayer1
                        }
                        RowLayout {
                            Layout.fillWidth: true
                            Layout.fillHeight: true
                            spacing: 6

                            // Y axis — weekday rows.
                            ColumnLayout {
                                Layout.preferredWidth: 34
                                Layout.fillHeight: true
                                spacing: 0
                                Repeater {
                                    model: root.heatmapDayLabels
                                    delegate: StyledText {
                                        required property var modelData
                                        Layout.fillWidth: true
                                        Layout.fillHeight: true
                                        horizontalAlignment: Text.AlignRight
                                        verticalAlignment: Text.AlignVCenter
                                        text: modelData
                                        font.pixelSize: Appearance.font.pixelSize.smaller
                                        color: Appearance.colors.colSubtext
                                    }
                                }
                                Item { Layout.preferredHeight: 16 }
                            }

                            ColumnLayout {
                                Layout.fillWidth: true
                                Layout.fillHeight: true
                                spacing: 2
                                Canvas {
                                    id: heatmapCanvas
                                    property string hoverText: ""
                                    Layout.fillWidth: true
                                    Layout.fillHeight: true
                                    Layout.minimumHeight: 70
                                    onPaint: {
                                        const ctx = getContext("2d");
                                        ctx.reset();
                                        const grid = ActivityWatch.heatmap || [];
                                        if (!grid.length) return;
                                        let peak = 1;
                                        for (const row of grid) for (const v of row) if (v > peak) peak = v;
                                        const cw = width / 24, ch = height / 7;
                                        for (let d = 0; d < 7; d++) {
                                            for (let h = 0; h < 24; h++) {
                                                const v = grid[d][h] || 0;
                                                ctx.fillStyle = "#42a5f5";
                                                ctx.globalAlpha = v > 0 ? 0.15 + 0.85 * Math.min(1, v / peak) : 0.06;
                                                ctx.fillRect(h * cw + 1, d * ch + 1, cw - 2, ch - 2);
                                            }
                                        }
                                        ctx.globalAlpha = 1;
                                    }
                                    Component.onCompleted: heatmapCanvas.requestPaint()
                                    Connections {
                                        target: ActivityWatch
                                        function onHeatmapChanged() { heatmapCanvas.requestPaint() }
                                        function onRangeChanged() { heatmapCanvas.requestPaint() }
                                    }
                                    MouseArea {
                                        id: heatArea
                                        anchors.fill: parent
                                        hoverEnabled: true
                                        onPositionChanged: {
                                            const grid = ActivityWatch.heatmap || [];
                                            if (!grid.length) return;
                                            const day = Math.min(6, Math.max(0, Math.floor(mouse.y / (height / 7))));
                                            const hour = Math.min(23, Math.max(0, Math.floor(mouse.x / (width / 24))));
                                            heatmapCanvas.hoverText = root.heatmapDayLabels[day] + " " + String(hour).padStart(2, "0") + ":00 — " +
                                                ActivityWatch.formatDuration(grid[day][hour] || 0);
                                        }
                                        onExited: heatmapCanvas.hoverText = ""
                                        StyledToolTip {
                                            extraVisibleCondition: heatArea.containsMouse && heatmapCanvas.hoverText.length > 0
                                            text: heatmapCanvas.hoverText
                                        }
                                    }
                                }

                                // X axis — hours, aligned to 4-hour boundaries.
                                Row {
                                    Layout.fillWidth: true
                                    Layout.preferredHeight: 16
                                    Repeater {
                                        model: root.heatmapHourLabels
                                        delegate: StyledText {
                                            required property var modelData
                                            width: parent.width / root.heatmapHourLabels.length
                                            horizontalAlignment: Text.AlignLeft
                                            verticalAlignment: Text.AlignVCenter
                                            text: modelData
                                            font.pixelSize: Appearance.font.pixelSize.smaller
                                            color: Appearance.colors.colSubtext
                                        }
                                    }
                                }
                            }
                        }
                        StyledText {
                            Layout.preferredHeight: 18
                            text: Translation.tr("Darker = more active") + " · " +
                                  Translation.tr("peak") + " " + ActivityWatch.axisDuration(ActivityWatch.heatmapMax)
                            font.pixelSize: Appearance.font.pixelSize.smaller
                            color: Appearance.colors.colSubtext
                        }
                    }
                }

                Rectangle {
                    Layout.fillWidth: true
                    Layout.fillHeight: true
                    radius: Appearance.rounding.small
                    color: Appearance.colors.colLayer1

                    ColumnLayout {
                        anchors.fill: parent
                        anchors.margins: 14
                        spacing: 10
                        StyledText {
                            Layout.preferredHeight: 24
                            text: Translation.tr("Top Window Titles") + " · " + ActivityWatch.rangeLabel
                            font.pixelSize: Appearance.font.pixelSize.normal
                            font.bold: true
                            color: Appearance.colors.colOnLayer1
                        }
                        Flickable {
                            Layout.fillWidth: true
                            Layout.fillHeight: true
                            clip: true
                            contentHeight: titlesColumn.implicitHeight
                            ScrollBar.vertical: ScrollBar { policy: ScrollBar.AsNeeded }
                            ColumnLayout {
                                id: titlesColumn
                                width: parent.width
                                spacing: 4
                                Repeater {
                                    model: Object.keys(ActivityWatch.titleStats)
                                           .filter(k => k.toLowerCase().indexOf(root.searchQuery) >= 0)
                                           .sort((a, b) => ActivityWatch.titleStats[b] - ActivityWatch.titleStats[a])
                                           .slice(0, 8)
                                    delegate: RowLayout {
                                        required property var modelData
                                        Layout.fillWidth: true
                                        StyledText {
                                            Layout.fillWidth: true
                                            text: "• " + modelData
                                            font.pixelSize: Appearance.font.pixelSize.smaller
                                            color: Appearance.colors.colOnLayer1
                                            elide: Text.ElideRight
                                        }
                                        StyledText {
                                            font.pixelSize: Appearance.font.pixelSize.smaller
                                            color: Appearance.colors.colSubtext
                                            text: ActivityWatch.formatDuration(ActivityWatch.titleStats[modelData])
                                        }
                                    }
                                }
                            }
                        }
                    }
                }
            }

        }

        // ── Drill-down overlay ──────────────────────────────────────────────
        Rectangle {
            anchors.fill: parent
            visible: root.selectedType.length > 0
            z: 10
            radius: Appearance.rounding.windowRounding
            color: Appearance.m3colors.m3surfaceContainer

            ColumnLayout {
                anchors.fill: parent
                anchors.margins: 24
                spacing: 14

                RowLayout {
                    Layout.fillWidth: true
                    RippleButton {
                        implicitHeight: 32
                        implicitWidth: 80
                        colBackground: Appearance.colors.colLayer2
                        colBackgroundHover: Appearance.colors.colLayer2Hover
                        colRipple: Appearance.colors.colLayer2Active
                        contentItem: StyledText {
                            anchors.centerIn: parent
                            text: Translation.tr("← Back")
                            font.pixelSize: Appearance.font.pixelSize.smaller
                            color: Appearance.colors.colOnLayer2
                        }
                        onClicked: root.closeDrilldown()
                    }
                    StyledText {
                        Layout.fillWidth: true
                        text: (root.selectedType === "app" ? Translation.tr("App") : Translation.tr("Category")) +
                              ": " + root.selectedValue + " · " + ActivityWatch.rangeLabel
                        font.pixelSize: Appearance.font.pixelSize.title
                        font.bold: true
                        color: Appearance.m3colors.m3onSurface
                        elide: Text.ElideRight
                    }
                }

                Rectangle {
                    Layout.fillWidth: true
                    Layout.preferredHeight: 190
                    radius: Appearance.rounding.small
                    color: Appearance.colors.colLayer1
                    ColumnLayout {
                        anchors.fill: parent
                        anchors.margins: 14
                        spacing: 8
                        StyledText {
                            text: ActivityWatch.timelineTitle
                            font.pixelSize: Appearance.font.pixelSize.normal
                            font.bold: true
                            color: Appearance.colors.colOnLayer1
                        }
                        RowLayout {
                            Layout.fillWidth: true
                            Layout.fillHeight: true
                            spacing: 8
                            ColumnLayout {
                                Layout.preferredWidth: 42
                                Layout.fillHeight: true
                                spacing: 0
                                Repeater {
                                    model: [1, 0.6666667, 0.3333333, 0]
                                    delegate: StyledText {
                                        required property var modelData
                                        Layout.fillWidth: true
                                        Layout.fillHeight: true
                                        horizontalAlignment: Text.AlignRight
                                        verticalAlignment: Text.AlignVCenter
                                        text: ActivityWatch.axisDuration(modelData * root.drillAxisMax)
                                        font.pixelSize: Appearance.font.pixelSize.smaller
                                        color: Appearance.colors.colSubtext
                                    }
                                }
                            }
                            ColumnLayout {
                                Layout.fillWidth: true
                                Layout.fillHeight: true
                                spacing: 4
                                Row {
                                    Layout.fillWidth: true
                                    Layout.fillHeight: true
                                    spacing: 2
                                    Repeater {
                                        model: root.filteredTimeline.buckets
                                        delegate: Rectangle {
                                            required property var modelData
                                            required property int index
                                            width: Math.max(1, parent.width / root.filteredTimeline.buckets.length - 2)
                                            height: Math.max(2, parent.height * Math.min(1, modelData / root.drillAxisMax))
                                            anchors.bottom: parent.bottom
                                            radius: 2
                                            color: Appearance.colors.colPrimary
                                            opacity: 0.4 + 0.6 * Math.min(1, modelData / root.drillAxisMax)
                                            MouseArea {
                                                id: drillBarHover
                                                anchors.fill: parent
                                                anchors.topMargin: -10
                                                hoverEnabled: true
                                            }
                                            StyledToolTip {
                                                extraVisibleCondition: drillBarHover.containsMouse
                                                text: (root.filteredTimeline.labels[index] || "") + " — " +
                                                      ActivityWatch.formatDuration(modelData)
                                            }
                                        }
                                    }
                                }
                                Row {
                                    Layout.fillWidth: true
                                    Layout.preferredHeight: 16
                                    Repeater {
                                        model: root.axisLabelSet(root.filteredTimeline.labels)
                                        delegate: StyledText {
                                            required property var modelData
                                            width: parent.width / root.axisLabelSet(root.filteredTimeline.labels).length
                                            horizontalAlignment: Text.AlignHCenter
                                            verticalAlignment: Text.AlignVCenter
                                            text: modelData
                                            font.pixelSize: Appearance.font.pixelSize.smaller
                                            color: Appearance.colors.colSubtext
                                            elide: Text.ElideRight
                                        }
                                    }
                                }
                            }
                        }
                    }
                }

                RowLayout {
                    Layout.fillWidth: true
                    Layout.fillHeight: true
                    spacing: 14
                    Rectangle {
                        Layout.fillWidth: true
                        Layout.fillHeight: true
                        radius: Appearance.rounding.small
                        color: Appearance.colors.colLayer1
                        ColumnLayout {
                            anchors.fill: parent
                            anchors.margins: 14
                            spacing: 8
                            StyledText {
                                text: Translation.tr("Active time") + ": " +
                                      ActivityWatch.formatDuration(root.filteredEvents.reduce(function (a, e) { return a + e.duration; }, 0))
                                font.pixelSize: Appearance.font.pixelSize.normal
                                color: Appearance.colors.colOnLayer1
                            }
                            StyledText {
                                text: root.filteredEvents.length + " " + Translation.tr("events")
                                font.pixelSize: Appearance.font.pixelSize.small
                                color: Appearance.colors.colSubtext
                            }
                        }
                    }
                    Rectangle {
                        Layout.fillWidth: true
                        Layout.fillHeight: true
                        radius: Appearance.rounding.small
                        color: Appearance.colors.colLayer1
                        ColumnLayout {
                            anchors.fill: parent
                            anchors.margins: 14
                            spacing: 4
                            StyledText {
                                text: Translation.tr("Top titles")
                                font.pixelSize: Appearance.font.pixelSize.normal
                                font.bold: true
                                color: Appearance.colors.colOnLayer1
                            }
                            Flickable {
                                Layout.fillWidth: true
                                Layout.fillHeight: true
                                clip: true
                                contentHeight: drillTitles.implicitHeight
                                ScrollBar.vertical: ScrollBar { policy: ScrollBar.AsNeeded }
                                ColumnLayout {
                                    id: drillTitles
                                    width: parent.width
                                    Repeater {
                                        model: Object.keys(root.filteredTitles)
                                               .sort((a, b) => root.filteredTitles[b] - root.filteredTitles[a])
                                               .slice(0, 12)
                                        delegate: RowLayout {
                                            required property var modelData
                                            Layout.fillWidth: true
                                            StyledText {
                                                Layout.fillWidth: true
                                                text: "• " + modelData
                                                font.pixelSize: Appearance.font.pixelSize.smaller
                                                color: Appearance.colors.colOnLayer1
                                                elide: Text.ElideRight
                                            }
                                            StyledText {
                                                font.pixelSize: Appearance.font.pixelSize.smaller
                                                color: Appearance.colors.colSubtext
                                                text: ActivityWatch.formatDuration(root.filteredTitles[modelData])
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

        // ── Category editor overlay ─────────────────────────────────────────
        Rectangle {
            anchors.fill: parent
            visible: root.showCategoryEditor
            z: 11
            radius: Appearance.rounding.windowRounding
            color: Appearance.m3colors.m3surfaceContainer
            ColumnLayout {
                anchors.fill: parent
                anchors.margins: 24
                spacing: 12
                StyledText {
                    text: Translation.tr("Edit category rules") + " · " + Translation.tr("comma-separated app names")
                    font.pixelSize: Appearance.font.pixelSize.title
                    font.bold: true
                    color: Appearance.m3colors.m3onSurface
                }
                Flickable {
                    Layout.fillWidth: true
                    Layout.fillHeight: true
                    clip: true
                    contentHeight: editorColumn.implicitHeight
                    ScrollBar.vertical: ScrollBar { policy: ScrollBar.AsNeeded }
                    ColumnLayout {
                        id: editorColumn
                        width: parent.width
                        spacing: 8
                        Repeater {
                            id: categoryEditorRepeater
                            model: Object.keys(ActivityWatch.categories)
                            delegate: RowLayout {
                                required property var modelData
                                Layout.fillWidth: true
                                StyledText {
                                    Layout.preferredWidth: 90
                                    text: modelData
                                    font.pixelSize: Appearance.font.pixelSize.small
                                    color: Appearance.colors.colOnLayer1
                                }
                                Rectangle {
                                    Layout.fillWidth: true
                                    implicitHeight: 30
                                    radius: Appearance.rounding.verysmall
                                    color: Appearance.colors.colLayer1
                                    StyledTextInput {
                                        anchors.fill: parent
                                        anchors.margins: 6
                                        text: (ActivityWatch.categories[modelData] || []).join(", ")
                                    }
                                }
                            }
                        }
                    }
                }
                RowLayout {
                    Layout.fillWidth: true
                    Item { Layout.fillWidth: true }
                    RippleButton {
                        implicitHeight: 32
                        implicitWidth: 80
                        colBackground: Appearance.colors.colLayer2
                        colBackgroundHover: Appearance.colors.colLayer2Hover
                        colRipple: Appearance.colors.colLayer2Active
                        contentItem: StyledText {
                            anchors.centerIn: parent
                            text: Translation.tr("Cancel")
                            font.pixelSize: Appearance.font.pixelSize.smaller
                            color: Appearance.colors.colOnLayer2
                        }
                        onClicked: root.showCategoryEditor = false
                    }
                    RippleButton {
                        implicitHeight: 32
                        implicitWidth: 80
                        colBackground: Appearance.colors.colSecondaryContainer
                        colBackgroundHover: Appearance.colors.colSecondaryContainerHover
                        colRipple: Appearance.colors.colSecondaryContainerActive
                        contentItem: StyledText {
                            anchors.centerIn: parent
                            text: Translation.tr("Save")
                            font.pixelSize: Appearance.font.pixelSize.smaller
                            color: Appearance.colors.colOnSecondaryContainer
                        }
                        onClicked: {
                            const rules = {};
                            for (let i = 0; i < categoryEditorRepeater.count; i++) {
                                const item = categoryEditorRepeater.itemAt(i);
                                rules[Object.keys(ActivityWatch.categories)[i]] = item.text.split(",");
                            }
                            ActivityWatch.saveCategoryRules(rules);
                            root.showCategoryEditor = false;
                        }
                    }
                }
            }
        }

        // ── OpenCode usage view ─────────────────────────────────────────────
        Bar.OpenCodeUsagePanel {
            anchors.fill: parent
            z: 20
            visible: root.mode === "usage"
            onBackRequested: root.mode = "activity"
        }

        // ── Reusable summary card component ───────────────────────────────
        component SummaryCard: Rectangle {
            id: card
            required property string icon
            required property string label
            required property string value
            required property color accent
            radius: Appearance.rounding.small
            color: Appearance.colors.colLayer1

            RowLayout {
                anchors.fill: parent
                anchors.margins: 12
                spacing: 8

                MaterialSymbol {
                    text: card.icon
                    iconSize: Appearance.font.pixelSize.huge
                    color: card.accent
                }
                ColumnLayout {
                    Layout.fillWidth: true
                    spacing: 6
                    StyledText {
                        Layout.fillWidth: true
                        Layout.preferredHeight: 16
                        text: card.label
                        font.pixelSize: Appearance.font.pixelSize.smaller
                        color: Appearance.colors.colSubtext
                        elide: Text.ElideRight
                    }
                    StyledText {
                        Layout.fillWidth: true
                        Layout.preferredHeight: 24
                        text: card.value
                        font.pixelSize: Appearance.font.pixelSize.larger
                        font.bold: true
                        color: Appearance.m3colors.m3onSurface
                        elide: Text.ElideRight
                    }
                }
            }
        }
        }
    }

    // Allows keyboard/CLI opening, e.g. `qs ipc call activitywatch usage`.
    IpcHandler {
        target: "activitywatch"
        function open(): void { GlobalStates.activityWatchReportOpen = true }
        function close(): void { GlobalStates.activityWatchReportOpen = false }
        function activity(): void {
            root.mode = "activity";
            GlobalStates.activityWatchReportOpen = true
        }
        function usage(): void {
            root.mode = "usage";
            GlobalStates.activityWatchReportOpen = true
        }
    }
}
