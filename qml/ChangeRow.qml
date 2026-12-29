import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import org.ocelado.ozyp

// One line of the summary. The ones the user chose can be taken out.
AbstractButton {
    id: row
    property var change: null
    property bool header: false
    property bool last: false

    Layout.fillWidth: true
    implicitHeight: Theme.handheld ? 44 : 36
    focusPolicy: change && change.chosen ? Qt.StrongFocus : Qt.NoFocus
    activeFocusOnTab: change !== null && change.chosen
    enabled: change !== null && change.chosen
    Accessible.name: change ? change.name + ", " + Texts.kind(change.kind) : ""

    background: Rectangle {
        color: row.header ? Theme.surfaceAlt : row.activeFocus || (row.hovered && row.enabled) ? Theme.surfaceHigh : "transparent"
        radius: row.activeFocus ? 8 : row.header ? Theme.radius : 0
        border.width: row.activeFocus ? 2 : 0
        border.color: Theme.accent
        Rectangle {
            visible: !row.last
            anchors.bottom: parent.bottom
            width: parent.width
            height: 1
            color: Theme.border
        }
    }

    component Cell: Label {
        property real share: 1
        width: (row.width - 60) * share / (Theme.handheld ? 89 : 106)
        color: row.header ? Theme.textMuted : Theme.textSoft
        font.pixelSize: Theme.fontSmall
        font.weight: row.header ? Font.DemiBold : Font.Normal
        elide: Text.ElideRight
        rightPadding: 10
        height: row.height
        verticalAlignment: Text.AlignVCenter
    }

    padding: 0
    leftPadding: 14
    contentItem: Row {
        Cell {
            share: 26
            text: row.header ? qsTr("Package") : row.change.name
            color: row.header ? Theme.textMuted : Theme.text
            font.weight: Font.DemiBold
        }
        Cell {
            share: 15
            text: row.header ? qsTr("Change") : Texts.kind(row.change.kind)
            color: row.header ? Theme.textMuted
                 : row.change.kind === "install" ? Theme.accentSoftText
                 : row.change.kind === "remove" || row.change.kind === "downgrade" ? Theme.amber : Theme.blueSoftText
            font.weight: Font.DemiBold
        }
        Cell {
            share: 24
            text: row.header ? qsTr("Version")
                : row.change.old_version !== "" && row.change.old_version !== row.change.version
                  //: %1 is the installed version and %2 the new one
                  ? qsTr("%1 to %2").arg(Texts.version(row.change.old_version)).arg(Texts.version(row.change.version))
                  : Texts.version(row.change.version)
        }
        Cell {
            visible: !Theme.handheld
            share: 17
            text: row.header ? qsTr("Repository") : row.change.kind === "remove" ? "" : row.change.repo
        }
        Cell {
            share: 24
            text: row.header ? qsTr("Reason") : row.change.chosen ? qsTr("You chose it")
                : row.change.kind === "remove" ? qsTr("Needs something that is removed") : qsTr("It is a dependency")
        }
        Item {
            width: 36
            height: row.height
            Icon {
                anchors.centerIn: parent
                visible: row.enabled
                path: Icons.cross
                size: 14
                color: Theme.textFaint
            }
        }
    }
}
