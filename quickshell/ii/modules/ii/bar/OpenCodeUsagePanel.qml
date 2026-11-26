import qs
import qs.modules.common
import qs.modules.common.widgets
import qs.services
import QtQuick
import QtQuick.Controls
import QtQuick.Layouts

/**
 * OpenCode efficiency view, embedded in the ActivityWatch report panel.
 * Reads OpenCodeUsage (local DB aggregates + session-stats API) only.
 */
Rectangle {
    id: root

    signal backRequested()

    // Distinct, theme-matched accents for the token composition stack. Avoid
    // Qt.lighter() here: the shell's light neutral tokens wash out to white.
    readonly property var tokenColors: [
        Appearance.colors.colPrimary,
        Appearance.colors.colTertiary,
        Appearance.colors.colOnSurfaceVariant,
        Appearance.colors.colSecondaryContainer,
        Appearance.colors.colError
    ]

    radius: Appearance.rounding.windowRounding
    color: Appearance.m3colors.m3surfaceContainer
    border.width: 1
    border.color: Appearance.colors.colLayer0Border

    ColumnLayout {
        anchors.fill: parent
        anchors.margins: 28
        spacing: 16

        RowLayout {
            Layout.fillWidth: true
            MaterialSymbol {
                text: "smart_toy"
                iconSize: Appearance.font.pixelSize.huge
                color: Appearance.colors.colPrimary
            }
            ColumnLayout {
                Layout.fillWidth: true
                spacing: 6
                StyledText {
                    Layout.fillWidth: true
                    Layout.preferredHeight: 24
                    text: Translation.tr("OpenCode Usage") + " · " + OpenCodeUsage.periodLabel
                    font.pixelSize: Appearance.font.pixelSize.title
                    font.bold: true
                    color: Appearance.m3colors.m3onSurface
                }
                StyledText {
                    Layout.fillWidth: true
                    Layout.preferredHeight: 18
                    text: OpenCodeUsage.lastUpdated
                          ? Translation.tr("Live · refreshes every 60s")
                          : Translation.tr("Loading…")
                    font.pixelSize: Appearance.font.pixelSize.small
                    color: Appearance.colors.colSubtext
                    MouseArea {
                        id: updatedArea
                        anchors.fill: parent
                        hoverEnabled: true
                        StyledToolTip {
                            extraVisibleCondition: updatedArea.containsMouse && OpenCodeUsage.lastUpdated.length > 0
                            text: Translation.tr("Last update:") + " " + OpenCodeUsage.lastUpdated
                        }
                    }
                }
            }
            RippleButton {
                implicitHeight: 34
                implicitWidth: 90
                colBackground: Appearance.colors.colLayer2
                colBackgroundHover: Appearance.colors.colLayer2Hover
                colRipple: Appearance.colors.colLayer2Active
                contentItem: StyledText {
                    anchors.centerIn: parent
                    text: Translation.tr("← Activity")
                    font.pixelSize: Appearance.font.pixelSize.small
                    color: Appearance.colors.colOnLayer2
                }
                onClicked: root.backRequested()
            }
        }

        // ── Period division ────────────────────────────────────────────────
        RowLayout {
            Layout.fillWidth: true
            spacing: 8
            Repeater {
                model: [
                    { id: "daily", label: Translation.tr("Daily") },
                    { id: "weekly", label: Translation.tr("Weekly") },
                    { id: "monthly", label: Translation.tr("Monthly") }
                ]
                delegate: RippleButton {
                    required property var modelData
                    implicitHeight: 32
                    implicitWidth: 100
                    colBackground: OpenCodeUsage.period === modelData.id
                                   ? Appearance.colors.colSecondaryContainer
                                   : Appearance.colors.colLayer2
                    colBackgroundHover: Appearance.colors.colLayer2Hover
                    colRipple: Appearance.colors.colLayer2Active
                    contentItem: StyledText {
                        anchors.centerIn: parent
                        text: modelData.label
                        font.pixelSize: Appearance.font.pixelSize.small
                        color: OpenCodeUsage.period === modelData.id
                               ? Appearance.colors.colOnSecondaryContainer
                               : Appearance.colors.colOnLayer2
                    }
                    onClicked: OpenCodeUsage.setPeriod(modelData.id)
                }
            }
            Item { Layout.fillWidth: true }
            StyledText {
                Layout.fillWidth: true
                horizontalAlignment: Text.AlignRight
                text: Translation.tr("Token target") + ": " +
                      OpenCodeUsage.formatTokens(OpenCodeUsage.tokenBudget) +
                      (OpenCodeUsage.tokenBudgetCustom ? "" : " (" + Translation.tr("auto") + ")")
                font.pixelSize: Appearance.font.pixelSize.small
                color: Appearance.colors.colSubtext
            }
        }

        Flickable {
            Layout.fillWidth: true
            Layout.fillHeight: true
            clip: true
            contentHeight: contentColumn.implicitHeight
            ScrollBar.vertical: ScrollBar { policy: ScrollBar.AsNeeded }

            ColumnLayout {
                id: contentColumn
                width: parent.width
                spacing: 16

                // ── Goals ──────────────────────────────────────────────────
                StyledText {
                    text: Translation.tr("Goals · current") + " " + OpenCodeUsage.periodLabel.toLowerCase() +
                          " " + Translation.tr("vs target")
                    font.pixelSize: Appearance.font.pixelSize.normal
                    font.bold: true
                    color: Appearance.colors.colOnLayer1
                }

                GridLayout {
                    Layout.fillWidth: true
                    columns: 2
                    rowSpacing: 12
                    columnSpacing: 14

                    GoalCard {
                        Layout.fillWidth: true
                        met: OpenCodeUsage.tokenGoalMet
                        label: Translation.tr("Total tokens") + " · " + OpenCodeUsage.periodLabel
                        value: OpenCodeUsage.formatTokens(OpenCodeUsage.periodTotal)
                        detail: Translation.tr("Target ≤") + " " + OpenCodeUsage.formatTokens(OpenCodeUsage.periodBudget) +
                                " · " + OpenCodeUsage.trendText(OpenCodeUsage.periodTrend) + " " + Translation.tr("vs previous")
                    }
                    GoalCard {
                        Layout.fillWidth: true
                        met: OpenCodeUsage.costGoalMet
                        label: Translation.tr("Cost") + " · " + OpenCodeUsage.periodLabel
                        value: OpenCodeUsage.formatMoney(OpenCodeUsage.periodCost)
                        detail: Translation.tr("Target ≤") + " " + OpenCodeUsage.formatMoney(OpenCodeUsage.costPeriodBudget) +
                                " · " + OpenCodeUsage.trendText(OpenCodeUsage.periodCostTrend) + " " + Translation.tr("vs previous")
                    }
                    GoalCard {
                        Layout.fillWidth: true
                        met: OpenCodeUsage.cacheGoalMet
                        label: Translation.tr("Cache hit rate")
                        value: Math.round(OpenCodeUsage.cacheHitRate * 100) + "%"
                        detail: Translation.tr("Target ≥") + " " + Math.round(OpenCodeUsage.cacheTarget * 100) + "%" +
                                " · " + OpenCodeUsage.formatTokens(OpenCodeUsage.cacheRead) + " " + Translation.tr("cache read")
                    }
                    GoalCard {
                        Layout.fillWidth: true
                        met: OpenCodeUsage.toolGoalMet
                        label: Translation.tr("Tool success rate")
                        value: Math.round(OpenCodeUsage.toolSuccessRate * 100) + "%"
                        detail: Translation.tr("Target ≥") + " " + Math.round(OpenCodeUsage.toolTarget * 100) + "%" +
                                " · " + OpenCodeUsage.toolSucceeded + "/" + OpenCodeUsage.toolCalls + " " + Translation.tr("calls")
                    }
                }

                StyledText {
                    Layout.fillWidth: true
                    wrapMode: Text.WordWrap
                    text: Translation.tr("Total tokens include input, output, reasoning and cache reads/writes. The goal compares each period with its target and the previous period; efficiency details below still use fresh tokens.")
                    font.pixelSize: Appearance.font.pixelSize.small
                    color: Appearance.colors.colSubtext
                }

                // ── Period chart ───────────────────────────────────────────
                Rectangle {
                    Layout.fillWidth: true
                    Layout.preferredHeight: 210
                    radius: Appearance.rounding.small
                    color: Appearance.colors.colLayer1

                    ColumnLayout {
                        anchors.fill: parent
                        anchors.margins: 14
                        spacing: 8
                        StyledText {
                            text: OpenCodeUsage.period === "daily"
                                  ? Translation.tr("Tokens per hour") + " · " + Translation.tr("Today")
                                  : Translation.tr("Total tokens per") + " " + OpenCodeUsage.periodLabel.toLowerCase() +
                                    " · " + OpenCodeUsage.periodSeries.length + " " + Translation.tr("periods")
                            font.pixelSize: Appearance.font.pixelSize.normal
                            font.bold: true
                            color: Appearance.colors.colOnLayer1
                        }
                        RowLayout {
                            Layout.fillWidth: true
                            Layout.fillHeight: true
                            spacing: 8

                            ColumnLayout {
                                Layout.preferredWidth: 52
                                Layout.fillHeight: true
                                spacing: 0
                                Repeater {
                                    model: [4, 3, 2, 1, 0]
                                    delegate: StyledText {
                                        required property var modelData
                                        Layout.fillWidth: true
                                        Layout.fillHeight: true
                                        horizontalAlignment: Text.AlignRight
                                        verticalAlignment: Text.AlignVCenter
                                        text: OpenCodeUsage.formatTokens(modelData * OpenCodeUsage.chartAxisStep)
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
                                        model: OpenCodeUsage.chartSeries
                                        delegate: Rectangle {
                                            required property var modelData
                                            required property int index
                                            width: Math.max(1, parent.width / OpenCodeUsage.chartSeries.length - 2)
                                            height: Math.max(2, parent.height * Math.min(1, (modelData.total || 0) / OpenCodeUsage.chartAxisMax))
                                            anchors.bottom: parent.bottom
                                            radius: 2
                                            color: (modelData.total || 0) > OpenCodeUsage.chartBudget
                                                   ? "#ef5350" : Appearance.colors.colPrimary
                                            opacity: (OpenCodeUsage.period !== "daily" &&
                                                      index === OpenCodeUsage.chartSeries.length - 1) ? 1 : 0.85
                                            MouseArea {
                                                id: usageBarHover
                                                anchors.fill: parent
                                                anchors.topMargin: -10
                                                hoverEnabled: true
                                            }
                                            StyledToolTip {
                                                extraVisibleCondition: usageBarHover.containsMouse
                                                text: (modelData.label || modelData.date || "") + " — " +
                                                      OpenCodeUsage.formatTokens(modelData.total) + " " + Translation.tr("total") + " · " +
                                                      modelData.replies + " " + Translation.tr("replies")
                                            }
                                        }
                                    }
                                }
                                Row {
                                    Layout.fillWidth: true
                                    Layout.preferredHeight: 16
                                    Repeater {
                                        model: OpenCodeUsage.chartLabels
                                        delegate: StyledText {
                                            required property var modelData
                                            width: parent.width / OpenCodeUsage.chartLabels.length
                                            horizontalAlignment: Text.AlignHCenter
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
                            text: OpenCodeUsage.period === "daily"
                                  ? Translation.tr("red = over hourly share of target")
                                  : Translation.tr("red = over period target")
                            font.pixelSize: Appearance.font.pixelSize.small
                            color: Appearance.colors.colSubtext
                        }
                    }
                }

                // ── Period heatmap ─────────────────────────────────────────
                Rectangle {
                    Layout.fillWidth: true
                    Layout.preferredHeight: 260
                    radius: Appearance.rounding.small
                    color: Appearance.colors.colLayer1

                    ColumnLayout {
                        anchors.fill: parent
                        anchors.margins: 14
                        spacing: 8
                        StyledText {
                            text: Translation.tr("Token heatmap") + " · " + OpenCodeUsage.periodLabel
                            font.pixelSize: Appearance.font.pixelSize.normal
                            font.bold: true
                            color: Appearance.colors.colOnLayer1
                        }
                        RowLayout {
                            Layout.fillWidth: true
                            Layout.fillHeight: true
                            spacing: 6
                            ColumnLayout {
                                Layout.preferredWidth: 40
                                Layout.fillHeight: true
                                spacing: 0
                                Repeater {
                                    model: OpenCodeUsage.heatmapRowLabels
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
                                    id: usageHeatmap
                                    property string hoverText: ""
                                    Layout.fillWidth: true
                                    Layout.fillHeight: true
                                    Layout.minimumHeight: 80
                                    onPaint: {
                                        const ctx = getContext("2d");
                                        ctx.reset();
                                        const grid = OpenCodeUsage.heatmapMatrix || [];
                                        if (!grid.length || !grid[0].length) return;
                                        const rows = grid.length, cols = grid[0].length;
                                        let peak = 1;
                                        for (const r of grid) for (const v of r) if ((v || 0) > peak) peak = v;
                                        const cw = width / cols, ch = height / rows;
                                        for (let r = 0; r < rows; r++) {
                                            for (let c = 0; c < cols; c++) {
                                                const v = grid[r][c] || 0;
                                                ctx.fillStyle = "#42a5f5";
                                                ctx.globalAlpha = v > 0 ? 0.15 + 0.85 * Math.min(1, v / peak) : 0.06;
                                                ctx.fillRect(c * cw + 1, r * ch + 1, cw - 2, ch - 2);
                                            }
                                        }
                                        ctx.globalAlpha = 1;
                                    }
                                    Component.onCompleted: usageHeatmap.requestPaint()
                                    Connections {
                                        target: OpenCodeUsage
                                        function onPeriodChanged() { usageHeatmap.requestPaint() }
                                        function onHourlyChanged() { usageHeatmap.requestPaint() }
                                        function onWeekdayWeeksChanged() { usageHeatmap.requestPaint() }
                                        function onDayMonthsChanged() { usageHeatmap.requestPaint() }
                                    }
                                    MouseArea {
                                        id: usageHeatArea
                                        anchors.fill: parent
                                        hoverEnabled: true
                                        onPositionChanged: mouse => {
                                            const grid = OpenCodeUsage.heatmapMatrix || [];
                                            if (!grid.length || !grid[0].length) return;
                                            const rows = grid.length, cols = grid[0].length;
                                            const r = Math.min(rows - 1, Math.max(0, Math.floor(mouse.y / (height / rows))));
                                            const c = Math.min(cols - 1, Math.max(0, Math.floor(mouse.x / (width / cols))));
                                            usageHeatmap.hoverText = (OpenCodeUsage.heatmapRowLabels[r] || "") + " · " +
                                                (OpenCodeUsage.heatmapColLabels[c] || "") + " — " +
                                                OpenCodeUsage.formatTokens(grid[r][c] || 0);
                                        }
                                        onExited: usageHeatmap.hoverText = ""
                                        StyledToolTip {
                                            extraVisibleCondition: usageHeatArea.containsMouse && usageHeatmap.hoverText.length > 0
                                            text: usageHeatmap.hoverText
                                        }
                                    }
                                }
                                Row {
                                    Layout.fillWidth: true
                                    Layout.preferredHeight: 16
                                    Repeater {
                                        model: OpenCodeUsage.heatmapColLabels
                                        delegate: StyledText {
                                            required property var modelData
                                            width: parent.width / OpenCodeUsage.heatmapColLabels.length
                                            horizontalAlignment: Text.AlignHCenter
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
                            text: Translation.tr("Darker = more tokens") + " · " +
                                  Translation.tr("peak") + " " + OpenCodeUsage.formatTokens(OpenCodeUsage.heatmapPeak)
                            font.pixelSize: Appearance.font.pixelSize.small
                            color: Appearance.colors.colSubtext
                        }
                    }
                }

                // ── Efficiency metrics ──────────────────────────────────────
                GridLayout {
                    Layout.fillWidth: true
                    columns: 3
                    rowSpacing: 12
                    columnSpacing: 14
                    MetricCard { Layout.fillWidth: true; Layout.preferredHeight: 92; label: "Total tokens (all time)"; value: OpenCodeUsage.formatTokens(OpenCodeUsage.totalTokens) }
                    MetricCard { Layout.fillWidth: true; Layout.preferredHeight: 92; label: "Fresh tokens / reply"; value: OpenCodeUsage.formatTokens(OpenCodeUsage.freshPerReply) }
                    MetricCard { Layout.fillWidth: true; Layout.preferredHeight: 92; label: "Total sessions"; value: String(OpenCodeUsage.sessions) }
                    MetricCard { Layout.fillWidth: true; Layout.preferredHeight: 92; label: "Total replies"; value: String(OpenCodeUsage.replies) }
                    MetricCard { Layout.fillWidth: true; Layout.preferredHeight: 92; label: "Cache reads"; value: OpenCodeUsage.formatTokens(OpenCodeUsage.cacheRead) }
                    MetricCard { Layout.fillWidth: true; Layout.preferredHeight: 92; label: "Output tokens"; value: OpenCodeUsage.formatTokens(OpenCodeUsage.outputTokens) }
                    MetricCard { Layout.fillWidth: true; Layout.preferredHeight: 92; label: "Total cost"; value: OpenCodeUsage.formatMoney(OpenCodeUsage.cost) }
                }

                // ── Token composition ──────────────────────────────────────
                Rectangle {
                    Layout.fillWidth: true
                    Layout.preferredHeight: 140
                    radius: Appearance.rounding.small
                    color: Appearance.colors.colLayer1
                    ColumnLayout {
                        anchors.fill: parent
                        anchors.margins: 14
                        spacing: 10
                        RowLayout {
                            Layout.fillWidth: true
                            StyledText {
                                text: Translation.tr("Token composition") + " · " + OpenCodeUsage.periodLabel
                                font.pixelSize: Appearance.font.pixelSize.normal
                                font.bold: true
                                color: Appearance.colors.colOnLayer1
                            }
                            Item { Layout.fillWidth: true }
                            StyledText {
                                text: Translation.tr("total") + " " +
                                      OpenCodeUsage.formatTokens(OpenCodeUsage.periodTotal) +
                                      " · " + Translation.tr("fresh") + " " +
                                      OpenCodeUsage.formatTokens(OpenCodeUsage.periodFresh) +
                                      " · " + Translation.tr("cached") + " " +
                                      OpenCodeUsage.formatTokens(OpenCodeUsage.periodCached)
                                font.pixelSize: Appearance.font.pixelSize.small
                                color: Appearance.colors.colSubtext
                            }
                        }
                        Rectangle {
                            Layout.fillWidth: true
                            Layout.preferredHeight: 18
                            radius: 9
                            color: Appearance.colors.colLayer2
                            clip: true
                            Row {
                                anchors.fill: parent
                                Repeater {
                                    model: OpenCodeUsage.tokenComposition
                                    delegate: Rectangle {
                                        required property var modelData
                                        required property int index
                                        property real share: OpenCodeUsage.compositionTotal > 0
                                            ? (modelData.value || 0) / OpenCodeUsage.compositionTotal : 0
                                        property color segmentColor: root.tokenColors[index % 5]
                                        width: OpenCodeUsage.compositionTotal > 0
                                            ? 2 + (parent.width - 10) * share : 0
                                        height: parent.height
                                        color: segmentColor
                                        MouseArea {
                                            id: segmentArea
                                            anchors.fill: parent
                                            hoverEnabled: true
                                            StyledToolTip {
                                                extraVisibleCondition: segmentArea.containsMouse
                                                text: modelData.label + ": " +
                                                      OpenCodeUsage.formatTokens(modelData.value) +
                                                      " (" + OpenCodeUsage.formatPercent(share) + ")"
                                            }
                                        }
                                    }
                                }
                            }
                        }
                        Flow {
                            Layout.fillWidth: true
                            Layout.preferredHeight: 22
                            spacing: 14
                            Repeater {
                                model: OpenCodeUsage.tokenComposition
                                delegate: Row {
                                    required property var modelData
                                    required property int index
                                    spacing: 6
                                    Rectangle {
                                        width: 10
                                        height: 10
                                        anchors.verticalCenter: parent.verticalCenter
                                        radius: 3
                                        color: root.tokenColors[index % 5]
                                    }
                                    StyledText {
                                        text: modelData.label + " " +
                                              OpenCodeUsage.formatTokens(modelData.value)
                                        font.pixelSize: Appearance.font.pixelSize.small
                                        color: Appearance.colors.colSubtext
                                    }
                                }
                            }
                        }
                    }
                }

                // ── Error / 429 ledger ─────────────────────────────────────
                Rectangle {
                    Layout.fillWidth: true
                    Layout.preferredHeight: 236
                    radius: Appearance.rounding.small
                    color: Appearance.colors.colLayer1
                    ColumnLayout {
                        anchors.fill: parent
                        anchors.margins: 14
                        spacing: 8
                        RowLayout {
                            Layout.fillWidth: true
                            StyledText {
                                text: Translation.tr("Error ledger") + " · " +
                                      OpenCodeUsage.errorCount + " / " + OpenCodeUsage.responseCount +
                                      " (" + OpenCodeUsage.formatPercent(OpenCodeUsage.errorRate) + ")"
                                font.pixelSize: Appearance.font.pixelSize.normal
                                font.bold: true
                                color: Appearance.colors.colOnLayer1
                            }
                            Item { Layout.fillWidth: true }
                            StyledText {
                                text: "429 " + OpenCodeUsage.rateLimitErrors +
                                      " · 5xx " + OpenCodeUsage.serverErrors +
                                      " · " + Translation.tr("cooldowns") + " " +
                                      (OpenCodeUsage.errorLedger.cooldowns || 0) +
                                      " · " + Translation.tr("avg wait") + " " +
                                      OpenCodeUsage.formatDuration(OpenCodeUsage.errorLedger.avgWaitMs || 0)
                                font.pixelSize: Appearance.font.pixelSize.small
                                color: Appearance.colors.colSubtext
                            }
                        }
                        Flickable {
                            Layout.fillWidth: true
                            Layout.fillHeight: true
                            clip: true
                            contentHeight: errorRows.implicitHeight
                            ScrollBar.vertical: ScrollBar { policy: ScrollBar.AsNeeded }
                            ColumnLayout {
                                id: errorRows
                                width: parent.width
                                spacing: 4
                                Repeater {
                                    model: OpenCodeUsage.errorRecent
                                    delegate: RowLayout {
                                        required property var modelData
                                        Layout.fillWidth: true
                                        Layout.preferredHeight: 20
                                        Rectangle {
                                            Layout.preferredWidth: 40
                                            Layout.preferredHeight: 18
                                            radius: 4
                                            color: modelData.status >= 500
                                                   ? Appearance.colors.colErrorContainer
                                                   : Appearance.colors.colTertiaryContainer
                                            StyledText {
                                                anchors.centerIn: parent
                                                text: String(modelData.status)
                                                font.pixelSize: Appearance.font.pixelSize.smaller
                                                color: modelData.status >= 500
                                                       ? Appearance.colors.colOnErrorContainer
                                                       : Appearance.colors.colOnTertiaryContainer
                                            }
                                        }
                                        StyledText {
                                            Layout.preferredWidth: 120
                                            text: modelData.provider
                                            font.pixelSize: Appearance.font.pixelSize.small
                                            color: Appearance.colors.colOnLayer1
                                            elide: Text.ElideRight
                                        }
                                        StyledText {
                                            Layout.fillWidth: true
                                            horizontalAlignment: Text.AlignRight
                                            text: String(modelData.at || "").replace("T", " ")
                                            font.pixelSize: Appearance.font.pixelSize.small
                                            color: Appearance.colors.colSubtext
                                            elide: Text.ElideRight
                                        }
                                    }
                                }
                            }
                        }
                    }
                }

                // ── Provider health ────────────────────────────────────────
                Rectangle {
                    Layout.fillWidth: true
                    Layout.preferredHeight: 210
                    radius: Appearance.rounding.small
                    color: Appearance.colors.colLayer1
                    ColumnLayout {
                        anchors.fill: parent
                        anchors.margins: 14
                        spacing: 8
                        RowLayout {
                            Layout.fillWidth: true
                            StyledText {
                                text: Translation.tr("Provider health") + " · " +
                                      OpenCodeUsage.providerHealth.length + " " + Translation.tr("providers")
                                font.pixelSize: Appearance.font.pixelSize.normal
                                font.bold: true
                                color: Appearance.colors.colOnLayer1
                            }
                            Item { Layout.fillWidth: true }
                            StyledText {
                                text: Translation.tr("green healthy · amber degraded · red cooling")
                                font.pixelSize: Appearance.font.pixelSize.small
                                color: Appearance.colors.colSubtext
                            }
                        }
                        Flow {
                            Layout.fillWidth: true
                            Layout.fillHeight: true
                            spacing: 8
                            Repeater {
                                model: OpenCodeUsage.providerHealth
                                delegate: Rectangle {
                                    required property var modelData
                                    width: 168
                                    height: 70
                                    radius: Appearance.rounding.small
                                    property color chipBg: modelData.health === "cooling"
                                        ? Appearance.colors.colErrorContainer
                                        : modelData.health === "degraded"
                                            ? Appearance.colors.colTertiaryContainer
                                            : modelData.health === "healthy"
                                                ? Appearance.colors.colSecondaryContainer
                                                : Appearance.colors.colLayer2
                                    property color chipFg: modelData.health === "cooling"
                                        ? Appearance.colors.colOnErrorContainer
                                        : modelData.health === "degraded"
                                            ? Appearance.colors.colOnTertiaryContainer
                                            : modelData.health === "healthy"
                                                ? Appearance.colors.colOnSecondaryContainer
                                                : Appearance.colors.colOnLayer2
                                    color: chipBg
                                    ColumnLayout {
                                        anchors.fill: parent
                                        anchors.margins: 8
                                        spacing: 2
                                        RowLayout {
                                            Layout.fillWidth: true
                                            StyledText {
                                                Layout.fillWidth: true
                                                text: modelData.name
                                                font.pixelSize: Appearance.font.pixelSize.small
                                                font.bold: true
                                                color: chipFg
                                                elide: Text.ElideRight
                                            }
                                            StyledText {
                                                text: modelData.rpm > 0 ? modelData.rpm + " rpm" : "—"
                                                font.pixelSize: Appearance.font.pixelSize.smaller
                                                color: chipFg
                                            }
                                        }
                                        StyledText {
                                            Layout.fillWidth: true
                                            text: modelData.health === "cooling"
                                                  ? Translation.tr("cooldown") + " " +
                                                    OpenCodeUsage.formatDuration(modelData.cooldownLeftMs)
                                                  : modelData.health + " · " +
                                                    modelData.errors + "/" + modelData.responses + " err"
                                            font.pixelSize: Appearance.font.pixelSize.small
                                            color: chipFg
                                            elide: Text.ElideRight
                                        }
                                        StyledText {
                                            Layout.fillWidth: true
                                            text: "strikes " + modelData.strikes +
                                                  " · ok " + modelData.okStreak +
                                                  (modelData.lastStatus ? " · last " + modelData.lastStatus : "")
                                            font.pixelSize: Appearance.font.pixelSize.smaller
                                            color: chipFg
                                            elide: Text.ElideRight
                                        }
                                    }
                                    MouseArea {
                                        id: providerArea
                                        anchors.fill: parent
                                        hoverEnabled: true
                                        StyledToolTip {
                                            extraVisibleCondition: providerArea.containsMouse
                                            text: modelData.name + " · " + modelData.health +
                                                  "\n" + Translation.tr("requests") + " " + modelData.requests +
                                                  " · " + Translation.tr("errors") + " " + modelData.errors +
                                                  "\n" + Translation.tr("cooldowns") + " " + modelData.cooldownCount +
                                                  " · " + Translation.tr("last") + " " +
                                                  OpenCodeUsage.formatDuration(modelData.lastCooldownMs)
                                        }
                                    }
                                }
                            }
                        }
                    }
                }

                // ── Models ──────────────────────────────────────────────────
                Rectangle {
                    Layout.fillWidth: true
                    Layout.preferredHeight: 200
                    radius: Appearance.rounding.small
                    color: Appearance.colors.colLayer1
                    ColumnLayout {
                        anchors.fill: parent
                        anchors.margins: 14
                        spacing: 8
                        StyledText {
                            text: Translation.tr("Tokens by model")
                            font.pixelSize: Appearance.font.pixelSize.normal
                            font.bold: true
                            color: Appearance.colors.colOnLayer1
                        }
                        Flickable {
                            Layout.fillWidth: true
                            Layout.fillHeight: true
                            clip: true
                            contentHeight: modelsColumn.implicitHeight
                            ScrollBar.vertical: ScrollBar { policy: ScrollBar.AsNeeded }
                            ColumnLayout {
                                id: modelsColumn
                                width: parent.width
                                spacing: 6
                                Repeater {
                                    model: OpenCodeUsage.models.slice(0, 10)
                                    delegate: RowLayout {
                                        required property var modelData
                                        Layout.fillWidth: true
                                        Layout.preferredHeight: 22
                                        StyledText {
                                            Layout.fillWidth: true
                                            text: modelData.model
                                            font.pixelSize: Appearance.font.pixelSize.small
                                            color: Appearance.colors.colOnLayer1
                                            elide: Text.ElideRight
                                        }
                                        StyledText {
                                            text: OpenCodeUsage.formatTokens(modelData.total)
                                            font.pixelSize: Appearance.font.pixelSize.small
                                            color: Appearance.colors.colSubtext
                                        }
                                    }
                                }
                            }
                        }
                    }
                }

                // ── Targets editor ──────────────────────────────────────────
                Rectangle {
                    Layout.fillWidth: true
                    Layout.preferredHeight: 190
                    radius: Appearance.rounding.small
                    color: Appearance.colors.colLayer1
                    ColumnLayout {
                        anchors.fill: parent
                        anchors.margins: 14
                        spacing: 10
                        StyledText {
                            text: Translation.tr("Targets") + " · " +
                                  Translation.tr("active-day average") + " " +
                                  OpenCodeUsage.formatTokens(OpenCodeUsage.activeDayAverage) +
                                  (OpenCodeUsage.tokenBudgetCustom ? " · " + Translation.tr("custom") : " · " + Translation.tr("auto"))
                            font.pixelSize: Appearance.font.pixelSize.normal
                            font.bold: true
                            color: Appearance.colors.colOnLayer1
                        }
                        GridLayout {
                            Layout.fillWidth: true
                            columns: 4
                            columnSpacing: 12
                            ColumnLayout {
                                Layout.fillWidth: true
                                spacing: 4
                                StyledText {
                                    Layout.fillWidth: true
                                    Layout.preferredHeight: 16
                                    text: Translation.tr("Total tokens/day")
                                    font.pixelSize: Appearance.font.pixelSize.small
                                    color: Appearance.colors.colSubtext
                                }
                                ToolbarTextField {
                                    id: freshField
                                    Layout.fillWidth: true
                                    implicitHeight: 32
                                    text: String(Math.round(OpenCodeUsage.tokenBudget))
                                }
                            }
                            ColumnLayout {
                                Layout.fillWidth: true
                                spacing: 4
                                StyledText {
                                    Layout.fillWidth: true
                                    Layout.preferredHeight: 16
                                    text: Translation.tr("Cost/day")
                                    font.pixelSize: Appearance.font.pixelSize.small
                                    color: Appearance.colors.colSubtext
                                }
                                ToolbarTextField {
                                    id: costField
                                    Layout.fillWidth: true
                                    implicitHeight: 32
                                    text: String(OpenCodeUsage.costBudget)
                                }
                            }
                            ColumnLayout {
                                Layout.fillWidth: true
                                spacing: 4
                                StyledText {
                                    Layout.fillWidth: true
                                    Layout.preferredHeight: 16
                                    text: Translation.tr("Cache rate 0–1")
                                    font.pixelSize: Appearance.font.pixelSize.small
                                    color: Appearance.colors.colSubtext
                                }
                                ToolbarTextField {
                                    id: cacheField
                                    Layout.fillWidth: true
                                    implicitHeight: 32
                                    text: String(OpenCodeUsage.cacheTarget)
                                }
                            }
                            ColumnLayout {
                                Layout.fillWidth: true
                                spacing: 4
                                StyledText {
                                    Layout.fillWidth: true
                                    Layout.preferredHeight: 16
                                    text: Translation.tr("Tool rate 0–1")
                                    font.pixelSize: Appearance.font.pixelSize.small
                                    color: Appearance.colors.colSubtext
                                }
                                ToolbarTextField {
                                    id: toolField
                                    Layout.fillWidth: true
                                    implicitHeight: 32
                                    text: String(OpenCodeUsage.toolTarget)
                                }
                            }
                        }
                        RowLayout {
                            Layout.fillWidth: true
                            spacing: 8
                            Item { Layout.fillWidth: true }
                            RippleButton {
                                implicitHeight: 32
                                implicitWidth: 130
                                colBackground: Appearance.colors.colLayer2
                                colBackgroundHover: Appearance.colors.colLayer2Hover
                                colRipple: Appearance.colors.colLayer2Active
                                contentItem: StyledText {
                                    anchors.centerIn: parent
                                    text: Translation.tr("Use average")
                                    font.pixelSize: Appearance.font.pixelSize.small
                                    color: Appearance.colors.colOnLayer2
                                }
                                onClicked: OpenCodeUsage.useAutoTarget()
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
                                    font.pixelSize: Appearance.font.pixelSize.small
                                    color: Appearance.colors.colOnSecondaryContainer
                                }
                                onClicked: OpenCodeUsage.saveGoals(
                                    freshField.text, costField.text, cacheField.text, toolField.text)
                            }
                        }
                    }
                }
            }
        }
    }

    component GoalCard: Rectangle {
        id: goalCard
        required property bool met
        required property string label
        required property string value
        required property string detail
        implicitHeight: 110
        radius: Appearance.rounding.small
        color: Appearance.colors.colLayer1
        border.width: 1
        border.color: goalCard.met ? "#4caf50" : "#ef5350"

        RowLayout {
            anchors.fill: parent
            anchors.margins: 12
            spacing: 10
            MaterialSymbol {
                text: goalCard.met ? "check_circle" : "warning"
                iconSize: Appearance.font.pixelSize.large
                color: goalCard.met ? "#4caf50" : "#ef5350"
            }
            ColumnLayout {
                Layout.fillWidth: true
                spacing: 6
                StyledText {
                    Layout.fillWidth: true
                    Layout.preferredHeight: 16
                    text: goalCard.label
                    font.pixelSize: Appearance.font.pixelSize.small
                    color: Appearance.colors.colSubtext
                    elide: Text.ElideRight
                }
                StyledText {
                    Layout.fillWidth: true
                    Layout.preferredHeight: 24
                    text: goalCard.value
                    font.pixelSize: Appearance.font.pixelSize.larger
                    font.bold: true
                    color: Appearance.m3colors.m3onSurface
                    elide: Text.ElideRight
                }
                StyledText {
                    Layout.fillWidth: true
                    Layout.preferredHeight: 28
                    wrapMode: Text.WordWrap
                    text: goalCard.detail
                    font.pixelSize: Appearance.font.pixelSize.small
                    color: Appearance.colors.colSubtext
                }
            }
        }
    }

    component MetricCard: Rectangle {
        id: metricCard
        required property string label
        required property string value
        implicitHeight: 92
        radius: Appearance.rounding.small
        color: Appearance.colors.colLayer1
        ColumnLayout {
            anchors.fill: parent
            anchors.margins: 12
            spacing: 6
            StyledText {
                Layout.fillWidth: true
                Layout.preferredHeight: 16
                text: metricCard.label
                font.pixelSize: Appearance.font.pixelSize.small
                color: Appearance.colors.colSubtext
                elide: Text.ElideRight
            }
            StyledText {
                Layout.fillWidth: true
                Layout.preferredHeight: 24
                text: metricCard.value
                font.pixelSize: Appearance.font.pixelSize.large
                font.bold: true
                color: Appearance.m3colors.m3onSurface
            }
        }
    }
}
