import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import org.ocelado.package

Card {
    id: card
    readonly property var progress: JSON.parse(Backend.progressJson)
    readonly property var stages: ["prepare", "download", "install", "finish"]
    readonly property int stage: Math.max(0, stages.indexOf(progress.stage))
    // Downloading is the first 40 %, installing up to 95 %
    readonly property real done: {
        var part = progress.total > 0 ? progress.current / progress.total : 0
        return [0.02, 0.02 + 0.38 * part, 0.4 + 0.55 * part, 0.97][stage]
    }

    spacing: 16
    RowLayout {
        ColumnLayout {
            Layout.fillWidth: true
            spacing: 3
            Label {
                Layout.fillWidth: true
                text: [qsTr("Preparando"), qsTr("Descargando %1").arg(card.progress.package),
                       (card.progress.removing ? qsTr("Quitando %1") : qsTr("Instalando %1")).arg(card.progress.package),
                       qsTr("Terminando")][card.stage]
                color: Theme.text
                font.pixelSize: Theme.fontLarge
                font.weight: Font.DemiBold
                elide: Text.ElideRight
            }
            TextLine {
                text: card.progress.total > 0 ? qsTr("Paquete %1 de %2").arg(card.progress.current).arg(card.progress.total)
                                              : qsTr("Puede tardar unos minutos")
                font.pixelSize: Theme.fontSmall
            }
        }
        Label {
            text: qsTr("%1 %").arg(Math.round(card.done * 100))
            color: Theme.accentSoftText
            font.pixelSize: Theme.handheld ? 28 : 22
            font.weight: Font.Bold
        }
    }
    Rectangle {
        Layout.fillWidth: true
        implicitHeight: Theme.handheld ? 14 : 10
        radius: height / 2
        color: Theme.surfaceHigh
        Rectangle {
            width: Math.max(parent.height, parent.width * card.done)
            height: parent.height
            radius: height / 2
            color: Theme.accent
            Behavior on width { NumberAnimation { duration: 200 } }
        }
    }
    RowLayout {
        spacing: Theme.handheld ? 40 : 28
        Repeater {
            model: [qsTr("Preparar"), qsTr("Descargar"), qsTr("Instalar"), qsTr("Terminar")]
            delegate: RowLayout {
                id: step
                required property string modelData
                required property int index
                readonly property bool past: index < card.stage
                readonly property bool now: index === card.stage
                spacing: 10
                Item {
                    implicitWidth: 20
                    implicitHeight: 20
                    Icon {
                        visible: step.past
                        path: Icons.check
                        size: 20
                        strokeWidth: 2.4
                        color: Theme.accentSoftText
                    }
                    Rectangle {
                        visible: !step.past
                        anchors.fill: parent
                        radius: 10
                        color: "transparent"
                        border.width: step.now ? 5 : 2
                        border.color: step.now ? Theme.accent : Theme.borderStrong
                    }
                }
                Label {
                    text: step.modelData
                    color: step.past || step.now ? Theme.text : Theme.textFaint
                    font.pixelSize: Theme.fontBody
                    font.weight: step.now ? Font.DemiBold : Font.Normal
                }
            }
        }
    }
}
