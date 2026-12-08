import QtQuick

Item {
    id: logsOverlay
    width: Theme.canvasWidth
    height: Theme.canvasHeight

    signal closeRequested()

    Card {
        x: 328
        y: 56
        width: 2016
        height: 968
        hero: true

        Text {
            x: 56
            y: 55
            width: 1840
            text: workloads.logsContainer
            color: Theme.white
            font.family: Theme.fontMono
            font.pixelSize: 53
            font.weight: Font.DemiBold
            elide: Text.ElideRight
        }

        Text {
            x: 58
            y: 160
            width: 1800
            text: workloads.logsLoading ? "Fetching recent output…" : "Recent output (last 80 lines)"
            color: Theme.muted
            font.family: Theme.fontSans
            font.pixelSize: 26
        }

        Rectangle {
            x: 56
            y: 224
            width: 1904
            height: 544
            radius: Theme.radiusButton
            color: Theme.viewportBg
            border.width: 1
            border.color: Theme.border
            clip: true

            Flickable {
                id: logFlick
                anchors.fill: parent
                anchors.margins: 24
                contentWidth: width
                contentHeight: logText.paintedHeight
                clip: true
                boundsBehavior: Flickable.StopAtBounds

                Text {
                    id: logText
                    width: logFlick.width
                    text: workloads.logsContent
                    color: Theme.white
                    font.family: Theme.fontMono
                    font.pixelSize: 22
                    lineHeight: 1.38
                    wrapMode: Text.WrapAnywhere

                    onTextChanged: {
                        // Auto-scroll to newest lines at bottom
                        logFlick.contentY = Math.max(0, paintedHeight - logFlick.height)
                    }
                }
            }
        }

        ActionButton {
            x: 56
            y: 803
            width: 405
            height: 84
            text: "Back to containers"
            fontSize: 24
            onClicked: {
                workloads.closeLogs()
                logsOverlay.closeRequested()
            }
        }

        ActionButton {
            x: 1620
            y: 803
            width: 340
            height: 84
            text: "Refresh"
            fontSize: 24
            enabled: !workloads.logsLoading
            onClicked: workloads.fetchLogs(workloads.logsContainer)
        }
    }
}
