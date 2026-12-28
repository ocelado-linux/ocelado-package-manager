import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import org.ocelado.package

ApplicationWindow {
    id: win

    property string current: Pages.find(Backend.startPage) ? Backend.startPage : "search"

    width: Backend.handheld ? 1280 : 1180
    height: Backend.handheld ? 800 : 820
    minimumWidth: 860
    minimumHeight: 560
    visible: true
    visibility: Backend.handheld ? Window.FullScreen : Window.AutomaticVisibility
    title: "Ocelado Package"
    color: Theme.window

    function go(id) {
        if (Pages.find(id))
            current = id
    }
    function step(delta) {
        var n = Pages.all.length
        for (var i = 0; i < n; ++i)
            if (Pages.all[i].id === current) {
                go(Pages.all[((i + delta) % n + n) % n].id)
                return
            }
    }

    // ---- Gamepad and keyboard navigation ----
    //
    // Spatial: up/down/left/right go to the nearest control in that
    // direction, only inside the open dialog or the current page (never the
    // sidebar or the tabs; L1/R1 change section).

    function navRoot() {
        if (confirm.opened)
            return confirm.contentItem
        if (keyDialog.opened)
            return keyDialog.contentItem
        return pageLoader.item
    }

    function collect(item, out) {
        if (!item || !item.visible || out.indexOf(item) >= 0)
            return
        if (item.activeFocusOnTab && item.enabled && item.width > 0 && item.height > 0) {
            out.push(item)
            return // a control's own parts are not separate stops
        }
        var kids = item.children
        for (var i = 0; i < kids.length; ++i)
            collect(kids[i], out)
        // Flickable/ScrollView keep their children in contentItem
        if (item.contentItem && item.contentItem !== item && item.contentItem.parent === item)
            collect(item.contentItem, out)
    }

    function focusables() {
        var out = []
        collect(navRoot(), out)
        return out
    }

    function rect(item) {
        var p = item.mapToItem(null, 0, 0)
        return { l: p.x, t: p.y, r: p.x + item.width, b: p.y + item.height,
                 cx: p.x + item.width / 2, cy: p.y + item.height / 2 }
    }

    function focusItem(item) {
        if (!item)
            return
        item.forceActiveFocus(Qt.TabFocusReason)
        var page = pageLoader.item
        if (!confirm.opened && !keyDialog.opened && page && page.ensureVisible)
            page.ensureVisible(item)
    }

    function focusFirst() {
        var list = focusables()
        if (list.length === 0)
            return
        var best = list[0], bc = rect(best)
        for (var i = 1; i < list.length; ++i) {
            var c = rect(list[i])
            if (c.t < bc.t - 4 || (Math.abs(c.t - bc.t) <= 4 && c.l < bc.l)) {
                best = list[i]
                bc = c
            }
        }
        focusItem(best)
    }

    function moveFocus(direction) {
        var list = focusables()
        var current = win.activeFocusItem
        var index = list.indexOf(current)
        if (index < 0) {
            // focus is inside a control (e.g. a TextArea's parts) or nowhere
            for (var k = 0; k < list.length && index < 0; ++k)
                for (var it = current; it; it = it.parent)
                    if (it === list[k]) { index = k; break }
        }
        if (index < 0) {
            focusFirst()
            return
        }
        // Distance between edges in the direction of travel, plus a penalty
        // for being off to the side (0 when the two overlap).
        var from = rect(list[index])
        var best = null, bestScore = 1e9
        for (var i = 0; i < list.length; ++i) {
            if (i === index)
                continue
            var c = rect(list[i])
            var along, gap
            if (direction === "down" || direction === "up") {
                along = direction === "down" ? c.t - from.b : from.t - c.b
                if ((direction === "down" ? c.cy - from.cy : from.cy - c.cy) <= 4)
                    continue
                gap = Math.max(0, c.l - from.r, from.l - c.r)
            } else {
                along = direction === "right" ? c.l - from.r : from.l - c.r
                if ((direction === "right" ? c.cx - from.cx : from.cx - c.cx) <= 4)
                    continue
                // sideways only to things on the same row
                if (c.b <= from.t || c.t >= from.b)
                    continue
                gap = 0
            }
            var score = Math.max(0, along) + 3 * gap
            if (score < bestScore) {
                bestScore = score
                best = list[i]
            }
        }
        if (best)
            focusItem(best)
    }

    function activate(item) {
        for (var it = item; it; it = it.parent) {
            if (typeof it.clicked === "function") {
                if (it.enabled)
                    it.clicked()
                return
            }
        }
    }

    function closeWindow(ask) {
        if (Backend.applying)
            confirm.ask(qsTr("Hay cambios en marcha"),
                        qsTr("Si cierras, la operación sigue sola hasta el final, pero no verás cómo acaba."),
                        qsTr("Cerrar"), true, function () { Qt.quit() })
        else if (ask)
            confirm.ask(qsTr("¿Cerrar Ocelado Package?"), Cart.count > 0 ? qsTr("Se vacía el carrito.") : "",
                        qsTr("Cerrar"), false, function () { Qt.quit() })
        else
            Qt.quit()
    }
    onClosing: function (event) {
        if (Backend.applying) {
            event.accepted = false
            closeWindow(true)
        }
    }

    function handleNav(action) {
        var dialog = confirm.opened ? confirm : keyDialog.opened ? keyDialog : null
        if (dialog && action === "back") {
            dialog.close()
            return
        }
        // The page gets the first chance
        var page = pageLoader.item
        if (!dialog && page && page.gamepadAction && page.gamepadAction(action))
            return
        switch (action) {
        case "up": case "down": case "left": case "right": moveFocus(action); break
        case "accept": activate(win.activeFocusItem); break
        case "back": if (current !== "search") go("search"); break
        case "prev": if (!dialog) step(-1); break
        case "next": if (!dialog) step(1); break
        case "view": if (Backend.handheld) win.showMinimized(); break
        case "menu": if (Backend.handheld && !dialog) closeWindow(true); break
        }
    }

    /// Only once per key: "not now" is an answer
    property var askedKeys: []
    function askKey() {
        var keys = JSON.parse(Backend.keysJson).filter(function (k) { return win.askedKeys.indexOf(k.fingerprint) < 0 })
        if (keys.length === 0 || keyDialog.opened)
            return
        askedKeys = askedKeys.concat([keys[0].fingerprint])
        keyDialog.ask(keys[0])
    }

    Connections {
        target: Backend
        function onGamepad(action) { win.handleNav(action) }
        function onKeysJsonChanged() { win.askKey() }
        function onApplyingChanged() { if (Backend.applying) win.go("cart") }
        function onFinished(ok) {
            var what = JSON.parse(Backend.resultJson).what
            if (ok && (what === "apply" || what === "rollback"))
                Cart.clear()
            if (ok && what === "key")
                Backend.refreshRepos()
            if (win.current !== "cart")
                win.go("cart")
        }
        function onFlathubDone(id, error) {
            if (error === "") {
                notice.show(true, qsTr("Instalada desde Flathub. Ya puedes abrirla."))
                Cart.drop(JSON.parse(Backend.detailsJson).name || "")
            } else {
                notice.show(false, qsTr("No se pudo instalar desde Flathub: %1").arg(error))
            }
        }
    }
    Timer { running: true; repeat: true; interval: 3000; onTriggered: Backend.checkBusy() }

    // Keyboard equivalents of L1/R1. Arrow keys (and Steam's desktop
    // controller layout, which sends them) move like the d-pad when the
    // focused control does not use them.
    readonly property bool inDialog: confirm.opened || keyDialog.opened
    Shortcut { sequences: ["Ctrl+Tab", "Ctrl+PgDown"]; onActivated: win.handleNav("next") }
    Shortcut { sequences: ["Ctrl+Shift+Tab", "Ctrl+PgUp"]; onActivated: win.handleNav("prev") }
    Shortcut { sequence: "Ctrl+F"; onActivated: { win.go("search"); Qt.callLater(function () { win.handleNav("x") }) } }
    Shortcut { sequence: "Down"; enabled: win.inDialog; onActivated: win.handleNav("down") }
    Shortcut { sequence: "Up"; enabled: win.inDialog; onActivated: win.handleNav("up") }
    Shortcut { sequence: "Left"; enabled: win.inDialog; onActivated: win.handleNav("left") }
    Shortcut { sequence: "Right"; enabled: win.inDialog; onActivated: win.handleNav("right") }
    Shortcut { sequence: "Esc"; enabled: !win.inDialog; onActivated: win.handleNav("back") }

    Component.onCompleted: if (Backend.devCart !== "") Cart.load(Backend.devCart)

    // Development screenshots (OCELADO_PACKAGE_SCREENSHOT). "wait" in
    // OCELADO_PACKAGE_NAV gives the helpers time to answer.
    Timer {
        id: dev
        property var steps: Backend.devNav === "" ? [] : Backend.devNav.split(",")
        running: Backend.screenshotPath !== ""
        interval: 3500
        repeat: true
        onTriggered: {
            interval = 300
            if (steps.length > 0) {
                var step = steps.shift().trim()
                if (step.indexOf("wait") === 0)
                    interval = Number(step.substring(4) || 3) * 1000
                else
                    win.handleNav(step)
            } else {
                stop()
                // Dialogs live in the overlay, outside the content
                win.contentItem.parent.grabToImage(function (result) {
                    result.saveToFile(Backend.screenshotPath)
                    Qt.quit()
                })
            }
        }
    }

    background: Rectangle { color: Backend.handheld ? Theme.ground : Theme.window }

    RowLayout {
        anchors.fill: parent
        spacing: 0

        Sidebar {
            visible: !Backend.handheld
            Layout.fillHeight: true
            Layout.preferredWidth: 248
            pages: Pages.all
            current: win.current
            onSelected: function (id) { win.go(id) }
        }
        ColumnLayout {
            Layout.fillWidth: true
            Layout.fillHeight: true
            spacing: 0
            TopBar {
                visible: Backend.handheld
                Layout.fillWidth: true
                pages: Pages.all
                current: win.current
                onSelected: function (id) { win.go(id) }
                onMinimizeRequested: win.showMinimized()
                onCloseRequested: win.closeWindow(false)
            }
            Rectangle {
                visible: Backend.systemBusy
                Layout.fillWidth: true
                implicitHeight: busyRow.implicitHeight + 24
                color: Theme.blueSoft
                RowLayout {
                    id: busyRow
                    anchors.fill: parent
                    anchors.leftMargin: 36
                    anchors.rightMargin: 36
                    spacing: 12
                    Icon { path: Icons.updates; size: 20; color: Theme.blueSoftText }
                    TextLine {
                        text: qsTr("Ocelado se está actualizando en segundo plano. Puedes seguir eligiendo; podrás aplicar cuando termine.")
                        color: Theme.blueSoftText
                    }
                }
            }
            Loader {
                id: pageLoader
                Layout.fillWidth: true
                Layout.fillHeight: true
                Layout.margins: Backend.handheld ? 32 : 0
                Layout.topMargin: Backend.handheld ? 28 : 0
                Layout.bottomMargin: Backend.handheld ? 12 : 0
                source: Pages.find(win.current).file
                onLoaded: if (Backend.handheld) Qt.callLater(win.focusFirst)
                Keys.onUpPressed: win.handleNav("up")
                Keys.onDownPressed: win.handleNav("down")
                Keys.onLeftPressed: win.handleNav("left")
                Keys.onRightPressed: win.handleNav("right")
                Keys.onReturnPressed: win.activate(win.activeFocusItem)
                Keys.onEnterPressed: win.activate(win.activeFocusItem)
            }
            HintBar {
                visible: Backend.handheld
                Layout.fillWidth: true
                hints: pageLoader.item && pageLoader.item.hints ? pageLoader.item.hints : []
                accept: pageLoader.item && pageLoader.item.accept ? pageLoader.item.accept : qsTr("Seleccionar")
            }
        }
    }

    Connections {
        target: pageLoader.item
        ignoreUnknownSignals: true
        function onNavigate(id) { win.go(id) }
        function onRefocus() { if (!win.inDialog) win.focusFirst() }
        function onConfirm(title, text, action, danger, callback) { confirm.ask(title, text, action, danger, callback) }
    }

    Notice { id: notice }
    ConfirmDialog { id: confirm }
    KeyDialog { id: keyDialog; onClosed: Qt.callLater(win.askKey) }
}
