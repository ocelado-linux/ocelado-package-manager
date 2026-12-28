import QtQuick
import QtQuick.Controls
import org.ocelado.package

// Small filter button.
AbstractButton {
    id: chip
    property bool on: false
    implicitHeight: Theme.handheld ? 44 : 36
    leftPadding: 14
    rightPadding: 14
    focusPolicy: Qt.StrongFocus
    Keys.onReturnPressed: clicked()
    background: Rectangle {
        radius: height / 2
        color: chip.on ? Theme.accentSoft : (chip.hovered ? Theme.surface : "transparent")
        border.width: chip.activeFocus ? Theme.focusWidth : 1
        border.color: chip.on || chip.activeFocus ? Theme.accent : Theme.border
    }
    contentItem: Label {
        text: chip.text
        color: chip.on ? Theme.accentSoftText : Theme.textSoft
        font.pixelSize: Theme.fontSmall
        font.weight: Font.Medium
        verticalAlignment: Text.AlignVCenter
    }
}
