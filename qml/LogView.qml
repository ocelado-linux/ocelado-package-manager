import QtQuick
import QtQuick.Controls
import org.ocelado.package

// The complete log, following the end unless the user scrolls up.
Rectangle {
    id: view
    implicitHeight: 200
    radius: Theme.radius
    color: Theme.ground
    border.color: Theme.border

    function copy() {
        area.selectAll()
        area.copy()
        area.deselect()
    }

    Flickable {
        id: flick
        anchors.fill: parent
        anchors.margins: 14
        clip: true
        contentWidth: width
        contentHeight: area.implicitHeight
        boundsBehavior: Flickable.StopAtBounds
        ScrollBar.vertical: ScrollBar { policy: ScrollBar.AsNeeded }
        property bool follow: true
        onMovementEnded: follow = atYEnd
        onContentHeightChanged: if (follow) contentY = Math.max(0, contentHeight - height)
        TextEdit {
            id: area
            width: flick.width - 12
            text: Backend.log
            readOnly: true
            selectByMouse: true
            activeFocusOnTab: false
            textFormat: TextEdit.PlainText
            wrapMode: TextEdit.WrapAnywhere
            color: Theme.textSoft
            selectionColor: Theme.accent
            selectedTextColor: Theme.accentInk
            font.family: "monospace"
            font.pixelSize: Theme.fontSmall
        }
    }
}
