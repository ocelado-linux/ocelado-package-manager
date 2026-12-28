import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import org.ocelado.package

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
            text: qsTr("Un repositorio tiene una clave nueva")
            color: Theme.text
            font.pixelSize: Theme.handheld ? 26 : 22
            font.weight: Font.Bold
        }
        TextLine { text: qsTr("La clave demuestra que los paquetes son de quien dicen ser. Ocelado aún no conoce esta.") }
        Card {
            Layout.fillWidth: true
            TextLine { text: dialog.key ? dialog.key.repo : ""; color: Theme.text; font.pixelSize: Theme.fontLarge; font.weight: Font.DemiBold }
            TextLine { text: dialog.key ? dialog.key.name : ""; textFormat: Text.PlainText; font.pixelSize: Theme.fontSmall }
            TextLine { text: qsTr("Huella de la clave"); font.pixelSize: Theme.fontSmall }
            TextLine {
                // In groups of four, as repositories publish it
                text: dialog.fingerprint.replace(/(.{4})(?=.)/g, "$1 ")
                color: Theme.text
                font.family: "monospace"
            }
        }
        Banner { text: qsTr("Acéptala solo si has añadido tú el repositorio y su web publica esta misma huella. Se guarda en una instantánea nueva: hay que reiniciar.") }
        RowLayout {
            Layout.alignment: Qt.AlignRight
            spacing: 12
            OButton {
                text: qsTr("Confiar en la clave")
                enabled: !Backend.applying && !Backend.systemBusy
                onClicked: {
                    dialog.close()
                    Backend.trustKey(dialog.key.repo, dialog.fingerprint)
                }
            }
            OButton { id: later; kind: "primary"; text: qsTr("Ahora no"); onClicked: dialog.close() }
        }
    }
}
