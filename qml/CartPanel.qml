import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import org.ocelado.package

// The cart beside the search (desktop layout).
Rectangle {
    id: panel
    signal review()

    implicitWidth: 272
    color: Theme.surfaceAlt
    Rectangle { width: 1; height: parent.height; color: Theme.border }

    ColumnLayout {
        anchors.fill: parent
        anchors.margins: 20
        anchors.topMargin: 32
        spacing: 14
        Label {
            text: qsTr("Carrito")
            color: Theme.text
            font.pixelSize: Theme.fontLarge
            font.weight: Font.DemiBold
        }
        Flickable {
            Layout.fillWidth: true
            Layout.fillHeight: true
            clip: true
            contentHeight: items.implicitHeight
            boundsBehavior: Flickable.StopAtBounds
            ScrollBar.vertical: ScrollBar { policy: ScrollBar.AsNeeded }
            ColumnLayout {
                id: items
                width: parent.width
                spacing: 6
                TextLine {
                    visible: Cart.count === 0
                    text: qsTr("Añade paquetes para instalarlos todos a la vez.")
                    font.pixelSize: Theme.fontSmall
                }
                Group { title: qsTr("Instalar"); list: Cart.install; tint: Theme.accent }
                Group { title: qsTr("Quitar"); list: Cart.remove; tint: Theme.amber }
            }
        }
        TextLine {
            text: qsTr("Nada cambia hasta que revises el resumen y confirmes.")
            color: Theme.textFaint
            font.pixelSize: Theme.fontSmall
        }
        OButton {
            Layout.fillWidth: true
            kind: "primary"
            enabled: Cart.count > 0
            text: qsTr("Revisar cambios")
            onClicked: panel.review()
        }
        OButton {
            Layout.fillWidth: true
            enabled: Cart.count > 0
            text: qsTr("Vaciar")
            onClicked: Cart.clear()
        }
    }

    component Group: ColumnLayout {
        id: group
        property string title
        property var list: []
        property color tint
        visible: list.length > 0
        Layout.fillWidth: true
        spacing: 2
        TextLine {
            Layout.topMargin: 4
            text: group.title
            font.pixelSize: Theme.fontSmall
            font.weight: Font.DemiBold
        }
        Repeater {
            model: group.list
            delegate: RowLayout {
                id: entry
                required property var modelData
                Layout.fillWidth: true
                spacing: 10
                Rectangle { implicitWidth: 8; implicitHeight: 8; radius: 4; color: group.tint }
                ColumnLayout {
                    Layout.fillWidth: true
                    spacing: 0
                    Label {
                        Layout.fillWidth: true
                        text: entry.modelData.name
                        color: Theme.text
                        font.pixelSize: Theme.fontBody
                        font.weight: Font.DemiBold
                        elide: Text.ElideRight
                    }
                    Label {
                        text: entry.modelData.version
                        visible: text !== ""
                        color: Theme.textFaint
                        font.pixelSize: Theme.fontSmall
                    }
                }
                AbstractButton {
                    id: dropButton
                    implicitWidth: 44
                    implicitHeight: 44
                    focusPolicy: Qt.StrongFocus
                    Accessible.name: qsTr("Sacar %1 del carrito").arg(entry.modelData.name)
                    onClicked: Cart.drop(entry.modelData.name)
                    Keys.onReturnPressed: clicked()
                    background: Rectangle {
                        radius: 8
                        color: dropButton.hovered ? Theme.surfaceHigh : "transparent"
                        border.width: dropButton.activeFocus ? 2 : 0
                        border.color: Theme.accent
                    }
                    contentItem: Item {
                        Icon { anchors.centerIn: parent; path: Icons.cross; size: 16; color: Theme.textFaint }
                    }
                }
            }
        }
    }
}
