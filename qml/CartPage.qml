import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import org.ocelado.package

// From the cart to the result: summary, choices, progress and outcome.
PageBase {
    id: page
    readonly property var sim: JSON.parse(Backend.simulationJson)
    readonly property var result: JSON.parse(Backend.resultJson)
    readonly property bool finished: !Backend.applying && result.ok !== undefined
    readonly property bool isPlan: sim.result === "plan"
    readonly property var changes: isPlan ? sim.plan.changes : []
    readonly property bool blocked: isPlan && sim.blocked.length > 0
    readonly property bool asks: isPlan && !blocked && sim.confirm.length > 0
    readonly property bool fits: !isPlan || sim.free >= sim.needed
    readonly property string view: Backend.applying ? "progress" : finished ? "result"
        : Cart.count === 0 ? "empty" : Backend.simulating ? "working"
        : blocked ? "blocked" : asks ? "confirm" : (sim.result || "working")

    property bool expanded: false
    property bool understood: false
    /// Solution chosen for the conflict, none at first
    property int choice: -1
    property bool showLog: true
    property bool showRaw: false

    hints: view === "plan" ? [{ key: "Y", text: qsTr("Aplicar") }] : view === "progress" ? [{ key: "Y", text: showLog ? qsTr("Ocultar registro") : qsTr("Ver registro") }] : []

    title: view === "progress" ? qsTr("Aplicando cambios")
         : view === "result" ? (!result.ok ? qsTr("No se han aplicado los cambios") : result.what === "discard" ? qsTr("Cambios descartados") : qsTr("Cambios listos"))
         : view === "empty" ? qsTr("El carrito está vacío")
         : view === "conflict" ? qsTr("Hay que elegir") : qsTr("Revisa los cambios")
    description: view === "progress" ? qsTr("Puedes seguir usando el equipo. Lo que tienes abierto no cambia hasta que reinicies.")
         : view === "empty" ? qsTr("Busca paquetes o elige qué quitar en Instalados. Se aplica todo a la vez.")
         : view === "conflict" ? qsTr("Lo que has elegido no puede ir junto. Ocelado no decide por ti.")
         : view === "plan" ? qsTr("Es una simulación: todavía no se ha tocado nada.") : ""

    /// The focused control is gone: Main.qml picks another (controller)
    signal refocus()
    onViewChanged: if (Theme.handheld) Qt.callLater(refocus)

    function review() {
        understood = false
        choice = -1
        expanded = false
        Backend.simulate(Cart.json)
    }
    function apply() {
        if (isPlan && !blocked && fits && !Backend.systemBusy && (!asks || understood))
            Backend.apply(Cart.json, sim.id, asks)
    }
    function takeOut(names) {
        names.forEach(function (n) { Cart.drop(n) })
    }
    function gamepadAction(action) {
        if (action === "y" && view === "plan") {
            apply()
            return true
        }
        if (action === "y" && view === "progress") {
            showLog = !showLog
            return true
        }
        return false
    }
    function packages(kinds) {
        var n = changes.filter(function (c) { return kinds.indexOf(c.kind) >= 0 }).length
        return n === 1 ? qsTr("1 paquete") : qsTr("%1 paquetes").arg(n)
    }

    Component.onCompleted: if (!Backend.applying && !finished) review()
    Connections {
        target: Cart
        function onJsonChanged() { if (!Backend.applying) page.review() }
    }

    // ---- Empty and working ----
    OButton {
        visible: page.view === "empty"
        kind: "primary"
        iconPath: Icons.search
        text: qsTr("Buscar paquetes")
        onClicked: page.navigate("search")
    }
    RowLayout {
        visible: page.view === "working"
        spacing: 12
        BusyIndicator { running: visible; implicitWidth: 28; implicitHeight: 28 }
        TextLine { text: qsTr("Calculando qué cambia…") }
    }

    // ---- Summary ----
    Card {
        visible: page.view === "blocked"
        Layout.fillWidth: true
        color: Theme.amberSoft
        border.color: Theme.amberBorder
        RowLayout {
            spacing: 14
            Icon { path: Icons.shield; size: 30; color: Theme.amber; strokeWidth: 2 }
            TextLine {
                text: qsTr("No se puede: Ocelado dejaría de arrancar o de actualizarse")
                color: Theme.text
                font.pixelSize: Theme.handheld ? 22 : 19
                font.weight: Font.DemiBold
            }
        }
        TextLine {
            text: page.view === "blocked" ? qsTr("Estos cambios quitarían %1.").arg(Texts.names(page.sim.blocked, 6)) : ""
            color: Theme.amberText
        }
        TextLine {
            text: qsTr("Quita del carrito lo que lo provoca. El resto de lo que has elegido se puede instalar igual.")
            color: Theme.amberText
        }
    }
    Card {
        visible: page.view === "confirm"
        Layout.fillWidth: true
        color: Theme.amberSoft
        border.color: Theme.amberBorder
        RowLayout {
            spacing: 14
            Icon { path: Icons.warning; size: 30; color: Theme.amber; strokeWidth: 2 }
            TextLine {
                text: qsTr("Esto quitaría partes esenciales de Ocelado")
                color: Theme.text
                font.pixelSize: Theme.handheld ? 22 : 19
                font.weight: Font.DemiBold
            }
        }
        TextLine {
            text: page.view === "confirm" ? qsTr("Saldrían %1. Al reiniciar podrías quedarte sin escritorio o sin parte de lo que trae Ocelado.").arg(Texts.names(page.sim.confirm, 6)) : ""
            color: Theme.amberText
        }
    }
    GridLayout {
        visible: page.view === "plan"
        Layout.fillWidth: true
        columns: page.width > 700 ? 5 : 3
        columnSpacing: 12
        rowSpacing: 12
        Figure { label: qsTr("Entran"); value: page.packages(["install"]) }
        Figure { label: qsTr("Salen"); value: page.packages(["remove"]) }
        Figure { label: qsTr("Cambian"); value: page.packages(["upgrade", "downgrade", "replace"]) }
        Figure { label: qsTr("Descarga"); value: page.isPlan ? Theme.bytes(page.sim.plan.download) : "" }
        Figure {
            label: qsTr("En disco")
            value: !page.isPlan ? "" : page.sim.plan.space < 0 ? qsTr("%1 menos").arg(Theme.bytes(-page.sim.plan.space))
                                                               : qsTr("%1 más").arg(Theme.bytes(page.sim.plan.space))
        }
    }
    Rectangle {
        id: table
        readonly property int few: Theme.handheld ? 5 : 7
        readonly property var rows: page.expanded ? page.changes : page.changes.slice(0, few)
        visible: page.isPlan && ["plan", "confirm", "blocked"].indexOf(page.view) >= 0
        Layout.fillWidth: true
        implicitHeight: tableColumn.implicitHeight + 2
        radius: Theme.radius
        color: Theme.surface
        border.color: Theme.border
        clip: true
        ColumnLayout {
            id: tableColumn
            anchors.fill: parent
            anchors.margins: 1
            spacing: 0
            ChangeRow { header: true }
            Repeater {
                model: table.rows
                delegate: ChangeRow {
                    required property var modelData
                    required property int index
                    change: modelData
                    last: index === table.rows.length - 1
                    onClicked: Cart.drop(modelData.name)
                }
            }
        }
    }
    RowLayout {
        visible: table.visible
        spacing: 14
        OButton {
            visible: !page.expanded && page.changes.length > table.few
            text: page.changes.length - table.few === 1 ? qsTr("Ver el paquete restante") : qsTr("Ver los %1 paquetes restantes").arg(page.changes.length - table.few)
            onClicked: page.expanded = true
        }
        TextLine {
            visible: page.fits
            text: page.isPlan ? qsTr("Quedan %1 libres.").arg(Theme.bytes(page.sim.free)) : ""
            color: Theme.textFaint
            font.pixelSize: Theme.fontSmall
        }
    }
    Banner {
        visible: page.isPlan && !page.fits
        iconPath: Icons.storage
        title: qsTr("No hay espacio suficiente")
        text: page.isPlan ? qsTr("Hacen falta %1 y quedan %2.").arg(Theme.bytes(page.sim.needed)).arg(Theme.bytes(page.sim.free)) : ""
    }
    Banner {
        visible: Backend.systemBusy && ["plan", "confirm"].indexOf(page.view) >= 0
        tone: "blue"
        iconPath: Icons.updates
        text: qsTr("Ocelado se está actualizando en segundo plano. Podrás aplicar cuando termine.")
    }
    CheckBox {
        id: check
        visible: page.view === "confirm"
        checked: page.understood
        onToggled: page.understood = checked
        focusPolicy: Qt.StrongFocus
        spacing: 12
        padding: 6
        // A press from the controller arrives as clicked()
        onClicked: page.understood = checked
        text: qsTr("Entiendo que Ocelado puede dejar de funcionar")
        indicator: Rectangle {
            x: check.leftPadding
            anchors.verticalCenter: parent.verticalCenter
            implicitWidth: Theme.handheld ? 30 : 24
            implicitHeight: implicitWidth
            radius: 6
            color: page.understood ? Theme.amber : "transparent"
            border.width: check.activeFocus ? 3 : 2
            border.color: check.activeFocus ? Theme.accent : page.understood ? Theme.amber : "#7d9086"
            Icon { anchors.centerIn: parent; visible: page.understood; path: Icons.check; size: 18; color: "#1c1608"; strokeWidth: 3 }
        }
        contentItem: Label {
            leftPadding: check.indicator.width + check.spacing
            text: check.text
            color: Theme.text
            font.pixelSize: Theme.fontBody
            verticalAlignment: Text.AlignVCenter
        }
    }
    RowLayout {
        visible: page.view === "plan"
        Layout.fillWidth: true
        spacing: 12
        TextLine {
            text: qsTr("Se pedirá tu contraseña. Tendrás que reiniciar para usar los cambios.")
            font.pixelSize: Theme.fontSmall
        }
        OButton { visible: !Theme.handheld; text: qsTr("Volver al carrito"); onClicked: page.navigate("search") }
        OButton {
            kind: "primary"
            enabled: page.fits && !Backend.systemBusy
            text: qsTr("Aplicar cambios")
            onClicked: page.apply()
        }
    }
    RowLayout {
        visible: page.view === "confirm" || page.view === "blocked"
        Layout.fillWidth: true
        spacing: 12
        TextLine {
            text: page.view === "confirm" ? qsTr("Si algo sale mal, podrás elegir la instantánea anterior en el menú de arranque.") : ""
            font.pixelSize: Theme.fontSmall
        }
        OButton {
            visible: page.view === "confirm"
            kind: "warning"
            enabled: page.understood && page.fits && !Backend.systemBusy
            text: qsTr("Quitar de todas formas")
            onClicked: page.apply()
        }
        OButton {
            kind: "primary"
            text: qsTr("Cancelar lo que iba a quitar")
            onClicked: page.takeOut(Cart.names(Cart.remove))
            visible: Cart.remove.length > 0
        }
        OButton {
            visible: Cart.remove.length === 0
            kind: "primary"
            text: qsTr("Vaciar el carrito")
            onClicked: Cart.clear()
        }
    }

    // ---- Conflict ----
    ColumnLayout {
        id: conflict
        readonly property var problem: page.view === "conflict" ? page.sim.problems[0] : null
        visible: problem !== null
        Layout.fillWidth: true
        spacing: Theme.gap
        Repeater {
            model: conflict.problem ? conflict.problem.solutions : []
            delegate: AbstractButton {
                id: option
                required property var modelData
                required property int index
                readonly property bool on: page.choice === index
                Layout.fillWidth: true
                enabled: modelData.supported
                visible: modelData.supported
                focusPolicy: Qt.StrongFocus
                padding: 18
                onClicked: page.choice = index
                Keys.onReturnPressed: clicked()
                background: Rectangle {
                    radius: Theme.radius
                    color: option.hovered || option.activeFocus ? Theme.surfaceHigh : Theme.surface
                    border.width: option.activeFocus || option.on ? Theme.focusWidth : 1
                    border.color: option.activeFocus || option.on ? Theme.accent : Theme.border
                }
                contentItem: RowLayout {
                    spacing: 16
                    Rectangle {
                        implicitWidth: 22
                        implicitHeight: 22
                        radius: 11
                        color: "transparent"
                        border.width: 2
                        border.color: option.on ? Theme.accent : "#7d9086"
                        Rectangle { anchors.centerIn: parent; width: 10; height: 10; radius: 5; color: Theme.accent; visible: option.on }
                    }
                    TextLine {
                        text: Texts.solution(option.modelData.actions)
                        color: Theme.text
                        font.pixelSize: Theme.fontLarge
                        font.weight: Font.DemiBold
                    }
                }
            }
        }
        TextLine {
            visible: conflict.problem !== null && !conflict.problem.solutions.some(function (s) { return s.supported })
            text: qsTr("No hay ninguna opción segura para esto. Saca del carrito alguno de los paquetes que has elegido.")
        }
        OButton { visible: !page.showRaw; text: qsTr("Ver el mensaje original"); onClicked: page.showRaw = true }
        Card {
            visible: page.showRaw
            Layout.fillWidth: true
            TextLine {
                text: conflict.problem ? conflict.problem.raw : ""
                font.family: "monospace"
                font.pixelSize: Theme.fontSmall
            }
        }
        RowLayout {
            spacing: 12
            TextLine { text: qsTr("Después verás el resumen, con tu elección."); font.pixelSize: Theme.fontSmall }
            OButton { visible: !Theme.handheld; text: qsTr("Volver al carrito"); onClicked: page.navigate("search") }
            OButton {
                kind: "primary"
                enabled: page.choice >= 0
                text: qsTr("Continuar")
                onClicked: Cart.load(Backend.solve(Cart.json, JSON.stringify(conflict.problem.solutions[page.choice])))
            }
        }
    }

    // ---- Nothing to do, not found, could not work it out ----
    Card {
        visible: ["nothing", "not_found", "error"].indexOf(page.view) >= 0
        Layout.fillWidth: true
        readonly property var why: page.view === "error" ? Texts.failure(page.sim.error.reason)
            : page.view === "not_found" ? { title: qsTr("Ya no están en los repositorios"), text: Texts.names(page.sim.names, 6) }
            : { title: qsTr("No hay nada que cambiar"), text: qsTr("Lo que has elegido ya está como quieres.") }
        id: noPlan
        TextLine { text: noPlan.why.title; color: Theme.text; font.pixelSize: Theme.fontLarge; font.weight: Font.DemiBold }
        TextLine { text: noPlan.why.text }
        TextLine { visible: text !== ""; text: page.view === "error" ? page.sim.error.detail : ""; font.pixelSize: Theme.fontSmall; color: Theme.textFaint }
        RowLayout {
            spacing: 12
            OButton {
                kind: "primary"
                visible: page.view === "error"
                text: qsTr("Reintentar")
                onClicked: page.review()
            }
            OButton {
                visible: page.view === "not_found"
                kind: "primary"
                text: qsTr("Sacarlos del carrito")
                onClicked: page.takeOut(page.sim.names)
            }
            OButton { text: qsTr("Vaciar el carrito"); onClicked: Cart.clear() }
        }
    }

    // ---- Progress and result ----
    ProgressCard { visible: page.view === "progress"; Layout.fillWidth: true }

    Card {
        visible: page.view === "result" && page.result.ok === true
        Layout.fillWidth: true
        RowLayout {
            spacing: 18
            Rectangle {
                implicitWidth: Theme.handheld ? 64 : 52
                implicitHeight: implicitWidth
                radius: width / 2
                color: Theme.accentSoft
                Icon { anchors.centerIn: parent; path: Icons.check; size: Theme.iconSize + 4; strokeWidth: 2.4; color: Theme.accentSoftText }
            }
            ColumnLayout {
                Layout.fillWidth: true
                spacing: 3
                TextLine {
                    text: Backend.pending ? qsTr("Reinicia para empezar a usarlos") : qsTr("El sistema sigue como estaba")
                    color: Theme.text
                    font.pixelSize: Theme.fontLarge
                    font.weight: Font.DemiBold
                }
                TextLine { visible: text !== ""; text: page.lastChanges }
            }
            OButton {
                text: Backend.pending ? qsTr("Luego") : qsTr("Cerrar")
                onClicked: {
                    Backend.clearResult()
                    page.navigate("search")
                }
            }
            OButton {
                visible: Backend.pending
                kind: "primary"
                iconPath: Icons.power
                text: qsTr("Reiniciar ahora")
                onClicked: Backend.reboot()
            }
        }
    }
    property string lastChanges: ""
    Connections {
        target: Backend
        function onApplyingChanged() {
            if (Backend.applying)
                page.lastChanges = Texts.changes(Cart.names(Cart.install), Cart.names(Cart.remove))
        }
    }
    Banner {
        visible: page.view === "result" && page.result.ok === true && Backend.pending
        tone: "blue"
        iconPath: Icons.rollback
        title: qsTr("¿Has cambiado de idea?")
        text: qsTr("Puedes descartar los cambios pendientes sin reiniciar. Si añades algo más, se suma a ellos.")
        OButton {
            text: qsTr("Descartar")
            onClicked: page.confirm(qsTr("¿Descartar los cambios pendientes?"),
                                    qsTr("El sistema se queda como está ahora. También se pierde cualquier actualización que estuviera esperando al reinicio."),
                                    qsTr("Descartar"), true, function () { Backend.discard() })
        }
    }

    Card {
        id: failed
        readonly property var why: Texts.failure(page.result.reason)
        visible: page.view === "result" && page.result.ok === false
        Layout.fillWidth: true
        RowLayout {
            spacing: 14
            Icon { path: Icons[failed.why.icon]; size: 30; color: Theme.amber; strokeWidth: 2 }
            TextLine {
                text: failed.why.title
                color: Theme.text
                font.pixelSize: Theme.handheld ? 22 : 19
                font.weight: Font.DemiBold
            }
        }
        TextLine { text: failed.why.text + " " + qsTr("El sistema está igual que antes y el carrito se conserva."); color: Theme.textSoft }
        TextLine {
            visible: text !== ""
            text: page.result.detail || ""
            color: Theme.textFaint
            font.pixelSize: Theme.fontSmall
        }
        RowLayout {
            spacing: 12
            OButton {
                kind: "primary"
                text: Cart.count > 0 ? qsTr("Revisar otra vez") : qsTr("Cerrar")
                onClicked: {
                    Backend.clearResult()
                    page.review()
                }
            }
        }
    }

    RowLayout {
        visible: logView.visible || (page.view === "progress" && !page.showLog)
        spacing: 10
        SectionLabel { Layout.fillWidth: true; text: qsTr("Registro") }
        OButton {
            visible: page.view === "progress"
            text: page.showLog ? qsTr("Ocultar") : qsTr("Ver")
            onClicked: page.showLog = !page.showLog
        }
        OButton { text: qsTr("Copiar"); onClicked: logView.copy() }
        OButton {
            visible: page.view === "result"
            text: saved === "" ? qsTr("Guardar") : qsTr("Guardado en Descargas")
            property string saved: ""
            onClicked: saved = Backend.saveLog()
        }
    }
    LogView {
        id: logView
        visible: Backend.log !== "" && (page.view === "result" || (page.view === "progress" && page.showLog))
        Layout.fillWidth: true
        Layout.preferredHeight: Math.max(160, page.height - (Theme.handheld ? 380 : 440))
    }

    component Figure: Rectangle {
        id: figure
        property string label
        property string value
        Layout.fillWidth: true
        Layout.preferredWidth: 100 // the same for all: equal columns
        implicitHeight: figureColumn.implicitHeight + 28
        radius: Theme.radius
        color: Theme.surface
        border.color: Theme.border
        ColumnLayout {
            id: figureColumn
            anchors.fill: parent
            anchors.margins: 14
            spacing: 2
            TextLine { text: figure.label; font.pixelSize: Theme.fontSmall }
            TextLine { text: figure.value; color: Theme.text; font.pixelSize: Theme.fontLarge; font.weight: Font.DemiBold; elide: Text.ElideRight; wrapMode: Text.NoWrap }
        }
    }
}
