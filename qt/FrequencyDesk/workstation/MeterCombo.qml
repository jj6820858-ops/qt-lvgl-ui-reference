import QtQuick
import QtQuick.Controls.Basic

ComboBox {
    id: box

    hoverEnabled: true
    palette.window: "#162b3b"
    palette.base: "#142b3c"
    palette.text: "#f3f8fc"
    palette.buttonText: enabled ? "#f3f8fc" : "#afc2cd"
    palette.highlight: "#387294"
    palette.highlightedText: "#ffffff"

    component Mark: Canvas {
        property bool tick: false
        property color ink: "#c4d8e4"
        width: 16
        height: 16
        Accessible.ignored: true
        onInkChanged: requestPaint()
        onPaint: {
            const ctx = getContext("2d");
            ctx.clearRect(0, 0, width, height);
            ctx.strokeStyle = ink;
            ctx.lineWidth = 2;
            ctx.lineCap = "round";
            ctx.lineJoin = "round";
            ctx.beginPath();
            ctx.moveTo(3, tick ? 8 : 6);
            ctx.lineTo(tick ? 6 : 8, tick ? 11 : 10.5);
            ctx.lineTo(13, tick ? 4 : 6);
            ctx.stroke();
        }
    }

    indicator: Mark {
        x: box.mirrored ? box.padding + 6 : box.width - width - box.padding - 6
        y: (box.height - height) / 2
        ink: box.popup.visible ? "#a7e2ff" : "#cfdee7"
        rotation: box.popup.visible ? 180 : 0
    }

    background: Rectangle {
        implicitWidth: 140
        implicitHeight: 38
        radius: 10
        gradient: Gradient {
            GradientStop { position: 0; color: box.enabled ? "#84344859" : "#77283a47" }
            GradientStop { position: 1; color: box.hovered || box.popup.visible ? "#ac294a61" : "#a3152938" }
        }
        border.width: box.visualFocus || box.popup.visible ? 2 : 1
        border.color: box.visualFocus || box.popup.visible ? "#9cddff" : box.hovered ? "#a1b9c6" : "#739caeba"
    }

    popup: Popup {
        y: box.height + 4
        width: box.width
        height: Math.min(contentItem.implicitHeight + topPadding + bottomPadding,
                         Math.max(0, box.Window.height - topMargin - bottomMargin))
        topMargin: 8
        bottomMargin: 8
        padding: 5
        palette: box.palette
        contentItem: ListView {
            clip: true
            implicitHeight: contentHeight
            model: box.delegateModel
            currentIndex: box.highlightedIndex
            highlightMoveDuration: 0
            ScrollIndicator.vertical: ScrollIndicator {}
        }
        background: Rectangle {
            radius: 13
            color: "#f2182b38"
            border.color: "#9cb3c0cc"
            Rectangle {
                anchors.fill: parent
                anchors.margins: 1
                radius: 12
                color: "transparent"
                border.color: "#26ffffff"
            }
        }
    }

    delegate: ItemDelegate {
        id: row
        required property int index
        width: ListView.view ? ListView.view.width : box.popup.availableWidth
        implicitHeight: 36
        leftPadding: box.mirrored ? 27 : 10
        rightPadding: box.mirrored ? 10 : 27
        text: box.textAt(index)
        highlighted: box.highlightedIndex === index
        hoverEnabled: true
        readonly property bool selected: box.currentIndex === index
        contentItem: Text {
            text: row.text
            font: row.font
            color: row.selected ? "#ffffff" : "#e3edf4"
            elide: Text.ElideRight
            verticalAlignment: Text.AlignVCenter
        }
        background: Rectangle {
            radius: 8
            color: row.selected ? "#275f82" : row.hovered || row.highlighted ? "#bf3b5160" : "transparent"
            border.color: row.highlighted && !row.hovered ? "#a2dcff" : "transparent"
        }
        Mark {
            x: box.mirrored ? 7 : parent.width - width - 7
            anchors.verticalCenter: parent.verticalCenter
            visible: row.selected
            tick: true
            ink: "#ffffff"
        }
    }
}
