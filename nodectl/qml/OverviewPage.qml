import QtQuick

Item {
    id: overviewPage
    width: Theme.canvasWidth
    height: Theme.canvasHeight

    // Compute Hero Card: (328, 56, 1256, 544)
    Card {
        x: 328
        y: 56
        width: 1256
        height: 544
        hero: true

        Text {
            x: 40
            y: 36
            width: 550
            text: "Compute"
            color: Theme.white
            font.family: Theme.fontSans
            font.pixelSize: 34
            font.weight: Font.DemiBold
        }

        Text {
            x: 686
            y: 44
            width: 528
            text: "SoC  " + telemetry.socTempC + " °C"
            color: Theme.muted
            font.family: Theme.fontMono
            font.pixelSize: 25
            font.weight: Font.Normal
            horizontalAlignment: Text.AlignRight
        }

        Text {
            x: 36
            y: 128
            width: 376
            text: telemetry.cpuPercent + "%"
            color: Theme.accent
            font.family: Theme.fontMono
            font.pixelSize: 102
            font.weight: Font.Medium
        }

        Text {
            x: 42
            y: 281
            width: 355
            text: "CPU utilization"
            color: Theme.muted
            font.family: Theme.fontSans
            font.pixelSize: 26
            font.weight: Font.Normal
        }

        Text {
            x: 42
            y: 348
            width: 330
            text: "GPU  " + (telemetry.gpuPercent < 10 ? " " : "") + telemetry.gpuPercent + "%"
            color: Theme.white
            font.family: Theme.fontMono
            font.pixelSize: 21
            font.weight: Font.Medium
        }

        Text {
            x: 452
            y: 103
            width: 380
            text: "CPU history"
            color: Theme.sub
            font.family: Theme.fontSans
            font.pixelSize: 20
            font.weight: Font.Medium
        }

        Text {
            x: 952
            y: 103
            width: 260
            text: "60 s"
            color: Theme.sub
            font.family: Theme.fontMono
            font.pixelSize: 20
            font.weight: Font.Normal
            horizontalAlignment: Text.AlignRight
        }

        Sparkline {
            x: 452
            y: 146
            width: 760
            height: 218
            samples: telemetry.cpuHistory
        }

        Text {
            x: 452
            y: 374
            width: 170
            text: "−60 s"
            color: Theme.sub
            font.family: Theme.fontMono
            font.pixelSize: 18
        }

        Text {
            x: 1072
            y: 374
            width: 140
            text: "Now"
            color: Theme.sub
            font.family: Theme.fontMono
            font.pixelSize: 18
            horizontalAlignment: Text.AlignRight
        }

        Rectangle {
            x: 40
            y: 421
            width: 1176
            height: 1
            color: Theme.border
        }

        Text {
            x: 40
            y: 458
            width: 310
            text: "Load avg"
            color: Theme.muted
            font.family: Theme.fontSans
            font.pixelSize: 25
        }

        Text {
            x: 376
            y: 448
            width: 836
            text: telemetry.loadAvgText
            color: Theme.white
            font.family: Theme.fontMono
            font.pixelSize: 34
            font.weight: Font.Medium
            horizontalAlignment: Text.AlignRight
        }
    }

    // Capacity Card: (1608, 56, 736, 544)
    Card {
        x: 1608
        y: 56
        width: 736
        height: 544

        Text {
            x: 40
            y: 36
            width: 655
            text: "Capacity"
            color: Theme.white
            font.family: Theme.fontSans
            font.pixelSize: 34
            font.weight: Font.DemiBold
        }

        Repeater {
            model: [
                { label: "Memory",  value: telemetry.memoryText,  ratio: telemetry.memoryRatio,  fillColor: Theme.accent },
                { label: "Swap",    value: telemetry.swapText,    ratio: telemetry.swapRatio,    fillColor: Theme.meterSecondary },
                { label: "Storage", value: telemetry.storageText, ratio: telemetry.storageRatio, fillColor: Theme.meterSecondary }
            ]

            Item {
                required property int index
                required property var modelData
                readonly property int rowY: 139 + 137 * index

                x: 0
                y: 0
                width: parent.width
                height: parent.height

                Text {
                    x: 40
                    y: rowY
                    width: 220
                    text: modelData.label
                    color: Theme.muted
                    font.family: Theme.fontSans
                    font.pixelSize: 25
                }

                Text {
                    x: 260
                    y: rowY - 2
                    width: 436
                    text: modelData.value
                    color: Theme.white
                    font.family: Theme.fontMono
                    font.pixelSize: 27
                    font.weight: Font.Medium
                    horizontalAlignment: Text.AlignRight
                }

                Rectangle {
                    x: 40
                    y: rowY + 53
                    width: 656
                    height: 8
                    radius: 4
                    color: Theme.track

                    Rectangle {
                        x: 0
                        y: 0
                        width: Math.max(1, parent.width * Math.max(0.0, Math.min(1.0, modelData.ratio)))
                        height: parent.height
                        radius: 4
                        color: modelData.fillColor
                    }
                }
            }
        }
    }

    // Network Card: (328, 624, 1000, 400)
    Card {
        x: 328
        y: 624
        width: 1000
        height: 400

        Text {
            x: 40
            y: 36
            width: 540
            text: "Network"
            color: Theme.white
            font.family: Theme.fontSans
            font.pixelSize: 32
            font.weight: Font.DemiBold
        }

        Text {
            x: 37
            y: 122
            width: 920
            text: telemetry.ipAddress
            color: Theme.white
            font.family: Theme.fontMono
            font.pixelSize: 60
            font.weight: Font.Medium
            elide: Text.ElideRight
        }

        Text {
            x: 41
            y: 222
            width: 844
            text: telemetry.wifiSsid
            color: Theme.muted
            font.family: Theme.fontSans
            font.pixelSize: 27
            elide: Text.ElideRight
        }

        Rectangle {
            x: 40
            y: 299
            width: 920
            height: 1
            color: Theme.border
        }

        Rectangle {
            x: 41
            y: 339
            width: 12
            height: 12
            radius: 6
            color: telemetry.tailscaleConnected ? Theme.green : Theme.sub
        }

        Text {
            x: 67
            y: 324
            width: 460
            text: telemetry.tailscaleText
            color: telemetry.tailscaleConnected ? Theme.green : Theme.muted
            font.family: Theme.fontSans
            font.pixelSize: 24
            font.weight: Font.Medium
        }

        Text {
            x: 601
            y: 323
            width: 359
            text: telemetry.sshSessions + (telemetry.sshSessions === 1 ? " SSH session" : " SSH sessions")
            color: Theme.white
            font.family: Theme.fontMono
            font.pixelSize: 24
            horizontalAlignment: Text.AlignRight
        }
    }

    // Battery Card: (1352, 624, 992, 400)
    Card {
        x: 1352
        y: 624
        width: 992
        height: 400

        Text {
            x: 40
            y: 36
            width: 540
            text: "Battery"
            color: Theme.white
            font.family: Theme.fontSans
            font.pixelSize: 32
            font.weight: Font.DemiBold
        }

        Text {
            x: 36
            y: 104
            width: 390
            text: telemetry.batteryPercent + "%"
            color: Theme.accent
            font.family: Theme.fontMono
            font.pixelSize: 80
            font.weight: Font.Medium
        }

        BatteryGauge {
            x: 610
            y: 128
            percent: telemetry.batteryPercent
        }

        Text {
            x: 41
            y: 229
            width: 806
            text: telemetry.batteryOverviewSub
            color: Theme.muted
            font.family: Theme.fontSans
            font.pixelSize: 26
        }

        Rectangle {
            x: 40
            y: 299
            width: 912
            height: 1
            color: Theme.border
        }

        Text {
            x: 40
            y: 324
            width: 480
            text: telemetry.powerSourceText
            color: Theme.muted
            font.family: Theme.fontSans
            font.pixelSize: 24
            font.weight: Font.Medium
        }

        Text {
            x: 672
            y: 321
            width: 280
            text: telemetry.batteryTempC + " °C"
            color: Theme.white
            font.family: Theme.fontMono
            font.pixelSize: 27
            font.weight: Font.Medium
            horizontalAlignment: Text.AlignRight
        }
    }
}
