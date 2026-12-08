pragma Singleton
import QtQuick

QtObject {
    // Design canvas dimensions (1:1 native landscape AMOLED)
    readonly property int canvasWidth: 2400
    readonly property int canvasHeight: 1080
    readonly property int notchInset: 64

    // Exact Astra 6.2 Penpot color palette
    readonly property color bg: "#101315"
    readonly property color rail: "#14181A"
    readonly property color surface: "#191D20"
    readonly property color hero: "#1D2225"
    readonly property color viewportBg: "#111517"

    readonly property color border: "#343A3D"
    readonly property color key: "#262C30"
    readonly property color keyPressed: "#31383D"
    readonly property color track: "#373F42"
    readonly property color cellBorder: "#596567"

    readonly property color white: "#EEF0ED"
    readonly property color muted: "#B6BEBC"
    readonly property color sub: "#929E9C"

    readonly property color accent: "#FFAC83"
    readonly property color tint: "#3B2D28"
    readonly property color tintPressed: "#4A3832"
    readonly property color chartFill: "#3D302C"

    readonly property color green: "#86D4A9"
    readonly property color greenBg: "#21342B"
    readonly property color danger: "#F2A29B"
    readonly property color dangerBg: "#392323"
    readonly property color meterSecondary: "#93A3A2"

    // Typography
    readonly property string fontSans: "Inter"
    readonly property string fontMono: "JetBrains Mono"

    // Radii
    readonly property int radiusCard: 20
    readonly property int radiusTab: 14
    readonly property int radiusButton: 12
    readonly property int radiusPill: 21
}
