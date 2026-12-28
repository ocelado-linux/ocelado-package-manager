import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import org.ocelado.package

Item {
    id: page
    readonly property var hints: [{ key: "X", text: qsTr("Filtrar") }, { key: "Y", text: qsTr("Carrito") }]
    readonly property string accept: qsTr("Seleccionar")
    signal navigate(string pageId)

    readonly property var all: JSON.parse(Backend.installedJson)
    property string filter: "user"
    property string text: ""
    readonly property var shown: {
        var t = text.toLowerCase()
        var f = filter
        return all.filter(function (p) {
            if (f === "pending" ? p.state === "current" : f === "user" && !p.by_user && p.state === "current")
                return false
            return t === "" || p.name.toLowerCase().indexOf(t) >= 0 || p.summary.toLowerCase().indexOf(t) >= 0
        })
    }

    function ensureVisible(item) {
        if (item.listIndex !== undefined)
            list.positionViewAtIndex(item.listIndex, ListView.Contain)
    }
    function gamepadAction(action) {
        if (action === "x") {
            field.forceActiveFocus()
            return true
        }
        if (action === "y") {
            navigate("cart")
            return true
        }
        return false
    }

    Component.onCompleted: Backend.loadInstalled()
    Timer { id: typing; interval: 200; onTriggered: page.text = field.text.trim() }

    ColumnLayout {
        anchors.fill: parent
        anchors.margins: Theme.handheld ? 0 : 36
        anchors.topMargin: Theme.handheld ? 0 : 32
        anchors.bottomMargin: 0
        spacing: 16
        ColumnLayout {
            spacing: 6
            Label {
                text: qsTr("Instalados")
                color: Theme.text
                font.pixelSize: Theme.fontTitle
                font.weight: Font.Bold
            }
            TextLine {
                visible: Backend.pending
                text: qsTr("Lo que tendrás al reiniciar, con los cambios pendientes ya contados.")
            }
        }
        RowLayout {
            spacing: 8
            SearchField {
                id: field
                Layout.fillWidth: true
                Layout.rightMargin: 4
                placeholderText: qsTr("Filtrar")
                onTextEdited: typing.restart()
            }
            Chip { text: qsTr("Instalados por ti"); on: page.filter === "user"; onClicked: page.filter = "user" }
            Chip { text: qsTr("Todos"); on: page.filter === "all"; onClicked: page.filter = "all" }
            Chip {
                visible: Backend.pending
                text: qsTr("Pendientes")
                on: page.filter === "pending"
                onClicked: page.filter = "pending"
            }
        }
        TextLine {
            visible: page.shown.length === 0
            text: !Backend.installedLoaded ? qsTr("Leyendo los paquetes instalados…") : qsTr("No hay paquetes que mostrar aquí.")
        }
        ListView {
            id: list
            Layout.fillWidth: true
            Layout.fillHeight: true
            clip: true
            spacing: 10
            cacheBuffer: 400
            boundsBehavior: Flickable.StopAtBounds
            keyNavigationEnabled: false
            ScrollBar.vertical: ScrollBar { policy: ScrollBar.AsNeeded }
            bottomMargin: 20
            model: page.shown
            delegate: PackageRow {
                required property var modelData
                required property int index
                readonly property int listIndex: index
                width: ListView.view.width - 10
                pkg: modelData
                // One that is leaving can only be kept, that is, installed
                present: modelData.state !== "leaving"
                actionText: present ? qsTr("Quitar") : qsTr("Conservar")
                badge: modelData.state === "arriving" ? qsTr("Al reiniciar")
                     : modelData.state === "leaving" ? qsTr("Se va al reiniciar")
                     : modelData.state === "changing" ? qsTr("Cambia al reiniciar")
                     : modelData.essential === "blocked" ? qsTr("Imprescindible")
                     : modelData.essential === "confirm" ? qsTr("Esencial") : ""
                badgeTone: modelData.state === "leaving" ? "amber" : modelData.state === "current" ? "neutral" : "blue"
                onAct: Cart.toggle(pkg, present)
                onClicked: act()
            }
        }
    }
}
