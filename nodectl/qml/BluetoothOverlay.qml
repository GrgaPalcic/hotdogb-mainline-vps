import QtQuick

Item {
    id: btOverlay
    width: Theme.canvasWidth
    height: Theme.canvasHeight

    signal closeRequested()

    // Full content Hero Card (328, 56, 2016, 968) — nav rail stays visible
    Card {
        x: 328
        y: 56
        width: 2016
        height: 968
        hero: true

        Text {
            x: 56
            y: 46
            width: 360
            text: "Bluetooth"
            color: Theme.white
            font.family: Theme.fontSans
            font.pixelSize: 40
            font.weight: Font.DemiBold
        }

        StatusTag {
            x: 428
            y: 50
            width: bluetooth.scanning ? 152 : 86
            text: bluetooth.scanning ? "Scanning" : (bluetooth.powered ? "On" : "Off")
            tone: bluetooth.powered ? Theme.green : Theme.muted
            bgColor: bluetooth.powered ? Theme.greenBg : Theme.key
        }

        ActionButton {
            x: 1292
            y: 36
            width: 256
            height: 74
            text: bluetooth.scanning ? "Stop scan" : "Scan"
            selected: !bluetooth.scanning
            fontSize: 22
            onClicked: bluetooth.toggleScan()
        }

        ActionButton {
            x: 1572
            y: 36
            width: 388
            height: 74
            text: "Back to device"
            fontSize: 22
            onClicked: {
                bluetooth.stopScan()
                btOverlay.closeRequested()
            }
        }

        Rectangle {
            x: 56
            y: 142
            width: 1904
            height: 1
            color: Theme.border
        }

        // Paired devices section
        Text {
            x: 56
            y: 168
            width: 340
            text: "Paired devices"
            color: Theme.sub
            font.family: Theme.fontSans
            font.pixelSize: 20
            font.weight: Font.Medium
        }

        Text {
            visible: bluetooth.pairedDevices.length === 0
            x: 56
            y: 290
            width: 1904
            text: "No paired devices yet."
            color: Theme.muted
            font.family: Theme.fontSans
            font.pixelSize: 23
        }

        ListView {
            id: pairedList
            x: 56
            y: 220
            width: 1904
            height: 248
            clip: true
            boundsBehavior: Flickable.StopAtBounds
            model: bluetooth.pairedDevices

            delegate: Item {
                id: pRow
                required property int index
                required property var modelData
                readonly property bool isConnected: modelData.connected === true
                readonly property bool isBusy: modelData.busy === true

                width: 1904
                height: 124

                Rectangle {
                    x: 2
                    y: 32
                    width: 12
                    height: 12
                    radius: 6
                    color: isConnected ? Theme.green : Theme.cellBorder
                }

                Text {
                    x: 34
                    y: 6
                    width: 680
                    text: modelData.name
                    color: Theme.white
                    font.family: Theme.fontMono
                    font.pixelSize: 27
                    font.weight: Font.Medium
                    elide: Text.ElideRight
                }

                Text {
                    x: 34
                    y: 52
                    width: 680
                    text: isBusy ? "Working…" : modelData.meta
                    color: isConnected ? Theme.green : Theme.muted
                    font.family: Theme.fontSans
                    font.pixelSize: 21
                }

                ActionButton {
                    x: 1406
                    y: 4
                    width: 248
                    height: 72
                    text: isConnected ? "Disconnect" : "Connect"
                    selected: !isConnected
                    fontSize: 22
                    enabled: !isBusy
                    onClicked: {
                        if (isConnected) bluetooth.disconnectDevice(modelData.mac)
                        else bluetooth.connectDevice(modelData.mac)
                    }
                }

                ActionButton {
                    x: 1676
                    y: 4
                    width: 228
                    height: 72
                    text: "Forget"
                    danger: true
                    fontSize: 22
                    enabled: !isBusy
                    onClicked: bluetooth.forgetDevice(modelData.mac)
                }

                Rectangle {
                    visible: pRow.index < pairedList.count - 1
                    x: 0
                    y: 106
                    width: 1904
                    height: 1
                    color: Theme.border
                }
            }
        }

        Rectangle {
            x: 56
            y: 478
            width: 1904
            height: 1
            color: Theme.border
        }

        // Available / Nearby devices section
        Text {
            x: 56
            y: 506
            width: 420
            text: bluetooth.scanning ? "Nearby devices" : "Available to pair"
            color: Theme.sub
            font.family: Theme.fontSans
            font.pixelSize: 20
            font.weight: Font.Medium
        }

        Text {
            visible: bluetooth.availableDevices.length === 0
            x: 56
            y: 630
            width: 1904
            text: bluetooth.scanning
                  ? "Scanning for nearby Bluetooth keyboards, mice, and audio devices…"
                  : "Tap Scan to discover nearby devices in pairing mode."
            color: Theme.muted
            font.family: Theme.fontSans
            font.pixelSize: 23
        }

        ListView {
            id: availList
            x: 56
            y: 560
            width: 1904
            height: 376
            clip: true
            boundsBehavior: Flickable.StopAtBounds
            model: bluetooth.availableDevices

            delegate: Item {
                id: aRow
                required property int index
                required property var modelData
                readonly property bool isBusy: modelData.busy === true

                width: 1904
                height: 124

                Text {
                    x: 0
                    y: 6
                    width: 720
                    text: modelData.name
                    color: Theme.white
                    font.family: Theme.fontMono
                    font.pixelSize: 27
                    font.weight: Font.Medium
                    elide: Text.ElideRight
                }

                Text {
                    x: 0
                    y: 52
                    width: 720
                    text: isBusy ? "Pairing…" : modelData.meta
                    color: Theme.muted
                    font.family: Theme.fontSans
                    font.pixelSize: 21
                }

                ActionButton {
                    x: 1656
                    y: 4
                    width: 248
                    height: 72
                    text: "Pair"
                    selected: true
                    fontSize: 22
                    enabled: !isBusy
                    onClicked: bluetooth.pairDevice(modelData.mac)
                }

                Rectangle {
                    visible: aRow.index < availList.count - 1
                    x: 0
                    y: 106
                    width: 1904
                    height: 1
                    color: Theme.border
                }
            }
        }
    }
}
