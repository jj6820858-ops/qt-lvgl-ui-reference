pragma ComponentBehavior: Bound
import QtQuick

Item {
    id: root
    property var rows: []
    property bool medianVisible: false
    property bool boxZoomEnabled: false
    property string field: "frequency_hz"
    property int windowSize: 120
    property int selected: -1
    readonly property var sample: selected >= 0 && selected < plotRows.length ? plotRows[selected] : ({})

    // Streaming continues while the user examines a snapshot of the retained samples.
    property var snapshot: null
    readonly property bool exploring: snapshot !== null
    readonly property var plotRows: exploring ? snapshot : rows
    property real manualStart: 0
    property real manualWidth: 1
    property bool manualY: false
    property real manualLow: 0
    property real manualHeight: 1
    readonly property var timeline: {
        const positions = [];
        let position = 0, lastStep = 1, minStep = Infinity;
        for (let i = 0; i < plotRows.length; ++i) {
            if (i > 0) {
                const step = plotRows[i].device_ms - plotRows[i - 1].device_ms;
                if (plotRows[i].segment === plotRows[i - 1].segment && step > 0 && isFinite(step)) {
                    lastStep = step;
                    minStep = Math.min(minStep, step);
                }
                // A new device boot/segment may start its timebase from zero.
                position += lastStep;
            }
            positions.push(position);
        }
        return { positions: positions, end: Math.max(1, position),
                 minWidth: isFinite(minStep) ? minStep : 1 };
    }
    readonly property real xStart: exploring ? manualStart :
        (timeline.positions[Math.max(0, plotRows.length - Math.max(2, windowSize))] || 0)
    readonly property real xSpan: exploring ? manualWidth : Math.max(1, timeline.end - xStart)
    readonly property real xEnd: xStart + xSpan
    readonly property var values: plotRows.map(row => {
        const value = row[field];
        if (typeof value !== "number" || !isFinite(value)) return null;
        if (field === "lcd_count" && (value <= 0 || (row.lcd_status && row.lcd_status !== "OK"))) return null;
        return value;
    })
    readonly property var visibleRange: {
        const positions = timeline.positions;
        let first = 0, last = positions.length - 1;
        while (first <= last && positions[first] < xStart) ++first;
        while (last >= first && positions[last] > xEnd) --last;
        return { first: first, last: last };
    }
    readonly property var statistics: {
        const first = visibleRange.first, last = visibleRange.last;
        let low = Infinity, high = -Infinity;
        const recent = [];
        const segment = last >= first ? plotRows[last].segment : undefined;
        for (let i = first; i <= last; ++i) {
            const v = values[i];
            if (v === null) continue;
            low = Math.min(low, v);
            high = Math.max(high, v);
            if (plotRows[i].segment === segment) recent.push(v);
        }
        // Include the interpolated trace at the plot edges when zoomed between samples.
        for (const [index, edge] of [[first - 1, xStart], [last, xEnd]]) {
            if (index < 0 || index + 1 >= plotRows.length || values[index] === null || values[index + 1] === null ||
                plotRows[index].segment !== plotRows[index + 1].segment) continue;
            const a = timeline.positions[index], b = timeline.positions[index + 1];
            if (edge <= a || edge >= b) continue;
            const v = values[index] + (values[index + 1] - values[index]) * (edge - a) / (b - a);
            low = Math.min(low, v);
            high = Math.max(high, v);
        }
        recent.sort((a,b) => a - b);
        const count = recent.length;
        const mid = count ? (recent[(count - 1) >> 1] + recent[count >> 1]) / 2 : null;
        const valid = isFinite(low);
        const pad = valid ? Math.max((high - low) * 0.06, Math.abs(high) * 0.0001,
                                      field === "count_ticks" || field === "lcd_count" ? 1 : 0.001) : 1;
        return { valid: valid, low: valid ? Math.max(0, low - pad) : 0, high: valid ? high + pad : 1,
                 median: mid, count: count, peak: count ? recent[count - 1] - recent[0] : 0 };
    }
    readonly property real yLow: manualY ? manualLow : statistics.low
    readonly property real ySpan: manualY ? manualHeight : Math.max(1e-9, statistics.high - statistics.low)
    readonly property string statsText: statistics.count ? "本段可见 " + statistics.count + " 点　中位 " +
        Number(statistics.median.toFixed(4)) + "　峰峰 " + Number(statistics.peak.toFixed(4)) : ""

    readonly property real plotLeft: 82
    readonly property real plotTop: 40
    readonly property real plotWidth: width - plotLeft - 18
    readonly property real plotHeight: height - plotTop - 32
    readonly property color signalColor: "#8cdcff"
    readonly property color medianColor: "#ffce84"
    readonly property string seriesLabel: field === "count_ticks" ? "原始计数" :
        field === "lcd_count" ? "OLED 计数" : field === "pa0_hz" ? "时基校验 / Hz" : "单次频率 / Hz"

    function resetView() {
        if (pointer) pointer.cancelBox();
        selected = -1;
        manualY = false;
        snapshot = null;
    }
    function holdView() {
        if (exploring || !rows.length) return;
        manualStart = xStart;
        manualWidth = xSpan;
        snapshot = rows.slice();
    }
    function clamp(value, min, max) { return Math.min(max, Math.max(min, value)); }
    function setTimeRange(left, span) {
        manualWidth = clamp(span, Math.min(timeline.minWidth, timeline.end), timeline.end);
        manualStart = clamp(left, 0, timeline.end - manualWidth);
    }
    function inside(x, y) {
        return plotWidth > 0 && plotHeight > 0 && x >= plotLeft && x <= plotLeft + plotWidth &&
               y >= plotTop && y <= plotTop + plotHeight;
    }
    function zoomAt(x, y, factor, horizontal, vertical) {
        if (!plotRows.length || !inside(x, y) || !isFinite(factor) || factor <= 0) return;
        holdView();
        if (vertical) {
            const fraction = 1 - (y - plotTop) / plotHeight;
            const anchor = yLow + fraction * ySpan;
            const span = clamp(ySpan * factor, Math.max(1e-9, Math.abs(anchor) * 1e-12), 1e16);
            manualLow = anchor - fraction * span;
            manualHeight = span;
            manualY = true;
        }
        if (horizontal) {
            const fraction = (x - plotLeft) / plotWidth;
            const span = clamp(xSpan * factor, Math.min(timeline.minWidth, timeline.end), timeline.end);
            setTimeRange(xStart + fraction * (xSpan - span), span);
        }
    }
    function zoomToRect(rect) {
        const middleX = xStart + (rect.x + rect.width / 2 - plotLeft) * xSpan / plotWidth;
        const spanX = clamp(rect.width * xSpan / plotWidth, Math.min(timeline.minWidth, timeline.end), timeline.end);
        const middleY = yLow + (1 - (rect.y + rect.height / 2 - plotTop) / plotHeight) * ySpan;
        const spanY = Math.max(rect.height * ySpan / plotHeight, Math.abs(middleY) * 1e-12, 1e-9);
        manualLow = middleY - spanY / 2;
        manualHeight = spanY;
        manualY = true;
        setTimeRange(middleX - spanX / 2, spanX);
    }
    function selectAt(x) {
        if (!plotRows.length) return;
        const first = visibleRange.first, last = visibleRange.last;
        if (first > last) return;
        const position = xStart + (x - plotLeft) * xSpan / plotWidth;
        let nearest = first;
        for (let i = first + 1; i <= last; ++i)
            if (Math.abs(timeline.positions[i] - position) < Math.abs(timeline.positions[nearest] - position)) nearest = i;
        holdView();
        selected = nearest;
    }
    function axisLabel(position, index, useTime) {
        if (!plotRows.length || index < 0 || index >= plotRows.length) return "";
        if (!useTime || !isFinite(plotRows[index].device_ms)) return "#" + plotRows[index].seq;
        const ms = plotRows[index].device_ms + position - timeline.positions[index];
        return (ms / 1000).toFixed(xSpan < 1000 ? 3 : 2) + " s";
    }
    onWindowSizeChanged: resetView()
    onPlotRowsChanged: canvas.requestPaint()
    onXStartChanged: canvas.requestPaint()
    onXSpanChanged: canvas.requestPaint()
    onYLowChanged: canvas.requestPaint()
    onYSpanChanged: canvas.requestPaint()
    onMedianVisibleChanged: canvas.requestPaint()
    onFieldChanged: { resetView(); canvas.requestPaint(); }
    onSelectedChanged: canvas.requestPaint()
    onBoxZoomEnabledChanged: if (pointer) pointer.cancelBox()
    Keys.onEscapePressed: event => {
        event.accepted = pointer.boxing;
        pointer.cancelBox();
    }

    Rectangle {
        anchors.fill: parent
        radius: 12
        color: "#68101e2a"
        border.color: "#5994a8b8"
    }
    Canvas {
        id: canvas
        anchors.fill: parent
        onWidthChanged: requestPaint()
        onHeightChanged: requestPaint()
        onPaint: {
            const c = getContext("2d");
            c.reset();
            c.clearRect(0, 0, width, height);
            const l = root.plotLeft, t = root.plotTop, w = root.plotWidth, h = root.plotHeight;
            const r = l + w, b = t + h;
            if (w <= 0 || h <= 0) return;
            const plotRows = root.plotRows, positions = root.timeline.positions, values = root.values;
            const stats = root.statistics, first = root.visibleRange.first, last = root.visibleRange.last;
            const x = i => l + w * (positions[i] - root.xStart) / root.xSpan;
            const y = v => b - h * (v - root.yLow) / root.ySpan;
            c.font = '13px "Microsoft YaHei"';
            c.strokeStyle = "rgba(194, 215, 227, 0.22)";
            c.lineWidth = 1;
            c.beginPath();
            for (let j = 0; j <= 4; ++j) {
                const yy = Math.round(t + h * j / 4) + 0.5;
                c.moveTo(l, yy);
                c.lineTo(r, yy);
            }
            c.stroke();
            if (!stats.valid) {
                c.textAlign = "center";
                const message = plotRows.length ? "当前窗口没有该项读数" : "等待采样数据";
                const messageWidth = c.measureText(message).width + 20;
                c.clearRect((width - messageWidth) / 2, height / 2 - 14, messageWidth, 22);
                c.fillStyle = "#deebf3";
                c.fillText(message, width / 2, height / 2 + 2);
            } else {
                c.fillStyle = "#d3e3ef";
                c.textAlign = "right";
                const precision = root.clamp(Math.ceil(Math.log10(Math.max(1, Math.abs(root.yLow), Math.abs(root.yLow + root.ySpan)) / root.ySpan)) + 3, 4, 14);
                for (let j = 0; j <= 4; ++j) {
                    const value = root.yLow + root.ySpan * (1 - j / 4);
                    c.fillText(Number(value.toPrecision(precision)).toString(), l - 9, t + h * j / 4 + 4);
                }
            }
            if (!plotRows.length) return;
            const leftRef = Math.min(plotRows.length - 1, first), rightRef = Math.max(0, last);
            const useTime = plotRows[leftRef].segment === plotRows[rightRef].segment;
            c.fillStyle = "#d3e3ef";
            c.textAlign = "left";
            c.fillText(root.axisLabel(root.xStart, leftRef, useTime), l, b + 21);
            c.textAlign = "right";
            c.fillText(root.axisLabel(root.xEnd, rightRef, useTime), r, b + 21);
            if (!stats.valid) return;
            c.save();
            c.beginPath();
            c.rect(l, t, w, h);
            c.clip();
            if (root.medianVisible && stats.median !== null) {
                let segmentStart = last;
                while (segmentStart > 0 && plotRows[segmentStart - 1].segment === plotRows[last].segment) --segmentStart;
                c.setLineDash([5, 4]);
                c.strokeStyle = root.medianColor;
                c.beginPath();
                c.moveTo(Math.max(l, x(segmentStart)), y(stats.median));
                c.lineTo(r, y(stats.median));
                c.stroke();
                c.setLineDash([]);
            }
            c.strokeStyle = root.signalColor;
            c.fillStyle = root.signalColor;
            c.lineWidth = 2;
            c.beginPath();
            let pen = false;
            for (let i = Math.max(0, first - 1); i <= Math.min(plotRows.length - 1, last + 1); ++i) {
                if (values[i] === null) {
                    pen = false;
                    continue;
                }
                if (pen && plotRows[i].segment === plotRows[i - 1].segment) {
                    c.lineTo(x(i), y(values[i]));
                } else {
                    c.moveTo(x(i), y(values[i]));
                    if (i + 1 === plotRows.length || values[i + 1] === null || plotRows[i + 1].segment !== plotRows[i].segment)
                        c.fillRect(x(i) - 2, y(values[i]) - 2, 4, 4);
                }
                pen = true;
            }
            c.stroke();
            const ix = root.selected;
            if (ix >= first && ix <= last && values[ix] !== null) {
                c.beginPath();
                c.arc(x(ix), y(values[ix]), 5, 0, 2 * Math.PI);
                c.fillStyle = "#122f44";
                c.fill();
                c.strokeStyle = "#e1f4ff";
                c.stroke();
            }
            c.restore();
        }
    }
    MouseArea {
        id: pointer
        anchors.fill: parent
        preventStealing: true
        acceptedButtons: Qt.LeftButton
        cursorShape: dragging && !boxing ? Qt.ClosedHandCursor : Qt.CrossCursor
        property bool dragging: false
        property bool suppressClick: false
        property bool boxing: false
        property bool canceledGesture: false
        property bool frozeLive: false
        readonly property real dragThreshold: 6
        property point origin
        property point endPoint
        readonly property rect box: Qt.rect(Math.min(origin.x, endPoint.x), Math.min(origin.y, endPoint.y),
                                            Math.abs(endPoint.x - origin.x), Math.abs(endPoint.y - origin.y))
        property rect initialRange
        property bool startedWithY: false
        function limitPoint(x, y) {
            return Qt.point(root.clamp(x, root.plotLeft, root.plotLeft + root.plotWidth),
                            root.clamp(y, root.plotTop, root.plotTop + root.plotHeight));
        }
        function cancelBox() {
            if (!boxing) return;
            if (frozeLive) root.snapshot = null;
            boxing = false;
            dragging = false;
            canceledGesture = true;
        }
        onPressed: mouse => {
            if (!root.plotRows.length || !root.inside(mouse.x, mouse.y)) { mouse.accepted = false; return; }
            origin = Qt.point(mouse.x, mouse.y);
            endPoint = origin;
            dragging = false;
            boxing = root.boxZoomEnabled || !!(mouse.modifiers & Qt.ShiftModifier);
            canceledGesture = false;
            frozeLive = false;
            suppressClick = boxing;
            if (boxing) root.forceActiveFocus(Qt.MouseFocusReason);
            initialRange = Qt.rect(root.xStart, root.yLow, root.xSpan, root.ySpan);
            startedWithY = root.manualY;
        }
        onPositionChanged: mouse => {
            if (!pressed || canceledGesture) return;
            const dx = mouse.x - origin.x, dy = mouse.y - origin.y;
            if (!dragging) {
                if (Math.max(Math.abs(dx), Math.abs(dy)) < dragThreshold) return;
                frozeLive = boxing && !root.exploring;
                root.holdView();
                dragging = true;
                suppressClick = true;
            }
            if (boxing) {
                endPoint = limitPoint(mouse.x, mouse.y);
                return;
            }
            root.setTimeRange(initialRange.x - dx * initialRange.width / root.plotWidth, initialRange.width);
            if (startedWithY || Math.abs(dy) >= dragThreshold) {
                root.manualLow = initialRange.y + dy * initialRange.height / root.plotHeight;
                root.manualHeight = initialRange.height;
                root.manualY = true;
            }
        }
        onReleased: mouse => {
            if (boxing) {
                endPoint = limitPoint(mouse.x, mouse.y);
                if (dragging && box.width >= dragThreshold && box.height >= dragThreshold) {
                    root.zoomToRect(box);
                    boxing = false;
                } else {
                    cancelBox();
                }
            }
            dragging = false;
        }
        onClicked: mouse => {
            if (!suppressClick && root.inside(mouse.x, mouse.y)) root.selectAt(mouse.x);
            dragging = false;
        }
        onCanceled: { cancelBox(); dragging = false; }
        onDoubleClicked: mouse => { root.resetView(); mouse.accepted = true; }
        onWheel: wheel => {
            if (pressed) { wheel.accepted = true; return; }
            const delta = wheel.angleDelta.y || wheel.angleDelta.x || wheel.pixelDelta.y || wheel.pixelDelta.x;
            if (!delta || !root.inside(wheel.x, wheel.y) || !root.plotRows.length) { wheel.accepted = false; return; }
            const shift = !!(wheel.modifiers & Qt.ShiftModifier), both = !!(wheel.modifiers & Qt.ControlModifier);
            const steps = root.clamp(delta / 120, -8, 8);
            root.zoomAt(wheel.x, wheel.y, Math.pow(1.25, -steps), !shift || both, shift || both);
            wheel.accepted = true;
        }
    }
    Rectangle {
        objectName: "trendZoomSelection"
        visible: pointer.boxing && pointer.dragging
        x: pointer.box.x
        y: pointer.box.y
        width: pointer.box.width
        height: pointer.box.height
        color: "#397accff"
        border.width: 1
        border.color: "#cef1ff"
    }
    Row {
        anchors.left: parent.left
        anchors.top: parent.top
        anchors.leftMargin: 15
        anchors.topMargin: 9
        spacing: 7
        Rectangle {
            width: 16
            height: 3
            radius: 1.5
            color: root.signalColor
            anchors.verticalCenter: parent.verticalCenter
        }
        Text {
            text: root.seriesLabel
            color: "#eff7fc"
            font.pixelSize: 12
        }
        Row {
            visible: root.medianVisible
            spacing: 2
            anchors.verticalCenter: parent.verticalCenter
            Repeater {
                model: 3
                Rectangle { width: 4; height: 2; color: root.medianColor }
            }
        }
        Text {
            visible: root.medianVisible
            text: "本段中位线"
            color: "#ffdfad"
            font.pixelSize: 12
        }
    }
}
