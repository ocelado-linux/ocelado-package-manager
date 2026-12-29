import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import org.ocelado.ozyp

// Handheld navigation: section tabs switched with L1/R1. The tabs take no
// focus so the d-pad stays inside the page.
Rectangle {
    id: bar
    property var pages: []
    property string current: ""
    signal selected(string id)
    signal minimizeRequested()
    signal closeRequested()

    implicitHeight: 76
    color: Theme.ground

    Rectangle {
        anchors.bottom: parent.bottom
        width: parent.width
        height: 1
        color: "#22302a"
    }

    component KeyCap: Rectangle {
        property alias text: capLabel.text
        implicitWidth: capLabel.implicitWidth + 18
        implicitHeight: 26
        radius: 6
        color: "#22302a"
        Label {
            id: capLabel
            anchors.centerIn: parent
            color: Theme.textSoft
            font.pixelSize: 13
            font.weight: Font.Bold
        }
    }

    RowLayout {
        anchors.fill: parent
        anchors.leftMargin: 28
        anchors.rightMargin: 20
        spacing: 12

        Image {
            source: Theme.logo
            sourceSize.width: 52
            sourceSize.height: 52
        }
        Label {
            visible: bar.width > 1000
            text: "OZyp"
            color: Theme.text
            font.pixelSize: 20
            font.weight: Font.Bold
            Layout.rightMargin: 12
        }

        KeyCap { text: "L1" }

        // Scrolls to keep the active tab in view if they do not all fit
        Flickable {
            id: tabs
            Layout.fillWidth: true
            Layout.preferredHeight: 48
            Layout.preferredWidth: tabRow.implicitWidth
            contentWidth: tabRow.implicitWidth
            contentHeight: height
            clip: true
            interactive: contentWidth > width
            boundsBehavior: Flickable.StopAtBounds
            flickableDirection: Flickable.HorizontalFlick

            function reveal() {
                var tab = null
                for (var i = 0; i < tabRepeater.count; ++i)
                    if (tabRepeater.itemAt(i) && tabRepeater.itemAt(i).active)
                        tab = tabRepeater.itemAt(i)
                if (!tab || contentWidth <= width)
                    return
                if (tab.x < contentX)
                    contentX = tab.x
                else if (tab.x + tab.width > contentX + width)
                    contentX = tab.x + tab.width - width
            }
            onWidthChanged: Qt.callLater(reveal)
            onContentWidthChanged: Qt.callLater(reveal)
            Connections {
                target: bar
                function onCurrentChanged() { Qt.callLater(tabs.reveal) }
            }

            Row {
                id: tabRow
                spacing: 2
                Repeater {
                    id: tabRepeater
                    model: bar.pages
                    delegate: AbstractButton {
                        id: tab
                        required property var modelData
                        readonly property bool active: modelData.id === bar.current
                        focusPolicy: Qt.NoFocus
                        implicitHeight: 48
                        leftPadding: 12
                        rightPadding: 12
                        onClicked: bar.selected(modelData.id)
                        background: Rectangle {
                            radius: 10
                            color: tab.active ? Theme.accent : "transparent"
                        }
                        contentItem: Label {
                            text: tab.modelData.title + (tab.modelData.id === "cart" && Cart.count > 0 ? " (" + Cart.count + ")" : "")
                            color: tab.active ? Theme.accentInk : Theme.textMuted
                            font.pixelSize: 16
                            font.weight: tab.active ? Font.Bold : Font.Medium
                            verticalAlignment: Text.AlignVCenter
                        }
                    }
                }
            }
        }

        KeyCap { text: "R1" }
        Item { Layout.fillWidth: true; Layout.minimumWidth: 0 }

        Badge {
            visible: Backend.pending
            tone: "blue"
            //: Shown while there are changes waiting for a restart
            text: qsTr("Restart pending")
        }

        // The window is fullscreen: no title bar of its own
        WindowButton {
            iconPath: Icons.minimize
            label: qsTr("Minimize")
            onClicked: bar.minimizeRequested()
        }
        WindowButton {
            iconPath: Icons.cross
            label: qsTr("Close")
            danger: true
            onClicked: bar.closeRequested()
        }
    }

    component WindowButton: AbstractButton {
        id: wb
        property string iconPath
        property string label
        property bool danger: false
        focusPolicy: Qt.NoFocus
        implicitWidth: 48
        implicitHeight: 48
        Accessible.name: label
        ToolTip.visible: hovered
        ToolTip.text: label
        background: Rectangle {
            radius: 10
            color: wb.pressed ? (wb.danger ? "#7a2e2e" : "#2c3b34")
                 : wb.hovered ? (wb.danger ? "#5a2626" : "#22302a") : "transparent"
        }
        contentItem: Item {
            Icon {
                anchors.centerIn: parent
                path: wb.iconPath
                size: 22
                color: Theme.textSoft
            }
        }
    }
}
