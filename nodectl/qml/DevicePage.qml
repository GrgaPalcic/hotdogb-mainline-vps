import QtQuick

Item {
    id: devicePage
    width: Theme.canvasWidth
    height: Theme.canvasHeight

    signal openBluetooth()
    signal requestConfirm(string action)

    // Battery Guard Hero Card: (328, 56, 860, 811)
    Card {
        x: 328
        y: 56
        width: 860
        height: 811
        hero: true

        Text {
            x: 40
            y: 36
            width: 524
            text: "Battery guard"
            color: Theme.white
            font.family: Theme.fontSans
            font.pixelSize: 34
            font.weight: Font.DemiBold
        }

        StatusTag {
            x: 663
            y: 41
            width: 156
            text: telemetry.batteryBadgeText
            tone: Theme.green
            bgColor: Theme.greenBg
        }

        Text {
            x: 35
            y: 134
            width: 375
            text: telemetry.batteryPercent + "%"
            color: Theme.accent
            font.family: Theme.fontMono
            font.pixelSize: 97
            font.weight: Font.Medium
        }

        BatteryGauge {
            x: 477
            y: 172
            percent: telemetry.batteryPercent
        }

        Text {
            x: 41
            y: 291
            width: 770
            text: telemetry.batteryDeviceSub
            color: Theme.muted
            font.family: Theme.fontSans
            font.pixelSize: 27
        }

        Rectangle {
            x: 40
            y: 384
            width: 780
            height: 1
            color: Theme.border
        }

        // Power draw + Battery temp metrics
        Text {
            x: 40
            y: 417
            width: 236
            text: "Power draw"
            color: Theme.sub
            font.family: Theme.fontSans
            font.pixelSize: 20
            font.weight: Font.Medium
        }

        Text {
            x: 40
            y: 467
            width: 239
            text: telemetry.powerDrawText
            color: Theme.white
            font.family: Theme.fontMono
            font.pixelSize: 30
            font.weight: Font.Medium
        }

        Text {
            x: 442
            y: 417
            width: 236
            text: "Battery"
            color: Theme.sub
            font.family: Theme.fontSans
            font.pixelSize: 20
            font.weight: Font.Medium
        }

        Text {
            x: 442
            y: 467
            width: 239
            text: telemetry.batteryTempC + " °C"
            color: Theme.white
            font.family: Theme.fontMono
            font.pixelSize: 30
            font.weight: Font.Medium
        }

        Rectangle {
            x: 40
            y: 545
            width: 780
            height: 1
            color: Theme.border
        }

        Text {
            x: 40
            y: 581
            width: 330
            text: "Charge ceiling"
            color: Theme.white
            font.family: Theme.fontSans
            font.pixelSize: 25
            font.weight: Font.Medium
        }

        Text {
            x: 407
            y: 584
            width: 413
            text: "Cutoff at " + telemetry.thermalCutoffC + " °C"
            color: Theme.green
            font.family: Theme.fontMono
            font.pixelSize: 22
            font.weight: Font.Medium
            horizontalAlignment: Text.AlignRight
        }

        Repeater {
            model: [50, 60, 80]

            ActionButton {
                required property int index
                required property int modelData

                x: 40 + index * 265
                y: 650
                width: 250
                height: 76
                text: modelData + "%"
                mono: true
                fontSize: 24
                selected: telemetry.chargeLimit === modelData
                onClicked: telemetry.setChargeLimit(modelData)
            }
        }
    }

    // Display & Sound Card: (1212, 56, 1132, 468)
    Card {
        x: 1212
        y: 56
        width: 1132
        height: 468

        Text {
            x: 40
            y: 28
            width: 1048
            text: "Display & sound"
            color: Theme.white
            font.family: Theme.fontSans
            font.pixelSize: 32
            font.weight: Font.DemiBold
        }

        // OLED brightness row
        Text {
            x: 40
            y: 86
            width: 548
            text: "OLED brightness"
            color: Theme.white
            font.family: Theme.fontSans
            font.pixelSize: 25
            font.weight: Font.Medium
        }

        Text {
            x: 652
            y: 86
            width: 440
            text: telemetry.brightnessPercent + "%"
            color: Theme.white
            font.family: Theme.fontMono
            font.pixelSize: 25
            font.weight: Font.Medium
            horizontalAlignment: Text.AlignRight
        }

        SliderControl {
            x: 40
            y: 126
            width: 1052
            minValue: 1
            maxValue: 100
            value: telemetry.brightnessPercent
            onMoved: function(v) { telemetry.setBrightness(v) }
        }

        // Stereo speakers row
        Text {
            x: 40
            y: 210
            width: 548
            text: "Stereo speakers"
            color: Theme.white
            font.family: Theme.fontSans
            font.pixelSize: 25
            font.weight: Font.Medium
        }

        Text {
            x: 652
            y: 210
            width: 440
            text: (telemetry.audioMuted ? 0 : telemetry.volumePercent) + "%"
            color: Theme.white
            font.family: Theme.fontMono
            font.pixelSize: 25
            font.weight: Font.Medium
            horizontalAlignment: Text.AlignRight
        }

        SliderControl {
            x: 40
            y: 250
            width: 848
            minValue: 0
            maxValue: 100
            value: telemetry.volumePercent
            mutedVisual: telemetry.audioMuted
            onMoved: function(v) { telemetry.setVolume(v) }
        }

        ActionButton {
            x: 908
            y: 250
            width: 184
            height: 68
            text: telemetry.audioMuted ? "Unmute" : "Mute"
            selected: telemetry.audioMuted
            fontSize: 22
            onClicked: telemetry.toggleMute()
        }

        Rectangle {
            x: 40
            y: 340
            width: 1052
            height: 1
            color: Theme.border
        }

        Text {
            x: 40
            y: 362
            width: 300
            text: "DisplayPort"
            color: Theme.white
            font.family: Theme.fontSans
            font.pixelSize: 24
            font.weight: Font.Medium
        }

        Text {
            x: 40
            y: 400
            width: 810
            text: telemetry.dpStatusText
            color: telemetry.dpConnected ? Theme.green : Theme.muted
            font.family: Theme.fontMono
            font.pixelSize: 21
            elide: Text.ElideRight
        }

        ActionButton {
            x: 888
            y: 362
            width: 204
            height: 68
            text: "Sleep"
            fontSize: 22
            onClicked: telemetry.sleepScreen()
        }
    }

    // Bluetooth Summary Card: (1212, 548, 1132, 319)
    Card {
        x: 1212
        y: 548
        width: 1132
        height: 319

        Text {
            x: 40
            y: 28
            width: 260
            text: "Bluetooth"
            color: Theme.white
            font.family: Theme.fontSans
            font.pixelSize: 32
            font.weight: Font.DemiBold
        }

        StatusTag {
            x: 316
            y: 30
            width: 86
            text: bluetooth.powered ? "On" : "Off"
            tone: bluetooth.powered ? Theme.green : Theme.muted
            bgColor: bluetooth.powered ? Theme.greenBg : Theme.key
        }

        ActionButton {
            x: 888
            y: 18
            width: 204
            height: 68
            text: "Pair"
            fontSize: 22
            onClicked: {
                bluetooth.refresh()
                devicePage.openBluetooth()
            }
        }

        Rectangle {
            x: 40
            y: 102
            width: 1052
            height: 1
            color: Theme.border
        }

        Text {
            visible: bluetooth.pairedDevices.length === 0
            x: 40
            y: 182
            width: 1052
            text: "No paired Bluetooth devices. Tap Pair to discover nearby keyboards or mice."
            color: Theme.muted
            font.family: Theme.fontSans
            font.pixelSize: 22
            horizontalAlignment: Text.AlignHCenter
        }

        // Show top 2 paired devices (matching Penpot layout)
        Repeater {
            model: bluetooth.pairedDevices.slice(0, 2)

            Item {
                required property int index
                required property var modelData
                readonly property int ry: 120 + index * 98
                readonly property bool isConnected: modelData.connected === true
                readonly property bool isBusy: modelData.busy === true

                x: 0
                y: 0
                width: parent.width
                height: parent.height

                Rectangle {
                    x: 42
                    y: ry + 26
                    width: 11
                    height: 11
                    radius: 6
                    color: isConnected ? Theme.green : Theme.cellBorder
                }

                Text {
                    x: 72
                    y: ry + 2
                    width: 520
                    text: modelData.name
                    color: Theme.white
                    font.family: Theme.fontMono
                    font.pixelSize: 24
                    font.weight: Font.Medium
                    elide: Text.ElideRight
                }

                Text {
                    x: 72
                    y: ry + 38
                    width: 520
                    text: isBusy ? "Working…" : modelData.meta
                    color: isConnected ? Theme.green : Theme.muted
                    font.family: Theme.fontSans
                    font.pixelSize: 20
                    elide: Text.ElideRight
                }

                ActionButton {
                    x: 862
                    y: ry
                    width: 230
                    height: 68
                    text: isConnected ? "Disconnect" : "Connect"
                    selected: !isConnected
                    fontSize: 21
                    enabled: !isBusy
                    onClicked: {
                        if (isConnected) bluetooth.disconnectDevice(modelData.mac)
                        else bluetooth.connectDevice(modelData.mac)
                    }
                }

                Rectangle {
                    visible: index === 0 && bluetooth.pairedDevices.length > 1
                    x: 40
                    y: 202
                    width: 1052
                    height: 1
                    color: Theme.border
                }
            }
        }
    }

    // Host Power Bar: (328, 891, 2016, 133)
    Card {
        x: 328
        y: 891
        width: 2016
        height: 133

        Text {
            x: 40
            y: 32
            width: 474
            text: "Host power"
            color: Theme.white
            font.family: Theme.fontSans
            font.pixelSize: 30
            font.weight: Font.DemiBold
        }

        Text {
            x: 527
            y: 44
            width: 160
            text: "Boot slot"
            color: Theme.muted
            font.family: Theme.fontSans
            font.pixelSize: 23
        }

        Text {
            x: 714
            y: 39
            width: 495
            text: telemetry.bootSlotText
            color: Theme.white
            font.family: Theme.fontMono
            font.pixelSize: 25
            font.weight: Font.Medium
        }

        ActionButton {
            x: 1336
            y: 25
            width: 292
            height: 82
            text: "Reboot"
            fontSize: 24
            onClicked: devicePage.requestConfirm("Reboot")
        }

        ActionButton {
            x: 1652
            y: 25
            width: 324
            height: 82
            text: "Power off"
            danger: true
            fontSize: 24
            onClicked: devicePage.requestConfirm("Power off")
        }
    }
}
