import QtQuick

Item {
    id: confirmOverlay
    width: Theme.canvasWidth
    height: Theme.canvasHeight

    property string action: "Reboot"

    signal cancelled()
    signal confirmed(string action)

    Card {
        x: 328
        y: 56
        width: 2016
        height: 968
        hero: true

        Text {
            x: 56
            y: 83
            width: 1862
            text: confirmOverlay.action + " " + telemetry.hostName + "?"
            color: Theme.white
            font.family: Theme.fontSans
            font.pixelSize: 62
            font.weight: Font.DemiBold
        }

        Text {
            x: 60
            y: 229
            width: 1845
            text: confirmOverlay.action === "Power off"
                  ? "Containers and services will stop. Use the physical power key to start the host."
                  : "Active sessions will disconnect while the host restarts."
            color: Theme.muted
            font.family: Theme.fontSans
            font.pixelSize: 31
            wrapMode: Text.WordWrap
        }

        Rectangle {
            x: 60
            y: 460
            width: 1892
            height: 1
            color: Theme.border
        }

        ActionButton {
            x: 60
            y: 642
            width: 335
            height: 88
            text: "Cancel"
            fontSize: 24
            onClicked: confirmOverlay.cancelled()
        }

        ActionButton {
            x: 1454
            y: 642
            width: 498
            height: 88
            text: confirmOverlay.action
            danger: confirmOverlay.action === "Power off"
            selected: confirmOverlay.action === "Reboot"
            fontSize: 24
            onClicked: confirmOverlay.confirmed(confirmOverlay.action)
        }
    }
}
