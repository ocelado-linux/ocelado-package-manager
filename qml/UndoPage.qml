import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import org.ocelado.package

PageBase {
    id: page
    title: qsTr("Deshacer")
    description: qsTr("Cada cambio guarda una instantánea del sistema. Tus archivos, juegos y apps Flatpak no se tocan.")

    readonly property var snapshots: JSON.parse(Backend.snapshotsJson)
    readonly property var active: snapshots.find(function (s) { return s.active }) || null
    readonly property var next: snapshots.find(function (s) { return s.default }) || null
    /// Newest one before the running one
    readonly property var previous: active ? (snapshots.find(function (s) { return s.number < page.active.number }) || null) : null
    readonly property bool idle: !Backend.applying && !Backend.systemBusy

    function date(snap) {
        var d = new Date(snap.date.replace(" ", "T"))
        return isNaN(d) ? snap.date : d.toLocaleString(Qt.locale(), "d MMM, hh:mm")
    }
    function askRollback(snap) {
        page.confirm(qsTr("¿Volver a la instantánea %1?").arg(snap.number),
                     qsTr("El sistema arrancará como estaba el %1. Se pierden las instalaciones y actualizaciones posteriores. Después hay que reiniciar.").arg(date(snap)),
                     qsTr("Volver a esta"), true, function () { Backend.rollback(snap.number); page.navigate("cart") })
    }

    Component.onCompleted: Backend.loadSnapshots()

    Banner {
        visible: Backend.pending && page.next !== null
        tone: "blue"
        iconPath: Icons.power
        title: qsTr("Hay cambios que aún no usas")
        text: page.next ? qsTr("La instantánea %1 entrará al reiniciar.").arg(page.next.number) + " " + Texts.snapshot(page.next) : ""
        OButton {
            text: qsTr("Descartar")
            enabled: page.idle
            onClicked: page.confirm(qsTr("¿Descartar los cambios pendientes?"),
                                    qsTr("El sistema se queda como está ahora. También se pierde cualquier actualización que estuviera esperando al reinicio."),
                                    qsTr("Descartar"), true, function () { Backend.discard(); page.navigate("cart") })
        }
        OButton { kind: "primary"; enabled: page.idle; text: qsTr("Reiniciar"); onClicked: Backend.reboot() }
    }
    Banner {
        visible: page.previous !== null
        iconPath: Icons.rollback
        title: qsTr("¿Algo dejó de funcionar?")
        text: page.previous ? qsTr("Vuelve a la %1, la anterior a la que usas ahora.").arg(page.previous.number) : ""
        OButton {
            kind: "warning"
            enabled: page.idle
            text: page.previous ? qsTr("Volver a la %1").arg(page.previous.number) : ""
            onClicked: page.askRollback(page.previous)
        }
    }

    SectionLabel { text: qsTr("Instantáneas") }
    TextLine {
        visible: page.snapshots.length === 0
        text: Backend.snapshotsLoaded ? qsTr("Todavía no hay ninguna.") : qsTr("Leyendo las instantáneas…")
    }
    Repeater {
        model: page.snapshots.slice(0, 12)
        delegate: Rectangle {
            id: entry
            required property var modelData
            Layout.fillWidth: true
            implicitHeight: entryRow.implicitHeight + 24
            radius: Theme.radius
            color: Theme.surface
            border.color: Theme.border
            RowLayout {
                id: entryRow
                anchors.fill: parent
                anchors.margins: 12
                anchors.leftMargin: 16
                anchors.rightMargin: 16
                spacing: 14
                Rectangle {
                    readonly property color tint: entry.modelData.active ? Theme.accent : entry.modelData.default ? Theme.blue : Theme.textFaint
                    implicitWidth: Theme.handheld ? 48 : 40
                    implicitHeight: implicitWidth
                    radius: 10
                    color: Qt.rgba(tint.r, tint.g, tint.b, 0.14)
                    Label { anchors.centerIn: parent; text: "#"; color: parent.tint; font.pixelSize: 18; font.weight: Font.Bold }
                }
                ColumnLayout {
                    Layout.fillWidth: true
                    spacing: 3
                    TextLine { text: qsTr("Instantánea %1").arg(entry.modelData.number); color: Theme.text; font.weight: Font.DemiBold }
                    TextLine { text: page.date(entry.modelData) + ". " + Texts.snapshot(entry.modelData); font.pixelSize: Theme.fontSmall }
                }
                Badge { visible: entry.modelData.active; tone: "green"; text: qsTr("En uso") }
                Badge { visible: entry.modelData.default && !entry.modelData.active; tone: "blue"; text: qsTr("Al reiniciar") }
                OButton {
                    visible: !entry.modelData.active && !entry.modelData.default
                    enabled: page.idle
                    text: qsTr("Volver a esta")
                    onClicked: page.askRollback(entry.modelData)
                }
            }
        }
    }
    TextLine {
        text: qsTr("También puedes elegir una instantánea en el menú de arranque al encender.")
        color: Theme.textFaint
        font.pixelSize: Theme.fontSmall
    }
}
