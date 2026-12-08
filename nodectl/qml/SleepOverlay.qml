import QtQuick

Rectangle {
    id: sleepOverlay

    width: Theme.canvasWidth
    height: Theme.canvasHeight
    color: "#000000"

    MouseArea {
        anchors.fill: parent
        onClicked: telemetry.wakeScreen()
    }
}
