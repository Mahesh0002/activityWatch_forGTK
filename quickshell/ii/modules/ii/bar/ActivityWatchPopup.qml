import qs
import qs.modules.common
import qs.modules.common.widgets
import qs.services
import QtQuick
import QtQuick.Layouts

/**
 * Rich popout for the ActivityWatch bar indicator.
 * Phase A+B: range selector, summary, timeline, categories, top apps.
 * Full report (click indicator) has titles, comparison, and room for more.
 */
StyledPopup {
    id: root

    // StyledPopup normally closes as soon as the pointer leaves the bar icon,
    // which makes the popup impossible to reach. Keep it alive while the pointer
    // is inside the popup, plus a short grace period for the gap between them.
    property bool popupHovered: false
    property bool hoverGrace: false
    active: !GlobalStates.activityWatchReportOpen &&
            ((hoverTarget && hoverTarget.containsMouse) || popupHovered || hoverGrace)

    ColumnLayout {
        id: content
        anchors.centerIn: parent
        spacing: 8

        // Track hover over the popup itself so it stays open while in use.
        HoverHandler {
            id: popupHover
            target: content.parent || content
            onHoveredChanged: root.popupHovered = hovered
        }

        Timer {
            id: hoverGraceTimer
            interval: 500
            onTriggered: root.hoverGrace = false
        }

        Connections {
            target: GlobalStates
            function onActivityWatchReportOpenChanged() {
                if (GlobalStates.activityWatchReportOpen) {
                    root.popupHovered = false;
                    root.hoverGrace = false;
                    hoverGraceTimer.stop();
                }
            }
        }

        Connections {
            target: hoverTarget
            function onContainsMouseChanged() {
                if (hoverTarget && !hoverTarget.containsMouse && !popupHovered) {
                    root.hoverGrace = true;
                    hoverGraceTimer.restart();
                }
            }
        }

        // ── Header ────────────────────────────────────────────────────────
        StyledPopupHeaderRow {
            icon: "query_stats"
            label: Translation.tr("ActivityWatch") + " · " + ActivityWatch.rangeLabel
        }

        // ── Range selector ────────────────────────────────────────────────
        RowLayout {
            Layout.fillWidth: true
            spacing: 4
            Repeater {
                model: [
                    { id: "today", label: Translation.tr("Today") },
                    { id: "7d", label: "7d" },
                    { id: "30d", label: "30d" }
                ]
                delegate: Rectangle {
                    required property var modelData
                    property bool hovered: false
                    Layout.preferredHeight: 30
                    Layout.preferredWidth: 58
                    radius: Appearance.rounding.verysmall
                    color: ActivityWatch.range === modelData.id
                           ? Appearance.colors.colSecondaryContainer
                           : (hovered ? Appearance.colors.colLayer2Hover : Appearance.colors.colLayer2)
                    StyledText {
                        anchors.centerIn: parent
                        text: modelData.label
                        font.pixelSize: Appearance.font.pixelSize.smaller
                        color: ActivityWatch.range === modelData.id
                               ? Appearance.colors.colOnSecondaryContainer
                               : Appearance.colors.colOnLayer2
                    }
                    MouseArea {
                        id: tabArea
                        anchors.fill: parent
                        hoverEnabled: true
                        onEntered: parent.hovered = true
                        onExited: parent.hovered = false
                        onClicked: ActivityWatch.setRange(modelData.id)
                    }
                }
            }
        }

        // ── Status ────────────────────────────────────────────────────────
        StyledPopupValueRow {
            icon: ActivityWatch.connected ? "link" : "link_off"
            label: Translation.tr("Status:")
            value: !ActivityWatch.connected ? Translation.tr("Offline")
                   : ActivityWatch.isAfk ? Translation.tr("AFK")
                   : ActivityWatch.isStale ? Translation.tr("Stale")
                   : Translation.tr("Tracking")
        }

        // ── Current window ────────────────────────────────────────────────
        StyledPopupValueRow {
            icon: "apps"
            label: Translation.tr("Current:")
            value: ActivityWatch.currentApp || "—"
        }
        StyledText {
            Layout.fillWidth: true
            Layout.maximumWidth: 320
            font.pixelSize: Appearance.font.pixelSize.small
            color: Appearance.colors.colOnSurfaceVariant
            text: ActivityWatch.currentTitle || Translation.tr("No window data")
            elide: Text.ElideRight
        }

        // ── Total / Active / AFK ──────────────────────────────────────────
        StyledPopupValueRow {
            icon: "schedule"
            label: Translation.tr("Total:")
            value: ActivityWatch.formatDuration(ActivityWatch.todayTotal)
        }
        StyledPopupValueRow {
            icon: "bolt"
            label: Translation.tr("Active:")
            value: ActivityWatch.formatDuration(ActivityWatch.activeTotal) +
                   " · " + Math.round(ActivityWatch.focusScore * 100) + "% of tracked"
        }
        StyledPopupValueRow {
            icon: "bedtime"
            label: Translation.tr("AFK:")
            value: ActivityWatch.formatDuration(ActivityWatch.afkTotal)
        }

        // ── Mini timeline (24 bars) ───────────────────────────────────────
        Column {
            Layout.fillWidth: true
            spacing: 6
            StyledText {
                text: ActivityWatch.timelineTitle
                font.pixelSize: Appearance.font.pixelSize.small
                color: Appearance.colors.colSubtext
            }
            Row {
                width: parent.width
                height: 28
                spacing: 2
                Repeater {
                    model: ActivityWatch.timeline
                    delegate: Rectangle {
                        required property var modelData
                        required property int index
                        width: Math.max(1, parent.width / ActivityWatch.timeline.length - 2)
                        height: Math.max(2, parent.height * Math.min(1, modelData / ActivityWatch.timelineMax))
                        anchors.bottom: parent.bottom
                        radius: 1
                        color: index === ActivityWatch.timeline.length - 1
                               ? Appearance.colors.colSecondary
                               : Appearance.colors.colPrimary
                        opacity: 0.4 + 0.6 * Math.min(1, modelData / ActivityWatch.timelineMax)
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
        }

        // ── Categories ────────────────────────────────────────────────────
        Column {
            Layout.fillWidth: true
            spacing: 6
            StyledText {
                text: Translation.tr("Categories:")
                font.pixelSize: Appearance.font.pixelSize.small
                color: Appearance.colors.colSubtext
            }
            Repeater {
                model: Object.keys(ActivityWatch.categoryStats)
                       .sort((a, b) => ActivityWatch.categoryStats[b] - ActivityWatch.categoryStats[a])
                       .slice(0, 5)
                delegate: Column {
                    required property var modelData
                    width: parent.width
                    spacing: 4
                    RowLayout {
                        width: parent.width
                        spacing: 6
                        Rectangle { width: 10; height: 10; radius: 2; color: ActivityWatch.categoryColors[modelData] || "#78909c" }
                        StyledText { Layout.fillWidth: true; text: modelData; font.pixelSize: Appearance.font.pixelSize.smaller; color: Appearance.colors.colOnLayer1 }
                        StyledText { font.pixelSize: Appearance.font.pixelSize.smaller; color: Appearance.colors.colSubtext; text: ActivityWatch.formatDuration(ActivityWatch.categoryStats[modelData]) }
                    }
                    Rectangle {
                        width: parent.width
                        height: 3
                        radius: 2
                        color: Appearance.colors.colLayer2
                        Rectangle {
                            anchors.left: parent.left
                            anchors.top: parent.top
                            anchors.bottom: parent.bottom
                            width: parent.width * Math.min(1, ActivityWatch.categoryStats[modelData] / Math.max(1, ActivityWatch.todayTotal))
                            radius: 2
                            color: ActivityWatch.categoryColors[modelData] || "#78909c"
                        }
                    }
                }
            }
        }

        // ── Top apps ──────────────────────────────────────────────────────
        Column {
            Layout.fillWidth: true
            spacing: 6
            StyledText {
                text: Translation.tr("Top apps:")
                font.pixelSize: Appearance.font.pixelSize.small
                color: Appearance.colors.colSubtext
            }
            Repeater {
                model: Object.keys(ActivityWatch.todayStats)
                       .sort((a, b) => ActivityWatch.todayStats[b] - ActivityWatch.todayStats[a])
                       .slice(0, 5)
                delegate: RowLayout {
                    required property var modelData
                    width: parent.width
                    spacing: 6
                    StyledText { Layout.fillWidth: true; text: modelData; font.pixelSize: Appearance.font.pixelSize.smaller; color: Appearance.colors.colOnLayer1; elide: Text.ElideRight }
                    StyledText { font.pixelSize: Appearance.font.pixelSize.smaller; color: Appearance.colors.colSubtext; text: ActivityWatch.formatDuration(ActivityWatch.todayStats[modelData]) }
                }
            }
        }

        // ── Click hint ────────────────────────────────────────────────────
        Rectangle {
            Layout.fillWidth: true
            Layout.preferredHeight: 32
            radius: Appearance.rounding.verysmall
            color: Appearance.colors.colSecondaryContainer
            RowLayout {
                anchors.centerIn: parent
                spacing: 4
                MaterialSymbol { text: "open_in_full"; iconSize: Appearance.font.pixelSize.smaller; color: Appearance.colors.colOnSecondaryContainer }
                StyledText { text: Translation.tr("Click for full report"); font.pixelSize: Appearance.font.pixelSize.smaller; color: Appearance.colors.colOnSecondaryContainer }
            }
            MouseArea {
                anchors.fill: parent
                cursorShape: Qt.PointingHandCursor
                onClicked: {
                    GlobalStates.activityWatchReportOpen = true;
                    root.popupHovered = false;
                }
            }
        }
    }
}
