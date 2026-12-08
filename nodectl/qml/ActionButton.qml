import QtQuick

Rectangle {
    id: btn

    property string text: ""
    property bool selected: false
    property bool danger: false
    property bool mono: false
    property int fontSize: 24
    property bool repeatable: false

    signal clicked()

    readonly property bool pressed: mouse.pressed

    radius: Theme.radiusButton
    border.width: 1
    border.color: Theme.border
    color: {
        if (!enabled) return Theme.key
        if (pressed) {
            if (danger) return Theme.dangerBg
            return selected ? Theme.tintPressed : Theme.keyPressed
        }
        return selected ? Theme.tint : Theme.key
    }
    opacity: enabled ? 1.0 : 0.45

    Text {
        anchors.fill: parent
        anchors.leftMargin: 8
        anchors.rightMargin: 8
        text: btn.text
        color: btn.danger ? Theme.danger : (btn.selected ? Theme.accent : Theme.white)
        font.family: btn.mono ? Theme.fontMono : Theme.fontSans
        font.pixelSize: btn.fontSize
        font.weight: Font.Medium
        horizontalAlignment: Text.AlignHCenter
        verticalAlignment: Text.AlignVCenter
        elide: Text.ElideRight
    }

    Timer {
        id: repeatDelay
        interval: 380
        repeat: false
        onTriggered: {
            if (btn.repeatable && mouse.pressed && btn.enabled) {
                repeatTick.start()
            }
        }
    }

    Timer {
        id: repeatTick
        interval: 65
        repeat: true
        onTriggered: {
            if (btn.repeatable && mouse.pressed && btn.enabled) {
                btn.clicked()
            } else {
                stop()
            }
        }
    }

    MouseArea {
        id: mouse
        anchors.fill: parent
        enabled: btn.enabled
        onPressed: {
            if (btn.repeatable) {
                btn.clicked()
                repeatDelay.restart()
            }
        }
        onReleased: {
            repeatDelay.stop()
            repeatTick.stop()
        }
        onCanceled: {
            repeatDelay.stop()
            repeatTick.stop()
        }
        onClicked: {
            if (!btn.repeatable) {
                btn.clicked()
            }
        }
    }
}
