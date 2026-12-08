import QtQuick

Item {
    id: gauge

    property int percent: 56

    readonly property int filledSegments: Math.max(0, Math.min(16, Math.round(percent * 16 / 100)))

    width: 327
    height: 76

    // Positive battery terminal nub (x+311, y+24, 13x28, r=4)
    Rectangle {
        x: 311
        y: 24
        width: 13
        height: 28
        radius: 4
        color: Theme.track
    }

    // Cell enclosure (306x76, r=12, stroke #596567)
    Rectangle {
        x: 0
        y: 0
        width: 306
        height: 76
        radius: 12
        color: "transparent"
        border.width: 1
        border.color: Theme.cellBorder

        Repeater {
            model: 16
            Rectangle {
                required property int index
                x: 12 + index * 18
                y: 12
                width: 13
                height: 52
                radius: 3
                color: index < gauge.filledSegments
                       ? (gauge.percent <= 15 ? Theme.danger : Theme.accent)
                       : Theme.track
            }
        }
    }
}
