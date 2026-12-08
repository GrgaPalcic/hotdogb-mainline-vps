import QtQuick
import NodeCtl 1.0

Item {
    id: termPage
    width: Theme.canvasWidth
    height: Theme.canvasHeight

    property bool keyboardVisible: true

    // Capture physical USB / Bluetooth keyboard input when Terminal screen is active
    focus: visible
    Keys.onPressed: function(event) {
        if (!visible) return
        if (event.key === Qt.Key_Shift || event.key === Qt.Key_Control ||
            event.key === Qt.Key_Alt || event.key === Qt.Key_Meta) {
            return
        }
        terminal.sendQtKey(event.key, event.modifiers, event.text)
        event.accepted = true
    }

    // Terminal Work Surface Card: (328, 16, 2016, 1048)
    Card {
        id: workCard
        x: 328
        y: 16
        width: 2016
        height: 1048

        // Dynamic tab buttons (Shell, Journal, + extra tabs up to 4)
        Repeater {
            model: terminal.tabs

            ActionButton {
                required property int index
                required property var modelData

                x: 24 + index * 240
                y: 12
                width: 225
                height: 70
                text: modelData.title
                mono: true
                fontSize: 23
                selected: terminal.activeIndex === index
                onClicked: {
                    terminal.selectTab(index)
                    termPage.forceActiveFocus()
                }
            }
        }

        // "+" Add tab button (shown while tabCount < 4)
        ActionButton {
            visible: terminal.tabCount < 4
            x: 24 + terminal.tabCount * 240
            y: 12
            width: 78
            height: 70
            text: "+"
            fontSize: 30
            onClicked: {
                terminal.addTab()
                termPage.forceActiveFocus()
            }
        }

        // Font size controls
        Text {
            x: 1174
            y: 33
            width: 117
            text: "Font"
            color: Theme.muted
            font.family: Theme.fontSans
            font.pixelSize: 22
            font.weight: Font.Medium
            horizontalAlignment: Text.AlignRight
        }

        ActionButton {
            x: 1312
            y: 12
            width: 80
            height: 70
            text: "−"
            fontSize: 28
            enabled: terminal.fontSize > 18
            onClicked: {
                terminal.decreaseFont()
                termPage.forceActiveFocus()
            }
        }

        ActionButton {
            x: 1404
            y: 12
            width: 80
            height: 70
            text: "+"
            fontSize: 28
            enabled: terminal.fontSize < 38
            onClicked: {
                terminal.increaseFont()
                termPage.forceActiveFocus()
            }
        }

        // Keyboard show/hide toggle (expands viewport 540px <-> 860px)
        ActionButton {
            x: 1512
            y: 12
            width: 480
            height: 70
            text: termPage.keyboardVisible ? "Hide keyboard" : "Show keyboard"
            selected: termPage.keyboardVisible
            fontSize: 23
            onClicked: {
                termPage.keyboardVisible = !termPage.keyboardVisible
                termPage.forceActiveFocus()
            }
        }

        // Live PTY Viewport (#111517, r=12)
        Rectangle {
            id: viewportFrame
            x: 24
            y: 92
            width: 1968
            height: termPage.keyboardVisible ? 540 : 860
            radius: Theme.radiusButton
            color: Theme.viewportBg
            clip: true

            TerminalCanvas {
                id: termCanvas
                anchors.fill: parent
                manager: terminal
                fontSize: terminal.fontSize
            }

            // Touch vertical drag scrollback + tap to focus hardware keyboard
            MouseArea {
                anchors.fill: parent
                property real lastY: 0
                property real accumY: 0

                onPressed: function(mouse) {
                    lastY = mouse.y
                    accumY = 0
                    termPage.forceActiveFocus()
                }
                onPositionChanged: function(mouse) {
                    if (!pressed) return
                    var dy = mouse.y - lastY
                    lastY = mouse.y
                    accumY += dy
                    var stepPx = Math.max(24, terminal.fontSize * 1.4)
                    if (Math.abs(accumY) >= stepPx) {
                        var lines = Math.trunc(accumY / stepPx)
                        termCanvas.scrollLines(lines)
                        accumY -= lines * stepPx
                    }
                }
            }
        }

        // Touch Extra-Keys Strip (y = 644 with keyboard, 964 expanded)
        Repeater {
            model: ["Esc", "Tab", "Ctrl", "Alt", "|", "/", "-", "←", "↓", "↑", "→"]

            ActionButton {
                required property int index
                required property string modelData

                x: 24 + index * 180
                y: termPage.keyboardVisible ? 644 : 964
                width: 164
                height: 72
                text: modelData
                mono: true
                fontSize: 24
                selected: (modelData === "Ctrl" && terminal.ctrlArmed) ||
                          (modelData === "Alt" && terminal.altArmed)
                repeatable: modelData === "←" || modelData === "↓" || modelData === "↑" || modelData === "→"
                onClicked: {
                    if (modelData === "Ctrl") {
                        terminal.toggleCtrl()
                    } else if (modelData === "Alt") {
                        terminal.toggleAlt()
                    } else {
                        terminal.sendSpecialKey(modelData)
                    }
                    termPage.forceActiveFocus()
                }
            }
        }

        // Ergonomic Split Thumb Keyboard (y = 728 inside workCard = 744 global)
        SplitKeyboard {
            visible: termPage.keyboardVisible
            x: 0
            y: 728
            onTextKey: function(ch) {
                terminal.sendText(ch)
                termPage.forceActiveFocus()
            }
            onSpecialKey: function(name) {
                terminal.sendSpecialKey(name)
                termPage.forceActiveFocus()
            }
        }
    }
}
