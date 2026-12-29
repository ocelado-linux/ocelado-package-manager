import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import org.ocelado.ozyp

Item {
    id: page
    readonly property var hints: [{ key: "X", text: qsTr("Search") }, { key: "Y", text: qsTr("Cart") }]
    readonly property string accept: current && !current.installed && Cart.state(current.name) === "" ? qsTr("Add") : qsTr("Select")
    signal navigate(string pageId)

    readonly property var results: JSON.parse(Backend.resultsJson)
    readonly property var repos: {
        var seen = []
        results.forEach(function (r) { if (r.repo !== "" && seen.indexOf(r.repo) < 0) seen.push(r.repo) })
        return seen
    }
    property string repo: ""
    readonly property var shown: repo === "" ? results : results.filter(function (r) { return r.repo === page.repo })
    /// Package opened (desktop) or focused (controller)
    property var current: null
    readonly property var problem: JSON.parse(Backend.problemJson)

    function choose(pkg) {
        if (current && pkg && current.name === pkg.name && !Theme.handheld) {
            current = null
            return
        }
        current = pkg
        detailsTimer.restart()
    }
    function ensureVisible(item) {
        if (item.listIndex !== undefined)
            list.positionViewAtIndex(item.listIndex, ListView.Contain)
    }
    function gamepadAction(action) {
        var focused = page.Window.activeFocusItem
        switch (action) {
        case "x": field.forceActiveFocus(); field.selectAll(); return true
        case "y": navigate("cart"); return true
        case "right":
            if (focused && focused.listIndex !== undefined && details.visible) {
                details.focusButton()
                return true
            }
            break
        case "left": case "back":
            if (details.visible && details.hasFocus(focused)) {
                focusRow(list.currentIndex)
                return true
            }
            break
        case "down": case "accept":
            if (focused === field && shown.length > 0) {
                focusRow(0)
                return true
            }
        }
        return false
    }
    function focusRow(index) {
        list.positionViewAtIndex(Math.max(0, index), ListView.Contain)
        var item = list.itemAtIndex(Math.max(0, index))
        if (item)
            item.forceActiveFocus(Qt.TabFocusReason)
    }

    onReposChanged: if (repos.indexOf(repo) < 0) repo = ""
    onResultsChanged: {
        // Keep showing the same package with its new state
        if (current) {
            var name = current.name
            current = results.find(function (r) { return r.name === name }) || null
        }
    }
    Component.onCompleted: {
        if (Backend.searched !== "")
            field.text = Backend.searched
        else if (Backend.startQuery !== "") {
            field.text = Backend.startQuery
            Backend.search(Backend.startQuery)
        }
        if (!Theme.handheld)
            field.forceActiveFocus()
    }

    // While typing; and not a question for every row the d-pad runs past
    Timer { id: searchTimer; interval: 400; onTriggered: Backend.search(field.text.trim()) }
    Timer { id: detailsTimer; interval: 250; onTriggered: if (page.current) Backend.loadDetails(page.current.name) }

    RowLayout {
        anchors.fill: parent
        spacing: 0
        ColumnLayout {
            Layout.fillWidth: true
            Layout.fillHeight: true
            Layout.margins: Theme.handheld ? 0 : 24
            Layout.topMargin: Theme.handheld ? 0 : 32
            Layout.bottomMargin: 0
            spacing: 16
            Label {
                visible: !Theme.handheld
                text: qsTr("Search")
                color: Theme.text
                font.pixelSize: Theme.fontTitle
                font.weight: Font.Bold
            }
            SearchField {
                id: field
                Layout.fillWidth: true
                placeholderText: qsTr("Name or what it is for")
                onTextEdited: searchTimer.restart()
                onAccepted: {
                    searchTimer.stop()
                    Backend.search(text.trim())
                }
            }
            Banner {
                visible: page.problem.reason !== undefined
                title: visible ? Texts.failure(page.problem.reason).title : ""
                text: page.results.length > 0 ? qsTr("Showing the last package list that was downloaded.")
                                              : visible ? Texts.failure(page.problem.reason).text + (page.problem.detail ? "\n" + page.problem.detail : "") : ""
                OButton {
                    text: qsTr("Try again")
                    enabled: !Backend.refreshing
                    onClicked: Backend.refreshRepos()
                }
            }
            Flow {
                visible: page.repos.length > 1
                Layout.fillWidth: true
                spacing: 8
                Chip { text: qsTr("All"); on: page.repo === ""; onClicked: page.repo = "" }
                Repeater {
                    model: page.repos
                    delegate: Chip {
                        required property string modelData
                        text: modelData
                        on: page.repo === modelData
                        onClicked: page.repo = modelData
                    }
                }
            }
            RowLayout {
                visible: Backend.searching || Backend.refreshing || (page.shown.length === 0 && page.problem.reason === undefined)
                spacing: 12
                BusyIndicator {
                    running: visible
                    visible: Backend.searching || Backend.refreshing
                    implicitWidth: 24
                    implicitHeight: 24
                }
                TextLine {
                    text: Backend.refreshing ? qsTr("Updating the package list…")
                        : Backend.searching ? qsTr("Searching…")
                        : Backend.searched === "" ? qsTr("Type at least two letters. The packages you choose are installed together.")
                        : qsTr("No package matches “%1”.").arg(Backend.searched)
                }
            }
            RowLayout {
                Layout.fillWidth: true
                Layout.fillHeight: true
                spacing: 24
                ListView {
                    id: list
                    Layout.fillWidth: true
                    Layout.fillHeight: true
                    clip: true
                    spacing: Theme.handheld ? 12 : 10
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
                        width: ListView.view.width - (Theme.handheld ? 0 : 10)
                        pkg: modelData
                        present: modelData.installed
                        expanded: !Theme.handheld && page.current !== null && page.current.name === modelData.name
                        //: Badge of the packages that cannot be removed
                        badge: blocked ? qsTr("Required") : present ? qsTr("Installed") : ""
                        badgeTone: blocked ? "neutral" : "green"
                        onAct: Cart.toggle(pkg, present)
                        onClicked: Theme.handheld ? act() : page.choose(pkg)
                        onActiveFocusChanged: if (activeFocus && Theme.handheld) {
                            list.currentIndex = index
                            page.choose(pkg)
                        }
                    }
                }
                DetailsPanel {
                    id: details
                    visible: Theme.handheld && page.current !== null
                    Layout.preferredWidth: 400
                    Layout.fillHeight: true
                    Layout.bottomMargin: 8
                    pkg: page.current
                    present: page.current !== null && page.current.installed
                    onAct: Cart.toggle(pkg, present)
                }
            }
        }
        CartPanel {
            visible: !Theme.handheld
            Layout.fillHeight: true
            onReview: page.navigate("cart")
        }
    }
}
