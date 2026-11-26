import qs
import qs.modules.common
import qs.modules.common.widgets
import qs.services
import QtQuick
import QtQuick.Layouts
import qs.modules.ii.bar as Bar

/**
 * ActivityWatch indicator for the vertical (left) bar.
 * Reference: VerticalClockWidget.qml — compact digits + rich StyledPopup on hover.
 * Designed to be expanded with more features (charts, categories, goals, etc).
 */
Item {
    id: root

    implicitHeight: column.implicitHeight
    implicitWidth: Appearance.sizes.verticalBarWidth

    // Sorted app breakdown by duration (descending)
    readonly property var sortedApps: {
        const e = Object.keys(ActivityWatch.todayStats).map(a => ({
            name: a, seconds: ActivityWatch.todayStats[a]
        }));
        e.sort((a, b) => b.seconds - a.seconds);
        return e;
    }

    readonly property int totalMinutes: Math.floor(ActivityWatch.todayTotal / 60)
    readonly property string hoursLabel: {
        const h = Math.floor(totalMinutes / 60);
        const m = totalMinutes % 60;
        return h > 0 ? h + "h " + m.toString().padStart(2, "0") + "m" : m.toString().padStart(2, "0") + "m";
    }

    Column {
        id: column
        anchors.centerIn: parent
        spacing: 2

        // Status icon wrapped in a focus ring (active time / elapsed workday)
        ClippedFilledCircularProgress {
            id: focusRing
            anchors.horizontalCenter: parent.horizontalCenter
            implicitSize: 26
            lineWidth: Appearance.rounding.unsharpen
            value: ActivityWatch.focusScore
            enableAnimation: true
            colPrimary: !ActivityWatch.connected
                        ? Appearance.colors.colSubtext
                        : ActivityWatch.isAfk
                          ? Appearance.colors.colSubtext
                          : Appearance.colors.colOnSecondaryContainer

            Item {
                anchors.centerIn: parent
                width: focusRing.implicitSize
                height: focusRing.implicitSize
                MaterialSymbol {
                    anchors.centerIn: parent
                    text: ActivityWatch.isAfk ? "bedtime" : "query_stats"
                    iconSize: Appearance.font.pixelSize.normal
                    color: Appearance.m3colors.m3onSecondaryContainer
                }
            }
        }

        // Hours + minutes, stacked vertically like the clock's HH / MM
        Column {
            anchors.horizontalCenter: parent.horizontalCenter
            spacing: -2
            Repeater {
                model: root.hoursLabel.split(/[h m]+/).filter(s => s.length > 0)
                delegate: StyledText {
                    required property string modelData
                    anchors.horizontalCenter: parent.horizontalCenter
                    font.pixelSize: Appearance.font.pixelSize.large
                    color: Appearance.colors.colOnLayer1
                    text: modelData.padStart(2, "0")
                }
            }
        }

        StyledText {
            anchors.horizontalCenter: parent.horizontalCenter
            font.pixelSize: Appearance.font.pixelSize.smallest
            color: Appearance.colors.colOnLayer1
            text: ActivityWatch.connected
                  ? (ActivityWatch.isAfk ? "AFK" : "Today")
                  : "Offline"
        }
    }

    MouseArea {
        id: mouseArea
        anchors.fill: parent
        hoverEnabled: !Config.options.bar.tooltips.clickToShow
        onClicked: GlobalStates.activityWatchReportOpen = true
    }

    Bar.ActivityWatchPopup {
        hoverTarget: mouseArea
    }
}
