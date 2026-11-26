import QtQuick
import QtQuick.Layouts
import qs.services
import qs.modules.common

Item {
    id: root
    Layout.fillWidth: true
    Layout.preferredHeight: 400
    Layout.minimumHeight: 200

    property bool expanded: true

    ColumnLayout {
        id: column
        anchors.fill: parent
        spacing: Appearance.spacing.medium

        Rectangle {
            id: header
            Layout.fillWidth: true
            height: Appearance.buttonHeight
            radius: Appearance.rounding.medium
            color: Appearance.colors.colLayer2
            border.color: Appearance.colors.colLayer3
            border.width: 1

            RowLayout {
                anchors.fill: parent
                anchors.margins: Appearance.padding.medium

                RowLayout {
                    Layout.fillWidth: true
                    spacing: Appearance.spacing.small

                    Icon {
                        id: awIcon
                        name: "analytics"
                        color: Appearance.colors.accent
                        Layout.alignment: Qt.AlignVCenter
                    }

                    StyledText {
                        text: qsTr("ActivityWatch")
                        font.pixelSize: Appearance.font.pixelSize.normal
                        font.bold: true
                        color: Appearance.colors.text
                        Layout.alignment: Qt.AlignVCenter
                    }
                }

                Rectangle {
                    id: statusDot
                    width: 10
                    height: 10
                    radius: 5
                    color: ActivityWatch.connected ? Appearance.colors.green : Appearance.colors.red
                    Layout.alignment: Qt.AlignVCenter
                    Behavior on color { ColorAnimation { duration: Appearance.animation.elementMoveFast } }

                    ToolTip.text: ActivityWatch.connected ? qsTr("Connected") : qsTr("Offline")
                }
            }
        }

        Rectangle {
            id: currentCard
            Layout.fillWidth: true
            radius: Appearance.rounding.medium
            color: Appearance.colors.colLayer2
            border.color: Appearance.colors.colLayer3
            border.width: 1
            opacity: ActivityWatch.isStale ? 0.6 : 1.0

            ColumnLayout {
                anchors.fill: parent
                anchors.margins: Appearance.padding.medium
                spacing: Appearance.spacing.small

                RowLayout {
                    Layout.fillWidth: true
                    spacing: Appearance.spacing.small

                    StyledText {
                        text: qsTr("Current:")
                        font.pixelSize: Appearance.font.pixelSize.small
                        color: Appearance.colors.textDim
                        Layout.alignment: Qt.AlignVCenter
                    }

                    StyledText {
                        id: currentAppText
                        text: ActivityWatch.currentApp || qsTr("—")
                        font.pixelSize: Appearance.font.pixelSize.normal
                        font.bold: true
                        color: Appearance.colors.text
                        elide: Text.ElideRight
                        Layout.fillWidth: true
                        Layout.alignment: Qt.AlignVCenter
                    }
                }

                StyledText {
                    id: currentTitleText
                    text: ActivityWatch.currentTitle || qsTr("No window")
                    font.pixelSize: Appearance.font.pixelSize.small
                    color: Appearance.colors.textDim
                    elide: Text.ElideRight
                    Layout.fillWidth: true
                }

                RowLayout {
                    Layout.fillWidth: true
                    spacing: Appearance.spacing.medium

                    RowLayout {
                        spacing: Appearance.spacing.xsmall

                        Icon {
                            name: ActivityWatch.isAfk ? "moon" : "sun"
                            color: ActivityWatch.isAfk ? Appearance.colors.orange : Appearance.colors.green
                        }

                        StyledText {
                            text: ActivityWatch.isAfk ? qsTr("AFK") : qsTr("Active")
                            font.pixelSize: Appearance.font.pixelSize.small
                            color: ActivityWatch.isAfk ? Appearance.colors.orange : Appearance.colors.green
                        }
                    }

                    StyledText {
                        id: lastUpdatedText
                        text: ActivityWatch.lastUpdated ? qsTr("Updated: ") + ActivityWatch.lastUpdated : qsTr("Waiting for data...")
                        font.pixelSize: Appearance.font.pixelSize.xsmall
                        color: Appearance.colors.textDim
                        Layout.alignment: Qt.AlignRight
                        Layout.fillWidth: true
                    }
                }
            }
        }

        Rectangle {
            id: statsCard
            Layout.fillWidth: true
            Layout.minimumHeight: 150
            radius: Appearance.rounding.medium
            color: Appearance.colors.colLayer2
            border.color: Appearance.colors.colLayer3
            border.width: 1

            ColumnLayout {
                anchors.fill: parent
                anchors.margins: Appearance.padding.medium
                spacing: Appearance.spacing.small

                RowLayout {
                    Layout.fillWidth: true
                    spacing: Appearance.spacing.small

                    StyledText {
                        text: qsTr("Today's Time")
                        font.pixelSize: Appearance.font.pixelSize.normal
                        font.bold: true
                        color: Appearance.colors.text
                    }

                    Item { Layout.fillWidth: true }

                    StyledText {
                        text: ActivityWatch.formatDuration(ActivityWatch.todayTotal)
                        font.pixelSize: Appearance.font.pixelSize.small
                        font.bold: true
                        color: Appearance.colors.accent
                    }
                }

                Column {
                    id: statsList
                    Layout.fillWidth: true
                    spacing: Appearance.spacing.xsmall

                    Repeater {
                        model: Object.keys(ActivityWatch.todayStats).sort(function(a, b) {
                            return ActivityWatch.todayStats[b] - ActivityWatch.todayStats[a]
                        })

                        delegate: Item {
                            width: parent.width
                            height: 28

                            property string appName: modelData
                            property real duration: ActivityWatch.todayStats[modelData]
                            property real maxDuration: Math.max.apply(null, Object.values(ActivityWatch.todayStats))

                            Rectangle {
                                id: barBg
                                anchors.fill: parent
                                radius: 4
                                color: Appearance.colors.colLayer1
                            }

                            Rectangle {
                                id: barFill
                                height: parent.height
                                width: barBg.width * (duration / (maxDuration || 1))
                                radius: 4
                                color: Appearance.colors.accent
                                Behavior on width { NumberAnimation { duration: 300 } }
                            }

                            RowLayout {
                                anchors.fill: parent
                                anchors.margins: Appearance.padding.small
                                spacing: Appearance.spacing.small

                                StyledText {
                                    text: appName
                                    font.pixelSize: Appearance.font.pixelSize.small
                                    color: Appearance.colors.text
                                    elide: Text.ElideRight
                                    Layout.fillWidth: true
                                    Layout.alignment: Qt.AlignVCenter
                                }

                                StyledText {
                                    text: ActivityWatch.formatDuration(duration)
                                    font.pixelSize: Appearance.font.pixelSize.small
                                    font.bold: true
                                    color: Appearance.colors.textDim
                                    Layout.alignment: Qt.AlignVCenter
                                }
                            }
                        }
                    }

                    Item {
                        Layout.fillWidth: true
                        height: 1
                        visible: Object.keys(ActivityWatch.todayStats).length === 0
                    }

                    StyledText {
                        text: Object.keys(ActivityWatch.todayStats).length === 0 ? qsTr("No data yet") : ""
                        font.pixelSize: Appearance.font.pixelSize.small
                        color: Appearance.colors.textDim
                        horizontalAlignment: Text.AlignHCenter
                        Layout.fillWidth: true
                    }
                }
            }
        }
    }

    Connections {
        target: ActivityWatch
        onConnectedChanged: {
            // Connection state changed
        }
    }
}