import QtQuick

Rectangle {
    property bool hero: false

    color: hero ? Theme.hero : Theme.surface
    border.color: Theme.border
    border.width: 1
    radius: Theme.radiusCard
}
