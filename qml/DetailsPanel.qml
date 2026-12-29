import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import org.ocelado.ozyp

// The focused package, beside the list (controller layout).
Card {
    id: panel
    property var pkg: null
    property bool present: false
    readonly property var details: JSON.parse(Backend.detailsJson)
    readonly property bool loaded: pkg !== null && details.name === pkg.name
    readonly property string cartState: { Cart.json; return pkg ? Cart.state(pkg.name) : "" }
    readonly property bool blocked: pkg !== null && present && pkg.essential === "blocked"
    signal act()

    function focusButton() {
        (flathub.visible && useFlathub.visible ? useFlathub : action).forceActiveFocus(Qt.TabFocusReason)
    }
    function hasFocus(item) {
        return item === useFlathub || item === action
    }

    spacing: 14
    TextLine {
        text: panel.pkg ? panel.pkg.name : ""
        color: Theme.text
        font.pixelSize: 24
        font.weight: Font.DemiBold
        elide: Text.ElideRight
        wrapMode: Text.WrapAnywhere
        maximumLineCount: 2
    }
    TextLine {
        Layout.fillHeight: true
        Layout.minimumHeight: 40
        text: panel.loaded && panel.details.description !== "" ? panel.details.description : (panel.pkg ? panel.pkg.summary : "")
        color: Theme.textSoft
        elide: Text.ElideRight
    }
    TextLine {
        text: {
            if (!panel.pkg)
                return ""
            var out = [qsTr("Version %1").arg(panel.pkg.version)]
            if (panel.pkg.repo)
                out.push(qsTr("Repository %1").arg(panel.pkg.repo))
            if (panel.loaded && panel.details.size)
                //: %1 is a size, such as 12 MB
                out.push(qsTr("Takes up %1").arg(panel.details.size))
            return out.join("\n")
        }
        font.pixelSize: Theme.fontSmall
    }
    Rectangle {
        id: flathub
        visible: panel.loaded && panel.details.flathub !== "" && !panel.present
        Layout.fillWidth: true
        implicitHeight: flathubColumn.implicitHeight + 28
        radius: 12
        color: Theme.blueSoft
        ColumnLayout {
            id: flathubColumn
            anchors.fill: parent
            anchors.margins: 14
            spacing: 10
            TextLine {
                text: panel.details.flathubInstalled ? qsTr("You already have it installed from Flathub.")
                                                     : qsTr("Also on Flathub. Installed from there, no restart is needed.")
                color: Theme.blueSoftText
                font.pixelSize: Theme.fontSmall
            }
            OButton {
                id: useFlathub
                visible: !panel.details.flathubInstalled
                Layout.fillWidth: true
                enabled: Backend.flathubInstalling === ""
                text: Backend.flathubInstalling !== "" ? qsTr("Installing…") : qsTr("Use Flathub")
                onClicked: Backend.installFromFlathub(panel.details.flathub)
            }
        }
    }
    TextLine {
        visible: panel.blocked
        text: qsTr("Ocelado needs it to start or to update: it cannot be removed.")
        color: Theme.amberText
        font.pixelSize: Theme.fontSmall
    }
    OButton {
        id: action
        visible: panel.pkg !== null && !panel.blocked
        Layout.fillWidth: true
        kind: panel.present || panel.cartState !== "" ? "secondary" : "primary"
        text: panel.cartState !== "" ? qsTr("Take out of the cart") : panel.present ? qsTr("Remove") : qsTr("Add to the cart")
        onClicked: panel.act()
    }
}
