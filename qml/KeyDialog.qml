import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import org.ocelado.ozyp

// A repository signs with a key the system does not know. The safe answer
// has the focus.
Popup {
    id: dialog
    property var key: null
    readonly property string fingerprint: key ? key.fingerprint.replace(/\s/g, "") : ""

    function ask(k) {
        key = k
        open()
        later.forceActiveFocus(Qt.TabFocusReason)
    }

    parent: Overlay.overlay
    anchors.centerIn: parent
    width: Math.min(parent.width - 48, 720)
    modal: true
    focus: true
    padding: Theme.handheld ? 32 : 28
    closePolicy: Popup.CloseOnEscape
    Overlay.modal: Rectangle { color: Qt.rgba(0.02, 0.03, 0.02, 0.6) }
    background: Rectangle { radius: 16; color: Theme.window; border.color: Theme.border }

    contentItem: ColumnLayout {
        spacing: 16
        TextLine {
            text: qsTr("A repository has a new key")
            color: Theme.text
            font.pixelSize: Theme.handheld ? 26 : 22
            font.weight: Font.Bold
        }
        TextLine { text: qsTr("The key proves that the packages come from who they say. Ocelado does not know this one yet.") }
        Card {
            Layout.fillWidth: true
            TextLine { text: dialog.key ? dialog.key.repo : ""; color: Theme.text; font.pixelSize: Theme.fontLarge; font.weight: Font.DemiBold }
            TextLine { text: dialog.key ? dialog.key.name : ""; textFormat: Text.PlainText; font.pixelSize: Theme.fontSmall }
            TextLine { text: qsTr("Key fingerprint"); font.pixelSize: Theme.fontSmall }
            TextLine {
                // In groups of four, as repositories publish it
                text: dialog.fingerprint.replace(/(.{4})(?=.)/g, "$1 ")
                color: Theme.text
                font.family: "monospace"
            }
        }
        Banner { text: qsTr("Accept it only if you added the repository yourself and its website publishes this same fingerprint. It is saved in a new snapshot: you need to restart.") }
        RowLayout {
            Layout.alignment: Qt.AlignRight
            spacing: 12
            OButton {
                text: qsTr("Trust the key")
                enabled: !Backend.applying && !Backend.systemBusy
                onClicked: {
                    dialog.close()
                    Backend.trustKey(dialog.key.repo, dialog.fingerprint)
                }
            }
            OButton { id: later; kind: "primary"; text: qsTr("Not now"); onClicked: dialog.close() }
        }
    }
}
