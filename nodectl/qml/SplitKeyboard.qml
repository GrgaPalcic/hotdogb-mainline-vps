import QtQuick

Item {
    id: kbd

    property bool shifted: false
    property bool symbols: false

    signal textKey(string ch)
    signal specialKey(string name)

    width: 2016
    height: 310

    readonly property var letterRows: [
        { left: ["q", "w", "e", "r", "t"],          right: ["y", "u", "i", "o", "p"],     lw: [180,180,180,180,180], rw: [180,180,180,180,180] },
        { left: ["a", "s", "d", "f", "g"],          right: ["h", "j", "k", "l", ";"],     lw: [180,180,180,180,180], rw: [180,180,180,180,180] },
        { left: ["Shift", "z", "x", "c", "v"],      right: ["b", "n", "m", ".", "⌫"],     lw: [180,180,180,180,180], rw: [180,180,180,180,180] },
        { left: ["?123", ",", "Space"],             right: ["Space", "/", "Enter"],       lw: [194,142,588],         rw: [490,142,292] }
    ]

    readonly property var symbolRows: [
        { left: ["1", "2", "3", "4", "5"],          right: ["6", "7", "8", "9", "0"],     lw: [180,180,180,180,180], rw: [180,180,180,180,180] },
        { left: ["!", "@", "#", "$", "%"],          right: ["^", "&", "*", "(", ")"],     lw: [180,180,180,180,180], rw: [180,180,180,180,180] },
        { left: ["~", "-", "_", "=", "+"],          right: ["[", "]", "{", "}", "⌫"],     lw: [180,180,180,180,180], rw: [180,180,180,180,180] },
        { left: ["ABC", ":", "Space"],              right: ["Space", "\"", "Enter"],      lw: [194,142,588],         rw: [490,142,292] }
    ]

    readonly property var activeRows: symbols ? symbolRows : letterRows

    function handleKey(raw) {
        if (raw === "Shift") {
            shifted = !shifted
            return
        }
        if (raw === "?123") {
            symbols = true
            shifted = false
            return
        }
        if (raw === "ABC") {
            symbols = false
            shifted = false
            return
        }
        if (raw === "⌫") {
            specialKey("Backspace")
            return
        }
        if (raw === "Enter") {
            specialKey("Enter")
            return
        }
        if (raw === "Space") {
            textKey(" ")
            return
        }

        var out = raw
        if (!symbols && shifted) {
            if (raw === ";") out = ":"
            else if (raw === ",") out = "<"
            else if (raw === ".") out = ">"
            else if (raw === "/") out = "?"
            else out = raw.toUpperCase()
            shifted = false
        }
        textKey(out)
    }

    function displayLabel(raw) {
        if (!symbols && shifted) {
            if (raw === ";") return ":"
            if (raw === ",") return "<"
            if (raw === ".") return ">"
            if (raw === "/") return "?"
            if (raw.length === 1) return raw.toUpperCase()
        }
        return raw
    }

    function xOffset(widths, idx) {
        var acc = 0
        for (var i = 0; i < idx; ++i) {
            acc += widths[i] + 12
        }
        return acc
    }

    Repeater {
        model: 4

        Item {
            id: rowContainer
            required property int index
            readonly property var rowSpec: kbd.activeRows[index]
            readonly property int rowY: index * 80

            x: 0
            y: rowY
            width: kbd.width
            height: 70

            // Left thumb half (starts at x=24 inside Terminal card)
            Repeater {
                model: rowContainer.rowSpec.left.length

                ActionButton {
                    required property int index
                    readonly property string rawKey: rowContainer.rowSpec.left[index]

                    x: 24 + kbd.xOffset(rowContainer.rowSpec.lw, index)
                    y: 0
                    width: rowContainer.rowSpec.lw[index]
                    height: 70
                    text: kbd.displayLabel(rawKey)
                    mono: rawKey.length === 1
                    fontSize: 23
                    selected: (rawKey === "Shift" && kbd.shifted) || (rawKey === "ABC" && kbd.symbols)
                    onClicked: kbd.handleKey(rawKey)
                }
            }

            // Right thumb half (starts at x=1032 inside Terminal card — 60px center thumb gutter)
            Repeater {
                model: rowContainer.rowSpec.right.length

                ActionButton {
                    required property int index
                    readonly property string rawKey: rowContainer.rowSpec.right[index]

                    x: 1032 + kbd.xOffset(rowContainer.rowSpec.rw, index)
                    y: 0
                    width: rowContainer.rowSpec.rw[index]
                    height: 70
                    text: kbd.displayLabel(rawKey)
                    mono: rawKey.length === 1
                    fontSize: 23
                    selected: rawKey === "Enter"
                    repeatable: rawKey === "⌫"
                    onClicked: kbd.handleKey(rawKey)
                }
            }
        }
    }
}
