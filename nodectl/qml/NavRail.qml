import QtQuick

Rectangle {
    id: rail

    property string activeSection: "Overview"
    signal navigate(string section)

    width: 272
    height: Theme.canvasHeight
    color: Theme.rail

    // Right rail 1px divider (x: 271)
    Rectangle {
        x: 271
        y: 0
        width: 1
        height: parent.height
        color: Theme.border
    }

    // NodeCtl server mark vector icon (exact Penpot lines 406-426)
    Canvas {
        x: 68
        y: 60
        width: 72
        height: 58
        onPaint: {
            var ctx = getContext("2d")
            ctx.clearRect(0, 0, width, height)
            ctx.strokeStyle = Theme.accent.toString()
            ctx.lineWidth = 4
            ctx.lineCap = "round"
            ctx.lineJoin = "round"

            function drawPoly(pts) {
                ctx.beginPath()
                ctx.moveTo(pts[0][0] - 68, pts[0][1] - 60)
                for (var i = 1; i < pts.length; ++i) {
                    ctx.lineTo(pts[i][0] - 68, pts[i][1] - 60)
                }
                ctx.stroke()
            }

            drawPoly([[76,64],[130,64],[135,69],[135,84],[76,84],[72,80],[72,68],[76,64]])
            drawPoly([[76,94],[135,94],[135,110],[131,114],[76,114],[72,110],[72,98],[76,94]])
            drawPoly([[82,74],[88,74]])
            drawPoly([[82,104],[88,104]])
            drawPoly([[112,74],[125,74]])
            drawPoly([[112,104],[125,104]])
        }
    }

    Text {
        x: 72
        y: 145
        width: 188
        text: "NodeCtl"
        color: Theme.white
        font.family: Theme.fontSans
        font.pixelSize: 31
        font.weight: Font.DemiBold
    }

    Text {
        x: 72
        y: 195
        width: 188
        text: "Personal VPS"
        color: Theme.sub
        font.family: Theme.fontSans
        font.pixelSize: 21
        font.weight: Font.Normal
    }

    // 4 Primary Navigation Destinations (64px notch-safe inset)
    Repeater {
        model: ["Overview", "Workloads", "Device", "Terminal"]

        Rectangle {
            id: navItem
            required property int index
            required property string modelData

            readonly property bool selected: rail.activeSection === modelData

            x: 64
            y: 322 + index * 100
            width: 192
            height: 80
            radius: Theme.radiusTab
            color: selected ? Theme.tint : (navMouse.pressed ? Theme.key : "transparent")

            Canvas {
                id: glyph
                x: 16
                y: 24
                width: 34
                height: 34

                property bool active: navItem.selected
                onActiveChanged: requestPaint()

                onPaint: {
                    var ctx = getContext("2d")
                    ctx.clearRect(0, 0, width, height)
                    ctx.strokeStyle = active ? Theme.accent.toString() : Theme.muted.toString()
                    ctx.lineWidth = 2.8
                    ctx.lineCap = "round"
                    ctx.lineJoin = "round"

                    function drawLines(lines) {
                        for (var k = 0; k < lines.length; ++k) {
                            var pts = lines[k]
                            ctx.beginPath()
                            ctx.moveTo(pts[0][0], pts[0][1])
                            for (var j = 1; j < pts.length; ++j) {
                                ctx.lineTo(pts[j][0], pts[j][1])
                            }
                            ctx.stroke()
                        }
                    }

                    if (navItem.modelData === "Overview") {
                        drawLines([
                            [[3,4],[14,4],[14,14],[3,14],[3,4]],
                            [[19,4],[29,4],[29,14],[19,14],[19,4]],
                            [[3,19],[14,19],[14,29],[3,29],[3,19]],
                            [[19,19],[29,19],[29,29],[19,29],[19,19]]
                        ])
                    } else if (navItem.modelData === "Workloads") {
                        drawLines([
                            [[2,10],[16,3],[30,10],[16,17],[2,10]],
                            [[2,17],[16,24],[30,17]],
                            [[2,24],[16,31],[30,24]]
                        ])
                    } else if (navItem.modelData === "Device") {
                        drawLines([
                            [[9,3],[23,3],[25,5],[25,27],[23,29],[9,29],[7,27],[7,5],[9,3]],
                            [[13,24],[19,24]]
                        ])
                    } else {
                        drawLines([
                            [[3,7],[12,16],[3,25]],
                            [[16,25],[29,25]]
                        ])
                    }
                }
            }

            Text {
                x: 59
                y: 25
                width: 130
                text: navItem.modelData
                color: navItem.selected ? Theme.accent : Theme.muted
                font.family: Theme.fontSans
                font.pixelSize: 21
                font.weight: navItem.selected ? Font.DemiBold : Font.Medium
            }

            MouseArea {
                id: navMouse
                anchors.fill: parent
                onClicked: rail.navigate(navItem.modelData)
            }
        }
    }

    // Bottom live host status footer
    Rectangle {
        x: 74
        y: 835
        width: 12
        height: 12
        radius: 6
        color: telemetry.online ? Theme.green : Theme.danger
    }

    Text {
        x: 100
        y: 821
        width: 150
        text: telemetry.online ? "Online" : "Offline"
        color: Theme.muted
        font.family: Theme.fontSans
        font.pixelSize: 24
        font.weight: Font.Medium
    }

    Text {
        x: 72
        y: 870
        width: 188
        text: telemetry.uptimeText
        color: Theme.white
        font.family: Theme.fontMono
        font.pixelSize: 21
        font.weight: Font.Normal
    }

    Text {
        x: 72
        y: 916
        width: 192
        text: telemetry.osKernelText
        color: Theme.muted
        font.family: Theme.fontSans
        font.pixelSize: 19
        font.weight: Font.Normal
        elide: Text.ElideRight
    }

    Rectangle {
        x: 72
        y: 974
        width: 180
        height: 1
        color: Theme.border
    }

    Text {
        x: 72
        y: 998
        width: 188
        text: telemetry.hardwareModel
        color: Theme.sub
        font.family: Theme.fontSans
        font.pixelSize: 20
        font.weight: Font.Medium
    }
}
