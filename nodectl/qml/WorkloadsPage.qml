import QtQuick

Item {
    id: workloadsPage
    width: Theme.canvasWidth
    height: Theme.canvasHeight

    signal openLogs(string containerName)

    // Docker Containers Card: (328, 56, 1392, 968)
    Card {
        x: 328
        y: 56
        width: 1392
        height: 968

        Text {
            x: 40
            y: 36
            width: 800
            text: "Containers"
            color: Theme.white
            font.family: Theme.fontSans
            font.pixelSize: 34
            font.weight: Font.DemiBold
        }

        Text {
            x: 862
            y: 44
            width: 490
            text: workloads.dockerAvailable
                  ? ("Docker · " + workloads.containerCount + (workloads.containerCount === 1 ? " container" : " containers"))
                  : "Docker offline"
            color: Theme.muted
            font.family: Theme.fontMono
            font.pixelSize: 24
            font.weight: Font.Medium
            horizontalAlignment: Text.AlignRight
        }

        // Table headers (local y = 147 = global 203 - 56)
        Text { x: 40;  y: 147; width: 283; text: "Container"; color: Theme.sub; font.family: Theme.fontSans; font.pixelSize: 20; font.weight: Font.Medium }
        Text { x: 342; y: 147; width: 108; text: "CPU";       color: Theme.sub; font.family: Theme.fontSans; font.pixelSize: 20; font.weight: Font.Medium }
        Text { x: 469; y: 147; width: 151; text: "RAM";       color: Theme.sub; font.family: Theme.fontSans; font.pixelSize: 20; font.weight: Font.Medium }
        Text { x: 637; y: 147; width: 163; text: "Uptime";    color: Theme.sub; font.family: Theme.fontSans; font.pixelSize: 20; font.weight: Font.Medium }
        Text { x: 832; y: 147; width: 510; text: "Actions";   color: Theme.sub; font.family: Theme.fontSans; font.pixelSize: 20; font.weight: Font.Medium }

        Rectangle {
            x: 40
            y: 197
            width: 1312
            height: 1
            color: Theme.border
        }

        // Empty state when no Docker containers exist yet
        Text {
            visible: workloads.containerCount === 0
            x: 40
            y: 340
            width: 1312
            text: workloads.dockerAvailable
                  ? "No Docker containers found. Deploy containers with docker or docker compose."
                  : "Docker daemon is not running."
            color: Theme.muted
            font.family: Theme.fontSans
            font.pixelSize: 25
            horizontalAlignment: Text.AlignHCenter
        }

        ListView {
            id: containerList
            visible: workloads.containerCount > 0
            x: 28
            y: 218
            width: 1336
            height: 730
            clip: true
            boundsBehavior: Flickable.StopAtBounds
            model: workloads.containers

            delegate: Item {
                id: rowItem
                required property int index
                required property var modelData

                readonly property bool isRunning: modelData.running === true
                readonly property bool isBusy: modelData.busy === true

                width: 1336
                height: 180

                Text {
                    x: 12
                    y: 21
                    width: 284
                    text: modelData.name
                    color: Theme.white
                    font.family: Theme.fontMono
                    font.pixelSize: 30
                    font.weight: Font.Medium
                    elide: Text.ElideRight
                }

                Rectangle {
                    x: 14
                    y: 85
                    width: 10
                    height: 10
                    radius: 5
                    color: isRunning ? Theme.green : Theme.sub
                }

                Text {
                    x: 38
                    y: 73
                    width: 247
                    text: isBusy ? "Working…" : modelData.stateLabel
                    color: isRunning ? Theme.green : Theme.muted
                    font.family: Theme.fontSans
                    font.pixelSize: 20
                }

                Text {
                    x: 314
                    y: 50
                    width: 115
                    text: modelData.cpu
                    color: isRunning ? Theme.white : Theme.muted
                    font.family: Theme.fontMono
                    font.pixelSize: 23
                    elide: Text.ElideRight
                }

                Text {
                    x: 441
                    y: 50
                    width: 156
                    text: modelData.ram
                    color: isRunning ? Theme.white : Theme.muted
                    font.family: Theme.fontMono
                    font.pixelSize: 23
                    elide: Text.ElideRight
                }

                Text {
                    x: 609
                    y: 50
                    width: 176
                    text: modelData.uptime
                    color: isRunning ? Theme.white : Theme.muted
                    font.family: Theme.fontMono
                    font.pixelSize: 23
                    elide: Text.ElideRight
                }

                // Direct 1-tap Start/Stop button (NO confirmation modal for containers)
                ActionButton {
                    x: 796
                    y: 30
                    width: 164
                    height: 76
                    text: isRunning ? "Stop" : "Start"
                    selected: !isRunning
                    fontSize: 23
                    enabled: !isBusy
                    onClicked: {
                        if (isRunning) workloads.stopContainer(modelData.name)
                        else workloads.startContainer(modelData.name)
                    }
                }

                // Restart button (shown only when container is running)
                ActionButton {
                    visible: isRunning
                    x: 976
                    y: 30
                    width: 164
                    height: 76
                    text: "Restart"
                    fontSize: 23
                    enabled: !isBusy
                    onClicked: workloads.restartContainer(modelData.name)
                }

                // Logs button
                ActionButton {
                    x: 1156
                    y: 30
                    width: 164
                    height: 76
                    text: "Logs"
                    fontSize: 23
                    onClicked: {
                        workloads.fetchLogs(modelData.name)
                        workloadsPage.openLogs(modelData.name)
                    }
                }

                // Row separator (local y = 156 matches Penpot 430 - 274 = 156)
                Rectangle {
                    visible: rowItem.index < containerList.count - 1
                    x: 12
                    y: 156
                    width: 1312
                    height: 1
                    color: Theme.border
                }
            }
        }
    }

    // System Services Card: (1744, 56, 600, 968)
    Card {
        x: 1744
        y: 56
        width: 600
        height: 968

        Text {
            x: 40
            y: 36
            width: 516
            text: "System services"
            color: Theme.white
            font.family: Theme.fontSans
            font.pixelSize: 34
            font.weight: Font.DemiBold
        }

        StatusTag {
            x: 40
            y: 113
            width: 140
            text: workloads.failedServiceCount + " failed"
            tone: workloads.failedServiceCount === 0 ? Theme.green : Theme.danger
            bgColor: workloads.failedServiceCount === 0 ? Theme.greenBg : Theme.dangerBg
        }

        Repeater {
            model: workloads.services

            Item {
                required property int index
                required property var modelData
                readonly property int rowY: 226 + index * 125
                readonly property bool isActive: modelData.active === true
                readonly property bool isFailed: modelData.failed === true

                x: 0
                y: 0
                width: parent.width
                height: parent.height

                Rectangle {
                    x: 42
                    y: rowY + 15
                    width: 11
                    height: 11
                    radius: 6
                    color: isActive ? Theme.green : (isFailed ? Theme.danger : Theme.sub)
                }

                Text {
                    x: 72
                    y: rowY
                    width: 320
                    text: modelData.label
                    color: Theme.white
                    font.family: Theme.fontMono
                    font.pixelSize: 26
                    font.weight: Font.Medium
                }

                Text {
                    x: 408
                    y: rowY + 3
                    width: 152
                    text: modelData.state
                    color: isFailed ? Theme.danger : Theme.muted
                    font.family: Theme.fontSans
                    font.pixelSize: 22
                    font.weight: Font.Medium
                    horizontalAlignment: Text.AlignRight
                }

                Rectangle {
                    visible: index < workloads.services.length - 1
                    x: 40
                    y: rowY + 78
                    width: 520
                    height: 1
                    color: Theme.border
                }
            }
        }
    }
}
