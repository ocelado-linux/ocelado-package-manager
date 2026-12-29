import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import org.ocelado.ozyp

PageBase {
    id: page
    title: qsTr("Undo")
    description: qsTr("Every change saves a snapshot of the system. Your files, games and Flatpak apps are not touched.")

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
        page.confirm(qsTr("Go back to snapshot %1?").arg(snap.number),
                     //: %1 is a date and time
                     qsTr("The system will start as it was on %1. Later installations and updates are lost. You need to restart afterwards.").arg(date(snap)),
                     qsTr("Go back to this one"), true, function () { Backend.rollback(snap.number); page.navigate("cart") })
    }

    Component.onCompleted: Backend.loadSnapshots()

    Banner {
        visible: Backend.pending && page.next !== null
        tone: "blue"
        iconPath: Icons.power
        title: qsTr("There are changes you are not using yet")
        text: page.next ? qsTr("Snapshot %1 will be used after restarting.").arg(page.next.number) + " " + Texts.snapshot(page.next) : ""
        OButton {
            text: qsTr("Discard")
            enabled: page.idle
            onClicked: page.confirm(qsTr("Discard the pending changes?"),
                                    qsTr("The system stays as it is now. Any update that was waiting for a restart is lost too."),
                                    qsTr("Discard"), true, function () { Backend.discard(); page.navigate("cart") })
        }
        OButton { kind: "primary"; enabled: page.idle; text: qsTr("Restart"); onClicked: Backend.reboot() }
    }
    Banner {
        visible: page.previous !== null
        iconPath: Icons.rollback
        title: qsTr("Did something stop working?")
        text: page.previous ? qsTr("Go back to %1, the one before the one you are using now.").arg(page.previous.number) : ""
        OButton {
            kind: "warning"
            enabled: page.idle
            text: page.previous ? qsTr("Go back to %1").arg(page.previous.number) : ""
            onClicked: page.askRollback(page.previous)
        }
    }

    SectionLabel { text: qsTr("Snapshots") }
    TextLine {
        visible: page.snapshots.length === 0
        text: Backend.snapshotsLoaded ? qsTr("There are none yet.") : qsTr("Reading the snapshots…")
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
                    TextLine { text: qsTr("Snapshot %1").arg(entry.modelData.number); color: Theme.text; font.weight: Font.DemiBold }
                    TextLine { text: page.date(entry.modelData) + ". " + Texts.snapshot(entry.modelData); font.pixelSize: Theme.fontSmall }
                }
                Badge { visible: entry.modelData.active; tone: "green"; text: qsTr("In use") }
                Badge { visible: entry.modelData.default && !entry.modelData.active; tone: "blue"; text: qsTr("After restarting") }
                OButton {
                    visible: !entry.modelData.active && !entry.modelData.default
                    enabled: page.idle
                    text: qsTr("Go back to this one")
                    onClicked: page.askRollback(entry.modelData)
                }
            }
        }
    }
    TextLine {
        text: qsTr("You can also choose a snapshot in the boot menu when turning on the device.")
        color: Theme.textFaint
        font.pixelSize: Theme.fontSmall
    }
}
