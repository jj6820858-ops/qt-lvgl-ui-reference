import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import QtQuick.Dialogs

ApplicationWindow {
    id: win
    width: 1170
    height: 740
    minimumWidth: 880
    minimumHeight: 600
    visible: true
    title: "频率计工作台"
    readonly property var frame: typeof windowFrame !== "undefined" ? windowFrame : null
    readonly property bool hasCaption: Qt.platform.os === "windows" && frame !== null
    flags: hasCaption ? Qt.Window | Qt.FramelessWindowHint | Qt.WindowSystemMenuHint |
                        Qt.WindowMinMaxButtonsHint | Qt.WindowCloseButtonHint : Qt.Window
    color: "#101f29"
    readonly property color ink: "#f6f9fc"
    readonly property color secondaryInk: "#d5e3eb"
    readonly property color ice: "#9addff"
    component Landscape: Image {
        source: Qt.resolvedUrl("sunset-cloud.png")
        fillMode: Image.PreserveAspectCrop
        smooth: true
        Rectangle { anchors.fill: parent; color: "#29071622" }
    }
    background: Landscape { id: atmosphere }
    font.family: "Microsoft YaHei"
    font.pixelSize: 15
    palette.highlight: "#00689b"
    palette.highlightedText: "white"
    palette.button: "#354c58"
    palette.window: "#203541"
    palette.windowText: ink
    palette.base: "#243946"
    palette.text: ink
    palette.buttonText: ink
    palette.mid: "#657e8f"
    property var s: desk.ui
    property int tab: 0
    property string session: ""
    property var current: s.online ? (s.latest || ({})) : ({})
    property var picked: trend.sample
    property var reading: tab === 1 ? (picked.seq !== undefined ? picked : (desk.points.length ? desk.points[desk.points.length - 1] : ({}))) : current
    readonly property bool referenceReading: reading.type === "reference"
    readonly property string lcdStatus: reading.lcd_status || (reading.lcd_count > 0 ? "OK" : "")
    readonly property real oledFrequency: lcdStatus === "OK" && reading.lcd_count > 0 &&
                                          reading.base_eighth_hz > 0 && reading.reference_nominal_hz > 0 && reading.periods > 0 ?
                                              reading.base_eighth_hz / 80000000 * reading.reference_nominal_hz * reading.periods / reading.lcd_count : NaN
    readonly property string oledReading: {
        switch (lcdStatus) {
        case "WAIT": return "等待采样";
        case "UNSTABLE": return "批次不一致";
        case "TIMEOUT": return "采样超时";
        case "ZERO": return "计数为零";
        case "LOW_RES": return "分辨率不足";
        default: return freq(oledFrequency);
        }
    }
    readonly property string sampleState: {
        if (reading.seq === undefined) {
            if (tab === 1) return "暂无历史样本";
            if (s.online) return "等待仪器采样";
            if (s.bridgeOnline) return "等待主控应答";
            return s.connection || "仪器离线";
        }
        if (referenceReading) return reading.pa0_hz > 0 ? "时基校验" : "未检测到时基脉冲";
        switch (reading.device_status) {
        case "OK": return "有效样本";
        case "LOW_RES": return "计数分辨率不足";
        case "UNSTABLE": return "边沿间隔不稳定";
        case "TIMEOUT": return "采样超时";
        case "ZERO": return "计数为零";
        case "WAIT": return "正在采样";
        default: return reading.device_status || "状态未知";
        }
    }
    property bool draftEdited: false
    function syncConfig() {
        if (!refBox || !periods || !s.ref)
            return;
        if (draftEdited && [100000, 1000000, 10000000][refBox.currentIndex] === s.ref && (periods.currentIndex ? 8 : 1) === s.n)
            draftEdited = false;
        if (!draftEdited) {
            refBox.currentIndex = [100000, 1000000, 10000000].indexOf(s.ref);
            periods.currentIndex = s.n === 8 ? 1 : 0;
        }
    }
    onSChanged: syncConfig()
    function freq(v) {
        if (typeof v !== "number" || !isFinite(v))
            return "—";
        if (v >= 1000000)
            return (v / 1e6).toFixed(6) + " MHz";
        if (v >= 1000)
            return (v / 1000).toFixed(3) + " kHz";
        return v.toFixed(3) + " Hz";
    }
    function timebase(hz) {
        return hz >= 1000000 ? (hz / 1000000) + " MHz" : (hz / 1000) + " kHz";
    }
    function period(v) {
        return v > 0 ? (1e6 / v).toPrecision(5) + " μs" : "—";
    }
    function historyPage(offset) {
        trend.resetView();
        if (session)
            desk.inspect(session, Math.max(0, offset));
    }
    function choose(t) {
        trend.resetView();
        tab = t;
        if (t === 1) {
            if (!session && desk.sessions.length)
                session = desk.sessions[0];
            historyPage(0);
        } else if (t === 0) {
            pauseChart.checked = false;
            desk.live();
        }
    }
    component Card: GlassSurface {
        backdrop: atmosphere
        staticBackdrop: true
        fallbackBlurImage: Qt.resolvedUrl("sunset-frost.jpg")
        blurRadius: 15
        radius: 18
        tint: "#60081c2a"
    }
    component PaneDivider: Item {
        id: grip
        required property bool upright
        implicitWidth: 12
        implicitHeight: 10
        readonly property bool highlighted: SplitHandle.hovered || SplitHandle.pressed
        Rectangle {
            anchors.centerIn: parent
            width: grip.upright ? 2 : parent.width - 24
            height: grip.upright ? parent.height - 24 : 2
            radius: 1
            color: grip.SplitHandle.pressed ? "#a1dfff" : "#74b6d7"
            visible: grip.highlighted
        }
        Rectangle {
            anchors.centerIn: parent
            width: grip.upright ? 3 : 30
            height: grip.upright ? 30 : 3
            radius: 1.5
            color: grip.highlighted ? "#d6f4ff" : "#8ca5b7c2"
        }
    }
    component TitleText: Label {
        font.weight: Font.DemiBold
        font.pixelSize: 18
        color: win.ink
    }
    component Hint: Label {
        color: win.secondaryInk
        font.pixelSize: 14
    }
    component ActionButton: Button {
        id: btn
        property bool prominent: false
        horizontalPadding: 15
        verticalPadding: 6
        hoverEnabled: true
        contentItem: Text {
            text: btn.text
            font: btn.font
            color: !btn.enabled ? "#b6c4cd" : btn.prominent ? "#0b2638" : win.ink
            horizontalAlignment: Text.AlignHCenter
            verticalAlignment: Text.AlignVCenter
        }
        background: Rectangle {
            implicitHeight: 34
            radius: height / 2
            color: !btn.enabled ? "#72202e38" :
                   btn.prominent ? (btn.down ? "#82cbe6" : btn.hovered ? "#d0f2ff" : "#aadef4") :
                   btn.down ? "#bd354d5b" : btn.hovered ? "#a34b6571" : "#8c203440"
            border.color: btn.visualFocus ? "#bceaff" : btn.prominent && btn.enabled ? "#d2f3fb" : "#6dacc3cf"
            border.width: btn.visualFocus ? 2 : 1
            scale: btn.down ? 0.98 : 1
            Behavior on scale { NumberAnimation { duration: 90 } }
        }
    }
    component Primary: ActionButton { prominent: true }
    component CaptionButton: ToolButton {
        id: control
        required property string glyph
        property bool destructive: false
        property bool pinned: false
        width: 43
        height: 34
        padding: 0
        hoverEnabled: true
        Accessible.name: text
        ToolTip.visible: hovered && !down
        ToolTip.delay: 650
        ToolTip.text: text
        contentItem: Text {
            text: control.glyph
            font.family: "Segoe MDL2 Assets"
            font.pixelSize: 13
            color: control.pinned ? win.ice : win.ink
            horizontalAlignment: Text.AlignHCenter
            verticalAlignment: Text.AlignVCenter
        }
        background: Rectangle {
            radius: 6
            color: control.destructive && (control.hovered || control.down) ? "#c33946" :
                   control.down ? "#584f798a" : control.hovered || control.pinned ? "#385f8698" : "transparent"
            border.width: control.visualFocus ? 2 : 0
            border.color: win.ice
        }
    }
    component OptionCheck: CheckBox {
        id: option
        spacing: 7
        padding: 4
        indicator: Rectangle {
            implicitWidth: 19
            implicitHeight: 19
            x: option.leftPadding
            y: (option.height - height) / 2
            radius: 5
            color: option.checked ? "#146e90" : "#7812212a"
            border.color: option.visualFocus || option.checked ? "#a4e1ff" : "#98adb9"
            border.width: option.visualFocus ? 2 : 1
            Text {
                anchors.centerIn: parent
                text: option.checked ? "✓" : ""
                font.family: "Segoe UI Symbol"
                font.pixelSize: 14
                color: "white"
            }
        }
    }
    component Entry: TextField {
        id: field
        leftPadding: 11
        rightPadding: 11
        color: win.ink
        placeholderTextColor: "#bdcbd4"
        background: Rectangle {
            implicitHeight: 34
            implicitWidth: 90
            radius: 9
            color: "#a5142733"
            border.width: field.activeFocus ? 2 : 1
            border.color: field.activeFocus ? win.ice : "#7396a6b4"
        }
    }
    header: ToolBar {
        implicitHeight: 54
        background: Rectangle {
            color: "#5c0b1926"
            Rectangle { anchors.bottom: parent.bottom; width: parent.width; height: 1; color: "#304a7386" }
        }
        RowLayout {
            anchors.fill: parent
            anchors.leftMargin: 14
            anchors.rightMargin: win.hasCaption ? 6 : 14
            spacing: win.width < 980 ? 6 : 10
            Row {
                objectName: "captionBrand"
                spacing: 8
                Layout.rightMargin: 4
                Image {
                    objectName: "captionIcon"
                    anchors.verticalCenter: parent.verticalCenter
                    width: 23
                    height: 23
                    source: "qrc:/brand/meter.ico"
                    mipmap: true
                }
                TitleText {
                    text: win.title
                    font.pixelSize: win.width < 980 ? 16 : 18
                    anchors.verticalCenter: parent.verticalCenter
                }
            }
            Item {
                id: navigation
                objectName: "navigation"
                readonly property int tabWidth: win.width < 980 ? 73 : 90
                readonly property var tabs: ["实时测量", "历史记录", "通信日志"]
                function tabAt(x) {
                    return Math.max(0, Math.min(tabs.length - 1, Math.floor((x - 4) / tabWidth)));
                }
                Layout.preferredWidth: tabWidth * 3 + 8
                Layout.preferredHeight: 38
                Item {
                    id: navTrack
                    objectName: "navTrack"
                    anchors.fill: parent
                    GlassSurface {
                        anchors.fill: parent
                        backdrop: atmosphere
                        radius: height / 2
                        staticBackdrop: true
                        fallbackBlurImage: Qt.resolvedUrl("sunset-frost.jpg")
                        tint: "#53091b2b"
                    }
                    Row {
                        anchors.centerIn: parent
                        Repeater {
                            model: navigation.tabs
                            Text {
                                required property string modelData
                                width: navigation.tabWidth
                                height: 30
                                text: modelData
                                color: "#f0f7fb"
                                font.pixelSize: 14
                                Accessible.ignored: true
                                horizontalAlignment: Text.AlignHCenter
                                verticalAlignment: Text.AlignVCenter
                            }
                        }
                    }
                }
                GlassSurface {
                    id: activeLens
                    objectName: "activeLens"
                    backdrop: navTrack
                    staticBackdrop: true
                    blurRadius: 0.4
                    tint: "#297db9d3"
                    readonly property real firstCenter: 4 + navigation.tabWidth / 2
                    readonly property real targetCenter: navSlide.active ?
                        Math.max(firstCenter, Math.min(parent.width - firstCenter, navSlide.centroid.position.x)) :
                        firstCenter + win.tab * navigation.tabWidth
                    property real centerPosition: targetCenter
                    Behavior on centerPosition {
                        enabled: !navSlide.active
                        NumberAnimation { duration: 215; easing.type: Easing.OutCubic }
                    }
                    property real motion: navSlide.active ? 1 : Math.min(1, Math.abs(targetCenter - centerPosition) / (navigation.tabWidth * 0.65))
                    Behavior on motion { NumberAnimation { duration: 85 } }
                    lensScale: 1.10 + 0.10 * motion
                    x: Math.max(2, Math.min(parent.width - width - 2, centerPosition - width / 2))
                    anchors.verticalCenter: parent.verticalCenter
                    width: navigation.tabWidth + 10 * motion
                    height: parent.height - 6 + 2 * motion
                    radius: height / 2
                }
                Row {
                    anchors.centerIn: parent
                    Repeater {
                        model: navigation.tabs
                        ToolButton {
                            id: tabButton
                            required property int index
                            required property string modelData
                            width: navigation.tabWidth
                            height: 30
                            text: modelData
                            checked: win.tab === index
                            Accessible.role: Accessible.PageTab
                            hoverEnabled: true
                            onClicked: if (win.tab !== index) win.choose(index)
                            contentItem: Item {}
                            background: Rectangle {
                                radius: height / 2
                                color: tabButton.hovered && !tabButton.checked ? "#27ffffff" : "transparent"
                                border.width: tabButton.visualFocus ? 2 : 0
                                border.color: win.ice
                            }
                        }
                    }
                }
                DragHandler {
                    id: navSlide
                    target: null
                    yAxis.enabled: false
                    onGrabChanged: (transition, point) => {
                        if (transition === PointerDevice.UngrabExclusive) {
                            const released = navigation.mapFromItem(null, point.scenePosition.x, point.scenePosition.y);
                            const next = navigation.tabAt(released.x);
                            if (next !== win.tab) win.choose(next);
                        }
                    }
                }
            }
            Item {
                objectName: "captionDrag"
                Layout.fillWidth: true
                Layout.fillHeight: true
                Layout.minimumWidth: 28
            }
            Rectangle {
                implicitWidth: 8
                implicitHeight: 8
                radius: 4
                color: s.online ? "#8be7bd" : "#b7c4cf"
            }
            Hint {
                text: s.connection || "离线"
                elide: Text.ElideRight
                Layout.maximumWidth: win.width < 980 ? 90 : 190
            }
            ActionButton {
                text: "设备连接"
                onClicked: {
                    usb.model = desk.ports();
                    connection.open();
                }
            }
            Rectangle {
                visible: win.hasCaption
                implicitWidth: 1
                implicitHeight: 18
                color: "#4f93a5b3"
            }
            Row {
                visible: win.hasCaption
                CaptionButton {
                    text: pinned ? "取消置顶" : "窗口置顶"
                    glyph: pinned ? "\uE77A" : "\uE718"
                    pinned: win.frame ? win.frame.alwaysOnTop : false
                    onClicked: win.frame.setAlwaysOnTop(!pinned)
                }
                CaptionButton {
                    text: "最小化"
                    glyph: "\uE921"
                    onClicked: win.showMinimized()
                }
                CaptionButton {
                    objectName: "captionMaximize"
                    readonly property bool maximized: win.visibility === Window.Maximized
                    text: maximized ? "还原" : "最大化"
                    glyph: maximized ? "\uE923" : "\uE922"
                    onClicked: maximized ? win.showNormal() : win.showMaximized()
                }
                CaptionButton {
                    text: "关闭窗口"
                    glyph: "\uE8BB"
                    destructive: true
                    onClicked: win.close()
                }
            }
        }
    }
    footer: ToolBar {
        background: Rectangle { color: "#9910212b" }
        Label {
            width: parent.width
            padding: 5
            leftPadding: 18
            text: s.message || "请选择 Wi-Fi 或 USB 串口连接仪器"
            color: win.secondaryInk
            elide: Text.ElideRight
            font.pixelSize: 13
        }
    }
    Item {
        id: workspaceLayer
        anchors.fill: parent
        clip: true
        // Include the gaps between panels in the live backdrop of modal sheets.
        Landscape {
            x: -workspaceLayer.mapToItem(atmosphere, 0, 0).x
            y: -win.header.height
            width: atmosphere.width
            height: atmosphere.height
        }
    }
    SplitView {
        id: workSplit
        objectName: "workSplit"
        parent: workspaceLayer
        anchors.fill: parent
        anchors.margins: 14
        anchors.topMargin: 0
        orientation: Qt.Horizontal
        handle: PaneDivider { upright: true }
        visible: tab !== 2
        SplitView {
            id: plotSplit
            objectName: "plotSplit"
            orientation: Qt.Vertical
            SplitView.fillWidth: true
            SplitView.minimumWidth: 515
            handle: PaneDivider { upright: false }
            // Keep both tools and a usable plot visible when a previously enlarged window shrinks.
            readonly property real spareHeight: Math.max(0, height - 20 - 98 - 56 - 225)
            Card {
                objectName: "readoutPane"
                SplitView.minimumHeight: 98
                SplitView.preferredHeight: win.height >= 680 ? 120 : 104
                SplitView.maximumHeight: 98 + plotSplit.spareHeight * 0.60
                ColumnLayout {
                    anchors.fill: parent
                    anchors.margins: 12
                    spacing: 4
                    RowLayout {
                        Layout.fillWidth: true
                        spacing: 12
                        ColumnLayout {
                            Layout.fillWidth: true
                            Layout.preferredWidth: 175
                            spacing: 2
                            Hint { text: win.referenceReading ? "PA0 实测时基" : "单次频率" }
                            Label {
                                Layout.fillWidth: true
                                text: win.freq(win.referenceReading ? reading.pa0_hz : reading.frequency_hz)
                                font.pixelSize: win.width > 1020 ? 32 : 24
                                font.bold: true
                                fontSizeMode: Text.HorizontalFit
                                minimumPixelSize: 17
                                color: win.ink
                            }
                        }
                        ColumnLayout {
                            Layout.fillWidth: true
                            Layout.preferredWidth: 120
                            spacing: 2
                            Hint { text: "原始 COUNT" }
                            Label {
                                Layout.fillWidth: true
                                text: reading.count_ticks ?? "—"
                                font.pixelSize: 21
                                fontSizeMode: Text.HorizontalFit
                                minimumPixelSize: 15
                            }
                        }
                        ColumnLayout {
                            Layout.fillWidth: true
                            Layout.preferredWidth: 160
                            spacing: 2
                            Hint { text: "OLED 稳定频率" }
                            Label {
                                Layout.fillWidth: true
                                text: win.oledReading
                                font.pixelSize: 21
                                fontSizeMode: Text.HorizontalFit
                                minimumPixelSize: 15
                                color: win.ice
                            }
                        }
                    }
                    RowLayout {
                        Layout.fillWidth: true
                        spacing: 12
                        Label {
                            text: win.sampleState
                            font.pixelSize: 13
                            font.bold: true
                            color: reading.device_status === "OK" ? "#a3f4cc" :
                                   reading.seq !== undefined && !win.referenceReading ? "#ffdcaa" : win.secondaryInk
                        }
                        Hint {
                            Layout.fillWidth: true
                            Layout.minimumWidth: 0
                            elide: Text.ElideRight
                            font.pixelSize: 13
                            text: {
                                if (reading.device_status === "LOW_RES" || reading.device_status === "ZERO")
                                    return reading.reference_nominal_hz < 10000000 ? "请提高时基档位" :
                                           reading.periods === 1 ? "可切换到 N=8" : "已使用最高时基和 N=8";
                                if (!reading.reference_nominal_hz) return "";
                                return "时基 " + win.timebase(reading.reference_nominal_hz) + "　N=" + reading.periods;
                            }
                        }
                        Hint {
                            font.pixelSize: 13
                            visible: reading.frequency_hz > 0
                            text: "周期 " + win.period(reading.frequency_hz)
                        }
                    }
                }
            }
            Card {
                objectName: "trendPane"
                SplitView.fillHeight: true
                SplitView.minimumHeight: 225
                ColumnLayout {
                    anchors.fill: parent
                    anchors.margins: 10
                    RowLayout {
                        Layout.fillWidth: true
                        TitleText {
                            text: "测量趋势"
                        }
                        Item {
                            Layout.fillWidth: true
                        }
                        MeterCombo {
                            id: quantity
                            model: ["单次频率 / Hz", "原始 COUNT", "OLED 计数", "时基校验 / Hz"]
                            implicitWidth: 142
                        }
                        MeterCombo {
                            id: window
                            model: ["40 点", "120 点", "400 点"]
                            currentIndex: 1
                        }
                        OptionCheck {
                            id: pauseChart
                            text: "暂停图表"
                            visible: tab === 0
                            onToggled: {
                                if (!checked) trend.resetView();
                                desk.pausePlot(checked);
                            }
                        }
                    }
                    Trend {
                        id: trend
                        objectName: "measurementTrend"
                        Layout.fillWidth: true
                        Layout.fillHeight: true
                        rows: desk.points
                        boxZoomEnabled: boxTool.checked
                        field: ["frequency_hz", "count_ticks", "lcd_count", "pa0_hz"][quantity.currentIndex]
                        windowSize: [40, 120, 400][window.currentIndex]
                    }
                    RowLayout {
                        Layout.fillWidth: true
                        OptionCheck {
                            id: median
                            text: "本段中位线"
                            onToggled: trend.medianVisible = checked
                        }
                        Hint {
                            Layout.fillWidth: true
                            Layout.minimumWidth: 0
                            elide: Text.ElideRight
                            text: trend.statsText
                        }
                        OptionCheck {
                            id: boxTool
                            objectName: "boxZoomTool"
                            text: "框选放大"
                            hoverEnabled: true
                            ToolTip.visible: hovered
                            ToolTip.delay: 600
                            ToolTip.text: "左键拖框放大选区，Esc 取消。也可按住 Shift 临时拖框。"
                        }
                        ActionButton {
                            visible: trend.exploring
                            text: tab === 0 && !pauseChart.checked ? "返回实时" : "重置视图"
                            onClicked: trend.resetView()
                        }
                    }
                    Label {
                        Layout.fillWidth: true
                        elide: Text.ElideRight
                        color: picked.seq !== undefined ? "#ffe1b2" : win.secondaryInk
                        font.pixelSize: 13
                        text: picked.seq !== undefined ? "#" + picked.seq + "    COUNT " + (picked.count_ticks ?? "—") + "    " + freq(picked.frequency_hz) + "    " + (picked.device_status || "REF") :
                              boxTool.checked ? "在绘图区拖框放大 · Esc 取消 · 双击复位" :
                                                "滚轮缩放 · 拖动平移 · Shift＋拖动框选 · 单击查样本"
                    }
                }
            }
            Card {
                objectName: "recordPane"
                SplitView.minimumHeight: 56
                SplitView.preferredHeight: 63
                SplitView.maximumHeight: 56 + plotSplit.spareHeight * 0.40
                RowLayout {
                    anchors.fill: parent
                    anchors.margins: 10
                    Label {
                        text: tab === 1 ? "日志回放" : s.record
                        font.bold: true
                    }
                    Entry {
                        id: marker
                        visible: tab === 0 && s.record === "记录中"
                        placeholderText: "输入实验标记"
                        Layout.fillWidth: true
                    }
                    ActionButton {
                        text: "加标记"
                        visible: marker.visible
                        onClicked: {
                            desk.mark(marker.text);
                            marker.clear();
                        }
                    }
                    Item {
                        Layout.fillWidth: true
                        visible: !marker.visible
                    }
                    Primary {
                        visible: tab === 0
                        enabled: s.online || s.record !== "预览"
                        text: s.record === "预览" ? "开始记录" : "停止记录"
                        onClicked: {
                            if (s.record !== "预览") {
                                desk.stop();
                                return;
                            }
                            desk.start(nameField.text, stopMode.currentIndex === 1 ? amount.value : 0, stopMode.currentIndex === 2 ? amount.value : 0, startMode.currentIndex === 1, Number(goal.text), Number(tolerance.text));
                        }
                    }
                    ActionButton {
                        visible: tab === 1
                        text: "上一页"
                        enabled: s.page > 0
                        onClicked: historyPage(s.page - 400)
                    }
                    ActionButton {
                        visible: tab === 1
                        text: "下一页"
                        enabled: s.page + 400 < s.total
                        onClicked: historyPage(s.page + 400)
                    }
                    Primary {
                        visible: tab === 1
                        text: "导出 JSON"
                        enabled: !!session
                        onClicked: exportDialog.open()
                    }
                }
            }
        }
        Card {
            objectName: "settingsPane"
            SplitView.preferredWidth: win.width > 1050 ? 325 : 275
            SplitView.minimumWidth: 248
            SplitView.maximumWidth: Math.max(248, workSplit.width - 12 - plotSplit.SplitView.minimumWidth)
            ScrollView {
                id: settingsScroll
                anchors.fill: parent
                anchors.margins: 16
                clip: true
                contentWidth: availableWidth
                ColumnLayout {
                    width: settingsScroll.availableWidth
                    spacing: 9
                    TitleText {
                        text: tab === 0 ? "采集条件" : "历史记录"
                    }
                    ColumnLayout {
                        visible: tab === 0
                        Layout.fillWidth: true
                        spacing: 8
                        Hint {
                            Layout.fillWidth: true
                            Layout.minimumWidth: 0
                            wrapMode: Text.Wrap
                            text: "仪器实测配置　" + (s.ref ? win.timebase(s.ref) + " · N=" + s.n : "等待读回")
                        }
                        RowLayout {
                            Label {
                                text: "时基档"
                            }
                            Item {
                                Layout.fillWidth: true
                            }
                            MeterCombo {
                                id: refBox
                                model: ["100 kHz", "1 MHz", "10 MHz"]
                                currentIndex: 2
                                onActivated: win.draftEdited = true
                            }
                        }
                        RowLayout {
                            Label {
                                text: "周期数"
                            }
                            Item {
                                Layout.fillWidth: true
                            }
                            MeterCombo {
                                id: periods
                                model: ["N = 1", "N = 8"]
                                onActivated: win.draftEdited = true
                            }
                        }
                        OptionCheck {
                            id: save
                            text: "保存为开机设置"
                        }
                        RowLayout {
                            ActionButton {
                                text: "应用到仪器"
                                enabled: !!s.capable
                                onClicked: desk.settings([100000, 1000000, 10000000][refBox.currentIndex], periods.currentIndex ? 8 : 1, save.checked)
                            }
                            Hint {
                                text: win.draftEdited ? "待应用" : (s.configMessage || "")
                                Layout.fillWidth: true
                                wrapMode: Text.Wrap
                            }
                        }
                        Rectangle {
                            Layout.fillWidth: true
                            height: 1
                            color: "#529cafb9"
                        }
                        TitleText {
                            text: "电脑记录条件"
                        }
                        Entry {
                            id: nameField
                            Layout.fillWidth: true
                            placeholderText: "实验名称"
                        }
                        RowLayout {
                            Label {
                                text: "开始方式"
                            }
                            Item {
                                Layout.fillWidth: true
                            }
                            MeterCombo {
                                id: startMode
                                model: ["手动", "越界触发"]
                            }
                        }
                        RowLayout {
                            visible: startMode.currentIndex === 1
                            Label {
                                text: "标称 Hz"
                            }
                            Entry {
                                id: goal
                                text: "20000"
                                Layout.fillWidth: true
                            }
                            Label {
                                text: "±%"
                            }
                            Entry {
                                id: tolerance
                                text: "1"
                                Layout.preferredWidth: 45
                            }
                        }
                        RowLayout {
                            Label {
                                text: "停止条件"
                            }
                            Item {
                                Layout.fillWidth: true
                            }
                            MeterCombo {
                                id: stopMode
                                model: ["手动", "持续秒数", "有效样本数"]
                                currentIndex: 1
                            }
                        }
                        SpinBox {
                            id: amount
                            visible: stopMode.currentIndex !== 0
                            from: 1
                            to: 999999
                            value: 60
                            editable: true
                        }
                        Hint {
                            visible: startMode.currentIndex === 1
                            text: "越界时保留最近 5 秒预览"
                            wrapMode: Text.Wrap
                        }
                        ActionButton {
                            text: "Wi-Fi 设置"
                            enabled: !!s.online || !!s.bridgeOnline
                            onClicked: network.open()
                        }
                    }
                    ColumnLayout {
                        visible: tab === 1
                        Layout.fillWidth: true
                        spacing: 12
                        MeterCombo {
                            id: historySelect
                            Layout.fillWidth: true
                            model: desk.sessions
                            displayText: win.session || "选择实验"
                            onActivated: {
                                win.session = currentText;
                                historyPage(0);
                            }
                        }
                        MeterCombo {
                            id: exportScope
                            Layout.fillWidth: true
                            model: ["导出整次实验", "导出当前页"]
                        }
                        ActionButton {
                            text: "导入串口日志"
                            onClicked: importDialog.open()
                        }
                        Hint {
                            text: "共 " + (s.total || 0) + " 帧　·　从第 " + ((s.page || 0) + 1) + " 帧显示"
                            wrapMode: Text.Wrap
                        }
                        TitleText {
                            text: "样本详情"
                        }
                        Label {
                            text: reading.seq === undefined ? "选择一个样本" : "#" + reading.seq + "    " + (reading.device_status || "REF")
                            font.bold: true
                        }
                        Hint {
                            Layout.fillWidth: true
                            text: reading.raw || ""
                            wrapMode: Text.WrapAnywhere
                        }
                    }
                }
            }
        }
    }
    Card {
        id: logPanel
        parent: workspaceLayer
        anchors.fill: parent
        anchors.margins: 14
        anchors.topMargin: 0
        visible: tab === 2
        readonly property var lines: visible ? desk.log : []
        function formatLine(line) {
            const split = line.indexOf("  ");
            const time = split === 12 ? line.slice(0, split) : "";
            const message = time ? line.slice(split + 2) : line;
            const escaped = message.replace(/&/g, "&amp;").replace(/</g, "&lt;").replace(/>/g, "&gt;");
            return (time ? '<span style="color:#add5e8">' + time + '</span>&nbsp;&nbsp;&nbsp;' : "") + escaped;
        }
        ColumnLayout {
            anchors.fill: parent
            anchors.margins: 1
            spacing: 0
            RowLayout {
                Layout.fillWidth: true
                Layout.margins: 15
                spacing: 12
                TitleText { text: "通信日志" }
                Hint {
                    visible: logPanel.lines.length > 0
                    text: "最近 " + logPanel.lines.length + " 条"
                }
                Item { Layout.fillWidth: true }
                Primary {
                    text: "导入测量日志"
                    horizontalPadding: 16
                    onClicked: importDialog.open()
                }
                ActionButton {
                    text: "导出日志"
                    horizontalPadding: 16
                    enabled: logPanel.lines.length > 0
                    onClicked: logDialog.open()
                }
            }
            Rectangle {
                Layout.fillWidth: true
                implicitHeight: 1
                color: "#55c2d6dc"
            }
            Item {
                Layout.fillHeight: true
                Layout.fillWidth: true
                ColumnLayout {
                    anchors.centerIn: parent
                    spacing: 7
                    visible: logPanel.lines.length === 0
                    Label {
                        Layout.alignment: Qt.AlignHCenter
                        text: "暂无通信日志"
                        color: win.ink
                        font.bold: true
                        font.pixelSize: 18
                    }
                    Hint { text: "连接仪器后，通信记录会显示在这里。" }
                }
                ScrollView {
                    anchors.fill: parent
                    anchors.margins: 12
                    visible: logPanel.lines.length > 0
                    clip: true
                    contentWidth: availableWidth
                    TextArea {
                        background: Item {}
                        readOnly: true
                        selectByMouse: true
                        font.family: "Consolas"
                        color: win.ink
                        textFormat: TextEdit.RichText
                        wrapMode: TextEdit.Wrap
                        text: logPanel.lines.map(logPanel.formatLine).join("<br>")
                        onTextChanged: cursorPosition = length
                    }
                }
            }
        }
    }
    component SettingsDialog: Dialog {
        id: sheet
        modal: true
        anchors.centerIn: parent
        padding: 21
        Overlay.modal: Rectangle { color: "#4a030b14" }
        background: GlassSurface {
            backdrop: workspaceLayer
            radius: 19
            blurRadius: 17
            tint: "#75112531"
        }
        header: Label {
            text: sheet.title
            leftPadding: 21
            topPadding: 18
            font.pixelSize: 21
            font.weight: Font.DemiBold
            color: win.ink
        }
        footer: DialogButtonBox {
            padding: 12
            alignment: Qt.AlignRight
            background: Item {}
            ActionButton {
                text: "关闭"
                DialogButtonBox.buttonRole: DialogButtonBox.RejectRole
            }
        }
    }
    SettingsDialog {
        id: connection
        title: "设备连接"
        width: 450
        ColumnLayout {
            width: parent.width
            TitleText {
                text: "Wi-Fi"
            }
            Hint {
                text: "输入仪器 OLED 显示的地址，或查找局域网设备。"
                wrapMode: Text.Wrap
                Layout.fillWidth: true
            }
            Entry {
                id: host
                placeholderText: "仪器 IP"
                Layout.fillWidth: true
            }
            RowLayout {
                ActionButton {
                    text: "查找设备"
                    onClicked: desk.discover()
                }
                MeterCombo {
                    model: s.found || []
                    displayText: currentText || "发现的设备"
                    onActivated: host.text = currentText
                }
            }
            Primary {
                text: "连接 Wi-Fi"
                onClicked: {
                    desk.connectWifi(host.text);
                    connection.close();
                }
            }
            TitleText {
                text: "USB 串口 · 115200 8N1"
            }
            RowLayout {
                MeterCombo {
                    id: usb
                    model: desk.ports()
                    displayText: currentText || "未发现 USB 串口"
                }
                ActionButton {
                    text: "刷新"
                    onClicked: usb.model = desk.ports()
                }
                ActionButton {
                    text: "连接 USB"
                    enabled: usb.currentIndex >= 0 && usb.currentText.length > 0
                    onClicked: {
                        desk.connectUsb(usb.currentText);
                        connection.close();
                    }
                }
            }
            ActionButton {
                text: "断开连接"
                onClicked: {
                    desk.disconnectLink();
                    connection.close();
                }
            }
        }
    }
    SettingsDialog {
        id: network
        title: "Wi-Fi 设置"
        width: 455
        ColumnLayout {
            width: parent.width
            spacing: 10
            Hint {
                Layout.fillWidth: true
                text: "当前状态　" + (s.net || "等待 ESP32 回报")
                wrapMode: Text.WrapAnywhere
            }
            Hint {
                text: "已保存　" + (s.savedSsid || "—")
            }
            Entry {
                id: ssid
                Layout.fillWidth: true
                placeholderText: "新的 2.4 GHz 热点名称"
            }
            Entry {
                id: pass
                Layout.fillWidth: true
                placeholderText: "热点密码"
                echoMode: TextInput.Password
            }
            Primary {
                text: "连接并保存"
                onClicked: {
                    desk.wifi(ssid.text, pass.text);
                    pass.clear();
                }
            }
            ActionButton {
                visible: (s.source || "").startsWith("USB")
                text: "开启仪器热点"
                onClicked: desk.softAp()
            }
            Hint {
                visible: !!s.apPassword
                text: "仪器热点密码　" + (s.apPassword || "")
            }
        }
        onClosed: pass.clear()
    }
    FileDialog {
        id: importDialog
        title: "选择串口测量日志"
        nameFilters: ["测量日志 (*.txt *.log)", "所有文件 (*)"]
        onAccepted: {
            if (desk.importLog(selectedFile)) {
                win.session = desk.sessions[0] || "";
                win.choose(1);
            }
        }
    }
    FileDialog {
        id: exportDialog
        fileMode: FileDialog.SaveFile
        defaultSuffix: "json"
        nameFilters: ["JSON (*.json)"]
        onAccepted: desk.exportFile(session, selectedFile, exportScope.currentIndex ? s.page : 0, exportScope.currentIndex ? s.page + 399 : -1)
    }
    FileDialog {
        id: logDialog
        fileMode: FileDialog.SaveFile
        defaultSuffix: "log"
        onAccepted: desk.saveLog(selectedFile)
    }
}
