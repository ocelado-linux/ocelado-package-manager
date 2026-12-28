import QtQuick
import QtQuick.Controls
import org.ocelado.package

TextField {
    id: field
    implicitHeight: Theme.handheld ? 56 : 46
    leftPadding: Theme.handheld ? 52 : 46
    rightPadding: 16
    color: Theme.text
    placeholderTextColor: Theme.textFaint
    selectionColor: Theme.accent
    selectedTextColor: Theme.accentInk
    font.pixelSize: Theme.handheld ? 18 : 15
    inputMethodHints: Qt.ImhNoAutoUppercase | Qt.ImhNoPredictiveText
    verticalAlignment: TextInput.AlignVCenter
    background: Rectangle {
        radius: Theme.handheld ? 12 : 10
        color: Theme.surface
        border.width: field.activeFocus ? Theme.focusWidth : 1
        border.color: field.activeFocus ? Theme.accent : Theme.borderStrong
        Icon {
            x: 16
            anchors.verticalCenter: parent.verticalCenter
            path: Icons.search
            size: Theme.handheld ? 22 : 18
            color: Theme.textFaint
        }
    }
}
