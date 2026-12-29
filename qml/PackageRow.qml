import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import org.ocelado.ozyp

// A package in a list. With a controller A does the main action and the
// details are shown beside the list; with a mouse the row opens in place.
AbstractButton {
    id: row
    property var pkg: ({})
    /// It will be there after the reboot
    property bool present: false
    property bool expanded: false
    property string badge: ""
    property string badgeTone: "neutral"
    /// Text of the button when the package is not in the cart
    property string actionText: present ? qsTr("Remove") : qsTr("Add")
    readonly property string cartState: { Cart.json; return Cart.state(pkg.name) }
    readonly property bool blocked: present && pkg.essential === "blocked"
    readonly property var details: JSON.parse(Backend.detailsJson)

    signal act()

    focusPolicy: Qt.StrongFocus
    leftPadding: Theme.handheld ? 20 : 16
    rightPadding: leftPadding
    topPadding: 12
    bottomPadding: 12
    Keys.onReturnPressed: row.clicked()
    Keys.onEnterPressed: row.clicked()
    Accessible.name: pkg.name + ". " + pkg.summary

    background: Rectangle {
        radius: Theme.radius
        color: row.hovered || row.expanded || (row.activeFocus && Theme.handheld) ? Theme.surfaceHigh : Theme.surface
        border.width: row.activeFocus ? Theme.focusWidth : 1
        border.color: row.activeFocus || row.expanded ? Theme.accent : Theme.border
    }

    contentItem: ColumnLayout {
        spacing: 12
        RowLayout {
            spacing: Theme.handheld ? 18 : 14
            Rectangle {
                readonly property color tint: row.present ? Theme.accent : Theme.blue
                Layout.preferredWidth: Theme.handheld ? 48 : 40
                Layout.preferredHeight: Layout.preferredWidth
                radius: 10
                color: Qt.rgba(tint.r, tint.g, tint.b, 0.14)
                Label {
                    anchors.centerIn: parent
                    text: row.pkg.name.charAt(0).toUpperCase()
                    color: parent.tint
                    font.pixelSize: Theme.handheld ? 20 : 16
                    font.weight: Font.Bold
                }
            }
            ColumnLayout {
                Layout.fillWidth: true
                spacing: 3
                RowLayout {
                    spacing: 8
                    Label {
                        Layout.maximumWidth: row.width * 0.5
                        text: row.pkg.name
                        color: Theme.text
                        font.pixelSize: Theme.handheld ? 20 : 15
                        font.weight: Font.DemiBold
                        elide: Text.ElideRight
                    }
                    Label {
                        Layout.fillWidth: true
                        text: row.pkg.version + (row.pkg.repo ? ", " + row.pkg.repo : "")
                        color: Theme.textFaint
                        font.pixelSize: Theme.fontSmall
                        elide: Text.ElideRight
                    }
                }
                Label {
                    Layout.fillWidth: true
                    text: row.pkg.summary
                    color: Theme.textMuted
                    font.pixelSize: Theme.fontSmall
                    elide: Text.ElideRight
                }
            }
            Badge {
                visible: text !== ""
                text: row.cartState === "install" ? qsTr("In the cart")
                    : row.cartState === "remove" ? qsTr("Will be removed") : row.badge
                tone: row.cartState === "install" ? "green" : row.cartState === "remove" ? "amber" : row.badgeTone
            }
            OButton {
                visible: !Theme.handheld && !row.blocked
                text: row.cartState !== "" ? qsTr("Take out") : row.actionText
                onClicked: row.act()
            }
        }

        // Opened in place (mouse)
        ColumnLayout {
            visible: row.expanded && !Theme.handheld
            spacing: 12
            Rectangle { Layout.fillWidth: true; implicitHeight: 1; color: Theme.borderStrong }
            TextLine {
                visible: text !== ""
                text: row.details.name === row.pkg.name ? row.details.description : ""
                color: Theme.textSoft
                font.pixelSize: Theme.fontSmall
                maximumLineCount: 8
                elide: Text.ElideRight
            }
            FlathubLine {
                visible: row.details.name === row.pkg.name && row.details.flathub !== "" && !row.present
                appId: row.details.flathub || ""
                already: row.details.flathubInstalled === true
            }
        }
    }

    component FlathubLine: RowLayout {
        property string appId
        property bool already
        spacing: 12
        Icon { path: Icons.globe; size: 18; color: Theme.blueSoftText }
        TextLine {
            text: parent.already ? qsTr("You already have it installed from Flathub.")
                                 : qsTr("Also on Flathub. Installed from there, no restart is needed.")
            color: Theme.blueSoftText
            font.pixelSize: Theme.fontSmall
        }
        OButton {
            visible: !parent.already
            enabled: Backend.flathubInstalling === ""
            text: Backend.flathubInstalling === parent.appId ? qsTr("Installing…") : qsTr("Use Flathub")
            onClicked: Backend.installFromFlathub(parent.appId)
        }
    }
}
