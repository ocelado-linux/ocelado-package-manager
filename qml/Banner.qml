import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import org.ocelado.package

// Notice inside a page: icon, title, text and buttons. tone: "amber", "blue"
Rectangle {
    id: banner
    property string iconPath: Icons.warning
    property string title: ""
    property string text: ""
    property string tone: "amber"
    default property alias buttons: row.data
    readonly property color ink: tone === "blue" ? Theme.blueSoftText : Theme.amberText

    Layout.fillWidth: true
    implicitHeight: row.implicitHeight + 28
    radius: Theme.radius
    color: tone === "blue" ? Theme.blueSoft : Theme.amberSoft
    border.color: tone === "blue" ? "#2f4757" : Theme.amberBorder

    RowLayout {
        id: row
        anchors.fill: parent
        anchors.margins: 14
        anchors.leftMargin: 18
        spacing: 14
        Icon {
            path: banner.iconPath
            color: banner.tone === "blue" ? Theme.blueSoftText : Theme.amber
            size: Theme.iconSize
        }
        ColumnLayout {
            Layout.fillWidth: true
            spacing: 2
            TextLine {
                visible: banner.title !== ""
                text: banner.title
                color: banner.ink
                font.weight: Font.DemiBold
            }
            TextLine {
                visible: banner.text !== ""
                text: banner.text
                color: banner.ink
                font.pixelSize: Theme.fontSmall
            }
        }
    }
}
