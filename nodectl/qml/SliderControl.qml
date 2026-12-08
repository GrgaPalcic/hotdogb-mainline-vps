import QtQuick

Item {
    id: slider

    property int value: 50
    property int minValue: 0
    property int maxValue: 100
    property bool mutedVisual: false

    signal moved(int newValue)

    height: 68

    readonly property int displayValue: mutedVisual ? 0 : Math.max(minValue, Math.min(maxValue, value))
    readonly property real ratio: (maxValue > minValue)
        ? (displayValue - minValue) / (maxValue - minValue)
        : 0.0
    readonly property real trackX: 16
    readonly property real trackWidth: Math.max(1, width - 32)
    readonly property real knobX: trackX + trackWidth * ratio

    // Track background (h=8, r=4, y=30 inside 68px touch target)
    Rectangle {
        x: slider.trackX
        y: 30
        width: slider.trackWidth
        height: 8
        radius: 4
        color: Theme.track

        Rectangle {
            x: 0
            y: 0
            width: Math.max(1, parent.width * slider.ratio)
            height: parent.height
            radius: 4
            color: Theme.accent
        }
    }

    // Circular white thumb (28x28, r=14, y=20)
    Rectangle {
        x: slider.knobX - 14
        y: 20
        width: 28
        height: 28
        radius: 14
        color: Theme.white
    }

    MouseArea {
        anchors.fill: parent
        preventStealing: true

        function updateFromX(mx) {
            var frac = Math.max(0.0, Math.min(1.0, (mx - slider.trackX) / slider.trackWidth))
            var next = Math.round(slider.minValue + frac * (slider.maxValue - slider.minValue))
            slider.moved(next)
        }

        onPressed: function(mouse) { updateFromX(mouse.x) }
        onPositionChanged: function(mouse) {
            if (pressed) updateFromX(mouse.x)
        }
    }
}
