import QtQuick

Canvas {
    id: plot

    property var samples: []

    onSamplesChanged: requestPaint()
    onWidthChanged: requestPaint()
    onHeightChanged: requestPaint()

    onPaint: {
        var ctx = getContext("2d")
        ctx.clearRect(0, 0, width, height)

        // 3 horizontal guide lines matching Penpot (y = 8, 108, 208)
        ctx.fillStyle = Theme.border.toString()
        for (var g = 0; g < 3; ++g) {
            ctx.fillRect(0, 8 + g * 100, width, 1)
        }

        var data = plot.samples
        if (!data || data.length < 2) return

        // Keep 42% floor so low idle CPU matches the Astra 6.2 silhouette, expand smoothly up to 100%
        var peak = 42.0
        for (var k = 0; k < data.length; ++k) {
            var v = Number(data[k])
            if (v > peak) peak = Math.min(100.0, v * 1.12)
        }

        var n = data.length
        var padX = 6.0
        var padY = 6.0
        var spanX = width - 2 * padX
        var spanY = height - 2 * padY

        var pts = []
        for (var i = 0; i < n; ++i) {
            var px = padX + i * spanX / (n - 1)
            var val = Math.max(0.0, Math.min(peak, Number(data[i])))
            var py = height - padY - (val * spanY / peak)
            pts.push({ x: px, y: py })
        }

        // Area under curve (#3D302C)
        ctx.beginPath()
        ctx.moveTo(pts[0].x, pts[0].y)
        for (var a = 1; a < pts.length; ++a) {
            ctx.lineTo(pts[a].x, pts[a].y)
        }
        ctx.lineTo(pts[pts.length - 1].x, height - 1)
        ctx.lineTo(pts[0].x, height - 1)
        ctx.closePath()
        ctx.fillStyle = Theme.chartFill.toString()
        ctx.fill()

        // Apricot trace line (4px)
        ctx.beginPath()
        ctx.moveTo(pts[0].x, pts[0].y)
        for (var t = 1; t < pts.length; ++t) {
            ctx.lineTo(pts[t].x, pts[t].y)
        }
        ctx.strokeStyle = Theme.accent.toString()
        ctx.lineWidth = 4
        ctx.lineCap = "round"
        ctx.lineJoin = "round"
        ctx.stroke()

        // Endpoint marker (10x10 circle, r=5)
        var last = pts[pts.length - 1]
        ctx.beginPath()
        ctx.arc(last.x, last.y, 5, 0, Math.PI * 2)
        ctx.fillStyle = Theme.accent.toString()
        ctx.fill()
    }
}
