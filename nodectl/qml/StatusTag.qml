import QtQuick

Rectangle {
    id: pill

    property string text: ""
    property color tone: Theme.green
    property color bgColor: tone === Theme.green ? Theme.greenBg : Theme.tint

    height: 42
    radius: Theme.radiusPill
    color: bgColor

    Text {
        anchors.fill: parent
        anchors.leftMargin: 8
        anchors.rightMargin: 8
        text: pill.text
        color: pill.tone
        font.family: Theme.fontSans
        font.pixelSize: 20
        font.weight: Font.Medium
        horizontalAlignment: Text.AlignHCenter
        verticalAlignment: Text.AlignVCenter
    }
}
