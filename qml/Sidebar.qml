import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import org.ocelado.package

// Desktop navigation: logo, sections and the changes waiting for a reboot.
Rectangle {
    id: bar
    property var pages: []
    property string current: ""
    signal selected(string id)

    color: Theme.chrome

    Rectangle {
        anchors.right: parent.right
        width: 1
        height: parent.height
        color: Theme.border
    }

    ColumnLayout {
        anchors.fill: parent
        anchors.margins: 12
        anchors.topMargin: 20
        spacing: 4

        RowLayout {
            Layout.leftMargin: 8
            Layout.bottomMargin: 18
            spacing: 12
            Image {
                source: Theme.logo
                sourceSize.width: 56
                sourceSize.height: 56
            }
            ColumnLayout {
                spacing: 0
                Label {
                    text: "Ocelado Package"
                    color: Theme.text
                    font.pixelSize: 16
                    font.weight: Font.Bold
                }
                Label {
                    text: Backend.editionName
                    color: Theme.textFaint
                    font.pixelSize: 12
                }
            }
        }

        Repeater {
            model: bar.pages
            delegate: AbstractButton {
                id: item
                required property var modelData
                readonly property bool active: modelData.id === bar.current
                Layout.fillWidth: true
                implicitHeight: 40
                focusPolicy: Qt.StrongFocus
                onClicked: bar.selected(modelData.id)
                Keys.onReturnPressed: clicked()

                background: Rectangle {
                    radius: 8
                    color: item.active ? Theme.accent : (item.hovered ? Theme.surface : "transparent")
                    border.width: item.activeFocus ? 2 : 0
                    border.color: item.active ? Theme.text : Theme.accent
                }
                contentItem: RowLayout {
                    spacing: 12
                    Item { implicitWidth: 2 }
                    Icon {
                        path: item.modelData.icon
                        size: 18
                        color: item.active ? Theme.accentInk : Theme.textSoft
                    }
                    Label {
                        Layout.fillWidth: true
                        text: item.modelData.title
                        color: item.active ? Theme.accentInk : Theme.textSoft
                        font.pixelSize: 14
                        font.weight: item.active ? Font.DemiBold : Font.Normal
                        elide: Text.ElideRight
                    }
                    Label {
                        visible: item.modelData.id === "cart" && Cart.count > 0
                        rightPadding: 8
                        text: Cart.count
                        color: item.active ? Theme.accentInk : Theme.accentSoftText
                        font.pixelSize: 12
                        font.weight: Font.Bold
                    }
                }
            }
        }

        Item { Layout.fillHeight: true }

        Rectangle {
            visible: Backend.pending
            Layout.fillWidth: true
            implicitHeight: pendingColumn.implicitHeight + 24
            radius: 10
            color: Theme.blueSoft
            ColumnLayout {
                id: pendingColumn
                anchors.fill: parent
                anchors.margins: 12
                spacing: 8
                RowLayout {
                    spacing: 8
                    Icon { path: Icons.power; size: 18; color: Theme.blueSoftText }
                    Label {
                        text: qsTr("Cambios pendientes")
                        color: Theme.blueSoftText
                        font.pixelSize: 13
                        font.weight: Font.DemiBold
                    }
                }
                Label {
                    Layout.fillWidth: true
                    text: qsTr("Se aplican al reiniciar.")
                    color: Theme.blueSoftText
                    font.pixelSize: 12
                    wrapMode: Text.WordWrap
                }
                OButton {
                    Layout.fillWidth: true
                    text: qsTr("Reiniciar")
                    enabled: !Backend.applying && !Backend.systemBusy
                    onClicked: Backend.reboot()
                }
            }
        }
    }
}
